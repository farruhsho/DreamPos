import 'package:drift/drift.dart';

import '../../../l10n/l10n.dart';
import '../../../core/db/database.dart';
import '../../../core/doc_number.dart';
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
import '../../../core/db/imei_state.dart';
import 'imei/imei_ledger.dart';
import 'stock_ledger_writer.dart';

part 'stock_posters.dart';

/// All stock changes go through here so the ledger and cached stock agree.
class StockService {
  StockService(this.db, {PermissionGuard? guard}) : guard = guard ?? PermissionGuard.forDb(db);
  final AppDatabase db;
  final PermissionGuard guard;

  // [move] and [receive] are ports used inside other commands' transactions
  // (sale, return, void, receipt, product creation) and by the stock journal
  // writer of the posting engine (stock_ledger_writer.dart): no guard of
  // their own, the calling command checked its key. The commands below post
  // through the engine (stock_posters.dart).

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
    await _writeProduct(productId, ProductsCompanion(stockQty: Value(after), updatedAt: Value(DateTime.now())));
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
  /// [id]: the movement id (see [move]).
  Future<void> receive({
    String? id,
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
      await _writeProduct(productId, ProductsCompanion(costPrice: Value(newCost)));
      await move(
        id: id,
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

  /// The stock caches of a product (`stock_qty`, receipt `cost_price`): the
  /// single `products` write of M06 (owner M04, D-005 cache).
  Future<void> _writeProduct(String id, ProductsCompanion values) =>
      (db.update(db.products)..where((t) => t.id.equals(id))).write(values);

  Future<bool> _movementExists(String id) async =>
      (await (db.select(db.stockMovements)..where((m) => m.id.equals(id))).getSingleOrNull()) != null;

  /// Writes [qty] off (`stock.writeoff`) through [WriteOffPoster]. [id]: see
  /// [move] (a one-time write-off passes `effectId`); [ctx] may carry the
  /// command id of the dialog (a repeat finds the movement it posted).
  /// [imeiUnitId]: the phone written off ([qty] 1, see [WriteOffCommand]).
  Future<void> writeOff({
    String? id,
    required String productId,
    required double qty,
    required String reason,
    String? userId,
    String? refType,
    String? refId,
    String? imeiUnitId,
    CommandContext? ctx,
  }) async {
    if (qty <= 0) throw BusinessException(L.current.errQtyMustBePositive);
    final c = commandContext(ctx, userId);
    // The IMEI event names the movement: give it its id up front.
    final movementId = id ?? (imeiUnitId != null && c.commandId == null ? newId() : null);
    await PostingEngine(db).post(
        const WriteOffPoster(),
        WriteOffCommand(
            productId: productId,
            qty: qty,
            reason: reason,
            userId: userId,
            refType: refType,
            refId: refId,
            id: movementId,
            imeiUnitId: imeiUnitId),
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
    String? refType,
    String? refId,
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
            refType: refType,
            refId: refId,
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
