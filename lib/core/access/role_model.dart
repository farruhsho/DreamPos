// The role model of v8 in pure Dart (DB §3.2.2-§3.2.5, §4.2; UR §4, §10;
// E5_SCHEMA_FREEZE Р-2, Р-18): the template and 1.x migration roles of an
// organization, their deterministic ids, permission keys and limits, which
// v7 role keeps its own «… (как в DreamPOS 1.x)» role, the role of the 1.x
// screens a role row stands for and the PIN level of a set of rights.
//
// Code constants only (lib/core/registries/role_templates.g.dart,
// permission_catalog.g.dart, lib/core/roles.dart), so every register
// of a shop derives the same rows: used by migration step M3, by OrgFactory
// for a new organization, by the resolver of M03 and by the staff screens.
import '../ids/effect_key.dart';
import '../roles.dart';
import '../registries/permission_catalog.g.dart';
import '../registries/role_templates.g.dart';

export '../registries/role_templates.g.dart';

// ------------------------------------------------------------ v7 rights

/// Keys the adapter adds to the UR §10.2 table so that every v7 role keeps
/// exactly the capabilities of 1.x (gaps of §10.2 found in the code).
///
/// The personal customer discount is editable by every role with
/// `editCustomers` in 1.x (customer_editor.dart, customer_repo.dart), cashiers
/// included, so `editCustomers` also maps to `customers.discount.edit`; the
/// key carries `max_pct` = the user's v7 `max_discount_percent` (CANON §22
/// #9, OQ-P5; migrated to `user_permission_overrides`, M3).
const Map<Perm, List<String>> legacyAdapterGaps = {
  Perm.editCustomers: [PermKeys.customersDiscountEdit],
};

final Map<Role, Set<String>> _legacyCache = {};

/// Catalog keys of a v7 [role] (UR §10.2): owner holds every catalog key
/// (owner-only ones included); every other role holds the union of the
/// §10.2 rows of its `Perm`s, the conditional rows whose `Perm`s it all has,
/// the [legacyAdapterGaps] and the base keys `self.*`.
Set<String> legacyKeysOf(Role role) => _legacyCache[role] ??= Set.unmodifiable(_computeLegacy(role));

Set<String> _computeLegacy(Role role) {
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

/// Keys of a stored v7 role name; an unknown name is a cashier, the same as
/// [Role.parse].
Set<String> legacyKeysOfName(String role) => legacyKeysOf(Role.parse(role));

// ------------------------------------------------------------ templates

final Map<String, RoleTemplateSpec> _templates = {for (final t in RoleTemplates.templates) t.code: t};

/// The template [code] (`owner`, `admin`, …).
RoleTemplateSpec roleTemplate(String code) => _templates[code] ?? (throw ArgumentError.value(code, 'code'));

/// The migration role spec of the v7 role [v7Role] (manager, cashier,
/// storekeeper).
LegacyRoleSpec legacyRoleSpec(String v7Role) =>
    RoleTemplates.legacy.firstWhere((l) => l.v7Role == v7Role, orElse: () => throw ArgumentError.value(v7Role));

/// Id of the template [code] of [orgId]: `dp_uuid5('v8:role:' || code || ':'
/// || org)` (DB §4.2), the same in the migration and for a new organization.
String templateRoleId(String code, String orgId) => v8MigrationId('role:$code:$orgId');

/// Id of the migration role of the v7 role [v7Role]:
/// `dp_uuid5('v8:role_legacy:' || v7_role || ':' || org)` (DB §4.2).
String legacyRoleId(String v7Role, String orgId) => v8MigrationId('role_legacy:$v7Role:$orgId');

/// `naturalId('role_perm', role_id, permission_key)` (DB §3.2.3).
String rolePermissionId(String roleId, String key) => naturalId('role_perm', [roleId, key]);

/// `naturalId('user_role', user_id, role_id, branch_id ?? '*')` (DB §3.2.4).
String userRoleId(String userId, String roleId, String? branchId) =>
    naturalId('user_role', [userId, roleId, branchId]);

/// `naturalId('pin' | 'spin', user_id, branch_id)` (DB §3.2.5).
String pinCredentialId(String userId, String branchId, {required bool privileged}) =>
    naturalId(privileged ? 'pin' : 'spin', [userId, branchId]);

/// `naturalId('user_perm', user_id, permission_key, branch_id ?? '*')` (DB §3.2.6).
String overrideId(String userId, String key, String? branchId) => naturalId('user_perm', [userId, key, branchId]);

/// The `max_pct` of a stored limit object that means «no limit» (UR §2.5:
/// a missing parameter or null is no limit; 100 % of a discount is the same).
const noLimitPct = 100.0;

/// Whether the template's limit parameters of [key] restrict anything.
bool _limited(String? params) {
  if (params == null) return false;
  // `{"max_pct":100}` of owner and admin: the whole discount, no limit.
  return params != '{"max_pct":100}';
}

/// Keys of the v7 role [role] the template does not cover, or covers with a
/// limit (UR §10.4 п. 1-3: «с точностью до новых прав»).
bool _templateMatches(Role role, RoleTemplateSpec t) {
  final v7 = legacyKeysOf(role).difference(PermKeys.self);
  for (final k in v7) {
    if (!t.permissions.containsKey(k) || _limited(t.permissions[k])) return false;
  }
  for (final k in t.permissions.keys) {
    if (v7.contains(k)) continue;
    // a right of the template the role did not have: only a right that did
    // not exist in 1.x (catalog status «new») keeps the template
    if (!_newKeys.contains(k)) return false;
  }
  return true;
}

/// Catalog keys of status «new»: rights that did not exist in 1.x.
const Set<String> _newKeys = PermissionCatalog.newInV8;

/// Template codes of the 1.x roles (UR §10.1).
const _templateOf1x = {
  Role.owner: RoleTemplateCodes.owner,
  Role.admin: RoleTemplateCodes.admin,
  Role.manager: RoleTemplateCodes.branchManager,
  Role.cashier: RoleTemplateCodes.cashier,
  Role.storekeeper: RoleTemplateCodes.storekeeper,
};

final Map<Role, bool> _legacyNeeded = {};

/// Whether the v7 [role] keeps its own role «… (как в DreamPOS 1.x)» (UR
/// §10.4): owner and admin always take their template (DB §3.2.2, §4.4 M3
/// `_v8_role_map`); manager, cashier and storekeeper take the template only
/// when their v7 rights equal it up to rights new in v8 and without limits.
bool legacyRoleNeeded(Role role) => _legacyNeeded[role] ??=
    role != Role.owner && role != Role.admin && !_templateMatches(role, roleTemplate(_templateOf1x[role]!));

/// The role row a 1.x [role] stands for in [orgId] (migration and the staff
/// screens): template or migration role, and whether it covers every branch
/// (owner, admin: `branch_id` NULL; DB §4.2).
({String roleId, bool allBranches}) roleRowOf1x(Role role, String orgId) => (
      roleId: legacyRoleNeeded(role) ? legacyRoleId(role.name, orgId) : templateRoleId(_templateOf1x[role]!, orgId),
      allBranches: role == Role.owner || role == Role.admin,
    );

/// The 1.x role of a role row (the screens of 1.x show five roles): a
/// migration role -> its v7 role; a template -> its 1.x counterpart (the four
/// templates without one map to the nearest 1.x role).
Role roleOfRow({String? templateCode, String? basedOnTemplate, bool isLegacy = false}) {
  if (isLegacy && basedOnTemplate != null) {
    for (final l in RoleTemplates.legacy) {
      if (l.basedOnTemplate == basedOnTemplate) return Role.parse(l.v7Role);
    }
  }
  final code = templateCode ?? basedOnTemplate;
  return switch (code) {
    RoleTemplateCodes.owner => Role.owner,
    RoleTemplateCodes.admin => Role.admin,
    RoleTemplateCodes.branchManager || RoleTemplateCodes.accountant => Role.manager,
    RoleTemplateCodes.storekeeper => Role.storekeeper,
    _ => Role.cashier,
  };
}

/// Order of the 1.x roles when a user holds several (the widest first).
const roleRank = [Role.owner, Role.admin, Role.manager, Role.storekeeper, Role.cashier];

/// Permission keys of the role row of the 1.x [role] (without `self.*`):
/// the template's keys, or the v7 set of a migration role.
Set<String> roleRowKeysOf1x(Role role) => legacyRoleNeeded(role)
    ? legacyKeysOf(role).difference(PermKeys.self)
    : roleTemplate(_templateOf1x[role]!).permissions.keys.toSet();

/// Rights of the template of a 1.x role that the role did not have in 1.x
/// (admin: rights of features 1.x does not have, UR §10.4 п. 2); empty for a
/// migration role.
Set<String> templateExtrasOf1x(Role role) => legacyRoleNeeded(role)
    ? const {}
    : roleRowKeysOf1x(role).difference(legacyKeysOf(role));

/// Limit parameters of [key] in the role row of the 1.x [role]: the
/// template's canonical JSON, null for a migration role (no limits, Р-18).
String? roleRowParamsOf1x(Role role, String key) =>
    legacyRoleNeeded(role) ? null : roleTemplate(_templateOf1x[role]!).permissions[key];

// ------------------------------------------------------------ PIN level

final Set<String> _criticalKeys = {
  for (final s in PermissionCatalog.all)
    if (s.risk == PermRisk.critical) s.key,
};

/// Whether an employee with [keys] (rights of the roles) is privileged for
/// the PIN tables (DB §3.2.5, INV-11, Р-2): owner, administrator, PIN length
/// of an approver (>= 6), `approvals.approve` or a right of risk K. A
/// privileged employee's verifier lives in `user_pin_credentials`, the
/// others' in `staff_pin_credentials`.
bool isPrivilegedLevel(Iterable<String> keys, {bool ownerOrAdmin = false, int pinMinLength = 4}) {
  if (ownerOrAdmin || pinMinLength >= 6) return true;
  for (final k in keys) {
    if (k == PermKeys.approvalsApprove || _criticalKeys.contains(k)) return true;
  }
  return false;
}

/// PIN level of the 1.x [role] (its role row).
bool isPrivileged1x(Role role) =>
    isPrivilegedLevel(roleRowKeysOf1x(role), ownerOrAdmin: role == Role.owner || role == Role.admin);

/// Algorithm of the PIN verifiers E5 writes (Р-8: the pepper is E6).
const pinAlgoLegacy = 'sha256_i20000';

/// Iterations of [pinAlgoLegacy] (`pin.dart`).
const pinIterationsLegacy = 20000;
