// Stickers of a label printer (owner, 2026-12-05: «цены выходят в размере
// A4, нужно в размере наклейки», Xprinter): one label per page of the
// sticker's size, the chosen size / printer remembered on the device, and a
// chosen printer printed to directly (no dialog) on a desktop.
import 'dart:async';
import 'dart:typed_data';

import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/catalog/price_labels.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';

/// Pages of a PDF and their MediaBox sizes (points), read from the bytes.
({int pages, List<(double, double)> boxes}) _pdfPages(Uint8List bytes) {
  final text = String.fromCharCodes(bytes);
  final pages = RegExp(r'/Type\s*/Page(?!s)').allMatches(text).length;
  final boxes = [
    for (final m in RegExp(r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]').allMatches(text))
      (double.parse(m.group(1)!), double.parse(m.group(2)!)),
  ];
  return (pages: pages, boxes: boxes);
}

class _FakeBackend extends LabelPrintBackend {
  _FakeBackend({this.canPick = false, this.picked, this.available = true, this.direct, this.canPickGate});
  final bool canPick;
  final Printer? picked;

  /// [printerAvailable]: false = the remembered printer is gone.
  final bool available;

  /// What a direct print answers (null: true at once).
  final Future<bool> Function()? direct;

  /// [canPickPrinter] waits for it (a slow platform call).
  final Future<void>? canPickGate;
  final calls = <String>[];
  PdfPageFormat? format;
  Uint8List? bytes;
  bool? sticker;

  /// The page the printer reports from its own settings (null: the format
  /// asked for).
  PdfPageFormat? printerPage;

  @override
  Future<bool> canPickPrinter() async {
    await canPickGate;
    return canPick;
  }

  @override
  Future<bool> printerAvailable(Printer printer) async => available;

  @override
  Future<Printer?> pickPrinter(BuildContext context) async => picked;

  @override
  Future<bool> printDirect(Printer printer, PdfForPage build, PdfPageFormat format, String name,
      {bool sticker = false}) async {
    calls.add('direct:${printer.url}');
    this.format = format;
    this.sticker = sticker;
    bytes = await build(printerPage ?? format);
    return direct == null ? true : direct!();
  }

  @override
  Future<bool> printWithDialog(PdfForPage build, PdfPageFormat format, String name, {bool sticker = false}) async {
    calls.add('dialog');
    this.format = format;
    this.sticker = sticker;
    bytes = await build(printerPage ?? format);
    return true;
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Drops the tree and lets toast timers run out.
Future<void> _end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 10));
}

Future<void> _open(WidgetTester tester, AppDatabase db, _FakeBackend backend, Set<String> ids) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db), labelPrintBackendProvider.overrideWithValue(backend)],
    child: MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              key: const ValueKey('open-labels'),
              onPressed: () => showPriceLabelsDialog(context, ids),
              child: const Text('labels'),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.byKey(const ValueKey('open-labels')));
  await _settle(tester);
}

void main() {
  test('LabelRoll keys round-trip and refuse odd sizes', () {
    expect(const LabelRoll(40, 30).key, '40x30');
    expect(LabelRoll.parse('58x40'), const LabelRoll(58, 40));
    expect(LabelRoll.parse('42.5x30'), const LabelRoll(42.5, 30));
    expect(LabelRoll.parse('10x30'), isNull);
    expect(LabelRoll.parse('300x30'), isNull);
    expect(LabelRoll.parse('A4'), isNull);
    expect(const LabelRoll(40, 30).format.width, closeTo(40 * PdfPageFormat.mm, 0.001));
  });

  testWidgets('a roll prints one sticker per page of its size; A4 keeps the grid', (tester) async {
    final f = await Fixture.create();
    addTearDown(f.db.close);
    final phone = await f.product('Poco C85 5G, 256 ГБ, ОЗУ 8 ГБ, Чёрный', price: 1890000);
    final milk = await f.product('Молоко', price: 12000);
    for (final roll in [const LabelRoll(40, 30), const LabelRoll(30, 20), const LabelRoll(58, 40)]) {
      final bytes = (await tester.runAsync(
          () => buildPriceLabelsPdf([phone, milk], roll: roll, copies: 2, storeName: 'Магазин')))!;
      final pdf = _pdfPages(bytes);
      expect(pdf.pages, 4, reason: '${roll.key}: 2 products × 2 copies');
      for (final (w, h) in pdf.boxes) {
        expect(w, closeTo(roll.widthMm * PdfPageFormat.mm, 0.5), reason: roll.key);
        expect(h, closeTo(roll.heightMm * PdfPageFormat.mm, 0.5), reason: roll.key);
      }
    }
    final a4 = _pdfPages((await tester.runAsync(() => buildPriceLabelsPdf([phone, milk], copies: 2)))!);
    expect(a4.pages, 1, reason: '4 labels fit one A4 sheet of the medium grid');
    expect(a4.boxes.first.$1, closeTo(PdfPageFormat.a4.width, 0.5));
  });

  testWidgets('phone / no printer list: the roll size goes to the print dialog and is remembered', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final f = await Fixture.create();
    addTearDown(f.db.close);
    final p = await f.product('Poco C85 5G, 256 ГБ, ОЗУ 8 ГБ, Чёрный', price: 1890000);
    final backend = _FakeBackend();
    await _open(tester, f.db, backend, {p.id});

    await tester.tap(find.byKey(const ValueKey('labels-paper-roll')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('labels-printer-pick')), findsNothing, reason: 'no printer list here');
    expect(find.byKey(const ValueKey('labels-roll-hint')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('labels-roll-58x40')));
    await _settle(tester);
    expect(find.text('Наклеек: 1'), findsOneWidget);
    await tester.ensureVisible(find.text('Печать'));
    await tester.tap(find.text('Печать'));
    await _settle(tester);
    expect(backend.calls, ['dialog']);
    expect(backend.format!.width, closeTo(58 * PdfPageFormat.mm, 0.01));
    expect(backend.format!.height, closeTo(40 * PdfPageFormat.mm, 0.01));
    expect(_pdfPages(backend.bytes!).pages, 1);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(LabelPrefs.mode), 'roll');
    expect(prefs.getString(LabelPrefs.roll), '58x40');
    expect(tester.takeException(), isNull);

    // Opened again: the sticker printer and its size are already chosen.
    await _open(tester, f.db, backend, {p.id});
    final chip = tester.widget<ChoiceChip>(find.byKey(const ValueKey('labels-roll-58x40')));
    expect(chip.selected, isTrue);
    await _end(tester);
  });

  testWidgets('desktop: a chosen label printer gets the stickers directly; a custom size is checked',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final f = await Fixture.create();
    addTearDown(f.db.close);
    final p = await f.product('Хлеб', price: 3000);
    final backend = _FakeBackend(canPick: true, picked: const Printer(url: 'Xprinter XP-365B', name: 'Xprinter XP-365B'));
    await _open(tester, f.db, backend, {p.id});

    await tester.tap(find.byKey(const ValueKey('labels-paper-roll')));
    await _settle(tester);
    expect(find.text('Принтер наклеек не выбран — откроется окно печати'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('labels-printer-pick')));
    await _settle(tester);
    expect(find.text('Печать сразу на: Xprinter XP-365B'), findsOneWidget);

    // Custom size out of range is refused, then a valid one prints.
    await tester.tap(find.byKey(const ValueKey('labels-roll-custom')));
    await _settle(tester);
    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('labels-roll-w')), matching: find.byType(EditableText)), '10');
    await _settle(tester);
    await tester.ensureVisible(find.text('Печать'));
    await tester.tap(find.text('Печать'));
    await _settle(tester);
    expect(backend.calls, isEmpty);
    expect(find.text('Размер наклейки — от 20 до 120 мм'), findsOneWidget);
    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('labels-roll-w')), matching: find.byType(EditableText)), '45');
    await _settle(tester);
    await tester.ensureVisible(find.text('Печать'));
    await tester.tap(find.text('Печать'));
    await _settle(tester);
    expect(backend.calls, ['direct:Xprinter XP-365B']);
    expect(backend.format!.width, closeTo(45 * PdfPageFormat.mm, 0.01));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(LabelPrefs.printerUrl), 'Xprinter XP-365B');
    expect(prefs.getString(LabelPrefs.roll), '45x30');
    expect(tester.takeException(), isNull);
    await _end(tester);
  });

  // Review 2026-12-06 (feature/combined): a remembered printer that is gone,
  // a direct print that fails or never answers, the sticker intro, the
  // saved choice read late, and the ky buttons at 390.
  const xprinter = Printer(url: 'Xprinter XP-365B', name: 'Xprinter XP-365B');
  Future<SharedPreferences> rememberPrinter() async {
    SharedPreferences.setMockInitialValues({
      LabelPrefs.mode: 'roll',
      LabelPrefs.roll: '40x30',
      LabelPrefs.printerUrl: xprinter.url,
      LabelPrefs.printerName: xprinter.name,
    });
    return SharedPreferences.getInstance();
  }

  Future<void> tapPrint(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Печать'));
    await tester.tap(find.text('Печать'));
    await _settle(tester);
  }

  testWidgets('a remembered printer that is gone: the print dialog, the printer forgotten, a message', (tester) async {
    final prefs = await rememberPrinter();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final f = await Fixture.create();
    addTearDown(f.db.close);
    final p = await f.product('Хлеб', price: 3000);
    final backend = _FakeBackend(canPick: true, available: false);
    await _open(tester, f.db, backend, {p.id});
    expect(find.text('Печать сразу на: Xprinter XP-365B'), findsOneWidget);
    await tapPrint(tester);
    expect(backend.calls, ['dialog'], reason: 'never a direct print to a printer that is not there');
    expect(find.textContaining('Принтер «Xprinter XP-365B» не найден'), findsOneWidget);
    expect(prefs.getString(LabelPrefs.printerUrl), isNull);
    await _end(tester);
  });

  testWidgets('a direct print that fails or never answers keeps the dialog open with a message', (tester) async {
    await rememberPrinter();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final f = await Fixture.create();
    addTearDown(f.db.close);
    final p = await f.product('Хлеб', price: 3000);

    final refused = _FakeBackend(canPick: true, direct: () async => false);
    await _open(tester, f.db, refused, {p.id});
    await tapPrint(tester);
    expect(refused.calls, ['direct:Xprinter XP-365B']);
    expect(find.textContaining('Не удалось напечатать на «Xprinter XP-365B»'), findsOneWidget);
    expect(find.text('Печать'), findsOneWidget, reason: 'the dialog stays: «Сменить» or try again');
    await _end(tester);

    final silent = _FakeBackend(canPick: true, direct: () => Completer<bool>().future);
    await _open(tester, f.db, silent, {p.id});
    await tapPrint(tester);
    await tester.pump(const Duration(seconds: 70));
    await _settle(tester);
    expect(find.textContaining('Не удалось напечатать на «Xprinter XP-365B»'), findsOneWidget);
    expect(find.text('Печать'), findsOneWidget);
    await _end(tester);
  });

  testWidgets('sticker mode says so (no «A4, линии реза»); a choice made before the saved one is read stays',
      (tester) async {
    SharedPreferences.setMockInitialValues({LabelPrefs.mode: 'a4', LabelPrefs.layout: 'large'});
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final f = await Fixture.create();
    addTearDown(f.db.close);
    final p = await f.product('Хлеб', price: 3000);
    final gate = Completer<void>();
    await _open(tester, f.db, _FakeBackend(canPickGate: gate.future), {p.id});
    // tapped while the saved choice (A4) is still being read
    await tester.tap(find.byKey(const ValueKey('labels-paper-roll')));
    await _settle(tester);
    gate.complete();
    await _settle(tester);
    expect(find.byKey(const ValueKey('labels-roll-hint')), findsOneWidget, reason: 'still the sticker printer');
    expect(find.text('Товаров: 1. Каждая наклейка — отдельная страница своего размера.'), findsOneWidget);
    expect(find.textContaining('A4'), findsNWidgets(1), reason: 'only the «Лист A4» segment');
    await _end(tester);
  });

  testWidgets('ky at 390: the dialog buttons fit (stacked when needed)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    L.setCurrent('ky');
    addTearDown(L.reset);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final f = await Fixture.create();
    addTearDown(f.db.close);
    final p = await f.product('Хлеб', price: 3000);
    await _open(tester, f.db, _FakeBackend(), {p.id});
    expect(find.text(L.of('ky').commonPrint), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _end(tester);
  });
}
