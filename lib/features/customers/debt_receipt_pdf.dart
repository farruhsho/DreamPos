// 80mm debt payment receipt (PDF). Moved out of customer_dialogs.dart so the
// print layout (pt sizes) stays out of the UI design lint; re-exported there.
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/money.dart';
import '../../core/hardware/pdf_fonts.dart';
import '../../core/widgets/widgets.dart' show formatDateTime;
import '../../modules/m08_pos/domain/sale_service.dart' show paymentMethodLabel;
import '../../l10n/l10n.dart';
import 'customer_dialogs.dart' show DebtPaymentInfo;

/// 80mm receipt for a debt payment, in the receipt language ([L.receipt])
/// unless [l] is given.
Future<pw.Document> buildDebtReceiptPdf(DebtPaymentInfo p, {required String store, AppLocalizations? l}) async {
  final tr = l ?? L.receipt;
  String pr(String s) => L.printable(s);
  final font = await PdfFonts.mono();
  final bold = await PdfFonts.monoBold();
  final doc = pw.Document();
  final s = pw.TextStyle(font: font, fontSize: 8);
  final b = pw.TextStyle(font: bold, fontSize: 9);
  pw.Widget row(String left, String r, {bool strong = false}) => pw.Row(
    children: [
      pw.Expanded(child: pw.Text(pr(left), style: strong ? b : s)),
      pw.Text(r, style: strong ? b : s),
    ],
  );
  doc.addPage(
    pw.Page(
      pageFormat: const PdfPageFormat(80 * PdfPageFormat.mm, double.infinity, marginAll: 4 * PdfPageFormat.mm),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Center(child: pw.Text(store, style: b)),
          pw.SizedBox(height: 4),
          pw.Center(child: pw.Text(pr(tr.custPdfSlipTitle), style: b)),
          pw.Center(child: pw.Text(pr(tr.custPdfSlipSubtitle), style: s)),
          pw.SizedBox(height: 6),
          row(tr.commonDate, formatDateTime(p.at)),
          row(tr.commonCustomer, p.customerName),
          row(tr.commonCashier, p.cashier),
          pw.Divider(),
          row(tr.custPdfDebtBefore, Money.format(p.debtBefore)),
          row(tr.custPdfPaid(paymentMethodLabel(p.method, tr)), Money.format(p.amount), strong: true),
          row(tr.custPdfDebtAfter, Money.format(p.debtAfter), strong: true),
          pw.Divider(),
          pw.SizedBox(height: 12),
          pw.Text(pr(tr.custPdfSignature), style: s),
          pw.SizedBox(height: 8),
          pw.Center(child: pw.Text(pr(tr.custThanks), style: s)),
        ],
      ),
    ),
  );
  return doc;
}

Future<void> printDebtReceipt(DebtPaymentInfo p, {required String store}) async {
  final doc = await buildDebtReceiptPdf(p, store: store);
  await Printing.layoutPdf(name: L.receipt.custPdfJobName(p.customerName), onLayout: (_) => doc.save());
}
