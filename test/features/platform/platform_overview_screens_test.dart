// Screenshots of «Обзор» of the platform console (ADM-02, gap M7) at
// 1440 / 1024 / 390 with the lived-in platform of seedPlatformRich: the
// tiles, the lists (scrolled to them), the income strip, «Записать оплату»
// opened from «Требуют оплаты», and the base platform with empty lists.
//
//   SCREENSHOTS=1 SCREENSHOTS_LOCALE=uz SCREENSHOTS_DIR=build/screens_overview \
//     flutter test test/features/platform/platform_overview_screens_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/settings/sync_widgets.dart' show syncPrefillProvider;
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design/support/load_dd_fonts.dart';
import '../../helpers.dart';
import '../../support/firestore_emulator.dart';
import '../../support/platform_fixture.dart';
import '../../ux/harness.dart' show loadUxFonts, screenshotsEnabled, screenshotsLocale, seedDemoStore, uxSizes;

class _Shots {
  _Shots(this.tester, this.container, this.dir, this.locale);
  final WidgetTester tester;
  final ProviderContainer container;
  final Directory dir;
  final String locale;
  final key = GlobalKey();
  String size = 'desktop';
  final errors = <String>[];

  static Future<_Shots> start(WidgetTester tester, AppDatabase db, List<Override> overrides) async {
    await tester.runAsync(loadUxFonts);
    await tester.runAsync(loadDdFonts);
    final lang = screenshotsLocale;
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      uiLocaleProvider.overrideWith(() => UiLocaleNotifier(lang)),
      ...overrides,
    ]);
    final dir = Directory(Platform.environment['SCREENSHOTS_DIR'] ?? 'build/screens_overview')..createSync(recursive: true);
    final h = _Shots(tester, c, dir, lang);
    h.setSize('desktop');
    await tester.pumpWidget(RepaintBoundary(
      key: h.key,
      child: UncontrolledProviderScope(container: c, child: const DreamPosApp()),
    ));
    await h.settle();
    return h;
  }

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
    final suffix = locale == 'ru' ? '' : '_$locale';
    final file = '${dir.path}/${size}_$name$suffix.png';
    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await boundary.toImage(pixelRatio: 1);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File(file).writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    final errs = <String>[];
    Object? e;
    while ((e = tester.takeException()) != null) {
      errs.add(e.toString());
    }
    final errFile = File('$file.errors.txt');
    if (errs.isNotEmpty) {
      errFile.writeAsStringSync(errs.join('\n\n'));
      errors.add('$file: ${errs.first}');
    } else if (errFile.existsSync()) {
      errFile.deleteSync();
    }
  }

  Future<void> tapKey(String k, [int rounds = 8]) async {
    await platformOpenMenuFor(tester, k);
    final f = find.byKey(ValueKey(k));
    if (f.first.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(f.first);
      await settle(2);
    }
    await tester.tap(f.first);
    await settle(rounds);
  }

  /// Scrolls the page so [k] is at the top of the view.
  Future<void> scrollTo(String k) async {
    await Scrollable.ensureVisible(tester.element(find.byKey(ValueKey(k))));
    await settle(3);
  }

  Future<void> top() async {
    final list = find.descendant(of: find.byKey(const ValueKey('platform-overview')), matching: find.byType(Scrollable));
    tester.state<ScrollableState>(list.first).position.jumpTo(0);
    await settle(2);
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

  Future<void> signIn(String email) async {
    await tester.enterText(find.byKey(const ValueKey('sync-email')), email);
    await tester.enterText(find.byKey(const ValueKey('sync-password')), platformPassword);
    await tapKey('sync-sign-in', 14);
  }

  Future<void> finish() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    L.reset();
  }
}

void main() {
  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('platform overview screens', skip: !screenshotsEnabled, timeout: const Timeout(Duration(minutes: 10)),
      (tester) async {
    SharedPreferences.setMockInitialValues({'ui_locale': screenshotsLocale});
    L.reset();
    final (rich, ids) = (await tester.runAsync(seedPlatformRich))!;
    final base = (await tester.runAsync(seedPlatform))!;
    var emu = rich.emu;
    final db = memoryDb();
    await tester.runAsync(() => seedDemoStore(db));
    final h = await _Shots.start(tester, db, [
      platformApiFactoryProvider.overrideWithValue((e) => platformTestApi(emu, e)),
      syncPrefillProvider.overrideWith((ref) async => (projectId: emuProject, apiKey: emuApiKey, email: null)),
    ]);

    for (final size in ['desktop', 'tablet', 'phone']) {
      h.setSize(size);
      emu = rich.emu;
      h.container.read(routerProvider).go('/platform');
      await h.settle(10);
      await h.signIn(platformOwnerEmail);
      h.hideSnack();
      await h.settle(6);
      await h.shot('platform_overview');
      await h.scrollTo('platform-overview-pending');
      await h.shot('platform_overview_lists');
      await h.scrollTo('platform-overview-need-payment');
      await h.shot('platform_overview_need_payment');
      await h.scrollTo('platform-overview-income');
      await h.shot('platform_overview_income');
      await h.tapKey('platform-overview-need-pay-${ids['grace']}');
      await h.shot('platform_overview_pay');
      await h.closeDialogs();
      await h.top();

      // The base platform: nothing ends or is overdue.
      await h.tapKey('platform-sign-out', 10);
      emu = base.emu;
      await h.signIn(platformOwnerEmail);
      h.hideSnack();
      await h.settle(6);
      await h.scrollTo('platform-overview-ending');
      await h.shot('platform_overview_empty');
      await h.tapKey('platform-sign-out', 10);
    }
    await h.finish();
    expect(h.errors, isEmpty);
    await tester.runAsync(db.close);
  });
}
