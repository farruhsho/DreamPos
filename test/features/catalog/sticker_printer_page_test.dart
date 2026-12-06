// Stickers on a label printer (owner, 2026-12-06: «очень фигово выходит по
// размерам наклейки, и характеристику я хотел бы напечатать на наклейку»;
// his roll is 58 × 30 mm):
//  * the page the printer reports from its own settings decides the size
//    (printing 5.14.3 forced landscape for every sticker wider than tall);
//  * the characteristics sticker: model, memory · RAM · colour, the
//    description's rows that fit, the price; never under 6 pt, black only.
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/catalog/price_labels.dart';
import 'package:dreampos/features/catalog/spec_sticker_pdf.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';

PdfPageFormat _mm(double w, double h) => PdfPageFormat(w * PdfPageFormat.mm, h * PdfPageFormat.mm, marginAll: 0);

/// Pages of a PDF and their MediaBox sizes in mm.
({int pages, List<(double, double)> boxes}) _pages(Uint8List bytes) {
  final text = String.fromCharCodes(bytes);
  final pages = RegExp(r'/Type\s*/Page(?!s)').allMatches(text).length;
  final boxes = [
    for (final m in RegExp(r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]').allMatches(text))
      (double.parse(m.group(1)!) / PdfPageFormat.mm, double.parse(m.group(2)!) / PdfPageFormat.mm),
  ];
  return (pages: pages, boxes: boxes);
}

const _rows = 'Экран: 6,6" Super AMOLED, 120 Гц\n'
    'Процессор: Exynos 1480\n'
    'Камера: 50 + 12 + 5 Мп\n'
    'Фронтальная камера: 32 Мп\n'
    'Аккумулятор: 5000 мАч\n'
    'Зарядка: 25 Вт\n'
    'SIM: 2 nano-SIM + eSIM\n'
    'Защита: IP67';

Future<Product> _phone(Fixture f, {String? description = _rows, String barcode = '8806095467894'}) async {
  final p = await f.product('Samsung Galaxy A55 5G, 256 ГБ, ОЗУ 8 ГБ, Тёмно-синий', price: 4890000);
  await (f.db.update(f.db.products)..where((t) => t.id.equals(p.id)))
      .write(ProductsCompanion(barcode: Value(barcode), description: Value(description), warrantyMonths: const Value(12)));
  return (f.db.select(f.db.products)..where((t) => t.id.equals(p.id))).getSingle();
}

class _Backend extends LabelPrintBackend {
  _Backend({this.printerPage});
  final PdfPageFormat? printerPage;
  Uint8List? bytes;
  bool? sticker;
  String? name;

  @override
  Future<bool> canPickPrinter() async => false;
  @override
  Future<Printer?> pickPrinter(BuildContext context) async => null;
  @override
  Future<bool> printDirect(Printer printer, PdfForPage build, PdfPageFormat format, String name,
          {bool sticker = false}) async =>
      false;
  @override
  Future<bool> printWithDialog(PdfForPage build, PdfPageFormat format, String name, {bool sticker = false}) async {
    this.sticker = sticker;
    this.name = name;
    bytes = await build(printerPage ?? format);
    return true;
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('stickerPage: the printer\'s own page decides', () {
    const chosen = LabelRoll(58, 30);
    test('no page or the same page: the chosen size', () {
      expect(stickerPage(chosen, null).roll, chosen);
      final same = stickerPage(chosen, _mm(58.2, 29.9));
      expect((same.roll, same.turned), (chosen, false));
    });
    test('the chosen size turned (driver set to 30 × 58): drawn turned on that page', () {
      final sp = stickerPage(chosen, _mm(30, 58));
      expect(sp.turned, isTrue);
      expect(sp.roll, chosen);
      expect(sp.page.width / PdfPageFormat.mm, closeTo(30, 0.01));
      expect(sp.page.height / PdfPageFormat.mm, closeTo(58, 0.01));
    });
    test('another label size: the printer\'s size wins', () {
      final sp = stickerPage(chosen, _mm(40, 30));
      expect((sp.roll, sp.turned), (const LabelRoll(40, 30), false));
    });
    test('a sheet (A4, Letter, 4 × 6") is not a label: the chosen size', () {
      for (final sheet in [PdfPageFormat.a4, PdfPageFormat.letter, _mm(101.6, 152.4)]) {
        expect(stickerPage(chosen, sheet).roll, chosen, reason: '$sheet');
      }
    });
    test('58 × 30 is a preset and the starting size', () {
      expect(LabelRoll.presets, contains(const LabelRoll(58, 30)));
      expect(LabelRoll.standard, const LabelRoll(58, 30));
    });
  });

  testWidgets('price stickers follow the printer page, turned when the driver is turned', (tester) async {
    final f = await Fixture.create();
    addTearDown(f.db.close);
    final p = await _phone(f);
    final turned = _pages((await tester.runAsync(
        () => buildPriceLabelsPdf([p], roll: const LabelRoll(58, 30), printerPage: _mm(30, 58))))!);
    expect(turned.pages, 1);
    expect(turned.boxes.single.$1, closeTo(30, 0.1));
    expect(turned.boxes.single.$2, closeTo(58, 0.1));
    final other = _pages((await tester.runAsync(
        () => buildPriceLabelsPdf([p], roll: const LabelRoll(58, 30), copies: 2, printerPage: _mm(40, 30))))!);
    expect(other.pages, 2);
    expect(other.boxes.first.$1, closeTo(40, 0.1));
  });

  group('the characteristics sticker', () {
    late AppLocalizations pl;
    setUp(() => pl = L.receipt);

    testWidgets('58 × 30: model, memory · RAM · colour, rows that fit, price; specs before the barcode',
        (tester) async {
      final f = await Fixture.create();
      addTearDown(f.db.close);
      final p = await _phone(f);
      final r = const LabelRoll(58, 30).format;
      final plan = specStickerPlanOf(p, widthPt: r.width, heightPt: r.height, pl: pl, storeName: 'Магазин «Нур»');
      expect(plan.model, 'Samsung Galaxy A55 5G');
      expect(plan.badgeLine, contains('256'));
      expect(plan.rows.length, inInclusiveRange(2, 7));
      expect(plan.rows.first.key, 'Экран');
      expect(plan.price, isNotNull);
      // Not every row fits: no barcode or store line takes their place.
      expect(plan.barcode, isNull);
      expect(plan.store, isNull);
      expect(plan.textPt, greaterThanOrEqualTo(specStickerMinPt));
      expect(plan.modelPt, greaterThanOrEqualTo(specStickerMinPt));
    });

    testWidgets('100 × 70: every row, the warranty and the barcode', (tester) async {
      final f = await Fixture.create();
      addTearDown(f.db.close);
      final p = await _phone(f);
      final r = const LabelRoll(100, 70).format;
      final plan = specStickerPlanOf(p, widthPt: r.width, heightPt: r.height, pl: pl, storeName: 'Магазин «Нур»');
      expect(plan.rows.length, 8);
      expect(plan.warranty, isNotNull);
      expect(plan.barcode, '8806095467894');
      expect(plan.k, greaterThan(1));
      // The store name only takes room the specs and the barcode left.
      final big = const LabelRoll(100, 100).format;
      expect(specStickerPlanOf(p, widthPt: big.width, heightPt: big.height, pl: pl, storeName: 'Магазин «Нур»').store,
          'Магазин «Нур»');
    });

    testWidgets('30 × 20: fewer rows, never smaller type', (tester) async {
      final f = await Fixture.create();
      addTearDown(f.db.close);
      final p = await _phone(f);
      final r = const LabelRoll(30, 20).format;
      final plan = specStickerPlanOf(p, widthPt: r.width, heightPt: r.height, pl: pl);
      expect(plan.rows.length, lessThan(3));
      expect(plan.textPt, specStickerMinPt + 0.5);
      expect(plan.barcode, isNull);
    });

    testWidgets('a product without description or phone chips: name and price only', (tester) async {
      final f = await Fixture.create();
      addTearDown(f.db.close);
      final milk = await f.product('Молоко «Нестле» ультрапастеризованное 3,2 % 1 л', price: 12000);
      final r = const LabelRoll(58, 30).format;
      final plan = specStickerPlanOf(milk, widthPt: r.width, heightPt: r.height, pl: pl);
      expect(plan.badgeLine, isNull);
      expect(plan.rows, isEmpty);
      expect(plan.modelLines, 2);
      expect(plan.price, isNotNull);
    });

    testWidgets('the PDF: one page per sticker and copy, at the printer\'s page', (tester) async {
      final f = await Fixture.create();
      addTearDown(f.db.close);
      final p = await _phone(f);
      final q = await _phone(f, description: null, barcode: '4600605012345');
      final pdf = _pages((await tester.runAsync(() =>
          buildSpecStickersPdf([p, q], roll: const LabelRoll(58, 30), copies: 2, printerPage: _mm(30, 58))))!);
      expect(pdf.pages, 4);
      for (final (w, h) in pdf.boxes) {
        expect(w, closeTo(30, 0.1));
        expect(h, closeTo(58, 0.1));
      }
    });
  });

  testWidgets('labels dialog: «Характеристики» on the roll prints spec stickers, remembered', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final f = await Fixture.create();
    addTearDown(f.db.close);
    final p = await _phone(f);
    final backend = _Backend(printerPage: _mm(58, 30));
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(f.db), labelPrintBackendProvider.overrideWithValue(backend)],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              key: const ValueKey('open'),
              onPressed: () => showPriceLabelsDialog(context, {p.id}),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const ValueKey('open')));
    await _settle(tester);
    // An A4 sheet has no content choice.
    expect(find.byKey(const ValueKey('labels-content')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('labels-paper-roll')));
    await _settle(tester);
    final chip = tester.widget<ChoiceChip>(find.byKey(const ValueKey('labels-roll-58x30')));
    expect(chip.selected, isTrue, reason: '58 × 30 is the starting size');
    await tester.tap(find.byKey(const ValueKey('labels-content-specs')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('labels-specs')), findsNothing, reason: 'the specs switch is for price tags');
    await tester.ensureVisible(find.text('Печать'));
    await tester.tap(find.text('Печать'));
    await _settle(tester);
    expect(backend.sticker, isTrue);
    expect(backend.name, L.current.prodSpecs);
    expect(_pages(backend.bytes!).pages, 1);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(LabelPrefs.content), 'specs');
    expect(prefs.getString(LabelPrefs.roll), '58x30');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });
}
