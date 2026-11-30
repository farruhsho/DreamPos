// Writer of the stock journal (MM §5.1 step 4, INV §2.2 StockLedger; v7:
// `stock_movements` + the `products.stock_qty` cache through
// [StockService.move], the single stock write site of M06).
//
// A stock effect is cache-aware (plan_engine §4.2): the balance check and
// `qty_after` are computed from the product row at apply time, exactly as
// `move` does for the legacy services.
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/effects.dart';
import '../../../domain/posting/posting_registry.dart';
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
    await StockService(run.db).move(
      // A random id is made by `move` itself (the legacy call passes none).
      id: e.idPolicy is RandomRowId ? null : run.rowIdOf(e),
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
