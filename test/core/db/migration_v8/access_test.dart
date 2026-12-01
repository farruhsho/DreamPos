// E5 G2a — users, roles and PINs in v8 (DB §3.2, §4.2, §4.4 M3, §4.6 I-M10;
// UR §4, §10, §14.2; E5_SCHEMA_FREEZE §2.2, Р-2, Р-18, Р-28): every fixture
// keeps every user's rights, discount limits and PIN (in the table of the
// user's level); roles are the templates and the 1.x roles; an unknown role
// becomes a cashier visibly; duplicate verifiers are reported; the v7 lock
// counter keeps its next lock; a file of level 1 with users written by the
// level-1 build is completed by level 2; a user's unsent edit queues its
// derived rows and the role tombstones; the resolver reads the tables
// (UR §2.6: branch scope, validity, deny, limit, levels).
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show GeneratedDatabase, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:dreampos/core/access/role_model.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:dreampos/core/ids/effect_key.dart' show naturalId, v8MigrationId;
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/conflict_kinds.g.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m01_tenancy/data/org_factory.dart';
import 'package:dreampos/modules/m03_access/domain/access_records.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m03_access/domain/permission_resolver.dart';
import 'package:dreampos/modules/m03_access/domain/pin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../../../helpers.dart' show seedTestOrganization, testOrgId;
import '../../../support/builders.dart';
import 'fixture_loader.dart';
import 'harness.dart';
import 'v7_truth.dart';

/// Fixtures that migrate (orphan_notnull is refused by P6).
final _migrating = [for (final f in v7Fixtures) if (f != 'orphan_notnull') f];

/// The v7 users of a closed v7 file.
List<Map<String, Object?>> _v7Users(File f) {
  final c = sql.sqlite3.open(f.path, mode: sql.OpenMode.readOnly);
  try {
    return [for (final r in c.select('SELECT * FROM users ORDER BY id')) {for (final k in r.keys) k: r[k]}];
  } finally {
    c.dispose();
  }
}

/// Template sizes of UR §4.8.
const _templateSizes = {
  'owner': 192, 'admin': 182, 'branch_manager': 140, 'senior_cashier': 64, 'cashier': 34, //
  'sales_consultant': 16, 'storekeeper': 29, 'accountant': 71,
};

void main() {
  tearDownAll(deleteFixtureTempDirs);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('I-M10 on every fixture (rights, limits, PIN, roles)', () {
    for (final name in _migrating) {
      test('«$name»', () async {
        final f = loadV7Fixture(name);
        final v7 = _v7Users(f);
        final db = openWith(f, fixtureInputs());
        expect(await openError(db), isNull);
        addTearDown(db.close);
        final org = (await rows(db, 'SELECT id FROM organizations')).single['id']! as String;
        final branch = v8MigrationId('branch:main:$org');
        final ctx = TruthContext.fromJson((readTruthFile(name)['context']! as Map).cast());
        final resolver = TablePermissionResolver(db, clock: () => ctx.asOf);
        // the users table has its v8 shape
        final cols = {for (final r in await rows(db, 'PRAGMA table_info(users)')) r['name']};
        for (final gone in ['role', 'pin_hash', 'pin_salt', 'failed_pin_attempts', 'locked_until', 'max_discount_percent']) {
          expect(cols.contains(gone), isFalse, reason: gone);
        }
        for (final u in v7) {
          final id = u['id']! as String;
          final role = Role.parse(u['role']! as String);
          final v8 = (await rows(db, 'SELECT * FROM users WHERE id = ?', [id])).single;
          expect(v8['home_branch_id'], branch);
          expect(v8['invite_status'], 'none');
          expect(v8['pin_min_length'], 4);
          expect(v8['name'], u['name']);
          expect([v8['created_at'], v8['updated_at'], v8['deleted_at']], [u['created_at'], u['updated_at'], u['deleted_at']]);
          // the role assignment: owner/admin every branch, the others the main branch
          // (M11 tombstones of a user with an unsent edit carry that user's
          // updated_at as deleted_at, the assignment the user's deleted_at)
          final ur = await rows(db, 'SELECT * FROM user_roles WHERE user_id = ? AND deleted_at IS ?', [id, u['deleted_at']]);
          final row = roleRowOf1x(role, org);
          expect(ur, hasLength(1), reason: '${u['name']}');
          expect(ur.single['role_id'], row.roleId);
          expect(ur.single['branch_id'], row.allBranches ? null : branch);
          expect(ur.single['id'], userRoleId(id, row.roleId, row.allBranches ? null : branch));
          // the PIN: one verifier in the table of the level, the same hash and salt
          final privileged = isPrivileged1x(role);
          final mine = await rows(
              db,
              'SELECT * FROM ${privileged ? userPinTable : staffPinTable} WHERE user_id = ?',
              [id]);
          expect(mine, hasLength(1));
          expect([mine.single['pin_hash'], mine.single['pin_salt']], [u['pin_hash'], u['pin_salt']]);
          expect(mine.single['id'], pinCredentialId(id, branch, privileged: privileged));
          expect([mine.single['pin_algo'], mine.single['pin_iterations'], mine.single['pin_key_epoch']],
              [pinAlgoLegacy, pinIterationsLegacy, 1]);
          expect(await rows(db, 'SELECT 1 FROM ${privileged ? staffPinTable : userPinTable} WHERE user_id = ?', [id]),
              isEmpty);
          if (u['deleted_at'] != null || u['is_active'] != 1) continue;
          // rights: exactly the v7 set (owner/admin: the template, ⊇ v7)
          final e = await resolver.resolve(id);
          final v7Keys = legacyKeysOf(role);
          expect(e.keys.containsAll(v7Keys), isTrue, reason: '${u['name']}');
          expect(e.keys.difference(v7Keys), templateExtrasOf1x(role), reason: '${u['name']}');
          // discount limits = max_discount_percent of v7 (UR §10.3)
          for (final key in const [PermKeys.posDiscountManual, PermKeys.customersDiscountEdit]) {
            if (!e.keys.contains(key)) continue;
            expect(((e.limit(key, 'max_pct') as num?) ?? 100).toDouble(), (u['max_discount_percent']! as num).toDouble(),
                reason: '${u['name']} $key');
          }
        }
        // the primary owner: the first live owner by creation
        final owners = [
          for (final u in v7)
            if (u['role'] == 'owner' && u['deleted_at'] == null) u,
        ]..sort((a, b) {
            final c = (a['created_at']! as int).compareTo(b['created_at']! as int);
            return c != 0 ? c : (a['id']! as String).compareTo(b['id']! as String);
          });
        expect((await rows(db, 'SELECT primary_owner_user_id AS o FROM organizations')).single['o'],
            owners.isEmpty ? null : owners.first['id']);
        // time sheets in the main branch
        expect(await rows(db, 'SELECT id FROM work_sessions WHERE branch_id IS NOT ?', [branch]), isEmpty);
      });
    }
  });

  test('roles: the 8 templates (UR §4.8 sizes) and the 1.x roles whose v7 rights differ (DB §4.2)', () async {
    final (_, db) = await migrated('rich');
    addTearDown(db.close);
    for (final t in RoleTemplates.templates) {
      final id = templateRoleId(t.code, fixtureOrgId);
      expect(id, v8MigrationId('role:${t.code}:$fixtureOrgId'));
      final r = (await rows(db, 'SELECT * FROM roles WHERE id = ?', [id])).single;
      expect([r['is_template'], r['template_code'], r['is_legacy']], [1, t.code, 0]);
      final perms = await rows(db, 'SELECT * FROM role_permissions WHERE role_id = ?', [id]);
      expect(perms, hasLength(_templateSizes[t.code]), reason: t.code);
      for (final p in perms) {
        expect(p['id'], naturalId('role_perm', [id, p['permission_key']]));
        expect(p['params_json'], t.permissions[p['permission_key']]);
      }
    }
    for (final v7 in ['manager', 'cashier', 'storekeeper']) {
      final id = legacyRoleId(v7, fixtureOrgId);
      final r = (await rows(db, 'SELECT * FROM roles WHERE id = ?', [id])).single;
      expect([r['is_legacy'], r['is_template'], r['based_on_template']], [1, 0, legacyRoleSpec(v7).basedOnTemplate]);
      final keys = {for (final p in await rows(db, 'SELECT * FROM role_permissions WHERE role_id = ?', [id])) p['permission_key']};
      expect(keys, legacyKeysOf(Role.parse(v7)).difference(PermKeys.self));
      expect(await rows(db, 'SELECT 1 FROM role_permissions WHERE role_id = ? AND params_json IS NOT NULL', [id]),
          isEmpty, reason: 'Р-18: no limits');
    }
    expect((await rows(db, 'SELECT COUNT(*) AS n FROM roles')).single['n'], 11);
    // seed rows take :seed_ts (Р-28), the same on every register
    final ts = {for (final r in await rows(db, 'SELECT DISTINCT created_at AS t FROM roles')) r['t']};
    expect(ts, hasLength(1));
  });

  test('a v7 role keeps its own 1.x role only when its rights differ from the template (UR §10.4)', () {
    for (final role in Role.values) {
      final v7 = legacyKeysOf(role).difference(PermKeys.self);
      final code = switch (role) {
        Role.owner => 'owner',
        Role.admin => 'admin',
        Role.manager => 'branch_manager',
        Role.cashier => 'cashier',
        Role.storekeeper => 'storekeeper',
      };
      final t = roleTemplate(code);
      final same = v7.every((k) => t.permissions.containsKey(k) &&
              (t.permissions[k] == null || t.permissions[k] == '{"max_pct":100}')) &&
          t.permissions.keys.every((k) => v7.contains(k) || PermissionCatalog.newInV8.contains(k));
      final expected = role == Role.owner || role == Role.admin ? false : !same;
      expect(legacyRoleNeeded(role), expected, reason: role.name);
    }
    // the typical shop of UR §10.4: owner and admin on templates, the others 1.x roles
    expect([for (final r in Role.values) legacyRoleNeeded(r)], [false, false, true, true, true]);
    // the admin template is wider than v7 admin only by rights without a
    // 1.x feature (OQ-E5-40)
    final extras = templateExtrasOf1x(Role.admin);
    expect(extras.difference(PermissionCatalog.newInV8), {'billing.view', 'gift_cards.issue_free', 'setup.wizard.run'});
    expect(templateExtrasOf1x(Role.owner), isEmpty);
  });

  test('an unknown v7 role becomes a cashier with a migration_v8 conflict and a report entry', () async {
    MigrationReport? report;
    final (_, db) = await migrated('rich', inputs: fixtureInputs(onReport: (r) => report = r));
    addTearDown(db.close);
    final sup = (await rows(db, "SELECT id FROM users WHERE name = 'Supervisor'")).single['id']! as String;
    final c = (await rows(db, 'SELECT * FROM sync_conflicts WHERE kind = ? AND entity = ? AND entity_id = ?',
            [ConflictKinds.migrationV8, 'users', sup]))
        .single;
    expect(jsonDecode(c['details']! as String), {'mapped_to': 'cashier', 'reason': 'role_unknown', 'role': 'supervisor'});
    expect([for (final r in report!.roles) if (r.code == 'role_unknown') r.data['user_id']], [sup]);
    expect((await AccessRecords(db).of(sup))!.role, Role.cashier);
    final e = await TablePermissionResolver(db).resolve(sup);
    expect(e.keys, legacyKeysOf(Role.cashier));
  });

  test('duplicate verifiers: both rows kept and listed; the shared PIN is refused (errPinAmbiguous)', () async {
    final f = loadV7Fixture('rich');
    final raw = sql.sqlite3.open(f.path);
    raw.execute("UPDATE users SET pin_hash = (SELECT pin_hash FROM users WHERE name = 'Cashier'), "
        "pin_salt = (SELECT pin_salt FROM users WHERE name = 'Cashier') WHERE name = 'Seller'");
    raw.dispose();
    MigrationReport? report;
    final db = openWith(f, fixtureInputs(onReport: (r) => report = r));
    expect(await openError(db), isNull);
    addTearDown(db.close);
    final ids = {for (final r in await rows(db, "SELECT id FROM users WHERE name IN ('Cashier', 'Seller')")) r['id']};
    final dup = [for (final r in report!.roles) if (r.code == 'pin_duplicate') r.data['user_ids']! as String];
    expect(dup.single.split(',').toSet(), ids);
    expect(await rows(db, 'SELECT id FROM staff_pin_credentials WHERE user_id IN (SELECT id FROM users WHERE name IN '
        "('Cashier', 'Seller'))"), hasLength(2));
    // «Twin» shares the PIN 1357 of «Cashier» under another salt (v7 truth)
    await expectLater(AuthService(db).loginWithPin('1357'),
        throwsA(isA<BusinessException>().having((e) => e.code, 'code', 'pin_conflict')));
  });

  test('the v7 lock counter: attempts since the last lock and the lock level (the next lock is the same)', () async {
    final f = loadV7Fixture('rich');
    final raw = sql.sqlite3.open(f.path);
    raw.execute("UPDATE users SET failed_pin_attempts = 12, locked_until = 1900000000 WHERE name = 'Keeper'");
    raw.dispose();
    final db = openWith(f, fixtureInputs());
    expect(await openError(db), isNull);
    addTearDown(db.close);
    final keeper = (await rows(db, "SELECT id FROM users WHERE name = 'Keeper'")).single['id']! as String;
    final pin = (await pinRowOf(db, keeper))!;
    expect(pin['table'], userPinTable, reason: 'storekeeper 1.x has stock.adjust (risk K): privileged');
    expect([pin['failed_attempts'], pin['lock_level'], pin['locked_until']], [2, 2, 1900000000]);
  });

  test('two registers of one shop derive identical access rows (connected fixture A/B)', () async {
    final dir = fixtureTempDir();
    final a = loadV7Fixture('connected', dir);
    final b = File('${dir.path}/b.sqlite');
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
    final da = rawDump(a), db2 = rawDump(b);
    for (final t in ['roles', 'role_permissions', 'user_roles', 'user_pin_credentials', 'staff_pin_credentials',
        'user_permission_overrides', 'users', 'work_sessions']) {
      expect(jsonEncode(db2[t]), jsonEncode(da[t]), reason: t);
      expect(da[t], isNotNull);
    }
    expect(da['roles'], hasLength(11));
  });

  test('a new organization (OrgFactory) has the role rows of a migrated one', () async {
    final (_, migratedDb) = await migrated('rich');
    addTearDown(migratedDb.close);
    final fresh = AppDatabase(NativeDatabase.memory(setup: registerSqlFunctions),
        V8MigrationInputs(onCreate: (s) => OrgFactory.raw(s).ensure(orgId: fixtureOrgId, at: kV8SeedTs)));
    addTearDown(fresh.close);
    Future<List<String>> shape(GeneratedDatabase d, String t) async => [
          for (final r in await rows(d, 'SELECT * FROM $t ORDER BY id'))
            jsonEncode({for (final e in r.entries) if (!{'created_at', 'updated_at'}.contains(e.key)) e.key: e.value}),
        ];
    for (final t in ['roles', 'role_permissions']) {
      expect(await shape(fresh, t), await shape(migratedDb, t), reason: t);
    }
  });

  test('M11: a user with an unsent v7 edit queues its role, PIN and limit rows and the role tombstones once',
      () async {
    final (f, db) = await migrated('connected');
    const user = '4c96a69e-3ae2-479d-8a25-786c299d16f3'; // «New cashier», unsent upsert
    final branch = v8MigrationId('branch:main:9ce4fd8b-cd08-40ce-99b3-3676eb7f1bad');
    final queued = await rows(db,
        "SELECT entity, entity_id FROM sync_outbox WHERE synced_at IS NULL AND entity IN ('user_roles', "
        "'user_pin_credentials', 'staff_pin_credentials', 'user_permission_overrides') ORDER BY entity, entity_id");
    final ur = await rows(db, 'SELECT * FROM user_roles WHERE user_id = ?', [user]);
    final live = [for (final r in ur) if (r['deleted_at'] == null) r];
    final tombs = [for (final r in ur) if (r['deleted_at'] != null) r];
    expect(live, hasLength(1));
    expect(tombs, hasLength(2 * 11 - 1), reason: '11 roles x (every branch, main) minus the assigned one');
    expect({for (final t in tombs) t['branch_id']}, {null, branch});
    expect(queued.where((q) => q['entity'] == 'user_roles'), hasLength(22));
    expect(queued.where((q) => q['entity'] == 'staff_pin_credentials'), hasLength(1));
    expect(queued.where((q) => q['entity'] == 'user_permission_overrides'), hasLength(2));
    await db.close();
    // a re-run of the level queues nothing twice
    final raw = sql.sqlite3.open(f.path);
    raw.execute("UPDATE sync_state SET value = '0' WHERE key = 'schema_v8_level'");
    raw.dispose();
    final db2 = openWith(f, fixtureInputs());
    expect(await openError(db2), isNull);
    addTearDown(db2.close);
    final again = await rows(db2,
        "SELECT entity, entity_id FROM sync_outbox WHERE synced_at IS NULL AND entity IN ('user_roles', "
        "'user_pin_credentials', 'staff_pin_credentials', 'user_permission_overrides') ORDER BY entity, entity_id");
    expect(again, queued);
  });

  test('level 1 -> 2: users the level-1 build wrote get their roles, PIN and limit; old truths unchanged', () async {
    final f = loadV7Fixture('rich');
    final level1 = openWith(f, const V8MigrationInputs(orgId: fixtureOrgId, untilLevel: 1));
    expect(await openError(level1), isNull);
    expect((await rows(level1, "SELECT value FROM sync_state WHERE key = 'schema_v8_level'")).single['value'], '1');
    // the level-1 build: `users` still in its v7 shape, a new manager with 12 %
    final cols = {for (final r in await rows(level1, 'PRAGMA table_info(users)')) r['name']};
    expect(cols.contains('role'), isTrue);
    final salt = PinHasher.newSalt();
    await level1.customStatement(
        'INSERT INTO users (id, created_at, updated_at, name, role, pin_hash, pin_salt, is_active, '
        "max_discount_percent) VALUES ('new-manager', 1790000000, 1790000000, 'Новый менеджер', 'manager', ?, ?, 1, 12)",
        [PinHasher.hash('6173', salt), salt]);
    await level1.close();
    final recorded = readTruthFile('rich');
    final db = openWith(f, fixtureInputs());
    expect(await openError(db), isNull);
    addTearDown(db.close);
    expect((await rows(db, "SELECT value FROM sync_state WHERE key = 'schema_v8_level'")).single['value'],
        '$kV8MigrationLevel');
    final a = (await AccessRecords(db).of('new-manager'))!;
    expect([a.role, a.maxDiscountPercent, a.privileged], [Role.manager, 12.0, true]);
    expect((await AuthService(db).loginAs('new-manager', '6173')).id, 'new-manager');
    final truth = await computeV7Truth(db, TruthContext.fromJson((recorded['context']! as Map).cast()));
    final old = {...(truth['users']! as Map)}..remove('new-manager');
    expect(canonicalJson(old), canonicalJson((recorded['truth']! as Map)['users']));
  });

  group('the resolver over the tables (UR §2.6, §14.2)', () {
    late AppDatabase db;
    late String org, branch;
    setUp(() async {
      db = AppDatabase(NativeDatabase.memory(setup: registerSqlFunctions),
          const V8MigrationInputs(onCreate: seedTestOrganization));
      final o = (await OrgFactory(db).current())!;
      org = o.orgId;
      branch = o.branchId;
      expect(org, testOrgId);
    });
    tearDown(() => db.close());

    Future<String> userWith(String roleId, {String? branchId, int? validTo, int? revokedAt}) async {
      final u = await createUser(db, role: Role.cashier);
      await db.customStatement('UPDATE user_roles SET revoked_at = 1 WHERE user_id = ?', [u.id]);
      await db.customStatement('DELETE FROM user_permission_overrides WHERE user_id = ?', [u.id]);
      await db.customStatement(
          'INSERT INTO user_roles (id, user_id, role_id, branch_id, valid_to, revoked_at) VALUES (?, ?, ?, ?, ?, ?)',
          [userRoleId(u.id, roleId, branchId), u.id, roleId, branchId, validTo, revokedAt]);
      return u.id;
    }

    test('every template resolves to its matrix keys (+ self.*) with the default limits', () async {
      await db.setSetting('limit_level_1', '1000');
      await db.setSetting('limit_level_2', '20000');
      await db.setSetting('limit_level_3', '300000');
      for (final t in RoleTemplates.templates) {
        final id = await userWith(templateRoleId(t.code, org));
        final e = await TablePermissionResolver(db).resolve(id);
        expect(e.keys, {...t.permissions.keys, ...PermKeys.self}, reason: t.code);
        for (final p in t.permissions.entries) {
          if (p.value == null) continue;
          final params = (jsonDecode(p.value!) as Map).cast<String, Object?>();
          for (final q in params.entries) {
            final want = q.value is Map ? const {1: 1000, 2: 20000, 3: 300000}[(q.value as Map)['level']] : q.value;
            expect(e.limit(p.key, q.key), want, reason: '${t.code} ${p.key}.${q.key}');
          }
        }
        expect(e.role, roleOfRow(templateCode: t.code).name);
      }
    });

    test('unset levels read 0 (every action through an approval, UR §2.5 п. 3)', () async {
      final id = await userWith(templateRoleId('senior_cashier', org));
      final e = await TablePermissionResolver(db).resolve(id);
      expect(e.limit(PermKeys.posVoid, 'max_amount'), 0);
    });

    test('scope: a branch assignment covers its branch only; O* keys need «every branch»', () async {
      final id = await userWith(templateRoleId('admin', org), branchId: branch);
      final e = await TablePermissionResolver(db).resolve(id);
      expect(e.has(PermKeys.posSell), isTrue);
      expect(e.has(PermKeys.orgProfileEdit), isFalse, reason: 'O*: only from branch_id NULL');
      final other = await TablePermissionResolver(db).resolve(id, branchId: 'another-branch');
      expect(other.has(PermKeys.posSell), isFalse);
      final all = await userWith(templateRoleId('admin', org));
      expect((await TablePermissionResolver(db).resolve(all)).has(PermKeys.orgProfileEdit), isTrue);
    });

    test('expired and revoked assignments give nothing', () async {
      final expired = await userWith(templateRoleId('owner', org), validTo: 1000);
      expect((await TablePermissionResolver(db).resolve(expired)).keys, PermKeys.self);
      final revoked = await userWith(templateRoleId('owner', org), revokedAt: 1000);
      expect((await TablePermissionResolver(db).resolve(revoked)).keys, PermKeys.self);
    });

    test('deny wins over the roles; the branch exception beats «every branch», which beats the roles', () async {
      final id = await userWith(templateRoleId('branch_manager', org));
      await db.customStatement(
          "INSERT INTO user_permission_overrides (id, user_id, permission_key, branch_id, effect) VALUES (?, ?, ?, NULL, 'deny')",
          [overrideId(id, PermKeys.posVoid, null), id, PermKeys.posVoid]);
      await db.customStatement(
          'INSERT INTO user_permission_overrides (id, user_id, permission_key, branch_id, effect, params_json) '
          "VALUES (?, ?, ?, NULL, 'limit', '{\"max_pct\":12}')",
          [overrideId(id, PermKeys.posDiscountManual, null), id, PermKeys.posDiscountManual]);
      var e = await TablePermissionResolver(db).resolve(id);
      expect(e.has(PermKeys.posVoid), isFalse);
      expect(e.limit(PermKeys.posDiscountManual, 'max_pct'), 12);
      await db.customStatement(
          'INSERT INTO user_permission_overrides (id, user_id, permission_key, branch_id, effect, params_json) '
          "VALUES (?, ?, ?, ?, 'limit', '{\"max_pct\":7}')",
          [overrideId(id, PermKeys.posDiscountManual, branch), id, PermKeys.posDiscountManual, branch]);
      e = await TablePermissionResolver(db).resolve(id);
      expect(e.limit(PermKeys.posDiscountManual, 'max_pct'), 7);
      // a limit for a key the roles do not give grants nothing
      await db.customStatement(
          'INSERT INTO user_permission_overrides (id, user_id, permission_key, branch_id, effect, params_json) '
          "VALUES (?, ?, ?, NULL, 'limit', '{\"max_amount\":5}')",
          [overrideId(id, PermKeys.debtsWriteOff, null), id, PermKeys.debtsWriteOff]);
      expect((await TablePermissionResolver(db).resolve(id)).has(PermKeys.debtsWriteOff), isFalse);
    });

    test('several roles: the widest limit wins, a role without the parameter means no limit', () async {
      final id = await userWith(templateRoleId('senior_cashier', org));
      await db.customStatement('INSERT INTO user_roles (id, user_id, role_id) VALUES (?, ?, ?)',
          [userRoleId(id, templateRoleId('cashier', org), null), id, templateRoleId('cashier', org)]);
      final e = await TablePermissionResolver(db).resolve(id);
      expect(e.limit(PermKeys.posDiscountManual, 'max_pct'), 10, reason: 'max(10 %, 0 %)');
      await db.customStatement('INSERT INTO user_roles (id, user_id, role_id) VALUES (?, ?, ?)',
          [userRoleId(id, legacyRoleId('cashier', org), null), id, legacyRoleId('cashier', org)]);
      final e2 = await TablePermissionResolver(db).resolve(id);
      expect(e2.limit(PermKeys.posDiscountManual, 'max_pct'), isNull, reason: 'the 1.x role has no limit');
    });

    test('the PIN of a user is read only from the table of the level; a row in the other table is ignored',
        () async {
      final cashier = await createUser(db, role: Role.cashier, pin: '4826');
      final row = (await pinRowOf(db, cashier.id))!;
      expect(row['table'], staffPinTable);
      // a forged privileged verifier with another PIN gives nothing
      final salt = PinHasher.newSalt();
      await db.customStatement(
          'INSERT INTO user_pin_credentials (id, user_id, branch_id, pin_hash, pin_salt, pin_algo, pin_iterations) '
          'VALUES (?, ?, ?, ?, ?, ?, 20000)',
          [pinCredentialId(cashier.id, branch, privileged: true), cashier.id, branch, PinHasher.hash('9137', salt),
            salt, pinAlgoLegacy]);
      final auth = AuthService(db);
      await expectLater(auth.loginAs(cashier.id, '9137'), throwsA(isA<BusinessException>()));
      expect((await auth.loginAs(cashier.id, '4826')).id, cashier.id);
    });

    test('a role change moves the verifier to the table of the new level (the 1.x PIN keeps working)', () async {
      final u = await createUser(db, role: Role.cashier, pin: '4826');
      expect((await pinRowOf(db, u.id))!['table'], staffPinTable);
      await setRole(db, u.id, Role.manager);
      final row = (await pinRowOf(db, u.id))!;
      expect(row['table'], userPinTable);
      expect(row['id'], pinCredentialId(u.id, branch, privileged: true));
      expect((await AuthService(db).loginAs(u.id, '4826')).id, u.id);
      expect(await rows(db, 'SELECT 1 FROM staff_pin_credentials WHERE user_id = ? AND deleted_at IS NULL', [u.id]),
          isEmpty);
    });
  });
}
