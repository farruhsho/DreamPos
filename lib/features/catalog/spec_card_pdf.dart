// «Печать характеристик»: the showcase card of a product as a PDF
// (owner 2026-12-05: «распечатать характеристику телефона, красиво
// оформить»). What goes on the card is read by
// lib/modules/m04_catalog/domain/spec_card.dart; this file only draws it.
//
// Design: the card is laid out once at A6 (105 × 148 mm) and scaled for A5
// (×√2) and A4 (×2), so every format looks the same. One accent colour
// (Dream Indigo, the app's primary), one type family (the bundled Roboto,
// Cyrillic and uz ʻ), a 4-pt grid, generous margins:
//
//   ▬ STORE NAME
//   Model name, large                      ┌──────┐
//   [ПАМЯТЬ 128 ГБ] [ОЗУ 8 ГБ] [ЦВЕТ …]    │photo │
//                                          └──────┘
//   ХАРАКТЕРИСТИКИ
//   Экран ............ 6,1" OLED   (hairline rows)
//   text lines
//   ┌ price band (accent) ─────────── [Гарантия 12 мес.] ┐
//   │ ЦЕНА  12 990 000 сум    Оптом: …                    │
//   └─────────────────────────────────────────────────────┘
//   ||||||| barcode                       арт. 00012 · date
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/db/database.dart';
import '../../core/format.dart';
import '../../core/hardware/pdf_fonts.dart';
import '../../core/money.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/domain/spec_card.dart';
import 'phone_specs_ui.dart';

/// Colours of the card: one accent and neutral greys.
abstract final class SpecCardColors {
  static const accent = PdfColor.fromInt(0xFF4F46E5); // Dream Indigo (primary)
  static const accentTint = PdfColor.fromInt(0xFFEEF0FE);
  static const onAccent = PdfColors.white;
  static const onAccentMuted = PdfColor.fromInt(0xFFC7CBFA);
  static const ink = PdfColor.fromInt(0xFF111827);
  static const text = PdfColor.fromInt(0xFF374151);
  static const muted = PdfColor.fromInt(0xFF6B7280);
  static const faint = PdfColor.fromInt(0xFF9CA3AF);
  static const hairline = PdfColor.fromInt(0xFFE5E7EB);
  static const photoBg = PdfColor.fromInt(0xFFF5F6F8);
  static const cutMark = PdfColor.fromInt(0xFFB0B4BC);
}

/// Everything one card prints, in the print language.
class SpecCardContent {
  SpecCardContent({
    required this.model,
    required this.badges,
    required this.rows,
    required this.notes,
    required this.price,
    this.store,
    this.wholesale,
    this.warranty,
    this.barcode,
    this.barcodeKind,
    this.sku,
    this.photo,
    required this.printed,
    required this.specsTitle,
    required this.priceTitle,
  });

  final String? store;
  final String model;

  /// Memory, RAM, colour: (caption, value).
  final List<(String, String)> badges;
  final List<SpecRow> rows;
  final List<String> notes;

  /// Price split for the big type: number and currency symbol; null when
  /// the product has no price (the «Без цены» gap): the card then prints no
  /// «Цена 0», only the warranty.
  final ({String number, String symbol, bool symbolBefore})? price;
  final String? wholesale;
  final String? warranty;
  final String? barcode;
  final SpecBarcode? barcodeKind;
  final String? sku;
  final pw.ImageProvider? photo;
  final String printed;

  /// «Характеристики», «Цена» in the print language.
  final String specsTitle;
  final String priceTitle;
}

/// Reads [p] into the card's content in the print language [pl].
SpecCardContent specCardContent(
  Product p, {
  required AppLocalizations pl,
  String? storeName,
  bool showWholesale = false,
  Uint8List? photo,
  DateTime? date,
  CurrencyConfig? currency,
}) {
  String t(String s) => L.printable(s);
  // The same reader as the price tag's (1.1.8); the card prints the values
  // in its own language too («128 GB», «Qora» on a uz card).
  final phone = phoneSpecParts(p.name, phoneSpecLabelSets(pl), pl, values: phoneSpecLabels(pl));
  final badges = <(String, String)>[for (final (h, v) in phone?.parts ?? const <(String, String)>[]) (t(h), t(v))];
  final img = photo == null ? null : _image(photo);
  final wholesale = showWholesale && p.wholesalePrice != null && p.wholesalePrice! > 0
      ? t(pl.prodCardWholesale(Money.format(p.wholesalePrice!, c: currency)))
      : null;
  final text = parseSpecText(p.description);
  final fit = fitSpecText(text,
      roomLines: specCardRoom(badges: badges.isNotEmpty, photo: img != null, wholesale: wholesale != null));
  final cfg = currency ?? Money.currency;
  final code = p.barcode?.trim();
  final store = storeName?.trim();
  return SpecCardContent(
    store: store == null || store.isEmpty ? null : t(store),
    model: t(phone?.model ?? p.name.trim()),
    badges: badges,
    rows: [for (final r in fit.rows) (key: t(r.key), value: t(r.value))],
    notes: [for (final n in fit.notes) t(n)],
    price: p.price <= 0
        ? null
        : (number: Money.format(p.price, withSymbol: false, c: cfg), symbol: cfg.symbol, symbolBefore: cfg.symbolBefore),
    wholesale: wholesale,
    warranty: p.warrantyMonths > 0 ? t('${pl.prodWarranty} ${pl.prodMonthsShort('${p.warrantyMonths}')}') : null,
    barcode: code == null || code.isEmpty ? null : code,
    barcodeKind: specCardBarcode(code),
    sku: p.sku == null || p.sku!.trim().isEmpty ? null : t(pl.prodSkuShort(p.sku!.trim())),
    photo: img,
    printed: t(pl.prodCardPrinted(formatDate(date ?? DateTime.now()))),
    specsTitle: t(pl.prodSpecs),
    priceTitle: t(pl.prodCardPrice),
  );
}

pw.ImageProvider? _image(Uint8List bytes) {
  try {
    return pw.MemoryImage(bytes);
  } catch (_) {
    return null; // not a readable image: the card goes without it
  }
}

/// Builds the spec cards of [products] (one per product, in order).
/// [photos] = product id → photo bytes; [lang] = the print language
/// (default: the store's receipt language, as the price labels); [theme]
/// can be injected in tests.
Future<Uint8List> buildSpecCardsPdf(
  List<Product> products, {
  SpecCardFormat format = SpecCardFormat.a5,
  bool showWholesale = false,
  String? storeName,
  Map<String, Uint8List> photos = const {},
  DateTime? date,
  CurrencyConfig? currency,
  AppLocalizations? lang,
  pw.ThemeData? theme,
}) async {
  final th = theme ?? await PdfFonts.theme();
  final pl = lang ?? L.receipt;
  final doc = pw.Document(theme: th, title: L.printable(pl.prodSpecs), author: 'DreamPOS');
  final cards = [
    for (final p in products)
      specCardContent(p,
          pl: pl,
          storeName: storeName,
          showWholesale: showWholesale,
          photo: photos[p.id],
          date: date,
          currency: currency),
  ];
  switch (format) {
    case SpecCardFormat.a4:
    case SpecCardFormat.a5:
      final page = format == SpecCardFormat.a4 ? PdfPageFormat.a4 : PdfPageFormat.a5;
      for (final c in cards) {
        doc.addPage(pw.Page(
          pageFormat: page,
          theme: th,
          margin: pw.EdgeInsets.zero,
          build: (_) => _card(c, format.scale, page.width, th.defaultTextStyle.font),
        ));
      }
    case SpecCardFormat.a6:
      const page = PdfPageFormat.a4;
      final w = page.width / 2, h = page.height / 2;
      for (var i = 0; i < cards.length; i += 4) {
        final chunk = cards.sublist(i, (i + 4).clamp(0, cards.length));
        doc.addPage(pw.Page(
          pageFormat: page,
          theme: th,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Stack(children: [
            for (var j = 0; j < chunk.length; j++)
              pw.Positioned(
                left: (j % 2) * w,
                top: (j ~/ 2) * h,
                child: pw.SizedBox(width: w, height: h, child: _card(chunk[j], 1, w, th.defaultTextStyle.font)),
              ),
            ..._cutMarks(page.width, page.height),
          ]),
        ));
      }
  }
  return doc.save();
}

/// Cut marks of a 2 × 2 sheet: the two cut lines at the sheet edges (long
/// enough to show past the printer's margin) and a cross in the middle.
List<pw.Widget> _cutMarks(double w, double h) {
  const len = 30.0, cross = 9.0, t = 0.5;
  pw.Widget line(double left, double top, double width, double height) => pw.Positioned(
      left: left,
      top: top,
      child: pw.Container(width: width, height: height, color: SpecCardColors.cutMark));
  return [
    line(w / 2 - t / 2, 0, t, len),
    line(w / 2 - t / 2, h - len, t, len),
    line(0, h / 2 - t / 2, len, t),
    line(w - len, h / 2 - t / 2, len, t),
    line(w / 2 - t / 2, h / 2 - cross, t, cross * 2),
    line(w / 2 - cross, h / 2 - t / 2, cross * 2, t),
  ];
}

/// One card filling its box of [width]; [k] scales the A6 design (sizes in
/// pt at A6). [font] is the theme's font for the barcode digits (the
/// barcode widget does not take the theme's).
pw.Widget _card(SpecCardContent c, double k, double width, pw.Font? font) {
  double u(double v) => v * k;
  final padX = u(20);
  pw.TextStyle st(double size, {PdfColor color = SpecCardColors.text, bool bold = false, double spacing = 0}) =>
      pw.TextStyle(
        fontSize: u(size),
        color: color,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        letterSpacing: spacing == 0 ? null : u(spacing),
        lineSpacing: u(size * 0.18),
      );
  pw.Widget gap(double v) => pw.SizedBox(height: u(v), width: u(v));
  pw.Widget caption(String text, {PdfColor color = SpecCardColors.muted}) =>
      pw.Text(text.toUpperCase(), style: st(5.6, color: color, bold: true, spacing: 1.1));

  // ---- header: accent bar + store name
  final header = pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
    pw.Container(
      width: u(22),
      height: u(3),
      decoration: pw.BoxDecoration(color: SpecCardColors.accent, borderRadius: pw.BorderRadius.circular(u(1.5))),
    ),
    if (c.store != null) ...[
      gap(5),
      pw.Text(c.store!.toUpperCase(),
          maxLines: 1, style: st(6.4, color: SpecCardColors.accent, bold: true, spacing: 1.3)),
    ],
  ]);

  // ---- memory / RAM / colour badges
  pw.Widget badge((String, String) b) => pw.Container(
        padding: pw.EdgeInsets.fromLTRB(u(7), u(4.5), u(7), u(5)),
        decoration: pw.BoxDecoration(color: SpecCardColors.accentTint, borderRadius: pw.BorderRadius.circular(u(5))),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, mainAxisSize: pw.MainAxisSize.min, children: [
          caption(b.$1, color: SpecCardColors.accent),
          gap(1.5),
          pw.Text(b.$2, maxLines: 1, style: st(10.5, color: SpecCardColors.ink, bold: true)),
        ]),
      );
  final badges = c.badges.isEmpty
      ? null
      : pw.Wrap(spacing: u(5), runSpacing: u(5), children: [for (final b in c.badges) badge(b)]);

  // ---- title block: model (+ badges) and the photo
  final model = pw.Text(c.model, maxLines: 3, style: st(17, color: SpecCardColors.ink, bold: true));
  final titleCol = pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
    model,
    if (badges != null) ...[gap(9), badges],
  ]);
  final title = c.photo == null
      ? titleCol
      : pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(child: titleCol),
          gap(10),
          pw.Container(
            width: u(84),
            height: u(84),
            padding: pw.EdgeInsets.all(u(4)),
            decoration: pw.BoxDecoration(color: SpecCardColors.photoBg, borderRadius: pw.BorderRadius.circular(u(8))),
            child: pw.ClipRRect(
              horizontalRadius: u(5),
              verticalRadius: u(5),
              child: pw.Image(c.photo!, fit: pw.BoxFit.contain),
            ),
          ),
        ]);

  // ---- characteristics table and text
  final table = <pw.Widget>[
    if (c.rows.isNotEmpty) ...[
      caption(c.specsTitle),
      gap(3),
      for (var i = 0; i < c.rows.length; i++)
        pw.Container(
          padding: pw.EdgeInsets.symmetric(vertical: u(2.6)),
          decoration: pw.BoxDecoration(
            border: i == c.rows.length - 1
                ? null
                : pw.Border(bottom: pw.BorderSide(color: SpecCardColors.hairline, width: u(0.5))),
          ),
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Expanded(
                flex: 2, child: pw.Text(c.rows[i].key, maxLines: 2, style: st(7.4, color: SpecCardColors.muted))),
            gap(6),
            pw.Expanded(
                flex: 3,
                child: pw.Text(c.rows[i].value, maxLines: 2, style: st(7.4, color: SpecCardColors.ink))),
          ]),
        ),
    ],
    if (c.notes.isNotEmpty) ...[
      gap(c.rows.isEmpty ? 0 : 7),
      pw.Text(c.notes.join('\n'), maxLines: specCardMaxNoteLines, style: st(7, color: SpecCardColors.text)),
    ],
  ];

  // ---- price band
  final symbolStyle = st(13, color: SpecCardColors.onAccent, bold: true);
  final numberStyle = st(27, color: SpecCardColors.onAccent, bold: true);
  final amount = c.price;
  // The price keeps its own height whatever its length: aligned (loose
  // width), not stretched — a stretched FittedBox keeps the text's aspect
  // ratio, so «0» or «500» made the band as tall as it was wide.
  final price = amount == null
      ? null
      : pw.Align(
          alignment: pw.Alignment.centerLeft,
          child: pw.FittedBox(
            fit: pw.BoxFit.scaleDown,
            alignment: pw.Alignment.centerLeft,
            child: pw.RichText(
              text: pw.TextSpan(children: [
                if (amount.symbolBefore) pw.TextSpan(text: '${amount.symbol} ', style: symbolStyle),
                pw.TextSpan(text: amount.number, style: numberStyle),
                if (!amount.symbolBefore) pw.TextSpan(text: ' ${amount.symbol}', style: symbolStyle),
              ]),
            ),
          ),
        );
  pw.Widget warrantyPill({required bool onAccent}) => pw.Container(
        padding: pw.EdgeInsets.fromLTRB(u(6), u(2.2), u(6), u(2.6)),
        decoration: pw.BoxDecoration(
            color: onAccent ? SpecCardColors.onAccent : SpecCardColors.accentTint,
            borderRadius: pw.BorderRadius.circular(u(6))),
        child: pw.Text(c.warranty!, maxLines: 1, style: st(6.2, color: SpecCardColors.accent, bold: true)),
      );
  final pw.Widget? band;
  if (price != null) {
    band = pw.Container(
      padding: pw.EdgeInsets.fromLTRB(u(12), u(9), u(12), u(10)),
      decoration: pw.BoxDecoration(color: SpecCardColors.accent, borderRadius: pw.BorderRadius.circular(u(8))),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
          pw.Expanded(child: caption(c.priceTitle, color: SpecCardColors.onAccentMuted)),
          if (c.warranty != null) warrantyPill(onAccent: true),
        ]),
        gap(2),
        price,
        if (c.wholesale != null) ...[
          gap(1),
          pw.Text(c.wholesale!, maxLines: 1, style: st(7.2, color: SpecCardColors.onAccentMuted)),
        ],
      ]),
    );
  } else if (c.warranty != null || c.wholesale != null) {
    // No price: no «Цена 0» on the shop window, the warranty stays.
    band = pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
      if (c.warranty != null) warrantyPill(onAccent: false),
      if (c.wholesale != null) ...[
        gap(6),
        pw.Expanded(child: pw.Text(c.wholesale!, maxLines: 1, style: st(7.2, color: SpecCardColors.muted))),
      ],
    ]);
  } else {
    band = null;
  }

  // ---- barcode, SKU, date
  final code = c.barcode;
  final kind = c.barcodeKind;
  final barcode = code == null || kind == null
      ? null
      : pw.BarcodeWidget(
          barcode: kind == SpecBarcode.ean13 ? pw.Barcode.ean13() : pw.Barcode.code128(),
          data: code,
          // EAN-13 at its usual size; Code 128 by length (11 modules a
          // character + start/stop), so long codes keep scannable bars.
          width: u(kind == SpecBarcode.ean13 ? 104 : ((code.length * 11 + 35) * 0.85).clamp(90.0, 170.0)),
          height: u(30),
          drawText: true,
          color: SpecCardColors.ink,
          textStyle: st(6.4, color: SpecCardColors.ink).copyWith(font: font),
        );
  final footer = pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
    ?barcode,
    pw.Expanded(
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        if (c.sku != null) pw.Text(c.sku!, maxLines: 1, style: st(6.6, color: SpecCardColors.text)),
        gap(1.5),
        pw.Text(c.printed, maxLines: 1, style: st(5.4, color: SpecCardColors.faint)),
      ]),
    ),
  ]);

  return pw.Padding(
    padding: pw.EdgeInsets.fromLTRB(padX, u(20), padX, u(18)),
    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      header,
      gap(10),
      title,
      gap(13),
      // The table takes the room left; [fitSpecText] keeps it about that
      // size, and a table that is still taller (long values, a long model
      // name) is scaled down to fit rather than cut.
      // (An empty table, or no room left at all, is no box: FittedBox
      // cannot scale into a 0 × 0 box — it would paint a NaN transform.)
      pw.Expanded(
        child: table.isEmpty
            ? pw.SizedBox()
            : pw.LayoutBuilder(
                builder: (_, box) => box == null || box.maxHeight < 1
                    ? pw.SizedBox()
                    : pw.FittedBox(
                        fit: pw.BoxFit.scaleDown,
                        alignment: pw.Alignment.topLeft,
                        child: pw.SizedBox(
                          width: width - 2 * padX,
                          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: table),
                        ),
                      ),
              ),
      ),
      if (band != null) ...[gap(8), band],
      gap(10),
      footer,
    ]),
  );
}
