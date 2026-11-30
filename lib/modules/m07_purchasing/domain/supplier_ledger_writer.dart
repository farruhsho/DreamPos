// Writer of the supplier journal (MM §5.1 step 4; v7: `supplier_ledger` rows
// and the `suppliers.balance` cache through [SupplierLedgerService.post], the
// single writer of the supplier balance, D-021).
//
// A supplier effect is cache-aware (plan_engine §4.2): the balance after the
// row, the «supplier deleted» refusal and the `effect_done` refusal of a
// legacy id are computed by `post` at apply time, exactly as for the legacy
// services.
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/effects.dart';
import '../../../core/ids/effect_key.dart' show mirrorOf;
import '../../../domain/posting/posting_registry.dart';
import '../../../core/registries/effect_kinds.g.dart' show SupplierLedgerKeyKinds;
import 'supplier_service.dart';

/// Builds supplier effects for posters (data contract of
/// [SupplierLedgerWriter]).
abstract final class SupplierEffects {
  /// One `post`: [amount] signed (positive = the store owes the supplier
  /// more), v7 `kind`/`ref_type`/`ref_id`/`note` columns as today.
  static Effect post({
    required String docType,
    required String docId,
    Object lineRef = 0,
    required String supplierId,
    required String v7Kind,
    required int amount,
    String? refType,
    String? refId,
    String? userId,
    String? note,
    RowIdPolicy idPolicy = const RandomRowId(),
    bool mirror = false,
  }) =>
      Effect(
        journal: EffectJournal.supplier,
        docType: docType,
        docId: docId,
        kind: mirror ? mirrorOf(SupplierLedgerKeyKinds.supplier) : SupplierLedgerKeyKinds.supplier,
        lineRef: lineRef,
        idPolicy: idPolicy,
        data: {
          'supplierId': supplierId,
          'kind': v7Kind,
          'amount': amount,
          'refType': refType,
          'refId': refId,
          'userId': userId,
          'note': note,
        },
      );
}

final class SupplierLedgerWriter implements EffectWriter {
  const SupplierLedgerWriter();

  @override
  EffectJournal get journal => EffectJournal.supplier;

  @override
  Future<void> apply(Effect e, PostingRun run) async {
    final d = e.data;
    await SupplierLedgerService(run.db).post(
      // A random id is made by `post` itself (the legacy call passes none).
      id: e.idPolicy is RandomRowId ? null : run.rowIdOf(e),
      supplierId: d['supplierId']! as String,
      kind: d['kind']! as String,
      amount: d['amount']! as int,
      refType: d['refType'] as String?,
      refId: d['refId'] as String?,
      userId: d['userId'] as String?,
      note: d['note'] as String?,
    );
  }
}
