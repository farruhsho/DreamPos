// «Обзор» of the platform console (ADM-02, gap M7) against the in-memory
// Firestore emulator that mirrors the rules, with the lived-in platform of
// seedPlatformRich: the money-first tiles (their numbers, and each one opens
// its list already filtered through platformNavProvider), the lists of what
// waits for the owner (confirmation, terms ending within 7 days, overdue
// payments) with their actions (a payment recorded from the list writes
// once), empty lists, a failed first read, an offline refresh that keeps
// the data, and an overflow pass in uz at 390 / 1024 / 1440.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/design/design.dart' show DdStatCard;
import 'package:dreampos/features/platform/platform_shell.dart';
import 'package:dreampos/features/platform/platform_widgets.dart' show PlatformBlockedBadge;
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';
import '../../support/platform_fixture.dart';
import '../../ux/harness.dart' show uxSizes;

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

  PlatformNav get nav => container.read(platformNavProvider);
  PlatformSnapshot get snap => container.read(platformSnapshotProvider).value!;

  /// Back to «Обзор» from another section.
  Future<void> overview() async {
    await tapKey('platform-tab-overview', 12);
    expect(find.byKey(const ValueKey('platform-overview')), findsOneWidget);
  }

  void size(Size s) {
    tester.view.physicalSize = s;
    tester.view.devicePixelRatio = 1;
  }

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(fixture.db.close);
  }
}

/// Opens /platform and signs in as the platform owner.
Future<_App> _console(WidgetTester tester, PlatformWorld w,
    {Size size = const Size(1440, 900), List<Override> extra = const []}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final f = (await tester.runAsync(() async {
    final f = await Fixture.create();
    await f.db.setSetting('setup_done', '1');
    return f;
  }))!;
  final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(f.db), ...platformOverrides(w.emu), ...extra]);
  await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const DreamPosApp()));
  final app = _App(tester, c, f);
  await app.settle();
  c.read(routerProvider).go('/platform');
  await app.settle();
  await tester.enterText(find.byKey(const ValueKey('sync-email')), platformOwnerEmail);
  await tester.enterText(find.byKey(const ValueKey('sync-password')), platformPassword);
  await app.tapKey('sync-sign-in', 16);
  expect(find.byKey(const ValueKey('platform-overview')), findsOneWidget);
  return app;
}

/// The figure of a tile (its second Text; a money figure is a Text.rich
/// whose unit is a span of its own, after a plain space).
String _figure(WidgetTester tester, String key) {
  final t = tester.widget<Text>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Text)).at(1));
  return (t.data ?? t.textSpan!.toPlainText()).replaceAll(' UZS', '\u00A0UZS');
}

String _uzs(int v) => '${Money.format(v, withSymbol: false, c: const CurrencyConfig())}\u00A0UZS';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('tiles: the numbers of the rich platform; each opens its list already filtered', (tester) async {
    final (w, _) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w);
    final now = DateTime.now();

    for (final size in ['desktop', 'tablet', 'phone']) {
      app.size(uxSizes[size]!);
      await app.settle(4);

      // Head: what waits, and when the data was read.
      expect(find.textContaining('11 магазинов · 3 ждут подтверждения · 2 требуют оплаты · данные\u00A0на\u00A0'), findsOneWidget,
          reason: size);

      // Row 1: money first.
      expect(_figure(tester, 'platform-kpi-pending'), '3');
      expect(_figure(tester, 'platform-kpi-need-payment'), '2');
      expect(find.descendant(of: find.byKey(const ValueKey('platform-kpi-need-payment')), matching: find.text('льготный период: 1 · истекли: 1')),
          findsOneWidget);
      expect(_figure(tester, 'platform-kpi-ending'), '1');
      final snap = app.snap;
      final months = snap.incomeByMonth(now: now, months: 2);
      expect(months.last.amount('UZS'), greaterThan(0), reason: 'the rich platform was paid this month');
      expect(_figure(tester, 'platform-kpi-this-month'), _uzs(months.last.amount('UZS')));
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('platform-kpi-this-month')),
              matching: find.text('в прошлом месяце ${_uzs(months.first.amount('UZS'))}')),
          findsOneWidget);
      // ≈ per month: active 250 000 + ending 120 000 + grace 120 000 +
      // network 2 400 000 / 3 months (expired and trial do not count).
      expect(_figure(tester, 'platform-kpi-monthly'), _uzs(1290000));
      expect(snap.monthlyEstimate(now)['UZS'], 1290000);
      expect(find.descendant(of: find.byKey(const ValueKey('platform-kpi-monthly')), matching: find.text('4 магазина')),
          findsOneWidget);

      // Row 2: stores by status, accounts and super admins.
      expect(_figure(tester, 'platform-kpi-trial'), '1');
      // «Активные»: the stores of the tab it opens; the pilot beside them.
      expect(_figure(tester, 'platform-kpi-active'), '3');
      expect(find.descendant(of: find.byKey(const ValueKey('platform-kpi-active')), matching: find.text('ещё в пилоте: 1')),
          findsOneWidget);
      expect(_figure(tester, 'platform-stat-blocked-stores'), '1');
      expect(_figure(tester, 'platform-stat-profiles'), '5');
      expect(_figure(tester, 'platform-stat-blocked-profiles'), '1');
      expect(_figure(tester, 'platform-stat-admins'), '1');

      // Every tile opens its list, already on the right tab.
      final links = <String, void Function(PlatformNav n)>{
        'platform-kpi-pending': (n) {
          expect(n.section, PlatformSection.stores);
          expect(n.storesBucket, StoreBucket.pending);
        },
        'platform-kpi-need-payment': (n) {
          expect(n.section, PlatformSection.subscriptions);
          expect(n.subsTab, PlatformSubsTab.needPayment);
        },
        'platform-kpi-ending': (n) {
          expect(n.section, PlatformSection.subscriptions);
          expect(n.subsTab, PlatformSubsTab.endingSoon);
        },
        'platform-kpi-this-month': (n) {
          expect(n.section, PlatformSection.payments);
          expect(n.paymentsPeriod, PlatformPaymentsPeriod.thisMonth);
        },
        'platform-kpi-monthly': (n) => expect(n.section, PlatformSection.income),
        'platform-kpi-trial': (n) {
          expect(n.section, PlatformSection.stores);
          expect(n.storesBucket, StoreBucket.trial);
        },
        'platform-kpi-active': (n) {
          expect(n.section, PlatformSection.stores);
          expect(n.storesBucket, StoreBucket.active);
        },
        'platform-stat-blocked-stores': (n) {
          expect(n.section, PlatformSection.stores);
          expect(n.storesBucket, StoreBucket.blocked);
        },
        'platform-stat-profiles': (n) => expect(n.section, PlatformSection.users),
        'platform-stat-blocked-profiles': (n) => expect(n.section, PlatformSection.users),
        'platform-stat-admins': (n) => expect(n.section, PlatformSection.admins),
      };
      for (final e in links.entries) {
        // A list left on another tab before: the tile still picks its own.
        app.container.read(platformNavProvider.notifier)
          ..setPaymentsPeriod(PlatformPaymentsPeriod.all)
          ..setSubsTab(PlatformSubsTab.all)
          ..setStoresBucket(null);
        await app.tapKey(e.key, 8);
        e.value(app.nav);
        expect(find.byKey(const ValueKey('platform-overview')), findsNothing, reason: '${e.key} left «Обзор» ($size)');
        await app.overview();
      }
    }
    await app.dispose();
  });

  testWidgets("every tile's figure is what the list it opens shows (1440)", (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w);
    final stores = [...ids.values, w.marketId!, w.testStoreId!, w.blockedStoreId!];
    // How many of [keys] are on the page.
    int shown(Iterable<String> keys) => keys.where((k) => find.byKey(ValueKey(k)).evaluate().isNotEmpty).length;
    String stat(String key) {
      final card = tester.widget<DdStatCard>(find.byKey(ValueKey(key)));
      return [card.value, ?card.unit].join('\u00A0');
    }

    final opened = <String, String Function()>{
      'platform-kpi-pending': () => '${shown([for (final id in stores) 'platform-store-$id'])}',
      'platform-kpi-need-payment': () => '${shown([for (final id in stores) 'platform-subs-row-$id'])}',
      'platform-kpi-ending': () => '${shown([for (final id in stores) 'platform-subs-row-$id'])}',
      'platform-kpi-this-month': () => stat('platform-payments-kpi-amount'),
      'platform-kpi-monthly': () => stat('platform-income-kpi-estimate'),
      'platform-kpi-trial': () => '${shown([for (final id in stores) 'platform-store-$id'])}',
      'platform-kpi-active': () => '${shown([for (final id in stores) 'platform-store-$id'])}',
      'platform-stat-blocked-stores': () => '${shown([for (final id in stores) 'platform-store-$id'])}',
      'platform-stat-profiles': () => '${shown([for (final u in w.uids.values) 'platform-user-$u'])}',
      'platform-stat-blocked-profiles': () => '${[
            for (final u in w.uids.values)
              if (find.byKey(ValueKey('platform-user-$u')).evaluate().isNotEmpty &&
                  find
                      .descendant(of: find.byKey(ValueKey('platform-user-$u')), matching: find.byType(PlatformBlockedBadge))
                      .evaluate()
                      .isNotEmpty)
                u,
          ].length}',
      'platform-stat-admins': () => '${shown([for (final u in w.uids.values) 'platform-admin-$u'])}',
    };
    for (final e in opened.entries) {
      final figure = _figure(tester, e.key);
      await app.tapKey(e.key, 12);
      expect(find.byKey(const ValueKey('platform-overview')), findsNothing, reason: e.key);
      expect(e.value(), figure, reason: '${e.key}: the tile says $figure');
      await app.overview();
    }
    await app.dispose();
  });

  testWidgets('lists: waiting for confirmation, ending within 7 days, overdue; «Все» and rows open the right place',
      (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w);

    for (final size in ['desktop', 'tablet', 'phone']) {
      app.size(uxSizes[size]!);
      await app.settle(4);
      Finder row(String list, String id) => find.byKey(ValueKey('platform-overview-$list-$id'));

      // Waiting for confirmation: the oldest first, with «Подтвердить».
      final pending = [ids['pendingOld']!, w.marketId!, w.testStoreId!]
        ..sort((a, b) => app.snap.row(a)!.store.createdAt!.compareTo(app.snap.row(b)!.store.createdAt!));
      for (final id in pending) {
        expect(row('pending', id), findsOneWidget, reason: size);
        expect(find.byKey(ValueKey('platform-overview-confirm-$id')), findsOneWidget);
      }
      expect(tester.getTopLeft(row('pending', pending.first)).dy, lessThan(tester.getTopLeft(row('pending', pending[1])).dy));
      expect(tester.getTopLeft(row('pending', pending[1])).dy, lessThan(tester.getTopLeft(row('pending', pending.last)).dy));
      expect(row('pending', ids['active']!), findsNothing);

      // Ending within 7 days: only the paid store with 3 days left (the trial
      // has 9), with «Продлить» and «Записать оплату».
      expect(row('ending', ids['ending']!), findsOneWidget);
      expect(find.byKey(ValueKey('platform-overview-ending-extend-${ids['ending']}')), findsOneWidget);
      expect(find.byKey(ValueKey('platform-overview-ending-pay-${ids['ending']}')), findsOneWidget);
      for (final k in ['trial', 'active', 'network', 'grace', 'pilot']) {
        expect(row('ending', ids[k]!), findsNothing, reason: k);
      }
      expect(find.descendant(of: row('ending', ids['ending']!), matching: find.textContaining('3 дн.')),
          findsOneWidget);

      // Overdue: expired (25 days) above grace (4 days), each with its day.
      expect(row('need-payment', ids['expired']!), findsOneWidget);
      expect(row('need-payment', ids['grace']!), findsOneWidget);
      expect(tester.getTopLeft(row('need-payment', ids['expired']!)).dy,
          lessThan(tester.getTopLeft(row('need-payment', ids['grace']!)).dy));
      // Overdue as a count of whole days (not «день 0» on the first day).
      expect(find.descendant(of: row('need-payment', ids['grace']!), matching: find.textContaining('просрочено 4 дн.')),
          findsOneWidget);
      expect(find.descendant(of: row('need-payment', ids['expired']!), matching: find.textContaining(_uzs(250000))),
          findsOneWidget, reason: 'its last payment');
      expect(row('need-payment', ids['ending']!), findsNothing);

      // «Все →» opens the full list on its tab.
      await app.tapKey('platform-overview-pending-all');
      expect((app.nav.section, app.nav.storesBucket), (PlatformSection.stores, StoreBucket.pending));
      await app.overview();
      await app.tapKey('platform-overview-ending-all');
      expect((app.nav.section, app.nav.subsTab), (PlatformSection.subscriptions, PlatformSubsTab.endingSoon));
      await app.overview();
      await app.tapKey('platform-overview-need-payment-all');
      expect((app.nav.section, app.nav.subsTab), (PlatformSection.subscriptions, PlatformSubsTab.needPayment));
      await app.overview();
      await app.tapKey('platform-overview-income-all');
      expect(app.nav.section, PlatformSection.income);
      await app.overview();

      // A row opens the store (the menu stays: «Обзор» keeps its place).
      await app.tap(row('need-payment', ids['grace']!), 14);
      expect(find.byKey(const ValueKey('platform-store-detail')), findsOneWidget);
      expect(app.nav.section, PlatformSection.overview);
      await Navigator.of(tester.element(find.byKey(const ValueKey('platform-store-detail')))).maybePop();
      await app.settle(6);
      expect(find.byKey(const ValueKey('platform-overview')), findsOneWidget);
    }

    // Six months of income, this month last.
    final now = DateTime.now();
    expect(find.byKey(ValueKey('platform-overview-income-${now.year}-${now.month}')), findsOneWidget);
    await app.dispose();
  });

  testWidgets('actions from the lists: a payment writes once, «Продлить», «Подтвердить»; the lists follow',
      (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w);
    final grace = ids['grace']!;
    final before = w.emu.docIds('stores/$grace/payments').length;

    // «Записать оплату» on the overdue store: a slow cloud and a second tap
    // on «Сохранить» still write one payment.
    await app.tapKey('platform-overview-need-pay-$grace');
    expect(find.byKey(const ValueKey('platform-sub-payment-dialog')), findsOneWidget);
    expect(find.text('Магазин: Кафе «Чинар»'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('platform-sub-amount')), '120000');
    await app.tapKey('platform-pay-method-1', 2);
    w.emu.delay = const Duration(milliseconds: 300);
    await app.tapKey('platform-sub-payment-ok', 1);
    await tester.tap(find.byKey(const ValueKey('platform-sub-payment-ok')), warnIfMissed: false);
    await app.settle(30);
    w.emu.delay = null;
    expect(find.byKey(const ValueKey('platform-sub-payment-dialog')), findsNothing);
    expect(w.emu.docIds('stores/$grace/payments').length, before + 1);
    final paidUntil = DateTime.parse(w.emu.fields('stores/$grace/subscription/current')['paidUntil']! as String);
    expect(paidUntil.isAfter(DateTime.now()), isTrue, reason: 'one month from today');
    await app.settle(10);
    expect(find.byKey(ValueKey('platform-overview-need-payment-$grace')), findsNothing, reason: 'paid: off the list');
    expect(_figure(tester, 'platform-kpi-need-payment'), '1');

    // «Продлить» the store whose term ends in 3 days.
    final ending = ids['ending']!;
    final was = DateTime.parse(w.emu.fields('stores/$ending/subscription/current')['paidUntil']! as String);
    await app.tapKey('platform-overview-ending-extend-$ending');
    expect(find.byKey(const ValueKey('platform-sub-extend-dialog')), findsOneWidget);
    await app.tapKey('platform-sub-extend-ok', 16);
    final now = DateTime.parse(w.emu.fields('stores/$ending/subscription/current')['paidUntil']! as String);
    expect(now.difference(was).inDays, inInclusiveRange(28, 31));
    expect(find.byKey(ValueKey('platform-overview-ending-$ending')), findsNothing);
    expect(find.byKey(const ValueKey('platform-overview-ending-empty')), findsOneWidget);

    // «Подтвердить» a store that waits (its tills do not sell until then).
    final old = ids['pendingOld']!;
    expect(w.emu.exists('stores/$old/subscription/current'), isFalse);
    await app.tapKey('platform-overview-confirm-$old');
    expect(find.byKey(const ValueKey('platform-approve-dialog')), findsOneWidget);
    await app.tapKey('platform-approve-term-pilot');
    await app.tapKey('platform-approve-ok', 16);
    expect(w.emu.fields('stores/$old/subscription/current')['tariff'], 'pilot');
    expect(find.byKey(ValueKey('platform-overview-pending-$old')), findsNothing);
    expect(_figure(tester, 'platform-kpi-pending'), '2');
    await app.dispose();
  });

  testWidgets('empty lists; a failed first read; an offline refresh keeps the data', (tester) async {
    // The base platform: two stores wait, nothing ends or is overdue.
    final w = (await tester.runAsync(seedPlatform))!;
    var app = await _console(tester, w, size: uxSizes['phone']!);
    expect(find.byKey(const ValueKey('platform-overview-ending-empty')), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-overview-need-payment-empty')), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-overview-pending')), findsOneWidget);
    expect(_figure(tester, 'platform-kpi-this-month'), _uzs(0));
    await app.dispose();

    // The first read fails: the error with «Повторить», no tiles.
    var fail = true;
    final w2 = (await tester.runAsync(seedPlatform))!;
    app = await _console(tester, w2, extra: [
      platformSnapshotProvider.overrideWith((ref) async {
        final api = ref.watch(platformSessionProvider).api!;
        if (fail) throw SyncException(SyncErrorKind.network);
        return api.snapshot();
      }),
    ]);
    expect(find.byKey(const ValueKey('sync-error')), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-kpi-pending')), findsNothing);
    fail = false;
    await app.tap(find.descendant(of: find.byKey(const ValueKey('sync-error')), matching: find.text('Повторить')), 14);
    expect(find.byKey(const ValueKey('sync-error')), findsNothing);
    expect(_figure(tester, 'platform-kpi-pending'), '2');

    // Offline on «Обновить»: the data stays, with «Нет связи · данные на …».
    fail = true;
    await app.tapKey('platform-refresh', 14);
    expect(find.byKey(const ValueKey('platform-overview-offline')), findsOneWidget);
    expect(find.textContaining('Нет связи · данные на'), findsWidgets);
    expect(_figure(tester, 'platform-kpi-pending'), '2');
    await app.dispose();
  });

  testWidgets('uz: no overflow at 390 / 1024 / 1440', (tester) async {
    SharedPreferences.setMockInitialValues({'ui_locale': 'uz'});
    L.reset();
    addTearDown(L.reset);
    final (w, _) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w, extra: [uiLocaleProvider.overrideWith(() => UiLocaleNotifier('uz'))]);
    for (final size in ['desktop', 'tablet', 'phone']) {
      app.size(uxSizes[size]!);
      await app.settle(6);
      expect(find.text('Toʻlov kutilmoqda'), findsWidgets, reason: size);
      expect(find.textContaining('11 ta doʻkon'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('platform-overview-income')));
      await app.settle(2);
      expect(tester.takeException(), isNull, reason: size);
    }
    await app.dispose();
  });
}
