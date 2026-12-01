// What the invoice parser read from one page (plan.md §4). Pure Dart.

/// How the numbers of a line agree: qty × price = sum ([ok]), they do not
/// ([mismatch]), or not all three were found ([partial]).
enum LineArithmetic { ok, mismatch, partial }

/// Per-line notes for the review screen.
enum LineFlag {
  /// qty × price differs from the printed sum.
  arithmetic,

  /// Low OCR confidence of the line's words.
  lowConfidence,

  /// The name was joined from a continuation line.
  wrapped,

  /// Same product as another line but another price (D3, not merged).
  samePrice,

  /// Several lines of the invoice merged into this one (D3).
  merged,

  /// Unit of the invoice differs from the product's unit.
  unitMismatch,
}

/// One goods line of the invoice.
class ParsedLine {
  ParsedLine({
    required this.rawText,
    required this.name,
    this.code,
    this.barcode,
    this.qty,
    this.unit,
    this.unitRaw,
    this.price,
    this.sum,
    this.vatRate,
    this.vatSum,
    this.sumWithVat,
    this.ocrConf = 1,
    this.arithmetic = LineArithmetic.partial,
    Set<LineFlag>? flags,
  }) : flags = flags ?? <LineFlag>{};

  String rawText;
  String name;

  /// ИКПУ / MXIK (17 digits) or another long code printed in the line.
  String? code;

  /// EAN/UPC/GTIN printed in the line (valid check digit).
  String? barcode;
  double? qty;

  /// App unit (`pcs kg g l m pack`) when known.
  String? unit;

  /// The unit word as printed.
  String? unitRaw;

  /// Price per unit, major currency units as printed.
  double? price;

  /// Line sum without VAT, major units.
  double? sum;
  double? vatRate;
  double? vatSum;
  double? sumWithVat;

  /// Mean OCR word confidence of the line (0..1).
  double ocrConf;
  LineArithmetic arithmetic;
  final Set<LineFlag> flags;

  @override
  String toString() => 'ParsedLine($name | qty=$qty ${unit ?? unitRaw ?? ''} price=$price sum=$sum'
      '${vatSum != null ? ' vat=$vatSum withVat=$sumWithVat' : ''}${code != null ? ' code=$code' : ''}'
      '${barcode != null ? ' ean=$barcode' : ''} $arithmetic)';
}

/// How the table was read.
enum InvoiceLayout {
  /// A header row with column names was found.
  header,

  /// Header found and word positions (hOCR) used to rebuild the rows.
  positional,

  /// No header: lines that look like goods lines.
  text,
}

/// Page-level warnings.
enum InvoiceWarningKind {
  /// Nothing readable (blank, rotated or not a printed invoice): rotate or
  /// photograph again.
  unreadable,

  /// Header found but no goods lines.
  noLines,

  /// Σ line sums differs from the printed total.
  totalMismatch,
}

class InvoiceWarning {
  const InvoiceWarning(this.kind, {this.diff});
  final InvoiceWarningKind kind;

  /// Printed total − Σ lines (major units) for [InvoiceWarningKind.totalMismatch].
  final double? diff;

  @override
  String toString() => '$kind${diff != null ? '($diff)' : ''}';
}

/// The whole invoice.
class ParsedInvoice {
  ParsedInvoice({
    this.supplierName,
    this.supplierInn,
    this.buyerInn,
    this.number,
    this.date,
    this.total,
    this.vatTotal,
    required this.lines,
    required this.warnings,
    required this.layout,
    this.totalIncludesVat = false,
  });

  final String? supplierName;
  final String? supplierInn;
  final String? buyerInn;

  /// Invoice number as printed (without `№`).
  final String? number;
  final DateTime? date;

  /// Printed total (major units).
  final double? total;
  final double? vatTotal;

  /// Whether [total] is the total with VAT (VAT columns found).
  final bool totalIncludesVat;
  final List<ParsedLine> lines;
  final List<InvoiceWarning> warnings;
  final InvoiceLayout layout;

  bool get unreadable => warnings.any((w) => w.kind == InvoiceWarningKind.unreadable);

  /// Σ line sums (sum, else qty × price), major units.
  double get linesTotal {
    var s = 0.0;
    for (final l in lines) {
      s += l.sum ?? ((l.qty ?? 0) * (l.price ?? 0));
    }
    return s;
  }

  @override
  String toString() => 'ParsedInvoice(supplier=$supplierName inn=$supplierInn buyer=$buyerInn no=$number '
      'date=${date?.toIso8601String().substring(0, 10)} total=$total vatIncl=$totalIncludesVat layout=$layout '
      'warnings=$warnings\n  ${lines.join('\n  ')})';
}
