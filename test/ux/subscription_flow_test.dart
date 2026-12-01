// Platform-plus R3 in the shop app, at phone (375×812) and desktop
// (1280×800) width: a screen outside the tariff shows «Недоступно в вашем
// тарифе» (which tariff has it, the store's contact) and its menu item a
// lock; advanced report tabs likewise; an expired store whose selling the
// platform owner switched off shows «Продажи приостановлены» on the till
// (never a dead end: «Заблокировать» → PIN login); the expired / grace /
// ending strips by role; a new product of an expired store is refused; the
// payment dialog has no «В долг» outside the tariff; the staff limit refuses
// adding and re-activating an employee; a store without a
// subscription («Пилот») sees none of it.
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/auth/login_screen.dart';
import 'package:dreampos/features/catalog/product_editor.dart';
import 'package:dreampos/features/catalog/product_ui.dart' show PBtn;
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart' show parkedCartsFileProvider;
import 'package:dreampos/modules/m22_data/application/subscription_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dreampos/app/subscription_ui.dart' show mobileOsProvider;

import '../helpers.dart';

const _sizes = {'phone': Size(375, 812), 'desktop': Size(1280, 800)};
const _insightsTab = 'AI-аналитика';
final _now = DateTime.now();

SubscriptionState _state(StoreSubscription s) => SubscriptionState.of(
    CachedSubscription(storeId: 'st', subscription: s, fetchedAt: _now),
    storeId: 'st',
    now: _now);

final _startActive = _state(StoreSubscription(
    tariff: Tariff.start, paidUntil: _now.add(const Duration(days: 40)), contact: '+998 90 000-00-00'));
final _expiredNoSelling = _state(StoreSubscription(
    tariff: Tariff.business, paidUntil: _now.subtract(const Duration(days: 30)), sellWhenExpired: false));
final _expired = _state(StoreSubscription(tariff: Tariff.business, paidUntil: _now.subtract(const Duration(days: 30))));
final _grace = _state(StoreSubscription(tariff: Tariff.business, paidUntil: _now.subtract(const Duration(days: 2))));

class _App {
  _App(this.tester, this.container, this.db);
  final WidgetTester tester;
  final ProviderContainer container;
  final AppDatabase db;

  Future<void> settle([int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> go(String path) async {
    container.read(routerProvider).go(path);
    await settle();
  }

  Future<void> tapKey(String key, [int n = 10]) async {
    final f = find.byKey(ValueKey(key));
    if (f.first.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(f.first);
      await tester.pump();
    }
    await tester.tap(f.first);
    await settle(n);
  }

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(db.close);
  }
}

Future<_App> _pump(WidgetTester tester, AppDatabase db, Size size,
    {SubscriptionState? sub, User? login, bool mobileOs = false}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final c = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(db),
    parkedCartsFileProvider.overrideWithValue(() async => null),
    productPhotoDirProvider.overrideWithValue(() async => Directory.systemTemp),
    if (sub != null) subscriptionProvider.overrideWithValue(sub),
    // Widget tests run as Android; the phone gate has its own test.
    mobileOsProvider.overrideWithValue(mobileOs),
  ]);
  if (login != null) c.read(sessionProvider.notifier).login(login);
  await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const DreamPosApp()));
  final app = _App(tester, c, db);
  await app.settle();
  return app;
}

Future<(Fixture, User)> _store(WidgetTester tester) async => (await tester.runAsync(() async {
      final f = await Fixture.create();
      await f.db.setSetting('setup_done', '1');
      await f.db.setSetting('store_name', 'Тестовый магазин');
      final cashier = await AuthService(f.db).createUser(name: 'Кассир', role: Role.cashier, pin: '4826');
      return (f, cashier);
    }))!;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  for (final MapEntry(key: name, value: size) in _sizes.entries) {
    group('$name ${size.width.toInt()}×${size.height.toInt()}', () {
      testWidgets('pilot (no subscription): nothing locked, no strip', (tester) async {
        final (f, _) = await _store(tester);
        final app = await _pump(tester, f.db, size, login: f.owner);
        await app.go('/app/customers');
        expect(find.byKey(const ValueKey('feature-locked-crm_loyalty')), findsNothing);
        expect(find.byKey(const ValueKey('nav-locked-customers')), findsNothing);
        for (final k in ['expired', 'grace', 'ending', 'stale']) {
          expect(find.byKey(ValueKey('app-banner-subscription-$k')), findsNothing);
        }
        await app.dispose();
      });

      testWidgets('«Старт»: customers stay open with the tariff strip and the contact; report tabs locked',
          (tester) async {
        final (f, _) = await _store(tester);
        await tester.runAsync(() => f.customer('Борис Должников'));
        final app = await _pump(tester, f.db, size, sub: _startActive, login: f.owner);
        await app.go('/app/customers');
        // Existing customers are never hidden: the screen opens with a strip.
        expect(find.byKey(const ValueKey('feature-limited-crm_loyalty')), findsOneWidget);
        expect(find.byKey(const ValueKey('feature-locked-crm_loyalty')), findsNothing);
        expect(find.text('Борис Должников'), findsWidgets);
        expect(find.textContaining('доступно в тарифе «Бизнес»'), findsOneWidget);
        expect(find.textContaining('Ваш тариф — «Старт»'), findsOneWidget);
        expect(find.textContaining('+998 90 000-00-00'), findsOneWidget);
        if (name == 'desktop') {
          expect(find.byKey(const ValueKey('nav-locked-customers')), findsOneWidget);
          expect(find.byKey(const ValueKey('nav-locked-purchasing')), findsNothing, reason: 'Старт has purchasing');
        }
        // Purchasing is in «Старт».
        await app.go('/app/purchasing');
        expect(find.byKey(const ValueKey('feature-limited-purchasing')), findsNothing);
        // Reports: the basics open, advanced tabs explain.
        await app.go('/app/analytics');
        expect(find.byKey(const ValueKey('feature-locked-reports_advanced')), findsNothing, reason: 'sales tab');
        final tab = find.descendant(of: find.byType(TabBar), matching: find.text(_insightsTab));
        await tester.ensureVisible(tab);
        await tester.tap(tab);
        await app.settle();
        expect(find.byKey(const ValueKey('feature-locked-reports_advanced')), findsOneWidget);
        await app.dispose();
      });

      testWidgets('expired, selling off: the till gate for the cashier, «Заблокировать» → PIN', (tester) async {
        final (f, cashier) = await _store(tester);
        final app = await _pump(tester, f.db, size, sub: _expiredNoSelling, login: cashier);
        expect(app.container.read(routerProvider).state.uri.path, '/pos');
        expect(find.byKey(const ValueKey('subscription-selling-gate')), findsOneWidget);
        expect(find.text('Продажи приостановлены'), findsWidgets);
        expect(find.byKey(const ValueKey('app-banner-subscription-expired')), findsOneWidget,
            reason: 'everyone sees why');
        expect(find.byKey(const ValueKey('subscription-gate-backup')), findsNothing, reason: 'a cashier');
        await app.tapKey('subscription-gate-lock');
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(app.container.read(sessionProvider), isNull);
        await app.dispose();
      });

      testWidgets('expired, selling off: never over an open receipt; the owner reaches the backup', (tester) async {
        final (f, _) = await _store(tester);
        final product = (await tester.runAsync(() => f.product('Чай', price: 5000)))!;
        final app = await _pump(tester, f.db, size, sub: _expiredNoSelling, login: f.owner);
        await app.go('/pos');
        app.container.read(cartProvider.notifier).addProduct(product);
        await app.settle();
        expect(find.byKey(const ValueKey('subscription-selling-gate')), findsNothing);
        app.container.read(cartProvider.notifier).clear();
        await app.settle();
        expect(find.byKey(const ValueKey('subscription-selling-gate')), findsOneWidget);
        expect(find.byKey(const ValueKey('subscription-gate-backup')), findsOneWidget);
        await app.dispose();
      });

      testWidgets('expired with selling allowed: the till works; a new product is refused', (tester) async {
        final (f, _) = await _store(tester);
        final app = await _pump(tester, f.db, size, sub: _expired, login: f.owner);
        await app.go('/pos');
        expect(find.byKey(const ValueKey('subscription-selling-gate')), findsNothing);
        await app.go('/app/catalog/products');
        expect(find.byKey(const ValueKey('app-banner-subscription-expired')), findsOneWidget);
        final create = find.widgetWithText(PBtn, 'Новый товар');
        if (create.evaluate().isNotEmpty) {
          await tester.tap(create.first);
        } else {
          await tester.tap(find.byTooltip('Новый товар').first);
        }
        await app.settle();
        expect(find.byType(ProductEditor), findsNothing);
        expect(find.textContaining('Подписка истекла: новые документы этого вида недоступны'), findsOneWidget);
        await app.dispose();
      });

      testWidgets('the app on a phone without «Склад на телефоне»: explained, «Заблокировать» → PIN', (tester) async {
        final (f, _) = await _store(tester);
        final app = await _pump(tester, f.db, size, sub: _startActive, login: f.owner, mobileOs: true);
        expect(find.byKey(const ValueKey('feature-locked-mobile_stock')), findsOneWidget);
        await app.tapKey('feature-locked-lock');
        expect(find.byType(LoginScreen), findsOneWidget);
        await app.dispose();
      });

      testWidgets('phone without «Склад на телефоне»: never over an open receipt; Settings stay reachable',
          (tester) async {
        final (f, _) = await _store(tester);
        final product = (await tester.runAsync(() => f.product('Чай', price: 5000)))!;
        final app = await _pump(tester, f.db, size, sub: _startActive, login: f.owner, mobileOs: true);
        await app.go('/pos');
        expect(find.byKey(const ValueKey('feature-locked-mobile_stock')), findsOneWidget);
        // A receipt already open (the tariff changed mid-sale) stays usable.
        app.container.read(cartProvider.notifier).addProduct(product);
        await app.settle();
        expect(find.byKey(const ValueKey('feature-locked-mobile_stock')), findsNothing);
        app.container.read(cartProvider.notifier).clear();
        await app.settle();
        expect(find.byKey(const ValueKey('feature-locked-mobile_stock')), findsOneWidget);
        // «Настройки» from the lock view: sync, backup, data are reachable.
        await app.tapKey('feature-locked-settings');
        expect(app.container.read(routerProvider).state.uri.path, '/app/settings');
        expect(find.byKey(const ValueKey('feature-locked-mobile_stock')), findsNothing);
        await app.go('/app/dashboard');
        expect(find.byKey(const ValueKey('feature-locked-mobile_stock')), findsOneWidget);
        await app.dispose();
      });

      testWidgets('phone gate: a cashier gets no «Настройки», only «Заблокировать»', (tester) async {
        final (f, cashier) = await _store(tester);
        final app = await _pump(tester, f.db, size, sub: _startActive, login: cashier, mobileOs: true);
        expect(find.byKey(const ValueKey('feature-locked-mobile_stock')), findsOneWidget);
        expect(find.byKey(const ValueKey('feature-locked-settings')), findsNothing);
        expect(find.byKey(const ValueKey('feature-locked-lock')), findsOneWidget);
        await app.dispose();
      });

      testWidgets('«Старт» staff limit (3): adding and turning an employee back on are refused', (tester) async {
        final (f, _) = await _store(tester);
        await tester.runAsync(() async {
          await AuthService(f.db).createUser(name: 'Продавец', role: Role.cashier, pin: '5937');
          final old = await AuthService(f.db).createUser(name: 'Старый', role: Role.cashier, pin: '6148');
          await (f.db.update(f.db.users)..where((u) => u.id.equals(old.id)))
              .write(const UsersCompanion(isActive: Value(false)));
        });
        final app = await _pump(tester, f.db, size, sub: _startActive, login: f.owner);
        await app.go('/app/staff/employees');
        // Owner, «Кассир» and «Продавец» are active: the limit is reached.
        await app.tapKey('add_user');
        expect(find.textContaining('не больше 3 активных сотрудников'), findsOneWidget);
        expect(find.byType(Dialog), findsNothing, reason: 'no user form');
        await tester.pump(const Duration(seconds: 5));
        await app.settle();
        await tester.tap(find.widgetWithText(FilterChip, 'Неактивные'));
        await app.settle();
        await tester.enterText(find.byType(TextField).first, 'Старый');
        await app.settle();
        final menu = find.byType(PopupMenuButton<String>);
        await tester.ensureVisible(menu.last);
        await tester.tap(menu.last);
        await app.settle();
        await tester.tap(find.text('Активировать').last);
        await app.settle();
        expect(find.textContaining('не больше 3 активных сотрудников'), findsOneWidget);
        expect(find.byType(Dialog), findsNothing, reason: 'no PIN dialog');
        await app.dispose();
      });

      testWidgets('«О программе» shows the real subscription, not the old 30-day trial', (tester) async {
        final (f, _) = await _store(tester);
        for (final (sub, text) in [
          (null, 'Пилот'),
          (_startActive, 'Старт · Активна'),
          (_expired, 'Бизнес · Истекла'),
        ]) {
          final app = await _pump(tester, f.db, size, sub: sub, login: f.owner);
          await app.go('/app/settings');
          await app.tapKey('nav-about');
          final card = find.byKey(const ValueKey('about-subscription'));
          await tester.ensureVisible(card);
          await app.settle(2);
          expect(find.descendant(of: card, matching: find.text(text)), findsOneWidget, reason: text);
          expect(find.textContaining('Пробный период'), findsNothing);
          await tester.pumpWidget(const SizedBox());
          app.container.dispose();
          await tester.pump(const Duration(milliseconds: 200));
        }
        await tester.runAsync(f.db.close);
      });

      testWidgets('grace: the owner is warned, the cashier is not', (tester) async {
        final (f, cashier) = await _store(tester);
        final owner = await _pump(tester, f.db, size, sub: _grace, login: f.owner);
        await owner.go('/app/dashboard');
        expect(find.byKey(const ValueKey('app-banner-subscription-grace')), findsOneWidget);
        expect(find.textContaining('льготный период'), findsOneWidget);
        owner.container.read(sessionProvider.notifier).logout();
        await owner.settle();
        owner.container.read(sessionProvider.notifier).login(cashier);
        await owner.go('/pos');
        expect(find.byKey(const ValueKey('app-banner-subscription-grace')), findsNothing);
        await owner.dispose();
      });
    });
  }
}
