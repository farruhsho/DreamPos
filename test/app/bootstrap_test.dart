// Composition root (lib/app/bootstrap.dart): the steps main() ran before E3,
// in the same order, with the platform pieces injected.
import 'dart:io';

import 'package:dreampos/app/bootstrap.dart';
import 'package:dreampos/app/newer_db_screen.dart';
import 'package:dreampos/core/app_version.g.dart';
import 'package:dreampos/core/db/database.dart' show kV8MigrationLevel;
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../helpers.dart';

void main() {
  late CurrencyConfig saved;
  setUp(() => saved = Money.currency);
  tearDown(() => Money.currency = saved);

  test('restore before the database opens, currency and UI language loaded', () async {
    final steps = <String>[];
    final db = memoryDb();
    addTearDown(db.close);
    await db.setSetting('currency_code', 'TJS');
    await db.setSetting('currency_symbol', 'сом.');
    await db.setSetting('currency_decimals', '2');
    SharedPreferences.setMockInitialValues({UiLocaleNotifier.prefsKey: 'uz'});

    final boot = await bootstrap(
      applyRestore: () async {
        steps.add('restore');
        return true;
      },
      openDb: () {
        steps.add('open');
        return db;
      },
    );

    expect(steps, ['restore', 'open']);
    expect(boot.db, same(db));
    expect(boot.restored, isTrue);
    expect(boot.uiLocale, 'uz');
    expect(boot.overrides, hasLength(2));
    expect(Money.currency.code, 'TJS');
    expect(Money.currency.decimals, 2);
    final audit = await db.select(db.auditLog).get();
    expect(audit.map((a) => a.action), contains('backup.restore_applied'));
  });

  test('no restore, no saved language → ru, nothing audited', () async {
    final db = memoryDb();
    addTearDown(db.close);
    SharedPreferences.setMockInitialValues({});
    final boot = await bootstrap(applyRestore: () async => false, openDb: () => db);
    expect(boot.restored, isFalse);
    expect(boot.uiLocale, 'ru');
    expect(Money.currency.code, 'UZS');
    final audit = await db.select(db.auditLog).get();
    expect(audit.map((a) => a.action), isNot(contains('backup.restore_applied')));
  });

  test('a failing preferences store falls back to ru', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final boot = await bootstrap(
      applyRestore: () async => false,
      openDb: () => db,
      prefs: () => Future.error(StateError('no prefs')),
    );
    expect(boot.uiLocale, 'ru');
  });

  group('schema version of the file before drift opens it (bridge 1.9 (1), ПР-134)', () {
    late Directory tmp;
    setUp(() async => tmp = await Directory.systemTemp.createTemp('dreampos_boot'));
    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    /// A database file with `user_version` [v] and one row.
    String dbFile(int v) {
      final path = p.join(tmp.path, 'dreampos.sqlite');
      final c = sql.sqlite3.open(path);
      c.execute('CREATE TABLE t(x TEXT)');
      c.execute("INSERT INTO t VALUES ('kept')");
      c.userVersion = v;
      c.dispose();
      return path;
    }

    Future<Directory> backups() async => Directory(p.join(tmp.path, 'backups'));

    test('newer: blocked, not opened, the file is not written', () async {
      final path = dbFile(kSchemaVersion + 1);
      final before = File(path).readAsBytesSync();
      final check = await checkDatabaseFile(dbPath: path, backupsDir: backups);
      expect(check.state, DbFileState.newer);
      expect(check.userVersion, kSchemaVersion + 1);
      expect(check.backup, isNull);

      var opened = false;
      SharedPreferences.setMockInitialValues({UiLocaleNotifier.prefsKey: 'uz'});
      final boot = await bootstrap(
        applyRestore: () async => false,
        checkDb: () async => check,
        openDb: () {
          opened = true;
          return memoryDb();
        },
      );
      expect(opened, isFalse);
      expect(boot.blocked, isTrue);
      expect(boot.db, isNull);
      expect(boot.newerSchema, kSchemaVersion + 1);
      expect(boot.uiLocale, 'uz');
      expect(File(path).readAsBytesSync(), before, reason: 'no write to the file');
      expect(File('$path-wal').existsSync(), isFalse);
      expect(Directory(p.join(tmp.path, 'backups')).existsSync(), isFalse);
    });

    // E5 G1b (Р-23, Р-26): was «older: copied to auto-before-migration»; an
    // older file is copied to pre-v8-<ts>.sqlite (never pruned) when the
    // build migrates, and neither copied nor opened when it does not.
    test('older + build.e5_migration: copied to pre-v8 before drift opens it', () async {
      final path = dbFile(kSchemaVersion - 1);
      final check = await checkDatabaseFile(
          dbPath: path, backupsDir: backups, now: DateTime(2026, 12, 1, 9, 0, 1), migrationEnabled: true);
      expect(check.state, DbFileState.older);
      expect(p.basename(check.backup!.path), 'pre-v8-20261201-090001.sqlite');
      final copy = sql.sqlite3.open(check.backup!.path, mode: sql.OpenMode.readOnly);
      addTearDown(copy.dispose);
      expect(copy.userVersion, kSchemaVersion - 1);
      expect(copy.select('SELECT x FROM t').single['x'], 'kept');

      final db = memoryDb();
      addTearDown(db.close);
      SharedPreferences.setMockInitialValues({});
      final boot = await bootstrap(applyRestore: () async => false, checkDb: () async => check, openDb: () => db);
      expect(boot.blocked, isFalse);
      expect(boot.migrationBackup?.path, check.backup!.path);
      final audit = await db.select(db.auditLog).get();
      expect(audit.where((a) => a.action == 'backup.auto').single.details, p.basename(check.backup!.path));
    });

    test('older without build.e5_migration: not copied, not opened, not written (Р-26)', () async {
      final path = dbFile(kSchemaVersion - 1);
      final before = File(path).readAsBytesSync();
      final check = await checkDatabaseFile(dbPath: path, backupsDir: backups);
      expect(check.state, DbFileState.migrationDisabled);
      var opened = false;
      SharedPreferences.setMockInitialValues({});
      final boot = await bootstrap(
          applyRestore: () async => false,
          checkDb: () async => check,
          openDb: () {
            opened = true;
            return memoryDb();
          });
      expect(opened, isFalse);
      expect(boot.block, DbBlock.migrationDisabled);
      expect(boot.fileSchema, '${kSchemaVersion - 1}');
      expect(File(path).readAsBytesSync(), before);
      expect(Directory(p.join(tmp.path, 'backups')).existsSync(), isFalse);
    });

    test('older, too little free space (P1): nothing copied, not opened', () async {
      final path = dbFile(kSchemaVersion - 1);
      final check = await checkDatabaseFile(
          dbPath: path, backupsDir: backups, migrationEnabled: true, freeSpace: (_) => 10);
      expect(check.state, DbFileState.diskSpace);
      expect(check.needBytes, (File(path).lengthSync() * migrationSpaceFactor).ceil());
      expect(Directory(p.join(tmp.path, 'backups')).existsSync(), isFalse);
      SharedPreferences.setMockInitialValues({});
      final boot = await bootstrap(applyRestore: () async => false, checkDb: () async => check);
      expect(boot.block, DbBlock.diskSpace);
    });

    test('a v8 file of a higher migration level is newer', () async {
      final path = p.join(tmp.path, 'dreampos.sqlite');
      final c = sql.sqlite3.open(path);
      c.execute('CREATE TABLE sync_state (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      c.execute("INSERT INTO sync_state VALUES ('schema_v8_level', '${kV8MigrationLevel + 1}')");
      c.userVersion = kSchemaVersion;
      c.dispose();
      final before = File(path).readAsBytesSync();
      final check = await checkDatabaseFile(dbPath: path, backupsDir: backups);
      expect(check.state, DbFileState.newer);
      expect(check.level, kV8MigrationLevel + 1);
      SharedPreferences.setMockInitialValues({});
      final boot = await bootstrap(applyRestore: () async => false, checkDb: () async => check);
      expect(boot.block, DbBlock.newer);
      expect(boot.fileSchema, '$kSchemaVersion.${kV8MigrationLevel + 1}');
      expect(File(path).readAsBytesSync(), before);
    });

    test('equal or missing: nothing copied, opened as before', () async {
      expect((await checkDatabaseFile(dbPath: p.join(tmp.path, 'none.sqlite'), backupsDir: backups)).state,
          DbFileState.missing);
      final path = dbFile(kSchemaVersion);
      final check = await checkDatabaseFile(dbPath: path, backupsDir: backups);
      expect([check.state, check.backup], [DbFileState.current, isNull]);
      expect(Directory(p.join(tmp.path, 'backups')).existsSync(), isFalse);
      final db = memoryDb();
      addTearDown(db.close);
      SharedPreferences.setMockInitialValues({});
      final boot = await bootstrap(applyRestore: () async => false, checkDb: () async => check, openDb: () => db);
      expect(boot.db, same(db));
    });

    test('a damaged file is opened as before (drift decides)', () async {
      final path = p.join(tmp.path, 'broken.sqlite');
      File(path).writeAsStringSync('garbage, not a database ' * 50);
      final check = await checkDatabaseFile(dbPath: path, backupsDir: backups);
      expect(check.state, DbFileState.unreadable);
    });

    testWidgets('the blocking screen offers only Exit', (tester) async {
      var exited = false;
      await tester.pumpWidget(NewerDatabaseApp(uiLocale: 'ru', fileSchema: 9, onExit: () => exited = true));
      await tester.pumpAndSettle();
      expect(find.text('База создана более новой версией DreamPOS'), findsOneWidget);
      expect(find.textContaining('(схема v9), а установлена версия $kAppVersion (схема v$kSchemaVersion)'), findsOneWidget);
      await tester.tap(find.text('Выход'));
      expect(exited, isTrue);
    });
  });
}
