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
  /// more), the `kind` / `note` columns as in 1.x; the row's document is the
  /// effect's (`doc_type`, `doc_id`, `line_no`; DB §3.5.8, E5 G5) and its id
  /// the effect key (DB §1.9) unless [idPolicy] says otherwise.
  static Effect post({
    required String docType,
    required String docId,
    Object lineRef = 0,
    required String supplierId,
    required String v7Kind,
    required int amount,
    String? userId,
    String? note,
    RowIdPolicy idPolicy = const EffectKeyRowId(),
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
      docType: e.docType,
      docId: e.docId,
      lineNo: e.lineRef is int ? e.lineRef as int : null,
      docLineId: e.lineRef is String ? e.lineRef as String : null,
      userId: d['userId'] as String?,
      note: d['note'] as String?,
    );
  }
}
