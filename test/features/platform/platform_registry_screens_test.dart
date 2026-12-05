// Screenshots of «Магазины» (SCR-ADM-03) at 1440 / 1024 / 390 (and the list
// at 1280 / 1920) over the rich
// platform world: every store, a status tab, the row menu, the health
// filter with a sort, «Подтвердить» from the row, nothing found. Skipped
// unless SCREENSHOTS=1:
//
//   SCREENSHOTS=1 SCREENSHOTS_LOCALE=uz SCREENSHOTS_DIR=build/screens_registry \
//     flutter test test/features/platform/platform_registry_screens_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/settings/sync_widgets.dart' show syncPrefillProvider;
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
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

  testWidgets('platform registry screens', skip: !screenshotsEnabled, timeout: const Timeout(Duration(minutes: 10)),
      (tester) async {
    SharedPreferences.setMockInitialValues({'ui_locale': screenshotsLocale});
    L.reset();
    await tester.runAsync(loadUxFonts);
    await tester.runAsync(loadDdFonts);
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final db = memoryDb();
    await tester.runAsync(() => seedDemoStore(db));
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      uiLocaleProvider.overrideWith(() => UiLocaleNotifier(screenshotsLocale)),
      platformApiFactoryProvider.overrideWithValue((e) => platformTestApi(w.emu, e)),
      syncPrefillProvider.overrideWith((ref) async => (projectId: emuProject, apiKey: emuApiKey, email: null)),
    ]);
    final dir = Directory(Platform.environment['SCREENSHOTS_DIR'] ?? 'build/screens_registry')..createSync(recursive: true);
    final boundary = GlobalKey();
    final errors = <String>[];
    var size = 'desktop';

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
      Object? e;
      while ((e = tester.takeException()) != null) {
        errors.add('$file: $e');
      }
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

    Future<void> search(String text) async {
      await tester.enterText(
          find.descendant(of: find.byKey(const ValueKey('platform-stores-search')), matching: find.byType(TextField)), text);
      await settle(4);
    }

    tester.view.physicalSize = uxSizes['desktop']!;
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(RepaintBoundary(
      key: boundary,
      child: UncontrolledProviderScope(container: c, child: const DreamPosApp()),
    ));
    await settle();
    c.read(routerProvider).go('/platform');
    await settle(10);
    await tester.enterText(find.byKey(const ValueKey('sync-email')), platformOwnerEmail);
    await tester.enterText(find.byKey(const ValueKey('sync-password')), platformPassword);
    await tapKey('sync-sign-in', 14);
    hideSnack();

    for (final s in ['desktop', 'tablet', 'phone']) {
      size = s;
      tester.view.physicalSize = uxSizes[s]!;
      await settle(4);
      await tapKey('platform-tab-stores', 12);
      await tapKey('platform-stores-tab-0');
      hideSnack();
      await settle(4);
      await shot('registry_all');

      await tapKey('platform-store-menu-${ids['active']}', 6);
      await shot('registry_menu');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(6);

      await tapKey('platform-stores-tab-1');
      await shot('registry_pending');
      await tapKey('platform-store-confirm-${ids['pendingOld']}');
      await shot('registry_confirm');
      await closeDialogs();

      await tapKey('platform-stores-tab-0');
      await tapKey('platform-stores-health', 4);
      await tapKey('platform-stores-health-attention', 6);
      await tapKey('platform-stores-sort', 4);
      await tapKey('platform-stores-sort-daysLeft', 6);
      await shot('registry_filter');
      await tapKey('platform-stores-health', 4);
      await tapKey('platform-stores-health-all', 6);
      await tapKey('platform-stores-sort', 4);
      await tapKey('platform-stores-sort-name', 6);

      await search('нет такого');
      await shot('registry_nothing');
      await search('');
    }

    // The column tiers between those sizes: a 1280 laptop and a 1920 screen.
    for (final (name, s) in const [('laptop', Size(1280, 800)), ('full', Size(1920, 1080))]) {
      size = name;
      tester.view.physicalSize = s;
      await settle(4);
      await tapKey('platform-tab-stores', 12);
      await tapKey('platform-stores-tab-0');
      hideSnack();
      await settle(4);
      await shot('registry_all');
    }

    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 1));
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    L.reset();
    expect(errors, isEmpty);
    await tester.runAsync(db.close);
    expect(w.marketId, isNotNull);
  });
}
