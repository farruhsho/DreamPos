// The catalog's «Выбрать все» with the other filters (review of
// feature/combined, 2026-12-06): «Без фото» selects only the products
// without a photo (the photo index is part of the list's query), the
// selection becomes the filter's set (nothing carried over from another
// filter), the «Не заполнено» counts follow «Новые», and the bulk bar fits
// a narrow list pane (1024 with the product card open, ru and uz).
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:dreampos/app/routes.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/catalog/product_widgets.dart';
import 'package:dreampos/features/catalog/products_screen.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/png_fixture.dart';
import '../../ux/harness.dart';

class _TestSession extends SessionNotifier {
  _TestSession(this.user);
  final User user;
  @override
  Session? build() => Session(user);
}

/// The photo index with photos (bytes, as in the web build) for [ids].
class _Photos extends ProductPhotosNotifier {
  _Photos(this.ids);
  final Set<String> ids;
  @override
  ProductPhotos build() =>
      ProductPhotos(blobs: {for (final id in ids) id: makeTestPng(8, 8)}, revision: 1, loaded: true);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets('«Без фото» → «Выбрать все» selects the products without a photo only, and replaces the selection',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    addTearDown(db.close);
    final owner = await AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
    final repo = ProductsRepo(db);
    final ids = <String, String>{};
    for (final n in ['Чай', 'Кофе', 'Сахар', 'Соль', 'Мёд']) {
      ids[n] = await repo.saveProduct(ProductDraft(name: n, price: 1000));
    }
    final withPhoto = {ids['Чай']!, ids['Кофе']!, ids['Сахар']!};

    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sessionProvider.overrideWith(() => _TestSession(owner)),
        productPhotosProvider.overrideWith(() => _Photos(withPhoto)),
      ],
      child: const MaterialApp(home: ProductsScreen()),
    ));
    await _settle(tester);
    expect(find.byType(ProductRow), findsNWidgets(5));

    // Check «Чай» first (it has a photo), then filter «Без фото».
    await tester.longPress(find.text('Чай'));
    await _settle(tester);
    expect(find.text('Выбрано: 1'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('products-gap-filter')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('products-gap-noPhoto')).last);
    await _settle(tester);
    expect(find.byType(ProductRow), findsNWidgets(2), reason: 'Соль, Мёд');

    await tester.tap(find.byKey(const ValueKey('products-select-all')));
    await _settle(tester);
    expect(find.text('Выбрано: 2'), findsOneWidget,
        reason: 'exactly the filtered list: not the products with a photo, not «Чай» checked before');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });

  test('«Не заполнено» counts follow «Новые» (and every other list filter)', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final repo = ProductsRepo(db);
    final old = await repo.saveProduct(ProductDraft(name: 'Старый без себестоимости', price: 1000));
    await repo.saveProduct(ProductDraft(name: 'Новый без себестоимости', price: 1000));
    await (db.update(db.products)..where((p) => p.id.equals(old)))
        .write(ProductsCompanion(createdAt: Value(DateTime.now().subtract(const Duration(days: 10)))));

    const today = ProductQuery(addedDays: 1, sort: ProductSort.created, descending: true, limit: 50);
    final key = GapCountsQuery(today, const {});
    expect(key.query.addedDays, 1);
    expect(key.query.limit, 0);
    expect(key, GapCountsQuery(today.copyWith(sort: ProductSort.name, descending: false, limit: 100), const {}),
        reason: 'the order and the page do not make another key');
    final counts = await repo.watchGapCounts(key.query, withPhoto: key.withPhoto).first;
    final list = await repo.listProducts(today.copyWith(gap: () => ProductGap.noCost).unlimited);
    expect(list, hasLength(1));
    expect(counts[ProductGap.noCost], list.length, reason: 'the menu counts what the list shows');
  });

  for (final locale in ['ru', 'uz']) {
    testWidgets('$locale 1024: «Выбрать» with the product card open fits the list pane', (tester) async {
      final h = await UxHarness.start(tester, size: 'tablet', locale: locale);
      final l = L.of(locale);
      await h.go(AppRoutes.catalogProducts);
      await tester.tap(find.byType(ProductRow).first);
      await h.settle();
      await tester.tap(find.text(l.prodSelect).first);
      await h.settle();
      final errors = <String>[];
      if (screenshotsEnabled) {
        // SCREENSHOTS=1: build/screens/tablet_catalog_select_card_open(_uz).png
        errors.addAll(await h.shot('catalog_select_card_open'));
      }
      Object? e;
      while ((e = tester.takeException()) != null) {
        errors.add('$e');
      }
      expect(errors, isEmpty);
      expect(find.byKey(const ValueKey('products-select-all')), findsOneWidget);
      // every action is reachable: the narrow bar keeps them in «⋯»
      expect(find.byTooltip(l.commonActions), findsOneWidget);
      await h.finish();
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}
