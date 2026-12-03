// UR §2.6: the one place that computes a user's effective rights.
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/access/role_model.dart';
import '../../../core/db/database.dart';
import '../../../core/permissions.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../../domain/posting/command_context.dart';
import '../../../domain/posting/posting_guard.dart';
import '../../m01_tenancy/data/org_factory.dart';
import 'access_records.dart';

/// Effective rights of one user in one branch at one moment (UR §2.6).
final class EffectivePermissions {
  const EffectivePermissions({
    required this.userId,
    required this.name,
    required this.exists,
    required this.active,
    required this.role,
    required this.keys,
    required this.limits,
    this.lockedUntil,
    this.rolesVersion,
  });

  final String userId;

  /// Display name (approver messages); the id when the row is missing.
  final String name;

  /// The `users` row exists.
  final bool exists;

  /// Exists, `is_active` and not deleted. An inactive user holds no keys.
  final bool active;

  /// The 1.x role name of the user's assignments (`Role.name`; the session
  /// snapshot of OQ-P2), null when the row is missing.
  final String? role;

  /// Keys after the subscription/plan mask, `self.*` included.
  final Set<String> keys;

  /// Limit values by `"<key>.<param>"` (UR §2.5); a missing entry or null is
  /// "no limit", 0 is "always needs approval" (ПР-U02).
  final Map<String, Object?> limits;

  /// The later of the sign-in and approver locks of the user's PIN verifier
  /// (DB §3.2.5); checked for approvers (UR §6.2 p.2).
  final DateTime? lockedUntil;

  /// `updated_at` of the user row (UR §11.2 p.3 `roles_version`).
  final DateTime? rolesVersion;

  bool has(String key) => keys.contains(key);

  /// Limit [param] of [key] (null = no limit).
  Object? limit(String key, String param) => limits['$key.$param'];

  bool lockedAt(DateTime at) => lockedUntil != null && lockedUntil!.isAfter(at);
}

abstract interface class PermissionResolver {
  /// Reads the user inside the caller's transaction (when there is one).
  Future<EffectivePermissions> resolve(String userId, {String branchId = kSingleBranchId});

  /// Keys of a 1.x role name without reading a user (the session snapshot
  /// of OQ-P2, the UI-gate equivalence test).
  Set<String> keysOfRole(String role);
}

/// The v8 resolver over `user_roles`, `role_permissions` and
/// `user_permission_overrides` (UR §2.6, DB §3.2.4):
///  * assignments that hold now (not revoked or deleted, inside
///    `valid_from`/`valid_to`) and cover the branch (`branch_id` NULL or the
///    branch); a key of scope O* only from an assignment of every branch;
///  * keys = the union of the roles' keys (keys outside the catalog are
///    ignored) minus the `deny` exceptions of the branch or of every branch,
///    through the subscription mask, plus `self.*`;
///  * a parameter = the branch's `limit` exception -> the «every branch» one
///    -> the maximum over the roles (no value in a role = no limit, which
///    wins); `{"level": n}` reads `settings.limit_level_n` (0 when unset).
/// [limitsOverride] (tests only) sets limits per 1.x role name (`'*'` = every
/// role): `{'cashier': {'pos.return.receipt.max_amount': 5000}}`.
final class TablePermissionResolver implements PermissionResolver {
  TablePermissionResolver(
    this.db, {
    this.entitlements = const PassThroughEntitlements(),
    this.limitsOverride = const {},
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final EntitlementsPort entitlements;
  final Map<String, Map<String, Object?>> limitsOverride;
  final DateTime Function() _clock;

  @override
  Set<String> keysOfRole(String role) => {
        for (final k in roleRowKeysOf1x(Role.parse(role))) if (entitlements.allows(k)) k,
        ...PermKeys.self,
      };

  Future<List<Map<String, Object?>>> _q(String sql, [List<Object?> args = const []]) async =>
      [for (final x in await db.customSelect(sql, variables: [for (final a in args) Variable(a)]).get()) x.data];

  @override
  Future<EffectivePermissions> resolve(String userId, {String branchId = kSingleBranchId}) async {
    final u = (await _q('SELECT id, name, is_active, deleted_at, updated_at FROM users WHERE id = ?', [userId]))
        .firstOrNull;
    if (u == null) {
      return EffectivePermissions(
          userId: userId, name: userId, exists: false, active: false, role: null, keys: const {}, limits: const {});
    }
    final org = await OrgFactory(db).current();
    final branch = branchId == kSingleBranchId ? org?.branchId : branchId;
    final at = _clock().millisecondsSinceEpoch ~/ 1000;
    final assignments = await _q(
        'SELECT ur.role_id AS rid, ur.branch_id AS b, r.template_code AS tc, r.based_on_template AS bt, '
        'r.is_legacy AS il FROM user_roles ur JOIN roles r ON r.id = ur.role_id '
        'WHERE ur.user_id = ? AND ur.deleted_at IS NULL AND ur.revoked_at IS NULL AND r.deleted_at IS NULL '
        'AND r.is_active = 1 AND (ur.valid_from IS NULL OR ur.valid_from <= ?) '
        'AND (ur.valid_to IS NULL OR ur.valid_to > ?) AND (ur.branch_id IS NULL OR ur.branch_id IS ?)',
        [userId, at, at, branch]);
    var role = Role.cashier;
    var rank = roleRank.length;
    final allBranchRoles = <String>{};
    for (final a in assignments) {
      final r = roleOfRow(templateCode: a['tc'] as String?, basedOnTemplate: a['bt'] as String?, isLegacy: a['il'] == 1);
      final i = roleRank.indexOf(r);
      if (i < rank) {
        rank = i;
        role = r;
      }
      if (a['b'] == null) allBranchRoles.add(a['rid']! as String);
    }
    final roleIds = {for (final a in assignments) a['rid']! as String};
    final active = u['is_active'] == 1 && u['deleted_at'] == null;
    final keys = <String>{};
    // key -> param -> values over the roles (null = no limit in that role)
    final params = <String, List<Map<String, Object?>?>>{};
    if (roleIds.isNotEmpty) {
      for (final r in await _q(
          'SELECT role_id AS rid, permission_key AS k, params_json AS p FROM role_permissions '
          'WHERE deleted_at IS NULL AND role_id IN (${List.filled(roleIds.length, '?').join(', ')})',
          [...roleIds])) {
        final k = r['k']! as String;
        final spec = permissionSpecOf(k);
        if (spec == null) continue; // a key of a newer build gives nothing
        if (spec.scope == PermScope.orgOnly && !allBranchRoles.contains(r['rid'])) continue;
        keys.add(k);
        final p = r['p'] as String?;
        (params[k] ??= []).add(p == null ? null : (jsonDecode(p) as Map).cast<String, Object?>());
      }
    }
    // personal exceptions: the branch's first, then «every branch»
    final overrides = await _q(
        "SELECT permission_key AS k, effect AS e, params_json AS p, branch_id AS b FROM user_permission_overrides "
        'WHERE user_id = ? AND deleted_at IS NULL AND (branch_id IS NULL OR branch_id IS ?) ORDER BY branch_id IS NULL',
        [userId, branch]);
    for (final o in overrides) {
      if (o['e'] == 'deny') keys.remove(o['k']);
    }
    final levels = <int, num>{};
    Future<Object?> resolveValue(Object? v) async {
      if (v is Map && v['level'] is num) {
        final n = (v['level']! as num).toInt();
        if (!levels.containsKey(n)) {
          final s = await db.getSetting('limit_level_$n');
          levels[n] = num.tryParse(s ?? '') ?? 0;
        }
        return levels[n];
      }
      return v;
    }

    final limits = <String, Object?>{};
    for (final k in keys) {
      final spec = permissionSpecOf(k)!;
      for (final param in spec.limits) {
        // roles: null in any role (or a role without parameters) = no limit
        Object? value;
        var unlimited = false;
        for (final p in params[k] ?? const <Map<String, Object?>?>[]) {
          final raw = p?[param];
          if (raw == null) {
            unlimited = true;
            break;
          }
          final v = await resolveValue(raw);
          if (v is num && (value == null || (value is num && v > value))) value = v;
          if (v is bool && (value == null || v == true)) value = v;
        }
        Object? result = unlimited ? null : value;
        for (final o in overrides) {
          if (o['k'] != k || o['e'] != 'limit' || o['p'] == null) continue;
          final m = (jsonDecode(o['p']! as String) as Map).cast<String, Object?>();
          if (m.containsKey(param)) {
            result = await resolveValue(m[param]);
            break; // the branch's exception wins over «every branch»
          }
        }
        limits['$k.$param'] = result;
      }
    }
    final masked = active ? {for (final k in keys) if (entitlements.allows(k)) k, ...PermKeys.self} : const <String>{};
    final access = await AccessRecords(db, clock: _clock).of(userId);
    return EffectivePermissions(
      userId: userId,
      name: u['name']! as String,
      exists: true,
      active: active,
      role: role.name,
      keys: masked,
      limits: {
        for (final e in limits.entries)
          if (masked.contains(e.key.substring(0, e.key.lastIndexOf('.')))) e.key: e.value,
        ...?limitsOverride['*'],
        ...?limitsOverride[role.name],
      },
      lockedUntil: access?.approverLockedUntil(_clock()),
      rolesVersion: _ts(u['updated_at']),
    );
  }
}

DateTime? _ts(Object? v) => v is int ? DateTime.fromMillisecondsSinceEpoch(v * 1000) : null;

/// Catalog row of [key] (null for keys outside the catalog, e.g. `self.*`).
PermissionSpec? permissionSpec(String key) => _specs[key];

/// Same as [permissionSpec] (used inside the resolver).
PermissionSpec? permissionSpecOf(String key) => _specs[key];

final Map<String, PermissionSpec> _specs = {for (final s in PermissionCatalog.all) s.key: s};
