import '../core/design/design.dart' show DdIcons, DdIconData;
import '../core/permissions.dart';
import '../l10n/l10n.dart';

/// Single source of truth for main navigation.
class NavItem {
  const NavItem(this.path, this.labelOf, this.icon, this.perm, {this.group = 0});
  final String path;

  /// Label in the given language (`n.labelOf(context.l10n)` in widgets).
  final String Function(AppLocalizations l) labelOf;

  /// Label in the UI language.
  String get label => labelOf(L.current);

  /// Lucide icon of the menu item (SHELL §1.2; the active item is tinted, not
  /// swapped for a filled variant).
  final DdIconData icon;
  final Perm perm;

  /// 0 = operations, 1 = management, 2 = admin: the sidebar sections and
  /// their captions ([navGroupLabel]).
  final int group;
}

/// Caption of a sidebar section ([NavItem.group]).
String navGroupLabel(AppLocalizations l, int group) => switch (group) {
      0 => l.appGroupOperations,
      1 => l.appGroupManagement,
      _ => l.appGroupAdmin,
    };

const navItems = <NavItem>[
  NavItem('/dashboard', _dashboard, DdIcons.dashboard, Perm.viewReports),
  NavItem('/pos', _pos, DdIcons.cart, Perm.sell),
  NavItem('/sales', _sales, DdIcons.receiptText, Perm.sell),
  NavItem('/shifts', _shifts, DdIcons.clock, Perm.openCloseShift),
  NavItem('/products', _products, DdIcons.package, Perm.viewProducts, group: 1),
  NavItem('/inventory', _inventory, DdIcons.warehouse, Perm.stockOps, group: 1),
  NavItem('/purchasing', _purchasing, DdIcons.shoppingBag, Perm.purchasing, group: 1),
  NavItem('/customers', _customers, DdIcons.users, Perm.viewCustomers, group: 1),
  NavItem('/marketing', _marketing, DdIcons.megaphone, Perm.managePromotions, group: 1),
  NavItem('/warranty', _warranty, DdIcons.wrench, Perm.sell, group: 1),
  NavItem('/reports', _reports, DdIcons.chart, Perm.viewReports, group: 2),
  NavItem('/staff', _staff, DdIcons.idCard, Perm.manageStaff, group: 2),
  NavItem('/settings', _settings, DdIcons.settings, Perm.manageSettings, group: 2),
];

// Const tear-offs so navItems can stay const.
String _dashboard(AppLocalizations l) => l.navDashboard;
String _pos(AppLocalizations l) => l.navPos;
String _sales(AppLocalizations l) => l.navSales;
String _shifts(AppLocalizations l) => l.navShifts;
String _products(AppLocalizations l) => l.navProducts;
String _inventory(AppLocalizations l) => l.navInventory;
String _purchasing(AppLocalizations l) => l.navPurchasing;
String _customers(AppLocalizations l) => l.navCustomers;
String _marketing(AppLocalizations l) => l.navMarketing;
String _warranty(AppLocalizations l) => l.navWarranty;
String _reports(AppLocalizations l) => l.navReports;
String _staff(AppLocalizations l) => l.navStaff;
String _settings(AppLocalizations l) => l.navSettings;
