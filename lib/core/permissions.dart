import '../l10n/l10n.dart';

/// Role-based access control.
enum Role {
  owner,
  admin,
  manager,
  cashier,
  storekeeper;

  /// Localized name in [l].
  String labelIn(AppLocalizations l) => switch (this) {
        Role.owner => l.roleOwner,
        Role.admin => l.roleAdmin,
        Role.manager => l.roleManager,
        Role.cashier => l.roleCashier,
        Role.storekeeper => l.roleStorekeeper,
      };

  /// Localized name in the UI language.
  String get label => labelIn(L.current);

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

/// Label of a permission in [loc] (default: the UI language), e.g. for the
/// roles table and the «Нужно право «…»» reason (ПР‑211).
String permLabel(Perm p, [AppLocalizations? loc]) {
  final l = loc ?? L.current;
  return switch (p) {
    Perm.sell => l.staffPermSell,
    Perm.applyDiscount => l.staffPermApplyDiscount,
    Perm.voidSale => l.staffPermVoidSale,
    Perm.refund => l.staffPermRefund,
    Perm.openCloseShift => l.staffPermOpenCloseShift,
    Perm.cashInOut => l.staffPermCashInOut,
    Perm.viewProducts => l.staffPermViewProducts,
    Perm.editProducts => l.staffPermEditProducts,
    Perm.editPrices => l.staffPermEditPrices,
    Perm.viewCost => l.staffPermViewCost,
    Perm.stockOps => l.staffPermStockOps,
    Perm.purchasing => l.staffPermPurchasing,
    Perm.viewCustomers => l.staffPermViewCustomers,
    Perm.editCustomers => l.staffPermEditCustomers,
    Perm.manageDebts => l.staffPermManageDebts,
    Perm.managePromotions => l.staffPermManagePromotions,
    Perm.viewReports => l.staffPermViewReports,
    Perm.viewAllShifts => l.staffPermViewAllShifts,
    Perm.manageStaff => l.staffPermManageStaff,
    Perm.manageSettings => l.staffPermManageSettings,
    Perm.viewAudit => l.staffPermViewAudit,
  };
}
