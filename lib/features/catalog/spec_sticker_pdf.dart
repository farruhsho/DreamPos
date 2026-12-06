// «Характеристики на наклейке»: a product's specs on one sticker of a label
// printer's roll (owner, 2026-12-06: «характеристику я хотел бы напечатать
// на наклейку»; his roll is 58 × 30 mm). The A4 / A5 / A6 card is
// spec_card_pdf.dart; this is its compact, black-only form for a thermal
// head (203 dpi): no greys, no tints, no type under 6 pt.
//
// Top to bottom: the model (bold, up to two lines), memory · RAM · colour,
// then the description's «Ключ: значение» rows as many as fit, then the
// price. The barcode and the store name come only when the rows left room:
// specs are never dropped for them. A row that does not fit is left out,
// never cut in half or shrunk.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/db/database.dart';
import '../../core/hardware/pdf_fonts.dart';
import '../../core/money.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/domain/spec_card.dart';
import 'phone_specs_ui.dart' show phoneSpecLabelSets, phoneSpecLabels, phoneSpecParts;
import 'price_labels.dart' show LabelRoll, labelBarcode, stickerPage, stickerPdfPage;

/// Smallest type a thermal head prints readably.
const specStickerMinPt = 6.0;

/// What one spec sticker prints and in which sizes, for a sticker of
/// [widthPt] × [heightPt] (laid out, not turned). Pure: the rows that fit
/// are counted from the type sizes, so nothing is measured while drawing.
class SpecStickerPlan {
  SpecStickerPlan._({
    required this.model,
    required this.k,
    required this.pad,
    required this.modelLines,
    required this.badgeLine,
    required this.rows,
    required this.price,
    required this.barcode,
    required this.store,
    required this.warranty,
  });

  final String model;

  /// Type scale (58 × 30 mm = 1; never below 1, so never below 6 pt).
  final double k;
  final double pad;
  final int modelLines;
  final String? badgeLine;
  final List<SpecRow> rows;
  final String? price;
  final String? barcode;
  final String? store;
  final String? warranty;

  double get modelPt => 8.5 * k;
  double get textPt => 6.5 * k;
  double get pricePt => 15 * k;
  double get storePt => specStickerMinPt * k;
  /// Line height of the bundled Roboto, with room to spare.
  static const lineHeight = 1.3;
  double get barcodeHeight => 9 * PdfPageFormat.mm * math.min(k, 1.4);

  static SpecStickerPlan of({
    required double widthPt,
    required double heightPt,
    required String model,
    required List<(String, String)> badges,
    required List<SpecRow> allRows,
    required String? price,
    String? barcode,
    String? store,
    String? warranty,
    bool showBarcode = true,
  }) {
    final wMm = widthPt / PdfPageFormat.mm, hMm = heightPt / PdfPageFormat.mm;
    final k = math.min(wMm / 58, hMm / 30).clamp(1.0, 1.25);
    final pad = 1.5 * PdfPageFormat.mm;
    final inner = widthPt - 2 * pad;
    var left = heightPt - 2 * pad;
    // Roboto averages about 0.55 em a character (bold 0.6).
    int lines(String s, double pt, {bool bold = false}) =>
        math.max(1, (s.length * pt * (bold ? 0.6 : 0.55) / inner).ceil());
    final plan0 = SpecStickerPlan._(
        model: model, k: k, pad: pad, modelLines: 1, badgeLine: null, rows: const [], price: null, barcode: null, store: null, warranty: null);
    final modelLines = math.min(2, lines(model, plan0.modelPt, bold: true));
    left -= modelLines * plan0.modelPt * lineHeight;
    if (price != null) left -= plan0.pricePt * lineHeight + 1;
    final badgeLine = badges.isEmpty ? null : badges.map((b) => b.$2).join(' · ');
    if (badgeLine != null) {
      final n = math.min(2, lines(badgeLine, plan0.textPt, bold: true));
      left -= n * plan0.textPt * lineHeight;
    }
    final rowH = plan0.textPt * lineHeight;
    final rows = <SpecRow>[];
    for (final r in allRows) {
      if (left < rowH) break;
      rows.add(r);
      left -= rowH;
    }
    String? warrantyLine;
    if (warranty != null && rows.length == allRows.length && left >= rowH) {
      warrantyLine = warranty;
      left -= rowH;
    }
    String? code;
    if (showBarcode && barcode != null && rows.length == allRows.length && wMm >= 40 && left >= plan0.barcodeHeight + 2) {
      code = barcode;
      left -= plan0.barcodeHeight + 2;
    }
    String? storeLine;
    if (store != null && rows.length == allRows.length && left >= plan0.storePt * lineHeight) {
      storeLine = store;
    }
    return SpecStickerPlan._(
      model: model,
      k: k,
      pad: pad,
      modelLines: modelLines,
      badgeLine: badgeLine,
      rows: rows,
      price: price,
      barcode: code,
      store: storeLine,
      warranty: warrantyLine,
    );
  }
}

/// The plan of [p]'s spec sticker of [widthPt] × [heightPt] in the print
/// language [pl].
SpecStickerPlan specStickerPlanOf(Product p,
    {required double widthPt,
    required double heightPt,
    required AppLocalizations pl,
    String? storeName,
    CurrencyConfig? currency,
    bool showBarcode = true}) {
  String t(String s) => L.printable(s);
  final phone = phoneSpecParts(p.name, phoneSpecLabelSets(pl), pl, values: phoneSpecLabels(pl));
  final text = parseSpecText(p.description);
  final code = p.barcode?.trim();
  final store = storeName?.trim();
  return SpecStickerPlan.of(
    widthPt: widthPt,
    heightPt: heightPt,
    model: t(phone?.model ?? p.name.trim()),
    badges: [for (final (h, v) in phone?.parts ?? const <(String, String)>[]) (t(h), t(v))],
    allRows: [for (final r in text.rows) (key: t(r.key), value: t(r.value))],
    price: p.price <= 0 ? null : Money.format(p.price, c: currency),
    barcode: code == null || code.isEmpty || labelBarcode(code) == null ? null : code,
    store: store == null || store.isEmpty ? null : t(store),
    warranty: p.warrantyMonths > 0 ? t('${pl.prodWarranty}: ${pl.prodMonthsShort('${p.warrantyMonths}')}') : null,
    showBarcode: showBarcode,
  );
}

/// One spec sticker per product (× [copies]) on the label printer's page
/// ([stickerPage]: the printer's own size wins, a turned page is drawn
/// turned). [theme] can be injected in tests.
Future<Uint8List> buildSpecStickersPdf(
  List<Product> products, {
  required LabelRoll roll,
  PdfPageFormat? printerPage,
  int copies = 1,
  bool showBarcode = true,
  String? storeName,
  CurrencyConfig? currency,
  pw.ThemeData? theme,
}) async {
  final th = theme ?? await PdfFonts.theme();
  final pl = L.receipt;
  final doc = pw.Document(theme: th, title: L.printable(pl.prodSpecs), author: 'DreamPOS');
  final sp = stickerPage(roll, printerPage);
  final w = sp.roll.format.width, h = sp.roll.format.height;
  for (final p in products) {
    final plan =
        specStickerPlanOf(p, widthPt: w, heightPt: h, pl: pl, storeName: storeName, currency: currency, showBarcode: showBarcode);
    final sticker = _sticker(plan, w, h, th);
    for (var i = 0; i < copies; i++) {
      doc.addPage(stickerPdfPage(sp, th, sticker));
    }
  }
  return doc.save();
}

pw.Widget _sticker(SpecStickerPlan plan, double w, double h, pw.ThemeData th) {
  const black = PdfColors.black;
  final bold = pw.TextStyle(fontWeight: pw.FontWeight.bold, color: black, lineSpacing: 0);
  final text = pw.TextStyle(fontSize: plan.textPt, color: black);
  return pw.Container(
    width: w,
    height: h,
    padding: pw.EdgeInsets.all(plan.pad),
    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      if (plan.store != null)
        pw.Text(plan.store!, maxLines: 1, overflow: pw.TextOverflow.clip, style: text.copyWith(fontSize: plan.storePt)),
      pw.Text(plan.model, maxLines: plan.modelLines, overflow: pw.TextOverflow.clip, style: bold.copyWith(fontSize: plan.modelPt)),
      if (plan.badgeLine != null)
        pw.Text(plan.badgeLine!, maxLines: 2, overflow: pw.TextOverflow.clip, style: bold.copyWith(fontSize: plan.textPt)),
      // The rows take the height left and are clipped there, so the price
      // below always prints.
      pw.Expanded(
        child: pw.ClipRect(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            for (final r in plan.rows)
              pw.RichText(
                maxLines: 1,
                overflow: pw.TextOverflow.clip,
                text: pw.TextSpan(style: text, children: [
                  pw.TextSpan(text: '${r.key}: ', style: bold.copyWith(fontSize: plan.textPt)),
                  pw.TextSpan(text: r.value),
                ]),
              ),
            if (plan.warranty != null)
              pw.Text(plan.warranty!, maxLines: 1, overflow: pw.TextOverflow.clip, style: text),
          ]),
        ),
      ),
      if (plan.price != null)
        pw.FittedBox(
          fit: pw.BoxFit.scaleDown,
          alignment: pw.Alignment.centerLeft,
          child: pw.Text(plan.price!, style: bold.copyWith(fontSize: plan.pricePt)),
        ),
      if (plan.barcode != null) ...[
        pw.SizedBox(height: 2),
        pw.BarcodeWidget(
          barcode: labelBarcode(plan.barcode)!,
          data: plan.barcode!,
          height: plan.barcodeHeight,
          color: black,
          drawText: true,
          textStyle: pw.TextStyle(font: th.defaultTextStyle.font, fontSize: specStickerMinPt, color: black),
        ),
      ],
    ]),
  );
}

