// Labels of the 1.x roles and permissions (UI language); the enums are in
// lib/core/roles.dart (pure Dart).
import '../l10n/l10n.dart';
import 'roles.dart';

export 'roles.dart';

/// Localized names of the 1.x roles.
extension RoleLabels on Role {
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
}

/// Name of the role template [code] (`roles.template_code`, the ARB keys of
/// docs/phase0/registries/role_templates.json) in [loc]; unknown -> the code.
String roleTemplateLabel(String code, [AppLocalizations? loc]) {
  final l = loc ?? L.current;
  return switch (code) {
    'owner' => l.roleOwner,
    'admin' => l.roleAdmin,
    'branch_manager' => l.roleBranchManager,
    'senior_cashier' => l.roleSeniorCashier,
    'cashier' => l.roleCashier,
    'sales_consultant' => l.roleSalesConsultant,
    'storekeeper' => l.roleStorekeeper,
    'accountant' => l.roleAccountant,
    _ => code,
  };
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
