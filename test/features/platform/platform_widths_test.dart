// The console between the phone and the desktop, against the in-memory
// Firestore emulator over the lived-in platform of seedPlatformRich:
//  * every page at 700 × 1000 and 800 × 1024 (a tablet with the rail; the
//    lists choose cards or a narrow table) in ru and uz: no overflow, no
//    layout error (the «Подписки» cards once put a flex row inline);
//  * a phone (390 × 844) in ru and ky: an empty search box is drawn at its
//    full height (its icon in the middle, not a squashed pill at the top
//    of its slot); a dialog's two-segment choice keeps «Администратор»
//    whole and its actions stack full width, the main one on top;
//  * a store page at 1024: its actions in one row under the facts;
//  * the status tabs at 1024 (they do not fit next to the sidebar): a mouse
//    drags them, a chevron over a faded edge shows there is more and pages
//    the row, and a deep link to the last tab («Заблокированы») scrolls it
//    into view.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/design/design.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/platform/platform_shell.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

  PlatformNavNotifier get nav => container.read(platformNavProvider.notifier);

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(fixture.db.close);
    L.reset();
  }
}

/// Opens /platform in [locale] and signs in as the platform owner.
Future<_App> _console(WidgetTester tester, PlatformWorld w, {required Size size, String locale = 'ru'}) async {
  SharedPreferences.setMockInitialValues({'ui_locale': locale});
  L.reset();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final f = (await tester.runAsync(() async {
    final f = await Fixture.create();
    await f.db.setSetting('setup_done', '1');
    return f;
  }))!;
  final c = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(f.db),
    uiLocaleProvider.overrideWith(() => UiLocaleNotifier(locale)),
    ...platformOverrides(w.emu),
  ]);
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

void main() {
  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  for (final locale in ['ru', 'uz']) {
    for (final size in const [Size(700, 1000), Size(800, 1024)]) {
      testWidgets('every page fits at ${size.width.toInt()} × ${size.height.toInt()} in $locale', (tester) async {
        final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
        final app = await _console(tester, w, size: size, locale: locale);
        Future<void> check(String what) async {
          await app.settle(4);
          // Down to the end of the page: everything is laid out.
          final page = find.byType(Scrollable).hitTestable();
          if (page.evaluate().isNotEmpty) {
            await tester.drag(page.first, const Offset(0, -4000));
            await app.settle(2);
          }
          expect(tester.takeException(), isNull, reason: '$what at $size in $locale');
        }

        await check('overview');
        for (final b in [null, ...StoreBucket.values]) {
          app.nav.openStores(b);
          await check('stores ${b?.name ?? 'all'}');
        }
        for (final t in PlatformSubsTab.values) {
          app.nav.openSubscriptions(t);
          await check('subscriptions ${t.name}');
          expect(find.byKey(const ValueKey('platform-subs-list')).evaluate().isNotEmpty ||
              find.byKey(const ValueKey('platform-subs-empty')).evaluate().isNotEmpty, isTrue, reason: '$t');
        }
        // The money buttons of a card (the layout that once failed).
        app.nav.openSubscriptions(PlatformSubsTab.needPayment);
        await app.settle(4);
        expect(find.byKey(ValueKey('platform-subs-pay-${ids['grace']}')), findsOneWidget);
        expect(find.byKey(ValueKey('platform-subs-extend-${ids['grace']}')), findsOneWidget);
        for (final p in PlatformPaymentsPeriod.values) {
          app.nav.openPayments(p);
          await check('payments ${p.name}');
        }
        for (final s in [PlatformSection.income, PlatformSection.users, PlatformSection.admins, PlatformSection.updates]) {
          app.nav.open(s);
          await check(s.name);
        }
        // A store page and the payment dialog over it.
        app.nav.open(PlatformSection.stores);
        app.nav.setStoresBucket(null);
        await app.settle(6);
        await app.tapKey('platform-store-${ids['network']}', 14);
        expect(find.byKey(const ValueKey('platform-store-detail')), findsOneWidget);
        await check('store page');
        await app.tapKey('platform-sub-payment', 12);
        expect(find.byKey(const ValueKey('platform-sub-payment-dialog')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'payment dialog at $size in $locale');
        await app.dispose();
      });
    }
  }

  for (final locale in ['ru', 'ky']) {
    testWidgets('phone in $locale: whole search boxes, segments and stacked dialog actions', (tester) async {
      // The real faces: whether a word fits is a question of its glyphs
      // (the test font draws every letter as a wide square).
      await tester.runAsync(loadUxFonts);
      await tester.runAsync(loadDdFonts);
      final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
      final app = await _console(tester, w, size: const Size(390, 844), locale: locale);

      // Every list's empty search box: the outline is the whole slot (the
      // icon in its middle), as tall as it is with text in it.
      Future<void> searchWhole(String key) async {
        await app.settle(6);
        final field = find.byKey(ValueKey(key));
        expect(field, findsOneWidget, reason: key);
        final icon = find.descendant(of: field, matching: find.byType(DdIcon)).first;
        expect(tester.getCenter(icon).dy, closeTo(tester.getCenter(field).dy, 0.5), reason: '$key in $locale');
      }

      app.nav.openStores(null);
      await searchWhole('platform-stores-search');
      app.nav.open(PlatformSection.users);
      await searchWhole('platform-users-search');

      // A store page: «Добавить участника» on a phone.
      app.nav.openStores(null);
      await app.settle(6);
      await app.tapKey('platform-store-${ids['network']}', 14);
      expect(find.byKey(const ValueKey('platform-store-detail')), findsOneWidget);
      await app.tapKey('platform-add-member', 8);
      final dialog = find.byKey(const ValueKey('platform-add-member-dialog'));
      expect(dialog, findsOneWidget);
      // The two segments: each label on one line (it once broke «Администрат / ор»).
      final l = L.of(locale);
      final role = find.byKey(const ValueKey('platform-member-role'));
      final admin = tester.getSize(find.descendant(of: role, matching: find.text(l.platformMemberAdmin)));
      final owner = tester.getSize(find.descendant(of: role, matching: find.text(l.platformMemberOwner)));
      expect(admin.height, owner.height, reason: '«${l.platformMemberAdmin}» on one line');
      // The actions one under the other, full width, the main one on top.
      expect(find.descendant(of: dialog, matching: find.byKey(const ValueKey('platform-dialog-actions-stacked'))),
          findsOneWidget);
      final submit = tester.getRect(find.byKey(const ValueKey('platform-add-member-submit')));
      final cancel = tester.getRect(find.descendant(of: dialog, matching: find.text(l.commonCancel)).first);
      expect(submit.top, lessThan(cancel.top));
      final actions = tester.getRect(find.byKey(const ValueKey('platform-dialog-actions-stacked')));
      expect(submit.width, actions.width);
      expect(tester.takeException(), isNull);
      await app.dispose();
    });
  }

  testWidgets('1024: a store page keeps its actions in one row under the facts', (tester) async {
    await tester.runAsync(loadUxFonts);
    await tester.runAsync(loadDdFonts);
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w, size: const Size(1024, 768));
    app.nav.openStores(null);
    await app.settle(6);
    await app.tapKey('platform-store-${ids['network']}', 14);
    final actions = find.byKey(const ValueKey('platform-store-actions'));
    expect(actions, findsOneWidget);
    final plan = tester.getRect(find.byKey(const ValueKey('platform-store-plan')));
    final notes = tester.getRect(find.byKey(const ValueKey('platform-store-notes')));
    final block = tester.getRect(find.byKey(const ValueKey('platform-store-block')));
    expect(notes.top, plan.top, reason: 'one row');
    expect(block.top, plan.top, reason: 'one row');
    expect(tester.takeException(), isNull);
    await app.dispose();
  });

  testWidgets('1024: the status tabs scroll with a mouse; a deep link shows the chosen tab', (tester) async {
    final (w, _) = (await tester.runAsync(seedPlatformRich))!;
    final app = await _console(tester, w, size: const Size(1024, 768));
    final strip = find.byKey(const ValueKey('platform-stores-tab-scroll'));
    Finder tab(int i) => find.byKey(ValueKey('platform-stores-tab-$i'));
    bool whole(int i) {
      final view = tester.getRect(strip);
      final r = tester.getRect(tab(i));
      return r.left >= view.left - 0.5 && r.right <= view.right + 0.5;
    }

    // A deep link from «Обзор» to the last tab: the tab is shown.
    await app.tapKey('platform-stat-blocked-stores', 12);
    expect(app.container.read(platformNavProvider).storesBucket, StoreBucket.blocked);
    final position = tester.state<ScrollableState>(find.descendant(of: strip, matching: find.byType(Scrollable))).position;
    expect(position.maxScrollExtent, greaterThan(0), reason: 'the tabs do not fit next to the sidebar at 1024');
    expect(whole(7), isTrue, reason: '«Заблокированы» scrolled into view');
    expect(whole(0), isFalse);
    // No grey bar over the row (it read as a stray divider): the edge with
    // more tabs behind it fades under a chevron that pages the row.
    expect(find.ancestor(of: strip, matching: find.byType(RawScrollbar)), findsNothing);
    final moreStart = find.byKey(const ValueKey('platform-stores-tab-more-start'));
    final moreEnd = find.byKey(const ValueKey('platform-stores-tab-more-end'));
    expect(moreStart, findsOneWidget, reason: 'tabs hidden before «Заблокированы»');
    expect(moreEnd, findsNothing, reason: 'the last tab is shown');
    final before = position.pixels;
    await tester.tap(moreStart);
    await app.settle(4);
    expect(position.pixels, lessThan(before), reason: 'the chevron pages the row back');
    expect(moreEnd, findsOneWidget);
    await tester.tap(moreEnd);
    await app.settle(4);
    expect(position.pixels, position.maxScrollExtent);
    expect(moreEnd, findsNothing);

    // Back to the first tab with the mouse: drag the row like a finger.
    await tester.dragFrom(tester.getCenter(strip), const Offset(2000, 0), kind: PointerDeviceKind.mouse);
    await app.settle(4);
    expect(position.pixels, 0);
    expect(whole(0), isTrue);
    expect(whole(7), isFalse);
    await tester.tap(tab(0));
    await app.settle(4);
    expect(app.container.read(platformNavProvider).storesBucket, isNull);

    // …and to the last one: it is reachable without the keyboard.
    await tester.dragFrom(tester.getCenter(strip), const Offset(-2000, 0), kind: PointerDeviceKind.mouse);
    await app.settle(4);
    expect(whole(7), isTrue);
    await tester.tap(tab(7));
    await app.settle(4);
    expect(app.container.read(platformNavProvider).storesBucket, StoreBucket.blocked);

    // A tab chosen elsewhere (the nav) is brought into view as well.
    app.container.read(platformNavProvider.notifier).setStoresBucket(StoreBucket.pending);
    await app.settle(4);
    expect(whole(1), isTrue);

    // «Подписки» too (6 tabs, the counters).
    app.container.read(platformNavProvider.notifier).openSubscriptions(PlatformSubsTab.all);
    await app.settle(8);
    final subs = find.byKey(const ValueKey('platform-subs-tab-scroll'));
    final last = tester.getRect(find.byKey(ValueKey('platform-subs-tab-${PlatformSubsTab.all.index}')));
    final view = tester.getRect(subs);
    expect(last.left >= view.left - 0.5 && last.right <= view.right + 0.5, isTrue);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });
}
