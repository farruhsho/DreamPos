// Till picker behaviour: category navigation (column, ribbon, chips, sheet,
// rail), toolbar (view, Ctrl+T, sort, in stock, exact count), items (add,
// unavailable, weight goods, quantity on right click / long press, photo,
// no shift), scanner focus, the add toast, receipt line photos, paging and
// stable items.
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/core/widgets/product_photo.dart';
import 'package:dreampos/features/pos/pos_providers.dart';
import 'package:dreampos/features/pos/widgets/product_area.dart';
import 'package:dreampos/features/pos/widgets/product_table.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';
import '../../support/png_fixture.dart';
import 'picker_harness.dart';

Finder _tile(Product p) => find.byKey(ValueKey('product-${p.id}'));


String? _focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

/// Frames for dialogs and menus (no pumpAndSettle: the scanner field cursor
/// blinks).
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('category column, ribbon, rail; root lists its subcategories', (tester) async {
    late Category r, c1, c2;
    late Product pr, p1, p2, other;
    final f = (await tester.runAsync(() async {
      final f = await Fixture.create();
      r = await addCategory(f.db, 'Сантехника');
      c1 = await addCategory(f.db, 'Смесители', parentId: r.id);
      c2 = await addCategory(f.db, 'Ванны', parentId: r.id, sort: 1);
      pr = await f.product('Труба', categoryId: r.id);
      p1 = await f.product('Смеситель', categoryId: c1.id);
      p2 = await f.product('Ванна', categoryId: c2.id);
      other = await f.product('Хлеб');
      return f;
    }))!;
    final app = await PickerApp.pump(tester, f, desktop: true);
    expect(find.byKey(const Key('pos-category-column')), findsOneWidget);
    expect(find.byType(ProductTile), findsNWidgets(4));
    expect(find.text('Найдено: 4 товара'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('pos-cat-${r.id}')));
    await settlePicker(tester);
    for (final x in [pr, p1, p2]) {
      expect(_tile(x), findsOneWidget, reason: x.name);
    }
    expect(_tile(other), findsNothing);
    expect(find.byKey(const Key('pos-sub-all')), findsOneWidget);
    expect(find.byKey(ValueKey('pos-sub-${c1.id}')), findsOneWidget);
    expect(find.byKey(ValueKey('pos-sub-${c2.id}')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('pos-picker-title'))).data, 'Сантехника');
    expect(_focusLabel(), 'pos-search');

    await tester.tap(find.byKey(ValueKey('pos-sub-${c1.id}')));
    await settlePicker(tester);
    expect(find.byType(ProductTile), findsOneWidget);
    expect(_tile(p1), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('pos-picker-title'))).data, 'Смесители');
    // the root stays highlighted in the column
    expect(
        find.descendant(
            of: find.byKey(ValueKey('pos-cat-${r.id}')),
            matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.selected == true)),
        findsOneWidget);

    // rail: collapsed and kept
    await tester.tap(find.byKey(const Key('pos-rail-toggle')));
    await settlePicker(tester, 3);
    expect(app.container.read(posPickerRailProvider), PosRail.collapsed);
    expect(tester.getSize(find.byKey(const Key('pos-category-column'))).width, 72);
    final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
    expect(prefs.getString('pos.picker.rail'), 'collapsed');
    expect(_focusLabel(), 'pos-search');
    await app.close();
  });

  testWidgets('strip mode: root chips, subcategory chips and the sheet', (tester) async {
    late Category r, c1;
    final f = (await tester.runAsync(() async {
      final f = await Fixture.create();
      r = await addCategory(f.db, 'Инструмент');
      c1 = await addCategory(f.db, 'Дрели', parentId: r.id);
      await f.product('Дрель', categoryId: c1.id);
      await f.product('Молоток', categoryId: r.id);
      return f;
    }))!;
    final app = await PickerApp.pump(tester, f, size: const Size(700, 900));
    expect(find.byKey(const Key('pos-category-column')), findsNothing);
    await tester.tap(find.text('Инструмент'));
    await settlePicker(tester);
    expect(find.byKey(ValueKey('pos-sub-${c1.id}')), findsOneWidget);
    expect(find.byType(ProductTile), findsNWidgets(2));
    await tester.tap(find.byKey(ValueKey('pos-sub-${c1.id}')));
    await settlePicker(tester);
    expect(find.byType(ProductTile), findsOneWidget);

    await tester.tap(find.byKey(const Key('pos-all-categories')));
    await _frames(tester);
    expect(find.byKey(const Key('pos-category-sheet')), findsOneWidget);
    await tester.tap(find.descendant(of: find.byKey(const Key('pos-category-sheet')), matching: find.text('Все товары')));
    await _frames(tester);
    await settlePicker(tester);
    expect(find.byKey(const Key('pos-category-sheet')), findsNothing);
    expect(find.byType(ProductTile), findsNWidgets(2));
    await app.close();
  });

  testWidgets('toolbar: views, Ctrl+T, sort, in stock, exact count', (tester) async {
    late Product cheap, dear, out;
    final f = (await tester.runAsync(() async {
      final f = await Fixture.create();
      cheap = await f.product('Аа дешёвый', price: 1000);
      dear = await f.product('Бб дорогой', price: 9000);
      out = await f.product('Вв нет', price: 5000, stock: 0);
      return f;
    }))!;
    final app = await PickerApp.pump(tester, f, desktop: true);
    expect(find.text('Найдено: 3 товара'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pos-view-list')));
    await settlePicker(tester, 3);
    expect(find.byType(ProductListRow), findsNWidgets(3));
    await tester.tap(find.byKey(const Key('pos-view-table')));
    await settlePicker(tester, 3);
    expect(find.byType(PickerTable), findsOneWidget);
    expect(find.byType(ProductTableRow), findsNWidgets(3));
    final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
    expect(prefs.getString('pos.picker.view'), 'table');
    expect(_focusLabel(), 'pos-search');

    // Ctrl+T: table -> grid -> table
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settlePicker(tester, 3);
    expect(find.byType(ProductTile), findsNWidgets(3));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settlePicker(tester, 3);
    expect(find.byType(PickerTable), findsOneWidget);
    await tester.tap(find.byKey(const Key('pos-view-grid')));
    await settlePicker(tester, 3);

    // sort: most expensive first
    await tester.tap(find.byKey(const Key('pos-sort')));
    await _frames(tester);
    await tester.tap(find.byKey(const Key('pos-sort-priceDesc')).last);
    await _frames(tester);
    await settlePicker(tester);
    expect(tester.getTopLeft(_tile(dear)).dx, lessThan(tester.getTopLeft(_tile(out)).dx));
    expect(tester.getTopLeft(_tile(out)).dx, lessThan(tester.getTopLeft(_tile(cheap)).dx));
    expect(prefs.getString('pos.picker.sort'), 'priceDesc');

    // in stock hides the product that is out
    await tester.tap(find.byKey(const Key('pos-in-stock')));
    await settlePicker(tester);
    expect(_tile(out), findsNothing);
    expect(find.text('Найдено: 2 товара'), findsOneWidget);
    await app.close();
  });

  testWidgets('a table too narrow for its columns shows the list, and comes back', (tester) async {
    SharedPreferences.setMockInitialValues({'pos.picker.view': 'table'});
    final f = (await tester.runAsync(() async {
      final f = await Fixture.create();
      await f.product('Хлеб');
      await f.product('Молоко');
      return f;
    }))!;
    // phone: the saved table is shown as the list (no overflow), the table
    // segment is disabled, the choice is kept
    final app = await PickerApp.pump(tester, f, size: const Size(390, 844));
    expect(find.byType(PickerTable), findsNothing);
    expect(find.byType(ProductListRow), findsNWidgets(2));
    await tester.tap(find.byKey(const Key('pos-view-table')), warnIfMissed: false);
    await settlePicker(tester, 3);
    expect(find.byType(PickerTable), findsNothing);
    expect(app.container.read(posPickerViewProvider), PosPickerView.table);
    // a wide window shows the table again
    await app.resize(const Size(1400, 900));
    expect(find.byType(PickerTable), findsOneWidget);
    expect(find.byType(ProductTableRow), findsNWidgets(2));
    await app.close();
  });

  testWidgets('card anatomy: SKU placeholder, unit on every price, plain name sort, labelled arrows', (tester) async {
    late Category r;
    final f = (await tester.runAsync(() async {
      final f = await Fixture.create();
      final fav = await f.product('Яблоко', price: 1000);
      await (f.db.update(f.db.products)..where((p) => p.id.equals(fav.id)))
          .write(const ProductsCompanion(isFavorite: Value(true)));
      await f.product('Арбуз', price: 2000);
      r = await addCategory(f.db, 'Сантехника');
      for (var i = 0; i < 14; i++) {
        await addCategory(f.db, 'Подкатегория $i', parentId: r.id, sort: i);
      }
      return f;
    }))!;
    final app = await PickerApp.pump(tester, f, desktop: true);
    expect(find.text('Артикул не указан'), findsNWidgets(2));
    expect(find.textContaining('/ шт'), findsNWidgets(2));
    // «По названию А–Я» is alphabetical: a favourite is not put first
    final tiles = find.byType(ProductTile);
    final first = tester.widget<ProductTile>(tiles.first).product.name;
    expect(first, 'Арбуз');

    // the ribbon arrows carry a label (tooltip and semantics)
    await tester.tap(find.byKey(ValueKey('pos-cat-${r.id}')));
    await settlePicker(tester);
    expect(find.byTooltip('Следующие категории'), findsOneWidget);
    await app.close();
  });

  testWidgets('Ctrl+T is ignored while another text field is edited', (tester) async {
    final f = (await tester.runAsync(() async {
      final f = await Fixture.create();
      await f.product('Хлеб');
      return f;
    }))!;
    final app = await PickerApp.pump(tester, f, desktop: true);
    final other = FocusNode();
    addTearDown(other.dispose);
    // a dialog field (customer search and the like) has the focus
    showDialog<void>(
      context: tester.element(find.byType(ProductTile)),
      builder: (_) => Dialog(child: TextField(focusNode: other, autofocus: true)),
    );
    await _frames(tester);
    expect(other.hasFocus, isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(app.container.read(posPickerViewProvider), PosPickerView.grid);
    await app.close();
  });

  testWidgets('items: add, again, unavailable, weight goods, quantity first', (tester) async {
    late Product bread, out, cheese;
    final f = (await tester.runAsync(() async {
      final f = await Fixture.create();
      bread = await f.product('Хлеб', price: 4000);
      out = await f.product('Сок', stock: 0);
      cheese = await f.product('Сыр весовой', price: 80000);
      await (f.db.update(f.db.products)..where((t) => t.id.equals(cheese.id)))
          .write(const ProductsCompanion(unit: Value('kg')));
      return f;
    }))!;
    final app = await PickerApp.pump(tester, f, desktop: true);
    CartState cart() => app.container.read(cartProvider);
    expect(find.descendant(of: _tile(cheese), matching: find.text('Взвесить')), findsOneWidget);
    expect(find.descendant(of: _tile(out), matching: find.text('Нет в наличии')), findsWidgets);
    expect(find.descendant(of: _tile(bread), matching: find.text('Нет фото')), findsOneWidget);

    await tester.tap(_tile(bread));
    await settlePicker(tester);
    expect(cart().qtyOf(bread.id), 1);
    expect(find.byKey(Key('qty-${bread.id}')), findsOneWidget);
    expect(find.descendant(of: _tile(bread), matching: find.textContaining('ещё +1')), findsOneWidget);
    expect(find.text('Добавлено: Хлеб'), findsOneWidget, reason: 'the add toast');
    expect(_focusLabel(), 'pos-search');
    await tester.tap(_tile(bread));
    await settlePicker(tester);
    expect(cart().qtyOf(bread.id), 2);

    // out of stock, negative stock not allowed: nothing is added
    await tester.tap(_tile(out));
    await settlePicker(tester);
    expect(cart().qtyOf(out.id), 0);
    // the store allows negative stock: it is added
    await tester.runAsync(() => f.db.setSetting('allow_negative_stock', '1'));
    await settlePicker(tester);
    await tester.tap(_tile(out));
    await settlePicker(tester);
    expect(cart().qtyOf(out.id), 1);

    // weight goods ask the weight
    await tester.tap(_tile(cheese));
    await _frames(tester);
    await tester.enterText(find.byType(TextField).last, '0,75');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _frames(tester);
    await settlePicker(tester);
    expect(cart().qtyOf(cheese.id), 0.75);

    // right click asks the quantity first
    await tester.tap(_tile(bread), buttons: kSecondaryMouseButton);
    await _frames(tester);
    await tester.enterText(find.byType(TextField).last, '5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _frames(tester);
    await settlePicker(tester);
    expect(cart().qtyOf(bread.id), 7);

    // long press too; cancelling adds nothing
    await tester.longPress(_tile(bread));
    await _frames(tester);
    expect(find.byType(Dialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _frames(tester);
    await settlePicker(tester);
    expect(cart().qtyOf(bread.id), 7);
    expect(_focusLabel(), 'pos-search');

    // a scan adds without a toast
    await tester.pump(const Duration(seconds: 3));
    await tester.runAsync(() => (f.db.update(f.db.products)..where((t) => t.id.equals(bread.id)))
        .write(const ProductsCompanion(barcode: Value('4780000000011'))));
    await tester.enterText(find.byKey(const Key('pos-search')), '4780000000011');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settlePicker(tester);
    expect(cart().qtyOf(bread.id), 8);
    expect(find.text('Добавлено: Хлеб'), findsNothing);

    // receipt lines show the product photo (placeholder here)
    expect(find.byKey(Key('cart-thumb-${bread.id}')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await app.close();
  });

  testWidgets('no open shift: adding works, paying does not', (tester) async {
    late Product bread;
    final f = (await tester.runAsync(() async {
      final db = memoryDb();
      final fx = Fixture(db);
      fx.owner = await AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
      bread = await fx.product('Хлеб');
      return fx;
    }))!;
    final app = await PickerApp.pump(tester, f, desktop: true);
    expect(find.byKey(const Key('pos-open-shift')), findsOneWidget);
    await tester.tap(_tile(bread));
    await settlePicker(tester);
    expect(app.container.read(cartProvider).qtyOf(bread.id), 1);
    final pay = tester.widget<FilledButton>(find.byKey(const Key('pos-pay')));
    expect(pay.onPressed, isNull);
    await tester.pump(const Duration(seconds: 3));
    await app.close();
  });

  testWidgets('paging, exact count, stable items, photo decode size', (tester) async {
    final products = <Product>[];
    late Category cat;
    final f = (await tester.runAsync(() async {
      final f = await Fixture.create();
      cat = await addCategory(f.db, 'Половина');
      for (var i = 0; i < 600; i++) {
        products.add(await f.product('Товар ${i.toString().padLeft(3, '0')}', categoryId: i.isEven ? cat.id : null));
      }
      return f;
    }))!;
    final app = await PickerApp.pump(tester, f, desktop: true);
    await tester.runAsync(() async {
      final dir = app.photos;
      await File(p.join(dir.path, '${products.first.id}.png')).writeAsBytes(makeTestPng(400, 300));
    });
    await tester.runAsync(() => app.container.read(productPhotosProvider.notifier).reload());
    await settlePicker(tester);
    expect(find.text('Найдено: 600 товаров'), findsOneWidget);

    // the photo is decoded at the card size, not at 400 px
    final img = tester.widget<Image>(
        find.descendant(of: _tile(products.first), matching: find.byKey(const ValueKey('product-photo-image'))));
    expect(img.image, isA<ResizeImage>());
    expect((img.image as ResizeImage).width, lessThanOrEqualTo(DdProductPhoto.maxDecodeWidth));
    expect((img.image as ResizeImage).width, lessThan(400), reason: 'a ~220 px card at DPR 1');

    // an add rebuilds that item only: the others keep their state
    final secondState = tester.state(find.descendant(of: _tile(products[1]), matching: find.byType(ProductTile)));
    await tester.tap(_tile(products.first));
    await settlePicker(tester);
    expect(tester.state(find.descendant(of: _tile(products[1]), matching: find.byType(ProductTile))),
        same(secondState));

    // scrolling to the end loads the next page
    final scroll = find.descendant(of: find.byKey(const Key('pos-picker-scroll')), matching: find.byType(Scrollable)).first;
    // drags pump fake time only: let each page query finish between drags;
    // the grid grows a page (240) at a time
    final counts = <int>{tester.widget<SliverGrid>(find.byType(SliverGrid)).delegate.estimatedChildCount!};
    for (var i = 0; i < 120 && find.text('Товар 599').evaluate().isEmpty; i++) {
      await tester.drag(scroll, const Offset(0, -1500));
      await tester.pump();
      counts.add(tester.widget<SliverGrid>(find.byType(SliverGrid)).delegate.estimatedChildCount!);
      await settlePicker(tester, 2);
    }
    expect(counts, containsAllInOrder([240, 480, 600]));
    expect(find.text('Товар 599'), findsOneWidget, reason: 'all pages loaded');
    expect(find.byKey(const Key('pos-shown-of')), findsNothing);

    // a category change keeps the old items until the new ones arrive
    await tester.drag(scroll, const Offset(0, 100000));
    await settlePicker(tester, 3);
    await tester.tap(find.byKey(ValueKey('pos-cat-${cat.id}')));
    await tester.pump();
    expect(find.byType(ProductTile), findsWidgets, reason: 'no blank grid while loading');
    expect(find.byKey(const Key('pos-picker-progress')), findsOneWidget);
    await settlePicker(tester);
    expect(find.text('Найдено: 300 товаров'), findsOneWidget);
    expect(find.byKey(const Key('pos-picker-progress')), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await app.close();
  });
}
