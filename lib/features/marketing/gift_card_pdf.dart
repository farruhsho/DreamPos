// A6 gift certificate blank (PDF). Moved out of gift_cards_tab.dart so the
// print layout (pt sizes, print colours) stays out of the UI design lint;
// re-exported there.
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/printing/pdf_fonts.dart';
import '../../core/widgets/widgets.dart' show formatDate;
import '../../l10n/l10n.dart';

Future<pw.Document> buildGiftCardPdf(GiftCard g, {required String store}) async {
  final theme = await PdfFonts.theme();
  final mono = await PdfFonts.monoBold();
  final doc = pw.Document(theme: theme);
  // a customer document: printed in the receipt language of the store
  final l = L.receipt;
  String p(String s) => L.printable(s);
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a6.landscape,
      margin: const pw.EdgeInsets.all(14),
      build: (_) => pw.Container(
        padding: const pw.EdgeInsets.all(14),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.indigo700, width: 2),
          borderRadius: pw.BorderRadius.circular(10),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Text(p(store), style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                ),
                pw.Text(p(l.mktPdfGiftTitle), style: const pw.TextStyle(fontSize: 9, color: PdfColors.indigo700)),
              ],
            ),
            pw.Spacer(),
            pw.Text(
              Money.format(g.initialAmount),
              style: pw.TextStyle(fontSize: 30, fontWeight: pw.FontWeight.bold, color: PdfColors.indigo800),
            ),
            pw.Text(
              p(g.expiresAt == null ? l.mktNoExpiry : l.mktPdfValidUntil(formatDate(g.expiresAt!))),
              style: const pw.TextStyle(fontSize: 9),
            ),
            pw.Spacer(),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Expanded(
                  child: pw.Text(p(l.mktPdfGiftNote), style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
                ),
                pw.Column(
                  children: [
                    pw.BarcodeWidget(
                      barcode: pw.Barcode.code128(),
                      data: g.code,
                      width: 150,
                      height: 40,
                      drawText: false,
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(g.code, style: pw.TextStyle(font: mono, fontSize: 10, letterSpacing: 1.5)),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return doc;
}

Future<void> printGiftCard(GiftCard g, {required String store}) async {
  final doc = await buildGiftCardPdf(g, store: store);
  await Printing.layoutPdf(name: L.current.corePrintJobGift(g.code), onLayout: (_) => doc.save());
}
