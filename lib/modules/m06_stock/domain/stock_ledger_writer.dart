// Writer of the stock journal (MM §5.1 step 4, INV §2.2 StockLedger; E5 G4:
// `stock_movements` in its v8 shape + the `stock_balances` cache through
// [StockService.moveRow], the single stock write site of M06).
//
// A stock effect is cache-aware (plan_engine §4.2): the balance check,
// `qty_after` and the cost of the movement (average of the key, the exact
// receipt sum, the share of the sale a return negates, the true-up of an
// incoming movement into a negative key) are computed from `stock_balances`
// at apply time. The row id is the effect's policy: its effect key on v8
// (DB §1.9), a legacy `effectId` or the command id where the document gives
// those (D-025).
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/effects.dart';
import '../../../domain/posting/posting_registry.dart';
import '../../../core/registries/effect_kinds.g.dart' show StockEffectKinds;
import 'stock_service.dart';

/// Builds stock effects for posters (data contract of [StockLedgerWriter]).
abstract final class StockEffects {
  /// One movement of [delta] (signed) of the v8 [type] (DB §3.4.1);
  /// [unitCost]: the cost of an incoming movement with its own cost (null =
  /// the key's average); [sourceSaleId]: the sale a return / void negates;
  /// [enforce] refuses a negative balance (`code: stock`).
  static Effect move({
    required String docType,
    required String docId,
    required String kind,
    required Object lineRef,
    required String productId,
    required double delta,
    required String type,
    String? sourceSaleId,
    String? reasonCode,
    String? userId,
    String? reason,
    int? unitCost,
    bool enforce = false,
    RowIdPolicy idPolicy = const EffectKeyRowId(),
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
          'sourceSaleId': sourceSaleId,
          'reasonCode': reasonCode,
          'userId': userId,
          'reason': reason,
          'unitCost': unitCost,
          'enforce': enforce,
          'id': id,
        },
      );

  /// One goods receipt line ([StockService.receive]): `+qty` at the exact
  /// line sum, the true-up of a negative key (`cost_trueup`).
  static Effect receive({
    required String docType,
    required String docId,
    required Object lineRef,
    required String productId,
    required double qty,
    required int unitCost,
    String? userId,
    String? reason,
    RowIdPolicy idPolicy = const EffectKeyRowId(),
  }) =>
      Effect(
        journal: EffectJournal.stock,
        docType: docType,
        docId: docId,
        kind: StockEffectKinds.stock,
        lineRef: lineRef,
        idPolicy: idPolicy,
        data: {
          'receive': true,
          'productId': productId,
          'qty': qty,
          'unitCost': unitCost,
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
    // An id given by the command (a legacy `effectId` passed by its caller),
    // else the effect's policy (a random id: a new UUID v7).
    final id = d['id'] as String? ?? run.rowIdOf(e);
    if (d['receive'] == true) {
      await StockService(run.db).receive(
        id: id,
        productId: d['productId']! as String,
        qty: d['qty']! as double,
        unitCost: d['unitCost']! as int,
        docType: e.docType,
        docId: e.docId,
        lineRef: e.lineRef,
        userId: d['userId'] as String?,
        reason: d['reason'] as String?,
      );
      return;
    }
    await StockService(run.db).move(
      id: id,
      productId: d['productId']! as String,
      delta: d['delta']! as double,
      type: d['type']! as String,
      docType: e.docType,
      docId: e.docId,
      lineRef: e.lineRef,
      sourceSaleId: d['sourceSaleId'] as String?,
      reasonCode: d['reasonCode'] as String?,
      userId: d['userId'] as String?,
      reason: d['reason'] as String?,
      unitCost: d['unitCost'] as int?,
      enforce: d['enforce']! as bool,
    );
  }
}
