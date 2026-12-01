// Invoice photo import (plan_final §4–§5): parse → match → merge (D3) →
// review model → draft. No widgets; the review UI (features/stock) edits
// the [InvoiceReview] this builds and saves it through
// [ReceiptDraftService].
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/money.dart';
import '../../../core/ocr/ocr_page.dart';
import '../../../core/providers.dart';
import '../domain/invoice/invoice_duplicates.dart';
import '../domain/invoice/invoice_model.dart';
import '../domain/invoice/invoice_numbers.dart';
import '../domain/invoice/invoice_parser.dart';
import '../domain/invoice/product_matcher.dart';
import '../domain/invoice/receipt_draft.dart';
import '../domain/invoice/receipt_draft_service.dart';

final receiptDraftServiceProvider = Provider((ref) => ReceiptDraftService(ref.watch(databaseProvider)));

final invoiceDuplicateCheckerProvider = Provider((ref) => InvoiceDuplicateChecker(ref.watch(databaseProvider)));

final invoiceImportServiceProvider = Provider((ref) => InvoiceImportService(
      ref.watch(databaseProvider),
      ref.watch(receiptDraftServiceProvider),
    ));

/// Every readable draft (synced settings), newest first.
final receiptDraftsProvider = Provider<List<ReceiptDraft>>(
    (ref) => draftsFromSettings(ref.watch(settingsProvider).value ?? const <String, String>{}));

/// Open drafts (the «Черновики (N)» list).
final openReceiptDraftsProvider = Provider<List<ReceiptDraft>>(
    (ref) => [for (final d in ref.watch(receiptDraftsProvider)) if (d.status == DraftStatus.open) d]);

/// Receipts that share supplier + invoice № with another posted receipt
/// (G3 journal badge).
final duplicateInvoiceReceiptIdsProvider = StreamProvider<Set<String>>((ref) {
  final db = ref.watch(databaseProvider);
  return db.select(db.goodsReceipts).watch().map(duplicateReceiptIds);
});

/// Draft keys still waiting in the sync outbox («не отправлено», G21).
final unsentDraftKeysProvider = StreamProvider<Set<String>>((ref) {
  final db = ref.watch(databaseProvider);
  return db
      .customSelect(
        "SELECT DISTINCT entity_id AS k FROM sync_outbox "
        "WHERE entity = 'settings' AND synced_at IS NULL AND entity_id LIKE ?",
        variables: [Variable.withString('$receiptDraftKeyPrefix%')],
        readsFrom: {db.syncOutbox},
      )
      .watch()
      .map((rows) => {for (final r in rows) r.read<String>('k')});
});

/// One line under review. Money in minor units.
class ReviewLine {
  ReviewLine({
    required this.rawName,
    this.code,
    this.barcode,
    this.productId,
    this.productName,
    this.productUnit,
    this.score = 0,
    this.kind,
    this.candidates = const [],
    required this.qty,
    required this.unitCost,
    this.newPrice,
    this.unit,
    this.unitRaw,
    this.printedSum,
    this.arithmetic = LineArithmetic.partial,
    Set<LineFlag>? flags,
    this.ocrConf = 1,
    this.confirmed = false,
  }) : flags = flags ?? <LineFlag>{};

  final String rawName;
  final String? code;
  final String? barcode;
  String? productId;
  String? productName;
  String? productUnit;
  double score;
  MatchKind? kind;
  List<ProductMatch> candidates;
  double qty;
  int unitCost;
  int? newPrice;

  /// App unit printed on the invoice (null = unknown).
  final String? unit;
  final String? unitRaw;

  /// Printed line sum (minor units), for the qty × price check.
  final int? printedSum;
  LineArithmetic arithmetic;
  final Set<LineFlag> flags;
  final double ocrConf;

  /// The product is trusted (picked by the user, or confirmed on an
  /// earlier save of the draft).
  bool confirmed;

  /// The user picked or confirmed the product in this review (not just a
  /// reopened draft): only such names are learned as supplier aliases.
  bool byUser = false;

  /// Lines merged into this one (D3), for «Отменить объединение».
  List<ReviewLine> mergedFrom = const [];

  MatchBand get band => productId == null ? MatchBand.unmatched : (confirmed ? MatchBand.auto : bandOf(score));

  int get total => (qty * unitCost).round();

  /// qty × price differs from the printed sum (after edits too).
  bool get sumMismatch {
    final s = printedSum;
    if (s == null) return false;
    final d = (total - s).abs();
    return d > (s.abs() / 100).ceil() && d > Money.currency.factor;
  }

  void choose(String id, String name, String unit) {
    productId = id;
    productName = name;
    productUnit = unit;
    confirmed = true;
    byUser = true;
    // A hand pick is not a barcode hit any more, whatever matched before.
    if (kind == MatchKind.code) kind = null;
    score = 1;
    _unitFlag();
  }

  void _unitFlag() {
    final u = unit, pu = productUnit;
    // Pack (уп, блок, коробка, quti) against a piece product is flagged
    // too: a block of 10 received as 1 piece would under-count the stock
    // and inflate the cost 10×; the reviewer converts qty and price by hand.
    if (u != null && pu != null && u != pu) {
      flags.add(LineFlag.unitMismatch);
    } else {
      flags.remove(LineFlag.unitMismatch);
    }
  }

  ReviewLine copy() => ReviewLine(
        rawName: rawName,
        code: code,
        barcode: barcode,
        productId: productId,
        productName: productName,
        productUnit: productUnit,
        score: score,
        kind: kind,
        candidates: candidates,
        qty: qty,
        unitCost: unitCost,
        newPrice: newPrice,
        unit: unit,
        unitRaw: unitRaw,
        printedSum: printedSum,
        arithmetic: arithmetic,
        flags: {...flags},
        ocrConf: ocrConf,
        confirmed: confirmed,
      )..byUser = byUser;

  DraftLine toDraftLine() => DraftLine(
        productId: productId,
        rawName: rawName,
        code: barcode ?? code,
        qty: qty,
        unit: productUnit ?? unit,
        unitCost: unitCost,
        newPrice: newPrice,
        conf: productId == null ? null : (confirmed ? 1 : score),
        flags: [for (final f in flags) f.name],
      );

  static ReviewLine fromDraft(DraftLine d, Product? p) => ReviewLine(
        rawName: d.rawName ?? p?.name ?? '',
        code: d.code,
        productId: p?.id,
        productName: p?.name,
        productUnit: p?.unit,
        score: d.conf ?? (p == null ? 0 : 1),
        confirmed: p != null && (d.conf ?? 1) >= 0.85,
        qty: d.qty,
        unitCost: d.unitCost,
        newPrice: d.newPrice,
        unit: d.unit,
        flags: {
          for (final f in d.flags)
            for (final v in LineFlag.values)
              if (v.name == f) v,
        },
      );
}

/// The invoice under review.
class InvoiceReview {
  InvoiceReview({
    this.parsed,
    this.supplierId,
    this.supplierPrinted,
    this.invoiceNo,
    this.date,
    this.total,
    required this.lines,
    this.merged = 0,
    this.unmerged,
  });

  final ParsedInvoice? parsed;
  String? supplierId;

  /// Supplier name as printed (when no supplier matched).
  final String? supplierPrinted;
  String? invoiceNo;
  DateTime? date;

  /// Printed total (minor units).
  int? total;
  List<ReviewLine> lines;

  /// Lines folded into others by D3; [unmerged] restores them.
  int merged;
  List<ReviewLine>? unmerged;

  int get linesTotal => lines.fold(0, (s, l) => s + l.total);

  /// Printed total vs Σ lines (null = no printed total).
  int? get totalDiff => total == null ? null : total! - linesTotal;
}

/// Builds and saves invoice reviews.
class InvoiceImportService {
  InvoiceImportService(this.db, this.drafts, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final AppDatabase db;
  final ReceiptDraftService drafts;
  final DateTime Function() _clock;

  /// Catalogs above this size are matched in a background isolate.
  static const isolateAbove = 3000;

  /// Parse [page], match supplier and products, merge duplicate lines.
  /// [supplierId] wins over the supplier found on the page.
  Future<InvoiceReview> analyze(OcrPage page, {String? supplierId}) async {
    final parsed = InvoiceParser(now: _clock()).parse(page);
    final suppliers = await (db.select(db.suppliers)..where((s) => s.deletedAt.isNull())).get();
    final sid = supplierId ?? matchSupplier(parsed, suppliers);
    final catalog = await loadCatalog();
    final aliases = await drafts.aliases(sid);
    final job = MatchJob(catalog, aliases, sid, [
      for (final l in parsed.lines) (l.name, [?l.barcode, ?l.code]),
    ]);
    final matches = catalog.length > isolateAbove ? await compute(runMatchJob, job) : runMatchJob(job);
    final f = Money.currency.factor;
    int? minor(double? v) => v == null ? null : (v * f).round();
    final lines = <ReviewLine>[];
    for (var i = 0; i < parsed.lines.length; i++) {
      final l = parsed.lines[i];
      final m = matches[i];
      final best = m.isEmpty || m.first.band == MatchBand.unmatched ? null : m.first;
      final r = ReviewLine(
        rawName: l.name,
        code: l.code,
        barcode: l.barcode,
        productId: best?.entry.id,
        productName: best?.entry.name,
        productUnit: best?.entry.unit,
        score: best?.score ?? (m.isEmpty ? 0 : m.first.score),
        kind: best?.kind,
        candidates: m,
        qty: l.qty ?? 1,
        unitCost: _unitCost(l, minor),
        unit: l.unit,
        unitRaw: l.unitRaw,
        printedSum: minor(l.sumWithVat ?? l.sum),
        arithmetic: l.arithmetic,
        flags: {...l.flags},
        ocrConf: l.ocrConf,
      );
      r._unitFlag();
      lines.add(r);
    }
    final merged = mergeLines(lines);
    final total = minor(parsed.total);
    return InvoiceReview(
      parsed: parsed,
      supplierId: sid,
      supplierPrinted: parsed.supplierName,
      invoiceNo: parsed.number,
      date: parsed.date,
      total: total,
      lines: merged.lines,
      merged: merged.merged,
      unmerged: merged.merged > 0 ? [for (final l in lines) l.copy()] : null,
    );
  }

  /// Purchase cost per unit: with VAT when the invoice has VAT columns
  /// (the shop pays it; docs/MOBILE.md), else the printed price, else
  /// sum / qty.
  static int _unitCost(ParsedLine l, int? Function(double?) minor) {
    final q = l.qty ?? 0;
    if (l.sumWithVat != null && q > 0) return minor(l.sumWithVat! / q)!;
    if (l.price != null) return minor(l.price)!;
    if (l.sum != null && q > 0) return minor(l.sum! / q)!;
    return 0;
  }

  /// D3 on review lines: same product (or same normalized name when not
  /// matched), unit and price → one line with the quantities added.
  ({List<ReviewLine> lines, int merged}) mergeLines(List<ReviewLine> lines) {
    final work = [for (final l in lines) l.copy()];
    return mergeSameLines<ReviewLine>(
      work,
      key: (l) => l.productId ?? (l.rawName.isEmpty ? null : 'n:${normalizeName(l.rawName)}'),
      unitAndPrice: (l) => '${l.productUnit ?? l.unit}|${l.unitCost}',
      combine: (a, b) {
        final m = a.copy()
          ..qty = a.qty + b.qty
          ..confirmed = a.confirmed || b.confirmed
          ..byUser = a.byUser || b.byUser;
        m.flags
          ..addAll(b.flags)
          ..add(LineFlag.merged);
        m.mergedFrom = [...(a.mergedFrom.isEmpty ? [a] : a.mergedFrom), b];
        return m;
      },
      onPriceConflict: (l) => l.flags.add(LineFlag.samePrice),
    );
  }

  /// Supplier by INN (`suppliers.tax_id`), else by name (≥ 0.8 similar).
  String? matchSupplier(ParsedInvoice inv, List<Supplier> suppliers) {
    final inn = inv.supplierInn;
    if (inn != null) {
      for (final s in suppliers) {
        if ((s.taxId ?? '').replaceAll(RegExp(r'\D'), '') == inn) return s.id;
      }
    }
    final name = inv.supplierName;
    if (name == null) return null;
    final n = normalizeCompanyName(name);
    if (n.isEmpty) return null;
    String? best;
    var bestScore = 0.8;
    for (final s in suppliers) {
      final sn = normalizeCompanyName(s.name);
      final score = sn == n ? 1.0 : nameSimilarity(n, sn);
      if (score >= bestScore) {
        bestScore = score;
        best = s.id;
      }
    }
    return best;
  }

  /// Products for matching, with the suppliers each came from.
  Future<List<CatalogEntry>> loadCatalog() async {
    final products = await (db.select(db.products)..where((p) => p.deletedAt.isNull())).get();
    final rows = await db.customSelect(
      'SELECT DISTINCT i.product_id AS p, r.supplier_id AS s FROM goods_receipt_items i '
      'JOIN goods_receipts r ON r.id = i.receipt_id WHERE r.supplier_id IS NOT NULL AND r.deleted_at IS NULL',
      readsFrom: {db.goodsReceipts, db.goodsReceiptItems},
    ).get();
    final from = <String, Set<String>>{};
    for (final r in rows) {
      (from[r.read<String>('p')] ??= {}).add(r.read<String>('s'));
    }
    return [
      for (final p in products)
        CatalogEntry(
          id: p.id,
          name: p.name,
          sku: p.sku,
          barcode: p.barcode,
          unit: p.unit,
          supplierIds: {...?from[p.id], ?p.supplierId},
        ),
    ];
  }

  /// Aliases to learn from a reviewed invoice: names the user matched by
  /// hand or confirmed in this review (not barcode hits, not unconfirmed
  /// amber guesses, not lines of a reopened draft left as they were) —
  /// a learned alias comes back as a 0.99 (green) match next time.
  Map<String, String> aliasesToLearn(InvoiceReview r) => {
        for (final l in r.lines)
          if (l.productId != null && l.byUser && l.confirmed && l.kind != MatchKind.code)
            normalizeName(l.rawName): l.productId!,
      };

  /// The draft a review becomes. [base] keeps id/rev of an existing draft.
  ReceiptDraft toDraft(
    InvoiceReview r, {
    ReceiptDraft? base,
    String? imageHash,
    String? ocrText,
    String? ocrMode,
    String? overrideReason,
  }) {
    final b = base ?? ReceiptDraft(id: newId(), source: DraftSource.invoicePhoto);
    return b.copyWith(
      supplierId: () => r.supplierId,
      invoiceNo: () => _clean(r.invoiceNo),
      invoiceDate: () => r.date,
      invoiceTotal: () => r.total,
      imageHash: () => imageHash ?? b.imageHash,
      ocrMode: ocrMode,
      ocrText: () => ocrText ?? b.ocrText,
      lines: [for (final l in r.lines) l.toDraftLine()],
      overrideReason: () => overrideReason ?? b.overrideReason,
    );
  }

  /// Rebuilds a review from a saved draft (lines whose product is gone are
  /// unmatched again, G5).
  Future<InvoiceReview> fromDraft(ReceiptDraft d) async {
    final ids = {for (final l in d.lines) ?l.productId};
    final products = {
      for (final p in await (db.select(db.products)..where((p) => p.id.isIn(ids) & p.deletedAt.isNull())).get()) p.id: p,
    };
    return InvoiceReview(
      supplierId: d.supplierId,
      invoiceNo: d.invoiceNo,
      date: d.invoiceDate,
      total: d.invoiceTotal,
      lines: [for (final l in d.lines) ReviewLine.fromDraft(l, products[l.productId])],
    );
  }
}

String? _clean(String? s) => s == null || s.trim().isEmpty ? null : s.trim();

/// Input of [runMatchJob] (sendable to an isolate).
class MatchJob {
  const MatchJob(this.catalog, this.aliases, this.supplierId, this.lines);
  final List<CatalogEntry> catalog;
  final Map<String, String> aliases;
  final String? supplierId;

  /// (name, codes) per invoice line.
  final List<(String, List<String>)> lines;
}

/// Top candidates per line.
List<List<ProductMatch>> runMatchJob(MatchJob job) {
  final m = ProductMatcher(job.catalog, aliases: job.aliases, supplierId: job.supplierId);
  return [for (final (name, codes) in job.lines) m.match(name, codes: codes)];
}

/// The invoice number as compared for duplicates (re-exported for the UI).
String? invoiceNoKey(String? raw) => normalizeInvoiceNo(raw);
