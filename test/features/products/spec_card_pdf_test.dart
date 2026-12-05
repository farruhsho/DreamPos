// «Печать характеристик»: the spec card PDF builds in every format, with
// Cyrillic and uz text, a photo and both barcode kinds.
//
// SPEC_CARD_DIR=<folder> flutter test test/features/products/spec_card_pdf_test.dart
// also writes the PDFs there (to render and look at them).
import 'dart:io';
import 'dart:typed_data';

import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/features/catalog/spec_card_pdf.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m04_catalog/domain/spec_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../support/png_fixture.dart';

pw.ThemeData _theme() {
  pw.Font font(String file) => pw.Font.ttf(ByteData.sublistView(File('assets/fonts/$file').readAsBytesSync()));
  return pw.ThemeData.withFont(base: font('Roboto-Regular.ttf'), bold: font('Roboto-Bold.ttf'));
}

Product _p(String id, String name,
        {int price = 12990000,
        int cost = 0,
        int? wholesale,
        String? barcode,
        String? sku,
        String? description,
        int warranty = 0}) =>
    Product(
      id: id,
      name: name,
      unit: 'pcs',
      price: price,
      costPrice: cost,
      wholesalePrice: wholesale,
      vatPercent: 0,
      barcode: barcode,
      sku: sku,
      description: description,
      trackStock: true,
      allowNegativeStock: false,
      stockQty: 3,
      minStock: 0,
      isActive: true,
      isFavorite: false,
      warrantyMonths: warranty,
      updatedAt: DateTime(2026, 12, 5),
      createdAt: DateTime(2026, 12, 5),
    );

const _phoneDescription = 'Экран: 6,1" Super Retina XDR OLED, 2556×1179\n'
    'Процессор: Apple A16 Bionic\n'
    'Основная камера: 48 Мп + 12 Мп\n'
    'Фронтальная камера: 12 Мп\n'
    'Аккумулятор: 3349 мА·ч, быстрая зарядка 20 Вт\n'
    'SIM: nano-SIM + eSIM\n'
    'ОС: iOS 17\n'
    'Комплект: телефон, кабель USB-C\n'
    'Новый, запечатан. Официальная гарантия магазина.';

void main() {
  final dir = Platform.environment['SPEC_CARD_DIR'];
  final photo = makeTestPng(320, 320, from: 0x93C5FD, to: 0x1E3A8A);

  Future<void> dump(String name, Uint8List bytes) async {
    if (dir == null) return;
    Directory(dir).createSync(recursive: true);
    File('$dir/$name.pdf').writeAsBytesSync(bytes);
  }

  final products = [
    _p('p1', 'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный',
        barcode: '4006381333931', sku: '00012', description: _phoneDescription, warranty: 12, wholesale: 12500000),
    _p('p2', 'Samsung Galaxy A55, 256 ГБ, ОЗУ 8 ГБ, Голубой',
        price: 5490000, barcode: 'SM-A556B', sku: 'A55-256', warranty: 6,
        description: 'Экран: 6,6" Super AMOLED, 120 Гц\nПроцессор: Exynos 1480\nАккумулятор: 5000 мА·ч'),
    _p('p3', 'Чехол силиконовый для iPhone 15 (прозрачный)', price: 99000, sku: '00431',
        description: 'Мягкий силикон, не желтеет.\nПодходит для беспроводной зарядки.'),
    _p('p4', 'Redmi Note 13 Pro+, 512 ГБ, ОЗУ 12 ГБ, Фиолетовый', price: 4390000, barcode: '2000000000077'),
  ];

  for (final f in SpecCardFormat.values) {
    test('builds ${f.name} with Cyrillic text, a photo and both barcodes', () async {
      final bytes = await buildSpecCardsPdf(products,
          format: f,
          showWholesale: true,
          storeName: 'Магазин «Ташкент Мобайл»',
          photos: {'p1': photo, 'p4': photo},
          date: DateTime(2026, 12, 5),
          lang: L.of('ru'),
          theme: _theme());
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      final pages = RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(bytes)).length;
      expect(pages, f.sheetsFor(products.length));
      await dump('cards_${f.name}_ru', bytes);
    });
  }

  test('builds in uz (Latin with ʻ ʼ) from a name written on a ru till', () async {
    final uz = L.of('uz');
    final bytes = await buildSpecCardsPdf(
        [
          _p('u1', 'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный',
              barcode: '4006381333931', warranty: 12, description: 'Ekran: 6,1" OLED\nOʻrnatilgan xotira: 128 GB\nMaʼlumot: yangi'),
          _p('u2', 'Oʻyinchoq gʻildirak', price: 15000),
        ],
        format: SpecCardFormat.a5,
        storeName: 'Doʻkon «Mobil»',
        date: DateTime(2026, 12, 5),
        lang: uz,
        theme: _theme());
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    await dump('cards_a5_uz', bytes);
    final c = specCardContent(products.first, pl: uz, date: DateTime(2026, 12, 5));
    expect(c.badges.map((b) => b.$2), ['128 GB', '6 GB', isNot('Чёрный')],
        reason: 'memory, RAM and colour printed in the print language');
    expect(c.model, 'iPhone 15');
  });
}
