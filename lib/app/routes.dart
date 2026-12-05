import '../core/design/design.dart' show DdIcons, DdIconData;
import '../core/platform/subscription.dart' show SubFeature;
import '../core/permissions.dart';
import '../core/providers.dart' show Session;
import '../l10n/l10n.dart';

/// Route tree, route metadata and the redirects from the pre-E3 paths
/// (SA §2.5, CSI §22.4, ПР‑202).
///
/// Mounted in E3: `/auth/pin`, `/onboarding/:step`, `/platform`, `/pos`
/// (till, its own shell) and the back office `/app/*` (one screen per
/// [RouteMeta]). Paths of the target tree without a screen yet (`/boot`,
/// `/orgs`, `/auth/sign-in|sign-up|pair|locked`, `/blocked/:reason`,
/// `/pos/*` sub-routes, `/m/*`, entity routes `/app/.../:id`) are not mounted
/// and nothing redirects to them; they come with their stages.

/// Device mode of a route (SA §2.5): the till, the back office or the
/// owner's phone (`/m`, MOB, P1).
enum AppMode { pos, backOffice, mobile }

/// Route paths. Use these instead of string literals.
abstract final class AppRoutes {
  static const root = '/';
  static const authPin = '/auth/pin';
  static const onboarding = '/onboarding';
  static const onboardingStart = '/onboarding/start';
  static const platform = '/platform';
  static const pos = '/pos';

  /// The till with the parked receipts list open (close-shift check, POS-42).
  static const posParked = '$pos?parked=1';
  static const app = '/app';
  static const dashboard = '/app/dashboard';
  static const salesReceipts = '/app/sales/receipts';
  static const salesShifts = '/app/sales/shifts';
  static const catalogProducts = '/app/catalog/products';
  static const stockBalances = '/app/stock/balances';
  static const purchasing = '/app/purchasing';
  static const customers = '/app/customers';
  static const promotions = '/app/customers/promotions';
  static const warranty = '/app/service/warranty';
  static const analytics = '/app/analytics';
  static const staff = '/app/staff/employees';
  static const settings = '/app/settings';
  static const notifications = '/app/notifications';

  /// Receipts with the receipt [saleNo] opened (`?receipt=`, read by
  /// `SalesScreen`).
  static String salesReceipt(String saleNo) => '$salesReceipts?receipt=${Uri.encodeQueryComponent(saleNo)}';

  /// The catalog filtered by «Не заполнено» [gap] (`?missing=`, the name of
  /// an M04 `ProductGap`, read by `ProductsScreen`).
  static String catalogMissing(String gap) => '$catalogProducts?missing=${Uri.encodeQueryComponent(gap)}';

  /// Warranty with a new claim for the receipt [saleNo] (`?receipt=`, read by
  /// `WarrantyScreen`).
  static String warrantyReceipt(String saleNo) => '$warranty?receipt=${Uri.encodeQueryComponent(saleNo)}';
}

/// Metadata of a mounted screen (SA §2.5): one table for the permission
/// guard (G9), the navigation (sidebar, rail, drawer, till menu) and the
/// title. Replaces the former `NavItem` list.
class RouteMeta {
  const RouteMeta({
    required this.id,
    required this.path,
    required this.module,
    required this.screenGroup,
    required this.permission,
    required this.modes,
    required this.labelOf,
    required this.icon,
    this.legacyPath,
    this.group = 0,
    this.showInNav = true,
    this.feature,
    this.needsOnline = false,
  });

  /// Stable key: the pre-E3 path without '/' (`dashboard`, `pos`…). Widget
  /// keys are built from it (`pos-menu-nav-<id>`), so they do not depend on
  /// the path.
  final String id;

  /// Target path (`/app/dashboard`).
  final String path;

  /// Module of COMPLETE_MODULE_MAP (`M17`).
  final String module;

  /// Screen group of the canon (`SCR-DASH`).
  final String screenGroup;

  /// Permission needed to open the screen; null = anyone logged in.
  // TODO(E4/E7): v7 [Perm]; switches to the string keys of PermissionSet
  // (`reports.view`) with USER_ROLES.
  final Perm? permission;

  /// Tariff feature of the screen (platform-plus R3, [SubFeature]): outside
  /// the store's tariff the screen shows «Недоступно в вашем тарифе» (the
  /// router wraps it in a FeatureGate) and the menu item gets a lock.
  final String? feature;

  final Set<AppMode> modes;

  /// The screen works only online (Console-like screens, subscription).
  final bool needsOnline;

  /// Pre-E3 path that redirects here (CSI §22.4).
  final String? legacyPath;

  /// Label in the given language (`m.labelOf(context.l10n)` in widgets).
  final String Function(AppLocalizations l) labelOf;

  /// Label in the UI language.
  String get label => labelOf(L.current);

  /// Lucide icon of the menu item (SHELL §1.2).
  final DdIconData icon;

  /// 0 = operations, 1 = management, 2 = admin: the sidebar sections
  /// (`navGroupLabel`).
  final int group;

  /// Listed in the navigation (notifications are reached from the bell).
  final bool showInNav;

  /// True when [s] may open this screen.
  bool allows(Session s) => permission == null || s.can(permission!);

  /// True when [path] is this route or below it (segment boundary:
  /// `/app/customers` does not cover `/app/customersX`).
  bool covers(String path) => path == this.path || path.startsWith('${this.path}/');
}

/// Every mounted screen, in navigation order.
const routeMetas = <RouteMeta>[
  RouteMeta(
    id: 'dashboard',
    path: AppRoutes.dashboard,
    legacyPath: '/dashboard',
    module: 'M17',
    screenGroup: 'SCR-DASH',
    permission: Perm.viewReports,
    modes: {AppMode.backOffice},
    labelOf: _dashboard,
    icon: DdIcons.dashboard,
  ),
  RouteMeta(
    id: 'pos',
    path: AppRoutes.pos,
    module: 'M08',
    screenGroup: 'SCR-POS',
    permission: Perm.sell,
    modes: {AppMode.pos},
    labelOf: _pos,
    icon: DdIcons.cart,
  ),
  RouteMeta(
    id: 'sales',
    path: AppRoutes.salesReceipts,
    legacyPath: '/sales',
    module: 'M08',
    screenGroup: 'SCR-POS',
    permission: Perm.sell,
    modes: {AppMode.backOffice},
    labelOf: _sales,
    icon: DdIcons.receiptText,
  ),
  RouteMeta(
    id: 'shifts',
    path: AppRoutes.salesShifts,
    legacyPath: '/shifts',
    module: 'M14',
    screenGroup: 'SCR-POS',
    permission: Perm.openCloseShift,
    modes: {AppMode.backOffice},
    labelOf: _shifts,
    icon: DdIcons.clock,
  ),
  RouteMeta(
    id: 'products',
    path: AppRoutes.catalogProducts,
    legacyPath: '/products',
    module: 'M04',
    screenGroup: 'SCR-CAT',
    permission: Perm.viewProducts,
    modes: {AppMode.backOffice},
    labelOf: _products,
    icon: DdIcons.package,
    group: 1,
  ),
  RouteMeta(
    id: 'inventory',
    path: AppRoutes.stockBalances,
    legacyPath: '/inventory',
    module: 'M06',
    screenGroup: 'SCR-STK',
    permission: Perm.stockOps,
    modes: {AppMode.backOffice},
    labelOf: _inventory,
    icon: DdIcons.warehouse,
    group: 1,
  ),
  RouteMeta(
    id: 'purchasing',
    path: AppRoutes.purchasing,
    legacyPath: '/purchasing',
    module: 'M07',
    screenGroup: 'SCR-PUR',
    permission: Perm.purchasing,
    modes: {AppMode.backOffice},
    labelOf: _purchasing,
    icon: DdIcons.shoppingBag,
    feature: SubFeature.purchasing,
    group: 1,
  ),
  RouteMeta(
    id: 'customers',
    path: AppRoutes.customers,
    legacyPath: '/customers',
    module: 'M10',
    screenGroup: 'SCR-CRM',
    permission: Perm.viewCustomers,
    modes: {AppMode.backOffice},
    labelOf: _customers,
    icon: DdIcons.users,
    feature: SubFeature.crmLoyalty,
    group: 1,
  ),
  RouteMeta(
    id: 'marketing',
    path: AppRoutes.promotions,
    legacyPath: '/marketing',
    module: 'M11',
    screenGroup: 'SCR-LOY',
    permission: Perm.managePromotions,
    modes: {AppMode.backOffice},
    labelOf: _marketing,
    icon: DdIcons.megaphone,
    feature: SubFeature.crmLoyalty,
    group: 1,
  ),
  RouteMeta(
    id: 'warranty',
    path: AppRoutes.warranty,
    legacyPath: '/warranty',
    module: 'M23',
    screenGroup: 'SCR-SRV',
    permission: Perm.sell,
    modes: {AppMode.backOffice},
    labelOf: _warranty,
    icon: DdIcons.wrench,
    feature: SubFeature.warranty,
    group: 1,
  ),
  RouteMeta(
    id: 'reports',
    path: AppRoutes.analytics,
    legacyPath: '/reports',
    module: 'M17',
    screenGroup: 'SCR-ANL',
    permission: Perm.viewReports,
    modes: {AppMode.backOffice},
    labelOf: _reports,
    icon: DdIcons.chart,
    group: 2,
  ),
  RouteMeta(
    id: 'staff',
    path: AppRoutes.staff,
    legacyPath: '/staff',
    module: 'M16',
    screenGroup: 'SCR-STF',
    permission: Perm.manageStaff,
    modes: {AppMode.backOffice},
    labelOf: _staff,
    icon: DdIcons.idCard,
    group: 2,
  ),
  RouteMeta(
    id: 'settings',
    path: AppRoutes.settings,
    legacyPath: '/settings',
    module: 'M02',
    screenGroup: 'SCR-SET',
    permission: Perm.manageSettings,
    modes: {AppMode.backOffice},
    labelOf: _settings,
    icon: DdIcons.settings,
    group: 2,
  ),
  RouteMeta(
    id: 'notifications',
    path: AppRoutes.notifications,
    legacyPath: '/notifications',
    module: 'M18',
    screenGroup: 'SCR-SYS',
    permission: null, // any logged-in user, as before E3
    modes: {AppMode.backOffice},
    labelOf: _notifications,
    icon: DdIcons.bell,
    showInNav: false,
  ),
];

/// Pre-E3 path → target path (CSI §22.4). Exact path match; the query is
/// kept (`/sales?receipt=A-15` → `/app/sales/receipts?receipt=A-15`).
final Map<String, String> legacyRoutes = {
  for (final m in routeMetas)
    if (m.legacyPath != null) m.legacyPath!: m.path,
  '/login': AppRoutes.authPin,
  '/setup': AppRoutes.onboardingStart,
};

/// The target of a pre-E3 location (keeping its query and fragment), or
/// null when [uri] is not a pre-E3 path.
String? legacyRedirect(Uri uri) {
  final target = legacyRoutes[uri.path];
  if (target == null) return null;
  return uri.replace(path: target).toString();
}

/// [location] with a pre-E3 path rewritten to the target tree; other
/// locations unchanged. For stored route strings (insights, old links).
String normalizeLocation(String location) {
  final uri = Uri.tryParse(location);
  if (uri == null) return location;
  return legacyRedirect(uri) ?? location;
}

/// The screen [path] belongs to: the longest [RouteMeta.path] covering it on
/// a segment boundary (`/app/customers/promotions` is marketing, not
/// customers).
RouteMeta? metaFor(String path) {
  RouteMeta? best;
  for (final m in routeMetas) {
    if (m.covers(path) && (best == null || m.path.length > best.path.length)) best = m;
  }
  return best;
}

/// The screen with the stable [id].
RouteMeta metaById(String id) => routeMetas.firstWhere((m) => m.id == id);

/// True when [s] may open [route] (a target or pre-E3 location, with or
/// without a query). Unknown routes are allowed (the router decides).
bool routeAllowed(Session? s, String route) {
  if (s == null) return false;
  final uri = Uri.tryParse(normalizeLocation(route));
  if (uri == null) return true;
  final meta = metaFor(uri.path);
  return meta == null || meta.allows(s);
}

/// Why [s] may not open [route] (ПР‑211, UI §8.11.6): «Нужно право «…»» with
/// the permission of the screen; null when it may. For the tooltip of an
/// action that is shown disabled.
String? routeDeniedReason(AppLocalizations l, Session? s, String route) {
  if (routeAllowed(s, route)) return null;
  final uri = Uri.tryParse(normalizeLocation(route));
  final perm = uri == null ? null : metaFor(uri.path)?.permission;
  return perm == null ? null : l.appNeedPermission(permLabel(perm, l));
}

// Const tear-offs so routeMetas can stay const.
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
String _notifications(AppLocalizations l) => l.navNotifications;
