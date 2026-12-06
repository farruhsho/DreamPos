// Renders price and characteristics stickers to PDF files for a visual
// check (not part of the suite: runs only with STICKER_RENDER_OUT set).
//
//   STICKER_RENDER_OUT=<folder> STICKER_LANG=ru flutter test test/features/catalog/sticker_render_test.dart
//   python tool/render_stickers.py <folder>     # PNG at 203 dpi (a thermal head) + contact sheets
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/features/catalog/price_labels.dart';
import 'package:dreampos/features/catalog/spec_sticker_pdf.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';

import '../../helpers.dart';

const _rows = 'Экран: 6,6" Super AMOLED, 120 Гц\n'
    'Процессор: Exynos 1480\n'
    'Камера: 50 + 12 + 5 Мп\n'
    'Фронтальная камера: 32 Мп\n'
    'Аккумулятор: 5000 мАч\n'
    'Зарядка: 25 Вт\n'
    'SIM: 2 nano-SIM + eSIM\n'
    'Гарантия: 12 мес.';

Future<Product> _make(Fixture f, String name, int price, {String? barcode, String? description}) async {
  final p = await f.product(name, price: price);
  await (f.db.update(f.db.products)..where((t) => t.id.equals(p.id)))
      .write(ProductsCompanion(barcode: Value(barcode), description: Value(description)));
  return (f.db.select(f.db.products)..where((t) => t.id.equals(p.id))).getSingle();
}

void main() {
  final out = Platform.environment['STICKER_RENDER_OUT'];
  testWidgets('render stickers', (tester) async {
    final lang = Platform.environment['STICKER_LANG'] ?? 'ru';
    L.setReceipt(lang);
    L.setCurrent(lang);
    final dir = Directory(out!)..createSync(recursive: true);
    final f = await Fixture.create();
    addTearDown(f.db.close);
    final products = [
      await _make(f, 'Samsung Galaxy A55 5G, 256 ГБ, ОЗУ 8 ГБ, Тёмно-синий', 4890000,
          barcode: '8806095467894', description: _rows),
      await _make(f, 'Poco C85, 128 ГБ, ОЗУ 6 ГБ, Чёрный', 1290000, barcode: '6941812789018'),
      await _make(f, 'Молоко «Нестле» ультрапастеризованное 3,2 % 1 л', 9000, barcode: '4600605012345'),
      await _make(f, 'iPhone 16 Pro Max, 1 ТБ, Пустынный титан', 12990000, description: _rows),
    ];
    final sizes = [...LabelRoll.presets, const LabelRoll(100, 70)];
    for (final roll in sizes) {
      final price = (await tester.runAsync(() => buildPriceLabelsPdf(products, roll: roll, storeName: 'Магазин «Нур»')))!;
      File('${dir.path}/price_${roll.key}.pdf').writeAsBytesSync(price);
      final specs = (await tester.runAsync(() => buildSpecStickersPdf(products, roll: roll, storeName: 'Магазин «Нур»')))!;
      File('${dir.path}/specs_${roll.key}.pdf').writeAsBytesSync(specs);
    }
    // The driver set the other way round (30 × 58 for a 58 × 30 roll).
    final turned = PdfPageFormat(30 * PdfPageFormat.mm, 58 * PdfPageFormat.mm, marginAll: 0);
    File('${dir.path}/specs_turned_30x58.pdf').writeAsBytesSync((await tester.runAsync(
        () => buildSpecStickersPdf(products.take(1).toList(), roll: const LabelRoll(58, 30), printerPage: turned)))!);
    L.setReceipt('ru');
    L.setCurrent('ru');
  }, skip: out == null);
}
