import '../core/permissions.dart';
import '../core/providers.dart' show Session;
import 'routes.dart';

/// Guard pipeline G1–G9 (SA §2.5): pure functions of a [GuardState]
/// snapshot and the requested location. Each guard returns the location to
/// go to, or null to let the next guard decide; [resolveRedirect] runs the
/// pre-E3 path redirects (CSI §22.4) and then G1…G9, the first non-null
/// wins.
///
/// Implemented on v7 data: G1 (setup loading only), G6 setup, G7 PIN
/// session, G8 start screen by role, G9 permission. Pass-through until the
/// data exists: G2 organizations, G3 minimum version, G4 licence, G5 clock,
/// the tariff part of G9, the bound till and the phone mode of G8.
class GuardState {
  const GuardState({required this.setupLoading, required this.setupDone, required this.session});

  /// `setup_done` is still being read (the app shows its loading overlay).
  final bool setupLoading;

  /// `setup_done == '1'`.
  final bool setupDone;

  /// PIN session; null = nobody logged in.
  final Session? session;
}

typedef Guard = String? Function(GuardState s, Uri loc);

/// Paths open without a PIN session.
bool _isPublic(String path) =>
    path == AppRoutes.authPin ||
    path.startsWith('${AppRoutes.authPin}/') ||
    path == AppRoutes.onboarding ||
    path.startsWith('${AppRoutes.onboarding}/');

bool _isOnboarding(String path) => path == AppRoutes.onboarding || path.startsWith('${AppRoutes.onboarding}/');

/// Step 0: pre-E3 paths (`/dashboard`, `/sales?receipt=…`, `/login`,
/// `/setup`…) and the bare `/app` (no screen) go to the target tree.
String? legacyGuard(GuardState s, Uri loc) {
  final legacy = legacyRedirect(loc);
  if (legacy != null) return legacy;
  if (loc.path == AppRoutes.app || loc.path == '${AppRoutes.app}/') return AppRoutes.root;
  return null;
}

/// G1 loading. While `setup_done` is read the app shows its loading overlay
/// and the location stays as it is (there is no `/boot` screen yet).
/// Returns [stay] to stop the pipeline.
// TODO(E5/E7): org registry and licence loading → `/boot` (AUTH-01).
String? g1Loading(GuardState s, Uri loc) => s.setupLoading ? stay : null;

/// G2 organization: no active organization → `/orgs` (more than one file) or
/// `/onboarding/start` (none).
// TODO(E5/E7): org registry (one database file per organization); v7 has
// exactly one store per database, so there is nothing to choose.
String? g2Organization(GuardState s, Uri loc) => null;

/// G3 minimum version: never navigates (a dialog or banner, SA §11.6).
// TODO(E6/E14): `app_config/global.min_app_version` and the licence.
String? g3MinVersion(GuardState s, Uri loc) => null;

/// G4 licence: suspended / cancelled / archived → `/blocked/...` once the
/// cart is empty. The D-027 «store blocked» sync error is not a licence
/// state and is not mapped here.
// TODO(E14): licence state (SA §7.3).
String? g4License(GuardState s, Uri loc) => null;

/// G5 clock: clock rolled back and no open shift → `/blocked/clock_rollback`.
// TODO(E5/E14): TrustedClock (SA §7.5).
String? g5Clock(GuardState s, Uri loc) => null;

/// The in-app platform console (D-027) is outside the shop's PIN session
/// and needs no store on this device: the platform owner may open it on a
/// fresh install (a new laptop) without creating a store first (R4). It
/// shares nothing with the shop's database.
String? platformGuard(GuardState s, Uri loc) => loc.path == AppRoutes.platform ? stay : null;

/// G6 setup: not set up → the wizard; set up → the wizard is closed.
String? g6Setup(GuardState s, Uri loc) {
  final onboarding = _isOnboarding(loc.path);
  if (!s.setupDone) return onboarding ? stay : AppRoutes.onboardingStart;
  if (onboarding) return AppRoutes.authPin;
  return null;
}

/// G7 session: no PIN session → the PIN screen.
String? g7Session(GuardState s, Uri loc) {
  if (s.session != null) return null;
  return _isPublic(loc.path) ? stay : AppRoutes.authPin;
}

/// G8 start mode (ПР‑213): entering `/` (or the PIN screen with a session)
/// goes to the role's start screen ([startFor]).
String? g8StartMode(GuardState s, Uri loc) {
  final session = s.session;
  if (session == null) return null;
  if (loc.path != AppRoutes.root && loc.path != AppRoutes.authPin) return null;
  final start = startFor(session);
  return allowedOrFallback(session, start);
}

/// G9 permission: a screen the session may not open → [fallbackFor].
/// No toast yet: the redirect stays silent as before E3 (owner question
/// Q3).
// TODO(E14): tariff modules (`RouteMeta.feature`) → «Модуль не входит в
// тариф».
String? g9Permission(GuardState s, Uri loc) {
  final session = s.session;
  if (session == null) return null;
  final meta = metaFor(loc.path);
  if (meta == null || meta.allows(session)) return null;
  return fallbackFor(session, loc.path);
}

/// Pipeline order (SA §2.5). [platformGuard] sits before G6: the console
/// is reachable without a PIN session.
const List<Guard> guardPipeline = [
  legacyGuard,
  g1Loading,
  g2Organization,
  g3MinVersion,
  g4License,
  g5Clock,
  platformGuard,
  g6Setup,
  g7Session,
  g8StartMode,
  g9Permission,
];

/// Marker a guard returns to accept the location and stop the pipeline.
const String stay = '\u0000stay';

/// go_router redirect: the new location, or null to stay.
String? resolveRedirect(GuardState s, Uri loc) {
  for (final g in guardPipeline) {
    final r = g(s, loc);
    if (r == null) continue;
    if (r == stay) return null;
    return r == loc.toString() ? null : r;
  }
  return null;
}

/// Start screen of a role (G8, USER_ROLES §4.1): owner / admin /
/// branch_manager → «Обзор», cashier → the till, storekeeper → stock.
///
/// v7 `manager` is treated as `branch_manager` (owner question Q2). Before
/// E3 owner/admin/manager started on the till (owner question Q18).
// TODO(E7 devices): «касса привязана» — v7 binding is optional and selling
// works unbound, so the till counts as bound (owner question Q7).
// TODO(MOB, P1): width < 600 + cloud account → `/m/summary`.
String startFor(Session s) => switch (s.role) {
      Role.owner || Role.admin || Role.manager => AppRoutes.dashboard,
      Role.cashier => AppRoutes.pos,
      Role.storekeeper => AppRoutes.stockBalances,
    };

/// [target] if [s] may open it, else [fallbackFor].
String allowedOrFallback(Session s, String target) {
  final meta = metaFor(target);
  if (meta == null || meta.allows(s)) return target;
  return fallbackFor(s, target);
}

/// Where a session goes from a screen it may not open (G9): the role's
/// start screen, then «Обзор» → stock → products → notifications (SA
/// §2.5) — the first one it may open that is not [current] (no loop;
/// notifications are open to everyone). The start screen first is kept
/// from v7 `homeFor` (owner question Q19).
String fallbackFor(Session s, String current) {
  final chain = [
    startFor(s),
    AppRoutes.dashboard,
    AppRoutes.stockBalances,
    AppRoutes.catalogProducts,
    AppRoutes.notifications,
  ];
  for (final c in chain) {
    if (c == current) continue;
    final meta = metaFor(c);
    if (meta == null || meta.allows(s)) return c;
  }
  return AppRoutes.notifications;
}
