// Bootstrap and the v7 -> v8 migration on real files (E5 G1b; DB §4.3 P1-P3,
// §4.5; SA ПР-103 F-1/F-2; E5_SCHEMA_FREEZE Р-23, Р-24): the pre-v8 copy, the
// register binding of SharedPreferences, the organization registry written
// after a real migration and used again by a re-migration of the restored
// copy, the refusal of a file of another organization, and a failed migration
// that leaves the v7 file. Temp dirs and fixtures only.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:dreampos/app/bootstrap.dart';
import 'package:dreampos/app/migration_blocked_screen.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/org_registry.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:dreampos/core/money.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../core/db/migration_v8/fixture_loader.dart';
import '../core/db/migration_v8/harness.dart';

void main() {
  tearDownAll(deleteFixtureTempDirs);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late CurrencyConfig saved;
  setUp(() => saved = Money.currency);
  tearDown(() => Money.currency = saved);

  late Directory dir;
  late File file;
  late OrgRegistry registry;
  Future<Directory> backups() async => Directory(p.join(dir.path, 'backups'));

  setUp(() {
    dir = fixtureTempDir();
    file = loadV7Fixture('rich', dir);
    registry = OrgRegistry.inDir(dir);
  });

  Future<Bootstrap> start({V8MigrationInputs Function(V8MigrationInputs i)? edit}) async {
    final check = await checkDatabaseFile(
        dbPath: file.path, backupsDir: backups, migrationEnabled: true, now: DateTime(2026, 12, 1, 9));
    return bootstrap(
      applyRestore: () async => false,
      checkDb: () async => check,
      openDbWith: (i) => AppDatabase(NativeDatabase(file, setup: registerSqlFunctions), edit == null ? i : edit(i)),
      orgRegistry: () async => registry,
      dbPath: () async => file.path,
    );
  }

  void dropSidecars() {
    for (final s in ['-wal', '-shm']) {
      final f = File('${file.path}$s');
      if (f.existsSync()) f.deleteSync();
    }
  }

  test('P2 copy, P3 binding, F-2 entry; a restored pre-v8 copy migrates to the same organization', () async {
    final raw = sql.sqlite3.open(file.path, mode: sql.OpenMode.readOnly);
    final register =
        raw.select('SELECT id FROM registers WHERE deleted_at IS NULL ORDER BY id LIMIT 1').single['id'] as String;
    raw.dispose();
    SharedPreferences.setMockInitialValues({'register_id': register});

    final boot = await start();
    expect(boot.blocked, isFalse, reason: '${boot.block} ${boot.diagnostics}');
    final db = boot.db!;
    final org = (await rows(db, 'SELECT id FROM organizations')).single['id'];
    expect((await rows(db, "SELECT value FROM device_settings WHERE key = 'register_id'")).single['value'], register);
    final backup = (await rows(db, 'SELECT path, kind FROM backups')).single;
    expect(backup['kind'], 'pre_migration');
    expect(p.basename(backup['path']! as String), 'pre-v8-20261201-090000.sqlite');
    expect((await registry.entryFor(file.path))?.orgId, org);
    await db.close();

    // restore the pre-v8 copy over the file (DB §4.5) and start again
    File(backup['path']! as String).copySync(file.path);
    dropSidecars();
    expect(userVersionOf(file), 7);
    final again = await start();
    expect(again.blocked, isFalse);
    expect((await rows(again.db!, 'SELECT id FROM organizations')).single['id'], org, reason: 'Р-24: the registry id');
    await again.db!.close();
  });

  test('F-1: a v8 file of another organization than its registry entry is not opened', () async {
    SharedPreferences.setMockInitialValues({});
    final boot = await start();
    await boot.db!.close();
    final e = (await registry.entryFor(file.path))!;
    await registry.record(OrgRegistryEntry(
        orgId: '018f0000-0000-7000-8000-0000000000ff',
        dbPath: e.dbPath,
        environment: 'production',
        lastOpenedAt: e.lastOpenedAt));
    final blocked = await start();
    expect(blocked.block, DbBlock.orgMismatch);
    expect(blocked.db, isNull);
  });

  test('a failed migration: blocked with diagnostics, the file is the v7 file', () async {
    final pristine = rawDump(file);
    SharedPreferences.setMockInitialValues({});
    final boot = await start(
        edit: (i) =>
            V8MigrationInputs(orgId: i.orgId, preV8Backup: i.preV8Backup, failAt: 'M9', now: () => DateTime(2026)));
    expect(boot.block, DbBlock.migrationFailed);
    expect(boot.diagnostics, contains('migration_failed'));
    expect(boot.diagnostics, contains('M9'));
    expectValidV7(file, pristine, (a, b, r) => expect(a, b, reason: r));
    expect(await registry.entries(), isEmpty);
  });

  testWidgets('the blocked screen: title, diagnostics to copy, Exit', (tester) async {
    var exited = false;
    await tester.pumpWidget(MigrationBlockedApp(
      uiLocale: 'ru',
      boot: const Bootstrap(
          db: null,
          uiLocale: 'ru',
          restored: false,
          block: DbBlock.migrationFailed,
          fileSchema: '7',
          diagnostics: 'DreamPOS v8 migration failure: migration_failed (level 1)\nstep: M9'),
      onExit: () => exited = true,
    ));
    await tester.pumpAndSettle();
    expect(find.text('Не удалось обновить базу данных. Данные не изменены'), findsOneWidget);
    expect(find.text('Скопировать диагностику'), findsOneWidget);
    await tester.tap(find.text('Выход'));
    expect(exited, isTrue);
  });

  testWidgets('the build without the migration flag says so', (tester) async {
    await tester.pumpWidget(const MigrationBlockedApp(
      uiLocale: 'ru',
      boot: Bootstrap(db: null, uiLocale: 'ru', restored: false, block: DbBlock.migrationDisabled, fileSchema: '7'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Эта сборка ещё не умеет обновлять базу данных'), findsOneWidget);
    expect(find.textContaining('Установите выпущенную версию DreamPOS'), findsOneWidget);
    expect(find.text('Скопировать диагностику'), findsNothing);
    expect(find.byType(Scaffold), findsOneWidget);
  });
}
