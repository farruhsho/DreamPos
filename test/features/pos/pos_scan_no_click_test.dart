// A keyboard-wedge scanner on the till without a click into the search field
// (PICKER_SPEC §7.5, owner's request of 2026-12-03): the scan is caught with
// the focus anywhere, never lands in a focused text field, its Enter never
// presses a focused button; a person's typing behaves as before; windows
// that do not expect a scan refuse it.
//
// Timing: key events sent one after another with no pump between them arrive
// "at the same instant" (a scanner); `pump(100 ms)` between keys is a person
// (the hook decides within 30 ms of fake time, at most 90 ms when its timer
// looks late against the real clock of a busy test machine).
// Key events never type text in widget tests, so text that reaches a field
// here was put there by the hook's replay of a person's keys.
import 'package:drift/drift.dart' show Value;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';
import 'picker_harness.dart';

const _breadCode = '4780000000011';
const _milkCode = '4780000000028';

String? _focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

LogicalKeyboardKey _keyFor(String ch) => switch (ch) {
      '-' => LogicalKeyboardKey.minus,
      '+' => LogicalKeyboardKey.numpadAdd,
      '*' => LogicalKeyboardKey.numpadMultiply,
      _ when RegExp(r'^[0-9a-z]$').hasMatch(ch.toLowerCase()) => LogicalKeyboardKey(ch.toLowerCase().codeUnitAt(0)),
      _ => LogicalKeyboardKey.keyA, // any key: the hook reads the character
    };

/// A scanner: [code] + Enter, no time between the keys. Returns whether
/// each key-down was handled (consumed) by the app.
Future<List<bool>> _scan(WidgetTester tester, String code) async {
  final handled = <bool>[];
  for (final ch in code.split('')) {
    handled.add(await tester.sendKeyDownEvent(_keyFor(ch), character: ch));
    await tester.sendKeyUpEvent(_keyFor(ch));
  }
  handled.add(await tester.sendKeyDownEvent(LogicalKeyboardKey.enter));
  await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
  return handled;
}

/// A person typing [text], [gapMs] between the keys.
Future<void> _type(WidgetTester tester, String text, {int gapMs = 100}) async {
  for (final ch in text.split('')) {
    await tester.sendKeyEvent(_keyFor(ch), character: ch);
    await tester.pump(Duration(milliseconds: gapMs));
  }
}

/// Frames for dialogs (no pumpAndSettle: the field cursor blinks).
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Puts the keyboard focus on the focusable control inside [target] (as Tab
/// would).
Future<void> _focusOn(WidgetTester tester, Finder target) async {
  final leaf = find.descendant(of: target, matching: find.byWidgetPredicate((_) => true)).evaluate().last;
  Focus.of(leaf).requestFocus();
  await tester.pump();
  final ctx = FocusManager.instance.primaryFocus!.context!;
  expect(FocusManager.instance.primaryFocus, isNot(isA<FocusScopeNode>()));
  expect(find.descendant(of: target, matching: find.byElementPredicate((e) => e == ctx)), findsOneWidget);
}

String _fieldText(WidgetTester tester, Finder field) =>
    tester.widget<EditableText>(find.descendant(of: field, matching: find.byType(EditableText))).controller.text;

final _search = find.byKey(const Key('pos-search'));

/// Bread and milk with barcodes, water without one, a Code 128 item with `-`.
Future<(Fixture, Product, Product, Product, Product)> _store(WidgetTester tester) async =>
    (await tester.runAsync(() async {
      final f = await Fixture.create();
      Future<Product> coded(String name, String code, int price) async {
        final p = await f.product(name, price: price);
        await (f.db.update(f.db.products)..where((t) => t.id.equals(p.id)))
            .write(ProductsCompanion(barcode: Value(code)));
        return f.reload(p);
      }

      final bread = await coded('Хлеб белый', _breadCode, 4000);
      final milk = await coded('Молоко', _milkCode, 9000);
      final cable = await coded('Кабель', 'AB-1234', 15000);
      final water = await f.product('Вода', price: 3000);
      return (f, bread, milk, cable, water);
    }))!;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('desktop: after a click on empty space a scan adds the product; '
      'nothing lands in the search field and the focus stays put', (tester) async {
    final (f, bread, _, _, _) = await _store(tester);
    final app = await PickerApp.pump(tester, f, desktop: true);
    CartState cart() => app.container.read(cartProvider);
    expect(_focusLabel(), 'pos-search');

    // a mouse click on the empty receipt: Flutter takes the focus off the field
    await tester.tapAt(tester.getCenter(find.text('Чек пуст')), kind: PointerDeviceKind.mouse);
    await tester.pump();
    final before = FocusManager.instance.primaryFocus;
    expect(_focusLabel(), isNot('pos-search'));

    final handled = await _scan(tester, _breadCode);
    expect(handled, everyElement(isTrue), reason: 'every key of the scan is consumed');
    await settlePicker(tester);
    expect(cart().lines.single.productId, bread.id);
    expect(cart().lines.single.qty, 1);
    expect(_fieldText(tester, _search), isEmpty);
    expect(FocusManager.instance.primaryFocus, same(before), reason: 'a scan does not move the focus');

    // scanned again: the same line grows
    await _scan(tester, _breadCode);
    await settlePicker(tester);
    expect(cart().lines.single.qty, 2);
    await app.close();
  });

  testWidgets('desktop: the scan Enter does not press a focused button; "-" inside a code '
      'does not change the selected receipt line', (tester) async {
    final (f, bread, _, cable, water) = await _store(tester);
    final app = await PickerApp.pump(tester, f, desktop: true);
    CartState cart() => app.container.read(cartProvider);

    await tester.tap(find.byKey(ValueKey('product-${water.id}')));
    await settlePicker(tester);
    expect(cart().selected?.productId, water.id);

    // focus on the receipt line's «remove» button: Enter would remove the line
    await _focusOn(tester, find.byTooltip(L.current.posRemoveLine).first);
    await _scan(tester, 'AB-1234');
    await settlePicker(tester);
    expect(cart().qtyOf(water.id), 1, reason: 'the line is neither removed nor decreased by "-"');
    expect(cart().qtyOf(cable.id), 1);

    // focus on «Pay»: Enter would open the payment
    await _focusOn(tester, find.byKey(const Key('pos-pay')));
    await _scan(tester, _breadCode);
    await settlePicker(tester);
    expect(find.byKey(const Key('pay-total')), findsNothing);
    expect(cart().qtyOf(bread.id), 1);

    // focus on a category control (the column's collapse button)
    await _focusOn(tester, find.byKey(const Key('pos-rail-toggle')));
    await _scan(tester, _breadCode);
    await settlePicker(tester);
    expect(find.byTooltip(L.current.posCollapseCategories), findsOneWidget, reason: 'not toggled by Enter');
    expect(cart().qtyOf(bread.id), 2);
    expect(cart().lines, hasLength(3));
    await tester.pump(const Duration(seconds: 3));
    await app.close();
  });

  testWidgets('touch device: a scan with the focus off the field adds without focusing it '
      '(no on-screen keyboard); scans work on the phone receipt page too', (tester) async {
    final (f, bread, milk, _, _) = await _store(tester);
    final app = await PickerApp.pump(tester, f, size: const Size(400, 800));
    CartState cart() => app.container.read(cartProvider);
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(_focusLabel(), isNot('pos-search'));
    expect(tester.testTextInput.isVisible, isFalse);

    await _scan(tester, _breadCode);
    await settlePicker(tester);
    expect(cart().lines.single.productId, bread.id);
    expect(_focusLabel(), isNot('pos-search'));
    expect(tester.testTextInput.isVisible, isFalse);

    // the receipt page is part of the till
    await tester.tap(find.byKey(const Key('pos-open-cart')));
    await settlePicker(tester);
    await _scan(tester, _milkCode);
    await settlePicker(tester);
    expect(cart().qtyOf(milk.id), 1);
    expect(find.text('Молоко'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    await app.close();
  });

  testWidgets('a person typing slowly is not a scan: the characters reach the search field', (tester) async {
    final (f, bread, _, _, water) = await _store(tester);
    final app = await PickerApp.pump(tester, f, desktop: true);
    CartState cart() => app.container.read(cartProvider);

    await _type(tester, _breadCode);
    expect(_fieldText(tester, _search), _breadCode);
    expect(cart().isEmpty, isTrue, reason: 'no scan before Enter');
    // a person's Enter is left to the field (the platform submits it)
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.enter), isFalse);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settlePicker(tester);
    expect(cart().lines.single.productId, bread.id);
    expect(_focusLabel(), 'pos-search');

    // letters (any layout) go to the search as before
    await _type(tester, 'вода');
    expect(_fieldText(tester, _search), 'вода');
    await settlePicker(tester);
    expect(find.byKey(ValueKey('product-${water.id}')), findsOneWidget);
    expect(find.byKey(ValueKey('product-${bread.id}')), findsNothing);

    // a fast but short burst ending in Enter is a person too
    await tester.tap(find.byTooltip(L.current.posClearEsc));
    await settlePicker(tester);
    for (final ch in ['1', '2']) {
      await tester.sendKeyEvent(_keyFor(ch), character: ch);
    }
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.enter), isFalse);
    expect(_fieldText(tester, _search), '12');
    await tester.pump(const Duration(milliseconds: 100));
    expect(cart().lines, hasLength(1));
    await app.close();
  });

  testWidgets('the search keeps what the cashier is looking for; a code put back after «not found» '
      'is replaced by the next scan', (tester) async {
    final (f, bread, milk, _, water) = await _store(tester);
    final app = await PickerApp.pump(tester, f, desktop: true);
    CartState cart() => app.container.read(cartProvider);

    await _type(tester, 'вод');
    await settlePicker(tester);
    await _scan(tester, _breadCode);
    await settlePicker(tester);
    expect(cart().qtyOf(bread.id), 1);
    expect(_fieldText(tester, _search), 'вод', reason: 'the place in the catalogue is kept');
    expect(find.byKey(ValueKey('product-${water.id}')), findsOneWidget);

    // a code typed by hand is not found: Enter puts it back selected
    await tester.tap(find.byTooltip(L.current.posClearEsc));
    await settlePicker(tester);
    await _type(tester, '999999');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settlePicker(tester);
    expect(_fieldText(tester, _search), '999999');
    await _scan(tester, _milkCode);
    await settlePicker(tester);
    expect(cart().qtyOf(milk.id), 1);
    expect(_fieldText(tester, _search), isEmpty);
    await tester.pump(const Duration(seconds: 6));
    await app.close();
  });

  testWidgets('a person\'s "+" still changes the selected receipt line', (tester) async {
    final (f, _, _, _, water) = await _store(tester);
    final app = await PickerApp.pump(tester, f, desktop: true);
    CartState cart() => app.container.read(cartProvider);
    await tester.tap(find.byKey(ValueKey('product-${water.id}')));
    await settlePicker(tester);
    expect(_focusLabel(), 'pos-search');
    await _type(tester, '+');
    expect(cart().qtyOf(water.id), 2);
    expect(_fieldText(tester, _search), isEmpty);
    await tester.pump(const Duration(seconds: 3));
    await app.close();
  });

  testWidgets('N*code: «3*» typed by hand, then a scan adds 3; back-to-back scans do not glue',
      (tester) async {
    final (f, bread, milk, _, _) = await _store(tester);
    final app = await PickerApp.pump(tester, f, desktop: true);
    CartState cart() => app.container.read(cartProvider);

    await _type(tester, '3*');
    expect(_fieldText(tester, _search), '3*');
    await _scan(tester, _breadCode);
    await settlePicker(tester);
    expect(cart().qtyOf(bread.id), 3);
    expect(_fieldText(tester, _search), isEmpty);

    // two scans, the second while the first is still being looked up
    await _scan(tester, _milkCode);
    await _scan(tester, _breadCode);
    await settlePicker(tester);
    expect(cart().qtyOf(milk.id), 1);
    expect(cart().qtyOf(bread.id), 4);
    expect(cart().lines, hasLength(2));
    await app.close();
  });

  testWidgets('a text field of another window has the focus (quantity): the scan never lands in it '
      'and is refused; typing by hand still works there', (tester) async {
    final (f, bread, _, _, water) = await _store(tester);
    final app = await PickerApp.pump(tester, f, desktop: true);
    CartState cart() => app.container.read(cartProvider);

    // right click on a tile asks the quantity: its field has the focus
    await tester.tap(find.byKey(ValueKey('product-${water.id}')), buttons: kSecondaryMouseButton);
    await _frames(tester);
    final qtyField = find.byType(TextField).last;
    final focused = FocusManager.instance.primaryFocus!;
    expect(focused.context!.widget, isA<Focus>());
    expect(_fieldText(tester, qtyField), isEmpty);

    final handled = await _scan(tester, _breadCode);
    expect(handled, everyElement(isTrue), reason: 'consumed: the platform types nothing and sends no Enter action');
    await _frames(tester);
    expect(_fieldText(tester, qtyField), isEmpty, reason: 'the code never lands in the quantity');
    expect(find.byType(Dialog), findsOneWidget, reason: 'its Enter did not submit the window');
    expect(cart().isEmpty, isTrue, reason: 'the scan is refused, not queued');
    expect(find.text(L.current.posScanRefused), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, same(focused));

    // the cashier types the quantity by hand
    await _type(tester, '2');
    expect(_fieldText(tester, qtyField), '2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _frames(tester);
    await settlePicker(tester);
    expect(cart().qtyOf(water.id), 2);
    expect(cart().qtyOf(bread.id), 0);
    await tester.pump(const Duration(seconds: 4));
    await app.close();
  });

  testWidgets('payment refuses a scan: the receipt, the cash field and the sales stay as they were',
      (tester) async {
    final (f, bread, _, _, water) = await _store(tester);
    final app = await PickerApp.pump(tester, f);
    CartState cart() => app.container.read(cartProvider);
    await tester.tap(find.byKey(ValueKey('product-${water.id}')));
    await settlePicker(tester);
    await tester.pump(const Duration(seconds: 2)); // the «added» toast
    await tester.tap(find.byKey(const Key('pos-pay')));
    await settlePicker(tester);
    final cash = find.byKey(const Key('pay-cash'));
    expect(cash, findsOneWidget);
    final cashBefore = _fieldText(tester, cash);
    expect(cashBefore, isNotEmpty);

    final handled = await _scan(tester, _breadCode);
    expect(handled, everyElement(isTrue), reason: 'consumed: the platform types nothing and sends no Enter action');
    await settlePicker(tester);
    expect(find.byKey(const Key('pay-total')), findsOneWidget, reason: 'still open: the scan Enter did not pay');
    expect(_fieldText(tester, cash), cashBefore);
    expect(cart().lines.single.productId, water.id);
    expect(find.text(L.current.posScanRefusedIn(L.current.commonPayment)), findsOneWidget);
    final sales = await tester.runAsync(() => f.db.select(f.db.sales).get());
    expect(sales, isEmpty);

    // typing by hand in the cash field still works
    await _type(tester, '5000');
    expect(_fieldText(tester, cash), '5000');

    // the focus on the payment window itself (a click beside the field): its
    // own Enter would pay; a scan is still refused and named
    await tester.pump(const Duration(seconds: 4));
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());
    expect(await _scan(tester, _breadCode), everyElement(isTrue));
    await settlePicker(tester);
    expect(find.byKey(const Key('pay-total')), findsOneWidget);
    expect(find.text(L.current.posScanRefusedIn(L.current.commonPayment)), findsOneWidget);
    expect(await tester.runAsync(() => f.db.select(f.db.sales).get()), isEmpty);

    // once the payment is closed, scans add again
    await tester.tap(find.byTooltip(L.current.posCloseEsc));
    await settlePicker(tester);
    expect(find.byKey(const Key('pay-total')), findsNothing);
    await _scan(tester, _breadCode);
    await settlePicker(tester);
    expect(cart().qtyOf(bread.id), 1);
    await tester.pump(const Duration(seconds: 4));
    await app.close();
  });

  testWidgets('a field that expects a code (customer search, F4) gets the scan as its own input',
      (tester) async {
    final (f, _, _, _, _) = await _store(tester);
    final app = await PickerApp.pump(tester, f, desktop: true);
    expect(await _scan(tester, _breadCode), everyElement(isTrue), reason: 'the hook is live on the till');
    await settlePicker(tester);
    expect(app.container.read(cartProvider).lines, hasLength(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await _frames(tester);
    expect(find.byType(Dialog), findsOneWidget);
    expect(FocusManager.instance.primaryFocus!.context!.widget, isA<Focus>());

    final handled = await _scan(tester, '0012345678');
    expect(handled, everyElement(isFalse), reason: 'left to the platform: it types the card into the search');
    await _frames(tester);
    expect(find.text(L.current.posScanRefused), findsNothing);
    expect(app.container.read(cartProvider).lines, hasLength(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _frames(tester);
    await app.close();
  });

  testWidgets('a GS1 marking code (Ctrl+] separators) adds the product by its GTIN; "+" in the serial '
      'does not change the selected line', (tester) async {
    final (f, bread, _, _, water) = await _store(tester);
    final app = await PickerApp.pump(tester, f, desktop: true);
    CartState cart() => app.container.read(cartProvider);
    await tester.tap(find.byKey(ValueKey('product-${water.id}')));
    await settlePicker(tester);
    await _focusOn(tester, find.byTooltip(L.current.posRemoveLine).first);

    Future<void> gs() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.bracketRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.bracketRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    }

    Future<void> chars(String s) async {
      for (final ch in s.split('')) {
        await tester.sendKeyEvent(_keyFor(ch), character: ch);
      }
    }

    // 01 + GTIN-14 of the bread (0 + its EAN-13), serial 21…, then 91 and 92
    await chars('01047800000000112' '1ab+12');
    await gs();
    await chars('91ee06');
    await gs();
    await chars('92xy+z');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settlePicker(tester);
    expect(cart().qtyOf(bread.id), 1);
    expect(cart().qtyOf(water.id), 1);
    expect(_fieldText(tester, _search), isEmpty);
    await app.close();
  });

  testWidgets('phone: a scan while the «all categories» sheet is open adds to the receipt', (tester) async {
    final (f, bread, _, _, _) = await _store(tester);
    await tester.runAsync(() => addCategory(f.db, 'Напитки'));
    final app = await PickerApp.pump(tester, f, size: const Size(400, 800));
    await tester.tap(find.byKey(const Key('pos-all-categories')));
    await _frames(tester);
    expect(find.byKey(const Key('pos-category-sheet')), findsOneWidget);
    expect(await _scan(tester, _breadCode), everyElement(isTrue));
    await settlePicker(tester);
    expect(app.container.read(cartProvider).qtyOf(bread.id), 1);
    expect(find.text(L.current.posScanRefused), findsNothing);
    expect(find.byKey(const Key('pos-category-sheet')), findsOneWidget, reason: 'the cashier keeps browsing');
    await app.close();
  });

  testWidgets('touch device: the scan that closes the sale-success window does not focus the field',
      (tester) async {
    final (f, bread, _, _, water) = await _store(tester);
    final app = await PickerApp.pump(tester, f, size: const Size(1280, 800));
    await tester.tap(find.byKey(ValueKey('product-${water.id}')));
    await settlePicker(tester);
    await tester.pump(const Duration(seconds: 2));
    // the cashier works without the search field (it is not focused)
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.byKey(const Key('pos-pay')));
    await settlePicker(tester);
    await tester.tap(find.byKey(const Key('pay-confirm')));
    await settlePicker(tester);
    expect(find.byKey(const Key('success-change')), findsOneWidget);

    // the window collects the scan itself (its own forwarding, as before)
    await _scan(tester, _breadCode);
    await settlePicker(tester);
    expect(find.byKey(const Key('success-change')), findsNothing);
    expect(app.container.read(cartProvider).lines.single.productId, bread.id);
    expect(_focusLabel(), isNot('pos-search'));
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.pump(const Duration(seconds: 4));
    await app.close();
  });
}
