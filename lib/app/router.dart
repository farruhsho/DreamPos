import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/providers.dart';
import '../features/auth/login_screen.dart';
import '../features/onboarding/setup_screen.dart';
import '../features/customers/customers_screen.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/stock/inventory_screen.dart';
import '../features/marketing/marketing_screen.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/platform/platform_screen.dart';
import '../features/pos/pos_screen.dart';
import '../features/catalog/products_screen.dart';
import '../features/purchasing/purchasing_screen.dart';
import '../features/reports/reports_screen.dart';
import '../features/sales/sales_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/shifts/shifts_screen.dart';
import '../features/staff/staff_screen.dart';
import '../features/service/warranty_screen.dart';
import 'guards.dart';
import 'routes.dart';
import 'shell.dart';
import 'subscription_ui.dart' show FeatureGate;

/// Route tree (SA §2.5):
///
/// ```text
/// /auth/pin, /onboarding/:step, /platform      outside the PIN session
/// SessionScope (background engines)
///   PosShell         /pos                     the till, full screen (ПР‑203)
///   BackOfficeShell  /app/...                 sidebar / rail / drawer
/// pre-E3 paths → redirects (CSI §22.4)
/// ```
final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ref.watch(routerRefreshProvider);

  // Each route gets its own page key (go_router `pageKey`). Without it every
  // back-office screen is the "same" keyless page to the shell navigator: it
  // is updated in place on a menu change, so a page pushed on top of a
  // screen (an order, a receipt, a product card) stayed over the next screen.
  Page<void> page(GoRouterState state, Widget child) => NoTransitionPage(key: state.pageKey, child: child);

  final screens = <String, Widget>{
    AppRoutes.dashboard: const DashboardScreen(),
    AppRoutes.salesReceipts: const SalesScreen(),
    AppRoutes.salesShifts: const ShiftsScreen(),
    AppRoutes.catalogProducts: const ProductsScreen(),
    AppRoutes.stockBalances: const InventoryScreen(),
    AppRoutes.purchasing: const PurchasingScreen(),
    AppRoutes.customers: const CustomersScreen(),
    AppRoutes.promotions: const MarketingScreen(),
    AppRoutes.warranty: const WarrantyScreen(),
    AppRoutes.analytics: const ReportsScreen(),
    AppRoutes.staff: const StaffScreen(),
    AppRoutes.settings: const SettingsScreen(),
    AppRoutes.notifications: const NotificationsScreen(),
  };

  return GoRouter(
    initialLocation: AppRoutes.authPin,
    refreshListenable: refresh,
    redirect: (context, state) {
      final setup = ref.read(setupDoneProvider);
      return resolveRedirect(
        GuardState(
          setupLoading: setup.isLoading,
          setupDone: setup.value ?? false,
          session: ref.read(sessionProvider),
        ),
        state.uri,
      );
    },
    routes: [
      GoRoute(path: AppRoutes.root, redirect: (_, _) => AppRoutes.authPin),
      GoRoute(path: '${AppRoutes.onboarding}/:step', builder: (_, _) => const SetupScreen()),
      GoRoute(path: AppRoutes.authPin, builder: (_, _) => const LoginScreen()),
      GoRoute(path: AppRoutes.platform, builder: (_, _) => const PlatformScreen()),
      ShellRoute(
        builder: (context, state, child) => SessionScope(child: child),
        routes: [
          ShellRoute(
            pageBuilder: (context, state, child) => NoTransitionPage(
              child: AppShell.pos(location: state.uri.path, child: child),
            ),
            routes: [
              GoRoute(
                  path: AppRoutes.pos,
                  pageBuilder: (_, state) =>
                      page(state, PosScreen(openParked: state.uri.queryParameters['parked'] == '1'))),
            ],
          ),
          ShellRoute(
            pageBuilder: (context, state, child) => NoTransitionPage(
              child: AppShell.backOffice(location: state.uri.path, child: child),
            ),
            routes: [
              // R3: a screen of a feature outside the tariff explains why.
              for (final e in screens.entries)
                GoRoute(
                    path: e.key,
                    pageBuilder: (_, state) =>
                        page(state, FeatureGate(feature: metaFor(e.key)?.feature, child: e.value))),
            ],
          ),
        ],
      ),
      // Pre-E3 paths (CSI §22.4): the top-level redirect rewrites them
      // first; these keep them matchable while setup is still loading.
      for (final e in legacyRoutes.entries)
        GoRoute(path: e.key, redirect: (_, state) => legacyRedirect(state.uri) ?? e.value),
      GoRoute(path: AppRoutes.app, redirect: (_, _) => AppRoutes.root),
    ],
  );
});
