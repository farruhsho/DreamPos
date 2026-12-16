// «Сканируйте IMEI» reopened on phones listed in pairs (the receipt form
// joined IMEI 1 and IMEI 2 from a USB scanner, or a box label filled both):
// «Два IMEI» shows what the rows show, and the next phone takes two scans.
import 'dart:async';

import 'package:dreampos/core/theme.dart';
import 'package:dreampos/features/stock/imei_capture.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_number.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/imei_fixture.dart';

void main() {
  Future<Future<ImeiCaptureResult?>> open(WidgetTester tester, List<ImeiPair> initial) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late BuildContext ctx;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        locale: const Locale('ru'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (c) {
          ctx = c;
          return const Scaffold();
        }),
      ),
    ));
    final r = showImeiCapture(ctx,
        productName: 'Phone', total: 2, initial: initial, check: (_) async => const ImeiCheck.ok());
    await tester.pumpAndSettle();
    return r;
  }

  bool dual(WidgetTester tester) => tester
      .widget<Switch>(find.descendant(of: find.byKey(const ValueKey('imei-dual')), matching: find.byType(Switch)))
      .value;

  testWidgets('phones listed with IMEI 2: «Два IMEI» is on, the next phone takes both numbers', (tester) async {
    final result = await open(tester, [ImeiPair(imeiOf(101), imeiOf(102))]);
    expect(dual(tester), isTrue);
    await tester.enterText(find.byKey(const ValueKey('imei-field')), imeiOf(201));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('imei-field')), imeiOf(202));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final done = find.byKey(const ValueKey('imei-done'));
    if (done.evaluate().isNotEmpty) {
      await tester.tap(done);
      await tester.pumpAndSettle();
    }
    final r = await result;
    expect(r, isNotNull);
    expect([for (final p in r!.imeis) p.keys], [
      [imeiOf(101), imeiOf(102)],
      [imeiOf(201), imeiOf(202)],
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phones listed with one number each: «Два IMEI» stays off', (tester) async {
    unawaited(await open(tester, [ImeiPair(imeiOf(101))]));
    expect(dual(tester), isFalse);
  });
}
