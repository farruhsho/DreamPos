import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/hardware/pdf_fonts.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/domain/phone_specs.dart';
import '../../modules/m04_catalog/domain/product_logic.dart';
import 'phone_specs_ui.dart' show phoneSpecLabelSets, phoneSpecParts;
import 'product_ui.dart';
import 'spec_sticker_pdf.dart' show buildSpecStickersPdf;
import '../../modules/m04_catalog/data/products_repo.dart';

/// A4 label grid presets.
enum LabelLayout {
  small(4, 10),
  medium(3, 8),
  large(2, 5);

  const LabelLayout(this.cols, this.rows);
  final int cols;
  final int rows;
  int get perPage => cols * rows;

  String labelIn(AppLocalizations l) => switch (this) {
        LabelLayout.small => l.prodLabelSmall,
        LabelLayout.medium => l.prodLabelMedium,
        LabelLayout.large => l.prodLabelLarge,
      };
  String get label => labelIn(L.current);
}

/// A roll of stickers for a label printer (Xprinter, TSC, Godex…): one
/// label per PDF page of exactly this size, so the printer's driver prints
/// each one on its own sticker (owner, 2026-12-05: «нужно в размере
/// наклейки, не A4»). Width across the roll, then height.
@immutable
class LabelRoll {
  const LabelRoll(this.widthMm, this.heightMm);
  final double widthMm;
  final double heightMm;

  /// The usual sticker sizes of thermal label printers.
  static const presets = [
    LabelRoll(30, 20),
    LabelRoll(40, 30),
    LabelRoll(50, 30),
    LabelRoll(58, 30),
    LabelRoll(58, 40),
    LabelRoll(60, 40),
  ];

  /// The size the dialog starts with: the owner's roll (2026-12-06, «у меня
  /// сейчас наклейка 30x58»: 58 mm across, 30 mm high).
  static const standard = LabelRoll(58, 30);

  /// What a custom size may be.
  static const minMm = 20.0;
  static const maxMm = 120.0;

  PdfPageFormat get format =>
      PdfPageFormat(widthMm * PdfPageFormat.mm, heightMm * PdfPageFormat.mm, marginAll: 0);

  /// «40x30» (stored in the device settings).
  String get key => '${_n(widthMm)}x${_n(heightMm)}';

  static String _n(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

  static LabelRoll? parse(String? s) {
    final m = RegExp(r'^(\d+(?:\.\d+)?)x(\d+(?:\.\d+)?)$').firstMatch(s ?? '');
    if (m == null) return null;
    final w = double.parse(m.group(1)!), h = double.parse(m.group(2)!);
    if (w < minMm || w > maxMm || h < minMm || h > maxMm) return null;
    return LabelRoll(w, h);
  }

  /// «40 × 30» (the caller adds «мм»).
  String get size => '${_n(widthMm)} × ${_n(heightMm)}';

  @override
  bool operator ==(Object other) => other is LabelRoll && other.widthMm == widthMm && other.heightMm == heightMm;

  @override
  int get hashCode => Object.hash(widthMm, heightMm);
}

/// How stickers of the chosen size go onto the page the printer reports.
///
/// On Windows a sticker prints with the label printer's own settings
/// (`usePrinterSettings`): printing 5.14.3 otherwise builds its own page and,
/// for a sticker wider than tall (every preset), forces landscape with width
/// and height swapped, so a label printer printed it turned, shrunk or off
/// the label (owner, 2026-12-06: «очень фигово выходит по размерам
/// наклейки»). The printer then reports its page in `onLayout`:
///  * a label (both sides 15–120 mm) the chosen size turned (40 × 30 chosen,
///    the driver set to 30 × 40): the sticker is drawn turned on that page;
///  * any other label size: the stickers are laid out at the printer's size
///    (what the printer really feeds wins over what was picked);
///  * no page, or a sheet (A4, Letter, 4 × 6"): the chosen size.
typedef StickerPage = ({LabelRoll roll, bool turned, PdfPageFormat page});

StickerPage stickerPage(LabelRoll chosen, PdfPageFormat? printer) {
  final asChosen = (roll: chosen, turned: false, page: chosen.format);
  if (printer == null) return asChosen;
  final w = printer.width / PdfPageFormat.mm, h = printer.height / PdfPageFormat.mm;
  bool label(double v) => v >= 15 && v <= LabelRoll.maxMm;
  if (!label(w) || !label(h)) return asChosen;
  bool near(double a, double b) => (a - b).abs() <= 1.5;
  if (near(w, chosen.widthMm) && near(h, chosen.heightMm)) return asChosen;
  if (chosen.widthMm != chosen.heightMm && near(w, chosen.heightMm) && near(h, chosen.widthMm)) {
    return (roll: chosen, turned: true, page: PdfPageFormat(printer.width, printer.height, marginAll: 0));
  }
  double mm(double v) => (v * 2).round() / 2; // half millimetres
  final r = LabelRoll(mm(w), mm(h));
  return (roll: r, turned: false, page: r.format);
}

/// One sticker page of [sp]: [sticker] (laid out at `sp.roll`), turned a
/// quarter when the printer's page is the sticker turned.
pw.Page stickerPdfPage(StickerPage sp, pw.ThemeData theme, pw.Widget sticker) => pw.Page(
      pageFormat: sp.page,
      theme: theme,
      margin: pw.EdgeInsets.zero,
      // Laid out at its own size first (unconstrained), then turned: a
      // turned page's constraints would squeeze it into the page's width.
      build: (_) => sp.turned ? pw.Transform.rotateBox(angle: math.pi / 2, unconstrained: true, child: sticker) : sticker,
    );

/// Picks a symbology the scanner will read back as the same code.
pw.Barcode? labelBarcode(String? code) {
  if (code == null || code.isEmpty) return null;
  if (Ean13.isValid(code)) return pw.Barcode.ean13();
  if (Ean13.isValidEan8(code)) return pw.Barcode.ean8();
  if (code.codeUnits.every((c) => c >= 32 && c < 127)) return pw.Barcode.code128();
  return null; // non-ASCII: cannot be encoded
}

/// The phone specs of [name] as printed on a label («Память: 128 ГБ»,
/// «ОЗУ: 6 ГБ», «Цвет: Чёрный», headings in [pl]) and the model without
/// them; null when the name was not written by the phone chips (1.1.6,
/// [readPhoneName] in any UI language of [sets]).
({String model, List<String> lines})? labelPhoneSpecs(
    String name, List<PhoneSpecLabels> sets, AppLocalizations pl) {
  final r = phoneSpecParts(name, sets, pl);
  if (r == null) return null;
  return (model: r.model, lines: [for (final (h, v) in r.parts) '$h: $v']);
}

/// Builds the price label PDF. [fonts] can be injected in tests. [roll]: a
/// sticker roll of a label printer — one label per page of that size (no cut
/// lines); otherwise an A4 sheet in the [layout] grid.
/// [showSpecs]: a phone named by the chips (1.1.6) prints its model and,
/// under it, memory, RAM and colour ([labelPhoneSpecs]); other products
/// print as before. [specLabels]: the UI languages to read names in
/// (default all, the current first). [printerPage]: the page the label
/// printer reports ([stickerPage]); stickers only.
Future<Uint8List> buildPriceLabelsPdf(
  List<Product> products, {
  LabelLayout layout = LabelLayout.medium,
  LabelRoll? roll,
  PdfPageFormat? printerPage,
  int copies = 1,
  bool showBarcode = true,
  bool showSpecs = true,
  List<PhoneSpecLabels>? specLabels,
  String? storeName,
  DateTime? date,
  CurrencyConfig? currency,
  pw.ThemeData? theme,
}) async {
  final th = theme ?? await PdfFonts.theme();
  // Printed labels are read by customers: store receipt language.
  final pl = L.receipt;
  final doc = pw.Document(theme: th, title: L.printable(pl.prodPriceLabels), author: 'DreamPOS');
  final sp = roll == null ? null : stickerPage(roll, printerPage);
  roll = sp?.roll;
  // A thermal label printer prints black only: greys come out dotted.
  final muted = roll == null ? PdfColors.grey700 : PdfColors.black;
  final labels = [for (final p in products) for (var i = 0; i < copies; i++) p];
  final d = date ?? DateTime.now();
  final dateStr = formatDate(d);
  const margin = 6 * PdfPageFormat.mm;
  final pageW = PdfPageFormat.a4.width - 2 * margin;
  final pageH = PdfPageFormat.a4.height - 2 * margin;
  final w = roll == null ? pageW / layout.cols : roll.format.width;
  final h = roll == null ? pageH / layout.rows : roll.format.height;
  final big = roll == null && layout == LabelLayout.large;
  final small = roll == null ? layout == LabelLayout.small : roll.heightMm < 25;
  // A sticker: type sizes follow its size (40 × 30 mm = 1).
  final k = roll == null ? 1.0 : (roll.widthMm / 40 < roll.heightMm / 30 ? roll.widthMm / 40 : roll.heightMm / 30).clamp(0.7, 2.0);
  // A thermal head prints nothing smaller than 6 pt readably.
  double fs(double grid, double sticker) => roll == null ? grid : math.max(sticker * k, 6);
  // A sticker's barcode (bars and digits): 38 % of the sticker's height
  // inside the padding, at least 17 pt (6 mm).
  final stickerCode = roll == null ? 0.0 : ((h - 3 * PdfPageFormat.mm) * 0.38).clamp(17.0, 48.0);
  final sets = showSpecs ? (specLabels ?? phoneSpecLabelSets(L.current)) : const <PhoneSpecLabels>[];

  pw.Widget label(Product p) {
    final bc = showBarcode ? labelBarcode(p.barcode) : null;
    final phone = showSpecs ? labelPhoneSpecs(p.name, sets, pl) : null;
    final specs = phone?.lines ?? const <String>[];
    final perUnit = p.unit == 'pcs' ? '' : ' / ${L.printable(Qty.unitLabel(p.unit, pl))}';
    final pad = roll != null ? 1.5 * PdfPageFormat.mm : (small ? 3.0 : 5.0);
    final top = <pw.Widget>[
      if (storeName != null && storeName.isNotEmpty && !small)
        pw.Text(storeName, maxLines: 1, style: pw.TextStyle(fontSize: fs(6, 6), color: muted)),
      pw.Text(phone?.model ?? p.name,
          // A sticker: two lines at most (the barcode needs the height).
          maxLines: roll != null || small ? 2 : 3,
          style: pw.TextStyle(fontSize: fs(big ? 12 : (small ? 7 : 9), small ? 6.5 : 8), fontWeight: pw.FontWeight.bold)),
      // Phone specs: one per line on a large label, in one line otherwise.
      if (specs.isNotEmpty && big)
        for (final s in specs) pw.Text(L.printable(s), maxLines: 1, style: const pw.TextStyle(fontSize: 9))
      else if (specs.isNotEmpty)
        pw.Text(L.printable(specs.join(' · ')),
            maxLines: 2, style: pw.TextStyle(fontSize: fs(small ? 5.5 : 7, 6.5))),
    ];
    // A sticker never shrinks its text below 6 pt (the A4 grid scales the
    // block down instead): the lines are counted for the height the price
    // and the barcode leave; the store name goes first, then the specs, then
    // a second name line (owner, 2026-12-06: a long name came out as dust).
    // Every part of a sticker has an explicit height (the price and the
    // code rows are boxes of their own), so the lines counted here are the
    // lines drawn.
    var stickerTop = top;
    final priceText = '${Money.format(p.price, c: currency)}$perUnit';
    var priceFs = fs(big ? 30 : (small ? 14 : 20), small ? 12 : 17);
    var codeH = bc != null ? stickerCode : fs(6, 6) * 1.3;
    if (roll != null) {
      const lh = 1.25; // line height of the bundled Roboto (1.17) with room to spare
      final innerW = w - 2 * pad;
      // A long price gets smaller type instead of a shrunk box.
      final priceW = priceText.length * priceFs * 0.62;
      if (priceW > innerW) priceFs = math.max(innerW / (priceText.length * 0.62), 6);
      final nameFs0 = fs(8, 8);
      var left = h - 2 * pad - priceFs * lh - 1 - codeH;
      // The name keeps one line at least: the barcode gives up height first
      // (never below 6 mm of bars and digits).
      if (left < nameFs0 * lh && bc != null) {
        codeH = math.max(17, codeH - (nameFs0 * lh - left));
        left = h - 2 * pad - priceFs * lh - 1 - codeH;
      }
      int need(String s, double size, {bool bold = false}) =>
          math.max(1, (s.length * size * (bold ? 0.6 : 0.55) / innerW).ceil());
      final name = phone?.model ?? p.name;
      final nameFs = nameFs0, specFs = fs(6.5, 6.5), storeFs = fs(6, 6);
      final nameLines =
          math.max(1, math.min(math.min(2, need(name, nameFs, bold: true)), (left / (nameFs * lh)).floor()));
      left -= nameLines * nameFs * lh;
      final specText = L.printable(specs.join(' · '));
      final specLines =
          specs.isEmpty ? 0 : math.max(0, math.min(math.min(2, need(specText, specFs)), (left / (specFs * lh)).floor()));
      left -= specLines * specFs * lh;
      final store = storeName != null && storeName.isNotEmpty && left >= storeFs * lh;
      stickerTop = [
        if (store) pw.Text(storeName, maxLines: 1, overflow: pw.TextOverflow.clip, style: pw.TextStyle(fontSize: storeFs)),
        pw.Text(name,
            maxLines: nameLines,
            overflow: pw.TextOverflow.clip,
            style: pw.TextStyle(fontSize: nameFs, fontWeight: pw.FontWeight.bold)),
        if (specLines > 0)
          pw.Text(specText, maxLines: specLines, overflow: pw.TextOverflow.clip, style: pw.TextStyle(fontSize: specFs)),
      ];
    }
    final price = roll != null
        ? pw.SizedBox(
            height: priceFs * 1.25,
            child: pw.FittedBox(
              fit: pw.BoxFit.scaleDown,
              alignment: pw.Alignment.bottomLeft,
              child: pw.Text(priceText, style: pw.TextStyle(fontSize: priceFs, fontWeight: pw.FontWeight.bold)),
            ),
          )
        : pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Expanded(
              child: pw.FittedBox(
                fit: pw.BoxFit.scaleDown,
                alignment: pw.Alignment.centerLeft,
                child: pw.Text(priceText, style: pw.TextStyle(fontSize: priceFs, fontWeight: pw.FontWeight.bold)),
              ),
            ),
          ]);
    final code = pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
      if (bc != null)
        pw.Expanded(
          child: pw.BarcodeWidget(
            barcode: bc,
            data: p.barcode!,
            // A sticker: a fixed share of its height (bars a scanner reads
            // at the till, ≈ 5 mm and more even on 30 × 20).
            height: roll != null ? codeH : fs(big ? 34 : (small ? 18 : 24), 20),
            drawText: true,
            textStyle: pw.TextStyle(font: th.defaultTextStyle.font, fontSize: fs(small ? 5 : 6, 6)),
          ),
        )
      else
        pw.Expanded(
          child: pw.Text(p.sku == null ? '' : L.printable(pl.prodSkuShort(p.sku!)),
              style: pw.TextStyle(fontSize: fs(6, 6))),
        ),
      if (!(roll != null && small)) ...[
        pw.SizedBox(width: 4),
        pw.Text(dateStr, style: pw.TextStyle(fontSize: fs(5.5, 6), color: muted)),
      ],
    ]);
    return pw.Container(
      width: w,
      height: h,
      padding: pw.EdgeInsets.all(pad),
      // A4 sheets get cut lines; stickers are already cut.
      decoration: roll != null
          ? null
          : pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey500, width: 0.4, style: pw.BorderStyle.dashed),
            ),
      // The price and the barcode row are laid out first and always print;
      // the name and specs take the height left (at the top, as before) and
      // are scaled down when they need more — a column taller than the
      // label dropped the barcode row without a word (a long name on a
      // sticker or the medium A4 grid).
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        if (roll != null)
          pw.Expanded(
            child: pw.ClipRect(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: stickerTop),
            ),
          )
        else
          pw.Expanded(
          child: pw.LayoutBuilder(
            builder: (_, box) => box == null || box.maxHeight < 1
                ? pw.SizedBox()
                : pw.FittedBox(
                    fit: pw.BoxFit.scaleDown,
                    alignment: pw.Alignment.topLeft,
                    child: pw.SizedBox(
                      width: w - 2 * pad,
                      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: top),
                    ),
                  ),
          ),
        ),
        price,
        pw.SizedBox(height: roll != null ? 1 : 2),
        if (roll != null) pw.SizedBox(height: codeH, child: code) else code,
      ]),
    );
  }

  if (sp != null) {
    for (final p in labels) {
      doc.addPage(stickerPdfPage(sp, th, label(p)));
    }
    return doc.save();
  }
  for (var start = 0; start < labels.length; start += layout.perPage) {
    final chunk = labels.sublist(start, (start + layout.perPage).clamp(0, labels.length));
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      theme: th,
      margin: const pw.EdgeInsets.all(margin),
      build: (_) => pw.Wrap(children: [for (final p in chunk) label(p)]),
    ));
  }
  return doc.save();
}

/// The PDF for the page the printer reports (stickers: [stickerPage]).
typedef PdfForPage = Future<Uint8List> Function(PdfPageFormat page);

/// How labels reach the printer (overridden in tests). [sticker]: a label
/// printer's sticker roll — on Windows it prints with the printer's own
/// paper settings, and [build] gets the page the printer reports.
abstract class LabelPrintBackend {
  const LabelPrintBackend();

  /// Whether this device can list printers and print without the dialog
  /// (Windows, macOS, Linux).
  Future<bool> canPickPrinter();

  /// The system's printer list; null when cancelled.
  Future<Printer?> pickPrinter(BuildContext context);

  /// Prints straight to [printer] at [format] (no dialog).
  Future<bool> printDirect(Printer printer, PdfForPage build, PdfPageFormat format, String name, {bool sticker = false});

  /// Whether [printer] (remembered on this device) is still installed: a
  /// renamed or removed printer makes a direct print wait for ever
  /// (printing 5.14 on Windows never answers a failed job). True when it
  /// cannot be told.
  Future<bool> printerAvailable(Printer printer) async => true;

  /// The system print dialog, starting at [format].
  Future<bool> printWithDialog(PdfForPage build, PdfPageFormat format, String name, {bool sticker = false});
}

class _PrintingBackend extends LabelPrintBackend {
  const _PrintingBackend();

  @override
  Future<bool> canPickPrinter() async {
    try {
      final i = await Printing.info();
      return i.canListPrinters && i.directPrint;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Printer?> pickPrinter(BuildContext context) => Printing.pickPrinter(context: context);

  /// Stickers on Windows: the label printer's own page (see [stickerPage]).
  static bool _printerSettings(bool sticker) => sticker && !kIsWeb && Platform.isWindows;

  @override
  Future<bool> printDirect(Printer printer, PdfForPage build, PdfPageFormat format, String name,
          {bool sticker = false}) async =>
      Printing.directPrintPdf(
          printer: printer, onLayout: build, name: name, format: format, usePrinterSettings: _printerSettings(sticker));

  @override
  Future<bool> printerAvailable(Printer printer) async {
    try {
      return (await Printing.listPrinters()).any((p) => p.url == printer.url);
    } catch (_) {
      return true;
    }
  }

  @override
  Future<bool> printWithDialog(PdfForPage build, PdfPageFormat format, String name, {bool sticker = false}) =>
      Printing.layoutPdf(onLayout: build, name: name, format: format, usePrinterSettings: _printerSettings(sticker));
}

final labelPrintBackendProvider = Provider<LabelPrintBackend>((ref) => const _PrintingBackend());

/// Device settings of the labels dialog (shared_preferences): the last
/// paper, sticker size and label printer.
abstract final class LabelPrefs {
  static const mode = 'labels.mode'; // 'a4' | 'roll'
  static const layout = 'labels.layout'; // LabelLayout.name
  static const roll = 'labels.roll'; // LabelRoll.key
  static const content = 'labels.content'; // 'price' | 'specs'
  static const printerUrl = 'labels.printer_url';
  static const printerName = 'labels.printer_name';
}

/// What a sticker carries: the price tag, or the characteristics
/// ([buildSpecStickersPdf]).
enum StickerContent { price, specs }

/// Options dialog + print preview for price labels of [ids]. [specs]: opens
/// on the label printer's roll with the characteristics sticker («Печать
/// характеристик» → «На наклейку»).
Future<void> showPriceLabelsDialog(BuildContext context, Set<String> ids, {bool specs = false}) => showFormDialog<void>(
    context,
    title: specs ? context.l10n.prodSpecStickerTitle : context.l10n.prodPrintLabelsTitle,
    width: 520,
    child: _LabelsDialog(ids: ids, specs: specs));

class _LabelsDialog extends ConsumerStatefulWidget {
  const _LabelsDialog({required this.ids, this.specs = false});
  final Set<String> ids;
  final bool specs;
  @override
  ConsumerState<_LabelsDialog> createState() => _LabelsDialogState();
}

class _LabelsDialogState extends ConsumerState<_LabelsDialog> {
  LabelLayout _layout = LabelLayout.medium;
  final _copies = TextEditingController(text: '1');
  bool _barcode = true;
  bool _specs = true;
  bool _busy = false;

  /// A sticker roll of a label printer instead of an A4 sheet.
  late bool _roll = widget.specs;
  LabelRoll _size = LabelRoll.standard;
  bool _custom = false;
  final _w = TextEditingController(text: LabelRoll._n(LabelRoll.standard.widthMm));
  final _h = TextEditingController(text: LabelRoll._n(LabelRoll.standard.heightMm));

  /// What the stickers carry (a roll only; an A4 sheet prints price tags).
  late StickerContent _content = widget.specs ? StickerContent.specs : StickerContent.price;

  /// The label printer chosen on this device (desktop), printed to
  /// without the dialog.
  Printer? _printer;
  bool _canPick = false;

  /// The user changed the paper or size before the saved choice was read:
  /// the saved one does not undo it.
  bool _touched = false;

  void _choose(VoidCallback change) => setState(() {
        _touched = true;
        change();
      });

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final canPick = await ref.read(labelPrintBackendProvider).canPickPrinter();
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _canPick = canPick;
      if (prefs == null) return;
      final url = prefs.getString(LabelPrefs.printerUrl);
      if (canPick && _printer == null && url != null && url.isNotEmpty) {
        _printer = Printer(url: url, name: prefs.getString(LabelPrefs.printerName));
      }
      if (_touched) return;
      _roll = widget.specs || prefs.getString(LabelPrefs.mode) == 'roll';
      if (!widget.specs && prefs.getString(LabelPrefs.content) == StickerContent.specs.name) {
        _content = StickerContent.specs;
      }
      _layout = LabelLayout.values.where((v) => v.name == prefs!.getString(LabelPrefs.layout)).firstOrNull ?? _layout;
      final r = LabelRoll.parse(prefs.getString(LabelPrefs.roll));
      if (r != null) {
        _size = r;
        _custom = !LabelRoll.presets.contains(r);
        _w.text = LabelRoll._n(r.widthMm);
        _h.text = LabelRoll._n(r.heightMm);
      }
    });
  }

  /// The remembered printer is gone (renamed, removed): forgotten, so the
  /// next print opens the dialog until another one is chosen.
  Future<void> _forgetPrinter() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(LabelPrefs.printerUrl);
      await prefs.remove(LabelPrefs.printerName);
    } catch (_) {}
    if (mounted) setState(() => _printer = null);
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(LabelPrefs.mode, _roll ? 'roll' : 'a4');
      await prefs.setString(LabelPrefs.layout, _layout.name);
      await prefs.setString(LabelPrefs.roll, _size.key);
      if (_roll) await prefs.setString(LabelPrefs.content, _content.name);
      if (_printer != null) {
        await prefs.setString(LabelPrefs.printerUrl, _printer!.url);
        await prefs.setString(LabelPrefs.printerName, _printer!.name);
      }
    } catch (_) {}
  }

  /// The custom size typed in, or null when out of range.
  LabelRoll? get _customSize {
    final w = double.tryParse(_w.text.trim().replaceAll(',', '.'));
    final h = double.tryParse(_h.text.trim().replaceAll(',', '.'));
    if (w == null || h == null) return null;
    if (w < LabelRoll.minMm || w > LabelRoll.maxMm || h < LabelRoll.minMm || h > LabelRoll.maxMm) return null;
    return LabelRoll(w, h);
  }

  Future<void> _pickPrinter() async {
    final p = await ref.read(labelPrintBackendProvider).pickPrinter(context);
    if (p != null && mounted) _choose(() => _printer = p);
  }

  @override
  void dispose() {
    _copies.dispose();
    _w.dispose();
    _h.dispose();
    super.dispose();
  }

  Future<void> _print() async {
    if (_busy) return;
    final copies = int.tryParse(_copies.text.trim()) ?? 0;
    final l = context.l10n;
    if (copies < 1 || copies > 100) {
      showError(context, l.prodCopiesRange);
      return;
    }
    final roll = !_roll ? null : (_custom ? _customSize : _size);
    if (_roll && roll == null) {
      showError(context, l.prodLabelSizeRange('${LabelRoll.minMm.round()}', '${LabelRoll.maxMm.round()}'));
      return;
    }
    if (roll != null) _size = roll;
    setState(() => _busy = true);
    try {
      final products = await ref.read(productsRepoProvider).byIds(widget.ids);
      final store = ref.read(settingProvider('store_name'));
      final specs = roll != null && _content == StickerContent.specs;
      // Built for the page the printer reports (stickers: its own label
      // size, [stickerPage]); an A4 sheet ignores it.
      Future<Uint8List> build(PdfPageFormat page) => specs
          ? buildSpecStickersPdf(products,
              roll: roll, printerPage: page, copies: copies, showBarcode: _barcode, storeName: store)
          : buildPriceLabelsPdf(products,
              layout: _layout,
              roll: roll,
              printerPage: roll == null ? null : page,
              copies: copies,
              showBarcode: _barcode,
              showSpecs: _specs,
              storeName: store);
      await _save();
      final backend = ref.read(labelPrintBackendProvider);
      final format = roll?.format ?? PdfPageFormat.a4;
      final name = specs ? l.prodSpecs : l.prodPriceLabels;
      final sticker = roll != null;
      final printer = _printer;
      if (roll != null && printer != null && _canPick && !await backend.printerAvailable(printer)) {
        // Renamed or removed since it was chosen: the print dialog instead.
        await _forgetPrinter();
        if (mounted) showError(context, l.prodLabelPrinterGone(printer.name));
        await backend.printWithDialog(build, format, name, sticker: sticker);
      } else if (roll != null && printer != null && _canPick) {
        // The label printer chosen on this computer: no dialog. A job the
        // printer refuses (or never answers) keeps this dialog open.
        final ok = await backend
            .printDirect(printer, build, format, name, sticker: sticker)
            .timeout(Duration(seconds: 60 + products.length * copies), onTimeout: () => false);
        if (!ok) {
          if (mounted) showError(context, l.prodLabelPrintFailed(printer.name));
          return;
        }
      } else {
        await backend.printWithDialog(build, format, name, sticker: sticker);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copies = int.tryParse(_copies.text.trim()) ?? 0;
    final total = widget.ids.length * (copies < 1 ? 0 : copies);
    final pages = (total / _layout.perPage).ceil();
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;

    Widget tile(LabelLayout lt) {
      final on = lt == _layout;
      return Semantics(
        selected: on,
        button: true,
        child: Material(
          color: on ? c.primarySubtle : c.surface,
          shape: RoundedRectangleBorder(
            borderRadius: DdRadius.borderLg,
            side: BorderSide(color: on ? c.primary : c.borderDefault, width: on ? 2 : 1),
          ),
          child: InkWell(
            customBorder: const RoundedRectangleBorder(borderRadius: DdRadius.borderLg),
            onTap: () => _choose(() => _layout = lt),
            child: Padding(
              padding: const EdgeInsets.all(DdSpace.s12),
              child: Row(children: [
                PIconTile(DdIcons.tag, tone: on ? DdTone.primary : DdTone.neutral, size: DdSizesTokens.controlMd),
                const SizedBox(width: DdSpace.s12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(lt.labelIn(l),
                        style: dd.type.bodyStrong.copyWith(color: on ? c.primaryText : c.textPrimary)),
                    Text('${lt.cols} × ${lt.rows} · A4',
                        style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    // Scrolls when the sticker options do not fit (phones, a short window).
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s4, DdSpace.s24, DdSpace.s20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(_roll ? l.prodLabelsIntroRoll('${widget.ids.length}') : l.prodLabelsIntro('${widget.ids.length}'),
            key: const ValueKey('labels-intro'), style: dd.type.body.copyWith(color: c.textSecondary)),
        const SizedBox(height: DdSpace.s16),
        // Where it prints: an A4 sheet, or a roll of stickers of a label
        // printer (one label per page of the sticker's size).
        SegmentedButton<bool>(
          key: const ValueKey('labels-paper'),
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
                value: false,
                icon: const DdIcon(DdIcons.fileText, size: DdSizesTokens.iconSm),
                label: Text(l.prodLabelSheetA4, key: const ValueKey('labels-paper-a4'))),
            ButtonSegment(
                value: true,
                icon: const DdIcon(DdIcons.printer, size: DdSizesTokens.iconSm),
                label: Text(l.prodLabelRoll, key: const ValueKey('labels-paper-roll'))),
          ],
          selected: {_roll},
          onSelectionChanged: (v) => _choose(() => _roll = v.first),
        ),
        const SizedBox(height: DdSpace.s12),
        if (!_roll) ...[
          Text(l.prodLabelSize, style: dd.type.label.copyWith(color: c.textPrimary)),
          const SizedBox(height: DdSpace.s8),
          LayoutBuilder(builder: (context, box) {
            final cols = box.maxWidth >= 400 ? 2 : 1;
            final w = (box.maxWidth - DdSpace.s8 * (cols - 1)) / cols;
            return Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: [
              for (final lt in LabelLayout.values) SizedBox(width: w, child: tile(lt)),
            ]);
          }),
        ] else ...[
          // What goes on the sticker: the price tag or the characteristics.
          Text(l.prodStickerContent, style: dd.type.label.copyWith(color: c.textPrimary)),
          const SizedBox(height: DdSpace.s8),
          SegmentedButton<StickerContent>(
            key: const ValueKey('labels-content'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                  value: StickerContent.price,
                  icon: const DdIcon(DdIcons.tag, size: DdSizesTokens.iconSm),
                  label: Text(l.prodStickerPrice, key: const ValueKey('labels-content-price'))),
              ButtonSegment(
                  value: StickerContent.specs,
                  icon: const DdIcon(DdIcons.fileText, size: DdSizesTokens.iconSm),
                  label: Text(l.prodStickerSpecs, key: const ValueKey('labels-content-specs'))),
            ],
            selected: {_content},
            onSelectionChanged: (v) => _choose(() => _content = v.first),
          ),
          const SizedBox(height: DdSpace.s12),
          Text(l.prodLabelRollSize, style: dd.type.label.copyWith(color: c.textPrimary)),
          const SizedBox(height: DdSpace.s8),
          Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: [
            for (final r in LabelRoll.presets)
              ChoiceChip(
                key: ValueKey('labels-roll-${r.key}'),
                label: Text(l.prodLabelMm(r.size)),
                selected: !_custom && r == _size,
                onSelected: (_) => _choose(() {
                  _custom = false;
                  _size = r;
                }),
              ),
            ChoiceChip(
              key: const ValueKey('labels-roll-custom'),
              label: Text(l.prodLabelCustom),
              selected: _custom,
              onSelected: (_) => _choose(() => _custom = true),
            ),
          ]),
          if (_custom) ...[
            const SizedBox(height: DdSpace.s12),
            Row(children: [
              Expanded(
                child: DdTextField(
                  fieldKey: const ValueKey('labels-roll-w'),
                  label: l.prodLabelWidthMm,
                  controller: _w,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  numeric: true,
                  onChanged: (_) => _choose(() {}),
                ),
              ),
              const SizedBox(width: DdSpace.s12),
              Expanded(
                child: DdTextField(
                  fieldKey: const ValueKey('labels-roll-h'),
                  label: l.prodLabelHeightMm,
                  controller: _h,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  numeric: true,
                  onChanged: (_) => _choose(() {}),
                ),
              ),
            ]),
          ],
          const SizedBox(height: DdSpace.s12),
          // Desktop: the label printer of this computer, printed to directly.
          if (_canPick)
            Row(children: [
              DdIcon(DdIcons.printer, size: DdSizesTokens.iconSm, color: c.textTertiary),
              const SizedBox(width: DdSpace.s8),
              Expanded(
                child: Text(
                  _printer == null ? l.prodLabelPrinterNone : l.prodLabelPrinterIs(_printer!.name),
                  key: const ValueKey('labels-printer'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: dd.type.bodySm.copyWith(color: c.textSecondary),
                ),
              ),
              const SizedBox(width: DdSpace.s8),
              PBtn(
                key: const ValueKey('labels-printer-pick'),
                variant: DdButtonVariant.secondary,
                small: true,
                onPressed: _pickPrinter,
                label: _printer == null ? l.prodLabelPrinterPick : l.prodLabelPrinterChange,
              ),
            ]),
          const SizedBox(height: DdSpace.s8),
          Text(_canPick ? l.prodLabelRollHint : l.prodLabelRollHintPhone,
              key: const ValueKey('labels-roll-hint'),
              style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400)),
        ],
        const SizedBox(height: DdSpace.s16),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          SizedBox(
            width: 160,
            child: DdTextField(
              label: l.prodCopiesEach,
              controller: _copies,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              numeric: true,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _print(),
            ),
          ),
          const SizedBox(width: DdSpace.s16),
          Expanded(
            child: Text(_roll ? l.prodLabelsTotalRoll('$total') : l.prodLabelsTotal('$total', '$pages'),
                style: dd.type.bodySm.copyWith(
                    color: c.textSecondary, fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ]),
        const SizedBox(height: DdSpace.s12),
        Row(children: [
          DdSwitch(value: _barcode, onChanged: (v) => setState(() => _barcode = v)),
          const SizedBox(width: DdSpace.s8),
          Expanded(child: Text(l.prodPrintBarcode, style: dd.type.body.copyWith(color: c.textPrimary))),
        ]),
        if (!(_roll && _content == StickerContent.specs)) ...[
        const SizedBox(height: DdSpace.s8),
        Row(children: [
          DdSwitch(
            key: const ValueKey('labels-specs'),
            value: _specs,
            onChanged: (v) => setState(() => _specs = v),
          ),
          const SizedBox(width: DdSpace.s8),
          Expanded(child: Text(l.prodPrintSpecs, style: dd.type.body.copyWith(color: c.textPrimary))),
        ]),
        ],
        if (_busy)
          Padding(
            padding: const EdgeInsets.only(top: DdSpace.s8),
            child: Text(l.prodPreparingPdf, style: dd.type.bodySm.copyWith(color: c.infoText)),
          ),
        const SizedBox(height: DdSpace.s20),
        // Stacks the buttons when both do not fit (ky at 390).
        OverflowBar(
          alignment: MainAxisAlignment.end,
          spacing: DdSpace.s8,
          overflowSpacing: DdSpace.s8,
          overflowAlignment: OverflowBarAlignment.end,
          children: [
            PBtn(variant: DdButtonVariant.ghost, onPressed: () => Navigator.pop(context), label: l.commonCancel),
            PBtn(
              autofocus: true,
              onPressed: _busy || total == 0 ? null : _print,
              loading: _busy,
              icon: DdIcons.printer,
              label: l.commonPrint,
            ),
          ],
        ),
      ]),
    );
  }
}
