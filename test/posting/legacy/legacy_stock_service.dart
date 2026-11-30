// Frozen copy of the pre-engine StockService (move, receive, writeOff, setStock, completeCount) (plan_engine §13.1): the legacy side
// of the Э4 shadow comparison. Source: lib/modules/m06_stock/domain/stock_service.dart at commit 9c71707 (= 39bd065 for this file),
// sha256 2139621196f95cbd8ed7a3fb9a44da1d3fdb28c59c160dd66d3271e9e5227d87. The class is renamed LegacyStockService. Bodies are byte-identical.
// TODO(E5): delete with the shadow mode (last Э4 commit records golden dumps).
import 'package:drift/drift.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/doc_number.dart';
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';

/// All stock changes go through here so the ledger and cached stock agree.
class LegacyStockService {
  LegacyStockService(this.db, {PermissionGuard? guard}) : guard = guard ?? PermissionGuard.forDb(db);
  final AppDatabase db;
  final PermissionGuard guard;

  // [move] and [receive] are ports used inside other commands' transactions
  // (sale, return, void, receipt, product creation): no guard of their own,
  // the calling command checked its key.

  /// Applies a signed [delta] to a product and writes a ledger row.
  /// Must be called inside a transaction by multi-row operations.
  /// When [enforce] is true and the product does not allow negative stock,
  /// throws if the result would be negative. [id] is the movement id
  /// (default: a new one; a one-time effect passes `effectId`, D-025).
  Future<double> move({
    String? id,
    required String productId,
    required double delta,
    required String type,
    String? refType,
    String? refId,
    String? userId,
    String? reason,
    int? unitCost,
    bool enforce = false,
  }) async {
    if (id != null && await _movementExists(id)) {
      // A one-time effect already pulled from another register whose
      // document header has not arrived yet (it is pushed after the effect
      // rows, possibly in a later batch or sync): never applied twice.
      throw BusinessException(L.current.errEffectDoneElsewhere, code: ErrorCodes.effectDone);
    }
    final p = await (db.select(db.products)..where((t) => t.id.equals(productId)))
        .getSingle();
    if (!p.trackStock) return p.stockQty;
    final after = Qty.round(p.stockQty + delta);
    if (enforce && delta < 0 && after < 0 && !p.allowNegativeStock) {
      final globalAllow = await db.getSetting('allow_negative_stock') == '1';
      if (!globalAllow) {
        throw BusinessException(
            L.current.errInsufficientStock(p.name, Qty.format(p.stockQty, p.unit)),
            code: ErrorCodes.stock);
      }
    }
    await (db.update(db.products)..where((t) => t.id.equals(productId))).write(
        ProductsCompanion(
            stockQty: Value(after), updatedAt: Value(DateTime.now())));
    await db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
          id: id ?? newId(),
          productId: productId,
          type: type,
          qty: Qty.round(delta),
          qtyAfter: after,
          unitCost: Value(unitCost ?? p.costPrice),
          refType: Value(refType),
          refId: Value(refId),
          userId: Value(userId),
          reason: Value(reason),
        ));
    await db.markDirty('products', productId);
    return after;
  }

  /// Goods receipt: increases stock and recalculates weighted average cost.
  Future<void> receive({
    required String productId,
    required double qty,
    required int unitCost,
    String? refType,
    String? refId,
    String? userId,
    String? reason,
  }) async {
    if (qty <= 0) throw BusinessException(L.current.errQtyMustBePositive);
    await db.transaction(() async {
      final p = await (db.select(db.products)..where((t) => t.id.equals(productId)))
          .getSingle();
      final oldQty = p.stockQty < 0 ? 0.0 : p.stockQty;
      final newCost = (oldQty + qty) <= 0
          ? unitCost
          : ((p.costPrice * oldQty + unitCost * qty) / (oldQty + qty)).round();
      await (db.update(db.products)..where((t) => t.id.equals(productId)))
          .write(ProductsCompanion(costPrice: Value(newCost)));
      await move(
        productId: productId,
        delta: qty,
        type: 'receipt',
        refType: refType ?? 'manual',
        refId: refId,
        userId: userId,
        reason: reason,
        unitCost: unitCost,
      );
    });
  }

  Future<bool> _movementExists(String id) async =>
      (await (db.select(db.stockMovements)..where((m) => m.id.equals(id))).getSingleOrNull()) != null;

  /// [id]: see [move] (a one-time write-off passes `effectId`).
  Future<void> writeOff({
    String? id,
    required String productId,
    required double qty,
    required String reason,
    String? userId,
    String? refType,
    String? refId,
    CommandContext? ctx,
  }) async {
    if (qty <= 0) throw BusinessException(L.current.errQtyMustBePositive);
    final c = commandContext(ctx, userId);
    await guard.transaction(() async {
      final p = await (db.select(db.products)..where((t) => t.id.equals(productId))).getSingleOrNull();
      await guard.require(c, PermKeys.stockWriteoff,
          values: {'max_value': ((p?.costPrice ?? 0) * qty).round()}, docType: DocTypes.writeOffs, docId: id);
      await move(
          id: id,
          productId: productId,
          delta: -qty,
          type: 'writeoff',
          refType: refType ?? 'manual',
          refId: refId,
          userId: userId,
          reason: reason,
          enforce: true);
      await db.audit(AuditCodes.stockWriteoff,
          userId: userId, entity: 'product', entityId: productId,
          details: '$qty; $reason');
    });
  }

  /// Sets stock to an absolute value (manual correction, `stock.adjust`).
  Future<void> setStock({
    String? id,
    required String productId,
    required double newQty,
    required String reason,
    String? userId,
    String type = 'adjustment',
    String? refType,
    String? refId,
    CommandContext? ctx,
  }) async {
    final c = commandContext(ctx, userId);
    await guard.transaction(() async {
      final p = await (db.select(db.products)..where((t) => t.id.equals(productId))).getSingle();
      final delta = Qty.round(newQty - p.stockQty);
      await guard.require(c, PermKeys.stockAdjust,
          values: {'max_value': (p.costPrice * delta.abs()).round()}, docType: DocTypes.writeOffs, docId: id);
      if (delta == 0) return;
      await _setStock(p,
          id: id, newQty: newQty, delta: delta, reason: reason, userId: userId, type: type, refType: refType, refId: refId);
    });
  }

  /// The effect of [setStock] without its permission check: also a line of an
  /// inventory count, which [completeCount] checks as `stock.count.post`.
  Future<void> _setStock(
    Product p, {
    String? id,
    required double newQty,
    required double delta,
    required String reason,
    String? userId,
    required String type,
    String? refType,
    String? refId,
  }) async {
    await move(
        id: id,
        productId: p.id,
        delta: delta,
        type: type,
        refType: refType ?? 'manual',
        refId: refId,
        userId: userId,
        reason: reason);
    await db.audit(AuditCodes.stockAdjust,
        userId: userId, entity: 'product', entityId: p.id,
        details: '${p.stockQty} → $newQty; $reason');
  }

  /// Completes an inventory count: every counted line becomes an
  /// 'inventory' movement equal to the difference counted - current stock.
  Future<void> completeCount(String countId, {String? userId, CommandContext? ctx}) async {
    final cx = commandContext(ctx, userId);
    await guard.transaction(() async {
      final count = await (db.select(db.inventoryCounts)
            ..where((c) => c.id.equals(countId)))
          .getSingle();
      if (count.status != 'draft') {
        throw BusinessException(L.current.errCountClosed);
      }
      final items = await (db.select(db.inventoryCountItems)
            ..where((i) => i.countId.equals(countId) & i.countedQty.isNotNull()))
          .get();
      for (final it in items) {
        // Completed on another register, its header not here yet.
        if (await _movementExists(effectId(LegacyEffectKinds.inventoryCount, it.id))) {
          throw BusinessException(L.current.errEffectDoneElsewhere, code: ErrorCodes.effectDone);
        }
      }
      final products = {
        for (final p in await (db.select(db.products)..where((t) => t.id.isIn(items.map((i) => i.productId)))).get())
          p.id: p
      };
      var shortage = 0.0;
      for (final it in items) {
        final p = products[it.productId];
        if (p != null && it.countedQty! < p.stockQty) shortage += (p.stockQty - it.countedQty!) * p.costPrice;
      }
      await guard.require(cx, PermKeys.stockCountPost,
          values: {'max_shortage_value': shortage.round()}, docType: DocTypes.inventoryCounts, docId: countId);
      for (final it in items) {
        // Re-read: a product may be counted on two lines.
        final p = await (db.select(db.products)..where((t) => t.id.equals(it.productId))).getSingle();
        final delta = Qty.round(it.countedQty! - p.stockQty);
        if (delta == 0) continue;
        await _setStock(
          p,
          // Same id on every register (D-025): one count completed on two
          // registers offline corrects the stock once, not twice.
          id: effectId(LegacyEffectKinds.inventoryCount, it.id),
          newQty: it.countedQty!,
          delta: delta,
          reason: 'Инвентаризация №${docNo(count.number, count.deviceCode)}',
          userId: userId,
          type: 'inventory',
          refType: 'count',
          refId: countId,
        );
      }
      await (db.update(db.inventoryCounts)..where((c) => c.id.equals(countId)))
          .write(InventoryCountsCompanion(
              status: const Value('completed'),
              completedAt: Value(DateTime.now()),
              updatedAt: Value(DateTime.now())));
      await db.audit(AuditCodes.inventoryComplete,
          userId: userId, entity: 'inventory_count', entityId: countId);
    });
  }
}
