// First-run setup of a local store (SetupScreen «Готово»): the owner, the
// store settings, the optional demo data and `setup_done`, all in ONE
// transaction. Before, every step committed on its own: when the demo staff
// failed (the owner had picked a demo PIN) the owner and the demo catalog
// stayed, `setup_done` was never set, and every retry added another owner
// and another catalog. A catalog such a run left behind is completed by the
// seeder, not inserted again (see DemoSeeder).
import 'package:drift/drift.dart';

import '../../../core/db/database.dart';
import '../../../core/money.dart';
import '../../../core/permissions.dart';
import '../../m03_access/domain/auth_service.dart';
import '../../m03_access/domain/pin.dart';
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
    final owner = await _owner(db, ownerName.trim(), pin);
    for (final e in settings.entries) {
      await db.setSetting(e.key, e.value);
    }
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
  if (done?.value != '1') {
    final owners = await (db.select(db.users)
          ..where((u) => u.role.equals(Role.owner.name) & u.deletedAt.isNull() & u.isActive.equals(true)))
        .get();
    for (final u in owners) {
      if (u.name == name && PinHasher.verify(pin, u.pinSalt, u.pinHash)) return u;
    }
  }
  return AuthService(db).createUser(name: name, role: Role.owner, pin: pin);
}
