// Captures every main screen at desktop, tablet and phone sizes.
// Run: SCREENSHOTS=1 flutter test test/ux/screenshots_test.dart
// Optional: SCREENSHOTS_DIR=<dir>, SCREENSHOTS_ROUTES=/pos,/sales
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

const allRoutes = [
  '/dashboard', '/pos', '/sales', '/shifts', '/products', '/inventory', '/purchasing',
  '/customers', '/marketing', '/warranty', '/reports', '/staff', '/settings', '/notifications',
];

void main() {
  testWidgets('capture main screens', (tester) async {
    final filter = Platform.environment['SCREENSHOTS_ROUTES'];
    final routes = filter == null ? allRoutes : filter.split(',');
    final h = await UxHarness.start(tester);
    final problems = <String>[];
    for (final size in uxSizes.keys) {
      h.setSize(size);
      await h.settle();
      for (final r in routes) {
        await h.go(r);
        final errs = await h.shot(r.substring(1));
        if (errs.isNotEmpty) problems.add('$size $r: ${errs.first.split('\n').first}');
      }
    }
    await h.finish();
    // ignore: avoid_print
    print(problems.isEmpty ? 'RENDER OK' : 'RENDER PROBLEMS:\n${problems.join('\n')}');
  }, skip: !screenshotsEnabled, timeout: const Timeout(Duration(minutes: 10)));

  // Shell overlays (E3): command palette SYS-04 and keyboard help SYS-13.
  testWidgets('capture the palette and the keyboard help', (tester) async {
    Future<void> ctrl(LogicalKeyboardKey k) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(k);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    }

    final h = await UxHarness.start(tester);
    final problems = <String>[];
    Future<void> shot(String name) async {
      final errs = await h.shot(name);
      if (errs.isNotEmpty) problems.add('${h.sizeName} $name: ${errs.first.split('\n').first}');
    }

    final search = find.byKey(const Key('cmd-palette-search'));
    for (final size in ['desktop', 'tablet']) {
      h.setSize(size);
      await h.settle();
      await h.go('/dashboard');
      await ctrl(LogicalKeyboardKey.keyK);
      await h.settle();
      await shot('palette');
      await tester.enterText(search, 'тов');
      await h.settle();
      await shot('palette_results');
      await tester.enterText(search, 'galaxy s25');
      await h.settle();
      await shot('palette_empty');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await h.settle();
      await ctrl(LogicalKeyboardKey.slash);
      await h.settle();
      await shot('keys');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await h.settle();
      await h.go('/pos');
      await ctrl(LogicalKeyboardKey.slash);
      await h.settle();
      await shot('keys_pos');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await h.settle();
    }
    h.setSize('phone');
    await h.go('/dashboard');
    await ctrl(LogicalKeyboardKey.slash);
    await h.settle();
    await shot('keys');
    await h.finish();
    // ignore: avoid_print
    print(problems.isEmpty ? 'RENDER OK' : 'RENDER PROBLEMS:\n${problems.join('\n')}');
  }, skip: !screenshotsEnabled, timeout: const Timeout(Duration(minutes: 10)));
}
