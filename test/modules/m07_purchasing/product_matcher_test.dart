import 'package:dreampos/modules/m07_purchasing/domain/invoice/product_matcher.dart';
import 'package:dreampos/modules/m07_purchasing/domain/invoice/receipt_draft.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cola15 = CatalogEntry(id: 'cola15', name: 'Coca-Cola 1.5 L', barcode: '5449000000439');
  const cola05 = CatalogEntry(id: 'cola05', name: 'Coca-Cola 0.5 L');
  const sut = CatalogEntry(id: 'sut', name: 'Sut 3,2% 1 l', unit: 'pcs');
  const shakar = CatalogEntry(id: 'shakar', name: 'Шакар 1 кг', unit: 'pcs');
  const choy = CatalogEntry(id: 'choy', name: 'Чай зелёный 100г', supplierIds: {'s1'});
  const choy2 = CatalogEntry(id: 'choy2', name: 'Чай зелёный 100г пакетированный');
  const kefir = CatalogEntry(id: 'kefir', name: 'Kefir 1% 1 l', sku: 'KF-1');
  final catalog = [cola15, cola05, sut, shakar, choy, choy2, kefir];

  test('normalization: Cyrillic and Latin meet, sizes are canonical', () {
    expect(normalizeName('Кока-Кола 1,5л'), normalizeName('Koka-Kola 1.5 L'));
    expect(normalizeName('Вода 500 мл'), normalizeName('Voda 0.5l'));
    expect(normalizeName('Сахар 1000 гр'), 'sahar 1kg');
    expect(normalizeName("Oʻzbekiston choyi"), 'ozbekiston choyi');
    expect(normalizeName('Сут ПЭТ шт'), 'sut');
  });

  test('Cyrillic invoice name finds the Latin product and vice versa', () {
    final m = ProductMatcher(catalog);
    final cola = m.match('Кока-Кола 1,5 л ПЭТ');
    expect(cola.first.entry.id, 'cola15');
    expect(cola.first.band, isNot(MatchBand.unmatched));
    expect(m.match('Сут 3,2% 1 л').first.entry.id, 'sut');
    expect(m.match('Shakar 1 kg').first.entry.id, 'shakar');
    expect(m.match('Shakar 1 kg').first.score, greaterThanOrEqualTo(0.85));
  });

  test('size conflict: 0.5 l is not the 1.5 l product', () {
    final m = ProductMatcher(catalog);
    final r = m.match('Кока-Кола 0,5 л');
    expect(r.first.entry.id, 'cola05');
    final wrong = r.where((x) => x.entry.id == 'cola15').firstOrNull;
    if (wrong != null) expect(wrong.band, MatchBand.unmatched);
  });

  test('barcode and SKU exact, with scan spellings', () {
    final m = ProductMatcher(catalog);
    expect(m.match('что-то', codes: ['5449000000439']).single.kind, MatchKind.code);
    expect(m.match('что-то', codes: ['KF-1']).single.entry.id, 'kefir');
    expect(m.match('x', codes: ['05449000000439']).single.entry.id, 'cola15', reason: 'GTIN-14 → EAN-13');
  });

  test('alias of the supplier wins with 0.99', () {
    final m = ProductMatcher(catalog, aliases: {normalizeName('Тортилья ассорти'): 'kefir'});
    final r = m.match('Тортилья ассорти').single;
    expect(r.entry.id, 'kefir');
    expect(r.score, 0.99);
    expect(r.kind, MatchKind.alias);
  });

  test('a product of this supplier is preferred', () {
    // Without the supplier the other tea is closer; the supplier's own
    // product wins only through the supplier bonus.
    const mint = CatalogEntry(id: 'mint', name: 'Чай зелёный 100г мята');
    const jasmine = CatalogEntry(id: 'jasmine', name: 'Чай зелёный 100г жасминовый', supplierIds: {'s1'});
    final without = ProductMatcher([mint, jasmine]).match('Чай зелёный 100 г');
    final withSup = ProductMatcher([mint, jasmine], supplierId: 's1').match('Чай зелёный 100 г');
    expect(without.first.entry.id, 'mint');
    expect(withSup.first.entry.id, 'jasmine');
    double scoreOf(List<ProductMatch> r, String id) => r.firstWhere((m) => m.entry.id == id).score;
    expect(scoreOf(withSup, 'jasmine'), greaterThan(scoreOf(without, 'jasmine')));
    expect(scoreOf(withSup, 'mint'), scoreOf(without, 'mint'), reason: 'another supplier: no bonus');
  });

  test('bands', () {
    expect(bandOf(0.9), MatchBand.auto);
    expect(bandOf(0.7), MatchBand.suggested);
    expect(bandOf(0.3), MatchBand.unmatched);
    expect(ProductMatcher(catalog).match('Совсем другой товар XYZ').where((m) => m.band != MatchBand.unmatched),
        isEmpty);
  });

  test('company names without legal forms', () {
    expect(normalizeCompanyName('ООО "Барака Савдо"'), normalizeCompanyName('Baraka Savdo MChJ'));
    expect(nameSimilarity(normalizeCompanyName('"Toshkent Non" MChJ'), normalizeCompanyName('Тошкент Нон')),
        greaterThan(0.8));
  });

  group('similar (the «похожий товар» warning)', () {
    test('lists every product with the same name, not just the first', () {
      const a = CatalogEntry(id: 'a', name: 'Сахар 1 кг');
      const b = CatalogEntry(id: 'b', name: 'Sahar 1kg');
      const c = CatalogEntry(id: 'c', name: 'Соль 1 кг');
      final r = ProductMatcher([a, b, c]).similar('сахар 1000 гр');
      expect(r.map((m) => m.entry.id).toSet(), {'a', 'b'});
      expect(r.every((m) => m.kind == MatchKind.name && m.score == 0.97), isTrue);
    });

    test('an exact name hit keeps its fuzzy neighbours', () {
      final r = ProductMatcher(catalog).similar('Чай зелёный 100г');
      expect(r.first.entry.id, 'choy');
      expect(r.first.kind, MatchKind.name);
      expect(r.map((m) => m.entry.id), contains('choy2'), reason: 'match() would stop at the exact hit');
    });

    test('a code hit (barcode or SKU, any scan spelling) scores 1.0, with the name hits', () {
      final m = ProductMatcher(catalog);
      final byGtin = m.similar('Новый товар', codes: ['05449000000439']);
      expect(byGtin.single.entry.id, 'cola15');
      expect(byGtin.single.kind, MatchKind.code);
      expect(byGtin.single.score, 1.0);
      final bySku = m.similar('Kefir 1% 1 l', codes: ['KF-1']);
      expect(bySku.single.entry.id, 'kefir', reason: 'one entry per product, best score kept');
      expect(bySku.single.score, 1.0);
      expect(m.similar('x', codes: ['', '  ']), isEmpty, reason: 'blank codes and a junk name find nothing');
    });

    test('excluded ids never appear (the product itself, the source of a copy)', () {
      final m = ProductMatcher(catalog);
      expect(m.similar('Чай зелёный 100г', exclude: {'choy'}).map((x) => x.entry.id), isNot(contains('choy')));
      expect(m.similar('Coca-Cola 1.5 L (копия)', exclude: {'cola15'}).map((x) => x.entry.id),
          isNot(contains('cola15')));
    });

    test('a copy of a product still finds its source when not excluded', () {
      final r = ProductMatcher(catalog).similar('Coca-Cola 1.5 L (копия)');
      expect(r.first.entry.id, 'cola15');
    });

    test('0.5 l is not reported as the 1.5 l product', () {
      final r = ProductMatcher(catalog).similar('Кока-Кола 0,5 л');
      expect(r.first.entry.id, 'cola05');
      expect(r.map((m) => m.entry.id), isNot(contains('cola15')));
    });

    test('Cyrillic finds Latin; weak matches stay under minScore', () {
      final m = ProductMatcher(catalog);
      expect(m.similar('Шакар 1 кг').first.entry.id, 'shakar');
      expect(m.similar('Shakar 1 kg').first.entry.id, 'shakar');
      expect(m.similar('Совсем другой товар XYZ'), isEmpty);
      expect(m.similar(''), isEmpty);
    });

    test('phones: memory, RAM and colour tell products apart', () {
      const black128 = CatalogEntry(id: 'b128', name: 'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный');
      const black256 = CatalogEntry(id: 'b256', name: 'iPhone 15, 256 ГБ, ОЗУ 6 ГБ, Чёрный');
      const blue128 = CatalogEntry(id: 'u128', name: 'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Синий');
      const a55x8 = CatalogEntry(id: 'a8', name: 'Samsung Galaxy A55, 256 ГБ, ОЗУ 8 ГБ, Синий');
      const a55x12 = CatalogEntry(id: 'a12', name: 'Samsung Galaxy A55, 256 ГБ, ОЗУ 12 ГБ, Синий');
      final m = ProductMatcher([black128, black256, blue128, a55x8, a55x12]);
      expect(normalizeName('iPhone 15 1 ТБ'), normalizeName('iphone 15 1024gb'));
      // The same phone in other words is a duplicate.
      final same = m.similar('iphone 15 128gb 6gb ram qora');
      expect(same.first.entry.id, 'b128');
      expect(same.first.score, greaterThanOrEqualTo(0.85));
      // Another memory, RAM or colour is not.
      final ids = m.similar('iPhone 15, 512 ГБ, ОЗУ 6 ГБ, Чёрный').map((x) => x.entry.id);
      expect(ids, isNot(contains('b128')));
      expect(ids, isNot(contains('b256')));
      expect(m.similar('iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Белый').map((x) => x.entry.id), isNot(contains('b128')));
      expect(m.similar('iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Koʻk').first.entry.id, 'u128', reason: 'uz «Koʻk» = blue');
      expect(m.similar('Samsung Galaxy A55, 256 ГБ, ОЗУ 12 ГБ, Синий').map((x) => x.entry.id), ['a12']);
    });

    test('light blue is not blue; titanium grey is not titanium black; 8/256 means RAM 8, memory 256', () {
      const blue = CatalogEntry(id: 'blue', name: 'Redmi 13, 256 ГБ, ОЗУ 8 ГБ, Синий');
      const lightBlue = CatalogEntry(id: 'lblue', name: 'Redmi 13, 256 ГБ, ОЗУ 8 ГБ, Голубой');
      const tGray = CatalogEntry(id: 'tg', name: 'iPhone 16 Pro 256GB Titanium Gray');
      final m = ProductMatcher([blue, lightBlue, tGray]);
      expect(m.similar('Redmi 13 8/256GB Light blue').map((x) => x.entry.id), ['lblue']);
      expect(m.similar('Redmi 13, 256 GB, RAM 8 GB, Light blue').map((x) => x.entry.id), ['lblue']);
      expect(m.similar('Redmi 13, 256 ГБ, ОЗУ 8 ГБ, Ачык көк').map((x) => x.entry.id), ['lblue']);
      expect(m.similar('Redmi 13 8/256GB синий').map((x) => x.entry.id), ['blue']);
      expect(m.similar('Redmi 13 12/256GB синий'), isEmpty, reason: 'RAM 12 is another phone');
      expect(m.similar('iPhone 16 Pro 256GB Titanium Black').map((x) => x.entry.id), isNot(contains('tg')));
      expect(normalizeName('Redmi 8/256 ГБ'), 'redmi 8gb 256gb');
    });

    test('colour words in ordinary names: green tea is not black tea', () {
      const green = CatalogEntry(id: 'g', name: 'Чай зелёный 100г');
      const black = CatalogEntry(id: 'k', name: 'Чай чёрный 100г');
      final m = ProductMatcher([green, black]);
      expect(m.similar('Чай черный 100 г').map((x) => x.entry.id), ['k']);
      expect(m.similar('Chay yashil 100g').first.entry.id, 'g', reason: 'uz «yashil» = green');
      expect(m.similar('Чай зелёный 100г').single.entry.id, 'g');
    });

    test('top limits the list; archived products are matched and flagged', () {
      final many = [for (var i = 0; i < 8; i++) CatalogEntry(id: 'p$i', name: 'Хлеб белый', active: i.isEven)];
      final r = ProductMatcher(many).similar('Хлеб белый', top: 3);
      expect(r.length, 3);
      expect(ProductMatcher(many).similar('Хлеб белый', top: 10).where((m) => !m.entry.active).length, 4);
    });
  });

  group('aliases codec (G4)', () {
    test('two device keys merge, newest wins', () {
      final a = encodeAliases({'x': const AliasEntry('p1', 100), 'y': const AliasEntry('p2', 100)});
      final b = encodeAliases({'x': const AliasEntry('p3', 200)});
      expect(mergeAliases([a, b, null, 'garbage']), {'x': 'p3', 'y': 'p2'});
    });

    test('cap keeps the newest entries', () {
      final m = {for (var i = 0; i < aliasCapPerKey + 20; i++) 'n$i': AliasEntry('p$i', i)};
      final d = decodeAliases(encodeAliases(m));
      expect(d.length, aliasCapPerKey);
      expect(d.containsKey('n0'), isFalse);
      expect(d.containsKey('n${aliasCapPerKey + 19}'), isTrue);
    });

    test('keys are per supplier and device', () {
      expect(invoiceAliasKey('s1', 'B'), 'inv_alias.s1.B');
      expect(invoiceAliasKey(null, null), 'inv_alias._._');
    });
  });
}
