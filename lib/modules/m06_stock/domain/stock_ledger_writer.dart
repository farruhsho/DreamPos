// Writer of the stock journal (MM §5.1 step 4, INV §2.2 StockLedger; v7:
// `stock_movements` + the `products.stock_qty` cache through
// [StockService.move], the single stock write site of M06).
//
// A stock effect is cache-aware (plan_engine §4.2): the balance check and
// `qty_after` (and for a receipt line the weighted average cost) are computed
// from the product row at apply time, exactly as `move` / `receive` do for
// the legacy services.
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/effects.dart';
import '../../../domain/posting/posting_registry.dart';
import '../../../core/registries/effect_kinds.g.dart' show StockEffectKinds;
import 'imei/imei_ledger.dart';
import 'stock_service.dart';

/// Builds stock effects for posters (data contract of [StockLedgerWriter]).
abstract final class StockEffects {
  /// One `move`: [delta] signed, v7 `type`/`ref_type`/`ref_id` columns as
  /// today; [unitCost] null = the product's current cost; [enforce] refuses
  /// a negative balance (`code: stock`).
  static Effect move({
    required String docType,
    required String docId,
    required String kind,
    required Object lineRef,
    required String productId,
    required double delta,
    required String type,
    String? refType,
    String? refId,
    String? userId,
    String? reason,
    int? unitCost,
    bool enforce = false,
    RowIdPolicy idPolicy = const RandomRowId(),
    String? id,
  }) =>
      Effect(
        journal: EffectJournal.stock,
        docType: docType,
        docId: docId,
        kind: kind,
        lineRef: lineRef,
        idPolicy: idPolicy,
        data: {
          'productId': productId,
          'delta': delta,
          'type': type,
          'refType': refType,
          'refId': refId,
          'userId': userId,
          'reason': reason,
          'unitCost': unitCost,
          'enforce': enforce,
          'id': id,
        },
      );

  /// One goods receipt line ([StockService.receive]): the weighted average
  /// cost is recomputed from the product row at apply time, then `+qty` is
  /// moved at [unitCost] (v7 `type` `receipt`). [id]: the movement id
  /// (default: a new one), given when IMEI events of the line refer to it.
  static Effect receive({
    required String docType,
    required String docId,
    required Object lineRef,
    required String productId,
    required double qty,
    required int unitCost,
    String? refType,
    String? refId,
    String? userId,
    String? reason,
    String? id,
  }) =>
      Effect(
        journal: EffectJournal.stock,
        docType: docType,
        docId: docId,
        kind: StockEffectKinds.stock,
        lineRef: lineRef,
        data: {
          'receive': true,
          'id': id,
          'productId': productId,
          'qty': qty,
          'unitCost': unitCost,
          'refType': refType,
          'refId': refId,
          'userId': userId,
          'reason': reason,
        },
      );
}

final class StockLedgerWriter implements EffectWriter {
  const StockLedgerWriter();

  @override
  EffectJournal get journal => EffectJournal.stock;

  @override
  Future<void> apply(Effect e, PostingRun run) async {
    final d = e.data;
    // An IMEI event of a document line (ImeiEffects): after the line's
    // movement, in the same transaction.
    if (d[ImeiEffects.dataKey] case final ImeiEventSpec spec) {
      await ImeiLedger(run.db).write(spec);
      return;
    }
    if (d['receive'] == true) {
      await StockService(run.db).receive(
        id: d['id'] as String?,
        productId: d['productId']! as String,
        qty: d['qty']! as double,
        unitCost: d['unitCost']! as int,
        refType: d['refType'] as String?,
        refId: d['refId'] as String?,
        userId: d['userId'] as String?,
        reason: d['reason'] as String?,
      );
      return;
    }
    await StockService(run.db).move(
      // An id given by the command (a legacy `effectId` passed by its
      // caller), else the effect's policy; a random id is made by `move`
      // itself (the legacy call passes none).
      id: d['id'] as String? ?? (e.idPolicy is RandomRowId ? null : run.rowIdOf(e)),
      productId: d['productId']! as String,
      delta: d['delta']! as double,
      type: d['type']! as String,
      refType: d['refType'] as String?,
      refId: d['refId'] as String?,
      userId: d['userId'] as String?,
      reason: d['reason'] as String?,
      unitCost: d['unitCost'] as int?,
      enforce: d['enforce']! as bool,
    );
  }
}
