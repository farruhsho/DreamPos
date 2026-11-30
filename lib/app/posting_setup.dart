// Composition root of the posting kernel (MM §8.3 «регистрации ядра»): the
// one place that hands module implementations to lib/domain/posting. Used by
// bootstrap.dart for the app and by test/flutter_test_config.dart for tests,
// so both run the same wiring.
import '../core/db/database.dart';
import '../domain/posting/posting_guard.dart';
import '../domain/posting/posting_registry.dart';
import '../modules/m03_access/domain/permission_guard.dart';

/// The posting registry of [db]: M03 PermissionGuard as the permission
/// guard (its transaction also restores approval grants consumed by a
/// failed command), the tariff/period/register stubs, and the journal
/// writers. No document type is posted through the engine yet, so no writer
/// is registered; each one joins with the first document type that needs it
/// (plan_engine §13.4).
PostingRegistry registerPosting(AppDatabase db) {
  final permission = PermissionGuard.forDb(db);
  return PostingRegistry(
    guards: GuardChain(permission: permission),
    transaction: permission.transaction,
  );
}

/// Installs [registerPosting] as the registry factory.
void installPosting() => PostingRegistry.defaultFactory = registerPosting;
