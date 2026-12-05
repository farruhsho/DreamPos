// «Подписки» of the platform console (ADM-14, gap M1) against the in-memory
// Firestore emulator that mirrors the rules, over the lived-in platform of
// seedPlatformRich: tab counts and the urgency order, the deep link from the
// nav provider (a tile of «Обзор»), a payment recorded from «Требуют
// оплаты» moving the store out of the tab after the refresh, «Продлить»,
// confirming a store from «Ожидают подтверждения», the CSV export of the
// current tab, the empty and error states; at 390 / 1024 / 1440 and an
// overflow pass in uz.
import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/platform/platform_flows.dart' show platformMoney;
import 'package:dreampos/features/platform/platform_kit.dart' show platformFileSaverProvider;
import 'package:dreampos/features/platform/platform_shell.dart' show PlatformSubsTab, platformNavProvider;
import 'package:dreampos/features/platform/platform_subscriptions_page.dart' show platformSubsRows;
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';
import '../../support/platform_fixture.dart';

const _desktop = Size(1440, 900);
const _tablet = Size(1024, 768);
const _phone = Size(390, 844);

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

  /// «Подписки» from the menu (the drawer on a phone).
  Future<void> openSubs() => tapKey('platform-tab-subscriptions', 14);

  Future<void> tab(PlatformSubsTab t) => tapKey('platform-subs-tab-${t.index}', 6);

  /// The counter of the tab [t].
  String count(PlatformSubsTab t) => tester
      .widgetList<Text>(
          find.descendant(of: find.byKey(ValueKey('platform-subs-tab-${t.index}')), matching: find.byType(Text)))
      .last
      .data!;

  Finder row(String id) => find.byKey(ValueKey('platform-subs-row-$id'));

  /// Store ids of the visible rows, top to bottom.
  List<String> order(Iterable<String> ids) {
    final shown = [for (final id in ids) if (row(id).evaluate().isNotEmpty) id];
    shown.sort((a, b) => tester.getTopLeft(row(a)).dy.compareTo(tester.getTopLeft(row(b)).dy));
    return shown;
  }

  PlatformSnapshot get snapshot => container.read(platformSnapshotProvider).value!;

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(fixture.db.close);
    L.reset();
  }
}

/// Opens /platform and signs in as the platform owner.
Future<_App> _console(WidgetTester tester, PlatformWorld w,
    {Size size = _desktop, String locale = 'ru', List<Override> extra = const []}) async {
  SharedPreferences.setMockInitialValues({'ui_locale': locale});
  L.reset();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final f = (await tester.runAsync(() async {
    final f = await Fixture.create();
    await f.db.setSetting('setup_done', '1');
    await f.db.setSetting('store_name', 'Тестовый магазин');
    return f;
  }))!;
  final c = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(f.db),
    uiLocaleProvider.overrideWith(() => UiLocaleNotifier(locale)),
    ...platformOverrides(w.emu),
    ...extra,
  ]);
  await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const DreamPosApp()));
  final app = _App(tester, c, f);
  await app.settle();
  c.read(routerProvider).go('/platform');
  await app.settle();
  await tester.enterText(find.byKey(const ValueKey('sync-email')), platformOwnerEmail);
  await tester.enterText(find.byKey(const ValueKey('sync-password')), platformPassword);
  await app.tapKey('sync-sign-in', 16);
  return app;
}

void main() {
  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('tabs: counts, the urgency order, the head facts and whom to remind (1440)', (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w);
    await app.openSubs();

    // «Требуют оплаты» first: grace + expired, the most overdue on top.
    expect(app.count(PlatformSubsTab.needPayment), '2');
    expect(app.count(PlatformSubsTab.endingSoon), '1');
    expect(app.count(PlatformSubsTab.trial), '1');
    expect(app.count(PlatformSubsTab.pilot), '1');
    expect(app.count(PlatformSubsTab.pending), '3');
    expect(app.count(PlatformSubsTab.all), '11');
    expect(app.order(ids.values), [ids['expired'], ids['grace']]);
    expect(find.text('Требуют оплаты'), findsOneWidget);
    expect(find.text('Истекают ≤ 7 дн.'), findsOneWidget);

    // Head: confirmed stores (a subscription document: not the 3 waiting,
    // not the blocked store that was never confirmed), debtors, ≈ a month
    // by the latest payments of the running paid terms.
    final now = DateTime.now();
    final monthly = app.snapshot.monthlyEstimate(now)['UZS']!;
    expect(monthly, 250000 + 120000 + 800000 + 120000);
    expect(find.textContaining('7 подтверждено · 2 требуют оплаты · ≈ ${platformMoney(monthly, 'UZS')} в месяц'),
        findsOneWidget);
    expect(find.textContaining('данные на'), findsOneWidget);

    // Nobody is reminded automatically: the banner names whom to contact.
    final remind = find.byKey(const ValueKey('platform-subs-remind'));
    expect(find.descendant(of: remind, matching: find.textContaining('Бутик «Ипак йули», Кафе «Чинар»')), findsOneWidget);
    // Whom to contact: the owner's e-mail (in the row), not the platform's
    // own «Контакт для оплаты».
    expect(find.descendant(of: remind, matching: find.textContaining('e-mail владельца — в строке и в карточке магазина')),
        findsOneWidget);
    expect(find.descendant(of: remind, matching: find.textContaining('Контакт для оплаты')), findsNothing);
    expect(find.descendant(of: app.row(ids['expired']!), matching: find.textContaining(platformClientEmail)), findsOneWidget);
    // The table: overdue days, the end of the grace days, the last payment.
    expect(find.text('просрочено 25 дн.'), findsOneWidget);
    expect(find.text('просрочено 4 дн.'), findsOneWidget);
    // After the grace days the expired store has stopped selling (the
    // fixture confirms it with sellWhenExpired off, as the console does);
    // the grace store would keep selling.
    expect(find.descendant(of: app.row(ids['expired']!), matching: find.text('продажи после: нет')), findsOneWidget);
    expect(find.descendant(of: app.row(ids['expired']!), matching: find.text('продажи после: да')), findsNothing);
    expect(find.descendant(of: app.row(ids['grace']!), matching: find.text('продажи после: да')), findsOneWidget);
    // Stopped selling is red; the grace store's note has no tone.
    final stopped = tester.widget<Text>(
        find.descendant(of: app.row(ids['expired']!), matching: find.text('продажи после: нет')));
    expect(stopped.style?.fontWeight, FontWeight.w600);
    expect(find.byKey(ValueKey('platform-subs-pay-${ids['grace']}')), findsOneWidget);
    expect(find.byKey(ValueKey('platform-subs-extend-${ids['grace']}')), findsOneWidget);

    await app.tab(PlatformSubsTab.endingSoon);
    expect(app.order(ids.values), [ids['ending']]);
    expect(find.text('осталось 3 дн.'), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-subs-remind')), findsNothing);
    expect(app.container.read(platformNavProvider).subsTab, PlatformSubsTab.endingSoon);

    await app.tab(PlatformSubsTab.trial);
    expect(app.order(ids.values), [ids['trial']]);
    expect(find.text('Пробный до'), findsOneWidget);

    await app.tab(PlatformSubsTab.pilot);
    expect(app.order(ids.values), [ids['pilot']]);
    expect(find.text('Без срока'), findsOneWidget);

    // Waiting for confirmation: the longest waiting first, «Подтвердить».
    await app.tab(PlatformSubsTab.pending);
    final pending = [ids['pendingOld']!, w.marketId!, w.testStoreId!]
      ..sort((a, b) => app.snapshot.row(a)!.store.createdAt!.compareTo(app.snapshot.row(b)!.store.createdAt!));
    expect(app.order(pending), pending);
    for (final id in pending) {
      expect(find.byKey(ValueKey('platform-subs-confirm-$id')), findsOneWidget);
    }
    expect(find.byKey(ValueKey('platform-subs-pay-${ids['pendingOld']}')), findsNothing);
    expect(find.text('ждёт 6 дн.'), findsOneWidget);

    // «Все»: every store, debtors first, then the stores waiting, then terms
    // by their end; the blocked store has no money actions.
    await app.tab(PlatformSubsTab.all);
    final all = [...ids.values, w.marketId!, w.testStoreId!, w.blockedStoreId!];
    final order = app.order(all);
    expect(order, hasLength(11));
    expect(order.take(5), [ids['expired'], ids['grace'], ...pending]);
    expect(order.indexOf(ids['ending']!), lessThan(order.indexOf(ids['trial']!)));
    expect(order.indexOf(ids['trial']!), lessThan(order.indexOf(ids['active']!)));
    expect(order.last, w.blockedStoreId);
    expect(find.byKey(ValueKey('platform-subs-pay-${w.blockedStoreId}')), findsNothing);
    expect(find.byKey(ValueKey('platform-subs-confirm-${w.blockedStoreId}')), findsNothing);
    expect(platformSubsRows(app.snapshot, PlatformSubsTab.all, DateTime.now()).map((r) => r.id).toList(), order);

    // A row opens the store (the menu stays).
    await app.tap(app.row(ids['network']!), 14);
    expect(find.byKey(const ValueKey('platform-store-detail')), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-sidebar')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('deep link: the nav provider opens «Подписки» on its tab (1024)', (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w, size: _tablet);
    app.container.read(platformNavProvider.notifier).openSubscriptions(PlatformSubsTab.pending);
    await app.settle(8);
    expect(find.byKey(const ValueKey('platform-subs')), findsOneWidget);
    expect(app.row(ids['pendingOld']!), findsOneWidget);
    expect(app.row(ids['expired']!), findsNothing);

    app.container.read(platformNavProvider.notifier).openSubscriptions(PlatformSubsTab.endingSoon);
    await app.settle(4);
    expect(app.row(ids['ending']!), findsOneWidget);
    expect(app.row(ids['pendingOld']!), findsNothing);

    // Another section and back: the tab is kept.
    await app.tapKey('platform-tab-overview');
    await app.openSubs();
    expect(app.row(ids['ending']!), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('«Требуют оплаты»: a payment recorded from the row moves the store out after the refresh (1024)',
      (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w, size: _tablet);
    await app.openSubs();
    final grace = ids['grace']!;
    expect(app.count(PlatformSubsTab.needPayment), '2');

    // «Продлить» opens its dialog; cancelled, nothing is written.
    await app.tapKey('platform-subs-extend-${ids['expired']}');
    expect(find.byKey(const ValueKey('platform-sub-extend-dialog')), findsOneWidget);
    await app.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Отмена')));
    expect(find.byKey(const ValueKey('platform-sub-extend-dialog')), findsNothing);

    final before = w.emu.docIds('stores/$grace/payments').length;
    await app.tapKey('platform-subs-pay-$grace');
    expect(find.byKey(const ValueKey('platform-sub-payment-dialog')), findsOneWidget);
    expect(find.textContaining('Кафе «Чинар»'), findsWidgets);
    await tester.enterText(find.byKey(const ValueKey('platform-sub-amount')), '120000');
    await app.tapKey('platform-pay-method-1');
    await app.tapKey('platform-sub-payment-ok', 16);
    expect(find.byKey(const ValueKey('platform-sub-payment-dialog')), findsNothing);
    expect(w.emu.docIds('stores/$grace/payments'), hasLength(before + 1));
    final paidUntil = DateTime.parse(w.emu.fields('stores/$grace/subscription/current')['paidUntil']! as String);
    expect(paidUntil.isAfter(DateTime.now()), isTrue);

    // The snapshot was read again: the store left «Требуют оплаты».
    await app.settle(6);
    expect(app.row(grace), findsNothing);
    expect(app.row(ids['expired']!), findsOneWidget);
    expect(app.count(PlatformSubsTab.needPayment), '1');
    await app.tab(PlatformSubsTab.all);
    expect(app.row(grace), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('«Ожидают подтверждения»: «Подтвердить» confirms the store from the list (390)', (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w, size: _phone);
    await app.openSubs();
    await app.tab(PlatformSubsTab.pending);
    final id = ids['pendingOld']!;
    expect(app.row(id), findsOneWidget);
    expect(w.emu.exists('stores/$id/subscription/current'), isFalse);

    await app.tapKey('platform-subs-confirm-$id');
    expect(find.byKey(const ValueKey('platform-approve-dialog')), findsOneWidget);
    await app.tapKey('platform-approve-ok', 16);
    expect(w.emu.exists('stores/$id/subscription/current'), isTrue);
    expect(w.emu.fields('stores/$id/subscription/current')['trialUntil'], isNotNull);
    await app.settle(6);
    expect(app.row(id), findsNothing);
    expect(app.count(PlatformSubsTab.pending), '2');
    expect(app.count(PlatformSubsTab.trial), '2');
    await app.tab(PlatformSubsTab.trial);
    expect(app.row(id), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('«Экспорт» writes the rows of the current tab, most urgent first', (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final saved = <(String, String)>[];
    // A phone also copies the table: the clipboard answers in the test.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final app = await _console(tester, w, extra: [
      platformFileSaverProvider.overrideWithValue((name, bytes) async {
        saved.add((name, utf8.decode(bytes)));
        return 'C:/exports/$name';
      }),
    ]);
    await app.openSubs();
    await app.tapKey('platform-export', 6);
    expect(saved, hasLength(1));
    final (name, csv) = saved.single;
    expect(name, startsWith('dreampos_subscriptions_'));
    expect(name, endsWith('.csv'));
    final lines = csv.replaceFirst('\uFEFF', '').split('\r\n');
    expect(lines, hasLength(3));
    expect(lines.first, startsWith('Магазин;ID магазина;Владелец;Тариф;Статус;Оплачено до'));
    expect(lines[1], startsWith('Бутик «Ипак йули»;${ids['expired']};$platformClientEmail;Бизнес;Истекла;'));
    expect(lines[1], contains(';25;'));
    // «Продажи после»: the expired store stopped selling, the grace one sells.
    final header = lines.first.split(';');
    final selling = header.indexOf('Продажи после окончания');
    expect(selling, greaterThan(0), reason: lines.first);
    expect(lines[1].split(';')[selling], 'Нет');
    expect(lines[2].split(';')[selling], 'Да');
    expect(lines[2], startsWith('Кафе «Чинар»;${ids['grace']};'));
    expect(find.textContaining('Выгружено строк: 2'), findsOneWidget);

    await app.tab(PlatformSubsTab.pending);
    await app.tapKey('platform-export', 6);
    final pending = saved.last.$2.replaceFirst('\uFEFF', '').split('\r\n');
    expect(pending, hasLength(4));
    final first = platformSubsRows(app.snapshot, PlatformSubsTab.pending, DateTime.now()).first;
    expect(pending[1], startsWith('${first.name};${first.id};'));
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('empty tabs say so; a failed read shows «Повторить», a failed refresh keeps the rows', (tester) async {
    // The base platform: two stores waiting, one blocked, nobody owes.
    final w = (await tester.runAsync(seedPlatform))!;
    final app = await _console(tester, w);
    await app.openSubs();
    expect(find.byKey(const ValueKey('platform-subs-empty')), findsOneWidget);
    expect(find.text('Должников нет'), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-subs-remind')), findsNothing);
    await app.tab(PlatformSubsTab.trial);
    expect(find.text('Пробных периодов нет'), findsOneWidget);
    await app.tab(PlatformSubsTab.pending);
    expect(find.byKey(const ValueKey('platform-subs-empty')), findsNothing);
    expect(app.row(w.marketId!), findsOneWidget);

    // A refresh that fails keeps what was read, with the error on top.
    w.emu.failOps.add('list');
    await app.tapKey('platform-refresh', 14);
    expect(
        find.byKey(const ValueKey('sync-error')).evaluate().isNotEmpty ||
            find.byKey(const ValueKey('platform-subs-offline')).evaluate().isNotEmpty,
        isTrue);
    expect(app.row(w.marketId!), findsOneWidget);
    w.emu.failOps.clear();
    await app.tap(find.text('Повторить'), 14);
    expect(find.byKey(const ValueKey('sync-error')), findsNothing);
    expect(app.row(w.marketId!), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('a first read that fails: the error with «Повторить», then the rows', (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    // The store list fails from the start: the console has read nothing.
    w.emu.failOps.add('list');
    final app = await _console(tester, w);
    await app.openSubs();
    await app.settle(6);
    expect(find.byKey(const ValueKey('sync-error')), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-subs-list')), findsNothing);
    w.emu.failOps.clear();
    await app.tap(find.descendant(of: find.byKey(const ValueKey('sync-error')), matching: find.text('Повторить')), 14);
    expect(app.row(ids['expired']!), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  for (final locale in ['ru', 'uz']) {
    for (final size in [_phone, _tablet, _desktop]) {
      testWidgets('every tab fits at ${size.width.toInt()} in $locale', (tester) async {
        final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
        final app = await _console(tester, w, size: size, locale: locale);
        await app.openSubs();
        for (final t in PlatformSubsTab.values) {
          await app.tab(t);
          expect(find.byKey(const ValueKey('platform-subs-list')), findsOneWidget, reason: '$t');
          expect(tester.takeException(), isNull, reason: '$t');
        }
        // Money actions are where they belong at every width.
        await app.tab(PlatformSubsTab.needPayment);
        expect(find.byKey(ValueKey('platform-subs-pay-${ids['expired']}')), findsOneWidget);
        expect(find.byKey(ValueKey('platform-subs-extend-${ids['expired']}')), findsOneWidget);
        await app.dispose();
      });
    }
  }
}
