// I-2b (plan_invariants §1, the v7 shadow of SA §11.2 I-2 clause 2): the
// expected cash stored when a shift was closed equals what the shift report
// recomputes from the shift's documents now. Registered by the composition
// root (lib/app/posting_setup.dart); core cannot call ShiftService.
//
// A cash document posted into a shift after its close would break it: the
// screens pass the current open shift only, but ReturnPoster, VoidPoster
// and DebtPaymentPoster accept a closed shift id from a direct caller
// (OQ-E4-36).
import 'package:drift/drift.dart';

import '../../../core/db/database.dart';
import '../../../core/db/invariants.dart';
import 'shift_service.dart';

final class ShiftCashInvariant extends Invariant {
  const ShiftCashInvariant();

  @override
  String get id => 'I-2b';

  @override
  String get doc => 'SA §11.2 I-2 (expected cash at close, D-010)';

  @override
  Future<List<InvariantViolation>> check(AppDatabase db) async {
    final out = <InvariantViolation>[];
    final svc = ShiftService(db);
    final closed = await (db.select(db.shifts)
          ..where((s) => s.status.equals('closed') & s.expectedCash.isNotNull() & s.deletedAt.isNull()))
        .get();
    for (final s in closed) {
      final now = (await svc.report(s.id)).expectedCash;
      if (now != s.expectedCash) {
        out.add(InvariantViolation(id, 'shifts', s.id, 'expected_cash at close ${s.expectedCash}, report now $now'));
      }
    }
    return out;
  }
}
