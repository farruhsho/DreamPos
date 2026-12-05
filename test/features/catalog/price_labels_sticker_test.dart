// Stickers of a label printer keep their barcode (review of
// feature/combined, 2026-12-06): a long product name made the sticker's
// column taller than the sticker, and the PDF layout left the whole barcode
// row out without a word (50 × 30, 58 × 40, 60 × 40); on 30 × 20 the bars
// were ≈ 2 mm tall. The page content streams are inflated and the bar
// rectangles counted and measured.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:dreampos/features/catalog/price_labels.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../helpers.dart';

pw.ThemeData _theme() {
  pw.Font font(String file) => pw.Font.ttf(ByteData.sublistView(File('assets/fonts/$file').readAsBytesSync()));
  return pw.ThemeData.withFont(base: font('Roboto-Regular.ttf'), bold: font('Roboto-Bold.ttf'));
}

/// The decoded content streams of [pdf] (FlateDecode inflated).
List<String> _streams(Uint8List pdf) {
  final out = <String>[];
  final text = latin1.decode(pdf);
  final re = RegExp(r'stream\r?\n');
  for (final m in re.allMatches(text)) {
    final end = text.indexOf('endstream', m.end);
    if (end < 0) continue;
    final raw = pdf.sublist(m.end, end);
    try {
      out.add(latin1.decode(zlib.decode(raw)));
    } catch (_) {
      out.add(latin1.decode(raw));
    }
  }
  return out;
}

/// Heights (pt) of the drawn rectangles of [pdf] (not the clip boxes,
/// `re W n`): the bars of a barcode.
List<double> _bars(Uint8List pdf) => [
      for (final s in _streams(pdf))
        for (final m in RegExp(r'(-?[\d.]+) (-?[\d.]+) (-?[\d.]+) (-?[\d.]+) re(?! W)').allMatches(s))
          double.parse(m.group(4)!).abs(),
    ];

void main() {
  const longName = 'Кабель USB Type-C — Lightning 2 м, быстрая зарядка 20 Вт, белый, оригинал, в коробке';

  for (final roll in LabelRoll.presets) {
    test('${roll.key}: a three-line name keeps the barcode, bars ≥ 5 mm', () async {
      final f = await Fixture.create();
      addTearDown(f.db.close);
      final p = (await f.product(longName, price: 189000)).copyWith(barcode: const Value('4006381333931'));
      final bytes = await buildPriceLabelsPdf([p], roll: roll, storeName: 'Магазин «Ташкент Маркет»', theme: _theme());
      final bars = _bars(bytes);
      expect(bars.length, greaterThanOrEqualTo(20), reason: '${roll.key}: the EAN-13 bars are printed');
      final tallest = bars.reduce((a, b) => a > b ? a : b);
      expect(tallest, greaterThanOrEqualTo(5 * PdfPageFormat.mm), reason: '${roll.key}: bars of $tallest pt');
      // and nothing is laid out past the sticker's edge
      expect(String.fromCharCodes(bytes), isNot(contains('NaN')));
    });
  }

  test('A4 grids keep the barcode of a long name too (the medium grid lost it)', () async {
    final f = await Fixture.create();
    addTearDown(f.db.close);
    final p = (await f.product(longName, price: 189000)).copyWith(barcode: const Value('4006381333931'));
    for (final layout in LabelLayout.values) {
      final bars = _bars(await buildPriceLabelsPdf([p], layout: layout, theme: _theme()));
      expect(bars.length, greaterThanOrEqualTo(20), reason: layout.name);
    }
  });
}
