// Till picker layout: column counts, layout modes, the category tree, the
// add button rule, the photo decode size, and no overflow at the target
// window sizes, text scale 1.3, ru and uz.
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/design/design.dart';
import 'package:dreampos/core/widgets/product_photo.dart';
import 'package:dreampos/features/pos/pos_providers.dart';
import 'package:dreampos/features/pos/widgets/category_nav.dart';
import 'package:dreampos/features/pos/widgets/picker_toolbar.dart';
import 'package:dreampos/features/pos/widgets/product_area.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';
import 'picker_harness.dart';

Category _cat(String id, String name, {String? parent, int sort = 0}) => Category(
      id: id,
      name: name,
      parentId: parent,
      color: 0xFF2563EB,
      sortOrder: sort,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

Product _product({
  bool trackStock = true,
  bool allowNegative = false,
  double stock = 5,
  String unit = 'pcs',
}) =>
    Product(
      id: 'p',
      name: 'P',
      unit: unit,
      price: 1000,
      costPrice: 0,
      vatPercent: 0,
      trackStock: trackStock,
      allowNegativeStock: allowNegative,
      stockQty: stock,
      minStock: 0,
      warrantyMonths: 0,
      isActive: true,
      isFavorite: false,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('columns', () {
    // (window, A, W, columns): the category column is 132 wide (72 as a rail)
    const table = [
      ('1920x1080', 1500.0, 1336.0, 6),
      ('1366x768', 946.0, 782.0, 4),
      ('1280x800', 860.0, 696.0, 3),
      ('1280x800 rail', 860.0, 756.0, 4),
      ('1024x768', 604.0, 572.0, 3),
      ('800x1280', 800.0, 636.0, 3),
      ('390x844', 390.0, 358.0, 2),
      ('360x640', 360.0, 328.0, 2),
    ];
    for (final (name, a, w, cols) in table) {
      test('$name: $cols columns', () => expect(PickerLayout.columnsFor(w, a), cols));
    }

    test('modes', () {
      expect(PickerLayout.of(946, 712).mode, PickerMode.column);
      expect(PickerLayout.of(946, 712).short, isTrue, reason: '1366x768 in the app shell');
      expect(PickerLayout.of(1500, 1024).short, isFalse);
      expect(PickerLayout.of(604, 712).mode, PickerMode.strip);
      expect(PickerLayout.of(390, 788).mode, PickerMode.phone);
      expect(PickerLayout.of(390, 788).forceList, isFalse);
      expect(PickerLayout.of(320, 500).forceList, isTrue);
      expect(PickerLayout.of(946, 712).gap, 14);
      expect(PickerLayout.of(604, 712).gap, 12);
    });
  });

  group('category tree', () {
    test('roots, children and descendants', () {
      final t = PosCategoryTree([
        _cat('r', 'Root'),
        _cat('c1', 'Child 1', parent: 'r'),
        _cat('c2', 'Child 2', parent: 'r', sort: 1),
        _cat('g', 'Grandchild', parent: 'c1'),
      ]);
      expect(t.roots.map((c) => c.id), ['r']);
      expect(t.childrenOf('r').map((c) => c.id), ['c1', 'c2']);
      expect(t.descendantsOf('r'), {'c1', 'c2', 'g'});
      expect(t.rootOf('g')!.id, 'r');
      expect(t.parentOf('c1')!.id, 'r');
    });

    test('a parent cycle terminates and an orphan becomes a root', () {
      final t = PosCategoryTree([
        _cat('a', 'A', parent: 'b'),
        _cat('b', 'B', parent: 'a'),
        _cat('o', 'Orphan', parent: 'deleted'),
        _cat('s', 'Self', parent: 's'),
      ]);
      expect(t.roots.map((c) => c.id).toSet(), {'a', 'o', 's'});
      expect(t.descendantsOf('a'), {'b'});
      expect(t.descendantsOf('b'), isEmpty);
      expect(t.rootOf('b')!.id, 'a');
    });

    test('the column fits the longest word, within 132..168', () {
      const style = TextStyle(fontSize: 12);
      expect(posCategoryColumnWidth(['Чай'], style, TextScaler.noScaling), DdSizesTokens.pickCategoryColumn);
      final long = posCategoryColumnWidth(['Электроинструменты'], style, TextScaler.noScaling);
      expect(long, greaterThan(DdSizesTokens.pickCategoryColumn));
      expect(long, lessThanOrEqualTo(DdSizesTokens.pickCategoryColumnMax));
      expect(posCategoryColumnWidth(['Сверхдлиннаякатегориябезпробелов'], style, TextScaler.noScaling),
          DdSizesTokens.pickCategoryColumnMax);
    });
  });

  test('button state follows the checkout stock rule', () {
    PickerButtonState s(Product p, {double inCart = 0, bool global = false, bool busy = false}) =>
        pickerButtonState(p, inCart, negativeAllowedGlobally: global, busy: busy);
    expect(s(_product()), PickerButtonState.add);
    expect(s(_product(stock: 0)), PickerButtonState.unavailable);
    expect(s(_product(stock: -1)), PickerButtonState.unavailable);
    expect(s(_product(stock: 0), global: true), PickerButtonState.add);
    expect(s(_product(stock: 0, allowNegative: true)), PickerButtonState.add);
    expect(s(_product(stock: 0, trackStock: false)), PickerButtonState.add);
    expect(s(_product(stock: 0), inCart: 1), PickerButtonState.inCart);
    expect(s(_product(unit: 'kg')), PickerButtonState.addWeight);
    expect(s(_product(unit: 'kg'), inCart: 0.5), PickerButtonState.inCart);
    expect(s(_product(), busy: true), PickerButtonState.busy);
  });

  test('photo decode width: device pixels, 64..400, multiples of 32', () {
    expect(productPhotoDecodeWidth(185, 1.25), 256);
    expect(productPhotoDecodeWidth(48, 1), 64);
    expect(productPhotoDecodeWidth(48, 2), 96);
    expect(productPhotoDecodeWidth(900, 2), 400);
    expect(productPhotoDecodeWidth(double.infinity, 1), 400);
  });

  test('card height grows with the text scale', () {
    expect(ProductGrid.tileExtent(180), DdSizesTokens.pickCardHeight);
    expect(ProductGrid.tileExtent(180, phone: true), DdSizesTokens.pickCardHeightPhone);
    expect(ProductGrid.tileExtent(180, textScaler: const TextScaler.linear(1.3)),
        greaterThan(DdSizesTokens.pickCardHeight + 20));
  });

  group('no overflow', () {
    // (size, keyboard inset): the till without the app shell
    const sizes = [
      (Size(1920, 1080), 0.0),
      (Size(1366, 768), 0.0),
      (Size(1280, 800), 0.0),
      (Size(1024, 768), 0.0),
      (Size(800, 1280), 0.0),
      (Size(390, 844), 0.0),
      (Size(390, 844), 300.0),
      (Size(360, 640), 0.0),
      (Size(320, 568), 0.0),
    ];
    for (final lang in ['ru', 'uz']) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('$lang, text ×$scale', (tester) async {
          L.setCurrent(lang);
          addTearDown(L.reset);
          final f = (await tester.runAsync(() async {
            final f = await Fixture.create();
            final root = await addCategory(f.db, 'Santexnika jihozlari va elektroinstrumentlar');
            await addCategory(f.db, 'Электроинструменты аккумуляторные', parentId: root.id);
            await f.product('Дрель-шуруповёрт аккумуляторная профессиональная 18 В', stock: 3, categoryId: root.id);
            await f.product('Хлеб', price: 4000, stock: 0);
            await f.product('Сыр', stock: 2);
            return f;
          }))!;
          final app = await PickerApp.pump(tester, f, size: sizes.first.$1, textScale: scale, desktop: true);
          for (final (size, keyboard) in sizes) {
            tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
            await app.resize(size);
            final a = size.width >= 900 ? size.width - DdSizesTokens.cartWidth : size.width;
            expect(tester.takeException(), isNull, reason: '$size kb $keyboard');
            expect(find.byKey(const Key('pos-category-column')), a >= 760 ? findsOneWidget : findsNothing,
                reason: '$size');
            if (size.width == 320) {
              expect(find.byType(ProductListRow), findsWidgets, reason: 'list only at 320');
              expect(find.byType(ProductTile), findsNothing);
            }
          }
          tester.view.resetViewInsets();
          await app.close();
        });
      }
    }
  });

  testWidgets('short window: the title is in the toolbar row', (tester) async {
    final f = (await tester.runAsync(() async {
      final f = await Fixture.create();
      await f.product('Хлеб');
      return f;
    }))!;
    final app = await PickerApp.pump(tester, f, size: const Size(1366, 712), desktop: true);
    expect(find.descendant(of: find.byType(PickerToolbar), matching: find.byKey(const Key('pos-picker-title'))),
        findsOneWidget);
    await app.resize(const Size(1440, 1024));
    expect(find.descendant(of: find.byType(PickerToolbar), matching: find.byKey(const Key('pos-picker-title'))),
        findsNothing);
    expect(find.byKey(const Key('pos-picker-title')), findsOneWidget);
    await app.close();
  });
}
