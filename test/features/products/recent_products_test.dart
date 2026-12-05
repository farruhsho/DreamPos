// «Новые» (owner, 2026-12-05, urgent): the catalog shows the products added
// today / in 3, 7, 30 days, newest first; «Выбрать все» picks every one of
// them (not only the loaded page) and «Ценники» prints them.
import 'package:drift/drift.dart' show Value;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/catalog/products_screen.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

class _TestSession extends SessionNotifier {
  _TestSession(this.user);
  final User user;
  @override
  Session? build() => Session(user);
}

Widget _app(AppDatabase db, User user) => ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sessionProvider.overrideWith(() => _TestSession(user)),
      ],
      child: const MaterialApp(home: ProductsScreen()),
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Products added «today», 2, 5 and 20 days ago (local time).
Future<Map<String, String>> _seed(AppDatabase db) async {
  final repo = ProductsRepo(db);
  final now = DateTime.now();
  final ids = <String, String>{};
  for (final (name, daysAgo, minutes) in [
    ('Poco C85 5G, 256 ГБ, ОЗУ 8 ГБ, Чёрный', 0, 5),
    ('Redmi 13, 128 ГБ, ОЗУ 6 ГБ, Синий', 0, 60),
    ('Чехол Poco C85', 2, 0),
    ('Кабель Type-C', 5, 0),
    ('Наушники', 20, 0),
  ]) {
    final id = await repo.saveProduct(ProductDraft(name: name, price: 1000));
    final at = DateTime(now.year, now.month, now.day, 12).subtract(Duration(days: daysAgo));
    // Today's two: earlier / later in the day (the later one first).
    final created = daysAgo == 0 ? now.subtract(Duration(minutes: minutes)) : at;
    await (db.update(db.products)..where((p) => p.id.equals(id))).write(ProductsCompanion(createdAt: Value(created)));
    ids[name] = id;
  }
  return ids;
}

void main() {
  test('addedSince: local midnight of the first day', () {
    final now = DateTime(2026, 12, 5, 14, 30);
    expect(addedSince(1, now), DateTime(2026, 12, 5));
    expect(addedSince(3, now), DateTime(2026, 12, 3));
    expect(addedSince(7, now), DateTime(2026, 11, 29));
  });

  test('repo: «Новые» filters by the date added and sorts newest first', () async {
    final db = memoryDb();
    addTearDown(db.close);
    await _seed(db);
    final repo = ProductsRepo(db);
    Future<List<String>> names(ProductQuery q) async => [for (final p in await repo.listProducts(q)) p.name];

    const today = ProductQuery(addedDays: 1, sort: ProductSort.created, descending: true, limit: 0);
    expect(await names(today), ['Poco C85 5G, 256 ГБ, ОЗУ 8 ГБ, Чёрный', 'Redmi 13, 128 ГБ, ОЗУ 6 ГБ, Синий']);
    expect(await names(today.copyWith(addedDays: () => 3)), hasLength(3));
    expect(await names(today.copyWith(addedDays: () => 7)), hasLength(4));
    expect(await names(today.copyWith(addedDays: () => 30)), hasLength(5));
    expect((await names(today.copyWith(addedDays: () => null))).first, 'Poco C85 5G, 256 ГБ, ОЗУ 8 ГБ, Чёрный',
        reason: 'the date-added sort alone puts the newest first');
    expect(await repo.watchCount(today.copyWith(addedDays: () => 3)).first, 3);
    expect(today.isFiltered, isTrue);
    expect(today == today.copyWith(addedDays: () => 3), isFalse);
  });

  for (final (name, size) in [('desktop', Size(1400, 900)), ('phone', Size(390, 844))]) {
    testWidgets('$name: «Новые → Добавлены сегодня», «Выбрать все», «Ценники»', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = memoryDb();
      addTearDown(db.close);
      final owner = await AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
      await _seed(db);

      await tester.pumpWidget(_app(db, owner));
      await _settle(tester);
      expect(find.text('Наушники'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('products-added')));
      await _settle(tester);
      await tester.tap(find.text('Добавлены сегодня').last);
      await _settle(tester);
      expect(find.text('Наушники'), findsNothing);
      expect(find.text('Чехол Poco C85'), findsNothing);
      final poco = tester.getTopLeft(find.text('Poco C85 5G, 256 ГБ, ОЗУ 8 ГБ, Чёрный')).dy;
      final redmi = tester.getTopLeft(find.text('Redmi 13, 128 ГБ, ОЗУ 6 ГБ, Синий')).dy;
      expect(poco, lessThan(redmi), reason: 'newest first');

      // Selection mode, then every product of the filter.
      await tester.longPress(find.text('Redmi 13, 128 ГБ, ОЗУ 6 ГБ, Синий'));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('products-select-all')));
      await _settle(tester);
      expect(find.text('Выбрано: 2'), findsOneWidget);

      // «Ценники» for exactly these two (the phone bar has it as an icon).
      if (name == 'desktop') {
        await tester.tap(find.text('Ценники'));
      } else {
        await tester.tap(find.byTooltip('Ценники'));
      }
      await _settle(tester);
      expect(find.textContaining('Товаров: 2.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
    });
  }
  testWidgets('new product: stock, minimum and warranty start empty, so typing does not write after a 0',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    addTearDown(db.close);
    final owner = await AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
    await tester.pumpWidget(_app(db, owner));
    await _settle(tester);
    await tester.tap(find.text('Новый товар').first);
    await _settle(tester);
    String text(String key) => tester
        .widget<EditableText>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText)))
        .controller
        .text;
    for (final k in ['product-initial-stock', 'product-min-stock', 'product-warranty']) {
      expect(text(k), '', reason: k);
    }
    await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('product-initial-stock')), matching: find.byType(EditableText)),
        '5');
    await _settle(tester);
    expect(text('product-initial-stock'), '5');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });
}
