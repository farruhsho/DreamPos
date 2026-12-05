// Screenshots of «Оплаты» and «Поступления» of the platform console
// (SCR-ADM-18 / -21) at desktop / tablet / phone over the lived-in platform
// of seedPlatformRich(): the period tabs, every payment with the totals, the
// store picker and the payment dialog of «Записать оплату», the income
// chart and its table, by tariff and by store. Also a tall «full» shot of
// each page. Skipped unless SCREENSHOTS=1.
//
//   SCREENSHOTS=1 SCREENSHOTS_LOCALE=uz SCREENSHOTS_DIR=build/screens_money \
//     flutter test test/features/platform/platform_money_screens_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design/support/load_dd_fonts.dart';
import '../../helpers.dart';
import '../../support/platform_fixture.dart';
import '../../ux/harness.dart' show loadUxFonts, screenshotsEnabled, screenshotsLocale, seedDemoStore, uxSizes;

class _Shots {
  _Shots(this.tester, this.container, this.dir);
  final WidgetTester tester;
  final ProviderContainer container;
  final Directory dir;
  final key = GlobalKey();
  String size = 'desktop';
  final errors = <String>[];

  void setSize(String name, {double? height}) {
    size = name;
    // «rail»: a tablet between 600 and 1023 (the 64 px rail, fewer columns).
    final s = name == 'rail' ? const Size(800, 1024) : uxSizes[name]!;
    tester.view.physicalSize = Size(s.width, height ?? s.height);
    tester.view.devicePixelRatio = 1;
  }

  Future<void> settle([int rounds = 8]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 120));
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

  Future<void> show(String k) async {
    await tester.ensureVisible(find.byKey(ValueKey(k)).first);
    await settle(3);
  }

  Future<void> top() async {
    final lists = find.byType(Scrollable);
    for (final e in lists.evaluate()) {
      final s = (e as StatefulElement).state as ScrollableState;
      if (s.position.axis == Axis.vertical) s.position.jumpTo(0);
    }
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

  Future<void> shot(String name) async {
    final suffix = screenshotsLocale == 'ru' ? '' : '_$screenshotsLocale';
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
    if (errs.isNotEmpty) errors.add('$file: ${errs.first}');
  }
}

void main() {
  setUp(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets('platform money pages screens', skip: !screenshotsEnabled, timeout: const Timeout(Duration(minutes: 10)),
      (tester) async {
    SharedPreferences.setMockInitialValues({'ui_locale': screenshotsLocale});
    L.reset();
    await tester.runAsync(loadUxFonts);
    await tester.runAsync(loadDdFonts);
    final (w, ids) = (await tester.runAsync(seedPlatformRich))!;
    final AppDatabase db = memoryDb();
    await tester.runAsync(() => seedDemoStore(db));
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      uiLocaleProvider.overrideWith(() => UiLocaleNotifier(screenshotsLocale)),
      ...platformOverrides(w.emu),
    ]);
    final dir = Directory(Platform.environment['SCREENSHOTS_DIR'] ?? 'build/screens_money')..createSync(recursive: true);
    final h = _Shots(tester, c, dir)..setSize('desktop');
    await tester.pumpWidget(RepaintBoundary(
      key: h.key,
      child: UncontrolledProviderScope(container: c, child: const DreamPosApp()),
    ));
    await h.settle();
    c.read(routerProvider).go('/platform');
    await h.settle(10);
    await tester.enterText(find.byKey(const ValueKey('sync-email')), platformOwnerEmail);
    await tester.enterText(find.byKey(const ValueKey('sync-password')), platformPassword);
    await h.tapKey('sync-sign-in', 14);
    h.hideSnack();

    for (final size in ['desktop', 'tablet', 'rail', 'phone']) {
      h.setSize(size);
      await h.settle(4);

      await h.tapKey('platform-tab-payments', 10);
      await h.tapKey('platform-payments-tab-0');
      await h.top();
      await h.shot('platform_payments');
      await h.tapKey('platform-payments-tab-4');
      await h.shot('platform_payments_all');
      await h.show('platform-payments-total');
      await h.shot('platform_payments_all_bottom');
      await h.top();
      await h.tapKey('platform-payments-method-наличные');
      await h.shot('platform_payments_cash');
      await h.tapKey('platform-payments-method-all');
      await h.tapKey('platform-payments-record');
      await h.shot('platform_payments_pick');
      await h.tapKey('platform-payments-pick-${ids['ending']}');
      await h.shot('platform_payments_dialog');
      await h.closeDialogs();
      h.setSize(size, height: size == 'phone' ? 3200 : 1900);
      await h.settle(4);
      await h.top();
      await h.shot('platform_payments_full');
      h.setSize(size);
      await h.settle(4);

      await h.tapKey('platform-tab-income', 10);
      await h.top();
      await h.shot('platform_income');
      await h.show('platform-income-tariffs');
      await h.shot('platform_income_tariffs');
      await h.show('platform-income-stores-total');
      await h.shot('platform_income_bottom');
      await h.show('platform-income-chart');
      await h.tapKey('platform-income-view-table');
      await h.shot('platform_income_table');
      await h.tapKey('platform-income-view-chart');
      h.setSize(size, height: size == 'phone' ? 3000 : 2000);
      await h.settle(4);
      await h.top();
      await h.shot('platform_income_full');
      h.setSize(size);
      await h.settle(4);
    }
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 1));
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    L.reset();
    expect(h.errors, isEmpty);
    await tester.runAsync(db.close);
  });
}
