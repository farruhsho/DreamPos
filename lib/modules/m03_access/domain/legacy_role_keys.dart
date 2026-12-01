// UR §10.2: the v7 roles (Role/Perm, lib/core/permissions.dart) expressed as
// catalog keys. The table itself is generated data (LegacyPermMap in
// lib/core/registries/permission_catalog.g.dart); this file only closes it.
import '../../../core/permissions.dart';
import '../../../core/registries/permission_catalog.g.dart';

/// Keys the adapter adds to the UR §10.2 table so that every v7 role keeps
/// exactly today's capabilities (gaps of §10.2 found in the code).
///
/// G1: the personal customer discount is editable by every role with
/// `editCustomers` today (customer_editor.dart, customer_repo.dart), cashiers
/// included, so `editCustomers` also maps to `customers.discount.edit`; since Э0 the key
/// carries `max_pct = users.max_discount_percent` (CANON §22 #9, closes OQ-P5;
/// `LegacyRolePermissionResolver.limitsOf`), checked by `CustomerRepo.save`.
const Map<Perm, List<String>> legacyAdapterGaps = {
  Perm.editCustomers: [PermKeys.customersDiscountEdit],
};

final Map<Role, Set<String>> _cache = {};

/// Catalog keys of a v7 [role]: owner holds every catalog key (owner-only
/// ones included); every other role holds the union of the §10.2 rows of its
/// `Perm`s, the conditional rows whose `Perm`s it all has, the [legacyAdapterGaps]
/// and the base keys `self.*`.
Set<String> legacyKeysOf(Role role) => _cache[role] ??= Set.unmodifiable(_compute(role));

Set<String> _compute(Role role) {
  if (role == Role.owner) return {...PermKeys.all, ...PermKeys.self};
  final perms = {for (final p in Perm.values) if (role.can(p)) p.name};
  final keys = <String>{...PermKeys.self};
  for (final p in perms) {
    keys.addAll(LegacyPermMap.byPerm[p] ?? const []);
  }
  for (final c in LegacyPermMap.conditional) {
    if (c.allOf.every(perms.contains)) keys.addAll(c.keys);
  }
  for (final e in legacyAdapterGaps.entries) {
    if (role.can(e.key)) keys.addAll(e.value);
  }
  return keys;
}

/// Keys of a stored role name (`users.role`); an unknown name is a cashier,
/// the same as [Role.parse].
Set<String> legacyKeysOfName(String role) => legacyKeysOf(Role.parse(role));
