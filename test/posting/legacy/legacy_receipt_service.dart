// Frozen copy of the pre-engine ReceiptService (post, reverse) (plan_engine §13.1): the legacy side
// of the Э4 shadow comparison. Source: lib/modules/m07_purchasing/domain/receipt_service.dart at commit 9c71707 (= 39bd065 for this file),
// sha256 064655c077a634ec84fbdc5ec364fd215978fa4d4732224cb867a7077dee9a5b. Only the class and its helpers are copied (renamed LegacyReceiptService, on the legacy stock and supplier services); the shared types come from lib. Bodies are byte-identical.
// TODO(E5): delete with the shadow mode (last Э4 commit records golden dumps).
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:dreampos/core/db/aggregates.dart' show syncOpeningNote;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/doc_number.dart';
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart' show ReceiptLineInput, PostedReceipt, ReceiptStatus;
import 'package:dreampos/modules/m07_purchasing/domain/supplier_service.dart' show SupplierLedgerKind;

import 'legacy_stock_service.dart';
import 'legacy_supplier_service.dart';

/// Numbered goods receipt documents («Приход №N») and their reversal
/// («сторно»). The only writer of `goods_receipts` / `goods_receipt_items`.
/// Stock goes through [StockService], supplier debt through
/// [SupplierLedgerService]; everything inside one transaction.
class LegacyReceiptService {
  LegacyReceiptService(this.db, [LegacyStockService? stock, LegacySupplierLedgerService? ledger, PermissionGuard? guard])
      : stock = stock ?? LegacyStockService(db),
        ledger = ledger ?? LegacySupplierLedgerService(db),
        guard = guard ?? PermissionGuard.forDb(db);
  final AppDatabase db;
  final LegacyStockService stock;
  final LegacySupplierLedgerService ledger;
  final PermissionGuard guard;

  /// Posts a receipt document (`stock.receive`). All-or-nothing. New retail
  /// prices are applied only when [canEditPrices] (the caller's UI flag, as
  /// before E4) and the actor holds `catalog.price.edit`; otherwise they are
  /// ignored, as they were when the flag was false.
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
    return guard.transaction(() async {
      await guard.require(c, PermKeys.stockReceive, docType: DocTypes.goodsReceipts);
      final applyPrices = canEditPrices &&
          lines.any((l) => l.newPrice != null) &&
          await guard.allows(c, PermKeys.catalogPriceEdit);
      // ---- validation (before any write)
      final products = <String, Product>{};
      final seen = <String>{};
      for (final l in lines) {
        final p = products[l.productId] ??=
            (await (db.select(db.products)..where((t) => t.id.equals(l.productId))).getSingleOrNull())
                ?? (throw BusinessException(L.current.errProductNotFound));
        if (p.deletedAt != null) throw BusinessException(L.current.errProductDeleted(p.name));
        final err = _qtyError(l.qty, p.unit);
        if (err != null) throw BusinessException('${p.name}: $err');
        if (l.unitCost < 0) throw BusinessException(L.current.errLinePurchasePriceNegative(p.name));
        if (!seen.add('${l.productId}|${l.orderItemId ?? ''}')) {
          throw BusinessException(L.current.errProductRepeated(p.name));
        }
      }
      Supplier? sup;
      if (supplierId != null) {
        sup = await (db.select(db.suppliers)..where((s) => s.id.equals(supplierId))).getSingleOrNull();
        if (sup == null || sup.deletedAt != null) throw BusinessException(L.current.errSupplierNotFound);
      }
      PurchaseOrder? order;
      if (orderId != null) {
        order = await (db.select(db.purchaseOrders)..where((t) => t.id.equals(orderId))).getSingleOrNull();
        if (order == null || order.deletedAt != null) throw BusinessException(L.current.errOrderNotFound);
        if (sup == null) {
          sup = await (db.select(db.suppliers)..where((s) => s.id.equals(order!.supplierId))).getSingleOrNull();
          if (sup == null || sup.deletedAt != null) throw BusinessException(L.current.errSupplierNotFound);
        } else if (order.supplierId != sup.id) {
          throw BusinessException(L.current.errOrderOtherSupplier);
        }
        if (order.status != 'ordered' && order.status != 'draft') {
          throw BusinessException(L.current.errOrderClosed(docNo(order.number, order.deviceCode)));
        }
        final itemIds = {
          for (final i in await (db.select(db.purchaseOrderItems)..where((i) => i.orderId.equals(orderId) & i.deletedAt.isNull())).get())
            i.id: i,
        };
        for (final l in lines) {
          if (l.orderItemId == null) continue;
          final it = itemIds[l.orderItemId];
          if (it == null || it.productId != l.productId) throw BusinessException(L.current.errOrderLineNotFound);
        }
      } else if (lines.any((l) => l.orderItemId != null)) {
        throw BusinessException(L.current.errOrderLineWithoutOrder);
      }

      // ---- header
      final id = newId();
      final number = await db.nextNumber('receipt');
      final deviceCode = await db.deviceCode();
      // Stored notes show the register code like every other display (D-025;
      // identical to before while sync is off).
      final no = docNo(number, deviceCode);
      final total = lines.fold<int>(0, (s, l) => s + l.total);
      final cleanNote = _clean(note);
      await db.into(db.goodsReceipts).insert(GoodsReceiptsCompanion.insert(
            id: id,
            number: number,
            deviceCode: Value(deviceCode),
            supplierId: Value(sup?.id),
            orderId: Value(orderId),
            supplierInvoice: Value(_clean(supplierInvoice)),
            total: Value(total),
            userId: Value(userId),
            note: Value(cleanNote),
          ));
      final reason = [
        'Приход №$no',
        if (sup != null) 'Поставщик: ${sup.name}',
        if (order != null) 'Заказ поставщику №${docNo(order.number, order.deviceCode)}',
        ?cleanNote,
      ].join('; ');

      // ---- lines
      for (final l in lines) {
        final qty = Qty.round(l.qty);
        await stock.receive(
          productId: l.productId,
          qty: qty,
          unitCost: l.unitCost,
          refType: 'receipt',
          refId: id,
          userId: userId,
          reason: reason,
        );
        int? oldPrice, newPrice;
        if (applyPrices && l.newPrice != null) {
          final cur = await (db.select(db.products)..where((p) => p.id.equals(l.productId))).getSingle();
          if (cur.price != l.newPrice) {
            oldPrice = cur.price;
            newPrice = l.newPrice;
            await (db.update(db.products)..where((p) => p.id.equals(cur.id)))
                .write(ProductsCompanion(price: Value(l.newPrice!), updatedAt: Value(DateTime.now())));
            await db.markDirty('products', cur.id);
            await db.audit(AuditCodes.productPrice,
                userId: userId,
                entity: 'product',
                entityId: cur.id,
                details: '${cur.price} → ${l.newPrice}; приход №$number');
          }
        }
        final itemId = newId();
        await db.into(db.goodsReceiptItems).insert(GoodsReceiptItemsCompanion.insert(
              id: itemId,
              receiptId: id,
              productId: l.productId,
              orderItemId: Value(l.orderItemId),
              qty: qty,
              unitCost: l.unitCost,
              oldPrice: Value(oldPrice),
              newPrice: Value(newPrice),
            ));
        await db.markDirty('goods_receipt_items', itemId);
      }

      // ---- supplier debt
      if (sup != null && total != 0) {
        await ledger.post(
          supplierId: sup.id,
          kind: SupplierLedgerKind.receipt,
          amount: total,
          refType: 'goods_receipt',
          refId: id,
          userId: userId,
          note: 'Приход №$no',
        );
      }
      await db.markDirty('goods_receipts', id);
      await db.audit(AuditCodes.receiptPost,
          userId: userId,
          entity: 'goods_receipt',
          entityId: id,
          details: '№$number; позиций ${lines.length}; сумма $total'
              '${sup != null ? '; поставщик ${sup.name}' : ''}'
              '${order != null ? '; заказ №${order.number}' : ''}');
      return PostedReceipt(id: id, number: number, total: total);
    });
  }

  /// Reverses («сторно») a posted receipt: stock, average cost, retail price,
  /// purchase order received quantities and supplier debt. All-or-nothing.
  Future<void> reverse(String receiptId, {required String reason, String? userId, CommandContext? ctx}) async {
    final why = reason.trim();
    if (why.isEmpty) throw BusinessException(L.current.errReversalReasonRequired);
    final c = commandContext(ctx, userId);
    await guard.transaction(() async {
      await guard.require(c, PermKeys.stockReceiveReverse, docType: DocTypes.goodsReceipts, docId: receiptId);
      final r = await (db.select(db.goodsReceipts)..where((t) => t.id.equals(receiptId))).getSingleOrNull();
      if (r == null || r.deletedAt != null) throw BusinessException(L.current.errReceiptNotFound);
      final rNo = docNo(r.number, r.deviceCode);
      if (r.status != ReceiptStatus.posted) throw BusinessException(L.current.errReceiptAlreadyReversed(rNo));
      if (r.note == syncOpeningNote && r.total == 0) throw BusinessException(L.current.errReceiptOpeningNoReversal(rNo));
      if (r.supplierId != null && r.total != 0) {
        final sup =
            await (db.select(db.suppliers)..where((t) => t.id.equals(r.supplierId!))).getSingleOrNull();
        if (sup != null && sup.deletedAt != null) {
          throw BusinessException(L.current.errSupplierDeletedNoReversal(sup.name, rNo));
        }
      }
      final items = await (db.select(db.goodsReceiptItems)
            ..where((i) => i.receiptId.equals(receiptId) & i.deletedAt.isNull())
            ..orderBy([(i) => OrderingTerm.asc(i.createdAt)]))
          .get();
      final now = DateTime.now();
      final reasonText = 'Сторно прихода №$rNo: $why';
      for (final it in items) {
        final p = await (db.select(db.products)..where((t) => t.id.equals(it.productId))).getSingle();
        final s = p.stockQty;
        final c = p.costPrice;
        await stock.move(
          // Same id on every register (D-025): the same receipt reversed on
          // two registers offline takes the goods off once, not twice.
          id: effectId(LegacyEffectKinds.receiptReversal, it.id),
          productId: it.productId,
          delta: -it.qty,
          type: 'receipt_reversal',
          refType: 'receipt',
          refId: receiptId,
          userId: userId,
          reason: reasonText,
          unitCost: it.unitCost,
          enforce: true,
        );
        final rest = Qty.round(s - it.qty);
        final value = c * s - it.unitCost * it.qty;
        final newCost = rest > 0 && value > 0 ? (value / rest).round() : c;
        var price = p.price;
        if (it.newPrice != null && it.oldPrice != null && p.price == it.newPrice) {
          price = it.oldPrice!;
          await db.audit(AuditCodes.productPrice,
              userId: userId,
              entity: 'product',
              entityId: p.id,
              details: '${p.price} → $price; сторно прихода №${r.number}');
        }
        if (newCost != c || price != p.price) {
          await (db.update(db.products)..where((t) => t.id.equals(p.id)))
              .write(ProductsCompanion(costPrice: Value(newCost), price: Value(price), updatedAt: Value(now)));
          await db.markDirty('products', p.id);
        }
      }

      // ---- purchase order
      if (r.orderId != null) {
        final order = await (db.select(db.purchaseOrders)..where((t) => t.id.equals(r.orderId!))).getSingleOrNull();
        if (order != null) {
          for (final it in items.where((i) => i.orderItemId != null)) {
            final poi =
                await (db.select(db.purchaseOrderItems)..where((t) => t.id.equals(it.orderItemId!))).getSingleOrNull();
            if (poi == null) continue;
            await (db.update(db.purchaseOrderItems)..where((t) => t.id.equals(poi.id))).write(
              PurchaseOrderItemsCompanion(
                receivedQty: Value(math.max(0.0, Qty.round(poi.receivedQty - it.qty))),
                updatedAt: Value(now),
              ),
            );
          }
          if (order.status == 'received') {
            final all = await (db.select(db.purchaseOrderItems)
                  ..where((i) => i.orderId.equals(order.id) & i.deletedAt.isNull()))
                .get();
            if (all.any((i) => Qty.round(i.qty - i.receivedQty) > 0)) {
              await (db.update(db.purchaseOrders)..where((t) => t.id.equals(order.id))).write(
                PurchaseOrdersCompanion(
                  status: const Value('ordered'),
                  receivedAt: const Value(null),
                  updatedAt: Value(now),
                ),
              );
            }
          } else {
            await (db.update(db.purchaseOrders)..where((t) => t.id.equals(order.id)))
                .write(PurchaseOrdersCompanion(updatedAt: Value(now)));
          }
          await db.markDirty('purchase_orders', order.id);
        }
      }

      // ---- supplier debt
      if (r.supplierId != null && r.total != 0) {
        await ledger.post(
          id: effectId(LegacyEffectKinds.receiptReversal, r.id),
          supplierId: r.supplierId!,
          kind: SupplierLedgerKind.receiptReversal,
          amount: -r.total,
          refType: 'goods_receipt',
          refId: r.id,
          userId: userId,
          note: reasonText,
        );
      }
      await (db.update(db.goodsReceipts)..where((t) => t.id.equals(r.id))).write(GoodsReceiptsCompanion(
        status: const Value(ReceiptStatus.reversed),
        reversedAt: Value(now),
        reversedBy: Value(userId),
        reverseReason: Value(why),
        updatedAt: Value(now),
      ));
      await db.markDirty('goods_receipts', r.id);
      await db.audit(AuditCodes.receiptReverse,
          userId: userId,
          entity: 'goods_receipt',
          entityId: r.id,
          details: '№${r.number}; сумма ${r.total}; $why');
    });
  }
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
