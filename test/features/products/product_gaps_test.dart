// «Не заполнено» in the catalog query (ProductsRepo): results and counts
// per gap, together with the search, category, stock and active filters.
import 'package:dreampos/core/money.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

void main() {
  late Fixture f;
  late ProductsRepo repo;
  late String phones, cases;
  final ids = <String, String>{};

  setUp(() async {
    Money.currency = const CurrencyConfig();
    f = await Fixture.create();
    repo = ProductsRepo(f.db);
    phones = await repo.saveCategory(name: 'Телефоны', color: categoryPalette[1]);
    cases = await repo.saveCategory(name: 'Чехлы', color: categoryPalette[2]);
    Future<void> add(String name,
        {int price = 1000, int cost = 600, String? barcode, String? cat, double stock = 5, bool active = true}) async {
      final id = await repo.saveProduct(
          ProductDraft(
              name: name,
              price: price,
              costPrice: cost,
              barcode: barcode,
              categoryId: cat,
              initialStock: stock,
              isActive: active),
          userId: f.owner.id);
      ids[name] = id;
    }

    // complete: every field filled
    await add('iPhone 15', price: 12990000, cost: 11000000, barcode: '4006381333931', cat: phones);
    // no cost, no barcode
    await add('Redmi 13', price: 2190000, cost: 0, cat: phones);
    // sells below cost
    await add('Galaxy A15', price: 1500000, cost: 1700000, barcode: '2000000000015', cat: phones, stock: 0);
    // no price (and no cost), no category
    await add('Чехол без цены', price: 0, cost: 0, barcode: '2000000000022');
    // no category, no barcode
    await add('Плёнка', price: 50000, cost: 20000, cat: null);
    // a case without cost, archived: not counted by default
    await add('Старый чехол', price: 30000, cost: 0, cat: cases, active: false);
  });
  tearDown(() => f.db.close());

  Future<List<String>> names(ProductQuery q) async =>
      [for (final p in await repo.listProducts(q.unlimited)) p.name]..sort();

  Future<Map<ProductGap, int>> counts(ProductQuery q, {Set<String> withPhoto = const {}}) =>
      repo.watchGapCounts(q, withPhoto: withPhoto).first;

  test('each gap lists the active products that have it', () async {
    expect(await names(const ProductQuery(gap: ProductGap.noCost)), ['Redmi 13', 'Чехол без цены']);
    expect(await names(const ProductQuery(gap: ProductGap.belowCost)), ['Galaxy A15']);
    expect(await names(const ProductQuery(gap: ProductGap.noPrice)), ['Чехол без цены']);
    expect(await names(const ProductQuery(gap: ProductGap.noBarcode)), ['Redmi 13', 'Плёнка']);
    expect(await names(const ProductQuery(gap: ProductGap.noCategory)), ['Плёнка', 'Чехол без цены']);
  });

  test('counts per gap match the lists', () async {
    final c = await counts(const ProductQuery());
    expect(c, {
      ProductGap.noCost: 2,
      ProductGap.belowCost: 1,
      ProductGap.noPrice: 1,
      ProductGap.noBarcode: 2,
      ProductGap.noCategory: 2,
      ProductGap.noPhoto: 5,
    });
    for (final g in ProductGap.values) {
      if (g == ProductGap.noPhoto) continue;
      expect((await names(ProductQuery(gap: g))).length, c[g], reason: g.name);
    }
  });

  test('«Без фото» excludes the products that have a photo on this device', () async {
    final withPhoto = {ids['iPhone 15']!, ids['Плёнка']!};
    final q = ProductQuery(gap: ProductGap.noPhoto, withPhoto: withPhoto);
    expect(await names(q), ['Galaxy A15', 'Redmi 13', 'Чехол без цены']);
    expect((await counts(const ProductQuery(), withPhoto: withPhoto))[ProductGap.noPhoto], 3);
    expect(await repo.watchCount(q).first, 3);
  });

  test('works with search, category, stock and the archive', () async {
    // category
    const inPhones = ProductQuery();
    final p = inPhones.copyWith(categoryId: () => phones);
    expect(await names(p.copyWith(gap: () => ProductGap.noCost)), ['Redmi 13']);
    expect((await counts(p))[ProductGap.noCost], 1);
    expect((await counts(p))[ProductGap.noCategory], 0);
    // search
    final s = const ProductQuery(search: 'чехол');
    expect(await names(s.copyWith(gap: () => ProductGap.noPrice)), ['Чехол без цены']);
    expect((await counts(s))[ProductGap.noCost], 1);
    // stock: Galaxy A15 is out of stock
    final out = const ProductQuery(stock: StockFilter.out, gap: ProductGap.belowCost);
    expect(await names(out), ['Galaxy A15']);
    expect(await names(out.copyWith(stock: StockFilter.inStock)), isEmpty);
    // archive: the archived case without cost shows only there
    final arch = const ProductQuery(active: ActiveFilter.archived, gap: ProductGap.noCost);
    expect(await names(arch), ['Старый чехол']);
    expect((await counts(const ProductQuery(active: ActiveFilter.all)))[ProductGap.noCost], 3);
  });

  test('fixing a card takes it out of the gap (the stream follows)', () async {
    final stream = repo.watchGapCounts(const ProductQuery());
    expect((await stream.first)[ProductGap.noCost], 2);
    final redmi = await f.reload((await repo.byIds([ids['Redmi 13']!])).single);
    await repo.saveProduct(ProductDraft.fromProduct(redmi)..costPrice = 1800000,
        existing: redmi, userId: f.owner.id);
    expect((await repo.watchGapCounts(const ProductQuery()).first)[ProductGap.noCost], 1);
    expect(await names(const ProductQuery(gap: ProductGap.noCost)), ['Чехол без цены']);
  });

  test('the query key: the gap and (for «Без фото») the photos count, the rest as before', () {
    const a = ProductQuery(gap: ProductGap.noCost);
    expect(a, const ProductQuery(gap: ProductGap.noCost));
    expect(a == const ProductQuery(), isFalse);
    expect(a.isFiltered, isTrue);
    expect(a.copyWith(withPhoto: {'x'}), a, reason: 'photos do not matter to other gaps');
    const ph = ProductQuery(gap: ProductGap.noPhoto);
    expect(ph.copyWith(withPhoto: {'x'}) == ph, isFalse);
    expect(ph.copyWith(withPhoto: {'x', 'y'}), ph.copyWith(withPhoto: {'y', 'x'}));
    expect(ph.copyWith(withPhoto: {'x', 'y'}).hashCode, ph.copyWith(withPhoto: {'y', 'x'}).hashCode);
    expect(a.copyWith(gap: () => null), const ProductQuery());
    expect(GapCountsQuery(a, {'x'}), GapCountsQuery(const ProductQuery(sort: ProductSort.price), {'x'}),
        reason: 'counts ignore the gap and the order');
    expect(GapCountsQuery(a, {'x'}) == GapCountsQuery(a, {'y'}), isFalse);
  });
}
