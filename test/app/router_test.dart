// E3 route tree (SA §2.5): redirects from the pre-E3 paths (CSI §22.4),
// RouteMeta lookup, the guard pipeline G1–G9 and the G8 start screen.
import 'package:dreampos/app/guards.dart';
import 'package:dreampos/app/nav.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/app/routes.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/auth/login_screen.dart';
import 'package:dreampos/features/catalog/products_screen.dart';
import 'package:dreampos/features/customers/customers_screen.dart';
import 'package:dreampos/features/dashboard/dashboard_screen.dart';
import 'package:dreampos/features/marketing/marketing_screen.dart';
import 'package:dreampos/features/notifications/notifications_screen.dart';
import 'package:dreampos/features/pos/pos_screen.dart';
import 'package:dreampos/features/purchasing/purchasing_screen.dart';
import 'package:dreampos/features/reports/reports_screen.dart';
import 'package:dreampos/features/sales/sales_screen.dart';
import 'package:dreampos/features/service/warranty_screen.dart';
import 'package:dreampos/features/settings/settings_screen.dart';
import 'package:dreampos/features/shifts/shifts_screen.dart';
import 'package:dreampos/features/staff/staff_screen.dart';
import 'package:dreampos/features/stock/inventory_screen.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m17_analytics/data/insights.dart' show InsightRoutes;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../ux/harness.dart';

Session _session(Role role) {
  final t = DateTime(2026);
  return Session(User(
    id: 'u-${role.name}',
    createdAt: t,
    updatedAt: t,
    name: role.name,
    role: role.name,
    pinHash: '',
    pinSalt: '',
    isActive: true,
    maxDiscountPercent: 0,
    salesPlan: 0,
    commissionPercent: 0,
    failedPinAttempts: 0,
  ));
}

GuardState _state({bool loading = false, bool done = true, Role? role}) =>
    GuardState(setupLoading: loading, setupDone: done, session: role == null ? null : _session(role));

String? _go(GuardState s, String loc) => resolveRedirect(s, Uri.parse(loc));

/// Follows redirects like go_router does (bounded, like its redirect limit).
String _land(GuardState s, String loc) {
  var cur = loc;
  for (var i = 0; i < 5; i++) {
    final next = _go(s, cur);
    if (next == null) return cur;
    cur = next;
  }
  fail('redirect loop from $loc');
}

/// The screen each pre-E3 back-office path must land on.
const _legacyScreens = <String, Type>{
  '/dashboard': DashboardScreen,
  '/sales': SalesScreen,
  '/shifts': ShiftsScreen,
  '/products': ProductsScreen,
  '/inventory': InventoryScreen,
  '/purchasing': PurchasingScreen,
  '/customers': CustomersScreen,
  '/marketing': MarketingScreen,
  '/warranty': WarrantyScreen,
  '/reports': ReportsScreen,
  '/staff': StaffScreen,
  '/settings': SettingsScreen,
  '/notifications': NotificationsScreen,
};

const _legacy = {
  '/dashboard': '/app/dashboard',
  '/sales': '/app/sales/receipts',
  '/shifts': '/app/sales/shifts',
  '/products': '/app/catalog/products',
  '/inventory': '/app/stock/balances',
  '/purchasing': '/app/purchasing',
  '/customers': '/app/customers',
  '/marketing': '/app/customers/promotions',
  '/warranty': '/app/service/warranty',
  '/reports': '/app/analytics',
  '/staff': '/app/staff/employees',
  '/settings': '/app/settings',
  '/notifications': '/app/notifications',
  '/login': '/auth/pin',
  '/setup': '/onboarding/start',
};

void main() {
  group('routes', () {
    test('every pre-E3 path has its CSI §22.4 target', () {
      expect(legacyRoutes, _legacy);
      for (final e in _legacy.entries) {
        expect(legacyRedirect(Uri.parse(e.key)), e.value, reason: e.key);
      }
      expect(legacyRedirect(Uri.parse('/pos')), isNull, reason: '/pos keeps its path');
      expect(legacyRedirect(Uri.parse('/app/dashboard')), isNull);
      expect(legacyRedirect(Uri.parse('/salesX')), isNull, reason: 'exact path match only');
    });

    test('insight actions open target-tree screens (no redirect hop)', () {
      final paths = {for (final m in routeMetas) m.path};
      for (final r in InsightRoutes.all) {
        expect(paths, contains(r), reason: r);
        expect(legacyRedirect(Uri.parse(r)), isNull, reason: r);
      }
    });

    test('the query (receipt ids) is kept', () {
      expect(normalizeLocation('/sales?receipt=A-15'), '/app/sales/receipts?receipt=A-15');
      expect(normalizeLocation('/warranty?receipt=B-7'), '/app/service/warranty?receipt=B-7');
      expect(AppRoutes.salesReceipt('A-15'), '/app/sales/receipts?receipt=A-15');
      expect(Uri.parse(AppRoutes.warrantyReceipt('A 1&2')).queryParameters['receipt'], 'A 1&2');
      expect(normalizeLocation('/app/settings'), '/app/settings');
    });

    test('ids keep the pre-E3 widget keys; navigation order is unchanged', () {
      expect(navItems.map((n) => n.id), [
        'dashboard', 'pos', 'sales', 'shifts', 'products', 'inventory', 'purchasing', //
        'customers', 'marketing', 'warranty', 'reports', 'staff', 'settings',
      ]);
      for (final m in routeMetas) {
        if (m.legacyPath != null) expect(m.legacyPath, '/${m.id}');
      }
      expect(routeMetas.map((m) => m.path).toSet(), hasLength(routeMetas.length));
    });

    test('metaFor uses the longest match on a segment boundary', () {
      expect(metaFor('/app/customers')!.id, 'customers');
      expect(metaFor('/app/customers/promotions')!.id, 'marketing');
      expect(metaFor('/app/customers/42')!.id, 'customers');
      expect(metaFor('/app/customersX'), isNull);
      expect(metaFor('/pos')!.id, 'pos');
      expect(metaFor('/app/notifications')!.permission, isNull);
      expect(metaFor('/auth/pin'), isNull);
    });

    test('routeAllowed: a cashier may open customers but not marketing', () {
      final cashier = _session(Role.cashier);
      expect(routeAllowed(cashier, AppRoutes.customers), isTrue);
      expect(routeAllowed(cashier, AppRoutes.promotions), isFalse);
      expect(routeAllowed(cashier, '/marketing'), isFalse, reason: 'pre-E3 path');
      expect(routeAllowed(cashier, '/purchasing'), isFalse);
      expect(routeAllowed(cashier, '/sales?receipt=A-1'), isTrue);
      expect(routeAllowed(cashier, AppRoutes.notifications), isTrue);
      expect(routeAllowed(null, AppRoutes.notifications), isFalse);
    });
  });

  group('guards', () {
    test('step 0 rewrites pre-E3 paths before any other guard', () {
      for (final e in _legacy.entries) {
        expect(_go(_state(loading: true), e.key), e.value, reason: e.key);
      }
      expect(_go(_state(role: Role.owner), '/app'), '/');
    });

    test('G1: while setup loads the location stays', () {
      expect(_go(_state(loading: true, done: false), '/app/dashboard'), isNull);
      expect(_go(_state(loading: true, done: false), '/auth/pin'), isNull);
    });

    test('G2–G5 are pass-through until their data exists', () {
      for (final g in [g2Organization, g3MinVersion, g4License, g5Clock]) {
        for (final st in [_state(), _state(done: false), _state(role: Role.cashier)]) {
          expect(g(st, Uri.parse('/pos')), isNull);
        }
      }
    });

    test('G6: not set up → the wizard; set up → the wizard is closed', () {
      final fresh = _state(done: false);
      expect(_go(fresh, '/auth/pin'), '/onboarding/start');
      expect(_go(fresh, '/app/dashboard'), '/onboarding/start');
      expect(_go(fresh, '/pos'), '/onboarding/start');
      expect(_go(fresh, '/'), '/onboarding/start');
      expect(_go(fresh, '/onboarding/start'), isNull);
      expect(_go(fresh, '/onboarding/business'), isNull);
      expect(_go(_state(), '/onboarding/start'), '/auth/pin');
    });

    test('/platform: allowed without a PIN session, also before setup (R4: fresh install)', () {
      expect(_go(_state(), '/platform'), isNull);
      expect(_go(_state(role: Role.cashier), '/platform'), isNull);
      expect(_go(_state(done: false), '/platform'), isNull);
      // Leaving the console on a fresh install: /auth/pin → the wizard.
      expect(_land(_state(done: false), '/auth/pin'), '/onboarding/start');
    });

    test('G7: no PIN session → the PIN screen', () {
      final out = _state();
      expect(_go(out, '/auth/pin'), isNull);
      for (final loc in ['/', '/pos', '/app/dashboard', '/app/notifications', '/sales?receipt=A-1']) {
        expect(_land(out, loc), '/auth/pin', reason: loc);
      }
    });

    test('G8: the start screen by role', () {
      const expected = {
        Role.owner: '/app/dashboard',
        Role.admin: '/app/dashboard',
        Role.manager: '/app/dashboard',
        Role.cashier: '/pos',
        Role.storekeeper: '/app/stock/balances',
      };
      for (final e in expected.entries) {
        expect(startFor(_session(e.key)), e.value, reason: e.key.name);
        expect(_go(_state(role: e.key), '/'), e.value, reason: '${e.key.name} at /');
        expect(_go(_state(role: e.key), '/auth/pin'), e.value, reason: '${e.key.name} at /auth/pin');
        expect(_land(_state(role: e.key), '/login'), e.value, reason: '${e.key.name} at /login');
      }
      // other screens are not touched by G8
      expect(_go(_state(role: Role.owner), '/pos'), isNull);
    });

    test('G9: a screen without the permission → the fallback chain', () {
      // cashier: start screen (the till) first, as before E3
      expect(_go(_state(role: Role.cashier), '/app/dashboard'), '/pos');
      expect(_go(_state(role: Role.cashier), '/app/customers/promotions'), '/pos');
      expect(_go(_state(role: Role.cashier), '/app/customers'), isNull);
      expect(_land(_state(role: Role.cashier), '/marketing'), '/pos');
      // storekeeper → stock
      expect(_go(_state(role: Role.storekeeper), '/app/sales/receipts'), '/app/stock/balances');
      expect(_go(_state(role: Role.storekeeper), '/pos'), '/app/stock/balances');
      // manager has no staff / settings
      expect(_go(_state(role: Role.manager), '/app/staff/employees'), '/app/dashboard');
      expect(_go(_state(role: Role.manager), '/app/settings'), '/app/dashboard');
      // owner and admin open everything
      for (final r in [Role.owner, Role.admin]) {
        for (final m in routeMetas) {
          expect(_go(_state(role: r), m.path), isNull, reason: '${r.name} ${m.path}');
        }
      }
      // notifications are open to everyone
      for (final r in Role.values) {
        expect(_go(_state(role: r), '/app/notifications'), isNull, reason: r.name);
      }
    });

    test('G9 never redirects to the current route and never loops', () {
      for (final r in Role.values) {
        final s = _session(r);
        for (final m in routeMetas) {
          expect(fallbackFor(s, m.path), isNot(m.path));
          final landed = _land(_state(role: r), m.path);
          expect(metaFor(landed)!.allows(s), isTrue, reason: '${r.name} ${m.path} → $landed');
        }
        for (final legacy in _legacy.keys) {
          _land(_state(role: r), legacy); // fails on a loop
        }
      }
    });

    test('unknown paths are left to the router (its error page)', () {
      expect(_go(_state(role: Role.owner), '/nope'), isNull);
    });
  });

  group('router', () {
    String location(UxHarness h) =>
        h.container.read(routerProvider).routerDelegate.currentConfiguration.uri.toString();

    testWidgets('G8: the owner starts on «Обзор»; old paths and queries redirect', (tester) async {
      final h = await UxHarness.start(tester);
      expect(location(h), '/app/dashboard');
      for (final e in _legacy.entries) {
        if (e.key == '/login' || e.key == '/setup') continue;
        await h.go(e.key);
        expect(location(h), e.value, reason: e.key);
        expect(find.byType(_legacyScreens[e.key]!), findsOneWidget, reason: '${e.key} renders its screen');
      }
      await h.go('/sales?receipt=NOPE-1');
      expect(location(h), '/app/sales/receipts?receipt=NOPE-1');
      await h.go('/login');
      expect(location(h), '/app/dashboard', reason: 'with a session the PIN screen goes to the start screen');
      await h.go('/pos');
      expect(location(h), '/pos');
      expect(find.byKey(const Key('pos-menu')), findsOneWidget, reason: 'till shell');
      expect(find.byType(PosScreen), findsOneWidget);
      await h.go('/app');
      expect(location(h), '/app/dashboard');
      await h.finish();
    });

    testWidgets('a page pushed over a screen closes on a menu change (owner report 2026-12-01)', (tester) async {
      final h = await UxHarness.start(tester);
      await h.go('/app/purchasing');
      expect(find.byType(PurchasingScreen), findsOneWidget);
      // what «Заказ» does on a narrow window, «Открыть» on a receipt, etc.
      final ctx = tester.element(find.byType(PurchasingScreen));
      Navigator.of(ctx).push(PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const ColoredBox(key: Key('pushed-page'), color: Color(0xFF000000)),
      ));
      await h.settle();
      expect(find.byKey(const Key('pushed-page')), findsOneWidget);
      for (final path in ['/app/customers', '/app/dashboard']) {
        await h.go(path);
        expect(location(h), path);
        expect(find.byKey(const Key('pushed-page')), findsNothing, reason: 'stale page over $path');
      }
      expect(find.byType(DashboardScreen), findsOneWidget);
      await h.finish();
    });

    testWidgets('G8: the cashier starts on the till; G9 keeps them out of marketing', (tester) async {
      final h = await UxHarness.start(tester);
      final user = (await tester.runAsync(
        () => AuthService(h.db).createUser(name: 'Test cashier', role: Role.cashier, pin: '9713'),
      ))!;
      h.container.read(sessionProvider.notifier).logout();
      await h.settle();
      expect(location(h), '/auth/pin');
      expect(find.byType(LoginScreen), findsOneWidget);
      await h.go('/login');
      expect(location(h), '/auth/pin', reason: '/login without a session');
      expect(find.byType(LoginScreen), findsOneWidget);
      h.container.read(sessionProvider.notifier).login(user);
      await h.settle(8);
      expect(location(h), '/pos');
      await h.go('/app/customers/promotions');
      expect(location(h), '/pos');
      await h.go('/marketing');
      expect(location(h), '/pos');
      await h.go('/customers');
      expect(location(h), '/app/customers');
      await h.finish();
    });
  });
}
