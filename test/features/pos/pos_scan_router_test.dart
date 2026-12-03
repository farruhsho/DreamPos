// The no-click scan in the app's own router (PICKER_SPEC §7.5): /pos is a
// page of a nested ShellRoute navigator while the till's dialogs open in the
// root navigator, so the till's own route stays "current" under a dialog.
// The scan must still be refused there (the receipt does not change).
import 'package:drift/drift.dart' show Value;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/features/pos/widgets/product_tile.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../ux/harness.dart';

const _code = '4799999000016';

Future<List<bool>> _scan(WidgetTester tester) async {
  final handled = <bool>[];
  for (final ch in _code.split('')) {
    final key = LogicalKeyboardKey(ch.codeUnitAt(0));
    handled.add(await tester.sendKeyDownEvent(key, character: ch));
    await tester.sendKeyUpEvent(key);
  }
  handled.add(await tester.sendKeyDownEvent(LogicalKeyboardKey.enter));
  await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
  return handled;
}

void main() {
  testWidgets('real router: a scan adds on /pos and is refused under a root-navigator window', (tester) async {
    late String id;
    final h = await UxHarness.start(tester, seed: (db) async {
      id = newId();
      await db.into(db.products).insert(ProductsCompanion.insert(
            id: id,
            name: 'Сканер-тест',
            price: 5000,
            barcode: const Value(_code),
            stockQty: const Value(10),
          ));
    });
    await h.go('/pos');
    CartState cart() => h.container.read(cartProvider);
    expect(cart().qtyOf(id), 0);

    expect(await _scan(tester), everyElement(isTrue));
    await h.settle();
    expect(cart().qtyOf(id), 1);

    // the till menu (Ctrl+K) opens in the root navigator, its search focused
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await h.settle();
    final menuSearch = find.byKey(const Key('pos-menu-search'));
    expect(menuSearch, findsOneWidget);
    expect(await _scan(tester), everyElement(isTrue));
    await h.settle();
    expect(cart().qtyOf(id), 1, reason: 'refused: the receipt does not change behind the window');
    expect(find.text(L.current.posScanRefused), findsOneWidget);
    expect(menuSearch, findsOneWidget, reason: 'the scan Enter did not run a menu entry');
    expect(tester.widget<TextField>(find.descendant(of: menuSearch, matching: find.byType(TextField), matchRoot: true))
        .controller!.text, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await h.settle();
    expect(menuSearch, findsNothing);

    // the quantity window (right click on a product) is refused too
    await tester.pump(const Duration(seconds: 4));
    await tester.tap(find.byType(ProductTile).first, buttons: kSecondaryMouseButton);
    await h.settle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(await _scan(tester), everyElement(isTrue));
    await h.settle();
    expect(cart().qtyOf(id), 1);
    expect(find.text(L.current.posScanRefused), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await h.settle();

    // back on the till: scans add again
    expect(await _scan(tester), everyElement(isTrue));
    await h.settle();
    expect(cart().qtyOf(id), 2);
    await tester.pump(const Duration(seconds: 4));
    await h.finish();
  });
}
