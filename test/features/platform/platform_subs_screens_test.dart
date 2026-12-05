// Screenshots of «Подписки» of the platform console (ADM-14) at
// desktop / tablet / phone over the lived-in platform of seedPlatformRich:
// every tab, the payment and confirmation dialogs opened from a row, and the
// empty «Требуют оплаты» of a platform where nobody owes.
//
//   SCREENSHOTS=1 SCREENSHOTS_LOCALE=uz SCREENSHOTS_DIR=build/screens_subs \
//     flutter test test/features/platform/platform_subs_screens_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/platform/platform_shell.dart' show PlatformSubsTab;
import 'package:dreampos/features/settings/sync_widgets.dart' show syncPrefillProvider;
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design/support/load_dd_fonts.dart';
import '../../helpers.dart';
import '../../support/firestore_emulator.dart';
import '../../support/platform_fixture.dart';
import '../../ux/harness.dart' show loadUxFonts, screenshotsEnabled, screenshotsLocale, seedDemoStore, uxSizes;

void main() {
  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('platform subscriptions screens', skip: !screenshotsEnabled, timeout: const Timeout(Duration(minutes: 10)),
      (tester) async {
    SharedPreferences.setMockInitialValues({'ui_locale': screenshotsLocale});
    L.reset();
    await tester.runAsync(loadUxFonts);
    await tester.runAsync(loadDdFonts);
    final (rich, ids) = (await tester.runAsync(seedPlatformRich))!;
    final calm = (await tester.runAsync(seedPlatform))!;
    // The console talks to whichever platform the step needs.
    var emu = rich.emu;
    final db = memoryDb();
    await tester.runAsync(() => seedDemoStore(db));
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      uiLocaleProvider.overrideWith(() => UiLocaleNotifier(screenshotsLocale)),
      platformApiFactoryProvider.overrideWithValue((e) => platformTestApi(emu, e)),
      syncPrefillProvider.overrideWith((ref) async => (projectId: emuProject, apiKey: emuApiKey, email: null)),
    ]);
    final dir = Directory(Platform.environment['SCREENSHOTS_DIR'] ?? 'build/screens_subs')..createSync(recursive: true);
    final boundary = GlobalKey();
    final errors = <String>[];
    var size = 'desktop';

    void setSize(String name) {
      size = name;
      tester.view.physicalSize = uxSizes[name]!;
      tester.view.devicePixelRatio = 1;
    }

    Future<void> settle([int rounds = 8]) async {
      for (var i = 0; i < rounds; i++) {
        await tester.pump(const Duration(milliseconds: 120));
      }
    }

    Future<void> shot(String name) async {
      final suffix = screenshotsLocale == 'ru' ? '' : '_$screenshotsLocale';
      final file = '${dir.path}/${size}_$name$suffix.png';
      await tester.runAsync(() async {
        final b = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File(file).writeAsBytesSync(bytes!.buffer.asUint8List());
      });
      final errs = <String>[];
      Object? e;
      while ((e = tester.takeException()) != null) {
        errs.add(e.toString());
      }
      if (errs.isNotEmpty) errors.add('$file: ${errs.first}');
    }

    Future<void> tap(Finder f, [int rounds = 8]) async {
      if (f.first.hitTestable().evaluate().isEmpty) {
        await tester.ensureVisible(f.first);
        await settle(2);
      }
      await tester.tap(f.first);
      await settle(rounds);
    }

    Future<void> tapKey(String k, [int rounds = 8]) async {
      await platformOpenMenuFor(tester, k);
      await tap(find.byKey(ValueKey(k)), rounds);
    }

    Future<void> closeDialogs() async {
      while (find.byType(Dialog).evaluate().isNotEmpty) {
        await Navigator.of(tester.element(find.byType(Dialog).last)).maybePop();
        await settle(3);
      }
    }

    void hideSnack() {
      final s = find.byType(Scaffold);
      if (s.evaluate().isNotEmpty) ScaffoldMessenger.of(tester.element(s.first)).clearSnackBars();
    }

    Future<void> signIn() async {
      await tester.enterText(find.byKey(const ValueKey('sync-email')), platformOwnerEmail);
      await tester.enterText(find.byKey(const ValueKey('sync-password')), platformPassword);
      await tapKey('sync-sign-in', 12);
      hideSnack();
      await settle(4);
    }

    Future<void> scrollTop() async {
      final page = find.byKey(const ValueKey('platform-subs'));
      if (page.evaluate().isEmpty) return;
      final list = find.descendant(of: page, matching: find.byType(Scrollable)).first;
      final state = tester.state<ScrollableState>(list);
      state.position.jumpTo(0);
      await settle(2);
    }

    setSize('desktop');
    await tester.pumpWidget(RepaintBoundary(
      key: boundary,
      child: UncontrolledProviderScope(container: c, child: const DreamPosApp()),
    ));
    await settle();

    for (final s in ['desktop', 'tablet', 'phone']) {
      setSize(s);
      emu = rich.emu;
      c.read(routerProvider).go('/platform');
      await settle(10);
      await signIn();
      await tapKey('platform-tab-subscriptions', 12);
      await shot('platform_subs_need_payment');

      await tapKey('platform-subs-pay-${ids['grace']}');
      await shot('platform_subs_pay_dialog');
      await closeDialogs();

      for (final (t, name) in [
        (PlatformSubsTab.endingSoon, 'platform_subs_ending_soon'),
        (PlatformSubsTab.trial, 'platform_subs_trial'),
        (PlatformSubsTab.pilot, 'platform_subs_pilot'),
        (PlatformSubsTab.pending, 'platform_subs_pending'),
        (PlatformSubsTab.all, 'platform_subs_all'),
      ]) {
        await tapKey('platform-subs-tab-${t.index}', 6);
        await scrollTop();
        await shot(name);
        if (t == PlatformSubsTab.pending) {
          await tapKey('platform-subs-confirm-${ids['pendingOld']}');
          await shot('platform_subs_confirm_dialog');
          await closeDialogs();
        }
      }
      await tapKey('platform-subs-tab-${PlatformSubsTab.needPayment.index}', 6);

      // A platform where nobody owes: «Должников нет».
      await tapKey('platform-sign-out', 10);
      emu = calm.emu;
      await signIn();
      await tapKey('platform-tab-subscriptions', 12);
      await shot('platform_subs_empty');
      await tapKey('platform-sign-out', 10);
      await tapKey('platform-leave', 10);
    }

    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 1));
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    L.reset();
    expect(errors, isEmpty);
    await tester.runAsync(db.close);
  });
}
