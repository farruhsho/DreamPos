// Migration step M3 «Пользователи и права» (DB §4.4 M3, §3.2; UR §10;
// E5_SCHEMA_FREEZE §2.2, Р-2, Р-18, Р-28; E5 G2a).
//
//  * the role rows of the organization (templates + migration roles, the
//    same rows as OrgFactory, access_seed.dart);
//  * `_v8_role_map`: v7 role -> role row (owner, admin -> template, every
//    branch; manager, cashier, storekeeper -> template or migration role,
//    the main branch; an unknown role -> as cashier + `migration_v8`
//    conflict + report entry, the audit row is M12's from G2b on, Р-32);
//  * `user_roles`, the PIN verifiers by level (privileged ->
//    `user_pin_credentials`, others -> `staff_pin_credentials`, Р-2), the
//    personal discount limits (`user_permission_overrides`);
//  * ONE rebuild of `users` in its final shape after the data is copied,
//    skipped when `role` is already gone (a level re-run);
//  * `work_sessions.branch_id`, `organizations.primary_owner_user_id`.
// Derived rows take the time stamps of their source user row (Р-28).
import '../../../access/role_model.dart';
import '../../../roles.dart';
import '../../../registries/permission_catalog.g.dart';
import '../legacy_v7/legacy_sql.dart';
import 'access_seed.dart';
import 'ddl.dart';
import 'migration_v8.dart';
import 'report.dart';

/// `_v7_users` (DB §4.4 M0): the v7 columns that leave `users` in M3.
const m3UsersSnapshot = M0Snapshot('_v7_users', {
  'users': [
    'id', 'role', 'pin_hash', 'pin_salt', 'failed_pin_attempts', 'locked_until', 'max_discount_percent', //
    'is_active', 'deleted_at',
  ],
}, 'SELECT id, role, pin_hash, pin_salt, failed_pin_attempts, locked_until, max_discount_percent, is_active, '
    'deleted_at FROM users');

/// The v7 role names (`roles.dart`); any other value is an unknown role.
final _v7RoleNames = [for (final r in Role.values) r.name];

/// `CASE … END` of the v7 role of `v.role` (unknown -> cashier, Role.parse).
String get _roleExpr =>
    "CASE WHEN v.role IN (${_v7RoleNames.map((r) => "'$r'").join(', ')}) THEN v.role ELSE 'cashier' END";

/// Limits of the v7 column `max_discount_percent` (DB §3.2.6; plus the
/// personal customer discount it also capped in v7, CANON §22 #9).
const m3DiscountKeys = [PermKeys.posDiscountManual, PermKeys.customersDiscountEdit];

Future<bool> hasTempTable(LegacySql db, String name) async =>
    (await db.select("SELECT 1 FROM sqlite_temp_master WHERE type = 'table' AND name = ?", [name])).isNotEmpty;

Future<void> m3Access(V8Run run) async {
  final db = run.db;
  final c = run.ctx;
  await seedOrgRoles(db, org: c.org, ts: c.seedTs);

  if (await hasTempTable(db, '_v7_users')) {
    run.usersMigrated = true;
    await db.exec('DROP TABLE IF EXISTS temp._v8_role_map');
    await db.exec('CREATE TEMP TABLE _v8_role_map (v7_role TEXT PRIMARY KEY, role_id TEXT NOT NULL, '
        'all_branches INTEGER NOT NULL, privileged INTEGER NOT NULL)');
    for (final r in Role.values) {
      final row = roleRowOf1x(r, c.org);
      await db.exec('INSERT INTO _v8_role_map (v7_role, role_id, all_branches, privileged) VALUES (?, ?, ?, ?)',
          [r.name, row.roleId, row.allBranches ? 1 : 0, isPrivileged1x(r) ? 1 : 0]);
    }

    // An unknown role is a cashier (Role.parse), visibly (DB §3.2.2, OQ-E5-22).
    final unknown = await db.select(
        'SELECT id, role FROM _v7_users WHERE role NOT IN (${_v7RoleNames.map((_) => '?').join(', ')}) ORDER BY id',
        _v7RoleNames);
    for (final u in unknown) {
      final data = {'reason': 'role_unknown', 'role': u['role'], 'mapped_to': Role.cashier.name};
      await run.conflict('users', '${u['id']}', data);
      run.report.roles.add(ReportItem('role_unknown', {'user_id': u['id'], 'role': u['role']}));
    }

    await db.exec(
        'INSERT OR IGNORE INTO user_roles (id, created_at, updated_at, deleted_at, user_id, role_id, branch_id) '
        "SELECT dp_uuid5('user_role:' || v.id || ':' || m.role_id || ':' || CASE m.all_branches WHEN 1 THEN '*' "
        'ELSE ? END), u.created_at, u.updated_at, u.deleted_at, v.id, m.role_id, '
        'CASE m.all_branches WHEN 1 THEN NULL ELSE ? END '
        'FROM _v7_users v JOIN users u ON u.id = v.id JOIN _v8_role_map m ON m.v7_role = $_roleExpr',
        [c.branch, c.branch]);

    // PIN verifiers by the level of the user at the migration (Р-2): v7
    // counted every wrong PIN and locked on each fifth (level = n / 5); v8
    // keeps the attempts since the last lock and the lock step (INV-12), so
    // the next lock comes after the same number of wrong PINs.
    for (final (table, entity, privileged) in [
      ('user_pin_credentials', 'pin', 1),
      ('staff_pin_credentials', 'spin', 0),
    ]) {
      await db.exec(
          'INSERT OR IGNORE INTO $table (id, created_at, updated_at, deleted_at, user_id, branch_id, pin_hash, '
          'pin_salt, pin_algo, pin_iterations, pin_key_epoch, must_change, pin_set_at, failed_attempts, '
          "locked_until, lock_level) SELECT dp_uuid5('$entity:' || v.id || ':' || ?), u.created_at, u.updated_at, "
          'u.deleted_at, v.id, ?, v.pin_hash, v.pin_salt, ?, ?, 1, 0, u.updated_at, v.failed_pin_attempts % 5, '
          'v.locked_until, MIN(v.failed_pin_attempts / 5, 3) '
          'FROM _v7_users v JOIN users u ON u.id = v.id JOIN _v8_role_map m ON m.v7_role = $_roleExpr '
          'WHERE m.privileged = ?',
          [c.branch, c.branch, pinAlgoLegacy, pinIterationsLegacy, privileged]);
    }

    // Two users with the same verifier (a copied row): both rows stay, the
    // PIN identifies nobody (errPinAmbiguous at login, as in v7). Equal PINs
    // under different salts cannot be found without the PIN; the login
    // refuses them the same way.
    for (final d in await db.select(
        "SELECT group_concat(id, ',') AS ids FROM (SELECT id, pin_hash, pin_salt FROM _v7_users "
        'WHERE deleted_at IS NULL AND is_active = 1 ORDER BY id) GROUP BY pin_hash, pin_salt HAVING COUNT(*) > 1')) {
      run.report.roles.add(ReportItem('pin_duplicate', {'user_ids': '${d['ids']}'}));
    }

    // The personal discount limit (DB §3.2.6, UR §10.3): a `limit` row for
    // every user whose v7 value differs from the role's `max_pct` (no
    // parameter = 100 %), whatever the role.
    for (final key in m3DiscountKeys) {
      await db.exec(
          'INSERT OR IGNORE INTO user_permission_overrides (id, created_at, updated_at, deleted_at, user_id, '
          "permission_key, branch_id, effect, params_json, set_by) SELECT dp_uuid5('user_perm:' || v.id || ':' || ? "
          "|| ':*'), u.created_at, u.updated_at, u.deleted_at, v.id, ?, NULL, 'limit', "
          "json_object('max_pct', v.max_discount_percent), NULL "
          'FROM _v7_users v JOIN users u ON u.id = v.id JOIN _v8_role_map m ON m.v7_role = $_roleExpr '
          'LEFT JOIN role_permissions rp ON rp.role_id = m.role_id AND rp.permission_key = ? AND rp.deleted_at IS NULL '
          "WHERE IFNULL(json_extract(rp.params_json, '\$.max_pct'), 100) <> v.max_discount_percent",
          [key, key, key]);
    }
    final templates = await db.select(
        'SELECT COUNT(*) AS n FROM _v7_users v JOIN _v8_role_map m ON m.v7_role = $_roleExpr '
        'JOIN roles r ON r.id = m.role_id WHERE r.is_template = 1');
    final total = await db.select('SELECT COUNT(*) AS n FROM _v7_users');
    run.report.counts['users_on_templates'] = (templates.first['n'] as num).toInt();
    run.report.counts['users_on_legacy_roles'] =
        (total.first['n'] as num).toInt() - (templates.first['n'] as num).toInt();
  }

  // ONE rebuild of `users` in its final v8 shape (DB §1.12 п. 2b), after the
  // role, PIN and limit data were copied above; skipped on a v8 shape.
  if ((await legacyColumnNames(db, 'users')).contains('role')) {
    await db.exec('DROP TABLE IF EXISTS users_v8');
    await db.exec(v8UsersDdl);
    await db.exec(
        'INSERT INTO users_v8 (id, created_at, updated_at, deleted_at, name, phone, email, cloud_uid, is_active, '
        'inactive_reason, deactivated_at, invite_status, home_branch_id, pin_min_length, sales_plan, '
        'commission_percent, last_login_at) SELECT id, created_at, updated_at, deleted_at, name, phone, NULL, NULL, '
        "is_active, NULL, NULL, 'none', ?, 4, sales_plan, commission_percent, last_login_at FROM users",
        [c.branch]);
    await db.exec('DROP TABLE users');
    await db.exec('ALTER TABLE users_v8 RENAME TO users');
  }
  for (final sql in v8UsersIndexes) {
    await db.exec(sql);
  }

  // Time sheet rows: the main branch (DB §3.2.8; `source` = manual by default).
  await db.exec('UPDATE work_sessions SET branch_id = ? WHERE branch_id IS NULL', [c.branch]);

  // The primary owner (SUB §1.2): the first owner by creation.
  await db.exec(
      'UPDATE organizations SET primary_owner_user_id = (SELECT u.id FROM user_roles ur '
      'JOIN roles r ON r.id = ur.role_id JOIN users u ON u.id = ur.user_id '
      "WHERE r.template_code = 'owner' AND ur.deleted_at IS NULL AND ur.revoked_at IS NULL "
      'ORDER BY u.deleted_at IS NOT NULL, u.created_at, u.id LIMIT 1) '
      'WHERE id = ? AND primary_owner_user_id IS NULL',
      [c.org]);
}

/// M11 (DB §4.4 M11 (2), (3)): for every user with an unsent v7 edit, the
/// derived rows (role assignments, PIN verifiers, limits) and «tombstones»:
/// soft-deleted `user_roles` rows with the ids of every other candidate role
/// (templates and migration roles, every branch and the main branch), so an
/// offline role change does not merge the old and the new role after sync.
Future<List<(String, String)>> m11AccessRows(V8Run run) async {
  final db = run.db;
  final c = run.ctx;
  if (!await hasTempTable(db, '_v8_pending')) return const [];
  final users = await db.select(
      "SELECT u.id AS id, u.updated_at AS ts FROM _v8_pending p JOIN users u ON u.id = p.entity_id "
      "WHERE p.entity = 'users' ORDER BY u.id");
  final out = <(String, String)>[];
  final candidates = [
    for (final t in RoleTemplates.templates) templateRoleId(t.code, c.org),
    for (final l in RoleTemplates.legacy)
      if (legacyRoleNeeded(Role.parse(l.v7Role))) legacyRoleId(l.v7Role, c.org),
  ];
  for (final u in users) {
    final id = '${u['id']}';
    for (final t in ['user_roles', 'user_pin_credentials', 'staff_pin_credentials', 'user_permission_overrides']) {
      for (final r in await db.select('SELECT id FROM $t WHERE user_id = ? AND deleted_at IS NULL ORDER BY id', [id])) {
        out.add((t, '${r['id']}'));
      }
    }
    for (final roleId in candidates) {
      for (final branch in [null, c.branch]) {
        final rowId = userRoleId(id, roleId, branch);
        final live = await db.select('SELECT 1 FROM user_roles WHERE id = ?', [rowId]);
        if (live.isNotEmpty) continue;
        await db.exec(
            'INSERT OR IGNORE INTO user_roles (id, created_at, updated_at, deleted_at, user_id, role_id, branch_id) '
            'VALUES (?, ?, ?, ?, ?, ?, ?)',
            [rowId, u['ts'], u['ts'], u['ts'], id, roleId, branch]);
        out.add(('user_roles', rowId));
      }
    }
  }
  return out;
}
