// Composition root (lib/app/bootstrap.dart): the steps main() ran before E3,
// in the same order, with the platform pieces injected.
import 'dart:io';

import 'package:dreampos/app/bootstrap.dart';
import 'package:dreampos/app/newer_db_screen.dart';
import 'package:dreampos/core/app_version.g.dart';
import 'package:dreampos/core/db/database.dart' show AppDatabase;
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/platform/subscription.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart' show SyncKeys;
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
    expect(boot.overrides, hasLength(3));
    expect(Money.currency.code, 'TJS');
    expect(Money.currency.decimals, 2);
    final audit = await db.select(db.auditLog).get();
    expect(audit.map((a) => a.action), contains('backup.restore_applied'));
    // R1: store barcodes wait for the restored file's next sync.
    expect(await db.getSetting(AppDatabase.restoredUnsyncedSettingKey), '1');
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

  test('the stored sync status (the store, its subscription) is read before the first frame', () async {
    final db = memoryDb();
    addTearDown(db.close);
    SharedPreferences.setMockInitialValues({});
    final fetched = DateTime.utc(2026, 12, 7, 9);
    for (final (k, v) in [
      (SyncKeys.connected, '1'),
      (SyncKeys.storeId, 'st'),
      (SyncKeys.storeName, 'Мобайл'),
      (
        SyncKeys.subscription,
        CachedSubscription(
                storeId: 'st',
                subscription: const StoreSubscription(tariff: Tariff.pilot, features: {SubFeature.phoneShop: true}),
                fetchedAt: fetched)
            .encode()
      ),
    ]) {
      await db.customStatement('INSERT INTO sync_state (key, value) VALUES (?, ?)', [k, v]);
    }
    final boot = await bootstrap(applyRestore: () async => false, openDb: () => db);
    final st = boot.syncStatus!;
    expect(st.storeId, 'st');
    expect(st.storeName, 'Мобайл');
    expect(st.configured, isTrue);
    expect(st.subscription!.subscription!.feature(SubFeature.phoneShop), isTrue);
    expect(st.clockMark, fetched, reason: 'no stored mark: the time of the read');
    expect(await db.select(db.syncState).get(), hasLength(4), reason: 'read only, nothing written');

    final empty = memoryDb();
    addTearDown(empty.close);
    final none = (await bootstrap(applyRestore: () async => false, openDb: () => empty)).syncStatus!;
    expect(none.configured, isFalse);
    expect(none.subscription, isNull);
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

    test('older: copied to auto-before-migration before drift opens it', () async {
      final path = dbFile(kSchemaVersion - 1);
      final check = await checkDatabaseFile(dbPath: path, backupsDir: backups, now: DateTime(2026, 12, 1, 9, 0, 1));
      expect(check.state, DbFileState.older);
      expect(p.basename(check.backup!.path),
          'auto-before-migration-v${kSchemaVersion - 1}-to-$kAppVersion-20261201-090001.sqlite');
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
