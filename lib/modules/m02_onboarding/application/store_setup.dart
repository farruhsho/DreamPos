// First-run setup of a local store (SetupScreen «Готово»): the owner, the
// store settings, the optional demo data and `setup_done`, all in ONE
// transaction. Before, every step committed on its own: when the demo staff
// failed (the owner had picked a demo PIN) the owner and the demo catalog
// stayed, `setup_done` was never set, and every retry added another owner
// and another catalog.
import '../../../core/db/database.dart';
import '../../../core/money.dart';
import '../../../core/permissions.dart';
import '../../m01_tenancy/application/org_setup.dart';
import '../../m03_access/domain/auth_service.dart';
import '../data/demo_seed.dart';

/// Creates the local store; returns the owner. Nothing is written when any
/// step throws. [seeder] replaces the demo seeder (tests).
Future<User> createLocalStore(
  AppDatabase db, {
  required String ownerName,
  required String pin,
  required Map<String, String> settings,
  required CurrencyConfig currency,
  bool demo = false,
  DemoSeeder? seeder,
}) {
  // drift turns the transactions of createUser and the seeder into
  // savepoints of this one: a failure anywhere rolls everything back.
  return db.transaction(() async {
    for (final e in settings.entries) {
      await db.setSetting(e.key, e.value);
    }
    // The organization rows of the new store (DB §3.1, E5 G1b) from the
    // settings above, after its owner (the role rows need the organization,
    // E5 G2a).
    final owner = await _owner(db, ownerName.trim(), pin);
    await ensureOrganization(db, ownerUserId: owner.id);
    if (demo) await (seeder ?? DemoSeeder(db, currency: currency)).seed(ownerId: owner.id);
    await db.setSetting('setup_done', '1');
    return owner;
  });
}

/// The owner to finish setup with: a new one, or (only while setup is not
/// done) an active owner with the same name and PIN left by an interrupted
/// setup of an older version, so finishing it does not add a second owner.
Future<User> _owner(AppDatabase db, String name, String pin) async {
  final done = await (db.select(db.settings)..where((s) => s.key.equals('setup_done'))).getSingleOrNull();
  final auth = AuthService(db);
  if (done?.value != '1') {
    // v8 (E5 G2a): the role and the PIN verifier live in the access tables
    for (final u in await auth.usersWithPin(pin)) {
      if (u.name == name && (await auth.records.of(u.id))?.role == Role.owner) return u;
    }
  }
  return auth.createUser(name: name, role: Role.owner, pin: pin);
}
