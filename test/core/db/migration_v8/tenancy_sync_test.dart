// E5 G1b beyond the framework: SQL functions and ids (DB §1.1, E5_SCHEMA_FREEZE
// §5), settings scopes (DB §3.1.7, Р-33), OrgFactory, determinism of two
// registers (DB §4.1 п. 4, §4.6), the cloud pause of a migrated connected file
// (Р-4, Р-20, DB §4.7 п. 5), the rehearsal without side effects (§4
// «Репетиция»), the pre-v8 copy (Р-23) and the organization registry (Р-24).
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/migration/v8/sqlite3_sql.dart' show runV8OnConnection;
import 'package:dreampos/core/db/org_registry.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:dreampos/core/db/sync_tables.dart';
import 'package:dreampos/core/ids/effect_key.dart';
import 'package:dreampos/core/registries/settings_keys.g.dart';
import 'package:dreampos/modules/m01_tenancy/data/org_factory.dart';
import 'package:dreampos/modules/m22_data/application/backup_service.dart';
import 'package:dreampos/modules/m22_data/application/migration_rehearsal.dart';
import 'package:dreampos/modules/m22_data/data/firebase_transport.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:uuid/uuid.dart';

import '../../../helpers.dart';
import 'fixture_loader.dart';
import 'harness.dart';

const _ns = EffectKeyFormat.namespace;

/// The synced rows of a closed file (synced tables + settings).
Map<String, List<String>> _synced(File f) {
  final all = rawDump(f);
  final out = {for (final t in [...syncedTables, settingsTable]) t: all[t] ?? const <String>[]};
  // E5 G2b: the audit journal and the conflicts are rows of the device that
  // wrote them (its id is in their id, chain and hash); compared without the
  // device: the v7 history (same order, actions, users, text) and the
  // conflicts (kind, entity, details, status). The migration's own audit
  // rows (UUID v7, real time, Р-32) are left out.
  List<String> without(String t, Set<String> cols, bool Function(Map<String, Object?>) keep) => [
        for (final r in out[t]!)
          if (keep(jsonDecode(r) as Map<String, Object?>))
            jsonEncode({...(jsonDecode(r) as Map<String, Object?>)}..removeWhere((k, _) => cols.contains(k))),
      ]..sort();
  out['audit_log'] = without('audit_log', {'id', 'device_id', 'device_code', 'prev_hash', 'hash'},
      (r) => r['legacy_seq'] != null);
  out['sync_conflicts'] = without('sync_conflicts', {'id', 'detected_by_device'}, (_) => true);
  return out;
}

void main() {
  tearDownAll(deleteFixtureTempDirs);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('SQL functions (E5_SCHEMA_FREEZE §5, DB §1.1)', () {
    late sql.Database raw;
    setUp(() => raw = sql.sqlite3.openInMemory()..let(registerSqlFunctions));
    tearDown(() => raw.dispose());
    Object? one(String q, [List<Object?> a = const []]) => raw.select(q, a).single.values.single;

    test('dp_uuid5 = the Dart ids (natural, migration, effect key, reversal)', () {
      expect(one('SELECT dp_uuid5(?)', ['v8:branch:main:org-1']), v8MigrationId('branch:main:org-1'));
      expect(one('SELECT dp_uuid5(?)', ['user_role:u1:r1:*']), naturalId('user_role', ['u1', 'r1', null]));
      expect(one('SELECT dp_uuid5(?)', ['goods_receipts:g1:stock:2']),
          effectKey('goods_receipts', 'g1', 'stock', 2));
      expect(one('SELECT dp_uuid5(?)', ['reversal:goods_receipts:g1']), reversalId('goods_receipts', 'g1'));
      expect(one('SELECT dp_uuid5(?)', ['receipt_reversal:i1']), legacyEffectId('receipt_reversal', 'i1'));
      expect(const Uuid().v5(_ns, 'x'), uuid5Of('x'));
      expect(one('SELECT dp_uuid5(NULL)'), isNull);
    });

    test('dp_effect_id = effectKey (V10)', () {
      expect(one("SELECT dp_effect_id('goods_receipts', 'g1', 'stock', 3)"),
          effectKey('goods_receipts', 'g1', 'stock', 3));
      expect(one("SELECT dp_effect_id('sales', 's1', 'sale.pay', 'line-x')"), effectKey('sales', 's1', 'sale.pay', 'line-x'));
    });

    test('dp_norm = normKey on Cyrillic and Uzbek Latin', () {
      for (final s in ['  кола  ZERO  0,5 л ', "O‘zbek  tili", 'ёлка', '\tABC\n def ']) {
        expect(one('SELECT dp_norm(?)', [s]), normKey(s));
      }
      expect(normKey('  кола  zero '), 'КОЛА ZERO');
    });

    test('key shapes cannot collide (DB §1.1)', () {
      // a natural-key entity is never a document table, a legacy kind, v8 or reversal
      for (final e in ['pin', 'spin', 'batch', 'serial', 'mark', 'user_role', 'role_perm', 'user_perm', 'branch_setting',
        'approval', 'prod_sup']) {
        expect(DocTypes.documents.contains(e) || LegacyEffectKinds.all.contains(e) || e == 'v8' || e == 'reversal',
            isFalse, reason: e);
      }
      final ids = {
        v8MigrationId('branch:main:x'),
        naturalId('branch', ['main', 'x']),
        uuid5Of('reversal:branch:main'),
        effectKey('goods_receipts', 'x', 'stock', 0),
      };
      expect(ids, hasLength(4));
      expect(() => naturalId('Bad-Entity', ['x']), throwsArgumentError);
    });

    test('newId() is a UUID v7', () {
      final id = newId();
      expect(id[14], '7');
      expect(id, hasLength(36));
    });
  });

  group('settings scopes (DB §3.1.7, Р-33)', () {
    test('device-local keys live in device_settings; the others in settings', () async {
      final db = memoryDb();
      addTearDown(db.close);
      await db.setSetting('device_code', 'A');
      await db.setSetting('sync_own_shifts', 's1');
      await db.setSetting('store_name', 'Shop');
      expect(await db.getSetting('device_code'), 'A');
      expect((await rows(db, "SELECT value FROM device_settings WHERE key = 'device_code'")).single['value'], 'A');
      expect(await rows(db, "SELECT * FROM settings WHERE key IN ('device_code', 'sync_own_shifts')"), isEmpty);
      expect((await db.allSettings())['store_name'], 'Shop');
      expect((await db.watchSettings().first)['device_code'], 'A');
      await db.deleteSetting('sync_own_shifts');
      expect(await db.getSetting('sync_own_shifts'), isNull);
    });

    test('the settings triggers have no key filter any more; device_settings has none', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final trg = (await rows(db, "SELECT sql FROM sqlite_master WHERE name = 'trg_sync_settings_ins'")).single['sql']!
          as String;
      expect(trg, isNot(contains('NOT IN')));
      expect(await rows(db, "SELECT 1 FROM sqlite_master WHERE type = 'trigger' AND tbl_name = 'device_settings'"),
          isEmpty);
    });

    test('the registry: scopes, prefixes and defaults', () {
      expect(SettingKeyRegistry.scopes['device_code'], SettingScope.device);
      expect(SettingKeyRegistry.scopes['receipt_footer'], SettingScope.branch);
      expect(SettingKeyRegistry.defaults['parked_cart_ttl_days'], '7');
      for (final k in v7LocalSettingKeys) {
        expect(isLocalSettingKey(k), isTrue, reason: k);
      }
      expect(isLocalSettingKey('printer_name'), isTrue);
      expect(isLocalSettingKey('store_name'), isFalse);
    });
  });

  group('OrgFactory (the M2 rows of a new organization)', () {
    test('memoryDb has the test organization; ensure is idempotent', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final o = (await OrgFactory(db).current())!;
      expect(o.orgId, testOrgId);
      expect(o.branchId, v8MigrationId('branch:main:$testOrgId'));
      expect((await OrgFactory(db).ensure()).orgId, testOrgId);
      expect((await rows(db, 'SELECT COUNT(*) AS n FROM warehouses')).single['n'], 2);
      expect(await rows(db, 'SELECT * FROM sync_outbox'), isEmpty, reason: 'seeded without outbox rows');
    });

    test('a register created after the organization belongs to its branch and floor', () async {
      final db = memoryDb();
      addTearDown(db.close);
      await db.into(db.registers).insert(RegistersCompanion.insert(id: 'r0', name: 'R0'));
      final o = (await OrgFactory(db).current())!;
      // registers of the settings screen
      final r = (await rows(db, 'SELECT branch_id FROM registers WHERE id = ?', ['r0'])).single;
      expect(r['branch_id'], isNull);
      final fresh = AppDatabase(NativeDatabase.memory(setup: registerSqlFunctions));
      addTearDown(fresh.close);
      await fresh.into(fresh.registers).insert(RegistersCompanion.insert(id: 'r1', name: 'R1'));
      await fresh.setSetting('currency_code', 'KGS');
      final made = await OrgFactory(fresh).ensure(ownerUserId: null, at: 100);
      final reg = (await rows(fresh, 'SELECT branch_id, warehouse_id FROM registers')).single;
      expect(reg, {'branch_id': made.branchId, 'warehouse_id': made.warehouseId});
      expect((await rows(fresh, 'SELECT country_code FROM organizations')).single['country_code'], 'KG');
      expect(o.orgId, isNot(made.orgId));
    });
  });

  group('determinism (DB §4.1 п. 4): two registers of one shop', () {
    test('connected fixture as registers A and B: the synced rows differ only in the own device rows', () async {
      final dir = fixtureTempDir();
      final a = loadV7Fixture('connected', dir);
      final b = File(p.join(dir.path, 'b.sqlite'));
      a.copySync(b.path);
      final raw = sql.sqlite3.open(b.path);
      raw.execute("UPDATE sync_state SET value = 'b0000000-0000-4000-8000-00000000000b' WHERE key = 'device_id'");
      raw.execute("UPDATE settings SET value = 'B' WHERE key = 'device_code'");
      raw.dispose();
      for (final f in [a, b]) {
        final db = openWith(f, fixtureInputs(orgId: null));
        expect(await openError(db), isNull);
        await db.close();
      }
      final da = _synced(a);
      final db2 = _synced(b);
      for (final t in da.keys) {
        if (t == 'devices') continue;
        expect(jsonEncode(db2[t]), jsonEncode(da[t]), reason: t);
      }
      expect(da['devices'], hasLength(1));
      expect(db2['devices'], hasLength(1));
      expect(da['devices'], isNot(db2['devices']));
      // the organization of a connected file is its cloud store (Р-24)
      final org = jsonDecode(da['organizations']!.single) as Map;
      expect(org['id'], '9ce4fd8b-cd08-40ce-99b3-3676eb7f1bad');
    });

    test('standalone fixture, two copies with the injected org id: identical synced rows', () async {
      final dir = fixtureTempDir();
      final a = loadV7Fixture('rich', dir);
      final b = File(p.join(dir.path, 'b.sqlite'));
      a.copySync(b.path);
      for (final f in [a, b]) {
        final db = openWith(f, fixtureInputs());
        expect(await openError(db), isNull);
        await db.close();
      }
      expect(jsonEncode(_synced(b)), jsonEncode(_synced(a)));
    });
  });

  group('connected file after the migration (Р-4, Р-20, OQ-E5-08/09)', () {
    test('v8_epoch = pending, the outbox is kept, push and pull are no-ops', () async {
      final f = loadV7Fixture('connected');
      final before = rawDump(f)['sync_outbox']!;
      final db = openWith(f, fixtureInputs());
      expect(await openError(db), isNull);
      addTearDown(db.close);
      expect((await rows(db, "SELECT value FROM sync_state WHERE key = 'v8_epoch'")).single['value'], 'pending');
      final after = [for (final r in await rows(db, 'SELECT * FROM sync_outbox')) jsonEncode(r)]..sort();
      expect(after.where(before.contains), hasLength(before.length), reason: 'every unsent v7 row is kept as it was');
      // M11: this device's own row, and the rows carrying the unsent v7
      // `store_name` edit (DB §4.4 M11 (2))
      final added = [for (final r in await rows(db, 'SELECT entity FROM sync_outbox')) r['entity']! as String]
        ..removeWhere((e) => !const {'devices', 'organizations', 'branches', 'legal_entities'}.contains(e));
      expect(added..sort(), ['branches', 'devices', 'legal_entities', 'organizations']);
      // ... and (E5 G2a) the unsent v7 user edit: its role (+ 21 tombstones of
      // the other role candidates), PIN verifier and 2 limits (access_test.dart)
      // ... and (E5 G3) the 2 unsent v7 product edits: 2 default variants,
      // 1 barcode, 2 retail price rows (catalog_test.dart)
      // ... and (E5 G6) the money row `cash.<kind>` of the unsent v7 cash
      // operation (money_test.dart)
      expect(after.length - before.length, 4 + 1 + 21 + 1 + 2 + 5 + 1);
      var transports = 0;
      final sync = SyncService(db, transportFactory: (_) {
        transports++;
        throw StateError('no network');
      });
      addTearDown(sync.dispose);
      final report = await sync.syncNow();
      expect(report.paused, isTrue);
      expect(report.pushed + report.pulled, 0);
      expect(transports, 0);
      expect((await sync.refreshStatus()).v8Pending, isTrue);
      final again = [for (final r in await rows(db, 'SELECT * FROM sync_outbox')) jsonEncode(r)]..sort();
      expect(again, after);
      await expectLater(sync.createStoreAndUpload(name: 'X', environment: StoreEnvironment.test),
          throwsA(isA<SyncException>().having((e) => e.kind, 'kind', SyncErrorKind.alreadyConnected)));
    });

    test('the Firebase transport refuses to create or join a store (E6)', () async {
      var requests = 0;
      final t = FirebaseTransport(const SyncEndpoint(projectId: 'dreampos-fake', apiKey: 'test-api-key-0001'),
          client: MockClient((_) async {
        requests++;
        return http.Response('{}', 500);
      }));
      await expectLater(t.createStore(name: 'X', environment: StoreEnvironment.test),
          throwsA(isA<SyncException>().having((e) => e.kind, 'kind', SyncErrorKind.cloudV8Unavailable)));
      await expectLater(t.registerDevice(storeId: 'abcdefgh', deviceId: 'd', name: 'n'),
          throwsA(isA<SyncException>().having((e) => e.kind, 'kind', SyncErrorKind.cloudV8Unavailable)));
      expect(requests, 0);
    });
  });

  group('rehearsal (E5_SCHEMA_FREEZE §4 «Репетиция»)', () {
    test('migrates a copy; the live file, -wal/-shm, parked carts, backups and prefs stay the same', () async {
      final dir = fixtureTempDir();
      final live = loadV7Fixture('rich', dir);
      // a live WAL file with its -wal / -shm held open by another connection
      final holder = sql.sqlite3.open(live.path)..execute('PRAGMA journal_mode = WAL');
      holder.execute("UPDATE settings SET value = value WHERE key = 'store_name'");
      addTearDown(holder.dispose);
      File(p.join(dir.path, 'parked_carts.json')).writeAsStringSync(File('$v7FixtureDir/parked_carts.json').readAsStringSync());
      final backups = Directory(p.join(dir.path, 'backups'))..createSync();
      File(p.join(backups.path, 'old.sqlite')).writeAsStringSync('x');
      SharedPreferences.setMockInitialValues({'register_id': 'r', 'ui_locale': 'uz'});
      final prefsBefore = (await SharedPreferences.getInstance()).getKeys().map((k) => k).toSet();
      Map<String, String?> hashes() => {
            for (final n in ['rich.sqlite', 'rich.sqlite-wal', 'rich.sqlite-shm', 'parked_carts.json'])
              n: fileHash(p.join(dir.path, n)),
            'backups': [for (final e in backups.listSync()..sort((a, b) => a.path.compareTo(b.path))) '${p.basename(e.path)}=${fileHash(e.path)}'].join(','),
          };
      final before = hashes();
      expect(before['rich.sqlite-wal'], isNotNull);
      final temp = Directory(p.join(dir.path, 'tmp'))..createSync();

      final r = await rehearseMigration(dbPath: live.path, inputs: fixtureInputs(), tempRoot: temp);
      expect(r.ok, isTrue, reason: '${r.failure}');
      expect(r.report!.rehearsal, isTrue);
      expect(r.report!.reconciliation, isNotEmpty);
      expect(hashes(), before);
      expect(temp.listSync(), isEmpty, reason: 'only its own folder, deleted');
      expect((await SharedPreferences.getInstance()).getKeys(), prefsBefore);
      expect(holder.userVersion, 7);
    });

    test('a refused file: the report lists the rows (P6), nothing changes', () async {
      final live = loadV7Fixture('orphan_notnull');
      final before = fileHash(live.path);
      final r = await rehearseMigration(dbPath: live.path, inputs: fixtureInputs());
      expect(r.failure?.code, 'migration_dangling_required');
      expect(r.report!.danglingRequired.single.data['table'], 'sale_items');
      expect(fileHash(live.path), before);
    });
  });

  group('the pre-v8 copy (Р-23)', () {
    test('survives five level re-runs (copies of reason migration keep 3)', () async {
      final dir = fixtureTempDir();
      final f = loadV7Fixture('demo', dir);
      final backups = Directory(p.join(dir.path, 'backups'));
      await (BackupService.snapshotFileBeforeMigration(
          dbFile: f,
          backupsDir: backups,
          version: 'x',
          vacuumInto: (s, t) {
            final c = sql.sqlite3.open(s, mode: sql.OpenMode.readOnly);
            c.execute('VACUUM INTO ?', [t]);
            c.dispose();
            return File(t);
          },
          now: DateTime(2026, 12, 1, 9),
          reason: AutoBackupReasons.preV8));
      for (var i = 1; i <= 5; i++) {
        await BackupService.snapshotFileBeforeMigration(
            dbFile: f,
            backupsDir: backups,
            version: 'level-$i',
            vacuumInto: (s, t) {
              final c = sql.sqlite3.open(s, mode: sql.OpenMode.readOnly);
              c.execute('VACUUM INTO ?', [t]);
              c.dispose();
              return File(t);
            },
            now: DateTime(2026, 12, 1, 10, 0, i));
      }
      final names = [for (final e in backups.listSync()) p.basename(e.path)]..sort();
      expect(names.where(isPreV8BackupName), ['pre-v8-20261201-090000.sqlite']);
      expect(names.where((n) => autoBackupReasonOf(n) == AutoBackupReasons.migration), hasLength(3));
    });
  });

  group('organization registry (SA ПР-103 F-1/F-2, Р-24)', () {
    test('record / entryFor by path; a re-migration takes the registry id', () async {
      final dir = fixtureTempDir();
      final reg = OrgRegistry.inDir(dir);
      final f = loadV7Fixture('demo', dir);
      await reg.record(OrgRegistryEntry(
          orgId: 'org-from-registry', dbPath: f.path, environment: 'production', lastOpenedAt: DateTime(2026)));
      expect((await reg.entryFor(f.path.toUpperCase()))?.orgId, Platform.isWindows ? 'org-from-registry' : isNull);
      final e = await reg.entryFor(f.path);
      MigrationReport? report;
      final db = openWith(
          f,
          V8MigrationInputs(registryOrgId: e!.orgId, now: () => fixtureNow, onReport: (r) => report = r));
      expect(await openError(db), isNull);
      await db.close();
      expect(report!.orgId, 'org-from-registry');
      expect(report!.orgIdSource, 'registry');
    });

    test('a file without inputs gets a new UUID v7', () async {
      MigrationReport? report;
      final (_, db) = await migrated('empty', inputs: V8MigrationInputs(onReport: (r) => report = r));
      await db.close();
      expect(report!.orgIdSource, 'new');
      expect(report!.orgId![14], '7');
    });
  });

  test('the raw runner (bench, tools) runs the same step in one transaction', () async {
    final f = loadV7Fixture('demo');
    final raw = sql.sqlite3.open(f.path);
    addTearDown(raw.dispose);
    registerSqlFunctions(raw);
    final report = await runV8OnConnection(raw, fixtureInputs());
    expect(raw.userVersion, 8);
    expect(report.steps.map((s) => s.step), contains('M2'));
  });
}

extension<T> on T {
  T let(void Function(T) f) {
    f(this);
    return this;
  }
}
