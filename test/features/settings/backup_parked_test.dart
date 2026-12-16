// CANON §22 #11 (ROADMAP §7.1 row 11, W40): the parked receipts live in
// `parked_carts.json` next to the DB, go into a backup as
// `<backup>.parked.json` and come back with a restore on the next start
// (DbLocation.applyPendingRestore). An old backup without the file keeps
// the current list; a damaged file gives an empty list, never a crash.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/app_version.g.dart' show kSchemaVersion;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/db_location.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart';
import 'package:dreampos/modules/m22_data/application/backup_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';

Product _p(String id) => Product(
      id: id,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      name: 'Товар $id',
      unit: 'pcs',
      price: 1000,
      costPrice: 0,
      vatPercent: 0,
      trackStock: true,
      allowNegativeStock: false,
      stockQty: 10,
      minStock: 0,
      warrantyMonths: 0,
      isActive: true,
      isFavorite: false,
    );

void main() {
  late Fixture f;
  late Directory tmp;
  late BackupService svc;
  late String dbPath;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
    f = await Fixture.create();
    tmp = await Directory.systemTemp.createTemp('dreampos_backup_parked');
    dbPath = p.join(tmp.path, 'appdata', DbLocation.fileName);
    Directory(p.dirname(dbPath)).createSync(recursive: true);
    svc = BackupService(f.db, () async => tmp, dbPath: () async => dbPath);
  });
  tearDown(() async {
    await f.db.close();
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  /// A till (app start) reading the parked receipts next to [dbPath].
  ProviderContainer till() {
    final c = ProviderContainer(overrides: [
      parkedCartsFileProvider.overrideWithValue(() async => DbLocation.parkedFileFor(dbPath).path),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  Future<ParkedCart> park(ProviderContainer c, String productId, String note) async {
    c.read(cartProvider.notifier).addProduct(_p(productId));
    await c.read(parkedCartsProvider.future);
    final parked = await c.read(parkedCartsProvider.notifier).park(c.read(cartProvider), note: note);
    c.read(cartProvider.notifier).clear();
    return parked;
  }

  Future<List<String?>> notes(ProviderContainer c) async =>
      [for (final x in await c.read(parkedCartsProvider.future)) x.note];

  test('the parked file is next to the DB; backup → restore brings the parked receipts back (W40)', () async {
    expect((await svc.parkedFile()).path, p.join(p.dirname(dbPath), 'parked_carts.json'));
    final c1 = till();
    final first = await park(c1, 'a', 'Покупатель в синем');
    final b = await svc.create(now: DateTime(2026, 11, 24, 10, 30));
    expect(p.basename(svc.backupParkedFile(b).path), 'dreampos-20261124-1030.parked.json');
    expect(svc.backupParkedFile(b).readAsStringSync(), contains('Покупатель в синем'));
    expect((await svc.list()).map((x) => x.name), ['dreampos-20261124-1030.sqlite']);

    // after the backup: the receipt is taken, another one parked
    await c1.read(parkedCartsProvider.notifier).take(first.id);
    await park(c1, 'b', 'Позже');

    await svc.stageRestore(b);
    expect((await svc.pendingParkedFile()).existsSync(), isTrue);
    expect(await DbLocation.applyPendingRestore(now: DateTime(2026, 11, 25), databasePath: dbPath), isTrue);
    expect((await svc.pendingParkedFile()).existsSync(), isFalse);
    final aside = Directory(p.dirname(dbPath))
        .listSync()
        .whereType<File>()
        .where((x) => p.basename(x.path).startsWith('parked_carts.json.before-restore-'))
        .toList();
    expect(aside, hasLength(1), reason: 'the current list is moved aside, never deleted');
    expect(aside.single.readAsStringSync(), contains('Позже'));

    final c2 = till(); // the next start
    final back = await c2.read(parkedCartsProvider.future);
    expect(back.map((x) => x.note), ['Покупатель в синем']);
    expect(back.single.id, first.id);
    expect(back.single.cart.lines.single.productId, 'a');
  });

  test('an old backup without the parked file restores the DB and keeps the current list', () async {
    final old = await svc.create(now: DateTime(2026, 1, 2, 3, 4));
    svc.backupParkedFile(old).deleteSync(); // made before Э0
    await park(till(), 'a', 'Текущий');
    // a leftover staged file from an earlier attempt is dropped
    (await svc.pendingParkedFile()).writeAsStringSync('[]');
    await svc.stageRestore(old);
    expect((await svc.pendingParkedFile()).existsSync(), isFalse);
    expect(await DbLocation.applyPendingRestore(databasePath: dbPath), isTrue);
    expect(await notes(till()), ['Текущий']);
  });

  test('a backup with no parked receipts restores an empty list', () async {
    final b = await svc.create(now: DateTime(2026, 1, 2, 3, 4));
    expect(svc.backupParkedFile(b).readAsStringSync(), '[]');
    await park(till(), 'a', 'После копии');
    await svc.stageRestore(b);
    await DbLocation.applyPendingRestore(databasePath: dbPath);
    expect(await notes(till()), isEmpty);
  });

  test('a damaged parked file gives an empty list, no crash; the till parks again', () async {
    DbLocation.parkedFileFor(dbPath).writeAsStringSync('{not json');
    final c = till();
    expect(await c.read(parkedCartsProvider.future), isEmpty);
    await park(c, 'a', 'Новый');
    expect(await notes(till()), ['Новый']);
    // a damaged file in a backup is restored as is and read as empty
    final b = await svc.create(now: DateTime(2026, 1, 2, 3, 4));
    svc.backupParkedFile(b).writeAsStringSync('[{"id": 1}]');
    await svc.stageRestore(b);
    await DbLocation.applyPendingRestore(databasePath: dbPath);
    expect(await till().read(parkedCartsProvider.future), isEmpty);
  });

  test('cancel and delete clean up the parked files', () async {
    await park(till(), 'a', 'x');
    final b = await svc.create(now: DateTime(2026, 1, 2, 3, 4));
    await svc.stageRestore(b);
    await svc.cancelPendingRestore();
    expect((await svc.pendingParkedFile()).existsSync(), isFalse);
    await svc.delete(b);
    expect(svc.backupParkedFile(b).existsSync(), isFalse);
    expect(DbLocation.parkedFileFor(dbPath).existsSync(), isTrue, reason: 'the live list is untouched');
  });

  test('a staged parked file without a DB to restore is a leftover', () async {
    (await svc.pendingParkedFile()).writeAsStringSync('[]');
    expect(await DbLocation.applyPendingRestore(databasePath: dbPath), isFalse);
    expect((await svc.pendingParkedFile()).existsSync(), isFalse);
  });

  // ------------------------------------------------ audit 2026-12-13 fixes

  /// [f] with `PRAGMA user_version` set to [v] (bytes 60..63 of the header).
  void setUserVersion(File f, int v) {
    final bytes = f.readAsBytesSync();
    bytes.setRange(60, 64, [(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff]);
    f.writeAsBytesSync(bytes, flush: true);
  }

  test('a backup of a newer DreamPOS is refused before staging (the till would stay locked)', () async {
    final b = await svc.create(now: DateTime(2026, 12, 1, 9));
    expect(await DbLocation.sqliteUserVersion(b.file), kSchemaVersion);
    setUserVersion(b.file, kSchemaVersion + 1);
    expect(await DbLocation.sqliteUserVersion(b.file), kSchemaVersion + 1);
    await expectLater(svc.stageRestore(b), throwsA(predicate((e) => '$e'.contains('v${kSchemaVersion + 1}'))));
    expect(await svc.hasPendingRestore(), isFalse);
  });

  test('a newer database staged by hand is not applied: the current data stays', () async {
    final b = await svc.create(now: DateTime(2026, 12, 1, 9));
    File(dbPath).writeAsBytesSync(b.file.readAsBytesSync()); // the live DB
    final staged = File('$dbPath.restore');
    b.file.copySync(staged.path);
    setUserVersion(staged, kSchemaVersion + 1);
    expect(await DbLocation.applyPendingRestore(now: DateTime(2026, 12, 2), databasePath: dbPath), isFalse);
    expect(File(dbPath).existsSync(), isTrue);
    expect(staged.existsSync(), isFalse);
    expect(Directory(p.dirname(dbPath)).listSync().map((e) => p.basename(e.path)),
        contains(startsWith('${DbLocation.fileName}.newer-restore-')));
  });

  test('daily automatic backups keep the newest ones; backups made by hand stay', () async {
    final manual = await svc.create(now: DateTime(2026, 11, 1, 9));
    for (var d = 1; d <= BackupService.dailyBackupKeep + 2; d++) {
      await svc.create(now: DateTime(2026, 11, d, 23), daily: true);
    }
    final names = (await svc.list()).map((b) => b.name).toList();
    expect(names.where(isDailyBackupName), hasLength(BackupService.dailyBackupKeep));
    expect(names, isNot(contains('auto-daily-20261101-230000.sqlite')));
    expect(names, contains('auto-daily-20261116-230000.sqlite'));
    expect(names, contains(manual.name));
    // their photo folders and parked lists went with them
    expect(File(p.join((await svc.backupsDir()).path, 'auto-daily-20261101-230000.parked.json')).existsSync(), isFalse);
  });
}

