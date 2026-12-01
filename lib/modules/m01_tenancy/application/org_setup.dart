// Organization of a new store (E5 G1b): what the setup wizard calls after it
// wrote the store settings (lib/features/onboarding/setup_screen.dart). The
// rows come from OrgFactory (DB §3.1, the formulas of migration step M2).
import '../../../core/db/database.dart';
import '../data/org_factory.dart';

/// Creates the organization rows of this file unless it has them.
Future<void> ensureOrganization(AppDatabase db, {required String ownerUserId}) async {
  await OrgFactory(db).ensure(ownerUserId: ownerUserId);
}
