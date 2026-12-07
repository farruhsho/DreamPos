// «Пречек» (pre-check): a slip printed or shared from the till BEFORE payment.
// It shows what the customer is about to pay: the lines, discounts and the
// total, priced exactly as `PosActions._pay` prices the cart (the same quote,
// plus the cash-rounded total). It is not a sale: nothing is posted, no
// number is taken, and the slip says it is not a receipt.
import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/db/database.dart';
import '../../../core/format.dart' show formatDateTime;
import '../../../core/hardware/pdf_fonts.dart';
import '../../../core/money.dart';
import '../../../domain/errors.dart';
import '../../../l10n/l10n.dart';
import '../../m11_marketing/domain/pricing.dart' show PricingResult;
import '../domain/sale_service.dart' show PaymentInput, SaleService;
import 'cart_controller.dart';

/// One line of the pre-check, as checkout would write it.
class PreCheckLine {
  const PreCheckLine({
    required this.name,
    required this.qty,
    required this.unitPrice,
    required this.gross,
    required this.discount,
    required this.total,
    this.imei,
  });

  final String name;
  final double qty;
  final int unitPrice;

  /// `qty × unitPrice`, rounded (the receipt's line amount).
  final int gross;

  /// Every discount of the line: automatic, manual and its share of the order
  /// discount (`PricedLine.discount`, the receipt's line discount).
  final int discount;
  final int total;
  final String? imei;
}

/// Everything printed on a pre-check.
class PreCheckData {
  PreCheckData({
    required this.settings,
    required this.at,
    required this.lines,
    required this.subtotal,
    required this.discountTotal,
    required this.total,
    required this.vatTotal,
    this.cashTotal,
    this.cashier,
    this.customer,
  });

  final Map<String, String> settings;
  final DateTime at;
  final String? cashier;
  final String? customer;
  final List<PreCheckLine> lines;
  final int subtotal;
  final int discountTotal;
  final int total;
  final int vatTotal;

  /// The total when the whole receipt is paid in cash (setting
  /// `cash_rounding`, D-015); null when it equals [total].
  final int? cashTotal;

  /// Builds the pre-check of [cart] from [quote] (`SaleService.quote` of the
  /// cart) and [cashQuote] (the same with cash rounding). Lines follow the
  /// cart order, which is also the quote order (`'$i'` keys). A line takes the
  /// catalogue name, as checkout does, or the cart's name if the product is
  /// gone.
  static PreCheckData fromQuote({
    required CartState cart,
    required PricingResult quote,
    PricingResult? cashQuote,
    required Map<String, String> productNames,
    required Map<String, String> settings,
    required DateTime at,
    String? cashier,
    String? customer,
  }) {
    final lines = <PreCheckLine>[];
    for (var i = 0; i < cart.lines.length; i++) {
      final c = cart.lines[i];
      final p = quote.byKey('$i');
      final gross = p?.line.gross ?? c.gross;
      final discount = p?.discount ?? c.manualDiscount;
      lines.add(PreCheckLine(
        name: productNames[c.productId] ?? c.name,
        qty: c.qty,
        unitPrice: c.unitPrice,
        gross: gross,
        discount: discount,
        total: p?.total ?? gross - discount,
        imei: c.imei,
      ));
    }
    final cash = cashQuote?.total;
    return PreCheckData(
      settings: settings,
      at: at,
      cashier: cashier,
      customer: customer,
      lines: lines,
      subtotal: quote.subtotal,
      discountTotal: quote.discountTotal,
      total: quote.total,
      vatTotal: quote.vatTotal,
      cashTotal: cash != null && cash != quote.total ? cash : null,
    );
  }

  /// Loads what [fromQuote] needs and prices [cart] the way the payment
  /// does: the plain quote and the cash-rounded one (`PosActions._pay`).
  /// Throws [BusinessException] when a line's product is gone or deleted, as
  /// checkout does (`SalePoster.load`): the slip never shows a total the
  /// sale cannot be made at.
  static Future<PreCheckData> load(
    AppDatabase db,
    SaleService svc,
    CartState cart, {
    required String cashierId,
    String? cashierName,
    DateTime? now,
  }) async {
    final ids = cart.lines.map((l) => l.productId).toSet();
    final products = await (db.select(db.products)..where((p) => p.id.isIn(ids))).get();
    final live = {for (final p in products) if (p.deletedAt == null) p.id};
    if (!ids.every(live.contains)) throw BusinessException(L.current.errProductNotFoundOrDeleted);
    final quote = await svc.quote(cart.toRequest(cashierId: cashierId));
    final cashQuote = await svc.quote(cart.toRequest(
        cashierId: cashierId, applyCashRounding: true, payments: [PaymentInput('cash', quote.total)]));
    final settings = {for (final s in await db.select(db.settings).get()) s.key: s.value};
    var customer = cart.customerName;
    if (cart.customerId != null) {
      final row =
          await (db.select(db.customers)..where((c) => c.id.equals(cart.customerId!))).getSingleOrNull();
      customer = row?.name ?? customer;
    }
    return fromQuote(
      cart: cart,
      quote: quote,
      cashQuote: cashQuote,
      productNames: {for (final p in products) p.id: p.name},
      settings: settings,
      at: now ?? DateTime.now(),
      cashier: cashierName,
      customer: customer,
    );
  }

  /// Plain-text pre-check, [width] characters, in the receipt language
  /// (setting `receipt_locale`), laid out like the sale receipt
  /// (`ReceiptData.toText`) without a number, payments or change.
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
    b.writeln(center(l.corePreCheckTitle));
    b.writeln(center(formatDateTime(at)));
    if (cashier != null) b.writeln(l.corePrintCashier(cashier!));
    if (customer != null) b.writeln(l.corePrintCustomer(customer!));
    b.writeln(line);
    for (final i in lines) {
      b.writeln(i.name);
      b.writeln(lr('  ${Qty.format(i.qty)} x ${Money.format(i.unitPrice, withSymbol: false)}',
          Money.format(i.gross, withSymbol: false)));
      if (i.discount > 0) b.writeln(lr('  ${l.commonDiscount}', '-${Money.format(i.discount, withSymbol: false)}'));
      if (i.imei case final imei?) b.writeln('  ${l.corePrintImei(imei)}');
    }
    b.writeln(line);
    if (discountTotal > 0) {
      b.writeln(lr(l.commonAmount, Money.format(subtotal)));
      b.writeln(lr(l.commonDiscount, '-${Money.format(discountTotal)}'));
    }
    b.writeln(lr(l.corePrintTotal, Money.format(total)));
    if (vatTotal > 0) b.writeln(lr(l.corePrintVatIncluded, Money.format(vatTotal)));
    if (cashTotal case final cash?) b.writeln(lr(l.corePrintCashTotal, Money.format(cash)));
    b.writeln(line);
    for (final row in _wrap(l.corePreCheckNote, width)) {
      b.writeln(center(row));
    }
    return L.printable(b.toString());
  }
}

/// Splits [text] into rows of at most [width] characters at spaces.
List<String> _wrap(String text, int width) {
  final rows = <String>[];
  var row = '';
  for (final word in text.split(' ')) {
    if (row.isEmpty) {
      row = word;
    } else if (row.length + 1 + word.length <= width) {
      row = '$row $word';
    } else {
      rows.add(row);
      row = word;
    }
  }
  if (row.isNotEmpty) rows.add(row);
  return [
    for (final r in rows)
      for (var i = 0; i < r.length; i += width) r.substring(i, i + width > r.length ? r.length : i + width),
  ];
}

/// The pre-check as an 80 mm (or 58 mm) roll PDF, like `buildReceiptPdf`.
Future<Uint8List> buildPreCheckPdf(PreCheckData d, {double widthMm = 80}) async {
  final font = await PdfFonts.mono();
  final doc = pw.Document();
  final chars = widthMm >= 80 ? 42 : 32;
  final text = d.toText(width: chars);
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat(widthMm * PdfPageFormat.mm, double.infinity, marginAll: 3 * PdfPageFormat.mm),
    build: (_) => pw.Text(text, style: pw.TextStyle(font: font, fontSize: widthMm >= 80 ? 8 : 7)),
  ));
  return doc.save();
}

/// Prints [d] (the system print dialog / default printer) or, with [share],
/// opens the share sheet with the PDF (a phone without a printer). False only
/// when a print dialog reports a cancel (Windows, Android print); the share
/// sheet and the web print answer true once they open.
typedef PreCheckOutput = Future<bool> Function(PreCheckData d, {bool share});

/// The real [PreCheckOutput]: the same roll and width as the sale receipt
/// (setting `receipt_width_mm`).
Future<bool> outputPreCheck(PreCheckData d, {bool share = false}) async {
  final width = double.tryParse(d.settings['receipt_width_mm'] ?? '') ?? 80;
  if (share) {
    final stamp = d.at.toIso8601String().substring(0, 19).replaceAll(RegExp('[^0-9]'), '');
    return Printing.sharePdf(bytes: await buildPreCheckPdf(d, widthMm: width), filename: 'prechek_$stamp.pdf');
  }
  return Printing.layoutPdf(
    name: L.forReceipt(d.settings).corePrintJobPreCheck,
    format: PdfPageFormat(width * PdfPageFormat.mm, double.infinity),
    onLayout: (_) => buildPreCheckPdf(d, widthMm: width),
  );
}
