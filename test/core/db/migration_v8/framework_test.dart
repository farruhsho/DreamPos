// The v7 -> v8 migration framework of E5 G1b (E5_SCHEMA_FREEZE §4 «Защиты
// открытия», «Повторный запуск уровня», §6.1, §6.2, Р-4, Р-10, Р-24, Р-25,
// Р-29; DB §4.1-§4.6): every fixture migrates with the I-M checks of level 1,
// the schema equals onCreate, the steps are idempotent and roll back as a
// whole, newer files and levels are never written, the version is atomic,
// foreign keys are off inside the step, P6 and the §6.1 classifier.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/migration/v8/level.dart' show readV8Level;
import 'package:dreampos/core/db/migration/v8/sqlite3_sql.dart' show runV8OnConnection;
import 'package:dreampos/core/ids/effect_key.dart' show v8MigrationId;
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:dreampos/core/db/sync_tables.dart';
import 'package:dreampos/core/registries/conflict_kinds.g.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/modules/m01_tenancy/domain/settings_logic.dart' show upsertRegister;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import 'fixture_loader.dart';
import 'harness.dart';
import 'v7_truth.dart';

/// The steps of this level (E5_SCHEMA_FREEZE §4; M3 since level 2, G2a;
/// step 18 since level 3, G2b).
// E5 G3: + M4 (catalog) and step 23 (catalog_fts)
// E5 G4: + M5 (stock)
const _steps = [
  'M0', 'P6', 'M1', 'M2', 'M3', 'M4', 'M5', 'M6', //
  'step1', 'step2', 'step3', 'step4', 'step5', 'step7', 'step12', 'step18', 'step20', //
  'M8', 'M9', 'step23', 'M10', 'M11', 'M12',
];

/// DP_MIGRATION_FULL=1: the whole failAt x fixture matrix.
final _full = Platform.environment['DP_MIGRATION_FULL'] == '1';

/// Fixtures that migrate (orphan_notnull is refused by P6).
final _migrating = [for (final f in v7Fixtures) if (f != 'orphan_notnull') f];

void _eq(Object? a, Object? b, String reason) => expect(a, b, reason: reason);

void main() {
  tearDownAll(deleteFixtureTempDirs);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Map<String, Object?> onCreate;
  setUpAll(() async => onCreate = await onCreateSignature());

  group('every fixture migrates (I-M1, I-M11, I-M12, I-M13, schema = onCreate, v7 truth kept)', () {
    for (final name in _migrating) {
      test('«$name»', () async {
        MigrationReport? report;
        final (_, db) = await migrated(name, inputs: fixtureInputs(onReport: (r) => report = r));
        addTearDown(db.close);
        expect((await rows(db, 'PRAGMA user_version')).single.values.single, 8);
        expect(await readV8Level(DriftLegacySql(db)), kV8MigrationLevel);
        // I-M1
        expect((await rows(db, 'SELECT COUNT(*) AS n FROM organizations WHERE deleted_at IS NULL')).single['n'], 1);
        expect((await rows(db, "SELECT COUNT(*) AS n FROM branches WHERE code = 'MAIN'")).single['n'], 1);
        expect((await rows(db, "SELECT COUNT(*) AS n FROM warehouses WHERE type = 'transit' AND branch_id IS NULL"))
            .single['n'], 1);
        // I-M11: every register in the main branch, selling from its floor
        expect(
            await rows(db, 'SELECT r.id FROM registers r JOIN warehouses w ON w.id = r.warehouse_id '
                'WHERE r.branch_id IS NULL OR w.branch_id IS NOT r.branch_id'),
            isEmpty);
        expect((await rows(db, 'SELECT COUNT(*) AS n FROM registers')).single['n'], greaterThan(0));
        // I-M12 (local keys): none left in settings
        for (final r in await rows(db, 'SELECT key FROM settings')) {
          expect(isLocalSettingKey(r['key']! as String), isFalse, reason: '${r['key']}');
        }
        expect((await rows(db, "SELECT value FROM device_settings WHERE key = 'org_id'")).single['value'],
            report!.orgId);
        // I-M13: foreign keys hold except the references kept on purpose
        final fk = await rows(db, 'PRAGMA foreign_key_check');
        expect(fk.every((r) => r['table'] == 'cash_movements'), isTrue, reason: '$fk');
        // the migration report is stored
        final job = (await rows(db, "SELECT * FROM import_jobs WHERE kind = 'migration_report'")).single;
        final stored = jsonDecode(job['errors_json']! as String) as Map;
        expect(stored['org_id'], report!.orgId);
        expect([for (final s in stored['steps'] as List) (s as Map)['step']],
            ['P5', 'P6scan', 'P2a', for (final s in _steps) if (s != 'M12') s]);
        // §6.2: the schema equals a new file of this build
        expect(signatureDiff(await schemaSignature(db), onCreate), isEmpty);
        // the v7 truth computed by the code of this build after the migration
        final recorded = readTruthFile(name);
        final truth = await computeV7Truth(db, TruthContext.fromJson((recorded['context']! as Map).cast()));
        expect(canonicalJson(truth), canonicalJson(recorded['truth']));
      });
    }
  });

  test('M2: organization, legal entity, branch and warehouses from the v7 settings (DB §4.2)', () async {
    final (_, db) = await migrated('rich');
    addTearDown(db.close);
    final org = (await rows(db, 'SELECT * FROM organizations')).single;
    expect(org['id'], fixtureOrgId);
    // E5 G6: the requisites read from the organization rows under their v7
    // keys (lib/core/db/requisite_settings.dart)
    final settings = await db.allSettings();
    expect(org['base_currency_code'], settings['currency_code']);
    expect(org['country_code'], 'UZ');
    expect(org['timezone'], 'Asia/Tashkent');
    expect(org['name'], settings['store_name']);
    expect(org['environment'], settings['demo_mode'] == '1' ? 'test' : 'production');
    final le = (await rows(db, 'SELECT * FROM legal_entities')).single;
    expect(le['id'], v8MigrationId('legal_entity:main:$fixtureOrgId'));
    expect(le['tax_regime'], anyOf('vat_general', 'turnover_tax'));
    final br = (await rows(db, 'SELECT * FROM branches')).single;
    expect(br['id'], v8MigrationId('branch:main:$fixtureOrgId'));
    expect(br['legal_entity_id'], le['id']);
    expect(br['default_warehouse_id'], v8MigrationId('warehouse:main:$fixtureOrgId'));
    // seed rows take :seed_ts, never the device clock (Р-28)
    final seed = (await rows(db, 'SELECT MAX(updated_at) AS m FROM products')).single['m'];
    expect(org['created_at'], isNot(fixtureNow.millisecondsSinceEpoch ~/ 1000));
    expect((org['created_at']! as int) >= (seed! as int), isTrue);
    // the store_* / currency_* / demo_mode keys left `settings` in step 1
    // (E5 G6; was: «stay until step 1» at levels 1-6)
    final raw = {for (final r in await rows(db, 'SELECT key FROM settings')) r['key']};
    expect(raw.intersection({'store_name', 'currency_code', 'demo_mode'}), isEmpty);
    expect(settings['store_name'], 'Rich shop');
  });

  test('kg fixture: KGS -> KG, Asia/Bishkek', () async {
    final (_, db) = await migrated('rich_kg');
    addTearDown(db.close);
    final org = (await rows(db, 'SELECT country_code, timezone FROM organizations')).single;
    expect(org, {'country_code': 'KG', 'timezone': 'Asia/Bishkek'});
  });

  test('backoffice fixture (no registers): the default register of DB §4.2', () async {
    final (_, db) = await migrated('backoffice');
    addTearDown(db.close);
    final r = (await rows(db, 'SELECT id, name, branch_id FROM registers')).single;
    expect(r['id'], v8MigrationId('register:default:$fixtureOrgId'));
    expect(r['branch_id'], v8MigrationId('branch:main:$fixtureOrgId'));
  });

  group('idempotency (DB §4.1 п. 2): a re-run of the level changes nothing', () {
    for (final name in ['rich', 'connected', 'empty']) {
      test('«$name»', () async {
        final (f, db) = await migrated(name);
        await db.close();
        final once = rawDump(f, skip: {'import_jobs'});
        // a file of level 0: the same step again on open (after a copy)
        final raw = sql.sqlite3.open(f.path);
        raw.execute("UPDATE sync_state SET value = '0' WHERE key = 'schema_v8_level'");
        raw.dispose();
        final reasons = <String>[];
        MigrationReport? again;
        final db2 = openWith(f, fixtureInputs(backup: (r) async => reasons.add(r), onReport: (r) => again = r));
        expect(await openError(db2), isNull);
        await db2.close();
        expect(reasons, ['migration'], reason: 'a copy before the re-run');
        expect(again!.fromLevel, 0);
        final twice = rawDump(f, skip: {'import_jobs'});
        twice['sync_state'] = once['sync_state']!; // only the level was reset and set again
        // E5 G2b (Р-32): the re-run writes its own `data.migration_v8` audit
        // row (UUID v7, real time); the journal before it is unchanged
        final added = [for (final r in twice['audit_log']!) if (!once['audit_log']!.contains(r)) jsonDecode(r) as Map];
        expect([for (final r in added) r['action']], ['data.migration_v8']);
        expect(once['audit_log']!.every(twice['audit_log']!.contains), isTrue);
        twice['audit_log'] = once['audit_log']!;
        expect(jsonEncode(twice), jsonEncode(once));
      });
    }
  });

  test('level upgrade: data entered by the v8 code after the migration survives a re-run of the level', () async {
    final (f, db) = await migrated('rich');
    final recorded = readTruthFile('rich');
    final ctx = TruthContext.fromJson((recorded['context']! as Map).cast());
    // the code of this build writes: a register, a device setting, a store setting
    await upsertRegister(db, name: 'Касса после v8');
    await db.setSetting('receipt_width_mm', '58');
    await db.setSetting('receipt_footer', 'v8 footer');
    final before = await rows(db, 'SELECT id, branch_id, warehouse_id FROM registers ORDER BY id');
    await db.close();
    final raw = sql.sqlite3.open(f.path);
    raw.execute("UPDATE sync_state SET value = '0' WHERE key = 'schema_v8_level'");
    raw.dispose();
    final db2 = openWith(f, fixtureInputs());
    expect(await openError(db2), isNull);
    addTearDown(db2.close);
    expect(await rows(db2, 'SELECT id, branch_id, warehouse_id FROM registers ORDER BY id'), before);
    expect(await db2.getSetting('receipt_width_mm'), '58');
    expect(await db2.getSetting('receipt_footer'), 'v8 footer');
    expect(await readV8Level(DriftLegacySql(db2)), kV8MigrationLevel);
    // the v7 truth of the old rows is unchanged (the new register sold nothing)
    expect(canonicalJson(await computeV7Truth(db2, ctx)), canonicalJson(recorded['truth']));
  });

  group('forced failure (failAt) leaves a valid v7 file; the retry succeeds', () {
    final fixtures = _full ? _migrating : ['rich'];
    for (final name in fixtures) {
      for (final step in _steps) {
        test('«$name» fails at $step', () async {
          final f = loadV7Fixture(name);
          final pristine = rawDump(f);
          MigrationReport? report;
          final db = openWith(f, fixtureInputs(failAt: step, onReport: (r) => report = r));
          final err = await openError(db);
          await db.close();
          expect(err, isA<MigrationFailure>());
          expect((err! as MigrationFailure).details['step'], step);
          expect(report?.failureCode, ErrorCodes.migrationFailed);
          expectValidV7(f, pristine, _eq);
          final db2 = openWith(f, fixtureInputs());
          expect(await openError(db2), isNull);
          await db2.close();
          expect(userVersionOf(f), 8);
        });
      }
    }
  });

  group('open guards (Р-10, Р-25)', () {
    test('a file of a newer schema (user_version 9) is refused and stays byte-identical', () async {
      final f = loadV7Fixture('demo');
      final raw = sql.sqlite3.open(f.path)..userVersion = 9;
      raw.dispose();
      final before = fileHash(f.path);
      final db = openWith(f, fixtureInputs());
      final err = await openError(db);
      await db.close();
      expect(err, isA<NewerSchemaException>());
      expect((err! as NewerSchemaException).userVersion, 9);
      expect(fileHash(f.path), before);
      expect(userVersionOf(f), 9);
    });

    test('a v8 file of a higher migration level is refused and stays byte-identical', () async {
      final (f, db) = await migrated('demo');
      await db.close();
      final raw = sql.sqlite3.open(f.path);
      raw.execute("UPDATE sync_state SET value = '${kV8MigrationLevel + 1}' WHERE key = 'schema_v8_level'");
      raw.dispose();
      final before = fileHash(f.path);
      final db2 = openWith(f, fixtureInputs());
      final err = await openError(db2);
      await db2.close();
      expect(err, isA<NewerSchemaException>());
      expect((err! as NewerSchemaException).level, kV8MigrationLevel + 1);
      expect(fileHash(f.path), before);
    });

    test('atomic version: a crash after the commit, before drift writes the version, reopens as v8', () async {
      final f = loadV7Fixture('rich');
      final db = openWith(f, fixtureInputs(afterCommit: () async => throw StateError('crash')));
      expect(await openError(db), isA<StateError>());
      await db.close();
      expect(userVersionOf(f), 8, reason: 'user_version was written inside the migration transaction');
      MigrationReport? report;
      final db2 = openWith(f, fixtureInputs(onReport: (r) => report = r));
      expect(await openError(db2), isNull);
      expect(report, isNull, reason: 'no second migration');
      expect(await readV8Level(DriftLegacySql(db2)), kV8MigrationLevel);
      await db2.close();
    });

    test('PRAGMA foreign_keys is 0 inside onUpgrade; a step under foreign keys is refused', () async {
      Object? fkInside;
      final (_, db) = await migrated('demo', inputs: fixtureInputs(afterStep: {
        'M0': (s) async => fkInside = (await s.select('PRAGMA foreign_keys')).first.values.first,
      }));
      await db.close();
      expect(fkInside, 0);
      final f = loadV7Fixture('demo');
      final raw = sql.sqlite3.open(f.path);
      addTearDown(raw.dispose);
      raw.execute('PRAGMA foreign_keys = ON');
      registerSqlFunctions(raw);
      await expectLater(
          () => runV8OnConnection(raw, fixtureInputs()),
          throwsA(isA<MigrationFailure>()
              .having((e) => e.code, 'code', ErrorCodes.migrationFkEnabled)));
      expect(raw.userVersion, 7);
    });
  });

  group('v2-v6 files go through the frozen chain and the v8 step in one transaction', () {
    for (final name in v4Fixtures) {
      test('v4 fixture «$name» -> v8 = onCreate', () async {
        final f = loadV4Fixture(name);
        final db = openWith(f, fixtureInputs());
        expect(await openError(db), isNull);
        addTearDown(db.close);
        expect((await rows(db, 'PRAGMA user_version')).single.values.single, 8);
        expect(signatureDiff(await schemaSignature(db), onCreate), isEmpty);
      });
    }

    test('a v4 file that fails in the v8 step stays a v4 file', () async {
      final f = loadV4Fixture('basic');
      final pristine = rawDump(f);
      final schema = rawSchema(f);
      final db = openWith(f, fixtureInputs(failAt: 'M2'));
      expect(await openError(db), isA<MigrationFailure>());
      await db.close();
      expect(userVersionOf(f), 4);
      expect(rawSchema(f), schema);
      expect(jsonEncode(rawDump(f)), jsonEncode(pristine));
    });
  });

  group('P6: references to missing rows (Р-29)', () {
    test('a required reference without its row: refused before any write, rows listed', () async {
      final f = loadV7Fixture('orphan_notnull');
      final pristine = rawDump(f);
      MigrationReport? report;
      final db = openWith(f, fixtureInputs(onReport: (r) => report = r));
      final err = await openError(db);
      await db.close();
      expect(err, isA<MigrationFailure>().having((e) => e.code, 'code', ErrorCodes.migrationDanglingRequired));
      expect(report!.danglingRequired.single.data['table'], 'sale_items');
      expect(report!.danglingRequired.single.data['column'], 'sale_id');
      expectValidV7(f, pristine, _eq);
    });

    test('a nullable reference without its row: NULL + migration_v8 conflict + report line', () async {
      final f = loadV7Fixture('demo');
      final raw = sql.sqlite3.open(f.path);
      final pid = raw.select('SELECT id FROM products ORDER BY id LIMIT 1').single['id'] as String;
      raw.execute("UPDATE products SET category_id = 'gone' WHERE id = ?", [pid]);
      raw.dispose();
      MigrationReport? report;
      final db = openWith(f, fixtureInputs(onReport: (r) => report = r));
      expect(await openError(db), isNull);
      addTearDown(db.close);
      expect((await rows(db, 'SELECT category_id FROM products WHERE id = ?', [pid])).single['category_id'], isNull);
      final c = (await rows(db, 'SELECT * FROM sync_conflicts WHERE kind = ? AND entity_id = ?',
              [ConflictKinds.migrationV8, pid]))
          .single;
      expect(jsonDecode(c['details']! as String)['reason'], 'dangling_reference');
      expect(report!.danglingNullified.single.data['row_id'], pid);
    });

    test('rich: the cash operation of a missing shift is kept and reported (step 7, G6)', () async {
      MigrationReport? report;
      final (_, db) = await migrated('rich', inputs: fixtureInputs(onReport: (r) => report = r));
      addTearDown(db.close);
      expect(report!.reconciliation.where((i) => i.code == 'dangling_kept').single.data['table'], 'cash_movements');
    });
  });

  group('§6.1 classifier (Р-35)', () {
    test('a discrepancy inherited from v7 is reported and becomes a conflict, the migration goes on', () async {
      MigrationReport? report;
      final (_, db) = await migrated('rich', inputs: fixtureInputs(onReport: (r) => report = r));
      addTearDown(db.close);
      final inherited = report!.reconciliation.where((i) => i.code == 'inherited_v7').toList();
      expect(inherited, isNotEmpty);
      expect(report!.v7Discrepancies, hasLength(inherited.length));
      final gift = inherited.singleWhere((i) => i.data['entity'] == 'gift_cards');
      final c = await rows(db, 'SELECT details FROM sync_conflicts WHERE kind = ? AND entity_id = ?',
          [ConflictKinds.migrationV8, gift.data['entity_id']]);
      expect(jsonDecode(c.single['details']! as String)['reason'], 'inherited_v7');
    });

    test('a discrepancy made by the migration rolls everything back', () async {
      final f = loadV7Fixture('rich');
      final pristine = rawDump(f);
      final db = openWith(f, fixtureInputs(afterStep: {
        // E5 G4: a supplier balance (the stock cache of v7 is aligned and
        // dropped by M5; its checks are I-M3 … I-M5, stock_test.dart)
        'M2': (s) => s.exec('UPDATE suppliers SET balance = balance + 5 '
            'WHERE id = (SELECT id FROM suppliers ORDER BY id LIMIT 1)'),
      }));
      final err = await openError(db);
      await db.close();
      expect(err, isA<MigrationFailure>().having((e) => e.code, 'code', ErrorCodes.migrationCheckFailed));
      // E5 G5: I-M8 (fatal) compares every supplier with its v7 balance
      // before the classified v7 check runs
      expect((err! as MigrationFailure).details['check'], 'I-M8');
      expectValidV7(f, pristine, _eq);
    });
  });

  test('a fresh v8 database writes the level and has no organization until OrgFactory', () async {
    final db = AppDatabase(NativeDatabase.memory(setup: registerSqlFunctions));
    addTearDown(db.close);
    expect(await readV8Level(DriftLegacySql(db)), kV8MigrationLevel);
    expect(await rows(db, 'SELECT * FROM organizations'), isEmpty);
    expect(db.lastMigrationReport, isNull);
  });
}
