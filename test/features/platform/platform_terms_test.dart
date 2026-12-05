// The dates the console shows agree with the day counts next to them,
// against the in-memory Firestore emulator over seedPlatformRich plus two
// stores whose trial and paid term overlap:
//  * `lateTrial` — paid until 30 days ago, then a trial that ended 3 days
//    ago (grace): «Магазины» shows the end of the trial (the date the
//    «3 дн. долга» count from), marked as a trial, not the old paid term;
//  * `paidFirst` — paid for 5 more days, a trial running for 40: «Обзор →
//    Заканчивается» shows the paid term («осталось 5 дн.» counts to it);
//  * a store waiting for confirmation has no term under «Срок до» on
//    «Подписки → Все» («—», «ждёт 6 дн.»); its tab shows the creation date
//    under «Создан».
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/format.dart' show formatDate;
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/platform/platform_shell.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart' show StoreEnvironment;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';
import '../../support/platform_fixture.dart';

Future<void> _settle(WidgetTester tester, [int n = 10]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

String _d(DateTime t) => formatDate(t.toLocal());

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('terms: the dates agree with the days left / overdue; a waiting store has no term', (tester) async {
    final now = DateTime.now();
    final lateTrialPaid = now.subtract(const Duration(days: 30)).toUtc();
    final lateTrialEnd = now.subtract(const Duration(days: 3, hours: 2)).toUtc();
    final paidFirstPaid = now.add(const Duration(days: 5)).toUtc();
    final paidFirstTrial = now.add(const Duration(days: 40)).toUtc();
    final (w, ids, lateTrial, paidFirst) = (await tester.runAsync(() async {
      final (w, ids) = await seedPlatformRich();
      final owner = platformTestApi(w.emu);
      await owner.signIn(email: platformOwnerEmail, password: platformPassword);
      Future<String> store(String name, StoreSubscription s) async {
        final st = await owner.createStoreForClient(
            clientUid: w.uid(platformClientEmail), name: name, environment: StoreEnvironment.production);
        await owner.changeSubscription(st.id, action: 'create', summary: 'Подтверждён', change: (_) => s, createOnly: true);
        return st.id;
      }

      final a = await store('Магазин «Поздний пробный»',
          StoreSubscription(tariff: Tariff.start, paidUntil: lateTrialPaid, trialUntil: lateTrialEnd));
      final b = await store('Магазин «Сначала оплачен»',
          StoreSubscription(tariff: Tariff.business, paidUntil: paidFirstPaid, trialUntil: paidFirstTrial));
      return (w, ids, a, b);
    }))!;

    tester.view.physicalSize = const Size(1440, 900);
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
    await _settle(tester);
    c.read(routerProvider).go('/platform');
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('sync-email')), platformOwnerEmail);
    await tester.enterText(find.byKey(const ValueKey('sync-password')), platformPassword);
    await tester.tap(find.byKey(const ValueKey('sync-sign-in')));
    await _settle(tester, 16);
    expect(find.byKey(const ValueKey('platform-overview')), findsOneWidget);
    final snap = c.read(platformSnapshotProvider).value!;
    expect(snap.row(lateTrial)!.bucketAt(now), StoreBucket.grace);
    expect(snap.row(lateTrial)!.daysOverdueAt(DateTime.now()), 3);
    expect(snap.row(paidFirst)!.bucketAt(now), StoreBucket.active);

    // «Обзор → Заканчивается»: the paid term the 5 days count to.
    final ending = find.byKey(ValueKey('platform-overview-ending-$paidFirst'));
    expect(ending, findsOneWidget);
    expect(find.descendant(of: ending, matching: find.text(_d(paidFirstPaid))), findsOneWidget);
    expect(find.descendant(of: ending, matching: find.text(_d(paidFirstTrial))), findsNothing);
    expect(find.descendant(of: ending, matching: find.text('5 дн.')), findsOneWidget);

    // «Магазины»: the end of the trial for the grace store, as a trial.
    c.read(platformNavProvider.notifier).openStores(null);
    await _settle(tester, 12);
    final row = find.byKey(ValueKey('platform-store-$lateTrial'));
    expect(row, findsOneWidget);
    expect(find.descendant(of: row, matching: find.text(_d(lateTrialEnd))), findsOneWidget);
    expect(find.descendant(of: row, matching: find.text(_d(lateTrialPaid))), findsNothing);
    expect(find.descendant(of: row, matching: find.text('пробный период')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.textContaining('3 дн. долга')), findsOneWidget);
    // The paid store: its paid term, not the later trial.
    final paidRow = find.byKey(ValueKey('platform-store-$paidFirst'));
    expect(find.descendant(of: paidRow, matching: find.text(_d(paidFirstPaid))), findsOneWidget);
    expect(find.descendant(of: paidRow, matching: find.textContaining('ещё 5 дн.')), findsOneWidget);

    // «Подписки → Все»: a store waiting for confirmation has no term.
    final pending = ids['pendingOld']!;
    final created = snap.row(pending)!.store.createdAt!;
    c.read(platformNavProvider.notifier).openSubscriptions(PlatformSubsTab.all);
    await _settle(tester, 10);
    final subsRow = find.byKey(ValueKey('platform-subs-row-$pending'));
    expect(find.descendant(of: subsRow, matching: find.text('—')), findsWidgets);
    expect(find.descendant(of: subsRow, matching: find.text('ждёт 6 дн.')), findsOneWidget);
    expect(find.descendant(of: subsRow, matching: find.text(_d(created))), findsNothing);
    // Its own tab says when it was created, under «Создан».
    c.read(platformNavProvider.notifier).setSubsTab(PlatformSubsTab.pending);
    await _settle(tester, 6);
    expect(find.descendant(of: subsRow, matching: find.text(_d(created))), findsOneWidget);
    expect(find.text('Создан'), findsWidgets);

    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(f.db.close);
  });
}
