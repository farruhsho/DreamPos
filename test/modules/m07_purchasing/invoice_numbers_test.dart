import 'package:dreampos/core/ocr/hocr.dart';
import 'package:dreampos/modules/m07_purchasing/domain/invoice/invoice_numbers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseAmount', () {
    test('formats', () {
      expect(parseAmount('1 250 000,00'), 1250000);
      expect(parseAmount('1.250.000,00'), 1250000);
      expect(parseAmount('1,250,000.00'), 1250000);
      expect(parseAmount('1250000'), 1250000);
      expect(parseAmount('12 500-00'), 12500);
      expect(parseAmount('0,5'), 0.5);
      expect(parseAmount('12500,5'), 12500.5);
      expect(parseAmount("345 000 so'm"), 345000);
      expect(parseAmount('14 500 сум'), 14500);
      expect(parseAmount('1,250'), 1250);
      expect(parseAmount('0,500', qty: true), 0.5);
      expect(parseAmount('abc'), isNull);
      expect(parseAmount('1.25.0'), isNull);
      expect(parseAmount('1.250,000.00'), isNull);
    });

    test('readings of a run of digit groups', () {
      final r = numberReadings(['4', '000', '200', '000']).map((x) => x.values).toList();
      expect(r, anyElement(equals([4000.0, 200000.0])));
      expect(r, anyElement(equals([4000200000.0])));
      expect(r.every((v) => !v.contains(0)), isTrue, reason: 'a 000 group never starts a number');
      final money = numberReadings(['9', '800,00', '294', '000,00']).map((x) => x.values).toList();
      expect(money, anyElement(equals([9800.0, 294000.0])));
    });
  });

  test('OCR confusables only inside numbers', () {
    expect(normalizeInvoiceText('1 25O 000,0O'), '1 250 000,00');
    expect(normalizeInvoiceText('l2 500'), '12 500');
    expect(normalizeInvoiceText('ООО "Ромашка" 4 OOO'), 'ООО "Ромашка" 4 000');
    expect(normalizeInvoiceText('10шт 2кг'), '10 шт 2 кг');
    expect(normalizeInvoiceText('Олейна'), 'Олейна');
    expect(normalizeInvoiceText("Oʻzbekiston | 5"), "O'zbekiston 5");
  });

  test('dates', () {
    final now = DateTime(2026, 12, 1);
    expect(findDates('от 14.11.2026', now: now), [DateTime(2026, 11, 14)]);
    expect(findDates('2026-11-03', now: now), [DateTime(2026, 11, 3)]);
    expect(findDates('03/11/26', now: now), [DateTime(2026, 11, 3)]);
    expect(findDates('«12» ноября 2026 г.', now: now), [DateTime(2026, 11, 12)]);
    expect(findDates('12-noyabr 2026', now: now), [DateTime(2026, 11, 12)]);
    expect(findDates('12 ноябр 2026 й.', now: now), [DateTime(2026, 11, 12)]);
    expect(findDates('31.02.2026', now: now), isEmpty);
    expect(findDates('01.01.2031', now: now), isEmpty);
  });

  test('INN', () {
    expect(findInns('ИНН 305123456'), ['305123456']);
    expect(findInns('STIR: 302998877'), ['302998877']);
    expect(findInns('ИНН/КПП 7707083893/773601001'), ['7707083893']);
    expect(findInns('тел 998901234567'), isEmpty);
  });

  test('invoice number normalization', () {
    expect(normalizeInvoiceNo('№ 0451'), '451');
    expect(normalizeInvoiceNo('451'), '451');
    expect(normalizeInvoiceNo('ФК-112'), normalizeInvoiceNo('фк 112'));
    expect(normalizeInvoiceNo('АВ-15'), normalizeInvoiceNo('AB15'), reason: 'Cyrillic look-alikes');
    expect(normalizeInvoiceNo('  '), isNull);
    expect(normalizeInvoiceNo('No. 77'), '77');
    expect(normalizeInvoiceNo('N 77'), '77');
    expect(normalizeInvoiceNo('N77'), '77');
    expect(normalizeInvoiceNo('N° 77'), '77');
    // A leading N / NO that is part of the number stays.
    expect(normalizeInvoiceNo('NK-112'), isNot(normalizeInvoiceNo('K-112')));
    expect(normalizeInvoiceNo('NK-112'), 'NK112');
    expect(normalizeInvoiceNo('NOV-15'), 'NOV15');
  });

  test('GTIN check digit', () {
    expect(isValidGtin('4870001234561'), isFalse);
    expect(isValidGtin('4607001771562'), isTrue);
    expect(isValidGtin('96385074'), isTrue);
    expect(isValidGtin('012345678905'), isTrue);
  });

  test('hOCR entities', () {
    expect(decodeEntities('&quot;A&amp;B&quot; &#39;x&#39; &#x41;'), '"A&B" \'x\' A');
  });
}
