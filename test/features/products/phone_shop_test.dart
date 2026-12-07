// «Магазин телефонов» on the till and «Добавить вариант» (the owner,
// 2026-12-05): the phone features only where the platform owner switched
// them on for the store (phoneShopProvider ← the subscription's
// `phone_shop`). Without it the product editor has no phone switch, no
// «Шаблон телефона» and no row / card «Добавить вариант»; a phone named by
// the chips earlier still opens with its chips. «Добавить вариант» opens
// the editor as a copy of the model with the chips on (focus on the
// memory), barcode / SKU / stock empty and the price kept; another memory is
// not a «похожий товар», the same one is. In a phone shop every new product
// starts as a phone (the owner, 2026-12-07): the switch turned off is for
// that product only, and a flag that arrives after the editor opened shows
// the switch and the chips.
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/design/design.dart' show DdSwitch;
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/catalog/product_detail.dart';
import 'package:dreampos/features/catalog/products_screen.dart';
import 'package:dreampos/features/catalog/spec_card_dialog.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart';
import 'package:dreampos/modules/m22_data/application/subscription_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';
import '../../support/dd_finders.dart';
import '../reports/pump_helpers.dart' show LoggedInSession;

const _phone = 'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный';

final _now = DateTime.utc(2026, 12, 5, 9);

/// The till's state of a store on the pilot tariff, with or without the
/// platform owner's «Магазин телефонов».
SubscriptionState _sub({required bool phoneShop}) => SubscriptionState.of(
    CachedSubscription(
        storeId: 'st',
        subscription: StoreSubscription(tariff: Tariff.pilot, features: {if (phoneShop) SubFeature.phoneShop: true}),
        fetchedAt: _now),
    storeId: 'st',
    now: _now);

Widget _app(AppDatabase db, User user, {required bool phoneShop, bool late = false}) => ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sessionProvider.overrideWith(() => LoggedInSession(user)),
        specCardOutputProvider.overrideWithValue(
            SpecCardOutput(print: (_, _) async {}, preview: (_, _, _) async {})),
        productPhotoDirProvider.overrideWithValue(() async => throw UnsupportedError('no photos')),
        // the whole chain: the subscription → phoneShopProvider
        if (late)
          subscriptionProvider.overrideWith((ref) => _sub(phoneShop: ref.watch(_lateFlag)))
        else
          subscriptionProvider.overrideWithValue(_sub(phoneShop: phoneShop)),
      ],
      child: const MaterialApp(home: ProductsScreen()),
    );

/// «Магазин телефонов» still being read when the screen opens: off until
/// the test sets it.
class _LateFlag extends Notifier<bool> {
  @override
  bool build() => false;
  void arrive() => state = true;
}

final _lateFlag = NotifierProvider<_LateFlag, bool>(_LateFlag.new);

Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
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

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await _settle(tester);
}

/// Owner, a phone named by the chips (with barcode, SKU, stock), a phone
/// named by hand.
Future<(AppDatabase, User, Product)> _seed() async {
  SharedPreferences.setMockInitialValues({});
  final db = memoryDb();
  final owner = await AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
  final repo = ProductsRepo(db);
  final cat = await repo.saveCategory(name: 'Телефоны', color: categoryPalette[1]);
  final id = await repo.saveProduct(
      ProductDraft(
          name: _phone,
          price: 12990000,
          costPrice: 11000000,
          barcode: '4006381333931',
          sku: 'IP15-128',
          categoryId: cat,
          warrantyMonths: 12,
          initialStock: 3,
          description: 'Экран: 6,1" OLED'),
      userId: owner.id);
  await repo.saveProduct(ProductDraft(name: 'Galaxy A15 128Gb', price: 1500000, categoryId: cat), userId: owner.id);
  final p = (await repo.byIds({id})).single;
  return (db, owner, p);
}

Finder _input(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText)).first;

String _text(WidgetTester tester, Finder field) => tester.widget<TextField>(field).controller!.text;

void main() {
  test('phoneShopProvider follows the store subscription, in dev / test builds too', () {
    bool of(SubscriptionState s) {
      final c = ProviderContainer(overrides: [subscriptionProvider.overrideWithValue(s)]);
      addTearDown(c.dispose);
      return c.read(phoneShopProvider);
    }

    expect(of(SubscriptionState.none), isFalse, reason: 'no document («Пилот»): off');
    expect(of(_sub(phoneShop: false)), isFalse, reason: "not in the pilot's «everything»");
    expect(of(_sub(phoneShop: true)), isTrue);
  });

  testWidgets('without «Магазин телефонов»: no phone switch, template or variant; a chips name keeps its chips',
      (tester) async {
    _size(tester, const Size(1440, 900));
    final (db, owner, _) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    await tester.pumpWidget(_app(db, owner, phoneShop: false));
    await _settle(tester);

    // No row menus.
    expect(find.byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('product-row-menu-')),
        findsNothing);

    // A new product: no phone switch (the «phone shop» memory of the last
    // product is not applied either), no «Шаблон телефона».
    await tester.tap(find.text('Новый товар').first);
    await _settle(tester);
    expect(find.byKey(const ValueKey('phone-specs-switch')), findsNothing);
    expect(find.byKey(const ValueKey('phone-specs')), findsNothing);
    expect(find.byKey(const ValueKey('desc-phone-template')), findsNothing);
    await tester.tap(find.text('Отмена'));
    await _settle(tester);

    // The phone named by the chips opens with its chips; saving keeps it.
    await tester.tap(find.text(_phone));
    await _settle(tester);
    // the card's «⋯»: no «Добавить вариант»
    await tester.tap(find.descendant(of: find.byType(ProductDetailView), matching: find.byTooltip('Ещё')));
    await _settle(tester);
    expect(find.text('Дублировать'), findsOneWidget);
    expect(find.text('Добавить вариант'), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await _settle(tester);
    await tester.tap(find.descendant(of: find.byType(ProductDetailView), matching: find.text('Изменить')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('phone-specs')), findsOneWidget, reason: 'nothing lost: the chips are back');
    expect(find.byKey(const ValueKey('phone-specs-switch')), findsOneWidget);
    expect(find.byKey(const ValueKey('desc-phone-template')), findsNothing);
    expect(tester.widget<EditableText>(_input('product-name')).controller.text, 'iPhone 15');
    expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('phone-storage-128'))).selected, isTrue);
    await tester.tap(find.text('Сохранить'));
    await _settle(tester);
    final names = (await tester.runAsync(() => ProductsRepo(db).listProducts(const ProductQuery(limit: 0))))!
        .map((p) => p.name);
    expect(names, contains(_phone));
    await _dispose(tester);
  });

  testWidgets('a phone shop: the switch, the template, a new product as a phone and «Добавить вариант» are there',
      (tester) async {
    _size(tester, const Size(1440, 900));
    final (db, owner, phone) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    await tester.pumpWidget(_app(db, owner, phoneShop: true));
    await _settle(tester);

    expect(find.byKey(ValueKey('product-row-menu-${phone.id}')), findsOneWidget);
    await tester.tap(find.text('Новый товар').first);
    await _settle(tester);
    expect(find.byKey(const ValueKey('phone-specs-switch')), findsOneWidget);
    expect(find.byKey(const ValueKey('phone-specs')), findsOneWidget, reason: 'a new product of a phone shop is a phone');
    expect(find.byKey(const ValueKey('desc-phone-template')), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await _settle(tester);

    // The card's «⋯» → «Добавить вариант», nothing changed: the same phone
    // again is a «похожий товар».
    await tester.tap(find.text(_phone));
    await _settle(tester);
    await tester.tap(find.descendant(of: find.byType(ProductDetailView), matching: find.byTooltip('Ещё')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('product-add-variant')));
    await _settle(tester, rounds: 20);
    expect(find.text('Новый вариант'), findsOneWidget);
    expect(find.byKey(const ValueKey('variant-hint')), findsOneWidget);
    expect(find.text('Похоже, такой товар уже есть'), findsOneWidget, reason: 'the same memory and colour');
    await tester.tap(find.text('Создать товар'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('similar-dialog')), findsOneWidget);
    await _dispose(tester);
  });

  for (final (name, size) in [('390', const Size(390, 844)), ('1440', const Size(1440, 900))]) {
    testWidgets('$name: the row «⋯» → «Добавить вариант»: chips on the memory, codes and stock empty, price kept; '
        '256 GB is another product', (tester) async {
      _size(tester, size);
      final (db, owner, phone) = (await tester.runAsync(_seed))!;
      addTearDown(db.close);
      await tester.pumpWidget(_app(db, owner, phoneShop: true));
      await _settle(tester);
      expect(tester.takeException(), isNull, reason: 'the row menu fits');

      await _tap(tester, find.byKey(ValueKey('product-row-menu-${phone.id}')));
      expect(find.text('Печать характеристик'), findsOneWidget);
      await _tap(tester, find.byKey(ValueKey('product-row-variant-${phone.id}')));
      await _settle(tester, rounds: 20);

      expect(find.text('Новый вариант'), findsOneWidget);
      expect(find.byKey(const ValueKey('phone-specs')), findsOneWidget);
      expect(tester.widget<EditableText>(_input('product-name')).controller.text, 'iPhone 15');
      expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('phone-storage-128'))).selected, isTrue);
      expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('phone-color-black'))).selected, isTrue);
      // The focus is on the memory chips (not the name: no keyboard on a phone).
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'variant-storage');
      expect(_text(tester, ddField('Штрихкод')), isEmpty);
      expect(_text(tester, ddField('Артикул (SKU)')), isEmpty);
      // New products start with empty number fields (hint «0», 1.1.9).
      expect(_text(tester, ddField('Начальный остаток')), isEmpty);
      expect(_text(tester, ddField('Розничная цена *')).replaceAll(RegExp(r'\D'), ''), '12990000');
      expect(tester.takeException(), isNull, reason: 'the editor fits');

      await _tap(tester, find.byKey(const ValueKey('phone-storage-256')));
      await _settle(tester, rounds: 10);
      expect(find.text('Название в каталоге и чеке: iPhone 15, 256 ГБ, ОЗУ 6 ГБ, Чёрный'), findsOneWidget);
      await tester.enterText(ddField('Штрихкод'), '4006381333948');
      await tester.pump();
      await tester.tap(find.text('Создать товар'));
      await _settle(tester, rounds: 20);
      expect(find.byKey(const ValueKey('similar-dialog')), findsNothing, reason: '256 GB is not the 128 GB one');

      final all = (await tester.runAsync(() => ProductsRepo(db).listProducts(const ProductQuery(limit: 0))))!;
      final v = all.singleWhere((p) => p.name == 'iPhone 15, 256 ГБ, ОЗУ 6 ГБ, Чёрный');
      expect(v.price, 12990000);
      expect(v.barcode, '4006381333948');
      expect(v.sku, isNot('IP15-128'));
      expect(v.stockQty, 0);
      expect(v.categoryId, phone.categoryId);
      expect(v.warrantyMonths, 12);
      expect(all.where((p) => p.name == _phone), hasLength(1), reason: 'the model is untouched');
      await _dispose(tester);
    });
  }

  // Review 2026-12-06: a hand-typed name the converter reads for sure is
  // split like «Привести телефоны к формату» (no «Galaxy A15 128Gb, 256 ГБ»);
  // a doubtful one stays whole with no chip chosen.
  testWidgets('a variant of a name typed by hand: the model and the memory chip, read like the converter',
      (tester) async {
    _size(tester, const Size(1440, 900));
    final (db, owner, _) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    await tester.pumpWidget(_app(db, owner, phoneShop: true));
    await _settle(tester);
    await tester.tap(find.text('Galaxy A15 128Gb'));
    await _settle(tester);
    await tester.tap(find.descendant(of: find.byType(ProductDetailView), matching: find.byTooltip('Ещё')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('product-add-variant')));
    await _settle(tester, rounds: 20);
    expect(find.byKey(const ValueKey('phone-specs')), findsOneWidget);
    expect(tester.widget<EditableText>(_input('product-name')).controller.text, 'Galaxy A15');
    for (final g in [64, 128, 256]) {
      expect(tester.widget<ChoiceChip>(find.byKey(ValueKey('phone-storage-$g'))).selected, g == 128, reason: '$g');
    }
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'variant-storage');
    await _dispose(tester);
  });

  testWidgets('a variant of a doubtful hand-typed name: the whole name is the model, no chip chosen', (tester) async {
    _size(tester, const Size(1440, 900));
    final (db, owner, _) = (await tester.runAsync(() async {
      final r = await _seed();
      await ProductsRepo(r.$1).saveProduct(ProductDraft(name: 'Poco X6 8/256 Aurora', price: 2500000), userId: r.$2.id);
      return r;
    }))!;
    addTearDown(db.close);
    await tester.pumpWidget(_app(db, owner, phoneShop: true));
    await _settle(tester);
    await tester.tap(find.text('Poco X6 8/256 Aurora'));
    await _settle(tester);
    await tester.tap(find.descendant(of: find.byType(ProductDetailView), matching: find.byTooltip('Ещё')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('product-add-variant')));
    await _settle(tester, rounds: 20);
    expect(tester.widget<EditableText>(_input('product-name')).controller.text, 'Poco X6 8/256 Aurora');
    for (final g in [64, 128, 256]) {
      expect(tester.widget<ChoiceChip>(find.byKey(ValueKey('phone-storage-$g'))).selected, isFalse);
    }
    await _dispose(tester);
  });

  testWidgets('the flag arrives after the editor opened: the switch, the chips and the template show',
      (tester) async {
    _size(tester, const Size(1440, 900));
    final (db, owner, _) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    await tester.pumpWidget(_app(db, owner, phoneShop: false, late: true));
    await _settle(tester);
    await tester.tap(find.text('Новый товар').first);
    await _settle(tester);
    expect(find.byKey(const ValueKey('phone-specs-switch')), findsNothing, reason: 'not known yet');
    expect(find.byKey(const ValueKey('phone-specs')), findsNothing);

    await tester.enterText(_input('product-name'), 'Redmi 13');
    await tester.pump();
    ProviderScope.containerOf(tester.element(find.byType(ProductsScreen))).read(_lateFlag.notifier).arrive();
    await _settle(tester);
    expect(find.byKey(const ValueKey('phone-specs-switch')), findsOneWidget);
    expect(find.byKey(const ValueKey('phone-specs')), findsOneWidget, reason: 'a new product of a phone shop');
    expect(find.byKey(const ValueKey('desc-phone-template')), findsOneWidget);
    expect(tester.widget<EditableText>(_input('product-name')).controller.text, 'Redmi 13', reason: 'nothing typed is lost');
    expect(find.text('Модель *'), findsOneWidget);
    await _dispose(tester);
  });

  // D-040: a copy is not a blank new product: it opens like its source (an
  // accessory stays an accessory); another memory of a phone is «Добавить
  // вариант».
  testWidgets('a phone shop: «Дублировать» opens like its source (chips only for a chips name)', (tester) async {
    _size(tester, const Size(1440, 900));
    final (db, owner, _) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    await tester.pumpWidget(_app(db, owner, phoneShop: true));
    await _settle(tester);

    Future<void> duplicate(String name) async {
      await tester.tap(find.text(name));
      await _settle(tester);
      await tester.tap(find.descendant(of: find.byType(ProductDetailView), matching: find.byTooltip('Ещё')));
      await _settle(tester);
      await tester.tap(find.text('Дублировать'));
      await _settle(tester, rounds: 20);
    }

    await duplicate('Galaxy A15 128Gb');
    expect(find.byKey(const ValueKey('phone-specs-switch')), findsOneWidget, reason: 'a phone shop');
    expect(tester.widget<DdSwitch>(find.byKey(const ValueKey('phone-specs-switch'))).value, isFalse);
    expect(find.byKey(const ValueKey('phone-specs')), findsNothing);
    expect(tester.widget<EditableText>(_input('product-name')).controller.text, contains('Galaxy A15 128Gb'));
    await tester.tap(find.text('Отмена'));
    await _settle(tester);

    await duplicate(_phone);
    expect(tester.widget<DdSwitch>(find.byKey(const ValueKey('phone-specs-switch'))).value, isTrue);
    expect(find.byKey(const ValueKey('phone-specs')), findsOneWidget);
    expect(tester.widget<EditableText>(_input('product-name')).controller.text, 'iPhone 15');
    await _dispose(tester);
  });

  testWidgets('a case saved with the switch off: the next new product is a phone again', (tester) async {
    _size(tester, const Size(1440, 900));
    final (db, owner, _) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    await tester.pumpWidget(_app(db, owner, phoneShop: true));
    await _settle(tester);

    await tester.tap(find.text('Новый товар').first);
    await _settle(tester);
    expect(find.byKey(const ValueKey('phone-specs')), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('phone-specs-switch')));
    expect(find.byKey(const ValueKey('phone-specs')), findsNothing);
    expect(find.byKey(const ValueKey('phone-specs-switch')), findsOneWidget, reason: 'the switch stays');
    await tester.enterText(_input('product-name'), 'Чехол силиконовый');
    await tester.enterText(ddField('Розничная цена *'), '50000');
    await tester.pump();
    await tester.tap(find.text('Создать товар'));
    await _settle(tester, rounds: 20);
    final names = (await tester.runAsync(() => ProductsRepo(db).listProducts(const ProductQuery(limit: 0))))!
        .map((p) => p.name);
    expect(names, contains('Чехол силиконовый'));

    await tester.tap(find.text('Новый товар').first);
    await _settle(tester);
    expect(find.byKey(const ValueKey('phone-specs')), findsOneWidget, reason: 'off was for the case only');
    expect(tester.widget<DdSwitch>(find.byKey(const ValueKey('phone-specs-switch'))).value, isTrue);
    await _dispose(tester);
  });
}
