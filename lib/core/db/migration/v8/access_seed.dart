// The role rows of an organization (DB §3.2.2-§3.2.3, §4.2; UR §4, §10.4;
// E5 G2a): the eight templates with their `role_permissions` and the
// migration roles «… (как в DreamPOS 1.x)» of the v7 roles whose rights
// differ from the template. Deterministic ids and the organization's seed
// time stamp, so every register of a shop writes identical rows (Р-28).
// Written by migration step M3 and by OrgFactory for a new organization
// (the same rows: a new shop keeps the five roles of the 1.x screens with
// exactly the 1.x rights, OQ-E5-41).
import '../../../access/role_model.dart';
import '../../../ids/effect_key.dart';
import '../../../roles.dart';
import '../legacy_v7/legacy_sql.dart';
import 'seed_names.dart';

/// Inserts (INSERT OR IGNORE) the roles of [org] stamped [ts] (Unix seconds).
/// [quiet]: with the change-capture triggers silenced (a new organization:
/// the rows are identical on every register and never queued; the
/// migration silences them itself, M0).
Future<void> seedOrgRoles(LegacySql db, {required String org, required int ts, bool quiet = false}) async {
  if (quiet) {
    final flag = await db.select('SELECT applying FROM sync_flags WHERE id = 1');
    if (flag.isNotEmpty) {
      await db.exec('UPDATE sync_flags SET applying = 1 WHERE id = 1');
      try {
        await seedOrgRoles(db, org: org, ts: ts);
      } finally {
        await db.exec('UPDATE sync_flags SET applying = ? WHERE id = 1', [flag.first['applying']]);
      }
      return;
    }
  }
  final roles = <List<Object?>>[];
  final perms = <List<Object?>>[];
  for (final t in RoleTemplates.templates) {
    final id = templateRoleId(t.code, org);
    final name = roleTemplateSeedNames[t.code]!;
    roles.add([id, ts, ts, name, normKey(name), 1, t.code, null, 0, RoleTemplates.catalogVersion, t.sortOrder]);
    for (final e in t.permissions.entries) {
      perms.add([rolePermissionId(id, e.key), ts, ts, id, e.key, e.value]);
    }
  }
  for (final l in RoleTemplates.legacy) {
    final role = Role.parse(l.v7Role);
    if (!legacyRoleNeeded(role)) continue;
    final id = legacyRoleId(l.v7Role, org);
    final name = legacyRoleSeedNames[l.v7Role]!;
    roles.add([id, ts, ts, name, normKey(name), 0, null, l.basedOnTemplate, 1, RoleTemplates.catalogVersion, l.sortOrder]);
    // the v7 rights without limits (Р-18, DB §4.2: params_json NULL)
    for (final k in (roleRowKeysOf1x(role).toList()..sort())) {
      perms.add([rolePermissionId(id, k), ts, ts, id, k, null]);
    }
  }
  await _insertAll(
      db,
      'INSERT OR IGNORE INTO roles (id, created_at, updated_at, name, name_key, is_template, template_code, '
      'based_on_template, is_legacy, catalog_version, sort_order, is_active) VALUES ',
      '(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1)',
      roles);
  await _insertAll(
      db,
      'INSERT OR IGNORE INTO role_permissions (id, created_at, updated_at, role_id, permission_key, params_json) VALUES ',
      '(?, ?, ?, ?, ?, ?)',
      perms);
}

/// Multi-row INSERT in chunks (well under SQLite's variable limit).
Future<void> _insertAll(LegacySql db, String head, String tuple, List<List<Object?>> rows) async {
  const chunk = 100;
  for (var i = 0; i < rows.length; i += chunk) {
    final part = rows.sublist(i, i + chunk > rows.length ? rows.length : i + chunk);
    await db.exec('$head${List.filled(part.length, tuple).join(', ')}', [for (final r in part) ...r]);
  }
}
