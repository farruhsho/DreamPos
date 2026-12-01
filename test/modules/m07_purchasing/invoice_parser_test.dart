import 'package:dreampos/core/ocr/hocr.dart';
import 'package:dreampos/core/ocr/ocr_page.dart';
import 'package:dreampos/modules/m07_purchasing/domain/invoice/invoice_model.dart';
import 'package:dreampos/modules/m07_purchasing/domain/invoice/invoice_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/invoice_texts.dart';

void main() {
  final parser = InvoiceParser(now: DateTime(2026, 12, 1));

  void expectLine(ParsedLine l, String name, double qty, double price, double sum, {String? unit}) {
    expect(l.name, name);
    expect(l.qty, qty, reason: l.toString());
    expect(l.price, price, reason: l.toString());
    expect(l.sum, sum, reason: l.toString());
    expect(l.arithmetic, LineArithmetic.ok, reason: l.toString());
    if (unit != null) expect(l.unit, unit);
  }

  test('RU ТОРГ-12: header fields, wrapped name, total', () {
    final inv = parser.parseText(ruTorg12);
    expect(inv.number, '0451');
    expect(inv.date, DateTime(2026, 11, 14));
    expect(inv.supplierInn, '305123456');
    expect(inv.buyerInn, '301112223');
    expect(inv.supplierName, 'ООО "Барака Савдо"');
    expect(inv.layout, InvoiceLayout.header);
    expect(inv.lines, hasLength(2));
    expectLine(inv.lines[0], 'Кока-Кола 1,5 л ПЭТ', 24, 12500, 300000, unit: 'pcs');
    expectLine(inv.lines[1], 'Масло подсолнечное "Олейна" 1 л рафинированное', 12, 28900, 346800);
    expect(inv.lines[1].flags, contains(LineFlag.wrapped));
    expect(inv.total, 646800);
    expect(inv.warnings, isEmpty);
  });

  test('RU счёт-фактура with VAT columns', () {
    final inv = parser.parseText(ruVatInvoice);
    expect(inv.number, 'СФ-2026/118');
    expect(inv.date, DateTime(2026, 11, 2));
    expect(inv.supplierName, 'ООО «Оптовик Плюс»'.replaceAll('«', '"').replaceAll('»', '"'));
    expect(inv.lines, hasLength(2));
    expectLine(inv.lines[0], 'Сахар-песок 1 кг', 50, 13000, 650000, unit: 'kg');
    expect(inv.lines[0].vatRate, 12);
    expect(inv.lines[0].vatSum, 78000);
    expect(inv.lines[0].sumWithVat, 728000);
    expectLine(inv.lines[1], 'Мука в/с 2 кг', 20, 21500, 430000, unit: 'pack');
    expect(inv.total, 1209600);
    expect(inv.totalIncludesVat, isTrue);
    expect(inv.warnings, isEmpty);
  });

  test('UZ Latin yuk xati: «4 000 200 000» is price 4000 + sum 200000', () {
    final inv = parser.parseText(uzLatinWaybill);
    expect(inv.number, '45');
    expect(inv.date, DateTime(2026, 11, 3));
    expect(inv.supplierInn, '302998877');
    expect(inv.buyerInn, '301112223');
    expect(inv.supplierName, '"Toshkent Non" MChJ');
    expectLine(inv.lines[0], 'Non "Patir"', 50, 4000, 200000, unit: 'pcs');
    expectLine(inv.lines[1], 'Shakar 1 kg', 10, 14500, 145000, unit: 'pack');
    expect(inv.total, 345000);
    expect(inv.warnings, isEmpty);
  });

  test('UZ Cyrillic hisob-faktura: ИКПУ, ҚҚС, price before the qty column name', () {
    final inv = parser.parseText(uzCyrInvoice);
    expect(inv.number, 'ФК-112');
    expect(inv.date, DateTime(2026, 11, 12));
    expect(inv.supplierInn, '303456789');
    expect(inv.buyerInn, '301112223');
    expect(inv.lines, hasLength(2));
    expectLine(inv.lines[0], 'Сут 3,2% 1 л', 30, 9800, 294000, unit: 'pcs');
    expect(inv.lines[0].code, '10201001001000000');
    expect(inv.lines[0].sumWithVat, 329280);
    expectLine(inv.lines[1], 'Қатиқ 0,5 л', 20, 7500, 150000);
    expect(inv.total, 497280);
    expect(inv.totalIncludesVat, isTrue);
    expect(inv.warnings, isEmpty);
  });

  test('swapped columns: «Цена Кол-во Сумма» from the header', () {
    final inv = parser.parseText(ruSwappedColumns);
    expectLine(inv.lines[0], 'Чай зелёный 100 г', 10, 15000, 150000);
    expectLine(inv.lines[1], 'Чай чёрный "Ахмад" 25 пак', 6, 22000, 132000);
    expect(inv.total, 282000);
  });

  test('OCR noise: O/l for digits, glued units', () {
    final inv = parser.parseText(ruOcrNoise);
    expect(inv.number, '102');
    expectLine(inv.lines[0], 'Вода "Hydrolife" 0,5 л', 10, 2500, 25000, unit: 'pcs');
    expectLine(inv.lines[1], 'Вода "Hydrolife" 1,5 л', 6, 4000, 24000, unit: 'pcs');
    expect(inv.warnings, isEmpty);
  });

  test('wrapped names over several lines', () {
    final inv = parser.parseText(ruWrapped);
    expect(inv.lines, hasLength(2));
    expect(inv.lines[0].name, 'Шоколад молочный "Alpen Gold" с цельным фундуком 90 г');
    expect(inv.lines[1].name, 'Печенье "Юбилейное"');
    expect(inv.total, 119000);
  });

  test('no header: only lines whose numbers agree', () {
    final inv = parser.parseText(noHeaderSlip);
    expect(inv.layout, InvoiceLayout.text);
    expect(inv.lines.map((l) => l.name), ['Пепси 1 л', 'Фанта 1 л']);
    expectLine(inv.lines[1], 'Фанта 1 л', 6, 9000, 54000);
    expect(inv.supplierInn, '309876543');
    expect(inv.total, 162000);
  });

  test('totals mismatch is a warning with the difference', () {
    final inv = parser.parseText(ruTotalMismatch);
    expect(inv.lines, hasLength(2));
    final w = inv.warnings.single;
    expect(w.kind, InvoiceWarningKind.totalMismatch);
    expect(w.diff, 18000);
  });

  test('garbage and rotated pages are unreadable', () {
    for (final t in [garbagePage, rotatedPage, '']) {
      final inv = parser.parseText(t);
      expect(inv.unreadable, isTrue, reason: t);
      expect(inv.lines, isEmpty);
    }
  });

  test('2-digit years pivot; implausible dates are ignored', () {
    expect(parser.parseText('Накладная № 5 от 03.11.26\nНаименование Кол-во Цена Сумма').date, DateTime(2026, 11, 3));
    expect(parser.parseText('Накладная № 5 от 03.11.1998').date, isNull);
    expect(parser.parseText('Yuk xati № 5 sana: 12-noyabr 2026').date, DateTime(2026, 11, 12));
  });

  test('hOCR geometry: columns in separate blocks are rebuilt into rows', () {
    // Tesseract (PSM auto) returns the name column and the number columns
    // as separate blocks; the second row is split into two hOCR lines.
    String w(String t, int x0, int y0, int x1, int y1, [int conf = 92]) =>
        "<span class='ocrx_word' title='bbox $x0 $y0 $x1 $y1; x_wconf $conf'>$t</span>";
    String line(int y, List<String> words) =>
        "<span class='ocr_line' title='bbox 0 $y 2000 ${y + 30}'>${words.join(' ')}</span>";
    final hocr = '''
<div class='ocr_page'>
<p class='ocr_par'>
${line(100, [w('Накладная', 100, 100, 300, 130), w('№', 310, 100, 330, 130), w('12', 340, 100, 380, 130), w('от', 390, 100, 420, 130), w('01.11.2026', 430, 100, 600, 130)])}
${line(200, [w('Наименование', 100, 200, 400, 230), w('Кол-во', 900, 200, 1000, 230), w('Цена', 1100, 200, 1200, 230), w('Сумма', 1300, 200, 1450, 230)])}
${line(260, [w('Кефир', 100, 262, 220, 290), w('1%', 230, 262, 280, 290), w('&quot;Nestle&quot;', 290, 262, 420, 290, 41)])}
${line(320, [w('Йогурт', 100, 320, 240, 350)])}
${line(400, [w('Итого', 100, 400, 220, 430), w('96', 1300, 400, 1340, 430), w('000', 1350, 400, 1420, 430)])}
</p>
<p class='ocr_par'>
${line(261, [w('10', 900, 261, 940, 291), w('6', 1100, 261, 1120, 291), w('000', 1130, 261, 1200, 291), w('60', 1300, 261, 1340, 291), w('000', 1350, 261, 1420, 291)])}
${line(321, [w('4', 900, 321, 920, 351), w('9', 1100, 321, 1120, 351), w('000', 1130, 321, 1200, 351)])}
${line(323, [w('36', 1300, 323, 1340, 353), w('000', 1350, 323, 1420, 353)])}
</p>
</div>''';
    final page = parseHocr(hocr);
    expect(page.hasGeometry, isTrue);
    final inv = parser.parse(page);
    expect(inv.layout, InvoiceLayout.positional);
    expect(inv.number, '12');
    expect(inv.lines, hasLength(2));
    expectLine(inv.lines[0], 'Кефир 1% "Nestle"', 10, 6000, 60000);
    expect(inv.lines[0].ocrConf, lessThan(0.92));
    expectLine(inv.lines[1], 'Йогурт', 4, 9000, 36000);
    expect(inv.total, 96000);
    expect(inv.warnings, isEmpty);
  });

  test('text page without geometry gives the same lines as text', () {
    final a = parser.parse(OcrPage.fromText(ruTorg12));
    final b = parser.parseText(ruTorg12);
    expect(a.lines.map((l) => l.toString()), b.lines.map((l) => l.toString()));
  });
}
