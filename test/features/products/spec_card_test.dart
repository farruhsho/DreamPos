// «Печать характеристик» and «Не заполнено»: the pure rules (no widgets, no
// DB): what the card reads from a product, how much of it fits, the
// barcode kind, the editor's phone template and the gaps of a product.
import 'package:dreampos/features/catalog/phone_specs_ui.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m04_catalog/domain/phone_specs.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart';
import 'package:dreampos/modules/m04_catalog/domain/spec_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseSpecText', () {
    test('«Ключ: значение» lines are rows, other lines are text, in order', () {
      final t = parseSpecText('Экран: 6,1" OLED\n'
          '  Процессор :  A16 Bionic  \n'
          '\n'
          'Новый, запечатан.\n'
          '- SIM: nano-SIM + eSIM\n'
          '• Основная камера: 48 Мп + 12 Мп');
      expect(t.rows.map((r) => '${r.key}=${r.value}'),
          ['Экран=6,1" OLED', 'Процессор=A16 Bionic', 'SIM=nano-SIM + eSIM', 'Основная камера=48 Мп + 12 Мп']);
      expect(t.notes, ['Новый, запечатан.']);
    });

    test('the value keeps its own colons («Время работы: 10:30»)', () {
      final t = parseSpecText('Время зарядки: 1:30 ч');
      expect(t.rows.single, (key: 'Время зарядки', value: '1:30 ч'));
    });

    test('a sentence, a link or a time stays text; an empty value is skipped', () {
      final t = parseSpecText('Внимание, телефон без коробки и зарядки, только кабель: так дешевле\n'
          'https://example.com/iphone\n'
          '10:30\n'
          'Экран:\n'
          'ОС:   ');
      expect(t.rows, isEmpty);
      expect(t.notes, [
        'Внимание, телефон без коробки и зарядки, только кабель: так дешевле',
        'https://example.com/iphone',
        '10:30',
      ]);
    });

    test('null and blank descriptions are empty', () {
      expect(parseSpecText(null).isEmpty, isTrue);
      expect(parseSpecText(' \n \n').isEmpty, isTrue);
    });

    test('uz text with ʻ ʼ reads the same way', () {
      final t = parseSpecText('Oʻrnatilgan xotira: 128 GB\nMaʼlumot: yangi');
      expect(t.rows.map((r) => r.key), ['Oʻrnatilgan xotira', 'Maʼlumot']);
    });
  });

  group('phoneSpecParts (phone parts from the name; the price tag reads the same)', () {
    final ruL = L.of('ru');
    final ru = phoneSpecLabels(ruL);
    final sets = phoneSpecLabelSets(ruL);

    test('a name written by the chips: model, memory, RAM, colour', () {
      final name = composePhoneName('iPhone 15', PhoneSpecs(storageGb: 128, ramGb: 6, color: PhoneColor.black), ru);
      final t = phoneSpecParts(name, sets, ruL)!;
      expect(t.model, 'iPhone 15');
      expect(t.parts, [('Память', '128 ГБ'), ('ОЗУ', '6 ГБ'), ('Цвет', 'Чёрный')]);
    });

    test('a typed colour and 1 TB', () {
      final t = phoneSpecParts('Galaxy S24 Ultra, 1 ТБ, ОЗУ 12 ГБ, Мятный', sets, ruL)!;
      expect(t.model, 'Galaxy S24 Ultra');
      expect(t.parts, [('Память', '1 ТБ'), ('ОЗУ', '12 ГБ'), ('Цвет', 'Мятный')]);
    });

    test('a name written on a uz till is read on a ru one; values as written or in the given language', () {
      final uzL = L.of('uz');
      final uz = phoneSpecLabels(uzL);
      final name = composePhoneName('Redmi 13', PhoneSpecs(storageGb: 256, color: PhoneColor.blue), uz);
      final asWritten = phoneSpecParts(name, sets, ruL)!;
      expect(asWritten.model, 'Redmi 13');
      expect(asWritten.parts.map((p) => p.$2), [uz.size(256), uz.color(PhoneColor.blue)]);
      final inRu = phoneSpecParts(name, sets, ruL, values: ru)!;
      expect(inRu.parts, [('Память', '256 ГБ'), ('Цвет', 'Синий')]);
    });

    test('any other name has no phone parts', () {
      for (final n in ['Чехол силиконовый, прозрачный', 'iPhone 13 128Gb', 'Футболка, белый']) {
        expect(phoneSpecParts(n, sets, ruL), isNull, reason: n);
      }
    });
  });

  group('specCardBarcode', () {
    test('EAN-13 when valid, else Code 128, none when it cannot be encoded', () {
      expect(specCardBarcode('4006381333931'), SpecBarcode.ean13);
      expect(specCardBarcode(Ean13.internal(42)), SpecBarcode.ean13);
      expect(specCardBarcode('4006381333932'), SpecBarcode.code128, reason: 'wrong check digit');
      expect(specCardBarcode('96385074'), SpecBarcode.code128, reason: 'EAN-8 prints as Code 128 on the card');
      expect(specCardBarcode('SM-A556B'), SpecBarcode.code128);
      expect(specCardBarcode(' 4006381333931 '), SpecBarcode.ean13);
      expect(specCardBarcode('Код-1'), isNull);
      expect(specCardBarcode(''), isNull);
      expect(specCardBarcode(null), isNull);
    });
  });

  group('card layout', () {
    SpecText rows(int n, {List<String> notes = const []}) =>
        SpecText([for (var i = 0; i < n; i++) (key: 'Ключ $i', value: 'Значение $i')], notes);

    test('formats: one card per A4 / A5 page, four A6 per A4 sheet', () {
      expect(SpecCardFormat.a4.sheetsFor(3), 3);
      expect(SpecCardFormat.a5.sheetsFor(1), 1);
      expect(SpecCardFormat.a6.sheetsFor(1), 1);
      expect(SpecCardFormat.a6.sheetsFor(4), 1);
      expect(SpecCardFormat.a6.sheetsFor(5), 2);
      expect(SpecCardFormat.a6.sheetsFor(0), 0);
      expect(SpecCardFormat.a4.scale, 2);
      expect(SpecCardFormat.a5.scale, closeTo(1.414, 0.001));
    });

    test('the room shrinks for a photo, the badges and the wholesale line', () {
      final plain = specCardRoom(badges: false);
      expect(plain, specCardMaxLines);
      expect(specCardRoom(badges: true), lessThan(plain));
      expect(specCardRoom(badges: true, photo: true), lessThan(specCardRoom(badges: true)));
      expect(specCardRoom(badges: true, photo: true, wholesale: true),
          specCardRoom(badges: true, photo: true) - 1);
    });

    test('rows first, in order, then notes in what is left', () {
      final fit = fitSpecText(rows(3, notes: ['Новый.', 'Гарантия магазина.']), roomLines: 5);
      expect(fit.rows.length, 3);
      expect(fit.notes, ['Новый.', 'Гарантия магазина.']);
      expect(fit.cut, isFalse);
    });

    test('too many rows: the first ones that fit, and cut is told', () {
      final fit = fitSpecText(rows(20, notes: ['Текст']), roomLines: 8);
      expect(fit.rows.map((r) => r.key), [for (var i = 0; i < 8; i++) 'Ключ $i']);
      expect(fit.notes, isEmpty);
      expect(fit.cut, isTrue);
    });

    test('a long value takes two lines', () {
      final long = (key: 'Экран', value: 'x' * (specCardValueChars + 1));
      expect(specRowLines(long), 2);
      final fit = fitSpecText(SpecText([long, long, long], const []), roomLines: 5);
      expect(fit.rows.length, 2);
    });

    test('a long note is skipped when it does not fit; notes take at most a few lines', () {
      final fit = fitSpecText(SpecText(const [], ['a' * (specCardLineChars * 3), 'короткая']), roomLines: 12);
      expect(fit.notes.length, 2);
      final tight = fitSpecText(SpecText(const [], ['a' * (specCardLineChars * 5)]), roomLines: 12);
      expect(tight.notes, isEmpty, reason: 'more than specCardMaxNoteLines lines');
    });
  });

  group('appendSpecTemplate («Шаблон телефона»)', () {
    const keys = ['Экран', 'Процессор', 'ОС'];

    test('appends the keys after the text; the cursor goes after the first one', () {
      final r = appendSpecTemplate('Новый, запечатан.', keys);
      expect(r.text, 'Новый, запечатан.\nЭкран: \nПроцессор: \nОС: ');
      expect(r.text.substring(0, r.cursor), 'Новый, запечатан.\nЭкран: ');
    });

    test('keys already there (any case, with or without a value) are not repeated', () {
      final r = appendSpecTemplate('экран: 6,1"\nОС:', keys);
      expect(r.text, 'экран: 6,1"\nОС:\nПроцессор: ');
      expect(appendSpecTemplate(r.text, keys).cursor, isNull, reason: 'a second tap adds nothing');
    });

    test('an empty description gets just the keys', () {
      expect(appendSpecTemplate('', keys).text, 'Экран: \nПроцессор: \nОС: ');
    });
  });

  group('ProductGap', () {
    test('the gaps of a product', () {
      expect(productGapsOf(price: 1000, cost: 600, barcode: '1', categoryId: 'c', hasPhoto: true), isEmpty);
      expect(productGapsOf(price: 1000, cost: 0, barcode: ' ', categoryId: null, hasPhoto: false),
          [ProductGap.noCost, ProductGap.noBarcode, ProductGap.noCategory, ProductGap.noPhoto]);
      expect(productGapsOf(price: 500, cost: 600, barcode: '1', categoryId: 'c', hasPhoto: true),
          [ProductGap.belowCost]);
      expect(productGapsOf(price: 0, cost: 600, barcode: '1', categoryId: 'c', hasPhoto: true), [ProductGap.noPrice],
          reason: 'no price is not «below cost»');
      expect(productGapsOf(price: 0, cost: 0, barcode: '1', categoryId: 'c', hasPhoto: true),
          [ProductGap.noCost, ProductGap.noPrice]);
    });

    test('names, labels and who sees them', () {
      expect(ProductGap.byName('noCost'), ProductGap.noCost);
      expect(ProductGap.byName('nope'), isNull);
      expect(ProductGap.byName(null), isNull);
      expect(ProductGap.noCost.label, 'Без себестоимости');
      expect(ProductGap.belowCost.labelIn(L.of('uz')), 'Narx tannarxdan past');
      expect([for (final g in ProductGap.values) if (g.needsCost) g], [ProductGap.noCost, ProductGap.belowCost]);
      expect([for (final g in ProductGap.values) if (g.notifies) g],
          [ProductGap.noCost, ProductGap.belowCost, ProductGap.noPrice]);
      expect(ProductGap.noPhoto.sql, isNull);
      expect([for (final g in ProductGap.values) if (g != ProductGap.noPhoto) g.sql], everyElement(isNotNull));
    });
  });
}
