// «Магазины» of the platform console (SCR-ADM-03) against the in-memory
// Firestore emulator that mirrors firebase/firestore.rules, over the rich
// platform world (every status, payments, registers): tab counts and their
// tones, the deep link from the console navigation, search by name / ID /
// owner e-mail, the health filter, the sort, «Экспорт» (the CSV of the tab,
// search and filter), the row menu (open, confirm, payment, extend, copy
// ID) and «Подтвердить» in the row, pages of 50, errors and the empty
// platform; columns at 1024 / 1440 / 1920, cards at 390, and a pass in uz.
import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/platform/platform_flows.dart' show platformMoney;
import 'package:dreampos/features/platform/platform_kit.dart';
import 'package:dreampos/features/platform/platform_shell.dart';
import 'package:dreampos/features/platform/platform_widgets.dart';
import 'package:dreampos/core/design/design.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design/support/load_dd_fonts.dart';
import '../../helpers.dart';
import '../../support/platform_fixture.dart';
import '../../ux/harness.dart' show loadUxFonts;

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

  Future<void> search(String text) async {
    await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('platform-stores-search')), matching: find.byType(TextField)), text);
    await settle(5);
  }

  /// Picks [item] in the menu of the filter-bar chip [chip].
  Future<void> pick(String chip, String item) async {
    await tapKey(chip, 4);
    await tapKey(item, 6);
  }

  Future<void> cancelDialog() async {
    await tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Отмена')));
  }

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(fixture.db.close);
  }
}

/// Opens /platform, signs in as the platform owner and opens «Магазины».
Future<_App> _registry(WidgetTester tester, PlatformWorld w,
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
  await app.tapKey('sync-sign-in', 14);
  await app.tapKey('platform-tab-stores', 16);
  expect(find.byKey(const ValueKey('platform-stores')), findsOneWidget);
  return app;
}

/// The clipboard of the test (Clipboard.setData lands here).
String? _clipboard;

void _mockClipboard(WidgetTester tester) {
  _clipboard = null;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') _clipboard = (call.arguments as Map)['text'] as String?;
    if (call.method == 'Clipboard.getData') return {'text': _clipboard};
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
}

Finder _row(String id) => find.byKey(ValueKey('platform-store-$id'));

/// The counter of status tab [i] (0 = «Все»).
String _tabCount(WidgetTester tester, int i) => tester
    .widget<Text>(find.descendant(of: find.byKey(ValueKey('platform-stores-tab-$i')), matching: find.byType(Text)).at(1))
    .data!;

double _y(WidgetTester tester, String id) => tester.getTopLeft(_row(id)).dy;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('tabs: counts and tones from the platform, a tab shows its stores, the console navigation opens a tab',
      (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _registry(tester, w);
    final all = [...ids.values, w.marketId!, w.testStoreId!, w.blockedStoreId!];

    // Все 11 · Ожидают подтверждения 3 · Пробный 1 · Активные 3 · Пилот 1 ·
    // Льготный 1 · Истекли 1 · Заблокированы 1.
    expect([for (var i = 0; i < 8; i++) _tabCount(tester, i)], ['11', '3', '1', '3', '1', '1', '1', '1']);
    final tabs = tester
        .widget<PlatformStatusTabs<StoreBucket?>>(find.byWidgetPredicate((w) => w is PlatformStatusTabs<StoreBucket?>))
        .tabs;
    expect({for (final t in tabs) t.value: t.tone}, {
      null: null,
      StoreBucket.pending: DdTone.warning,
      StoreBucket.trial: null,
      StoreBucket.active: null,
      StoreBucket.pilot: null,
      StoreBucket.grace: DdTone.warning,
      StoreBucket.expired: DdTone.danger,
      StoreBucket.blocked: DdTone.danger,
    });
    expect(find.textContaining('11 магазинов · 3 ждут подтверждения · данные\u00A0на\u00A0'), findsOneWidget);
    expect(find.text('Найдено 11 из 11'), findsOneWidget);
    for (final id in all) {
      expect(_row(id), findsOneWidget);
    }

    // «Ожидают подтверждения».
    await app.tapKey('platform-stores-tab-1');
    expect(app.container.read(platformNavProvider).storesBucket, StoreBucket.pending);
    final pending = {w.marketId!, w.testStoreId!, ids['pendingOld']!};
    for (final id in all) {
      expect(_row(id), pending.contains(id) ? findsOneWidget : findsNothing, reason: id);
    }
    expect(find.text('Найдено 3 из 3'), findsOneWidget);
    expect(find.descendant(of: find.byKey(ValueKey('platform-store-sub-${w.marketId}')), matching: find.text('Ждёт подтверждения')),
        findsOneWidget);

    // A tile of «Обзор» opens «Магазины» on a tab (here: «Льготный период»).
    app.container.read(platformNavProvider.notifier).openStores(StoreBucket.grace);
    await app.settle();
    for (final id in all) {
      expect(_row(id), id == ids['grace'] ? findsOneWidget : findsNothing, reason: id);
    }
    expect(find.textContaining('Старт · 4 дн. долга'), findsOneWidget);

    // An empty tab says so.
    await tester.runAsync(() async {
      final owner = platformTestApi(w.emu);
      await owner.signIn(email: platformOwnerEmail, password: platformPassword);
      await owner.setStoreBlocked(w.blockedStoreId!, blocked: false, reason: 'Оплатили');
    });
    await app.tapKey('platform-refresh', 14);
    await app.tapKey('platform-stores-tab-7');
    expect(_tabCount(tester, 7), '0');
    expect(find.text('В этой вкладке магазинов нет'), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-stores-reset')), findsNothing);
    await app.dispose();
  });

  testWidgets('filter bar: search by name, ID and owner e-mail; health filter; sort', (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _registry(tester, w);
    final snap = app.container.read(platformSnapshotProvider).value!;
    final now = DateTime.now();
    final all = [for (final r in snap.rows) r.id];

    // Owner e-mail: the four stores of aziza@ (a member elsewhere is not the owner).
    await app.search('AZIZA@');
    final aziza = {w.testStoreId!, ids['ending']!, ids['grace']!, ids['pilot']!};
    for (final id in all) {
      expect(_row(id), aziza.contains(id) ? findsOneWidget : findsNothing, reason: id);
    }
    expect(find.text('Найдено 4 из 11'), findsOneWidget);
    // Name and ID.
    await app.search('чинар');
    expect(_row(ids['grace']!), findsOneWidget);
    expect(find.text('Найдено 1 из 11'), findsOneWidget);
    await app.search(ids['network']!.substring(0, 13));
    expect(_row(ids['network']!), findsOneWidget);
    // Nothing: «Сбросить» clears the search.
    await app.search('нет такого');
    expect(find.text('Ничего не найдено'), findsOneWidget);
    await app.tapKey('platform-stores-reset');
    expect(find.text('Найдено 11 из 11'), findsOneWidget);

    // Health: problem, then problem or attention.
    final bad = {for (final r in snap.rows) if (r.healthAt(now).level == StoreHealthLevel.bad) r.id};
    final notOk = {for (final r in snap.rows) if (r.healthAt(now).level != StoreHealthLevel.ok) r.id};
    expect(bad, containsAll([w.blockedStoreId, ids['expired'], ids['pendingOld'], ids['network']]));
    expect(notOk.containsAll({...bad, ids['grace'], ids['ending'], w.testStoreId}), isTrue);
    expect(notOk, isNot(contains(ids['active'])));
    await app.pick('platform-stores-health', 'platform-stores-health-bad');
    for (final id in all) {
      expect(_row(id), bad.contains(id) ? findsOneWidget : findsNothing, reason: id);
    }
    expect(find.text('Здоровье: проблема'), findsOneWidget);
    await app.pick('platform-stores-health', 'platform-stores-health-attention');
    for (final id in all) {
      expect(_row(id), notOk.contains(id) ? findsOneWidget : findsNothing, reason: id);
    }
    await app.pick('platform-stores-health', 'platform-stores-health-all');
    expect(find.text('Найдено 11 из 11'), findsOneWidget);

    // Sort: days left (overdue first, no term last).
    await app.pick('platform-stores-sort', 'platform-stores-sort-daysLeft');
    final byDays = ['expired', 'grace', 'ending', 'trial', 'active', 'network'];
    for (var i = 1; i < byDays.length; i++) {
      expect(_y(tester, ids[byDays[i - 1]]!), lessThan(_y(tester, ids[byDays[i]]!)), reason: byDays[i]);
    }
    expect(_y(tester, ids['network']!), lessThan(_y(tester, ids['pilot']!)));
    // Newest first (the emulator stamps creation with its own fixed clock,
    // so check the order itself).
    await app.pick('platform-stores-sort', 'platform-stores-sort-created');
    final shown = [...all]..sort((a, b) => _y(tester, a).compareTo(_y(tester, b)));
    final created = {for (final r in snap.rows) r.id: r.store.createdAt!};
    for (var i = 1; i < shown.length; i++) {
      expect(created[shown[i - 1]]!.isBefore(created[shown[i]]!), isFalse, reason: shown[i]);
    }
    // Last upload: the freshest first, stores without registers last.
    await app.pick('platform-stores-sort', 'platform-stores-sort-upload');
    final byUpload = ['pilot', 'active', 'trial', 'network', 'ending', 'grace', 'expired'];
    for (var i = 1; i < byUpload.length; i++) {
      expect(_y(tester, ids[byUpload[i - 1]]!), lessThan(_y(tester, ids[byUpload[i]]!)), reason: byUpload[i]);
    }
    expect(_y(tester, ids['expired']!), lessThan(_y(tester, w.testStoreId!)));
    // By name again: the snapshot's order.
    await app.pick('platform-stores-sort', 'platform-stores-sort-name');
    final names = [for (final r in snap.rows) r.id];
    for (var i = 1; i < names.length; i++) {
      expect(_y(tester, names[i - 1]), lessThan(_y(tester, names[i])));
    }
    await app.dispose();
  });

  testWidgets('«Экспорт»: the CSV of the tab, the search and the filter', (tester) async {
    _mockClipboard(tester);
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final saved = <(String, List<int>)>[];
    final app = await _registry(tester, w, extra: [
      platformFileSaverProvider.overrideWithValue((name, bytes) async {
        saved.add((name, bytes));
        return 'exports/$name';
      }),
    ]);
    List<String> lines() {
      final bytes = saved.last.$2;
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF], reason: 'Excel needs the BOM');
      return utf8.decode(bytes.skip(3).toList()).split('\r\n');
    }

    await app.tapKey('platform-stores-tab-1');
    await app.tapKey('platform-export', 6);
    expect(saved, hasLength(1));
    expect(saved.last.$1, matches(RegExp(r'^dreampos_stores_\d{8}_\d{4}\.csv$')));
    var csv = lines();
    expect(csv.first,
        'Магазин;ID магазина;Тип магазина;E-mail владельца;Статус;Тариф;Оплачено до;Пробный период до;Осталось дней;'
        'Последняя оплата, дата;Последняя оплата, сумма;Валюта;Касс зарегистрировано;Активных касс за 30 дн.;'
        'Лимит касс;Последняя выгрузка;Здоровье;Причины;Создан');
    expect(csv, hasLength(4));
    final market = csv.singleWhere((l) => l.contains(w.marketId!)).split(';');
    expect(market[0], 'Магазин «Ташкент Маркет»');
    expect(market[3], platformClientEmail);
    expect(market[4], 'Ждёт подтверждения');
    expect(market[5], '', reason: 'no tariff yet');
    expect(market[12], '2', reason: 'nextCode');
    expect(market[13], '2', reason: 'both registers seen within 30 days');
    expect(market[15], isNotEmpty, reason: 'last upload');
    expect(find.textContaining('Выгружено строк: 3'), findsOneWidget);

    // «Все» with a search by owner: the network (paid 3 months in one go,
    // 4 registers against an overridden limit of 2, owner blocked).
    await app.tapKey('platform-stores-tab-0');
    await app.search('guest@');
    await app.tapKey('platform-export', 6);
    csv = lines();
    expect(csv, hasLength(3), reason: 'header, the network and the blocked store');
    final network = csv.singleWhere((l) => l.contains(ids['network']!)).split(';');
    expect(network[4], 'Активна');
    expect(network[5], 'Сеть');
    expect(network[6], isNotEmpty);
    expect(network[9], isNotEmpty);
    expect(network[10], '2400000');
    expect(network[11], 'UZS');
    expect(network[12], '4');
    expect(network[13], '4');
    expect(network[14], '2');
    expect(network[16], 'Проблема');
    expect(network[17], contains('аккаунт владельца заблокирован'));
    expect(network[17], contains('касс больше, чем в тарифе'));

    // The health filter narrows the export too.
    final snap = app.container.read(platformSnapshotProvider).value!;
    final now = DateTime.now();
    final bad = {for (final r in snap.rows) if (r.healthAt(now).level == StoreHealthLevel.bad) r.id};
    await app.search('');
    await app.pick('platform-stores-health', 'platform-stores-health-bad');
    await app.tapKey('platform-export', 6);
    csv = lines();
    expect(csv, hasLength(1 + bad.length));
    expect({for (final l in csv.skip(1)) l.split(';')[1]}, bad);
    await app.dispose();
  });

  testWidgets('row menu: open, payment, extend, copy ID; confirm from the menu and from the row', (tester) async {
    _mockClipboard(tester);
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _registry(tester, w);
    final active = ids['active']!;

    // A paying store: Открыть · Записать оплату · Продлить · Скопировать ID.
    await app.tapKey('platform-store-menu-$active', 4);
    for (final a in ['open', 'payment', 'extend', 'copy']) {
      expect(find.byKey(ValueKey('platform-store-action-$a')), findsOneWidget, reason: a);
    }
    expect(find.byKey(const ValueKey('platform-store-action-confirm')), findsNothing);
    await app.tapKey('platform-store-action-payment');
    expect(find.byKey(const ValueKey('platform-sub-payment-dialog')), findsOneWidget);
    expect(find.text('Магазин: Супермаркет «Baraka»'), findsOneWidget);
    await app.cancelDialog();
    await app.tapKey('platform-store-menu-$active', 4);
    await app.tapKey('platform-store-action-extend');
    expect(find.byKey(const ValueKey('platform-sub-extend-dialog')), findsOneWidget);
    await app.cancelDialog();
    await app.tapKey('platform-store-menu-$active', 4);
    await app.tapKey('platform-store-action-copy', 4);
    expect(_clipboard, active);
    expect(find.text('ID скопирован: $active'), findsOneWidget);
    await app.tapKey('platform-store-menu-$active', 4);
    await app.tapKey('platform-store-action-open', 14);
    expect(find.byKey(const ValueKey('platform-store-detail')), findsOneWidget);
    await app.tap(find.byType(BackButton).last);

    // A blocked store: no money actions, nothing to confirm.
    await app.tapKey('platform-store-menu-${w.blockedStoreId}', 4);
    for (final a in ['payment', 'extend', 'confirm']) {
      expect(find.byKey(ValueKey('platform-store-action-$a')), findsNothing, reason: a);
    }
    await app.tapKey('platform-store-action-open', 14);
    expect(find.byKey(const ValueKey('platform-blocked-banner')), findsOneWidget);
    await app.tap(find.byType(BackButton).last);

    // Waiting for 6 days: «Подтвердить магазин» from the menu (pilot).
    final old = ids['pendingOld']!;
    await app.tapKey('platform-store-menu-$old', 4);
    expect(find.byKey(const ValueKey('platform-store-action-payment')), findsNothing);
    await app.tapKey('platform-store-action-confirm');
    expect(find.byKey(const ValueKey('platform-approve-dialog')), findsOneWidget);
    await app.tapKey('platform-approve-term-pilot');
    await app.tapKey('platform-approve-ok', 16);
    expect(w.emu.fields('stores/$old/subscription/current')['tariff'], 'pilot');
    expect(find.text('Магазин подтверждён: кассы начнут продавать в течение нескольких минут'), findsOneWidget);
    expect(_tabCount(tester, 1), '2');
    expect(find.descendant(of: find.byKey(ValueKey('platform-store-sub-$old')), matching: find.text('Пилот')), findsOneWidget);
    expect(find.byKey(ValueKey('platform-store-confirm-$old')), findsNothing);

    // «Подтвердить» right in the row: a trial (the default term).
    expect(find.byKey(ValueKey('platform-store-confirm-${w.marketId}')), findsOneWidget);
    await app.tapKey('platform-store-confirm-${w.marketId}');
    expect(find.byKey(const ValueKey('platform-approve-dialog')), findsOneWidget);
    await app.tapKey('platform-approve-ok', 16);
    expect(w.emu.fields('stores/${w.marketId}/subscription/current')['trialUntil'], isNotNull);
    expect(_tabCount(tester, 1), '1');
    expect(_tabCount(tester, 2), '2');
    expect(find.descendant(of: find.byKey(ValueKey('platform-store-sub-${w.marketId}')), matching: find.text('Пробный период')),
        findsOneWidget);
    await app.dispose();
  });

  testWidgets('pages of 50 on the client: «1–50 из 61», Вперёд / Назад', (tester) async {
    final w = (await tester.runAsync(seedPlatform))!;
    final owner = w.uid(platformClientEmail);
    for (var i = 1; i <= 58; i++) {
      final n = i.toString().padLeft(2, '0');
      w.emu.patch('stores/bulk-$n', {
        'name': 'Точка $n',
        'environment': 'production',
        'createdBy': owner,
        'createdAt': DateTime.now().subtract(Duration(days: i)).toUtc().toIso8601String(),
      });
    }
    final app = await _registry(tester, w);
    expect(find.byType(PlatformTableRow), findsNWidgets(50));
    expect(find.text('1–50 из 61'), findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(find.byKey(const ValueKey('platform-stores-prev'))).onPressed, isNull);
    await app.tapKey('platform-stores-next');
    expect(find.text('51–61 из 61'), findsOneWidget);
    expect(find.byType(PlatformTableRow), findsNWidgets(11));
    expect(tester.widget<ButtonStyleButton>(find.byKey(const ValueKey('platform-stores-next'))).onPressed, isNull);
    await app.tapKey('platform-stores-prev');
    expect(find.text('1–50 из 61'), findsOneWidget);
    // A search with fewer rows has no pages.
    await app.search('Точка 1');
    expect(find.byKey(const ValueKey('platform-stores-range')), findsNothing);
    expect(find.text('Найдено 10 из 61'), findsOneWidget);
    await app.dispose();
  });

  testWidgets('errors: a failed first read offers «Повторить»; a failed refresh keeps the rows; no stores yet',
      (tester) async {
    final w = (await tester.runAsync(seedPlatform))!;
    w.emu.failOps.add('list');
    final app = await _registry(tester, w);
    expect(find.byKey(const ValueKey('sync-error')), findsOneWidget);
    expect(_row(w.marketId!), findsNothing);
    w.emu.failOps.clear();
    await app.tap(find.text('Повторить'), 16);
    expect(_row(w.marketId!), findsOneWidget);

    w.emu.failOps.add('list');
    await app.tapKey('platform-refresh', 16);
    expect(find.byKey(const ValueKey('platform-stores-stale')), findsOneWidget);
    expect(_row(w.marketId!), findsOneWidget, reason: 'the last read stays on screen');
    w.emu.failOps.clear();
    await app.tap(find.descendant(of: find.byKey(const ValueKey('platform-stores-stale')), matching: find.text('Повторить')), 16);
    expect(find.byKey(const ValueKey('platform-stores-stale')), findsNothing);
    await app.dispose();

    final empty = (await tester.runAsync(() => seedPlatform(stores: false)))!;
    final app2 = await _registry(tester, empty);
    expect(find.byKey(const ValueKey('platform-stores-empty')), findsOneWidget);
    expect(find.textContaining('0 магазинов · данные\u00A0на\u00A0'), findsOneWidget);
    await app2.dispose();
  });

  testWidgets('widths: the columns follow the room; a phone gets cards with the menu and «Подтвердить»',
      (tester) async {
    // The real faces: whether a name fits is a question of its glyphs.
    await tester.runAsync(loadUxFonts);
    await tester.runAsync(loadDdFonts);
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    Finder head(String label) => find.descendant(of: find.byType(PlatformTableHead), matching: find.text(label));

    // 1920: every column.
    var app = await _registry(tester, w, size: const Size(1920, 1080));
    for (final h in ['Магазин', 'Владелец', 'Статус и тариф', 'Оплачено до', 'Последняя оплата', 'Кассы',
      'Последняя выгрузка', 'Здоровье', 'Создан']) {
      expect(head(h), findsOneWidget, reason: h);
    }
    expect(find.text('4/2*'), findsOneWidget, reason: 'the network: 4 active registers, limit 2 changed');
    expect(find.text(platformClient2Email), findsWidgets);
    expect(find.text('Не подтверждён'), findsNothing, reason: 'the stranger is blocked: «Заблокирован» wins');
    expect(find.text(platformMoney(2400000, 'UZS')), findsOneWidget);
    await app.dispose();

    // 1440 with the sidebar: no «Создан».
    app = await _registry(tester, w, size: const Size(1440, 900));
    expect(head('Владелец'), findsOneWidget);
    expect(head('Последняя оплата'), findsOneWidget);
    expect(head('Создан'), findsNothing);
    await app.dispose();

    // 1280: the owner stays, the last payment goes.
    app = await _registry(tester, w, size: const Size(1280, 800));
    expect(head('Владелец'), findsOneWidget);
    expect(head('Последняя оплата'), findsNothing);
    expect(head('Создан'), findsNothing);
    await app.dispose();

    // 1024 with the sidebar: the narrow table. The health dot sits before
    // the name (no column of its own), so the name keeps its room: no
    // store name is cut (they were cut to ~120 px: «Магазин «Ташк…»).
    app = await _registry(tester, w, size: const Size(1024, 768));
    expect(find.byType(PlatformTableRow), findsNWidgets(11));
    expect(head('Владелец'), findsNothing);
    expect(head('Последняя оплата'), findsNothing);
    expect(head('Выгрузка'), findsOneWidget);
    expect(head('Здоровье'), findsNothing);
    for (final id in ids.values) {
      final row = find.byKey(ValueKey('platform-store-$id'));
      if (row.evaluate().isEmpty) continue;
      expect(find.descendant(of: row, matching: find.byKey(ValueKey('platform-store-health-$id'))), findsOneWidget);
      final name = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.byKey(ValueKey('platform-store-name-$id')), matching: find.byType(RichText)));
      expect(name.didExceedMaxLines, isFalse, reason: 'the name of $id is whole');
    }
    await app.dispose();

    // A phone: cards; the menu and «Подтвердить» work there too.
    app = await _registry(tester, w, size: const Size(390, 844));
    expect(find.byType(PlatformTableRow), findsNothing);
    expect(find.byType(PlatformRowCard), findsNWidgets(11));
    await app.tapKey('platform-stores-tab-1');
    expect(find.byType(PlatformRowCard), findsNWidgets(3));
    await app.tapKey('platform-store-confirm-${ids['pendingOld']}');
    expect(find.byKey(const ValueKey('platform-approve-dialog')), findsOneWidget);
    await app.cancelDialog();
    await app.tapKey('platform-stores-tab-3');
    await app.tapKey('platform-store-menu-${ids['active']}', 4);
    await app.tapKey('platform-store-action-payment');
    expect(find.byKey(const ValueKey('platform-sub-payment-dialog')), findsOneWidget);
    await app.cancelDialog();
    await app.tapKey('platform-store-${ids['active']}', 14);
    expect(find.byKey(const ValueKey('platform-store-detail')), findsOneWidget);
    await app.dispose();
  });

  testWidgets('uz: no overflow at 390 / 1024 / 1440 (tabs, filters, rows, menus)', (tester) async {
    SharedPreferences.setMockInitialValues({'ui_locale': 'uz'});
    L.reset();
    addTearDown(L.reset);
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    for (final size in const [Size(390, 844), Size(1024, 768), Size(1440, 900)]) {
      final app = await _registry(tester, w, size: size);
      expect(find.text('Holat va tarif').evaluate().isNotEmpty || size.width < 600, isTrue);
      await app.pick('platform-stores-health', 'platform-stores-health-attention');
      await app.pick('platform-stores-sort', 'platform-stores-sort-daysLeft');
      await app.tapKey('platform-stores-tab-1');
      await app.tapKey('platform-store-menu-${ids['pendingOld']}', 4);
      expect(find.byKey(const ValueKey('platform-store-action-confirm')), findsOneWidget);
      await tester.tapAt(const Offset(4, 4));
      await app.settle(4);
      expect(tester.takeException(), isNull);
      await app.dispose();
    }
  });
}
