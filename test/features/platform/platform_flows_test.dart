// The console's money flows (platform_flows.dart) against the in-memory
// Firestore emulator that mirrors the rules, over the lived-in platform of
// seedPlatformRich:
//  * a lost answer (the commit lands, its answer does not): the dialog
//    locks what was sent, «Отправить ещё раз» writes exactly one payment /
//    one extension; «Отмена» refreshes the lists and says to check the
//    store's journal, and the dialog reopened starts from the term written;
//  * a stale list: the dialog reads the store's subscription, and its
//    preview, the history entry and the written term agree;
//  * «Подтвердить»: a progress dialog while it writes, a double tap opens one
//    dialog, the console is refreshed even when the page was left meanwhile;
//  * a store-page write the page was left during still refreshes the lists;
//  * the snapshot lives as long as the console (a phone's drawer and the
//    pages that do not show it never read it again).
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/format.dart' show formatDate;
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/platform/platform_flows.dart' show platformExtended;
import 'package:dreampos/features/platform/platform_shell.dart';
import 'package:dreampos/features/platform/platform_widgets.dart' show PlatformLoadingRows;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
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

  PlatformSnapshot get snap => container.read(platformSnapshotProvider).value!;

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(fixture.db.close);
  }
}

/// Opens /platform and signs in as the platform owner («Обзор»).
Future<_App> _console(WidgetTester tester, PlatformWorld w, {Size size = const Size(1440, 900)}) async {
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
  await app.tapKey('sync-sign-in', 16);
  expect(find.byKey(const ValueKey('platform-overview')), findsOneWidget);
  return app;
}

DateTime _paidUntil(PlatformWorld w, String id) =>
    DateTime.parse(w.emu.fields('stores/$id/subscription/current')['paidUntil']! as String);

int _rev(PlatformWorld w, String id) => w.emu.fields('stores/$id/subscription/current')['rev']! as int;

/// The text field of [key] (its EditableText).
EditableText _field(WidgetTester tester, String key) =>
    tester.widget<EditableText>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText)));

Finder _preview(String text) =>
    find.descendant(of: find.byKey(const ValueKey('platform-op-preview')), matching: find.text(text));

String _until(DateTime d) => 'Оплачено до станет ${formatDate(d.toLocal())}';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('a lost answer: the payment dialog locks what was sent; «Отправить ещё раз» writes it once',
      (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w);
    final grace = ids['grace']!;
    final payments = w.emu.docIds('stores/$grace/payments').length;
    final log = w.emu.docIds('stores/$grace/subscriptionLog').length;
    final rev = _rev(w, grace);

    await app.tapKey('platform-overview-need-pay-$grace');
    await tester.enterText(find.byKey(const ValueKey('platform-sub-amount')), '135000');
    await app.tapKey('platform-pay-method-1', 2);
    // The commit lands, its answer is lost.
    w.emu.loseNextCommitAnswer = true;
    await app.tapKey('platform-sub-payment-ok', 16);
    expect(find.byKey(const ValueKey('platform-sub-payment-dialog')), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-op-error')), findsOneWidget);
    expect(find.text('Отправить ещё раз'), findsOneWidget);
    expect(w.emu.docIds('stores/$grace/payments'), hasLength(payments + 1), reason: 'it did land');
    final written = _paidUntil(w, grace);

    // What was sent is locked: an edit cannot ride on the same operation.
    expect(_field(tester, 'platform-sub-amount').readOnly, isTrue);
    expect(_field(tester, 'platform-sub-method').readOnly, isTrue);
    expect(_field(tester, 'platform-sub-comment').readOnly, isTrue);
    expect(tester.widget<ActionChip>(find.byKey(const ValueKey('platform-pay-method-0'))).onPressed, isNull);
    expect(tester.widget<IconButton>(find.byKey(const ValueKey('platform-op-months-plus'))).onPressed, isNull);
    expect(tester.widget<IconButton>(find.byKey(const ValueKey('platform-op-months-minus'))).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('platform-sub-paid-at'))).onPressed, isNull);
    await app.tapKey('platform-op-months-plus', 2);
    expect(tester.widget<Text>(find.byKey(const ValueKey('platform-op-months'))).data, '1');

    // The same operation again: nothing written twice.
    await app.tapKey('platform-sub-payment-ok', 16);
    expect(find.byKey(const ValueKey('platform-sub-payment-dialog')), findsNothing);
    expect(find.text('Оплата записана'), findsOneWidget);
    expect(w.emu.docIds('stores/$grace/payments'), hasLength(payments + 1));
    expect(w.emu.docIds('stores/$grace/subscriptionLog'), hasLength(log + 1));
    expect(_rev(w, grace), rev + 1);
    expect(_paidUntil(w, grace), written, reason: 'extended once');
    final pay = w.emu.docIds('stores/$grace/payments').map((id) => w.emu.fields('stores/$grace/payments/$id'));
    expect(pay.where((p) => p['amount'] == 135000), hasLength(1));
    await app.settle(6);
    expect(find.byKey(ValueKey('platform-overview-need-payment-$grace')), findsNothing);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('a lost answer, then «Отмена»: the lists are read again, the journal named; reopened, no double',
      (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w);
    final grace = ids['grace']!;
    final payments = w.emu.docIds('stores/$grace/payments').length;

    await app.tapKey('platform-overview-need-pay-$grace');
    await tester.enterText(find.byKey(const ValueKey('platform-sub-amount')), '120000');
    await app.tapKey('platform-pay-method-1', 2);
    w.emu.loseNextCommitAnswer = true;
    await app.tapKey('platform-sub-payment-ok', 16);
    expect(find.byKey(const ValueKey('platform-op-error')), findsOneWidget);
    // The console still shows the store as owing (its answer was lost).
    expect(app.snap.row(grace)!.needsPaymentAt(DateTime.now()), isTrue);

    await app.tapKey('platform-op-cancel', 16);
    expect(find.byKey(const ValueKey('platform-sub-payment-dialog')), findsNothing);
    expect(find.byKey(const ValueKey('platform-op-unsure')), findsOneWidget);
    expect(find.textContaining('Проверьте «Оплаты» в карточке магазина'), findsOneWidget);
    await app.tapKey('platform-op-unsure-ok', 12);
    expect(find.byKey(const ValueKey('platform-op-unsure')), findsNothing);

    // Read again: the payment did land, the store left «Требуют оплаты».
    expect(app.snap.row(grace)!.needsPaymentAt(DateTime.now()), isFalse);
    expect(find.byKey(ValueKey('platform-overview-need-payment-$grace')), findsNothing);
    expect(app.snap.row(grace)!.payments, hasLength(payments + 1));

    // Reopened (from «Подписки» → «Все»): it starts from the term written.
    app.container.read(platformNavProvider.notifier).openSubscriptions(PlatformSubsTab.all);
    await app.settle(10);
    await app.tapKey('platform-subs-pay-$grace', 12);
    final paid = _paidUntil(w, grace);
    expect(_preview(_until(platformExtended(StoreSubscription(tariff: Tariff.start, paidUntil: paid), 1))), findsOneWidget);
    // Closed without a failed attempt: nothing written, nothing to check.
    await app.tapKey('platform-op-cancel', 10);
    expect(find.byKey(const ValueKey('platform-op-unsure')), findsNothing);
    expect(w.emu.docIds('stores/$grace/payments'), hasLength(payments + 1));
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('«Продлить» after a lost answer: the months are locked, the retry extends once; Esc says to check',
      (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w);
    final ending = ids['ending']!;
    final was = _paidUntil(w, ending);
    final log = w.emu.docIds('stores/$ending/subscriptionLog').length;

    await app.tapKey('platform-overview-ending-extend-$ending');
    await app.tapKey('platform-op-months-plus', 2);
    expect(_preview(_until(addMonths(was, 2))), findsOneWidget);
    w.emu.loseNextCommitAnswer = true;
    await app.tapKey('platform-sub-extend-ok', 16);
    expect(find.byKey(const ValueKey('platform-op-error')), findsOneWidget);
    expect(tester.widget<IconButton>(find.byKey(const ValueKey('platform-op-months-plus'))).onPressed, isNull);
    expect(tester.widget<IconButton>(find.byKey(const ValueKey('platform-op-months-minus'))).onPressed, isNull);
    await app.tapKey('platform-sub-extend-ok', 16);
    expect(find.byKey(const ValueKey('platform-sub-extend-dialog')), findsNothing);
    expect(_paidUntil(w, ending), addMonths(was, 2), reason: 'two months, once');
    expect(w.emu.docIds('stores/$ending/subscriptionLog'), hasLength(log + 1));

    // Another extension whose answer is lost, closed with Esc: the console
    // is read again and the history is named.
    final now = _paidUntil(w, ending);
    await app.settle(6);
    app.container.read(platformNavProvider.notifier).openSubscriptions(PlatformSubsTab.all);
    await app.settle(10);
    await app.tapKey('platform-subs-extend-$ending', 12);
    w.emu.loseNextCommitAnswer = true;
    await app.tapKey('platform-sub-extend-ok', 16);
    expect(find.byKey(const ValueKey('platform-op-error')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await app.settle(12);
    expect(find.byKey(const ValueKey('platform-sub-extend-dialog')), findsNothing);
    expect(find.byKey(const ValueKey('platform-op-unsure')), findsOneWidget);
    expect(find.textContaining('историю подписки'), findsOneWidget);
    await app.tapKey('platform-op-unsure-ok', 6);
    expect(_paidUntil(w, ending), addMonths(now, 1));
    expect(app.snap.row(ending)!.subscription!.paidUntil, addMonths(now, 1), reason: 'the list was read again');
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('a stale list: the dialog reads the store; preview, history and the written term agree', (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w);
    final grace = ids['grace']!;
    // Another admin records a month after this console read its snapshot.
    final api = platformTestApi(w.emu);
    await tester.runAsync(() async {
      await api.signIn(email: platformOwnerEmail, password: platformPassword);
      await api.changeSubscription(grace,
          action: 'extend',
          summary: 'Продлено в другой вкладке',
          change: (c) => c.copyWith(paidUntil: platformExtended(c, 1)));
    });
    final fresh = _paidUntil(w, grace);
    expect(app.snap.row(grace)!.needsPaymentAt(DateTime.now()), isTrue, reason: 'the list still says it owes');

    await app.tapKey('platform-overview-need-pay-$grace', 12);
    final expected = addMonths(fresh, 1);
    expect(_preview(_until(expected)), findsOneWidget, reason: 'from the store, not from the list');
    await tester.enterText(find.byKey(const ValueKey('platform-sub-amount')), '120000');
    await app.tapKey('platform-pay-method-0', 2);
    await app.tapKey('platform-sub-payment-ok', 16);
    expect(find.byKey(const ValueKey('platform-sub-payment-dialog')), findsNothing);
    expect(_paidUntil(w, grace), expected);
    final history = (await tester.runAsync(() => api.subscriptionLog(grace)))!;
    final entry = history.firstWhere((e) => e.action == 'payment' && e.summary.contains('120'));
    expect(entry.summary, contains('до ${formatDate(expected.toLocal())}'));
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('«Подтвердить»: one dialog for a double tap, a progress dialog while it writes, refreshed after the page left',
      (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w);
    final old = ids['pendingOld']!;
    final confirm = find.byKey(ValueKey('platform-overview-confirm-$old'));

    // A double tap: one approve dialog.
    await tester.tap(confirm);
    await tester.tap(confirm, warnIfMissed: false);
    await app.settle(6);
    expect(find.byKey(const ValueKey('platform-approve-dialog')), findsOneWidget);
    await app.tapKey('platform-approve-term-pilot');

    // A slow cloud: the progress dialog covers the console while it writes.
    w.emu.delay = const Duration(milliseconds: 400);
    await tester.tap(find.byKey(const ValueKey('platform-approve-ok')));
    await app.settle(3);
    expect(find.byKey(const ValueKey('platform-op-progress')), findsOneWidget);
    expect(find.text('Подтверждаем магазин…'), findsOneWidget);
    // The page is left meanwhile (another section): the write still
    // refreshes the console through the provider container.
    app.container.read(platformNavProvider.notifier).open(PlatformSection.stores);
    await app.settle(60);
    w.emu.delay = null;
    await app.settle(10);
    expect(find.byKey(const ValueKey('platform-op-progress')), findsNothing);
    expect(w.emu.fields('stores/$old/subscription/current')['tariff'], 'pilot');
    expect(app.snap.row(old)!.pending, isFalse, reason: 'the snapshot was read again');
    expect(app.snap.countsAt(DateTime.now())[StoreBucket.pending], 2);
    expect(find.descendant(of: find.byKey(const ValueKey('platform-stores-tab-1')), matching: find.text('2')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('a store-page write the page was left during still refreshes the lists', (tester) async {
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w);
    final active = ids['active']!;
    await app.tapKey('platform-tab-stores', 14);
    await app.tapKey('platform-store-$active', 14);
    expect(find.byKey(const ValueKey('platform-store-detail')), findsOneWidget);
    await app.tapKey('platform-store-block');
    await tester.enterText(find.byKey(const ValueKey('platform-reason')), 'Неоплата');
    w.emu.delay = const Duration(milliseconds: 300);
    await tester.tap(find.byKey(const ValueKey('platform-reason-ok')));
    await app.settle(2);
    // Back to the list from the menu while the write runs.
    await tester.tap(find.byKey(const ValueKey('platform-tab-stores')));
    await app.settle(30);
    w.emu.delay = null;
    await app.settle(10);
    expect(find.byKey(const ValueKey('platform-store-detail')), findsNothing);
    expect(w.emu.fields('stores/$active')['blocked'], isTrue);
    expect(app.snap.row(active)!.store.blocked, isTrue, reason: 'the snapshot was read again');
    expect(find.descendant(of: find.byKey(const ValueKey('platform-stores-tab-7')), matching: find.text('2')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('«Повторить» after a failed first read: the pages load (not the old error) while it runs',
      (tester) async {
    final (w, _) = (await tester.runAsync(seedPlatformRich))!;
    // The store list fails from the start: the console has read nothing.
    w.emu.failOps.add('list');
    final app = await _console(tester, w);
    final error = find.byKey(const ValueKey('sync-error'));
    Future<void> retrySlowly(String page) async {
      expect(error, findsOneWidget, reason: page);
      w.emu.delay = const Duration(milliseconds: 600);
      await tester.tap(find.descendant(of: error, matching: find.text('Повторить')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(error, findsNothing, reason: '$page: the read runs');
      expect(find.byType(PlatformLoadingRows), findsWidgets, reason: page);
      // It fails again: the error is back.
      await app.settle(14);
      w.emu.delay = null;
      expect(error, findsOneWidget, reason: page);
    }

    await retrySlowly('overview');
    app.container.read(platformNavProvider.notifier).openSubscriptions(PlatformSubsTab.needPayment);
    await app.settle(6);
    await retrySlowly('subscriptions');
    app.container.read(platformNavProvider.notifier).openPayments(PlatformPaymentsPeriod.thisMonth);
    await app.settle(6);
    await retrySlowly('payments');
    app.container.read(platformNavProvider.notifier).open(PlatformSection.income);
    await app.settle(6);
    await retrySlowly('income');

    w.emu.failOps.clear();
    await app.tap(find.descendant(of: error, matching: find.text('Повторить')), 14);
    expect(error, findsNothing);
    expect(find.byKey(const ValueKey('platform-income-kpi-estimate')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('390: the snapshot is read once; the drawer and pages without it never read it again', (tester) async {
    final (w, _) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w, size: const Size(390, 844));
    // Lists of the whole `stores` collection: the snapshot's first request.
    int storeLists() =>
        w.emu.requests.where((r) => r.method == 'GET' && r.url.path.endsWith('/documents/stores')).length;
    final reads = storeLists();
    expect(reads, greaterThan(0));

    for (final key in ['platform-tab-users', 'platform-tab-updates', 'platform-tab-admins', 'platform-tab-overview']) {
      await app.tapKey(key, 12);
      // The drawer opened and closed without choosing anything.
      await tester.tap(find.byKey(const ValueKey('platform-menu')).first);
      await app.settle(4);
      await tester.tap(find.byKey(const ValueKey('platform-menu-close')));
      await app.settle(4);
      expect(storeLists(), reads, reason: key);
    }
    expect(find.byKey(const ValueKey('platform-overview')), findsOneWidget);
    expect(app.container.read(platformSnapshotProvider).value, isNotNull);
    // «Обновить» reads it again, once.
    await app.tapKey('platform-refresh', 14);
    expect(storeLists(), reads + 1);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });
}
