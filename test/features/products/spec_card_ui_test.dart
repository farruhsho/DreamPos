// «Печать характеристик» and «Не заполнено» in the catalog: the button on
// the product card, the multi-select action, the editor's phone template,
// and the filter with its counts and row marks (ru and uz, 390 / 1440).
import 'dart:typed_data';

import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/catalog/product_widgets.dart';
import 'package:dreampos/features/catalog/products_screen.dart';
import 'package:dreampos/features/catalog/spec_card_dialog.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart';
import 'package:dreampos/modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/dd_finders.dart';
import '../reports/pump_helpers.dart' show LoggedInSession;

/// PDFs sent to the printer / the preview by the dialog.
class _Sink {
  final printed = <Uint8List>[];
  final previewed = <Uint8List>[];
  SpecCardOutput get output => SpecCardOutput(
        print: (bytes, _) async => printed.add(bytes),
        preview: (_, bytes, _) async => previewed.add(bytes),
      );
}

int _pages(Uint8List pdf) => RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(pdf)).length;

Widget _app(AppDatabase db, User user, _Sink sink, {bool phoneShop = false}) => ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sessionProvider.overrideWith(() => LoggedInSession(user)),
        specCardOutputProvider.overrideWithValue(sink.output),
        // no photo folder in tests
        productPhotoDirProvider.overrideWithValue(() async => throw UnsupportedError('no photos')),
        // a phone shop: «Шаблон телефона» in the editor
        phoneShopProvider.overrideWithValue(phoneShop),
      ],
      child: const MaterialApp(home: ProductsScreen()),
    );

Future<void> _settle(WidgetTester tester, {int rounds = 10}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Waits (real time) until [done] holds: the PDF is built off the fake clock.
Future<void> _waitFor(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await _settle(tester, rounds: 4);
}

Future<void> _dispose(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 100));
}

void _size(WidgetTester tester, Size s) {
  tester.view.physicalSize = s;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Owner, a phone with specs, a case without cost and barcode, one below cost.
Future<(AppDatabase, User)> _seed() async {
  final db = memoryDb();
  final owner = await AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
  final repo = ProductsRepo(db);
  final cat = await repo.saveCategory(name: 'Телефоны', color: categoryPalette[1]);
  await repo.saveProduct(
      ProductDraft(
          name: 'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный',
          price: 12990000,
          costPrice: 11000000,
          wholesalePrice: 12500000,
          barcode: '4006381333931',
          categoryId: cat,
          warrantyMonths: 12,
          description: 'Экран: 6,1" OLED\nПроцессор: A16 Bionic'),
      userId: owner.id);
  await repo.saveProduct(ProductDraft(name: 'Чехол прозрачный', price: 99000), userId: owner.id);
  await repo.saveProduct(
      ProductDraft(name: 'Galaxy A15', price: 1500000, costPrice: 1700000, barcode: 'SM-A155', categoryId: cat),
      userId: owner.id);
  return (db, owner);
}

void main() {
  testWidgets('product card: «Печать характеристик» opens the options, prints one PDF page', (tester) async {
    _size(tester, const Size(1440, 900));
    final (db, owner) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    final sink = _Sink();
    await tester.pumpWidget(_app(db, owner, sink));
    await _settle(tester);

    await tester.tap(find.text('iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный'));
    await _settle(tester);
    // the description reads as a table on the card too
    expect(find.text('Процессор'), findsOneWidget);
    expect(find.text('A16 Bionic'), findsOneWidget);
    final button = find.byKey(const ValueKey('product-spec-card'));
    // a labelled button where it fits, an icon with the same tooltip else
    expect(button, findsOneWidget);
    await tester.tap(button);
    await _settle(tester);

    expect(find.text('Карточка для витрины: фото, характеристики, цена и штрихкод.'), findsOneWidget);
    expect(find.byKey(const ValueKey('spec-card-wholesale')), findsOneWidget, reason: 'the phone has a wholesale price');
    expect(find.text('Товаров: 1 · листов: 1'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-card-format-a4')));
    await _settle(tester, rounds: 2);
    await tester.tap(find.byKey(const ValueKey('spec-card-preview')));
    await _waitFor(tester, () => sink.previewed.isNotEmpty);
    expect(sink.previewed, hasLength(1));
    expect(_pages(sink.previewed.single), 1);
    expect(find.text('Печать характеристик'), findsWidgets, reason: 'the dialog stays after a preview');

    await tester.tap(find.byKey(const ValueKey('spec-card-print')));
    await _waitFor(tester, () => sink.printed.isNotEmpty);
    expect(sink.printed, hasLength(1));
    expect(String.fromCharCodes(sink.printed.single.take(5)), '%PDF-');
    expect(find.text('Товаров: 1 · листов: 1'), findsNothing, reason: 'printing closes the dialog');
    await _dispose(tester);
  });

  testWidgets('multi-select «Печать характеристик»: the selected products in one PDF', (tester) async {
    _size(tester, const Size(1440, 900));
    final (db, owner) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    final sink = _Sink();
    await tester.pumpWidget(_app(db, owner, sink));
    await _settle(tester);

    await tester.longPress(find.text('Чехол прозрачный'));
    await _settle(tester);
    await tester.tap(find.text('Galaxy A15'));
    await _settle(tester);
    expect(find.text('Выбрано: 2'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Печать характеристик'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('spec-card-wholesale')), findsNothing, reason: 'no wholesale prices');
    expect(find.text('Товаров: 2 · листов: 1'), findsOneWidget, reason: 'several products: four A6 cards per sheet');
    await tester.tap(find.byKey(const ValueKey('spec-card-format-a5')));
    await _settle(tester, rounds: 2);
    expect(find.text('Товаров: 2 · листов: 2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('spec-card-print')));
    await _waitFor(tester, () => sink.printed.isNotEmpty);
    expect(_pages(sink.printed.single), 2, reason: 'one A5 card per page');
    await _dispose(tester);
  });

  testWidgets('phone: the bulk action is in the overflow menu, the card button is an icon', (tester) async {
    _size(tester, const Size(390, 844));
    final (db, owner) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    final sink = _Sink();
    await tester.pumpWidget(_app(db, owner, sink));
    await _settle(tester);
    await tester.longPress(find.text('Galaxy A15'));
    await _settle(tester);
    await tester.tap(find.byTooltip('Действия'));
    await _settle(tester);
    await tester.tap(find.text('Печать характеристик'));
    await _settle(tester);
    expect(find.text('Товаров: 1 · листов: 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Отмена'));
    await _settle(tester);
    await tester.tap(find.byTooltip('Отменить выбор (Esc)'));
    await _settle(tester);

    await tester.tap(find.text('Galaxy A15'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('product-spec-card')), findsOneWidget);
    expect(find.byTooltip('Печать характеристик'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the footer fits 390 px');
    await _dispose(tester);
  });

  testWidgets('editor: the description hint and «Шаблон телефона» append keys without overwriting',
      (tester) async {
    _size(tester, const Size(1440, 900));
    final (db, owner) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    await tester.pumpWidget(_app(db, owner, _Sink(), phoneShop: true));
    await _settle(tester);
    await tester.tap(find.text('Новый товар').first);
    await _settle(tester);
    expect(find.text('Строки «Ключ: значение» печатаются таблицей в карточке характеристик.'), findsOneWidget);
    final desc = ddField('Описание');
    await tester.enterText(desc, 'Новый, запечатан.\nЭкран: 6,1"');
    await tester.pump();
    final chip = find.byKey(const ValueKey('desc-phone-template'));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pump();
    String text() => tester.widget<TextField>(desc).controller!.text;
    expect(text(),
        'Новый, запечатан.\nЭкран: 6,1"\nПроцессор: \nОсновная камера: \nФронтальная камера: \nАккумулятор: \nSIM: \nОС: ');
    final selection = tester.widget<TextField>(desc).controller!.selection;
    expect(text().substring(0, selection.baseOffset), 'Новый, запечатан.\nЭкран: 6,1"\nПроцессор: ');
    await tester.tap(chip);
    await tester.pump();
    expect('Процессор'.allMatches(text()).length, 1, reason: 'a second tap adds nothing');

    // A phone shop: the new product opens as a phone (the name is the model).
    await tester.enterText(ddField('Модель *'), 'Redmi 13');
    await tester.enterText(ddField('Розничная цена *'), '2190000');
    await tester.tap(find.text('Создать товар'));
    await _settle(tester);
    final saved = (await tester.runAsync(() => ProductsRepo(db).listProducts(const ProductQuery(search: 'Redmi', limit: 0))))!;
    expect(saved.single.description, contains('Процессор: '));
    await _dispose(tester);
  });

  for (final lang in ['ru', 'uz']) {
    for (final size in const [Size(1440, 900), Size(390, 844)]) {
      testWidgets('«Не заполнено»: counts in the menu, the filtered list and the row marks '
          '($lang, ${size.width.toInt()}px)', (tester) async {
        _size(tester, size);
        L.current = L.of(lang);
        final l = L.current;
        final (db, owner) = (await tester.runAsync(_seed))!;
        addTearDown(db.close);
        await tester.pumpWidget(_app(db, owner, _Sink()));
        await _settle(tester);

        final chip = find.byKey(const ValueKey('products-gap-filter'));
        await tester.ensureVisible(chip);
        await tester.pump();
        await tester.tap(chip);
        await _settle(tester, rounds: 3);
        String countOf(ProductGap g) => tester
            .widget<Text>(find.descendant(
                of: find.byKey(ValueKey('products-gap-${g.name}')),
                matching: find.byWidgetPredicate((w) => w is Text && RegExp(r'^\d+$').hasMatch(w.data ?? ''))))
            .data!;
        expect(countOf(ProductGap.noCost), '1');
        expect(countOf(ProductGap.belowCost), '1');
        expect(countOf(ProductGap.noPrice), '0');
        expect(countOf(ProductGap.noBarcode), '1');
        expect(countOf(ProductGap.noCategory), '1');
        expect(countOf(ProductGap.noPhoto), '3');
        await tester.tap(find.byKey(const ValueKey('products-gap-belowCost')));
        await _settle(tester);

        expect(find.byType(ProductRow), findsOneWidget);
        expect(find.text('Galaxy A15'), findsOneWidget);
        expect(find.text(l.prodGapBelowCost), findsWidgets, reason: 'the chip names the gap');
        final mark = find.byWidgetPredicate((w) => w is Row && w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('product-gaps-'));
        expect(mark, findsOneWidget);
        expect(
            find.descendant(of: mark, matching: find.text('${l.prodGapBelowCost} · ${l.prodGapNoPhoto}')),
            findsOneWidget);
        expect(tester.takeException(), isNull);

        // reset clears the gap too
        await tester.ensureVisible(find.text(l.commonReset));
        await tester.pump();
        await tester.tap(find.text(l.commonReset));
        await _settle(tester);
        expect(find.byType(ProductRow), findsNWidgets(3));
        expect(mark, findsNothing);
        await _dispose(tester);
      });
    }
  }

  testWidgets('a cashier is not offered the cost gaps', (tester) async {
    _size(tester, const Size(1440, 900));
    final (db, _) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    final cashier =
        (await tester.runAsync(() => AuthService(db).createUser(name: 'Cashier', role: Role.cashier, pin: '1357')))!;
    await tester.pumpWidget(_app(db, cashier, _Sink()));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('products-gap-filter')));
    await _settle(tester, rounds: 3);
    expect(find.byKey(const ValueKey('products-gap-noCost')), findsNothing);
    expect(find.byKey(const ValueKey('products-gap-belowCost')), findsNothing);
    expect(find.byKey(const ValueKey('products-gap-noBarcode')), findsOneWidget);
    await _dispose(tester);
  });
}
