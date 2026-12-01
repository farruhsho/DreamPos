// UR §2.6: the one place that computes a user's effective rights.
import '../../../core/db/database.dart';
import '../../../core/permissions.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../../domain/posting/command_context.dart';
import '../../../domain/posting/posting_guard.dart';
import 'legacy_role_keys.dart';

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

  /// Stored role name (`users.role`), null when the row is missing.
  final String? role;

  /// Keys after the subscription/plan mask, `self.*` included.
  final Set<String> keys;

  /// Limit values by `"<key>.<param>"` (UR §2.5); a missing entry or null is
  /// "no limit", 0 is "always needs approval" (ПР-U02).
  final Map<String, Object?> limits;

  /// `users.locked_until` (wrong-PIN lock); checked for approvers (UR §6.2 p.2).
  final DateTime? lockedUntil;

  /// v7: `users.updated_at` of the row (UR §11.2 p.3 `roles_version`).
  final DateTime? rolesVersion;

  bool has(String key) => keys.contains(key);

  /// Limit [param] of [key] (null = no limit).
  Object? limit(String key, String param) => limits['$key.$param'];

  bool lockedAt(DateTime at) => lockedUntil != null && lockedUntil!.isAfter(at);
}

abstract interface class PermissionResolver {
  /// Reads the user inside the caller's transaction (when there is one).
  Future<EffectivePermissions> resolve(String userId, {String branchId = kSingleBranchId});

  /// Keys of a stored role name without reading a user (the session
  /// snapshot of OQ-P2, the UI-gate equivalence test).
  Set<String> keysOfRole(String role);
}

/// The v7 resolver: rights come from the stored `Role` through the UR §10.2
/// adapter ([legacyKeysOf]); the v8 resolver (`user_roles`,
/// `role_permissions`, `user_permission_overrides`) replaces it in E5.
///
/// Limits on v7: every parameter is null (no limit) except the manual
/// discount, `pos.discount.manual.max_pct = users.max_discount_percent`, so the
/// only approval that can be needed in production is today's discount one,
/// and the personal customer discount `customers.discount.edit.max_pct`
/// (same column, approval mode «none»: over the limit is refused, §22 #9).
/// [limitsOverride] (tests only) sets limits per role name (`'*'` = every
/// role): `{'cashier': {'pos.return.receipt.max_amount': 5000}}`.
final class LegacyRolePermissionResolver implements PermissionResolver {
  LegacyRolePermissionResolver(
    this.db, {
    this.entitlements = const PassThroughEntitlements(),
    this.limitsOverride = const {},
  });

  final AppDatabase db;
  final EntitlementsPort entitlements;
  final Map<String, Map<String, Object?>> limitsOverride;

  @override
  Set<String> keysOfRole(String role) =>
      {for (final k in legacyKeysOfName(role)) if (entitlements.allows(k)) k};

  @override
  Future<EffectivePermissions> resolve(String userId, {String branchId = kSingleBranchId}) async {
    // Branch: v7 has one branch and every legacy assignment covers it, so the
    // scope B/O/O* of the catalog is a no-op here (E5: user_roles.branch_id).
    final u = await (db.select(db.users)..where((t) => t.id.equals(userId))).getSingleOrNull();
    if (u == null) {
      return EffectivePermissions(
          userId: userId, name: userId, exists: false, active: false, role: null, keys: const {}, limits: const {});
    }
    final active = u.isActive && u.deletedAt == null;
    return EffectivePermissions(
      userId: u.id,
      name: u.name,
      exists: true,
      active: active,
      role: u.role,
      keys: active ? keysOfRole(u.role) : const {},
      limits: limitsOf(u),
      lockedUntil: u.lockedUntil,
      rolesVersion: u.updatedAt,
    );
  }

  /// Limits of a user row (v7: the manual discount and the personal customer
  /// discount, both capped by `users.max_discount_percent` (CANON §22 #9,
  /// OQ-P5), plus test overrides).
  Map<String, Object?> limitsOf(User u) => {
        '${PermKeys.posDiscountManual}.max_pct': u.maxDiscountPercent,
        '${PermKeys.customersDiscountEdit}.max_pct': u.maxDiscountPercent,
        ...?limitsOverride['*'],
        ...?limitsOverride[Role.parse(u.role).name],
      };
}

/// Catalog row of [key] (null for keys outside the catalog, e.g. `self.*`).
PermissionSpec? permissionSpec(String key) => _specs[key];

final Map<String, PermissionSpec> _specs = {for (final s in PermissionCatalog.all) s.key: s};
