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
