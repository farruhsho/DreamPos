// Shared steps of the POS-13 widget tests (W13, W27, W30): wait for drift
// streams, type a PIN on the dialog's pad.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lets drift streams (real async) deliver, then rebuilds.
Future<void> settleAsync(WidgetTester tester, {int rounds = 8}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Types [pin] on the visible PinPad (the last one: the dialog's) and
/// presses its «→» key.
Future<void> enterPin(WidgetTester tester, String pin) async {
  for (final d in pin.split('')) {
    await tester.tap(find.widgetWithText(OutlinedButton, d).last);
    await tester.pump();
  }
  await tester.tap(find.byIcon(Icons.arrow_forward).last);
  await settleAsync(tester);
}
