// Production builds never offer demo data (owner decision 2026-12-01, pilot
// in a real shop): the «Заполнить демо-данными» choice is shown only in dev
// and test builds.
import 'package:dreampos/core/env/app_env.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/onboarding/setup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> settle(WidgetTester tester, [int n = 8]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<bool> demoOffered(WidgetTester tester, AppEnvironment env) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = memoryDb();
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      appEnvProvider.overrideWithValue(AppEnv(environment: env)),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: SetupScreen()),
    ));
    await settle(tester);
    // step 1: store name, then «Далее» twice (currency) to the owner step
    await tester.enterText(find.byType(TextFormField).first, 'Магазин');
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Далее'));
      await settle(tester);
    }
    expect(find.text('Владелец'), findsWidgets, reason: 'on the owner step');
    final offered = find.text('Заполнить демо-данными').evaluate().isNotEmpty;
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(db.close);
    return offered;
  }

  testWidgets('dev build offers demo data', (tester) async {
    expect(await demoOffered(tester, AppEnvironment.dev), isTrue);
  });

  testWidgets('production build never offers demo data', (tester) async {
    expect(await demoOffered(tester, AppEnvironment.prod), isFalse);
  });
}
