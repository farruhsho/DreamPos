// Writer of the customer journal (MM §5.1 step 4; v7: `customer_ledger` rows
// and the `customers` caches, D-005). The one place where documents of M08,
// M09 and M12 write a customer's debt and bonus (plan_engine §12.1, §12.4).
//
// v7 effects keep today's rows: the ledger row is built by the poster exactly
// as its service built it (v7 `kind`, amount, balance_after, ref, shift,
// method, due date, note, timestamps); its id follows the effect's
// [RowIdPolicy] (random, or the command id of a debt payment). The cache
// write ([cacheKind]) is the single `customers` UPDATE that today follows the
// ledger rows, with the same columns.
import 'package:drift/drift.dart';

import '../../../core/db/database.dart';
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/effects.dart';
import '../../../domain/posting/posting_registry.dart';
import '../../m10_crm/domain/customer_caches.dart';

/// Builds customer effects for posters (data contract of
/// [CustomerLedgerWriter]).
abstract final class CustomerEffects {
  /// One `customer_ledger` row; when [row] has no id, [idPolicy] gives it.
  static Effect ledger({
    required String docType,
    required String docId,
    required String kind,
    Object lineRef = 0,
    required CustomerLedgerCompanion row,
    RowIdPolicy idPolicy = const RandomRowId(),
  }) =>
      Effect(
        journal: EffectJournal.customer,
        docType: docType,
        docId: docId,
        kind: kind,
        lineRef: lineRef,
        idPolicy: idPolicy,
        data: {'row': row},
      );

  /// The caches of [customerId] after the ledger rows of the document.
  static Effect caches({
    required String docType,
    required String docId,
    required String customerId,
    required CustomersCompanion values,
    bool markDirty = false,
  }) =>
      Effect(
        journal: EffectJournal.customer,
        docType: docType,
        docId: docId,
        kind: cacheKind,
        lineRef: 0,
        data: {'customerId': customerId, 'values': values, 'markDirty': markDirty},
      );
}

final class CustomerLedgerWriter implements EffectWriter {
  const CustomerLedgerWriter();

  @override
  EffectJournal get journal => EffectJournal.customer;

  @override
  Future<void> apply(Effect e, PostingRun run) async {
    final db = run.db;
    if (e.isCache) {
      final id = e.data['customerId']! as String;
      await writeCustomerCaches(db, id, e.data['values']! as CustomersCompanion);
      if (e.data['markDirty'] == true) await db.markDirty('customers', id);
      return;
    }
    final row = e.data['row']! as CustomerLedgerCompanion;
    await db.into(db.customerLedger).insert(row.id.present ? row : row.copyWith(id: Value(run.rowIdOf(e))));
  }
}
