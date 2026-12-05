// «Оплаты» and «Поступления» of the platform console (SCR-ADM-18 / -21, gaps
// M2 / M3) over the lived-in platform of seedPlatformRich(): the period
// filters and totals, the method filter and the search, «Записать оплату»
// through the store picker (exactly one payment written), the deep link from
// the nav provider, the export rows, the income by month and the monthly
// estimate, the empty / failed / stale states, and an overflow pass at
// 390 / 1024 / 1440 in ru and uz. Everything runs against the in-memory
// Firestore emulator that mirrors the rules; no real server.
import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/platform/platform_flows.dart'
    show platformMethodKey, platformMoney, platformPaymentMethodLabel;
import 'package:dreampos/features/platform/platform_kit.dart';
import 'package:dreampos/features/platform/platform_money.dart';
import 'package:dreampos/features/platform/platform_shell.dart';
import 'package:dreampos/features/platform/platform_stores.dart' show PlatformStoreDetailPage;
import 'package:dreampos/features/platform/platform_widgets.dart' show PlatformTableHead;
import 'package:dreampos/features/settings/sync_widgets.dart' show syncPrefillProvider;
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';
import '../../support/firestore_emulator.dart';
import '../../support/platform_fixture.dart';

const _uzs = 'UZS';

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

  Future<void> signIn(String email) async {
    await tester.enterText(find.byKey(const ValueKey('sync-email')), email);
    await tester.enterText(find.byKey(const ValueKey('sync-password')), platformPassword);
    await tapKey('sync-sign-in', 14);
  }

  Future<void> size(Size s) async {
    tester.view.physicalSize = s;
    await settle(4);
  }

  /// Runs [body] outside the fake clock (emulator calls), pumping meanwhile.
  Future<T> run<T>(Future<T> Function() body) async => (await tester.runAsync(body)) as T;

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(fixture.db.close);
  }
}

/// The app at [size] with the console API on [emu] (or [api]), at /platform,
/// signed in as the owner.
Future<_App> _console(
  WidgetTester tester,
  FirestoreEmulator emu, {
  Size size = const Size(1440, 900),
  List<Override> extra = const [],
  PlatformApiFactory? api,
}) async {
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
  final c = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      databaseProvider.overrideWithValue(f.db),
      if (api == null)
        ...platformOverrides(emu)
      else ...[
        platformApiFactoryProvider.overrideWithValue(api),
        syncPrefillProvider.overrideWith((ref) async => (projectId: emuProject, apiKey: emuApiKey, email: null)),
      ],
      ...extra,
    ],
  );
  await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const DreamPosApp()));
  final app = _App(tester, c, f);
  await app.settle();
  c.read(routerProvider).go('/platform');
  await app.settle();
  await app.signIn(platformOwnerEmail);
  return app;
}

/// Exports land here instead of a file.
Override _saver(Map<String, List<int>> saved) =>
    platformFileSaverProvider.overrideWithValue((name, bytes) async {
      saved[name] = bytes;
      return name;
    });

List<List<String>> _csv(List<int> bytes) => [
      for (final line in utf8.decode(bytes).replaceFirst('\uFEFF', '').split('\r\n')) line.split(';'),
    ];

/// Rows of the payments list (`platform-payment-<id>`).
Finder get _paymentRows => find.byWidgetPredicate(
    (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('platform-payment-'));

Finder _in(String key, Finder f) => find.descendant(of: find.byKey(ValueKey(key)), matching: f);

/// Money is grouped with no-break spaces («2 650 000»), one before the
/// currency too: [s] is written with plain ones.
String _n(String s) => s
    .replaceAllMapped(RegExp(r'(\d) (?=\d{3})'), (m) => '${m[1]}\u00A0')
    .replaceAll(' UZS', '\u00A0UZS');

/// The figure of a KPI tile («5 690 000», the unit is a separate span).
String _amount(int v) => platformMoney(v, _uzs).split('\u00A0$_uzs').first;

Finder _text(String s) => find.textContaining(_n(s), findRichText: true);

/// The seeded payments of seedPlatformRich() (amount, date paid).
List<(int, DateTime)> _seeded(DateTime now) {
  DateTime ago(int m, int day) => DateTime(now.year, now.month - m, day, 12);
  return [
    for (var m = 7; m >= 0; m--) (250000, ago(m, 3)),
    (120000, ago(1, 20)),
    (120000, ago(1, 1)),
    (250000, ago(3, 10)),
    (2400000, ago(0, 1)),
    (800000, ago(4, 2)),
  ];
}

Future<PlatformSnapshot> _snapshot(FirestoreEmulator emu) async {
  final api = platformTestApi(emu);
  await api.signIn(email: platformOwnerEmail, password: platformPassword);
  return api.snapshot();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });
  tearDown(L.reset);

  group('money math', () {
    test('period ranges follow the local calendar', () {
      final now = DateTime(2026, 1, 15, 10);
      expect(platformPaymentsRange(PlatformPaymentsPeriod.thisMonth, now),
          (from: DateTime(2026, 1), to: DateTime(2026, 2)));
      expect(platformPaymentsRange(PlatformPaymentsPeriod.lastMonth, now),
          (from: DateTime(2025, 12), to: DateTime(2026, 1)));
      expect(platformPaymentsRange(PlatformPaymentsPeriod.days90, now), (from: DateTime(2025, 10, 18), to: null));
      expect(platformPaymentsRange(PlatformPaymentsPeriod.year, now), (from: DateTime(2026), to: null));
      expect(platformPaymentsRange(PlatformPaymentsPeriod.all, now), (from: null, to: null));
      expect(platformMoneyDeltaPercent(2650000, 490000), 441);
      expect(platformMoneyDeltaPercent(100, 0), isNull);
      expect(platformMoneyDeltaPercent(50, 100), -50);
    });

    late PlatformWorld world;
    late Map<String, String> ids;
    late PlatformSnapshot snap;
    setUpAll(() async {
      (world, ids) = await seedPlatformRich();
      snap = await _snapshot(world.emu);
    });

    test('period filters and totals of the rich world', () {
      final now = DateTime.now();
      PlatformPaymentTotals totals(PlatformPaymentsPeriod p) => PlatformPaymentTotals.of(platformPaymentsOf(snap, p, now));

      // Calendar months: stable whatever today is.
      final thisMonth = totals(PlatformPaymentsPeriod.thisMonth);
      expect((thisMonth.count, thisMonth.amount, thisMonth.stores), (2, 2650000, 2));
      expect(thisMonth.average, 1325000);
      expect(thisMonth.text, _n('2 650 000 UZS'));
      final lastMonth = totals(PlatformPaymentsPeriod.lastMonth);
      expect((lastMonth.count, lastMonth.amount, lastMonth.stores), (3, 490000, 3));
      final all = totals(PlatformPaymentsPeriod.all);
      expect((all.count, all.amount, all.stores), (13, 5690000, 5));

      // Open periods: counted from the seeded dates.
      final seeded = _seeded(now);
      int count(DateTime from) => seeded.where((p) => !p.$2.isBefore(from)).length;
      int sum(DateTime from) => seeded.where((p) => !p.$2.isBefore(from)).fold(0, (a, p) => a + p.$1);
      final d90 = DateTime(now.year, now.month, now.day - 89);
      expect((totals(PlatformPaymentsPeriod.days90).count, totals(PlatformPaymentsPeriod.days90).amount),
          (count(d90), sum(d90)));
      final jan1 = DateTime(now.year);
      expect((totals(PlatformPaymentsPeriod.year).count, totals(PlatformPaymentsPeriod.year).amount),
          (count(jan1), sum(jan1)));

      // Newest first.
      final list = platformPaymentsOf(snap, PlatformPaymentsPeriod.all, now);
      for (var i = 1; i < list.length; i++) {
        expect(list[i - 1].at!.isBefore(list[i].at!), isFalse);
      }
    });

    test('methods, the method filter and the search', () {
      final all = platformPaymentsOf(snap, PlatformPaymentsPeriod.all, DateTime.now());
      final methods = platformPaymentMethods(all);
      expect([for (final m in methods) (m.key, m.label, m.count)], [('перевод', 'Перевод', 9), ('наличные', 'Наличные', 4)]);

      final cash = platformFilterPayments(all, method: 'наличные');
      expect(cash, hasLength(4));
      expect(PlatformPaymentTotals.of(cash).amount, 1000000);
      expect(cash.every((p) => p.row.id == ids['active']), isTrue);

      expect(platformFilterPayments(all, query: 'korzinka'), hasLength(2));
      expect(platformFilterPayments(all, query: ids['ending']!.substring(0, 8).toUpperCase()), hasLength(1));
      expect(platformFilterPayments(all, query: 'baraka', method: 'перевод'), hasLength(4));

      // In another UI language the quick picks read in that language (the
      // seed wrote them from a ru console), still one chip per method.
      final en = platformPaymentMethods(all, l: L.of('en'));
      expect([for (final m in en) (m.key, m.label, m.count)], [('перевод', 'Bank transfer', 9), ('наличные', 'Cash', 4)]);
      expect(platformPaymentMethodLabel(L.of('uz'), 'Наличные'), L.of('uz').platformPayMethodCash);
      // A quick pick written from an uz or ky console is the same method.
      for (final lang in ['uz', 'ky', 'en']) {
        expect(platformMethodKey(L.of(lang).platformPayMethodCash), 'наличные', reason: lang);
        expect(platformMethodKey(L.of(lang).platformPayMethodTransfer), 'перевод', reason: lang);
      }
      // Anything else stays as it was written.
      expect(platformPaymentMethodLabel(L.of('en'), ' Payme '), 'Payme');
      expect(platformMethodKey('Payme'), 'payme');
    });

    test('income by month and the monthly estimate match the snapshot', () {
      final now = DateTime.now();
      final months = snap.incomeByMonth(now: now);
      expect(months.last.amount(_uzs), 2650000);
      expect(months[months.length - 2].amount(_uzs), 490000);

      // ≈ в месяц: active 250 000 + ending 120 000 + grace 120 000 + network 2 400 000 / 3.
      expect(snap.monthlyEstimate(now)[_uzs], 1290000);
      expect(snap.estimatedStores(now), 4);

      final tariffs = platformIncomeByTariff(snap, now);
      expect([for (final t in tariffs) (t.tariff, t.stores, t.monthly)],
          [(Tariff.network, 1, 800000), (Tariff.business, 1, 250000), (Tariff.start, 2, 240000)]);
      expect(tariffs.fold(0, (a, t) => a + t.monthly), snap.monthlyEstimate(now)[_uzs]);
      expect(tariffs.fold(0.0, (a, t) => a + t.share), closeTo(1, 1e-9));

      final stores = platformStoreEquivalents(snap, now);
      expect([for (final e in stores) e.row.id], [ids['network'], ids['active'], ids['grace'], ids['ending']]);
      expect(stores.first.payment.months, 3);
      expect(stores.fold(0, (a, e) => a + e.monthly), snap.monthlyEstimate(now)[_uzs]);
      // The expired store's payment does not count.
      expect(stores.any((e) => e.row.id == ids['expired']), isFalse);
    });

    test('export rows', () {
      final l = L.of('ru');
      final now = DateTime.now();
      final cash = platformFilterPayments(platformPaymentsOf(snap, PlatformPaymentsPeriod.all, now), method: 'наличные');
      final rows = platformPaymentsCsv(l, cash);
      expect(rows.first, [
        'Дата оплаты',
        'Магазин',
        'ID магазина',
        'Сумма',
        'Валюта',
        'Способ оплаты',
        'Продлено, мес.',
        'Комментарий',
        'Записано',
      ]);
      expect(rows, hasLength(5));
      expect(rows[1].sublist(1, 7), ['Супермаркет «Baraka»', ids['active'], 250000, 'UZS', 'Наличные', 1]);

      final income = platformIncomeCsv(l, snap.incomeByMonth(now: now));
      expect(income.first, ['Месяц', 'Сумма, UZS', 'Оплат']);
      expect(income, hasLength(13));
      expect(income.last, ['${now.year}-${now.month.toString().padLeft(2, '0')}', 2650000, 2]);
    });
  });

  testWidgets('«Оплаты» at 1440: tabs with counts, totals, method chips, search, export, a row opens the store',
      (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final saved = <String, List<int>>{};
    final app = await _console(tester, w.emu, extra: [_saver(saved)]);
    await app.tapKey('platform-tab-payments');
    expect(find.byKey(const ValueKey('platform-payments')), findsOneWidget);

    // «Этот месяц» by default: two payments.
    expect(_text('2 оплаты · 2 650 000 UZS за период · данные\u00A0на'), findsOneWidget);
    expect(_in('platform-payments-tab-0', find.text('2')), findsOneWidget);
    expect(_in('platform-payments-tab-1', find.text('3')), findsOneWidget);
    expect(_in('platform-payments-tab-4', find.text('13')), findsOneWidget);
    expect(_paymentRows, findsNWidgets(2));
    expect(_in('platform-payments-kpi-amount', _text('2 650 000')), findsOneWidget);
    expect(_in('platform-payments-kpi-stores', find.text('2')), findsOneWidget);
    expect(_in('platform-payments-kpi-average', _text('1 325 000')), findsOneWidget);
    expect(_in('platform-payments-total', _text('2 650 000 UZS')), findsOneWidget);
    // All seven columns on a wide page.
    expect(find.text('Комментарий'), findsOneWidget);
    expect(find.text('Записано'), findsOneWidget);

    // «Всё время»: 13 payments, the method chips of the period.
    await app.tapKey('platform-payments-tab-4');
    expect(app.container.read(platformNavProvider).paymentsPeriod, PlatformPaymentsPeriod.all);
    expect(_paymentRows, findsNWidgets(13));
    expect(_in('platform-payments-total', _text('5 690 000 UZS')), findsOneWidget);
    expect(_text('Наличные · 4'), findsOneWidget);
    expect(_text('Перевод · 9'), findsOneWidget);

    await app.tapKey('platform-payments-method-наличные');
    expect(_paymentRows, findsNWidgets(4));
    expect(_text('Найдено 4 из 13'), findsOneWidget);
    expect(_in('platform-payments-total', _text('1 000 000 UZS')), findsOneWidget);

    // «Экспорт»: what the table shows.
    await app.tapKey('platform-export');
    expect(saved.keys.single, startsWith('dreampos_payments_'));
    final csv = _csv(saved.values.single);
    expect(csv, hasLength(5));
    expect(csv.first.first, 'Дата оплаты');
    expect(csv.skip(1).map((r) => (r[1], r[2], r[3], r[5])).toSet(),
        {('Супермаркет «Baraka»', ids['active'], '250000', 'Наличные')});

    // Search by store, with every method.
    await app.tapKey('platform-payments-method-all');
    await tester.enterText(find.byKey(const ValueKey('platform-payments-search')), 'Korzinka');
    await app.settle(4);
    expect(_paymentRows, findsNWidgets(2));
    expect(_in('platform-payments-total', _text('3 200 000 UZS')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('platform-payments-search')), 'нет такого');
    await app.settle(4);
    expect(find.byKey(const ValueKey('platform-payments-nothing')), findsOneWidget);
    await app.tap(find.text('Сбросить'));
    expect(_paymentRows, findsNWidgets(13));

    // A row opens its store; back returns to the list.
    await app.tap(_paymentRows.first, 14);
    expect(find.byType(PlatformStoreDetailPage), findsOneWidget);
    await Navigator.of(tester.element(find.byType(PlatformStoreDetailPage))).maybePop();
    await app.settle();
    expect(_paymentRows, findsNWidgets(13));
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('deep link from the nav provider; «Записать оплату» via the store picker writes exactly one payment',
      (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w.emu, size: const Size(1024, 768));

    // «Обзор» (or any page) opens «Оплаты» on a period.
    app.container.read(platformNavProvider.notifier).openPayments(PlatformPaymentsPeriod.lastMonth);
    await app.settle();
    expect(find.byKey(const ValueKey('platform-payments')), findsOneWidget);
    expect(_paymentRows, findsNWidgets(3));
    expect(_text('3 оплаты · 490 000 UZS за период'), findsOneWidget);
    // 1024: the comment goes under the store, the months under the method.
    expect(find.text('Комментарий'), findsNothing);
    expect(find.text('Записано'), findsOneWidget);

    final before = await app.run(() => _snapshot(w.emu));
    await app.tapKey('platform-payments-record');
    expect(find.byKey(const ValueKey('platform-payments-pick-dialog')), findsOneWidget);
    // Confirmed and not blocked only.
    for (final k in ['active', 'ending', 'trial', 'grace', 'expired', 'pilot', 'network']) {
      expect(find.byKey(ValueKey('platform-payments-pick-${ids[k]}')), findsOneWidget, reason: k);
    }
    for (final id in [ids['pendingOld'], w.marketId, w.testStoreId, w.blockedStoreId]) {
      expect(find.byKey(ValueKey('platform-payments-pick-$id')), findsNothing);
    }
    await tester.enterText(find.byKey(const ValueKey('platform-payments-pick-search')), 'сардор');
    await app.settle(3);
    expect(find.byKey(ValueKey('platform-payments-pick-${ids['active']}')), findsNothing);
    await app.tapKey('platform-payments-pick-${ids['ending']}');
    expect(find.byKey(const ValueKey('platform-sub-payment-dialog')), findsOneWidget);
    expect(_text('Магазин «Сардор»'), findsWidgets);
    await tester.enterText(find.byKey(const ValueKey('platform-sub-amount')), '150000');
    await app.tapKey('platform-pay-method-1');
    await app.tapKey('platform-sub-payment-ok', 20);
    expect(find.byKey(const ValueKey('platform-sub-payment-dialog')), findsNothing);

    final after = await app.run(() => _snapshot(w.emu));
    expect(after.payments.length, before.payments.length + 1);
    expect(after.row(ids['ending']!)!.payments.length, before.row(ids['ending']!)!.payments.length + 1);
    final added = after.row(ids['ending']!)!.payments.first;
    expect((added.amount, added.method, added.months), (150000, 'Перевод', 1));

    // The snapshot was refreshed: «Этот месяц» now has three payments.
    await app.tapKey('platform-payments-tab-0');
    expect(_paymentRows, findsNWidgets(3));
    expect(find.byKey(ValueKey('platform-payment-${added.id}')), findsOneWidget);
    expect(_text('3 оплаты · 2 800 000 UZS за период'), findsOneWidget);

    // Cancel in the picker writes nothing.
    await app.tapKey('platform-payments-record');
    await app.tap(find.text('Отмена'));
    expect(find.byKey(const ValueKey('platform-payments-pick-dialog')), findsNothing);
    expect((await app.run(() => _snapshot(w.emu))).payments.length, after.payments.length);

    // A store waiting for confirmation is not in the picker: the picker says
    // where it is confirmed and opens «Магазины» on «Ожидают подтверждения».
    await app.tapKey('platform-payments-record');
    expect(_text('«Магазины» → магазин → «Подтвердить магазин»'), findsOneWidget);
    expect(_in('platform-payments-pick-pending', find.text('3 ждут подтверждения')), findsOneWidget);
    await app.tapKey('platform-payments-pick-pending');
    expect(find.byKey(const ValueKey('platform-payments-pick-dialog')), findsNothing);
    final nav = app.container.read(platformNavProvider);
    expect((nav.section, nav.storesBucket), (PlatformSection.stores, StoreBucket.pending));
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('empty period, first load failed, stale snapshot offline', (tester) async {
    final w = (await tester.runAsync(seedPlatform))!;
    // One old payment only (two years ago).
    await tester.runAsync(() async {
      final owner = platformTestApi(w.emu);
      await owner.signIn(email: platformOwnerEmail, password: platformPassword);
      await owner.changeSubscription(w.marketId!,
          action: 'create',
          summary: 'Подтверждён',
          change: (_) => StoreSubscription(tariff: Tariff.start, paidUntil: DateTime.now().add(const Duration(days: 5)).toUtc()),
          createOnly: true);
      final now = DateTime.now();
      await owner.changeSubscription(w.marketId!,
          action: 'payment',
          summary: 'Оплата',
          change: (c) => c,
          payment: PlatformPaymentDraft(amount: 99000, paidAt: DateTime(now.year - 2, now.month, 1, 12), method: 'Карта'));
    });
    var offline = false;
    final client = MockClient((req) async {
      if (offline) throw http.ClientException('offline');
      final copy = http.Request(req.method, req.url)
        ..headers.addAll(req.headers)
        ..bodyBytes = req.bodyBytes;
      return http.Response.fromStream(await w.emu.client.send(copy));
    });
    // The first read of the snapshot fails (lists refused).
    w.emu.failOps.add('list');
    final app = await _console(tester, w.emu,
        size: const Size(390, 844),
        api: (e) => PlatformApi(e, client: client, retryDelay: (_) => const Duration(milliseconds: 1)));
    await app.tapKey('platform-tab-payments');
    expect(find.byKey(const ValueKey('sync-error')), findsOneWidget);
    expect(_paymentRows, findsNothing);
    w.emu.failOps.clear();
    await app.tap(_in('sync-error', find.text('Повторить')), 14);
    expect(find.byKey(const ValueKey('sync-error')), findsNothing);

    // This month: nothing; «Показать всё время» shows the old payment.
    expect(find.byKey(const ValueKey('platform-payments-empty')), findsOneWidget);
    expect(find.text('За этот период оплат нет'), findsOneWidget);
    await app.tapKey('platform-payments-show-all');
    expect(_paymentRows, findsOneWidget);
    expect(_in('platform-payments-total', _text('99 000 UZS')), findsOneWidget);

    // A refresh while offline keeps the data and says from when.
    offline = true;
    await app.tapKey('platform-refresh', 14);
    expect(find.byKey(const ValueKey('platform-money-offline')), findsOneWidget);
    expect(_paymentRows, findsOneWidget);
    offline = false;
    await app.tap(_in('platform-money-offline', find.text('Повторить')), 14);
    expect(find.byKey(const ValueKey('platform-money-offline')), findsNothing);

    // «Поступления» of a platform without recent money.
    await app.tapKey('platform-tab-income');
    expect(find.byKey(const ValueKey('platform-income')), findsOneWidget);
    expect(find.text('За 12 месяцев оплат не было'), findsOneWidget);
    expect(find.text('Нет магазинов с оплаченным сроком'), findsNothing);
    expect(_in('platform-income-kpi-month', _text('в прошлом месяце оплат не было')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('«Поступления» at 1440: KPIs, chart and table, tariffs, stores, export', (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final saved = <String, List<int>>{};
    final app = await _console(tester, w.emu, extra: [_saver(saved)]);
    final snap = await app.run(() => _snapshot(w.emu));
    final now = DateTime.now();
    await app.tapKey('platform-tab-income');
    expect(find.byKey(const ValueKey('platform-income')), findsOneWidget);
    expect(_text('по записанным оплатам · не MRR: цены тарифов в программе не хранятся · данные\u00A0на'), findsOneWidget);
    expect(find.textContaining('MRR,'), findsNothing);

    final months = snap.incomeByMonth(now: now);
    expect(_in('platform-income-kpi-month', _text('2 650 000')), findsOneWidget);
    expect(_in('platform-income-kpi-month', find.text('+441\u00A0%')), findsOneWidget);
    final year = months.fold(0, (a, m) => a + m.amount(_uzs));
    expect(_in('platform-income-kpi-year', _text(_amount(year))), findsOneWidget);
    expect(_in('platform-income-kpi-estimate', _text(_amount(snap.monthlyEstimate(now)[_uzs]!))),
        findsOneWidget);
    expect(_in('platform-income-kpi-estimate', _text('по 4 магазинам с оплаченным сроком')), findsOneWidget);
    expect(_in('platform-income-kpi-paying', find.text('${snap.payingStores(now)}')), findsOneWidget);

    // The chart: 12 bars, the scale is the best month.
    for (var i = 0; i < 12; i++) {
      expect(find.byKey(ValueKey('platform-income-bar-$i')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('platform-income-chart-max')), findsOneWidget);
    expect(_in('platform-income-chart-max', _text('2 650 000 UZS')), findsOneWidget);
    // The table view has the same numbers.
    await app.tapKey('platform-income-view-table');
    expect(find.byKey(const ValueKey('platform-income-table')), findsOneWidget);
    for (final m in months) {
      final row = 'platform-income-month-${m.year}-${m.month}';
      expect(_in(row, _text(platformMoney(m.amount(_uzs), _uzs))), findsOneWidget, reason: row);
    }
    await app.tapKey('platform-income-view-chart');
    expect(find.byKey(const ValueKey('platform-income-table')), findsNothing);

    // «По тарифам»: network 800 000 of 1 290 000 = 62 %.
    expect(_in('platform-income-tariff-network', _text('800 000 UZS')), findsOneWidget);
    expect(_in('platform-income-tariff-network', find.text('62\u00A0%')), findsOneWidget);
    expect(_in('platform-income-tariff-start', _text('240 000 UZS')), findsOneWidget);

    // «Месячный эквивалент по магазинам»: the largest first, the total = the tile.
    final rows = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('platform-income-store-'));
    expect(rows, findsNWidgets(4));
    expect(find.byKey(ValueKey('platform-income-store-${ids['expired']}')), findsNothing);
    final y = [
      for (final k in ['network', 'active', 'grace', 'ending'])
        tester.getTopLeft(find.byKey(ValueKey('platform-income-store-${ids[k]}'))).dy,
    ];
    expect([...y]..sort(), y);
    expect(_in('platform-income-store-${ids['network']}', _text('800 000 UZS')), findsOneWidget);
    expect(_in('platform-income-stores-total', _text('1 290 000 UZS')), findsOneWidget);

    await app.tapKey('platform-export');
    expect(saved.keys.single, startsWith('dreampos_income_'));
    final csv = _csv(saved.values.single);
    expect(csv.first, ['Месяц', 'Сумма, UZS', 'Оплат']);
    expect(csv, hasLength(13));
    expect(csv.last, ['${now.year}-${now.month.toString().padLeft(2, '0')}', '2650000', '2']);

    await app.tapKey('platform-income-store-${ids['network']}', 14);
    expect(find.byType(PlatformStoreDetailPage), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  for (final lang in ['ru', 'uz']) {
    testWidgets('both pages at 390 / 800 / 1024 / 1440 in $lang: no overflow, the right layout', (tester) async {
      SharedPreferences.setMockInitialValues({'ui_locale': lang});
      L.reset();
      final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
      final app = await _console(tester, w.emu, size: const Size(390, 844));
      for (final size in const [Size(390, 844), Size(800, 1024), Size(1024, 768), Size(1440, 900)]) {
        await app.size(size);
        final phone = size.width < 600;
        await app.tapKey('platform-tab-payments');
        await app.tapKey('platform-payments-tab-4');
        expect(_paymentRows, findsNWidgets(13), reason: '$size');
        expect(find.byType(PlatformTableHead), phone ? findsNothing : findsOneWidget, reason: '$size');
        await tester.ensureVisible(find.byKey(const ValueKey('platform-payments-total')));
        await app.settle(2);
        expect(tester.takeException(), isNull, reason: 'payments $size');

        await app.tapKey('platform-payments-record');
        expect(find.byKey(ValueKey('platform-payments-pick-${ids['network']}')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'picker $size');
        await app.tap(find.byType(TextButton).last);

        await app.tapKey('platform-tab-income');
        expect(find.byKey(const ValueKey('platform-income-chart')), findsOneWidget);
        await tester.ensureVisible(find.byKey(const ValueKey('platform-income-stores-total')));
        await app.settle(2);
        expect(tester.takeException(), isNull, reason: 'income $size');
        await tester.ensureVisible(find.byKey(const ValueKey('platform-income-chart')));
        await app.tapKey('platform-income-view-table');
        expect(find.byKey(const ValueKey('platform-income-table')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'income table $size');
        await app.tapKey('platform-income-view-chart');
      }
      await app.dispose();
    });
  }
}
