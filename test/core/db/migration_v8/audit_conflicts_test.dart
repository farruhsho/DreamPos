// E5 G2b — the audit journal, the conflicts and the subscription rows in v8
// (DB §5.10.1, §5.10.3, §5.10.7, §5.11, §8.3 step 18; SA ПР-110, ПР-126;
// E5_SCHEMA_FREEZE §2.2, §2.12, Р-6, Р-15, Р-30, Р-32, Р-38):
//  * every fixture keeps its whole v7 journal (count, order, actions, users,
//    text) and its conflicts (state) with the ids of step 18; every hash
//    chain verifies; the license `comp` record and the usage are written;
//  * the chain verifier finds a gap, a broken link and an edited row;
//  * the journal is append-only (BEFORE UPDATE / DELETE triggers; only the
//    purge of a partition under `sync_flags.purging_partition`);
//  * sync: first write wins, an edited copy or a delete gives `audit_tamper`;
//    the v7 history never enters the outbox;
//  * the PII redaction of the four actions keeps the hash;
//  * conflict ids are the same on two registers;
//  * a file of level 2 with rows written by the level-2 build is completed
//    by level 3 (no duplicate migration conflicts).
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/db/audit_chain.dart';
import 'package:dreampos/core/db/conflict_writer.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/migration/v8/s18_audit.dart';
import 'package:dreampos/core/db/sync_tables.dart';
import 'package:dreampos/core/ids/conflict_id.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/conflict_kinds.g.dart';
import 'package:dreampos/modules/m16_staff/domain/staff_logic.dart' show auditIsWarning;
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../../../helpers.dart' show memoryDb;
import '../../sync/sync_harness.dart';
import 'fixture_loader.dart';
import 'harness.dart';

/// Fixtures that migrate (orphan_notnull is refused by P6).
final _migrating = [for (final f in v7Fixtures) if (f != 'orphan_notnull') f];

List<Map<String, Object?>> _raw(File f, String q) {
  final c = sql.sqlite3.open(f.path, mode: sql.OpenMode.readOnly);
  try {
    return [for (final r in c.select(q)) {for (final k in r.keys) k: r[k]}];
  } finally {
    c.dispose();
  }
}

Future<int> _n(AppDatabase db, String q, [List<Object?> a = const []]) async =>
    ((await rows(db, q, a)).single.values.single! as num).toInt();

void main() {
  tearDownAll(deleteFixtureTempDirs);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('step 18 on every fixture: the v7 journal and conflicts kept, chains verify, license', () {
    for (final name in _migrating) {
      test('«$name»', () async {
        final f = loadV7Fixture(name);
        final v7Audit = _raw(f, 'SELECT * FROM audit_log ORDER BY seq');
        final v7Conflicts = _raw(f, 'SELECT * FROM sync_conflicts ORDER BY id');
        final dev = _raw(f, "SELECT value FROM sync_state WHERE key = 'device_id'");
        final device = dev.isEmpty ? auditLocalDevice : dev.single['value']! as String;
        MigrationReport? report;
        final db = openWith(f, fixtureInputs(onReport: (r) => report = r));
        expect(await openError(db), isNull);
        addTearDown(db.close);
        final branch = (await rows(db, "SELECT id FROM branches WHERE code = 'MAIN'")).single['id'];

        // the journal: every v7 row, in seq order, unchanged content
        final legacy = await rows(db, 'SELECT * FROM audit_log WHERE legacy_seq IS NOT NULL ORDER BY legacy_seq');
        expect(legacy, hasLength(v7Audit.length));
        for (final (i, v) in v7Audit.indexed) {
          final r = legacy[i];
          final seq = v['seq']! as int;
          expect(r['id'], legacyAuditId(device, seq));
          expect(r['legacy_seq'], seq);
          expect([r['at'], r['created_at'], r['updated_at']], [v['at'], v['at'], v['at']]);
          expect([r['user_id'], r['action'], r['entity'], r['entity_id'], r['details']],
              [v['user_id'], v['action'], v['entity'], v['entity_id'], v['details']]);
          expect(r['device_id'], device);
          expect(r['app_version'], auditLegacyAppVersion);
          expect(r['actor_type'], v['user_id'] == null ? 'system' : 'user');
          expect(r['severity'], auditIsWarning(v['action']! as String) ? 'warning' : 'info', reason: '${v['action']}');
          expect(r['branch_id'], auditActionOfBranch(v['action']! as String) ? branch : null);
        }
        // each chain follows seq (Р-30)
        final byChain = <String, List<Map<String, Object?>>>{};
        for (final r in legacy) {
          byChain.putIfAbsent('${r['device_id']}|${r['branch_id']}', () => []).add(r);
        }
        for (final c in byChain.values) {
          expect([for (final r in c) r['chain_seq']], [for (var i = 1; i <= c.length; i++) i]);
          expect(c.first['prev_hash'], isNull);
        }
        expect(await verifyAuditChains(DriftLegacySql(db)), isEmpty);

        // the migration's own rows (Р-32): v8 shape, no legacy_seq, after the history
        final own = await rows(db, 'SELECT * FROM audit_log WHERE legacy_seq IS NULL ORDER BY rowid');
        expect(own.last['action'], AuditCodes.dataMigrationV8);
        expect(own.every((r) => r['actor_type'] == 'system' && r['app_version'] == 'test'), isTrue);
        final summary = jsonDecode(own.last['data_json']! as String) as Map;
        expect(summary['m'], AuditCodes.dataMigrationV8);
        expect((summary['a'] as Map)['from_version'], 7);
        expect((summary['a'] as Map)['audit_history_uploaded'], false);
        final users = _raw(f, 'SELECT COUNT(*) AS n FROM users').single['n']! as int;
        expect(own.where((r) => r['action'] == AuditCodes.migrationRolesReport), hasLength(users > 0 ? 1 : 0));
        expect([for (final r in own) if (r['action'] == AuditCodes.migrationRoleUnknown) r['entity_id']],
            [for (final r in report!.roles) if (r.code == 'role_unknown') r.data['user_id']]);

        // conflicts: every v7 row with its state; the new ones of the run by SA ПР-110
        for (final v in v7Conflicts) {
          final c = (await rows(db, 'SELECT * FROM sync_conflicts WHERE id = ?', [legacyConflictId(device, v['id']! as int)]))
              .single;
          expect([c['kind'], c['entity'], c['entity_id'], c['details'], c['at']],
              [v['kind'], v['entity'], v['entity_id'], v['details'], v['at']]);
          expect(c['status'], v['resolved'] == 1 ? ConflictStatus.resolved : ConflictStatus.open);
          expect(c['detected_by_device'], device);
        }
        for (final c in await rows(db, 'SELECT * FROM sync_conflicts WHERE kind = ?', [ConflictKinds.migrationV8])) {
          final d = jsonDecode(c['details']! as String) as Map<String, Object?>;
          expect(c['id'],
              conflictId(ConflictKinds.migrationV8, c['entity'] as String?, c['entity_id'] as String?,
                  migrationConflictKey(ConflictKinds.migrationV8, c['entity_id'] as String?, d, device)));
        }
        for (final c in report!.conflicts) {
          expect(
              await _n(db, 'SELECT COUNT(*) FROM sync_conflicts WHERE kind = ? AND entity IS ? AND entity_id IS ?',
                  [c.code, c.data['entity'], c.data['entity_id']]),
              greaterThan(0),
              reason: '${c.toJson()}');
        }
        expect(await _n(db, 'SELECT COUNT(*) FROM sync_conflicts'), greaterThanOrEqualTo(v7Conflicts.length));

        // the local `comp` license «without end» (Р-6) and the usage
        final lic = (await rows(db, 'SELECT * FROM license_cache')).single;
        expect([lic['key'], lic['org_id'], lic['source'], lic['status'], lic['plan_code']],
            ['current', report!.orgId, 'local_trial', 'active', 'business']);
        expect([lic['valid_until'], lic['grace_until']], [kLicenseNoEnd, kLicenseNoEnd]);
        expect((jsonDecode(lic['claims_json']! as String) as Map)['comp_reason'], 'v7_pilot');
        expect(await _n(db, 'SELECT COUNT(*) FROM usage_counters'), 6);
        expect(
            (await rows(db, "SELECT value FROM usage_counters WHERE metric = 'users_active'")).single['value'],
            await _n(db, 'SELECT COUNT(*) FROM users WHERE deleted_at IS NULL AND is_active = 1'));
        expect(
            (await rows(db, "SELECT value FROM usage_counters WHERE metric = 'skus'")).single['value'],
            await _n(db, 'SELECT COUNT(*) FROM products WHERE deleted_at IS NULL'));
        expect(await _n(db, 'SELECT COUNT(*) FROM entitlement_holds'), 0);
        expect(await _n(db, 'SELECT COUNT(*) FROM org_features'), 0);
        // the v7 history is not queued (Р-15)
        expect(await _n(db, "SELECT COUNT(*) FROM sync_outbox WHERE entity = 'audit_log'"), 0);
      });
    }
  });

  test('the severity of the v7 rows is the v7 highlight rule (auditIsWarning)', () {
    for (final a in {...AuditCodes.all, LegacyAuditCodes.discountApprove, LegacyAuditCodes.discountOverride}) {
      expect(v7WarningAuditActions.contains(a), auditIsWarning(a), reason: a);
    }
  });

  test('a new organization (OrgFactory) gets the same subscription rows', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final lic = (await rows(db, 'SELECT source, status, plan_code, valid_until, grace_until FROM license_cache')).single;
    expect(lic, {
      'source': 'local_trial', 'status': 'active', 'plan_code': 'business', //
      'valid_until': kLicenseNoEnd, 'grace_until': kLicenseNoEnd,
    });
    expect(await _n(db, 'SELECT COUNT(*) FROM usage_counters'), 6);
  });

  group('AuditService v8 (AppDatabase.audit) and the chain verifier (SA ПР-126)', () {
    late AppDatabase db;
    setUp(() async {
      db = memoryDb();
      for (final a in [
        AuditCodes.authLogin, AuditCodes.productCreate, AuditCodes.saleVoid, AuditCodes.productUpdate, //
        AuditCodes.authFail, AuditCodes.productDelete,
      ]) {
        await db.audit(a, userId: a == AuditCodes.authFail ? null : 'u1', entity: 'x', entityId: 'e', details: 'd');
      }
    });
    tearDown(() => db.close());

    Future<void> unguarded(String q, [List<Object?> a = const []]) async {
      for (final t in auditImmutabilityTriggerNames) {
        await db.customStatement('DROP TRIGGER IF EXISTS $t');
      }
      await db.customStatement(q, a);
    }

    test('v8 rows: UUID v7, seconds, device, partition by action, chain, data_json, app version', () async {
      final all = await rows(db, 'SELECT * FROM audit_log ORDER BY rowid');
      expect(all, hasLength(6));
      final branch = (await rows(db, 'SELECT id FROM branches')).single['id'];
      // a device without a cloud id writes with its own installation id
      // (never `local`, the device of the v7 history only)
      final own = (await rows(db, "SELECT value FROM device_settings WHERE key = 'own_device_id'")).single['value'];
      expect(own, isNot(auditLocalDevice));
      for (final r in all) {
        expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-7').hasMatch(r['id']! as String), isTrue);
        expect((r['at']! as int) < 4102444800, isTrue, reason: 'seconds');
        expect(r['device_id'], own);
        expect(r['legacy_seq'], isNull);
        expect(r['app_version'], isNotEmpty);
        expect(r['branch_id'], auditActionOfBranch(r['action']! as String) ? branch : null);
        expect(r['actor_type'], r['user_id'] == null ? 'system' : 'user');
        expect(jsonDecode(r['data_json']! as String), {'a': {}, 'm': r['action']});
        expect(r['severity'], AuditCodes.levels[r['action']]!.name);
      }
      // two chains (branch: auth.login, sale.void, auth.fail; org: the products)
      expect([for (final r in all) r['chain_seq']], [1, 1, 2, 2, 3, 3]);
      expect(await verifyAuditChains(DriftLegacySql(db)), isEmpty);
    });

    test('an edited row is found (tampered)', () async {
      await unguarded("UPDATE audit_log SET details = 'x' WHERE action = ?", [AuditCodes.productUpdate]);
      final f = await verifyAuditChains(DriftLegacySql(db));
      expect([for (final x in f) x.fault], [AuditChainFault.tampered]);
    });

    test('a deleted row is found (gap and broken link)', () async {
      await unguarded('DELETE FROM audit_log WHERE action = ?', [AuditCodes.productUpdate]);
      final f = await verifyAuditChains(DriftLegacySql(db));
      expect({for (final x in f) x.fault}, {AuditChainFault.gap, AuditChainFault.broken});
    });

    test('a forged link (right hash, wrong prev_hash) is found (broken)', () async {
      final r = (await rows(db, 'SELECT * FROM audit_log WHERE action = ?', [AuditCodes.productUpdate])).single;
      final forged = {...r, 'prev_hash': 'f' * 64};
      forged['hash'] = auditHash(forged);
      await unguarded('UPDATE audit_log SET prev_hash = ?, hash = ? WHERE id = ?', [forged['prev_hash'], forged['hash'], r['id']]);
      final f = await verifyAuditChains(DriftLegacySql(db));
      expect([for (final x in f) x.fault], [AuditChainFault.broken, AuditChainFault.broken]);
    });

    test('the first link held is the anchor of a chain received by sync (anchored)', () async {
      await unguarded('DELETE FROM audit_log WHERE action = ?', [AuditCodes.productCreate]);
      expect(await verifyAuditChains(DriftLegacySql(db), anchored: true), isEmpty);
      expect(await verifyAuditChains(DriftLegacySql(db)), isNotEmpty);
    });

    test('append-only: UPDATE and DELETE abort; only the purged partition may be deleted', () async {
      await expectLater(db.customStatement("UPDATE audit_log SET details = 'x'"), throwsA(anything));
      await expectLater(db.customStatement('DELETE FROM audit_log'), throwsA(anything));
      expect(await _n(db, 'SELECT COUNT(*) FROM audit_log'), 6);
      await db.customStatement("UPDATE sync_flags SET purging_partition = 'org' WHERE id = 1");
      await expectLater(db.customStatement('DELETE FROM audit_log WHERE branch_id IS NOT NULL'), throwsA(anything));
      await db.customStatement('DELETE FROM audit_log WHERE branch_id IS NULL');
      expect(await _n(db, 'SELECT COUNT(*) FROM audit_log'), 3);
      await expectLater(db.customStatement("UPDATE audit_log SET details = 'x'"), throwsA(anything));
      // withSyncSuppressed keeps the purge flag (an upsert, not REPLACE)
      await db.withSyncSuppressed(() async {});
      expect((await rows(db, 'SELECT purging_partition AS p FROM sync_flags')).single['p'], 'org');
    });

    test('redaction of the four PII actions keeps the hash (the uploaded copy verifies)', () async {
      for (final a in auditPiiActions) {
        await db.audit(a, userId: 'u1', entity: 'customer', entityId: 'c1', details: 'Анна, +998901234567',
            data: {'name': 'Анна'});
      }
      for (final r in await rows(db, 'SELECT * FROM audit_log')) {
        final red = redactAuditPii(r);
        if (auditPiiActions.contains(r['action'])) {
          expect([red['details'], red['data_json']], [null, null]);
          expect(jsonEncode(red).contains('Анна'), isFalse);
        } else {
          expect(red, r);
        }
        expect(auditHash(red), r['hash']);
        expect(redactAuditPii(red), red);
      }
      expect(await verifyAuditChains(DriftLegacySql(db)), isEmpty);
    });

    test('rows of v7 (legacy_seq) never enter the outbox; v8 rows do', () async {
      await db.customStatement("INSERT INTO sync_state (key, value) VALUES ('store_id', 's1')");
      await db.customStatement('DELETE FROM sync_outbox');
      final row = newAuditRow(
          action: AuditCodes.authLogin,
          device: const AuditDevice('dev', null, null, null),
          appVersion: '1.x',
          at: DateTime.utc(2025));
      row['legacy_seq'] = 99;
      await appendAuditRow(DriftLegacySql(db), row);
      expect(await _n(db, "SELECT COUNT(*) FROM sync_outbox WHERE entity = 'audit_log'"), 0);
      await db.audit(AuditCodes.authLogin, userId: 'u1');
      expect(await _n(db, "SELECT COUNT(*) FROM sync_outbox WHERE entity = 'audit_log'"), 1);
      final sync = SyncService(db);
      addTearDown(sync.dispose);
      await sync.enqueueEverything();
      expect(await _n(db, "SELECT COUNT(*) FROM sync_outbox WHERE entity = 'audit_log' AND entity_id = ?", [row['id']]),
          0);
      expect(await _n(db, "SELECT COUNT(*) FROM sync_outbox WHERE entity = 'audit_log'"), 7);
    });
  });

  group('sync (DB §5.10.1, §5.12; SEC-7)', () {
    test('first write wins: an edited copy and a delete are not applied and give audit_tamper', () async {
      final ds = await cluster(2);
      addTearDown(() async {
        for (final d in ds) {
          await d.close();
        }
      });
      final a = ds[0], b = ds[1];
      await a.db.audit(AuditCodes.productUpdate, userId: a.userId, entity: 'product', entityId: 'p1', details: 'ok');
      await syncAll(ds);
      final row = (await rows(b.db, 'SELECT * FROM audit_log WHERE action = ? AND details = ?',
              [AuditCodes.productUpdate, 'ok']))
          .single;
      final mine = (await rows(a.db, 'SELECT * FROM audit_log WHERE id = ?', [row['id']])).single;
      expect(row, mine, reason: 'the row arrives unchanged');
      expect(await verifyAuditChains(DriftLegacySql(b.db), anchored: true), isEmpty);

      final storeId = (await a.sync.refreshStatus()).storeId!;
      final aDevice = (await rows(a.db, "SELECT value FROM sync_state WHERE key = 'device_id'")).single['value']! as String;
      a.server.injectRaw(
          storeId,
          SyncChange(
              changeId: 'tamper-1',
              entity: 'audit_log',
              entityId: row['id']! as String,
              op: SyncOp.upsert,
              version: DateTime.now().millisecondsSinceEpoch + 60000,
              deviceId: aDevice,
              payload: {...row, 'details': 'forged'}));
      a.server.injectRaw(
          storeId,
          SyncChange(
              changeId: 'tamper-2',
              entity: 'audit_log',
              entityId: row['id']! as String,
              op: SyncOp.delete,
              version: DateTime.now().millisecondsSinceEpoch + 60001,
              deviceId: aDevice));
      await b.syncNow();
      expect((await rows(b.db, 'SELECT * FROM audit_log WHERE id = ?', [row['id']])).single, row);
      final c = await rows(b.db, 'SELECT * FROM sync_conflicts WHERE kind = ?', [ConflictKinds.auditTamper]);
      expect(c, hasLength(1), reason: 'one row: the same id for the edit and the delete');
      expect(c.single['id'],
          conflictId(ConflictKinds.auditTamper, 'audit_log', row['id']! as String, row['id']! as String));
      expect(c.single['entity_id'], row['id']);
    });

    test('a conflict found on two registers has the same id and merges into one row (SA ПР-110)', () async {
      final ds = await cluster(2);
      addTearDown(() async {
        for (final d in ds) {
          await d.close();
        }
      });
      final a = ds[0], b = ds[1];
      final p = await a.product('Товар', qty: 1);
      await syncAll(ds);
      await a.sell(p.id, 1);
      await b.sell(p.id, 1);
      await syncAll(ds);
      await syncAll(ds);
      final ca = await rows(a.db, 'SELECT * FROM sync_conflicts WHERE kind = ?', [ConflictKinds.negativeStock]);
      final cb = await rows(b.db, 'SELECT * FROM sync_conflicts WHERE kind = ?', [ConflictKinds.negativeStock]);
      expect(ca, hasLength(1));
      expect(cb, hasLength(1));
      expect(ca.single['id'], cb.single['id']);
      // the key is the movement after which the balance went below zero
      final first = (await rows(a.db,
              "SELECT id FROM stock_movements WHERE product_id = ? AND type = 'sale' ORDER BY created_at, id",
              [p.id]))
          .last['id'];
      expect(ca.single['id'], conflictId(ConflictKinds.negativeStock, 'products', p.id, first! as String));
    });
  });

  test('a file of level 2 with rows of the level-2 build is completed by level 3 (no duplicates)', () async {
    // the same fixture migrated straight to level 3
    final (_, direct) = await migrated('rich');
    final want = await rows(direct, 'SELECT id, kind, entity, entity_id, details FROM sync_conflicts '
        'WHERE kind = ? ORDER BY id', [ConflictKinds.migrationV8]);
    await direct.close();

    final f = loadV7Fixture('rich');
    final level2 = openWith(f, const V8MigrationInputs(orgId: fixtureOrgId, untilLevel: 2, appVersion: 'test'));
    expect(await openError(level2), isNull);
    await level2.close();
    // the level-2 build wrote journal rows and a conflict in the v7 shapes
    final raw = sql.sqlite3.open(f.path);
    expect(raw.select('PRAGMA table_info(audit_log)').map((r) => r['name']), contains('seq'));
    raw.execute("INSERT INTO audit_log (at, user_id, action, entity, entity_id, details) "
        "VALUES (1790000000, NULL, 'auth.fail', NULL, NULL, NULL)");
    raw.execute("INSERT INTO sync_conflicts (at, kind, entity, entity_id, details, resolved) "
        "VALUES (1790000000, 'negative_stock', 'products', 'p-x', '{}', 1)");
    final seqs = raw.select('SELECT COUNT(*) AS n FROM audit_log').single['n'] as int;
    raw.dispose();

    final db = openWith(f, fixtureInputs());
    expect(await openError(db), isNull);
    addTearDown(db.close);
    expect(await _n(db, 'SELECT COUNT(*) FROM audit_log WHERE legacy_seq IS NOT NULL'), seqs);
    expect(await verifyAuditChains(DriftLegacySql(db)), isEmpty);
    expect(await rows(db, 'SELECT id, kind, entity, entity_id, details FROM sync_conflicts WHERE kind = ? ORDER BY id',
        [ConflictKinds.migrationV8]), want, reason: 'the level-2 rows keep their SA ПР-110 ids');
    expect((await rows(db, "SELECT status FROM sync_conflicts WHERE entity_id = 'p-x'")).single['status'],
        ConflictStatus.resolved);
    // the synced lists of v8 hold the two tables now
    expect(syncedTables, containsAll(['audit_log', 'sync_conflicts']));
    expect(localOnlyTables.contains('audit_log'), isFalse);
  });
}
