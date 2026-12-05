// The platform owner's control in the shop app of a prod build (2026-12-04):
// the till of a store that is not connected, not checked, waiting for
// confirmation, blocked or not checked for three days shows why and what to
// do (owner: «Подключить магазин» → Settings › Облако, «Проверить сейчас»;
// a cashier: whom to ask) instead of selling — never over an open receipt;
// the back office shows a strip, and a warning from two days without a
// check; «О программе» says why. A confirmed store sells; a dev build is
// unchanged. The console: a store without a subscription is «Ожидает
// подтверждения» and «Подтвердить магазин» asks the term and the tariff.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/env/app_env.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/platform/subscription.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/platform/platform_approve.dart';
import 'package:dreampos/features/platform/platform_subscription.dart' show PlatformSubscriptionPill;
import 'package:dreampos/features/settings/settings_providers.dart' show settingsRequestedSectionProvider;
import 'package:dreampos/features/settings/settings_screen.dart';
import 'package:dreampos/l10n/gen/app_localizations.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart' show parkedCartsFileProvider;
import 'package:dreampos/modules/m22_data/application/providers.dart';
import 'package:dreampos/modules/m22_data/application/subscription_providers.dart' show subscriptionClockProvider;
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers.dart';

final _now = DateTime.utc(2026, 12, 5, 9);
const _prod = AppEnv(environment: AppEnvironment.prod, firebaseProjectId: 'dreampos-test', firebaseApiKey: 'key');

/// The sync status the app sees, set by the test.
class _FixedSync extends SyncStatusNotifier {
  _FixedSync(this._initial);
  final SyncStatus _initial;

  @override
  SyncStatus build() => _initial;

  void set(SyncStatus s) => state = s;
}

SyncStatus _connected({StoreSubscription? sub, bool cached = true, Duration age = const Duration(minutes: 5), bool blocked = false, String? reason}) =>
    SyncStatus(
      phase: SyncPhase.idle,
      storeId: 'st',
      storeName: 'Магазин у дома',
      email: 'shop@example.uz',
      signedIn: true,
      subscription: cached
          ? CachedSubscription(
              storeId: 'st', subscription: sub, fetchedAt: _now.subtract(age), blocked: blocked, blockedReason: reason)
          : null,
    );

final _confirmed = StoreSubscription(tariff: Tariff.business, paidUntil: _now.add(const Duration(days: 30)), sellWhenExpired: false);

class _App {
  _App(this.tester, this.container, this.f, this.tea);
  final WidgetTester tester;
  final ProviderContainer container;
  final Fixture f;
  final Product tea;

  Future<void> settle([int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  void status(SyncStatus s) => (container.read(syncStatusProvider.notifier) as _FixedSync).set(s);

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(f.db.close);
  }
}

Future<_App> _pump(WidgetTester tester, SyncStatus status,
    {AppEnv env = _prod, bool cashier = false, String route = '/pos', Size size = const Size(1280, 800)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final (f, user, tea) = (await tester.runAsync(() async {
    final f = await Fixture.create();
    await f.db.setSetting('setup_done', '1');
    await f.db.setSetting('store_name', 'Магазин у дома');
    final u = cashier ? await AuthService(f.db).createUser(name: 'Кассир', role: Role.cashier, pin: '4826') : f.owner;
    return (f, u, await f.product('Чай', price: 5000));
  }))!;
  final c = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(f.db),
    parkedCartsFileProvider.overrideWithValue(() async => null),
    productPhotoDirProvider.overrideWithValue(() async => Directory.systemTemp),
    appEnvProvider.overrideWithValue(env),
    syncStatusProvider.overrideWith(() => _FixedSync(status)),
    subscriptionClockProvider.overrideWithValue(() => _now),
  ]);
  c.read(sessionProvider.notifier).login(user);
  await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const DreamPosApp()));
  final app = _App(tester, c, f, tea);
  await app.settle();
  c.read(routerProvider).go(route);
  await app.settle();
  return app;
}

const _gate = ValueKey('subscription-selling-gate');

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('not connected: the owner gets «Подключить магазин» → Settings › Облако; the till does not sell',
      (tester) async {
    final app = await _pump(tester, const SyncStatus());
    expect(find.byKey(_gate), findsOneWidget);
    expect(find.byKey(const ValueKey('subscription-gate-notConnected')), findsOneWidget);
    expect(find.text('Подключите магазин к DreamPOS'), findsOneWidget);
    expect(find.textContaining('«Создать магазин в облаке»'), findsOneWidget);
    expect(find.textContaining('можно заводить товары, цены и приёмку'), findsOneWidget,
        reason: 'waiting for the first confirmation: the catalog may be set up');
    expect(find.byKey(const ValueKey('subscription-gate-check')), findsNothing, reason: 'nothing to check yet');
    await tester.tap(find.byKey(const ValueKey('subscription-gate-connect')));
    await app.settle(14);
    expect(find.byType(SettingsScreen, skipOffstage: false), findsOneWidget);
    await app.dispose();
  });

  testWidgets('not connected: a cashier is told whom to ask, nothing to press but the lock', (tester) async {
    final app = await _pump(tester, const SyncStatus(), cashier: true);
    expect(find.byKey(_gate), findsOneWidget);
    expect(find.textContaining('Магазин не подключён к DreamPOS. Обратитесь к владельцу магазина.', findRichText: true), findsOneWidget);
    expect(find.byKey(const ValueKey('subscription-gate-connect')), findsNothing);
    expect(find.byKey(const ValueKey('subscription-gate-lock')), findsOneWidget);
    await app.dispose();
  });

  testWidgets('waiting for confirmation: the store and the account to name, «Проверить сейчас»', (tester) async {
    final app = await _pump(tester, _connected(sub: null));
    expect(find.byKey(const ValueKey('subscription-gate-pending')), findsOneWidget);
    expect(find.text('Магазин ожидает подтверждения'), findsOneWidget);
    expect(find.textContaining('«Магазин у дома»', findRichText: true), findsOneWidget);
    expect(find.textContaining('shop@example.uz', findRichText: true), findsOneWidget);
    expect(find.byKey(const ValueKey('subscription-gate-check')), findsOneWidget);
    await app.dispose();
  });

  testWidgets('blocked: the platform owner\'s reason; not checked yet; three days offline', (tester) async {
    final app = await _pump(tester, _connected(sub: _confirmed, blocked: true, reason: 'Долг за ноябрь'));
    expect(find.byKey(const ValueKey('subscription-gate-blocked')), findsOneWidget);
    expect(find.textContaining('Причина: Долг за ноябрь', findRichText: true), findsOneWidget);
    app.status(_connected(cached: false));
    await app.settle();
    expect(find.byKey(const ValueKey('subscription-gate-unchecked')), findsOneWidget);
    app.status(_connected(sub: _confirmed, age: const Duration(days: 3, hours: 1)));
    await app.settle();
    expect(find.byKey(const ValueKey('subscription-gate-offline')), findsOneWidget);
    expect(find.text('Нет связи с DreamPOS'), findsOneWidget);
    await app.dispose();
  });

  testWidgets('an expired sign-in: «Войдите в аккаунт DreamPOS» and the way in, not «no internet»', (tester) async {
    final st = _connected(sub: _confirmed, age: const Duration(days: 3, hours: 1));
    final app = await _pump(
        tester,
        SyncStatus(
          phase: SyncPhase.error,
          storeId: st.storeId,
          storeName: st.storeName,
          email: st.email,
          signedIn: false,
          subscription: st.subscription,
        ));
    expect(find.text('Войдите в аккаунт DreamPOS'), findsOneWidget);
    expect(find.text('Нет связи с DreamPOS'), findsNothing);
    expect(find.byKey(const ValueKey('subscription-gate-connect')), findsOneWidget);
    await app.dispose();
  });

  testWidgets('«Отключить» says that the till stops selling', (tester) async {
    final app = await _pump(tester, _connected(sub: _confirmed), route: '/app/dashboard');
    app.container.read(settingsRequestedSectionProvider.notifier).request('sync');
    app.container.read(routerProvider).go('/app/settings');
    await app.settle(14);
    final disconnect = find.byKey(const ValueKey('sync-disconnect'));
    await tester.ensureVisible(disconnect);
    await tester.tap(disconnect);
    await app.settle();
    expect(find.textContaining('Касса перестанет продавать, пока магазин снова не подключат к DreamPOS.'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await app.settle();
    await app.dispose();
  });

  testWidgets('confirmed: the till sells; never a gate over an open receipt', (tester) async {
    final app = await _pump(tester, _connected(sub: _confirmed));
    expect(find.byKey(_gate), findsNothing);
    app.container.read(cartProvider.notifier).addProduct(app.tea);
    await app.settle();
    app.status(_connected(sub: _confirmed, blocked: true));
    await app.settle();
    expect(find.byKey(_gate), findsNothing, reason: 'the open receipt is finished first');
    app.container.read(cartProvider.notifier).clear();
    await app.settle();
    expect(find.byKey(_gate), findsOneWidget);
    await app.dispose();
  });

  testWidgets('back office: the stop strip for everyone, the offline warning, «О программе» says why', (tester) async {
    final app = await _pump(tester, _connected(sub: null), route: '/app/dashboard');
    expect(find.byKey(const ValueKey('app-banner-licence')), findsOneWidget);
    expect(find.textContaining('Продажи остановлены: магазин ожидает подтверждения владельцем DreamPOS'), findsOneWidget);
    app.container.read(settingsRequestedSectionProvider.notifier).request('about');
    app.container.read(routerProvider).go('/app/settings');
    await app.settle(14);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('about-subscription-pill')),
            matching: find.text('Магазин ожидает подтверждения владельцем DreamPOS')),
        findsOneWidget);
    app.container.read(routerProvider).go('/app/dashboard');
    await app.settle();
    app.status(_connected(sub: _confirmed, age: const Duration(days: 2, hours: 2)));
    await app.settle();
    expect(find.byKey(const ValueKey('app-banner-licence')), findsNothing);
    expect(find.byKey(const ValueKey('app-banner-licence-offline')), findsOneWidget);
    expect(find.textContaining('через 1 дн. продажи остановятся'), findsOneWidget);
    await app.dispose();
  });

  testWidgets('a dev build is unchanged: a store set up on this device sells', (tester) async {
    final app = await _pump(tester, const SyncStatus(), env: const AppEnv());
    expect(find.byKey(_gate), findsNothing);
    expect(find.byKey(const ValueKey('app-banner-licence')), findsNothing);
    await app.dispose();
  });

  group('console', () {
    Future<PlatformApproval?> approve(WidgetTester tester, Future<void> Function() steps) async {
      PlatformApproval? out;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('ru'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async =>
                    out = await showDialog<PlatformApproval>(context: c, builder: (_) => const PlatformApproveDialog(storeName: 'Магазин у дома')),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await steps();
      await tester.pumpAndSettle();
      return out;
    }

    testWidgets('«Подтвердить магазин»: trial days of the owner\'s choice, paid months, pilot; a wrong number is refused',
        (tester) async {
      var a = await approve(tester, () async {
        expect(find.descendant(of: find.byKey(const ValueKey('platform-approve-dialog')), matching: find.text('Подтвердить магазин')),
            findsWidgets);
        expect(find.byKey(const ValueKey('platform-approve-store')), findsOneWidget);
        expect(find.text('Магазин у дома'), findsOneWidget);
        await tester.enterText(find.byKey(const ValueKey('platform-approve-amount')), '30');
        await tester.tap(find.byKey(const ValueKey('platform-approve-tariff-start')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('platform-approve-ok')));
      });
      expect(a?.term, PlatformApprovalTerm.trial);
      expect(a?.amount, 30);
      expect(a?.tariff, Tariff.start);

      a = await approve(tester, () async {
        await tester.tap(find.byKey(const ValueKey('platform-approve-term-paid')));
        await tester.pump();
        expect(tester.widget<TextField>(find.byKey(const ValueKey('platform-approve-amount'))).controller!.text, '1');
        await tester.enterText(find.byKey(const ValueKey('platform-approve-amount')), '0');
        await tester.pump();
        expect(tester.widget<FilledButton>(find.byKey(const ValueKey('platform-approve-ok'))).onPressed, isNull);
        await tester.enterText(find.byKey(const ValueKey('platform-approve-amount')), '3');
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('platform-approve-ok')));
      });
      expect(a?.term, PlatformApprovalTerm.paid);
      expect(a?.amount, 3);
      expect(a?.tariff, Tariff.business, reason: 'the default tariff');

      a = await approve(tester, () async {
        await tester.tap(find.byKey(const ValueKey('platform-approve-term-pilot')));
        await tester.pump();
        expect(find.byKey(const ValueKey('platform-approve-amount')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('platform-approve-ok')));
      });
      expect(a?.term, PlatformApprovalTerm.pilot);
    });

    testWidgets('a store without a subscription «Ждёт подтверждения»', (tester) async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('ru'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: Column(children: [
            PlatformSubscriptionPill(subscription: null, blocked: false),
            PlatformSubscriptionPill(subscription: null, blocked: true),
          ]),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Ждёт подтверждения'), findsOneWidget);
      expect(find.textContaining('Заблок'), findsOneWidget, reason: 'a blocked store says blocked');
      // …and that it was never confirmed: it is not on the pilot.
      expect(find.text('Ждёт подтверждения · Заблокирован'), findsOneWidget);
      expect(find.textContaining('Пилот'), findsNothing);
    });
  });
}
