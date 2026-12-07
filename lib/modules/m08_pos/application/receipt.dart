import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../domain/sale_service.dart' show paymentMethodLabel;
import '../../m06_stock/domain/imei/imei_lookup.dart' show ImeiLookup;
import '../../../l10n/l10n.dart';
import '../../../core/db/database.dart';
import '../../../core/doc_number.dart';
import '../../../core/money.dart';
import '../../../core/format.dart' show formatDateTime;
import '../../../core/hardware/pdf_fonts.dart';

/// Everything needed to render a sale receipt.
class ReceiptData {
  ReceiptData({
    required this.sale,
    required this.items,
    required this.payments,
    required this.settings,
    this.cashier,
    this.customer,
    this.copy = false,
    this.imeis = const {},
  });

  final Sale sale;
  final List<SaleItem> items;
  final List<SalePayment> payments;
  final Map<String, String> settings;
  final User? cashier;
  final Customer? customer;
  final bool copy;

  /// The IMEI(s) of the phone sold on a line (sale line id → «IMEI 1» or
  /// «IMEI 1 / IMEI 2»), printed under the line.
  final Map<String, String> imeis;

  static Future<ReceiptData> load(AppDatabase db, String saleId, {bool copy = false}) async {
    final sale = await (db.select(db.sales)..where((s) => s.id.equals(saleId))).getSingle();
    final items = await (db.select(db.saleItems)..where((i) => i.saleId.equals(saleId))).get();
    final pays = await (db.select(db.salePayments)..where((p) => p.saleId.equals(saleId))).get();
    final settings = {for (final s in await db.select(db.settings).get()) s.key: s.value};
    final cashier = sale.cashierId == null
        ? null
        : await (db.select(db.users)..where((u) => u.id.equals(sale.cashierId!))).getSingleOrNull();
    final customer = sale.customerId == null
        ? null
        : await (db.select(db.customers)..where((c) => c.id.equals(sale.customerId!)))
            .getSingleOrNull();
    final units = await ImeiLookup(db).unitsOfSale(saleId);
    return ReceiptData(
        sale: sale,
        items: items,
        payments: pays,
        settings: settings,
        cashier: cashier,
        customer: customer,
        copy: copy,
        imeis: {
          for (final e in units.entries)
            e.key: e.value.serialNo2 == null ? e.value.serialNo : '${e.value.serialNo} / ${e.value.serialNo2}',
        });
  }

  /// Plain-text receipt (for preview, ESC/POS printers, sharing). [width] chars.
  /// Language: store setting `receipt_locale` (default ru).
  String toText({int width = 42}) {
    final l = L.forReceipt(settings);
    final b = StringBuffer();
    String center(String s) => s.length >= width ? s : ' ' * ((width - s.length) ~/ 2) + s;
    String lr(String l, String r) {
      final space = width - l.length - r.length;
      return space >= 1 ? '$l${' ' * space}$r' : '$l\n${' ' * (width - r.length)}$r';
    }

    final line = '-' * width;
    b.writeln(center(settings['store_name'] ?? 'DreamPOS'));
    if ((settings['store_address'] ?? '').isNotEmpty) b.writeln(center(settings['store_address']!));
    if ((settings['store_phone'] ?? '').isNotEmpty) b.writeln(center(l.corePrintPhone(settings['store_phone']!)));
    if ((settings['store_tax_id'] ?? '').isNotEmpty) b.writeln(center(l.corePrintTaxId(settings['store_tax_id']!)));
    b.writeln(line);
    b.writeln(center(copy ? l.coreReceiptCopyTitle(docNo(sale.number, sale.deviceCode)) : l.coreReceiptTitle(docNo(sale.number, sale.deviceCode))));
    b.writeln(center(formatDateTime(sale.createdAt)));
    if (cashier != null) b.writeln(l.corePrintCashier(cashier!.name));
    if (customer != null) b.writeln(l.corePrintCustomer(customer!.name));
    b.writeln(line);
    for (final i in items) {
      b.writeln(i.productName);
      b.writeln(lr('  ${Qty.format(i.qty)} x ${Money.format(i.unitPrice, withSymbol: false)}',
          Money.format((i.qty * i.unitPrice).round(), withSymbol: false)));
      if (i.discount > 0) b.writeln(lr('  ${l.commonDiscount}', '-${Money.format(i.discount, withSymbol: false)}'));
      if (imeis[i.id] case final imei?) b.writeln('  ${l.corePrintImei(imei)}');
      if (i.warrantyUntil != null) {
        b.writeln('  ${l.corePrintWarrantyUntil(formatDateTime(i.warrantyUntil!).split(' ').first)}');
      }
    }
    b.writeln(line);
    if (sale.discountTotal > 0) {
      b.writeln(lr(l.commonAmount, Money.format(sale.subtotal)));
      b.writeln(lr(l.commonDiscount, '-${Money.format(sale.discountTotal)}'));
    }
    b.writeln(lr(l.corePrintTotal, Money.format(sale.total)));
    if (sale.vatTotal > 0) b.writeln(lr(l.corePrintVatIncluded, Money.format(sale.vatTotal)));
    for (final p in payments) {
      final amount = p.method == 'cash' ? p.amount + sale.changeDue : p.amount;
      b.writeln(lr(paymentMethodLabel(p.method, l), Money.format(amount)));
    }
    if (sale.changeDue > 0) b.writeln(lr(l.commonChange, Money.format(sale.changeDue)));
    if (sale.bonusEarned > 0) b.writeln(lr(l.corePrintBonusEarned, Money.format(sale.bonusEarned)));
    if (customer != null && customer!.debtBalance > 0) {
      b.writeln(lr(l.corePrintCustomerDebt, Money.format(customer!.debtBalance)));
    }
    if (sale.status == 'voided') b.writeln(center(l.corePrintVoided));
    b.writeln(line);
    for (final l in (settings['receipt_footer'] ?? '').split('\n')) {
      if (l.trim().isEmpty) continue;
      for (var i = 0; i < l.length; i += width) {
        b.writeln(center(l.substring(i, i + width > l.length ? l.length : i + width).trim()));
      }
    }
    return L.printable(b.toString());
  }
}

/// Builds an 80mm (or 58mm) roll PDF.
Future<Uint8List> buildReceiptPdf(ReceiptData r, {double widthMm = 80}) async {
  final font = await PdfFonts.mono();
  final doc = pw.Document();
  final chars = widthMm >= 80 ? 42 : 32;
  final text = r.toText(width: chars);
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat(widthMm * PdfPageFormat.mm, double.infinity, marginAll: 3 * PdfPageFormat.mm),
    build: (_) => pw.Text(text, style: pw.TextStyle(font: font, fontSize: widthMm >= 80 ? 8 : 7)),
  ));
  return doc.save();
}

/// Sends the receipt to the system printer dialog (or default printer).
Future<void> printReceipt(AppDatabase db, String saleId, {bool copy = false}) async {
  final data = await ReceiptData.load(db, saleId, copy: copy);
  final width = double.tryParse(data.settings['receipt_width_mm'] ?? '') ?? 80;
  await Printing.layoutPdf(
    name: L.forReceipt(data.settings).corePrintJobReceipt(docNo(data.sale.number, data.sale.deviceCode)),
    format: PdfPageFormat(width * PdfPageFormat.mm, double.infinity),
    onLayout: (_) => buildReceiptPdf(data, widthMm: width),
  );
}

/// Shares a sale's receipt ([shareReceipt]); a test puts its own in place.
typedef ReceiptSharer = Future<void> Function(AppDatabase db, String saleId, {bool copy});

/// Whether «Поделиться чеком» is offered: phones and tablets (Android, iOS),
/// where a till often has no receipt printer.
bool get receiptShareSupported => switch (defaultTargetPlatform) {
  TargetPlatform.android || TargetPlatform.iOS => true,
  _ => false,
};

/// The receipt as a PDF in the system share sheet (Telegram, mail, «Сохранить
/// в файлы»…): the same roll as [printReceipt], for a phone without a printer.
Future<void> shareReceipt(AppDatabase db, String saleId, {bool copy = false}) async {
  final data = await ReceiptData.load(db, saleId, copy: copy);
  final width = double.tryParse(data.settings['receipt_width_mm'] ?? '') ?? 80;
  final no = docNo(data.sale.number, data.sale.deviceCode);
  await Printing.sharePdf(bytes: await buildReceiptPdf(data, widthMm: width), filename: 'chek_$no.pdf');
}
