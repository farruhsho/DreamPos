// «Подписка» in the platform console (platform-plus R3) against the
// in-memory Firestore emulator that mirrors firebase/firestore.rules: the
// store list shows tariff + status + days left (a store without a document
// waits for confirmation: its tills do not sell until the platform owner
// confirms it), the «Ожидают подтверждения» and «Активные» tabs; the store
// page confirms the store («Пилот»), then changes the
// tariff, extends, records a payment (by hand), switches a feature for this
// store only and back to the tariff, turns «Магазин телефонов» on and off
// (its own switch: in no tariff, never «По тарифу»), sets a limit and whether
// the till sells after expiry; every change lands in the history. Desktop
// and phone width. «Магазин телефонов» off is written as false, never
// removed (registers keep it on until they read an explicit false), and
// the tariff, extension and payment writes keep it.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/platform/platform_subscription.dart' show platformExtended, platformFeaturesAfter;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';
import '../../support/platform_fixture.dart';

class _App {
  _App(this.tester, this.container, this.fixture);
  final WidgetTester tester;
  final ProviderContainer container;
  final Fixture fixture;

  Future<void> settle([int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(Finder f, [int n = 10]) async {
    if (f.first.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(f.first);
      await tester.pump();
    }
    await tester.tap(f.first);
    await settle(n);
  }

  Future<void> tapKey(String key, [int n = 10]) async {
    await platformOpenMenuFor(tester, key);
    await tap(find.byKey(ValueKey(key)), n);
  }

  Future<void> text(String value) async {
    await tester.enterText(find.byKey(const ValueKey('platform-text')), value);
    await tapKey('platform-text-ok', 14);
  }

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(fixture.db.close);
  }
}

Future<_App> _console(WidgetTester tester, PlatformWorld w, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final f = (await tester.runAsync(() async {
    final f = await Fixture.create();
    await f.db.setSetting('setup_done', '1');
    return f;
  }))!;
  final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(f.db), ...platformOverrides(w.emu)]);
  await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const DreamPosApp()));
  final app = _App(tester, c, f);
  await app.settle();
  c.read(routerProvider).go('/platform');
  await app.settle();
  await tester.enterText(find.byKey(const ValueKey('sync-email')), platformOwnerEmail);
  await tester.enterText(find.byKey(const ValueKey('sync-password')), platformPassword);
  await app.tapKey('sync-sign-in', 14);
  return app;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  test('«Подтвердить» only creates: a store confirmed meanwhile is never overwritten', () async {
    final w = await seedPlatform();
    final id = w.marketId!;
    final api = platformTestApi(w.emu);
    await api.signIn(email: platformOwnerEmail, password: platformPassword);
    final paid = StoreSubscription(tariff: Tariff.business, paidUntil: DateTime.now().add(const Duration(days: 365)));
    await api.changeSubscription(id, action: 'create', summary: 'Оплачено', change: (_) => paid, createOnly: true);
    await expectLater(
      api.changeSubscription(id,
          action: 'create',
          summary: 'Пробный',
          change: (_) => StoreSubscription(tariff: Tariff.start, trialUntil: DateTime.now().add(const Duration(days: 14))),
          createOnly: true),
      throwsA(isA<PlatformSubscriptionExists>()),
    );
    final f = w.emu.fields('stores/$id/subscription/current');
    expect(f['tariff'], 'business');
    expect(f['rev'], 1);
    expect(w.emu.docIds('stores/$id/subscriptionLog'), hasLength(1));
  });

  test('«Магазин телефонов»: off is written as false; tariff, extension, payment and feature writes keep it',
      () async {
    final w = await seedPlatform();
    final id = w.marketId!;
    final sub = 'stores/$id/subscription/current';
    final api = platformTestApi(w.emu);
    await api.signIn(email: platformOwnerEmail, password: platformPassword);
    Object? phoneShop() => (w.emu.fields(sub)['features'] as Map)[SubFeature.phoneShop];
    Future<void> change(String action, StoreSubscription Function(StoreSubscription c) f, {PlatformPaymentDraft? pay}) =>
        api.changeSubscription(id, action: action, summary: action, change: f, payment: pay);
    Future<void> switchTo(String feature, bool? on) =>
        change('feature', (c) => c.copyWith(features: platformFeaturesAfter(c, feature, on)));

    await api.changeSubscription(id,
        action: 'create',
        summary: 'Пилот',
        change: (_) => const StoreSubscription(tariff: Tariff.pilot),
        createOnly: true);
    await switchTo(SubFeature.phoneShop, true);
    expect(phoneShop(), isTrue);

    // The other writes of the console keep the key.
    await change('tariff', (c) => c.copyWith(tariff: Tariff.start));
    expect(phoneShop(), isTrue, reason: 'tariff');
    await change('extend', (c) => c.copyWith(paidUntil: platformExtended(c, 1)));
    expect(phoneShop(), isTrue, reason: 'extension');
    await change('payment', (c) => c.copyWith(paidUntil: platformExtended(c, 1)),
        pay: PlatformPaymentDraft(amount: 100000, paidAt: DateTime.now(), method: 'Наличные', months: 1));
    expect(phoneShop(), isTrue, reason: 'payment');
    await switchTo(SubFeature.credit, true);
    await switchTo(SubFeature.credit, null);
    expect(phoneShop(), isTrue, reason: 'another feature');
    expect((w.emu.fields(sub)['features'] as Map).containsKey(SubFeature.credit), isFalse,
        reason: 'a tariff feature back to the tariff is still no override');

    // Off: an explicit false, kept by the next writes too.
    await switchTo(SubFeature.phoneShop, false);
    expect(phoneShop(), isFalse);
    expect((w.emu.fields(sub)['features'] as Map).containsKey(SubFeature.phoneShop), isTrue);
    await change('tariff', (c) => c.copyWith(tariff: Tariff.business));
    expect(phoneShop(), isFalse);
    final read = StoreSubscription.fromFields(w.emu.fields(sub))!;
    expect(read.features[SubFeature.phoneShop], isFalse, reason: 'what the tills read: an explicit off');
  });

  for (final MapEntry(key: name, value: size) in {
    'desktop': const Size(1400, 1000),
    'phone': const Size(375, 812),
  }.entries) {
    testWidgets('$name: list tabs, confirm → tariff, extend, payment, feature, limit, selling, history',
        (tester) async {
      final w = (await tester.runAsync(seedPlatform))!;
      final id = w.marketId!;
      final sub = 'stores/$id/subscription/current';
      final app = await _console(tester, w, size);

      // Another store already pays and ends in 3 days: the filter finds it.
      await tester.runAsync(() async {
        final api = platformTestApi(w.emu);
        await api.signIn(email: platformOwnerEmail, password: platformPassword);
        await api.changeSubscription(w.testStoreId!,
            action: 'extend',
            summary: 'Продлено',
            change: (c) => c.copyWith(tariff: Tariff.start, paidUntil: DateTime.now().add(const Duration(days: 3))));
      });

      await app.tapKey('platform-tab-stores');
      // The console read the platform before that change: «Обновить».
      await app.tapKey('platform-refresh', 14);
      expect(find.byKey(ValueKey('platform-store-sub-$id')), findsOneWidget);
      expect(
          find.descendant(of: find.byKey(ValueKey('platform-store-sub-$id')), matching: find.text('Ждёт подтверждения')),
          findsOneWidget);
      // «Ожидают подтверждения»: only stores without a subscription.
      await app.tapKey('platform-stores-tab-1');
      expect(find.byKey(ValueKey('platform-store-$id')), findsOneWidget);
      expect(find.byKey(ValueKey('platform-store-${w.testStoreId}')), findsNothing, reason: 'it has a subscription');
      // «Активные»: the store that pays, ending in 3 days.
      await app.tapKey('platform-stores-tab-3');
      expect(
          find.descendant(of: find.byKey(ValueKey('platform-store-sub-${w.testStoreId}')), matching: find.text('Активна')),
          findsOneWidget);
      expect(find.textContaining('Старт · ещё 3 дн.'), findsOneWidget);
      expect(find.byKey(ValueKey('platform-store-$id')), findsNothing);
      await app.tapKey('platform-stores-tab-0');

      await app.tapKey('platform-store-$id', 14);
      expect(find.byKey(const ValueKey('platform-subscription')), findsOneWidget);
      expect(find.byKey(const ValueKey('platform-sub-pending')), findsOneWidget);
      expect(find.byKey(const ValueKey('platform-sub-tariff')), findsNothing, reason: 'confirm first');

      // Confirm the store: the free pilot (the first document, rev 1).
      await app.tapKey('platform-sub-approve');
      await app.tapKey('platform-approve-term-pilot');
      await app.tapKey('platform-approve-ok', 14);
      expect(w.emu.fields(sub)['tariff'], 'pilot');
      expect(w.emu.fields(sub)['sellWhenExpired'], false);
      expect(w.emu.fields(sub)['rev'], 1);
      expect(find.byKey(const ValueKey('platform-sub-pending')), findsNothing);

      // Tariff.
      await app.tapKey('platform-sub-tariff');
      await app.tapKey('platform-sub-tariff-start', 14);
      expect(w.emu.fields(sub)['tariff'], 'start');
      expect(w.emu.fields(sub)['rev'], 2);

      // Extend by 2 months: the dialog shows the resulting date first.
      await app.tapKey('platform-sub-extend');
      await app.tapKey('platform-op-months-plus', 2);
      expect(find.text('2'), findsWidgets);
      expect(find.byKey(const ValueKey('platform-op-preview')), findsOneWidget);
      await app.tapKey('platform-sub-extend-ok', 14);
      final paid = DateTime.parse(w.emu.fields(sub)['paidUntil']! as String);
      expect(paid.difference(DateTime.now()).inDays, inInclusiveRange(55, 62));
      // Cancelled: nothing is written.
      await app.tapKey('platform-sub-extend');
      await app.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Отмена')));
      expect(w.emu.fields(sub)['rev'], 3);

      // Record a payment with one more month.
      await app.tapKey('platform-sub-payment');
      await tester.enterText(find.byKey(const ValueKey('platform-sub-amount')), '300000');
      await tester.enterText(find.byKey(const ValueKey('platform-sub-method')), 'Наличные');
      await app.tapKey('platform-sub-payment-ok', 14);
      expect(w.emu.docIds('stores/$id/payments'), hasLength(1));
      final pay = w.emu.fields('stores/$id/payments/${w.emu.docIds('stores/$id/payments').single}');
      expect(pay['amount'], 300000);
      expect(pay['currency'], 'UZS');
      expect(pay['method'], 'Наличные');
      expect(pay['months'], 1);
      final paid2 = DateTime.parse(w.emu.fields(sub)['paidUntil']! as String);
      expect(paid2.isAfter(paid), isTrue);
      expect(find.byKey(const ValueKey('platform-sub-payments')), findsOneWidget);

      // Credit for this store only (not in «Старт»), then back to the tariff.
      await app.tapKey('platform-sub-feature-switch-credit', 14);
      expect(w.emu.fields(sub)['features'], {'credit': true});
      await app.tapKey('platform-sub-feature-reset-credit', 14);
      expect(w.emu.fields(sub)['features'], isEmpty);

      // «Магазин телефонов»: its own switch, not a tariff feature.
      expect(find.byKey(const ValueKey('platform-sub-feature-phone_shop')), findsNothing,
          reason: 'not in «Функции», never «По тарифу»');
      SwitchListTile phoneShop() => tester.widget<SwitchListTile>(find.byKey(const ValueKey('platform-sub-phone-shop')));
      expect(phoneShop().value, isFalse, reason: 'off: in no tariff');
      expect(find.text('Магазин телефонов'), findsOneWidget);
      await app.tapKey('platform-sub-phone-shop', 14);
      expect(w.emu.fields(sub)['features'], {'phone_shop': true});
      expect(phoneShop().value, isTrue, reason: 'read back from the document');
      final logBefore = w.emu.docIds('stores/$id/subscriptionLog').length;
      await app.tapKey('platform-sub-phone-shop', 14);
      expect(w.emu.fields(sub)['features'], {'phone_shop': false},
          reason: 'off is written, never removed: the tills keep it on until they read false');
      expect(phoneShop().value, isFalse);
      expect(w.emu.docIds('stores/$id/subscriptionLog'), hasLength(logBefore + 1));
      await app.tapKey('platform-sub-phone-shop', 14);
      expect(w.emu.fields(sub)['features'], {'phone_shop': true});

      // Staff limit 5, then back to the tariff.
      await app.tapKey('platform-sub-limit-edit-staff');
      await app.text('5');
      expect(w.emu.fields(sub)['limits'], {'staff': 5});

      // Selling after expiry: off since the confirmation; the owner lets this
      // one store sell after the end.
      await app.tapKey('platform-sub-selling', 14);
      expect(w.emu.fields(sub)['sellWhenExpired'], isTrue);

      // Contact for the shop's messages.
      await app.tapKey('platform-sub-contact-edit');
      await app.text('+998 90 123-45-67');
      expect(w.emu.fields(sub)['contact'], '+998 90 123-45-67');

      // Every change is in the history (newest first).
      final log = w.emu.docIds('stores/$id/subscriptionLog');
      expect(log, hasLength(w.emu.fields(sub)['rev']));
      await tester.ensureVisible(find.byKey(const ValueKey('platform-sub-history')));
      expect(find.textContaining('Тариф: Старт'), findsWidgets);
      expect(find.textContaining('Оплата 300'), findsWidgets);
      expect(find.text('Выключено: Продажа в долг'), findsNothing, reason: 'it was switched on, then reset');
      expect(find.text('Включено: Продажа в долг'), findsOneWidget);
      expect(find.text('Включено: Магазин телефонов'), findsNWidgets(2));
      expect(find.text('Выключено: Магазин телефонов'), findsOneWidget);
      final entries = [
        for (final e in w.emu.docIds('stores/$id/subscriptionLog')) w.emu.fields('stores/$id/subscriptionLog/$e')
      ];
      expect(entries.where((e) => e['action'] == 'feature' && e['summary'] == 'Включено: Магазин телефонов'), hasLength(2));
      await app.dispose();
    });
  }
}
