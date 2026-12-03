import 'package:drift/drift.dart';

import '../../../l10n/l10n.dart';
import '../../../core/db/catalog_reads.dart';
import '../../../core/db/catalog_store.dart' show baseCurrencyOf, businessDateOf, tzOffsetOf;
import '../../../core/db/database.dart';
import '../../../core/db/migration/v8/writeoff_reasons.g.dart';
import '../../../core/db/stock_store.dart';
import '../../../core/doc_number.dart';
import '../../../core/db/doc_context.dart';
import '../../../core/ids/effect_key.dart' show effectKey, naturalId;
import '../../../core/db/migration/legacy_v7/legacy_sql.dart';
import '../../../core/money.dart';
import '../../../domain/errors.dart';
import '../../../core/registries/audit_codes.g.dart';
import '../../../core/registries/effect_kinds.g.dart';
import '../../../core/registries/error_codes.g.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../../core/events/event_names.dart';
import '../../../domain/posting/audit_writer.dart';
import '../../../domain/posting/command_context.dart';
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/effects.dart';
import '../../../domain/posting/event_outbox.dart';
import '../../../domain/posting/posting_guard.dart';
import '../../../domain/posting/posting_plan.dart';
import '../../../domain/posting/reversal.dart';
import '../../m03_access/domain/permission_guard.dart';
import 'stock_ledger_writer.dart';

part 'stock_posters.dart';

/// Id of the line of [variantId] in the count [countId] (DB §3.4.11:
/// `naturalId('count_item', count, variant, batch ?? '*')`; the lines of v7
/// keep their ids).
String countItemId(String countId, String variantId) => naturalId('count_item', [countId, variantId, null]);


/// A stock movement of v8 as the writer computed it (DB §3.4.1).
typedef StockMoveResult = ({String id, double qtyAfter, int costAmount, bool estimated});

/// All stock changes go through here so the journal and the stock cache
/// agree (D-005): [move] / [receive] write one `stock_movements` row in its v8
/// shape (warehouse of the register, variant = product, `doc_type`/`doc_id`
/// of the document, `cost_amount` by INVENTORY_LOGIC §2) and update
/// `stock_balances` in the same transaction (E5 G4).
class StockService {
  StockService(this.db, {PermissionGuard? guard}) : guard = guard ?? PermissionGuard.forDb(db);
  final AppDatabase db;
  final PermissionGuard guard;

  late final LegacySql _sql = DriftLegacySql(db);

  // [move] and [receive] are ports used inside other commands' transactions
  // (sale, return, void, receipt, product creation) and by the stock journal
  // writer of the posting engine (stock_ledger_writer.dart): no guard of
  // their own, the calling command checked its key. The commands below post
  // through the engine (stock_posters.dart).

  /// Applies a signed [delta] to a product and writes a journal row.
  /// Must be called inside a transaction by multi-row operations.
  /// When [enforce] is true and the product does not allow negative stock,
  /// throws if the result would be negative. [id] is the movement id
  /// (default: a new one; a one-time effect passes its key or `effectId`,
  /// D-025). [docType]/[docId]/[lineRef] are the document of the effect
  /// (DB §1.9); [unitCost] is the cost of a receipt and of an incoming
  /// movement with its own cost; an outgoing movement is valued at the
  /// average of the key (ПР-ИЛ-01). [sourceSaleId]: the sale a customer
  /// return or a void negates (its cost is the exact share of the sale's
  /// movements, ПР-ИЛ-05). Returns the product's stock after the movement.
  Future<double> move({
    String? id,
    required String productId,
    required double delta,
    required String type,
    String docType = DocTypes.legacyManual,
    String? docId,
    Object? lineRef,
    String? trueupKind,
    String? sourceSaleId,
    String? userId,
    String? reason,
    String? reasonCode,
    int? unitCost,
    bool enforce = false,
  }) async =>
      (await moveRow(
        id: id,
        productId: productId,
        delta: delta,
        type: type,
        docType: docType,
        docId: docId,
        lineRef: lineRef,
        trueupKind: trueupKind,
        sourceSaleId: sourceSaleId,
        userId: userId,
        reason: reason,
        reasonCode: reasonCode,
        unitCost: unitCost,
        enforce: enforce,
      ))
          ?.qtyAfter ??
      await _productStock(productId);

  /// [move] returning the row written (null: the product is not tracked).
  Future<StockMoveResult?> moveRow({
    String? id,
    required String productId,
    required double delta,
    required String type,
    String docType = DocTypes.legacyManual,
    String? docId,
    Object? lineRef,
    String? trueupKind,
    String? sourceSaleId,
    String? userId,
    String? reason,
    String? reasonCode,
    int? unitCost,
    bool enforce = false,
  }) async {
    if (id != null && await _movementExists(id)) {
      // A one-time effect already pulled from another register whose
      // document header has not arrived yet (it is pushed after the effect
      // rows, possibly in a later batch or sync): never applied twice.
      throw BusinessException(L.current.errEffectDoneElsewhere, code: ErrorCodes.effectDone);
    }
    final p = await (db.select(db.products)..where((t) => t.id.equals(productId))).getSingle();
    if (!p.trackStock) {
      // an untracked product: no movement, but a receipt still sets its cost
      // (the 1.x receipt of an untracked product updated `cost_price`)
      if (type == 'receipt' && unitCost != null) {
        final nowS = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        await setVariantReceiptStats(_sql, productId, unitCost: unitCost, atS: nowS);
        await refreshStockAvgCost(_sql, productId, nowS: nowS);
      }
      return null;
    }
    final wh = await currentStockWarehouse(_sql) ?? (throw StateError('stock: the file has no warehouse'));
    final bal = await stockBalanceOf(_sql, wh.warehouseId, productId);
    final q = Qty.round(delta);
    final after = Qty.round(bal.qty + q);
    if (enforce && q < 0 && after < 0 && !p.allowNegativeStock) {
      final globalAllow = await db.getSetting('allow_negative_stock') == '1';
      if (!globalAllow) {
        throw BusinessException(
            L.current.errInsufficientStock(p.name, Qty.format(await _productStock(productId), p.unit)),
            code: ErrorCodes.stock);
      }
    }
    // cost_amount (DB §3.4.1 «Себестоимость по типам», INV §2)
    var estimated = false;
    int cost;
    final ownCost = q > 0 && const {'receipt', 'return', 'inventory', 'adjustment'}.contains(type);
    if (q < 0 && type == 'receipt_reversal') {
      // the exact sum of the reversed receipt line
      cost = -((-q) * (unitCost ?? bal.avgCost)).round();
    } else if (q > 0 && sourceSaleId != null && (type == 'sale_void' || type == 'return')) {
      cost = await _saleShare(productId, sourceSaleId, q, fallbackUnit: unitCost ?? bal.avgCost);
    } else if (q > 0) {
      cost = (q * (type == 'inventory' || type == 'adjustment' ? bal.avgCost : (unitCost ?? bal.avgCost))).round();
    } else if (q < 0) {
      final out = -q;
      if (bal.qty > 0 && bal.value > 0) {
        if (out < bal.qty - 1e-9) {
          cost = -(bal.value * out / bal.qty).round();
        } else {
          // the movement that empties the key takes its whole value (ПР-ИЛ-01);
          // the part beyond the stock is an estimate (ПР-ИЛ-03)
          cost = -bal.value;
          final uncovered = Qty.round(out - bal.qty);
          if (uncovered > 0) {
            cost -= (uncovered * bal.avgCost).round();
            estimated = true;
          }
        }
      } else if (bal.qty > 0) {
        cost = 0;
      } else {
        cost = -(out * bal.avgCost).round();
        estimated = true;
      }
    } else {
      cost = 0;
    }
    final nowS = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final rowId = id ?? newId();
    await _write(
      id: rowId,
      wh: wh,
      productId: productId,
      type: type,
      qty: q,
      qtyAfter: after,
      cost: cost,
      estimated: estimated,
      docType: docType,
      docId: docId,
      lineRef: lineRef,
      userId: userId,
      reason: reason,
      reasonCode: reasonCode,
      receipt: type == 'receipt',
      nowS: nowS,
    );
    var total = cost;
    // Cost true-up of an incoming movement with its own cost (DB §3.4.1
    // «Выравнивание», ПР-ИЛ-23): the value after = round(A × qty_after / q).
    if (ownCost && (bal.qty < 0 || (bal.qty == 0 && bal.value != 0) || (bal.qty > 0 && bal.value < 0))) {
      final trueup = (cost * after / q).round() - (bal.value + cost);
      if (trueup != 0) {
        final kind = trueupKind ?? _trueupKind(type);
        final keyed = docId != null && lineRef != null && rowId == _keyOrNull(docType, docId, _mainKind(type), lineRef);
        await _write(
          id: keyed ? effectKey(docType, docId, kind, lineRef) : newId(),
          wh: wh,
          productId: productId,
          type: 'cost_adjustment',
          qty: 0,
          qtyAfter: after,
          cost: trueup,
          estimated: false,
          docType: docType,
          docId: docId,
          lineRef: lineRef,
          userId: userId,
          reason: reason,
          reasonCode: null,
          receipt: false,
          nowS: nowS,
        );
        total += trueup;
      }
    }
    if (type == 'receipt') {
      // the receipt statistics of the variant (DB §3.3.5; stat columns)
      await setVariantReceiptStats(_sql, productId, unitCost: unitCost ?? 0, atS: nowS);
      await refreshStockAvgCost(_sql, productId, nowS: nowS);
    }
    return (id: rowId, qtyAfter: await _productStock(productId), costAmount: total, estimated: estimated);
  }

  static String _trueupKind(String type) => switch (type) {
        'receipt' => StockEffectKinds.costTrueup,
        'return' => StockEffectKinds.returnInTrueup,
        _ => StockEffectKinds.countTrueup,
      };

  static String _mainKind(String type) => switch (type) {
        'receipt' => StockEffectKinds.stock,
        'return' => StockEffectKinds.returnIn,
        _ => StockEffectKinds.count,
      };

  static String? _keyOrNull(String docType, String docId, String kind, Object lineRef) {
    try {
      return effectKey(docType, docId, kind, lineRef);
    } on ArgumentError {
      return null;
    }
  }

  /// The exact share of the sale's own movements of [productId] that a
  /// return / void of [q] negates (DB §3.4.1 `return`, `sale_void`;
  /// ПР-ИЛ-05): round(|sale cost| × q / |sale qty|); the movement that
  /// completes the sold quantity takes the rest. Without sale movements (a
  /// v7 sale of a product that was not tracked then) [fallbackUnit] × q.
  Future<int> _saleShare(String productId, String saleId, double q, {required int fallbackUnit}) async {
    final sold = await _sql.select(
        "SELECT TOTAL(qty) AS q, TOTAL(cost_amount) AS c FROM stock_movements WHERE doc_type = 'sales' AND doc_id = ? "
        "AND product_id = ? AND type = 'sale' AND deleted_at IS NULL",
        [saleId, productId]);
    final sq = -((sold.first['q'] as num?)?.toDouble() ?? 0);
    final sc = -((sold.first['c'] as num?)?.toDouble() ?? 0).round();
    if (sq <= 0) return (q * fallbackUnit).round();
    final back = await _sql.select(
        'SELECT TOTAL(qty) AS q, TOTAL(cost_amount) AS c FROM stock_movements WHERE product_id = ? AND deleted_at IS NULL '
        "AND ((doc_type = 'sales' AND doc_id = ? AND type = 'sale_void') OR (doc_type = 'returns' AND type = 'return' "
        'AND doc_id IN (SELECT id FROM returns WHERE sale_id = ?)))',
        [productId, saleId, saleId]);
    final bq = (back.first['q'] as num?)?.toDouble() ?? 0;
    final bc = ((back.first['c'] as num?)?.toDouble() ?? 0).round();
    if (Qty.round(bq + q) >= Qty.round(sq)) return sc - bc;
    return (sc * q / sq).round();
  }

  /// One journal row and its `stock_balances` key.
  Future<void> _write({
    required String id,
    required ({String warehouseId, String? branchId}) wh,
    required String productId,
    required String type,
    required double qty,
    required double qtyAfter,
    required int cost,
    required bool estimated,
    required String docType,
    required String? docId,
    required Object? lineRef,
    required String? userId,
    required String? reason,
    required String? reasonCode,
    required bool receipt,
    required int nowS,
  }) async {
    final now = DateTime.fromMillisecondsSinceEpoch(nowS * 1000);
    final unit = qty == 0 ? 0 : (cost.abs() / qty.abs()).round();
    await db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
          id: id,
          docType: docType,
          docId: Value(docId),
          docLineId: Value(lineRef is String ? lineRef : null),
          lineNo: Value(lineRef is int ? lineRef : null),
          effectDate: now,
          businessDate: businessDateOf(nowS, await _tzOffset()),
          type: type,
          warehouseId: wh.warehouseId,
          branchId: Value(wh.branchId),
          variantId: productId,
          productId: productId,
          qty: qty,
          qtyAfter: qtyAfter,
          unitCost: Value(unit),
          costAmount: Value(cost),
          costEstimated: Value(estimated),
          reasonCode: Value(reasonCode),
          userId: Value(userId),
          reason: Value(reason),
          createdAt: Value(now),
          updatedAt: Value(now),
        ));
    await applyStockBalance(_sql,
        warehouseId: wh.warehouseId,
        variantId: productId,
        productId: productId,
        qty: qty,
        costAmount: cost,
        receipt: receipt,
        unitCost: unit,
        effectS: nowS,
        nowS: nowS);
  }

  int? _offset;
  Future<int> _tzOffset() async => _offset ??= await tzOffsetOf(_sql);

  /// Stock on hand of [productId] (Σ of its balances).
  Future<double> _productStock(String productId) async {
    final r = await _sql.select(
        'SELECT ROUND(TOTAL(qty_on_hand), 3) AS q FROM stock_balances WHERE product_id = ?', [productId]);
    return (r.first['q'] as num?)?.toDouble() ?? 0;
  }

  /// Goods receipt line: `+qty` at its exact sum (ПР-ИЛ-02), the cost
  /// true-up when the key was negative, the variant's last cost.
  Future<void> receive({
    required String productId,
    required double qty,
    required int unitCost,
    String docType = DocTypes.legacyManual,
    String? docId,
    Object? lineRef,
    String? id,
    String? userId,
    String? reason,
  }) async {
    if (qty <= 0) throw BusinessException(L.current.errQtyMustBePositive);
    await db.transaction(() async {
      await move(
        id: id,
        productId: productId,
        delta: qty,
        type: 'receipt',
        docType: docType,
        docId: docId,
        lineRef: lineRef,
        userId: userId,
        reason: reason,
        unitCost: unitCost,
      );
    });
  }

  /// The average cost of [productId] becomes [unitCost] (the cost field of
  /// the product card, v7 `cost_price`): a posted `cost_adjustments`
  /// document (reason `manual`, DB §3.4.13) moves the stock value to
  /// round(qty × [unitCost]) by one `cost_adjustment` movement (`qty = 0`),
  /// and the variant's last cost becomes [unitCost]. A port of the product
  /// card's save (its transaction and permission). Returns the document id
  /// (null: no value to change).
  Future<String?> adjustUnitCost({required String productId, required int unitCost, String? userId}) async {
    final nowS = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await setVariantLastCost(_sql, productId, unitCost);
    final wh = await currentStockWarehouse(_sql);
    final p = await (db.select(db.products)..where((t) => t.id.equals(productId))).getSingle();
    final bal = wh == null ? null : await stockBalanceOf(_sql, wh.warehouseId, productId);
    final amount = bal == null ? 0 : (bal.qty * unitCost).round() - bal.value;
    if (wh == null || bal == null || amount == 0 || !p.trackStock) {
      // the average of a key without stock is the variant's last cost
      await refreshStockAvgCost(_sql, productId, nowS: nowS);
      return null;
    }
    final docId = newId();
    final key = effectKey(DocTypes.costAdjustments, docId, StockEffectKinds.cost, 1);
    await insertManualCostAdjustment(_sql,
        id: docId,
        itemId: newId(),
        number: await db.nextNumber('cost_adj'),
        deviceCode: await db.deviceCode(),
        branchId: wh.branchId,
        warehouseId: wh.warehouseId,
        atS: nowS,
        businessDate: businessDateOf(nowS, await _tzOffset()),
        userId: userId,
        currencyCode: await baseCurrencyOf(_sql),
        variantId: productId,
        qtyBasis: bal.qty,
        valueBefore: bal.value,
        targetUnitCost: unitCost,
        amount: amount);
    await _write(
      id: key,
      wh: wh,
      productId: productId,
      type: 'cost_adjustment',
      qty: 0,
      qtyAfter: bal.qty,
      cost: amount,
      estimated: false,
      docType: DocTypes.costAdjustments,
      docId: docId,
      lineRef: 1,
      userId: userId,
      reason: null,
      reasonCode: null,
      receipt: false,
      nowS: nowS,
    );
    // the average of the key follows its new value / last cost
    await refreshStockAvgCost(_sql, productId, nowS: nowS);
    return docId;
  }

  Future<bool> _movementExists(String id) async =>
      (await (db.select(db.stockMovements)..where((m) => m.id.equals(id))).getSingleOrNull()) != null;

  /// Writes [qty] off (`stock.writeoff`) through [WriteOffPoster]. [id]: see
  /// [move] (a one-time write-off passes `effectId`); [ctx] may carry the
  /// command id of the dialog (a repeat finds the movement it posted).
  Future<void> writeOff({
    String? id,
    required String productId,
    required double qty,
    required String reason,
    String? userId,
    String? sourceDocType,
    String? sourceDocId,
    String? reasonCode,
    CommandContext? ctx,
  }) async {
    if (qty <= 0) throw BusinessException(L.current.errQtyMustBePositive);
    final c = commandContext(ctx, userId);
    await PostingEngine(db).post(
        const WriteOffPoster(),
        WriteOffCommand(
            productId: productId,
            qty: qty,
            reason: reason,
            userId: userId,
            sourceDocType: sourceDocType,
            sourceDocId: sourceDocId,
            reasonCode: reasonCode,
            id: id),
        c);
  }

  /// Sets stock to an absolute value (manual correction, `stock.adjust`)
  /// through [SetStockPoster].
  Future<void> setStock({
    String? id,
    required String productId,
    required double newQty,
    required String reason,
    String? userId,
    String type = 'adjustment',
    CommandContext? ctx,
  }) async {
    final c = commandContext(ctx, userId);
    await PostingEngine(db).post(
        const SetStockPoster(),
        SetStockCommand(
            productId: productId,
            newQty: newQty,
            reason: reason,
            userId: userId,
            type: type,
            id: id),
        c);
  }

  /// Completes an inventory count through [CountPoster]: every counted line
  /// becomes an 'inventory' movement equal to the difference counted −
  /// book at the moment the line was counted (CANON §22 #7).
  Future<void> completeCount(String countId, {String? userId, CommandContext? ctx}) async {
    final cx = commandContext(ctx, userId);
    await PostingEngine(db).post(const CountPoster(), CountCommand(countId: countId, userId: userId), cx);
  }
}
