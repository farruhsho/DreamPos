// The roles and permissions of DreamPOS 1.x (v7 `Role`/`Perm`) in pure Dart:
// the migration (lib/core/db/migration/) and the core role model
// (lib/core/access/role_model.dart) use them without Flutter. The labels are
// in lib/core/permissions.dart (UI language).

/// Role-based access control.
enum Role {
  owner,
  admin,
  manager,
  cashier,
  storekeeper;

  static Role parse(String s) =>
      Role.values.firstWhere((r) => r.name == s, orElse: () => Role.cashier);
}

enum Perm {
  sell,
  applyDiscount,
  voidSale,
  refund,
  openCloseShift,
  cashInOut,
  viewProducts,
  editProducts,
  editPrices,
  viewCost,
  stockOps, // receipts, write-offs, inventory counts
  purchasing,
  viewCustomers,
  editCustomers,
  manageDebts,
  managePromotions,
  viewReports,
  viewAllShifts,
  manageStaff,
  manageSettings,
  viewAudit,
}

const _rolePerms = <Role, Set<Perm>>{
  Role.owner: {...Perm.values},
  Role.admin: {...Perm.values},
  Role.manager: {
    Perm.sell,
    Perm.applyDiscount,
    Perm.voidSale,
    Perm.refund,
    Perm.openCloseShift,
    Perm.cashInOut,
    Perm.viewProducts,
    Perm.editProducts,
    Perm.editPrices,
    Perm.viewCost,
    Perm.stockOps,
    Perm.purchasing,
    Perm.viewCustomers,
    Perm.editCustomers,
    Perm.manageDebts,
    Perm.managePromotions,
    Perm.viewReports,
    Perm.viewAllShifts,
  },
  Role.cashier: {
    Perm.sell,
    Perm.openCloseShift,
    Perm.cashInOut,
    Perm.viewProducts,
    Perm.viewCustomers,
    Perm.editCustomers,
  },
  Role.storekeeper: {
    Perm.viewProducts,
    Perm.editProducts,
    Perm.viewCost,
    Perm.stockOps,
    Perm.purchasing,
  },
};

extension RolePerms on Role {
  bool can(Perm p) => _rolePerms[this]!.contains(p);
}

/// The 1.x role and manual discount limit of a user as the access tables
/// held them when last read (sign-in, user created or edited; E5 G2a: the
/// role lives in `user_roles`, the limit in `user_permission_overrides`).
/// A session decides with these values (`Session`, lib/core/providers.dart;
/// the session snapshot of OQ-P2).
typedef UserProfile = ({Role role, double maxDiscountPercent});

abstract final class UserProfiles {
  static final Map<String, UserProfile> _byUser = {};

  static void note(String userId, Role role, double maxDiscountPercent) =>
      _byUser[userId] = (role: role, maxDiscountPercent: maxDiscountPercent);

  static UserProfile? of(String userId) => _byUser[userId];

  /// Tests: forget everything.
  static void reset() => _byUser.clear();
}
