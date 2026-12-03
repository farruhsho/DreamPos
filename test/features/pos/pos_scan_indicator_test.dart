// The scanner indicator in the till's search field and the inactive window
// (PICKER_SPEC §7.5 пп. 7–8, PICK-20): «Сканер готов · клик не нужен», for
// 2 s after a scan «Скан … → +1»; with another window in front the indicator
// says so, and on return after more than 3 s with sales open a toast says
// scans were not received meanwhile.
import 'package:drift/drift.dart' show Value;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';
import 'picker_harness.dart';

const _breadCode = '4780000000011';

LogicalKeyboardKey _keyFor(String ch) => switch (ch) {
      '*' => LogicalKeyboardKey.numpadMultiply,
      _ => LogicalKeyboardKey(ch.codeUnitAt(0)),
    };

Future<void> _scan(WidgetTester tester, String code) async {
  for (final ch in code.split('')) {
    await tester.sendKeyDownEvent(_keyFor(ch), character: ch);
    await tester.sendKeyUpEvent(_keyFor(ch));
  }
  await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
}

Future<(Fixture, Product)> _store(WidgetTester tester) async => (await tester.runAsync(() async {
      final f = await Fixture.create();
      final p = await f.product('Хлеб белый', price: 4000);
      await (f.db.update(f.db.products)..where((t) => t.id.equals(p.id)))
          .write(const ProductsCompanion(barcode: Value(_breadCode)));
      return (f, await f.reload(p));
    }))!;

final _indicator = find.byKey(const Key('pos-scan-indicator'));

/// The app lifecycle as the engine reports it (window focus on Windows).
void _lifecycle(WidgetTester tester, AppLifecycleState s) => tester.binding.handleAppLifecycleStateChanged(s);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('desktop: «Сканер готов», a scan shows «Скан … → +1» for 2 s; a quantity typed before it shows too',
      (tester) async {
    final (f, bread) = await _store(tester);
    final app = await PickerApp.pump(tester, f, desktop: true);
    final l = L.current;
    expect(find.descendant(of: _indicator, matching: find.text(l.posScannerReady)), findsOneWidget);
    expect(find.text(l.posSearchHintCode), findsOneWidget, reason: 'the short hint next to the indicator');

    await _scan(tester, _breadCode);
    await settlePicker(tester);
    expect(app.container.read(cartProvider).qtyOf(bread.id), 1);
    expect(find.text(l.posScannerLast(_breadCode, '1')), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text(l.posScannerLast(_breadCode, '1')), findsNothing);

    // «3*» typed into the search, then a scan: +3, the code alone
    for (final ch in '3*'.split('')) {
      await tester.sendKeyEvent(_keyFor(ch), character: ch);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await _scan(tester, _breadCode);
    await settlePicker(tester);
    expect(app.container.read(cartProvider).qtyOf(bread.id), 4);
    expect(find.text(l.posScannerLast(_breadCode, '3')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await app.close();
  });

  testWidgets('desktop: another window in front — the indicator says so; back after more than 3 s, a toast',
      (tester) async {
    addTearDown(() => _lifecycle(tester, AppLifecycleState.resumed));
    final (f, _) = await _store(tester);
    final app = await PickerApp.pump(tester, f, desktop: true);
    final l = L.current;

    _lifecycle(tester, AppLifecycleState.inactive);
    await tester.pump();
    expect(find.descendant(of: _indicator, matching: find.text(l.posScannerInactive)), findsOneWidget);
    expect(find.text(l.posScannerReady), findsNothing);

    // minimised and back, 4 s in all
    _lifecycle(tester, AppLifecycleState.hidden);
    await tester.pump(const Duration(seconds: 4));
    _lifecycle(tester, AppLifecycleState.inactive);
    await tester.pump();
    _lifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(l.posScannerReady), findsOneWidget);
    expect(find.text(l.posScanMissedInactive), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    expect(find.text(l.posScanMissedInactive), findsNothing);

    // a short switch away: no toast
    _lifecycle(tester, AppLifecycleState.inactive);
    await tester.pump(const Duration(seconds: 1));
    _lifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(l.posScanMissedInactive), findsNothing);
    await app.close();
  });

  testWidgets('a refused scan shows no «Скан … → +1»', (tester) async {
    final (f, bread) = await _store(tester);
    final app = await PickerApp.pump(tester, f, desktop: true);
    final l = L.current;
    // the quantity window (right click) does not expect a scan
    await tester.tap(find.byKey(ValueKey('product-${bread.id}')), buttons: 2);
    await settlePicker(tester);
    expect(find.byType(Dialog), findsOneWidget);
    await _scan(tester, _breadCode);
    await settlePicker(tester);
    expect(find.text(l.posScanRefused), findsOneWidget);
    expect(find.text(l.posScannerLast(_breadCode, '1')), findsNothing);
    expect(app.container.read(cartProvider).qtyOf(bread.id), 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settlePicker(tester);
    await tester.pump(const Duration(seconds: 4));
    await app.close();
  });

  testWidgets('touch phone: only the dot, its text as the tooltip; the app going to the background changes nothing',
      (tester) async {
    addTearDown(() => _lifecycle(tester, AppLifecycleState.resumed));
    final (f, _) = await _store(tester);
    final app = await PickerApp.pump(tester, f, size: const Size(390, 844));
    final l = L.current;
    expect(_indicator, findsNothing);
    expect(find.byTooltip(l.posScannerReady), findsOneWidget);

    _lifecycle(tester, AppLifecycleState.inactive);
    _lifecycle(tester, AppLifecycleState.hidden);
    _lifecycle(tester, AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 5));
    _lifecycle(tester, AppLifecycleState.hidden);
    _lifecycle(tester, AppLifecycleState.inactive);
    _lifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip(l.posScannerReady), findsOneWidget);
    expect(find.text(l.posScanMissedInactive), findsNothing);
    await app.close();
  });

  testWidgets('desktop: the scan that closes «Продажа завершена» shows «Скан … → +1»; '
      'a character typed with Ctrl is not part of it', (tester) async {
    final (f, bread) = await _store(tester);
    final water = (await tester.runAsync(() => f.product('Вода', price: 3000)))!;
    final app = await PickerApp.pump(tester, f, desktop: true);
    final l = L.current;
    await settlePicker(tester);
    await tester.tap(find.byKey(ValueKey('product-${water.id}')));
    await settlePicker(tester);
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byKey(const Key('pos-pay')));
    await settlePicker(tester);
    await tester.tap(find.byKey(const Key('pay-confirm')));
    await settlePicker(tester);
    expect(find.byKey(const Key('success-change')), findsOneWidget);

    // the browser reports «b» for Ctrl+B
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB, character: 'b');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _scan(tester, _breadCode);
    await settlePicker(tester);
    expect(find.byKey(const Key('success-change')), findsNothing);
    expect(app.container.read(cartProvider).qtyOf(bread.id), 1);
    expect(find.text(l.posScannerLast(_breadCode, '1')), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await app.close();
  });
}
