// «Привести телефоны к формату» (the owner, 2026-12-05: «мы уже ввели товары
// как Poco C85 5G 8/256 black — те, что сделаны до этого, приведи к
// нынешнему формату»): names typed by hand with the memory in free form are
// read into the 1.1.6 chips format «{model}, {memory}, ОЗУ {ram}, {colour}»
// in the UI language. Sure ones are proposed ticked, doubtful ones unticked
// with the reason; accessories, ordinary products and names already in the
// format are left alone.
import 'package:dreampos/features/catalog/phone_specs_ui.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m04_catalog/domain/phone_name_convert.dart';
import 'package:dreampos/modules/m04_catalog/domain/phone_specs.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart' show ProductBrief;
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ru = L.of('ru');
  final labels = phoneSpecLabels(ru);
  final formats = phoneSpecLabelSets(ru);
  PhoneNameProposal? propose(String name, {PhoneSpecLabels? l}) =>
      proposePhoneName(name, l ?? labels, formats: formats);

  // name typed by hand → the proposed name (sure)
  const sure = <String, String>{
    'Poco C85 5G 8/256 black': 'Poco C85 5G, 256 ГБ, ОЗУ 8 ГБ, Чёрный',
    'iPhone 13 128gb blue': 'iPhone 13, 128 ГБ, Синий',
    'Redmi Note 13 Pro 8+256 Midnight Black': 'Redmi Note 13 Pro, 256 ГБ, ОЗУ 8 ГБ, Midnight Black',
    'Samsung A15 4/128 Голубой': 'Samsung A15, 128 ГБ, ОЗУ 4 ГБ, Голубой',
    'Tecno Spark 20 8/256 qora': 'Tecno Spark 20, 256 ГБ, ОЗУ 8 ГБ, Чёрный',
    'Redmi 13C 8GB/256GB Navy Blue': 'Redmi 13C, 256 ГБ, ОЗУ 8 ГБ, Navy Blue',
    'Galaxy A55 8/256gb': 'Galaxy A55, 256 ГБ, ОЗУ 8 ГБ',
    'Galaxy A15 128Gb': 'Galaxy A15, 128 ГБ',
    'Galaxy A06 4/64 GB': 'Galaxy A06, 64 ГБ, ОЗУ 4 ГБ',
    'Redmi 12C 4 / 128 серый': 'Redmi 12C, 128 ГБ, ОЗУ 4 ГБ, Серый',
    'iPhone 15 Pro 256 ГБ Natural Titanium': 'iPhone 15 Pro, 256 ГБ, Natural Titanium',
    'iPhone 15 Pro Max 1TB белый': 'iPhone 15 Pro Max, 1 ТБ, Белый',
    'iPhone 16 Pro 1 ТБ Титан': 'iPhone 16 Pro, 1 ТБ, Титановый',
    'Galaxy S24 Ultra 12/1TB Titanium Gray': 'Galaxy S24 Ultra, 1 ТБ, ОЗУ 12 ГБ, Titanium Gray',
    'Galaxy S24 Ultra 12+512 Titanium Black': 'Galaxy S24 Ultra, 512 ГБ, ОЗУ 12 ГБ, Titanium Black',
    'Redmi 9A 2/32 серый': 'Redmi 9A, 32 ГБ, ОЗУ 2 ГБ, Серый',
    'Honor X8b 8+128 Titanium Silver': 'Honor X8b, 128 ГБ, ОЗУ 8 ГБ, Titanium Silver',
    'Infinix Hot 40i 4/64 Kumushrang': 'Infinix Hot 40i, 64 ГБ, ОЗУ 4 ГБ, Серебристый',
    'Redmi Note 12 6/128 ko‘k': 'Redmi Note 12, 128 ГБ, ОЗУ 6 ГБ, Синий',
    'Redmi Note 12 6/128 koʻk': 'Redmi Note 12, 128 ГБ, ОЗУ 6 ГБ, Синий',
    "Redmi Note 12 6/128 ko'k": 'Redmi Note 12, 128 ГБ, ОЗУ 6 ГБ, Синий',
    'Vivo Y17s 4/128 Кара': 'Vivo Y17s, 128 ГБ, ОЗУ 4 ГБ, Чёрный',
    'Realme C55 8/256 жашыл': 'Realme C55, 256 ГБ, ОЗУ 8 ГБ, Зелёный',
    'Realme C53 6/128 Oltin': 'Realme C53, 128 ГБ, ОЗУ 6 ГБ, Золотой',
    'iPhone 14 128GB Purple': 'iPhone 14, 128 ГБ, Фиолетовый',
    'iPhone 14 Plus 128gb Yellow': 'iPhone 14 Plus, 128 ГБ, Жёлтый',
    'iPhone 15 128GB pink': 'iPhone 15, 128 ГБ, Розовый',
    'iPhone 11 64gb RED': 'iPhone 11, 64 ГБ, Красный',
    'Samsung A05 4/64 light blue': 'Samsung A05, 64 ГБ, ОЗУ 4 ГБ, Голубой',
    'Samsung Galaxy A25 6/128 Ачык көк': 'Samsung Galaxy A25, 128 ГБ, ОЗУ 6 ГБ, Голубой',
    'Samsung A35 8/256 Havorang': 'Samsung A35, 256 ГБ, ОЗУ 8 ГБ, Голубой',
    'Poco X6 Pro 5G 12/512 Grey': 'Poco X6 Pro 5G, 512 ГБ, ОЗУ 12 ГБ, Серый',
    'Poco X6 Pro 12/512 5G Yellow': 'Poco X6 Pro 5G, 512 ГБ, ОЗУ 12 ГБ, Жёлтый',
    'Poco M6 Pro 8/256 Чёрная': 'Poco M6 Pro, 256 ГБ, ОЗУ 8 ГБ, Чёрный',
    'Poco M6 8/256 ЧЕРНЫЙ': 'Poco M6, 256 ГБ, ОЗУ 8 ГБ, Чёрный',
    'Poco F6 12/512 зелёный': 'Poco F6, 512 ГБ, ОЗУ 12 ГБ, Зелёный',
    'Redmi Note 13 Pro (8/256) Black': 'Redmi Note 13 Pro, 256 ГБ, ОЗУ 8 ГБ, Чёрный',
    'Redmi Note 13 8/256 NFC Black': 'Redmi Note 13 NFC, 256 ГБ, ОЗУ 8 ГБ, Чёрный',
    'Samsung Galaxy A15 4GB/128GB Dual SIM Black': 'Samsung Galaxy A15 Dual SIM, 128 ГБ, ОЗУ 4 ГБ, Чёрный',
    'Samsung Galaxy A15 (SM-A155F) 4/128 Black': 'Samsung Galaxy A15 (SM-A155F), 128 ГБ, ОЗУ 4 ГБ, Чёрный',
    'iPhone 13 Blue 128GB': 'iPhone 13, 128 ГБ, Синий',
    'Galaxy A15 Light Blue 4/128': 'Galaxy A15, 128 ГБ, ОЗУ 4 ГБ, Голубой',
    'Black Shark 4 8/128': 'Black Shark 4, 128 ГБ, ОЗУ 8 ГБ',
    'Xiaomi 14T 12GB RAM 256GB Titan Gray': 'Xiaomi 14T, 256 ГБ, ОЗУ 12 ГБ, Titan Gray',
    'Tecno Camon 20 RAM 8GB ROM 256GB': 'Tecno Camon 20, 256 ГБ, ОЗУ 8 ГБ',
    'Tecno Pova 6 ОЗУ 8 ГБ 256 ГБ синий': 'Tecno Pova 6, 256 ГБ, ОЗУ 8 ГБ, Синий',
    'Galaxy S23+ 8/256 Cream': 'Galaxy S23+, 256 ГБ, ОЗУ 8 ГБ, Cream',
    'Redmi Note 12+ 8/256 white': 'Redmi Note 12+, 256 ГБ, ОЗУ 8 ГБ, Белый',
    'iPhone 15, 128 Гб': 'iPhone 15, 128 ГБ',
    'iPhone 15 128 ГБ ОЗУ 6 ГБ Чёрный': 'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный',
    'Redmi 13 128GB 8GB RAM Black': 'Redmi 13, 128 ГБ, ОЗУ 8 ГБ, Чёрный',
    'Samsung A15, 4/128, Голубой': 'Samsung A15, 128 ГБ, ОЗУ 4 ГБ, Голубой',
    'Samsung A15 4/128 тёмно-синий': 'Samsung A15, 128 ГБ, ОЗУ 4 ГБ, Тёмно-синий',
    'Nokia G21 4/64 Nordic Blue': 'Nokia G21, 64 ГБ, ОЗУ 4 ГБ, Nordic Blue',
    'Galaxy S23 8/256 Phantom Black': 'Galaxy S23, 256 ГБ, ОЗУ 8 ГБ, Phantom Black',
    'iPhone 16 Pro 256GB Desert Titanium': 'iPhone 16 Pro, 256 ГБ, Desert Titanium',
    'Redmi A3 3/64 Midnight': 'Redmi A3, 64 ГБ, ОЗУ 3 ГБ, Midnight',
    'OnePlus Nord 8+256 brown': 'OnePlus Nord, 256 ГБ, ОЗУ 8 ГБ, Brown',
    'Tecno Spark Go 2024 3/64': 'Tecno Spark Go 2024, 64 ГБ, ОЗУ 3 ГБ',
    'Смартфон Redmi 13 6/128 Midnight Black': 'Смартфон Redmi 13, 128 ГБ, ОЗУ 6 ГБ, Midnight Black',
    'Galaxy S21 FE  8/128   Olive': 'Galaxy S21 FE, 128 ГБ, ОЗУ 8 ГБ, Olive',
  };

  // name → (proposed name, doubts)
  final unsure = <String, (String, Set<PhoneNameDoubt>)>{
    'Samsung A05 64 black': ('Samsung A05, 64 ГБ, Чёрный', {PhoneNameDoubt.bareNumber}),
    'iPhone 16 128': ('iPhone 16, 128 ГБ', {PhoneNameDoubt.bareNumber}),
    'Poco X6 8gb black': ('Poco X6, ОЗУ 8 ГБ, Чёрный', {PhoneNameDoubt.oneSize}),
    'Galaxy J7 16GB': ('Galaxy J7, 16 ГБ', {PhoneNameDoubt.oneSize}),
    'iPhone 13 128gb 256gb': ('iPhone 13, 128 ГБ', {PhoneNameDoubt.twoSizes}),
    'Redmi 12 8/128 256GB black': ('Redmi 12, 128 ГБ, ОЗУ 8 ГБ, Чёрный', {PhoneNameDoubt.twoSizes}),
    'Redmi 12 256/8 black': ('Redmi 12, 256 ГБ, ОЗУ 8 ГБ, Чёрный', {PhoneNameDoubt.order}),
    'Poco X6 8/256 Aurora': ('Poco X6 Aurora, 256 ГБ, ОЗУ 8 ГБ', {PhoneNameDoubt.unknownWord}),
    'iPhone 13 128gb Starlight Edition подарок коробка': (
      'iPhone 13 Edition подарок коробка, 128 ГБ, Starlight',
      {PhoneNameDoubt.unknownWord}
    ),
    // Not colour words before the colour (review 2026-12-06): an unknown
    // word, never a made-up «другой цвет» proposed ticked.
    'iPhone 12 64GB Б/У Black': ('iPhone 12 Б У, 64 ГБ, Чёрный', {PhoneNameDoubt.unknownWord}),
    'iPhone 13 128GB LL/A Black': ('iPhone 13 LL A, 128 ГБ, Чёрный', {PhoneNameDoubt.unknownWord}),
    'iPhone 13 128GB Original Black': ('iPhone 13 Original, 128 ГБ, Чёрный', {PhoneNameDoubt.unknownWord}),
    'iPhone 15 128GB ЕАС чёрный': ('iPhone 15 ЕАС, 128 ГБ, Чёрный', {PhoneNameDoubt.unknownWord}),
    'Samsung A15 4/128 Gift Box Black': ('Samsung A15 Gift Box, 128 ГБ, ОЗУ 4 ГБ, Чёрный', {PhoneNameDoubt.unknownWord}),
    'iPhone 11 128GB Dubai Red': ('iPhone 11 Dubai, 128 ГБ, Красный', {PhoneNameDoubt.unknownWord}),
    'Карта памяти 64GB': ('Карта памяти, 64 ГБ', {PhoneNameDoubt.accessory}),
    'Флешка Kingston 32GB': ('Флешка Kingston, 32 ГБ', {PhoneNameDoubt.accessory}),
    'MicroSD SanDisk 128 GB': ('MicroSD SanDisk, 128 ГБ', {PhoneNameDoubt.accessory}),
  };

  // left alone
  const untouched = [
    'Чехол iPhone 13',
    'Кабель Type-C 1m',
    'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный', // already in the format
    'iPhone 15, 128 GB, RAM 6 GB, Qora', // the format of a uz till
    'Redmi Note 13, 1 ТБ, Голубой',
    // the chips' format with a colour typed by hand («другой цвет»)
    'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, чёрный',
    'Galaxy A15, 128 ГБ, Midnight Black',
    'Galaxy A15',
    'Xiaomi Redmi A3 Black',
    'iPhone 16',
    'Galaxy A32',
    'Молоко 1л',
    'Сим-карта 1/2',
    'Зарядка 20W',
    'Наушники AirPods Pro 2',
    'Powerbank 10000mAh',
    'Тариф 10GB',
    'Samsung 32 дюйма',
    '8/256 black', // no model
    'Футболка, белый',
    '',
  ];

  group('sure', () {
    for (final e in sure.entries) {
      test(e.key, () {
        final p = propose(e.key);
        expect(p, isNotNull);
        expect(p!.name, e.value);
        expect(p.doubts, isEmpty);
        expect(p.sure, isTrue);
      });
    }
  });

  group('not sure: proposed unticked with the reason', () {
    for (final e in unsure.entries) {
      test(e.key, () {
        final p = propose(e.key);
        expect(p, isNotNull);
        expect(p!.name, e.value.$1);
        expect(p.doubts, e.value.$2);
        expect(p.sure, isFalse);
      });
    }
    test('the unknown words are named', () {
      expect(propose('Poco X6 8/256 Aurora')!.unknownWords, ['Aurora']);
    });
  });

  group('left alone', () {
    for (final n in untouched) {
      test(n.isEmpty ? '(empty)' : n, () => expect(propose(n), isNull));
    }
  });

  test('every proposal reads back as a chips name with the same model and specs', () {
    for (final n in [...sure.keys, ...unsure.keys]) {
      final p = propose(n)!;
      final back = readPhoneName(p.name, formats);
      expect(back, isNotNull, reason: n);
      expect(back!.model, p.model, reason: n);
      expect(back.specs.storageGb, p.specs.storageGb, reason: n);
      expect(back.specs.ramGb, p.specs.ramGb, reason: n);
      expect(back.specs.color, p.specs.color, reason: n);
      expect(propose(p.name), isNull, reason: 'a converted name is not converted again: $n');
    }
  });

  test('the labels of the UI language', () {
    String inLang(String code) => propose('Poco C85 5G 8/256 black', l: phoneSpecLabels(L.of(code)))!.name;
    expect(inLang('ru'), 'Poco C85 5G, 256 ГБ, ОЗУ 8 ГБ, Чёрный');
    expect(inLang('uz'), 'Poco C85 5G, 256 GB, RAM 8 GB, Qora');
    expect(inLang('ky'), 'Poco C85 5G, 256 ГБ, ОЗУ 8 ГБ, Кара');
    expect(inLang('en'), 'Poco C85 5G, 256 GB, RAM 8 GB, Black');
    final uz = phoneSpecLabels(L.of('uz'));
    expect(propose('iPhone 15 Pro Max 1TB Голубой', l: uz)!.name, 'iPhone 15 Pro Max, 1 TB, Havorang');
  });

  group('planPhoneRenames', () {
    ProductBrief b(String id, String name, {bool active = true}) =>
        (id: id, name: name, sku: null, barcode: null, unit: 'pcs', active: active, price: 0);

    test('active products only, sorted by name; the rest stays out', () {
      final plan = planPhoneRenames([
        b('1', 'Tecno Spark 20 8/256 qora'),
        b('2', 'Чехол iPhone 13'),
        b('3', 'iPhone 13 128gb blue'),
        b('4', 'Galaxy A15 4/128 black', active: false),
        b('5', 'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный'),
      ], labels, formats: formats);
      expect([for (final i in plan) i.id], ['3', '1']);
      expect(plan.first.from, 'iPhone 13 128gb blue');
      expect(plan.first.to, 'iPhone 13, 128 ГБ, Синий');
      expect(plan.every((i) => i.sure), isTrue);
    });

    test('a name another product has, or two products getting one name: not sure', () {
      final plan = planPhoneRenames([
        b('a', 'Poco C85 5G 8/256 black'),
        b('b', 'Poco C85 5G 8/256 чёрный'),
        b('c', 'iPhone 13 128gb blue'),
        b('d', 'iPhone 13, 128 ГБ, Синий'), // made by the chips
        b('e', 'iPhone 13 256gb blue'),
        b('f', 'Redmi 12 8/128 black'),
        b('g', 'redmi 12, 128 гб, озу 8 гб, чёрный', active: false),
      ], labels, formats: formats);
      final byId = {for (final i in plan) i.id: i};
      expect(byId['a']!.proposal.doubts, {PhoneNameDoubt.sameName});
      expect(byId['b']!.proposal.doubts, {PhoneNameDoubt.sameName});
      expect(byId['c']!.proposal.doubts, {PhoneNameDoubt.sameName});
      expect(byId['e']!.sure, isTrue, reason: '256 GB is another phone: names never merge');
      expect(byId['f']!.proposal.doubts, {PhoneNameDoubt.sameName}, reason: 'an archived one counts (any case)');
      expect(byId.containsKey('d'), isFalse);
    });
  });
}
