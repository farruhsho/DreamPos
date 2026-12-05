// «Привести телефоны к формату» (the owner, 2026-12-05): in a phone shop the
// catalog's «Ещё» offers to bring names typed by hand («Poco C85 5G 8/256
// black») to the chips' format. The preview lists «было → станет»: the
// recognised ones ticked, «Не уверен» unticked with the reason; «Применить»
// renames the ticked ones (barcodes, prices and stock stay) and a toast says
// how many. Only for those who may edit products, only in phone shops.
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/catalog/phone_names_dialog.dart';
import 'package:dreampos/features/catalog/products_screen.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart';
import 'package:dreampos/modules/m22_data/application/subscription_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../reports/pump_helpers.dart' show LoggedInSession;

Widget _app(AppDatabase db, User user, {bool phoneShop = true}) => ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sessionProvider.overrideWith(() => LoggedInSession(user)),
        productPhotoDirProvider.overrideWithValue(() async => throw UnsupportedError('no photos')),
        phoneShopProvider.overrideWithValue(phoneShop),
      ],
      child: const MaterialApp(home: ProductsScreen()),
    );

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

const _poco = 'Poco C85 5G 8/256 black';
const _iphone = 'iPhone 13 128gb blue';
const _bare = 'Samsung A05 64 black';
const _case = 'Чехол iPhone 13';
const _chips = 'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный';

/// The owner, a cashier and the products by name.
Future<(AppDatabase, User, User, Map<String, String>)> _seed({List<String> names = const [_poco, _iphone, _bare, _case, _chips]}) async {
  final db = memoryDb();
  final owner = await AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
  final cashier = await AuthService(db).createUser(name: 'Cashier', role: Role.cashier, pin: '1357');
  final repo = ProductsRepo(db);
  final ids = <String, String>{};
  for (final n in names) {
    ids[n] = await repo.saveProduct(
        ProductDraft(
            name: n,
            price: n == _poco ? 2500000 : 1000000,
            costPrice: n == _poco ? 2100000 : 0,
            barcode: n == _poco ? '4006381333931' : null,
            sku: n == _poco ? 'POCO-C85' : null,
            initialStock: n == _poco ? 3 : 0),
        userId: owner.id);
  }
  return (db, owner, cashier, ids);
}

Future<void> _openAction(WidgetTester tester) async {
  await _tap(tester, find.byKey(const ValueKey('products-more')));
  await _tap(tester, find.byKey(const ValueKey('products-phone-names')));
  await _settle(tester, rounds: 10);
}

bool? _checked(WidgetTester tester, String id) =>
    tester.widget<Checkbox>(find.byKey(ValueKey('phone-names-check-$id'))).value;

void main() {
  for (final (label, size) in [('1440', const Size(1440, 900)), ('390', const Size(390, 844))]) {
    testWidgets('$label: «было → станет», sure ones ticked, «Не уверен» unticked with the reason; '
        '«Применить» renames the ticked ones only', (tester) async {
      _size(tester, size);
      final (db, owner, _, ids) = (await tester.runAsync(_seed))!;
      addTearDown(db.close);
      await tester.pumpWidget(_app(db, owner));
      await _settle(tester);
      await _openAction(tester);

      expect(find.byType(PhoneNamesPreview), findsOneWidget);
      expect(find.text('Распознано: 2'), findsOneWidget);
      expect(find.text('Не уверен: 1'), findsOneWidget);
      expect(find.text(_poco), findsWidgets);
      expect(find.text('Poco C85 5G, 256 ГБ, ОЗУ 8 ГБ, Чёрный'), findsOneWidget);
      expect(find.text('iPhone 13, 128 ГБ, Синий'), findsOneWidget);
      expect(find.text('Samsung A05, 64 ГБ, Чёрный'), findsOneWidget);
      expect(_checked(tester, ids[_poco]!), isTrue);
      expect(_checked(tester, ids[_iphone]!), isTrue);
      expect(_checked(tester, ids[_bare]!), isFalse);
      expect(tester.widget<Text>(find.byKey(ValueKey('phone-names-why-${ids[_bare]}'))).data, 'число без «ГБ»');
      expect(find.byKey(ValueKey('phone-names-item-${ids[_case]}')), findsNothing, reason: 'an accessory');
      expect(find.byKey(ValueKey('phone-names-item-${ids[_chips]}')), findsNothing, reason: 'already in the format');
      expect(find.text('Применить к 2'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'the preview fits');

      // Untick the iPhone, tick the doubtful Samsung (the row is tappable).
      await _tap(tester, find.byKey(ValueKey('phone-names-check-${ids[_iphone]}')));
      await _tap(tester, find.byKey(ValueKey('phone-names-item-${ids[_bare]}')));
      expect(_checked(tester, ids[_iphone]!), isFalse);
      expect(_checked(tester, ids[_bare]!), isTrue);
      expect(tester.widget<Checkbox>(find.byKey(const ValueKey('phone-names-all-sure'))).value, isNull,
          reason: 'half of the group');
      await _tap(tester, find.byKey(const ValueKey('phone-names-apply')));
      await _settle(tester, rounds: 10);

      expect(find.byType(PhoneNamesPreview), findsNothing);
      expect(find.text('Переименовано товаров: 2'), findsOneWidget);
      final all = {
        for (final p in (await tester.runAsync(() => ProductsRepo(db).listProducts(const ProductQuery(limit: 0))))!)
          p.id: p
      };
      final poco = all[ids[_poco]]!;
      expect(poco.name, 'Poco C85 5G, 256 ГБ, ОЗУ 8 ГБ, Чёрный');
      expect(poco.barcode, '4006381333931');
      expect(poco.sku, 'POCO-C85');
      expect(poco.price, 2500000);
      expect(poco.costPrice, 2100000);
      expect(poco.stockQty, 3);
      expect(all[ids[_bare]]!.name, 'Samsung A05, 64 ГБ, Чёрный');
      expect(all[ids[_iphone]]!.name, _iphone, reason: 'unticked: unchanged');
      expect(all[ids[_case]]!.name, _case);
      expect(all[ids[_chips]]!.name, _chips);
      expect(find.text('Poco C85 5G, 256 ГБ, ОЗУ 8 ГБ, Чёрный'), findsOneWidget, reason: 'the list shows the new name');
      expect(tester.takeException(), isNull);
      await _dispose(tester);
    });
  }

  testWidgets('the group checkbox ticks the whole «Не уверен» group; «Отмена» changes nothing', (tester) async {
    _size(tester, const Size(1024, 768));
    final (db, owner, _, ids) = (await tester.runAsync(
        () => _seed(names: [_poco, _bare, 'iPhone 16 128', 'Poco X6 8/256 Aurora'])))!;
    addTearDown(db.close);
    await tester.pumpWidget(_app(db, owner));
    await _settle(tester);
    await _openAction(tester);
    expect(find.text('Не уверен: 3'), findsOneWidget);
    expect(find.textContaining('непонятное слово: Aurora'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('phone-names-all-unsure')));
    for (final n in [_bare, 'iPhone 16 128', 'Poco X6 8/256 Aurora']) {
      expect(_checked(tester, ids[n]!), isTrue, reason: n);
    }
    expect(find.text('Применить к 4'), findsOneWidget);
    await _tap(tester, find.text('Отмена'));
    expect(find.byType(PhoneNamesPreview), findsNothing);
    final names = (await tester.runAsync(() => ProductsRepo(db).listProducts(const ProductQuery(limit: 0))))!
        .map((p) => p.name)
        .toSet();
    expect(names, {_poco, _bare, 'iPhone 16 128', 'Poco X6 8/256 Aurora'});
    await _dispose(tester);
  });

  testWidgets('nothing to convert: a toast says so, no preview', (tester) async {
    _size(tester, const Size(390, 844));
    final (db, owner, _, _) = (await tester.runAsync(() => _seed(names: [_case, _chips, 'Кабель Type-C 1m'])))!;
    addTearDown(db.close);
    await tester.pumpWidget(_app(db, owner));
    await _settle(tester);
    await _openAction(tester);
    expect(find.byType(PhoneNamesPreview), findsNothing);
    expect(find.textContaining('Нечего приводить'), findsOneWidget);
    await _dispose(tester);
  });

  testWidgets('only in phone shops and only for those who edit products', (tester) async {
    _size(tester, const Size(1440, 900));
    final (db, owner, cashier, _) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    for (final (user, shop, shown) in [(owner, false, false), (cashier, true, false), (owner, true, true)]) {
      await tester.pumpWidget(_app(db, user, phoneShop: shop));
      await _settle(tester);
      await _tap(tester, find.byKey(const ValueKey('products-more')));
      expect(find.byKey(const ValueKey('products-phone-names')), shown ? findsOneWidget : findsNothing,
          reason: '${user.name}, phone shop: $shop');
      if (shown) expect(find.text('8/256 black → 256 ГБ, ОЗУ 8 ГБ, Чёрный'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await _settle(tester);
      await _dispose(tester);
    }
  });
}
