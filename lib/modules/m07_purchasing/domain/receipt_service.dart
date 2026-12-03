import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../../l10n/l10n.dart';
import '../../../core/db/catalog_reads.dart';
import '../../../core/db/catalog_store.dart';
import '../../../core/db/database.dart';
import '../../../core/db/doc_context.dart';
import '../../../core/doc_number.dart';
import '../../../core/money.dart';
import '../../../core/db/aggregates.dart' show syncOpeningNote;
import '../../../domain/errors.dart';
import '../../m06_stock/domain/stock_service.dart';
import 'supplier_service.dart';
import '../../../core/registries/audit_codes.g.dart';
import '../../../core/registries/effect_kinds.g.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../../core/events/event_names.dart';
import '../../../core/ids/effect_key.dart' show mirrorOf;
import '../../../domain/posting/audit_writer.dart';
import '../../../domain/posting/command_context.dart';
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/effects.dart';
import '../../../domain/posting/event_outbox.dart';
import '../../../domain/posting/posting_guard.dart';
import '../../../domain/posting/posting_plan.dart';
import '../../../domain/posting/reversal.dart';
import '../../m03_access/domain/permission_guard.dart';
import '../../m06_stock/domain/stock_ledger_writer.dart';
import 'supplier_ledger_writer.dart';

part 'receipt_posters.dart';

/// One line of a goods receipt document.
class ReceiptLineInput {
  const ReceiptLineInput({
    required this.productId,
    required this.qty,
    required this.unitCost,
    this.newPrice,
    this.orderItemId,
  });
  final String productId;
  final double qty;
  final int unitCost;

  /// New retail price; null = keep current.
  final int? newPrice;

  /// `purchase_order_items.id` when received against a purchase order.
  final String? orderItemId;

  int get total => (qty * unitCost).round();
}

/// Result of [ReceiptService.post].
class PostedReceipt {
  const PostedReceipt({required this.id, required this.number, required this.total});
  final String id;
  final int number;
  final int total;
}

/// Goods receipt status values.
abstract final class ReceiptStatus {
  static const draft = 'draft';
  static const posted = 'posted';
  static const reversed = 'reversed';
  static const cancelled = 'cancelled';
}

/// `goods_receipts.receipt_kind` (DB §3.5.5).
abstract final class ReceiptKinds {
  static const purchase = 'purchase';
  static const opening = 'opening';
  static const otherInflow = 'other_inflow';
}

/// Numbered goods receipt documents («Приход №N») and their reversal
/// («сторно»), posted through the posting engine (receipt_posters.dart).
/// The only writer of `goods_receipts` / `goods_receipt_items`. Stock goes
/// through the M06 stock journal ([StockService]), supplier debt through the
/// supplier journal ([SupplierLedgerService]); everything inside one
/// transaction.
class ReceiptService {
  ReceiptService(this.db, [StockService? stock, SupplierLedgerService? ledger, PermissionGuard? guard])
      : stock = stock ?? StockService(db),
        ledger = ledger ?? SupplierLedgerService(db),
        guard = guard ?? PermissionGuard.forDb(db);
  final AppDatabase db;
  final StockService stock;
  final SupplierLedgerService ledger;
  final PermissionGuard guard;

  /// Posts a receipt document (`stock.receive`) through [ReceiptPoster].
  /// All-or-nothing. New retail prices are applied only when
  /// [canEditPrices] (the caller's UI flag, as before E4) and the actor holds
  /// `catalog.price.edit`; otherwise they are ignored, as they were when the
  /// flag was false. [ctx] may carry the command id of the form (= the
  /// receipt id: a repeat returns the posted receipt).
  Future<PostedReceipt> post({
    required List<ReceiptLineInput> lines,
    String? supplierId,
    String? orderId,
    String? supplierInvoice,
    String? note,
    String? userId,
    bool canEditPrices = true,
    CommandContext? ctx,
  }) async {
    if (lines.isEmpty) throw BusinessException(L.current.errAddLine);
    for (final l in lines) {
      if (l.unitCost < 0) throw BusinessException(L.current.errPurchasePriceNegative);
      if (l.newPrice != null && l.newPrice! <= 0) {
        throw BusinessException(L.current.errRetailPricePositive);
      }
    }
    final c = commandContext(ctx, userId);
    return PostingEngine(db).post(
        ReceiptPoster(this),
        ReceiptCommand(
            lines: lines,
            supplierId: supplierId,
            orderId: orderId,
            supplierInvoice: supplierInvoice,
            note: note,
            userId: userId,
            canEditPrices: canEditPrices),
        c);
  }

  /// Reverses («сторно») a posted receipt through [ReceiptReversePoster]:
  /// stock, average cost, retail price, purchase order received quantities
  /// and supplier debt. All-or-nothing.
  Future<void> reverse(String receiptId, {required String reason, String? userId, CommandContext? ctx}) async {
    final why = reason.trim();
    if (why.isEmpty) throw BusinessException(L.current.errReversalReasonRequired);
    final c = commandContext(ctx, userId);
    await PostingEngine(db)
        .post(const ReceiptReversePoster(), ReceiptReverseCommand(receiptId: receiptId, reason: why, userId: userId), c);
  }
}

/// The product write of a receipt line or its reversal: the retail price as
/// a row of the price register (DB §3.3.11: `doc_type = goods_receipts`;
/// E5 G3). The average cost is the journal's (stock_balances, E5 G4).
final class ReceiptProductWrite {
  const ReceiptProductWrite(
      {required this.at, required this.receiptId, this.lineId, this.lineNo, this.retailPrice, this.userId});

  final DateTime at;
  final String receiptId;
  final String? lineId;
  final int? lineNo;
  final int? retailPrice;
  final String? userId;
}

/// Writes one row of a receipt document: its header and lines, the retail
/// price a receipt or its reversal sets on a product (a price register row)
/// and the received quantities and status
/// of its purchase order.
Future<void> _writeReceiptRow(AppDatabase db, RowWrite row) async {
  final v = row.values;
  switch ((row.table, row.op)) {
    case ('goods_receipts', RowOp.insert):
      await db.into(db.goodsReceipts).insert(v! as GoodsReceiptsCompanion);
    case ('goods_receipts', RowOp.update):
      await (db.update(db.goodsReceipts)..where((t) => t.id.equals(row.id))).write(v! as GoodsReceiptsCompanion);
    case ('goods_receipt_items', RowOp.insert):
      await db.into(db.goodsReceiptItems).insert(v! as GoodsReceiptItemsCompanion);
    case ('products', RowOp.update):
      final w = v! as ReceiptProductWrite;
      if (w.retailPrice != null) {
        final sql = DriftLegacySql(db);
        final listId = await defaultPriceListId(sql);
        if (listId == null) throw StateError('the retail price list is missing');
        await addPrice(sql,
            listId: listId,
            variantId: row.id,
            productId: row.id,
            price: w.retailPrice,
            docType: PriceDocTypes.goodsReceipts,
            docId: w.receiptId,
            docLineId: w.lineId,
            lineNo: w.lineNo,
            userId: w.userId,
            atS: w.at.millisecondsSinceEpoch ~/ 1000);
      }
    case ('purchase_order_items', RowOp.update):
      await (db.update(db.purchaseOrderItems)..where((t) => t.id.equals(row.id)))
          .write(v! as PurchaseOrderItemsCompanion);
    case ('purchase_orders', RowOp.update):
      await (db.update(db.purchaseOrders)..where((t) => t.id.equals(row.id))).write(v! as PurchaseOrdersCompanion);
    default:
      throw StateError('$row: not a row of a goods receipt');
  }
  await db.markDirty(row.table, row.id);
}

String? _qtyError(double q, String unit) {
  if (q <= 0) return L.current.errQtyMustBePositive;
  if (!Qty.isFractional(unit) && q != q.roundToDouble()) {
    return L.current.errQtyIntegerOnly(Qty.unitLabel(unit));
  }
  if (q > 1e7) return L.current.errQtyTooLarge;
  return null;
}

String? _clean(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
