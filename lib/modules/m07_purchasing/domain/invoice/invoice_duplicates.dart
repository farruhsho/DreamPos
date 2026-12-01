// Duplicate protection of supplier invoices (plan_final §5 D1–D3, G3).
// Reads only; pure Dart + drift.
import 'package:drift/drift.dart';

import '../../../../core/db/database.dart';
import '../receipt_service.dart' show ReceiptStatus;
import 'invoice_numbers.dart';
import 'receipt_draft.dart';
import 'receipt_draft_service.dart' show draftsFromSettings;

enum DuplicateKind {
  /// D1: a posted receipt has this supplier + invoice № (blocking).
  posted,

  /// D1: the receipt with this № was reversed (information).
  reversed,

  /// D1: same supplier + № but the dates are more than 180 days apart
  /// (numbering restarts yearly): warning only.
  postedLongAgo,

  /// D1: an open draft has this supplier + №.
  draft,

  /// D1b: no №; same supplier, total and date as a receipt or open draft.
  sameAmount,

  /// D2: this exact photo was imported before.
  samePhoto,
}

class InvoiceDuplicate {
  const InvoiceDuplicate(
    this.kind, {
    this.receiptId,
    this.receiptNumber,
    this.receiptDeviceCode,
    this.draftId,
    this.at,
    this.by,
    this.invoiceNo,
  });
  final DuplicateKind kind;
  final String? receiptId;
  final int? receiptNumber;
  final String? receiptDeviceCode;
  final String? draftId;

  /// When the receipt was posted / the draft saved.
  final DateTime? at;

  /// User id of the receipt / draft author.
  final String? by;
  final String? invoiceNo;

  /// Only a posted, non-reversed receipt with the same № blocks posting.
  bool get blocking => kind == DuplicateKind.posted;

  @override
  String toString() => '$kind(${receiptId ?? draftId})';
}

class InvoiceDuplicateChecker {
  InvoiceDuplicateChecker(this.db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final AppDatabase db;
  final DateTime Function() _clock;

  static const farApart = Duration(days: 180);
  static const sameAmountWindow = Duration(days: 7);

  /// D1 (supplier + №) and, without a №, D1b (supplier + total + date).
  /// [excludeDraftId]: the draft being posted/edited itself.
  Future<List<InvoiceDuplicate>> check({
    required String? supplierId,
    required String? invoiceNo,
    DateTime? invoiceDate,
    int? total,
    String? excludeDraftId,
  }) async {
    if (supplierId == null) return const [];
    final norm = normalizeInvoiceNo(invoiceNo);
    final out = <InvoiceDuplicate>[];
    final receipts = await (db.select(db.goodsReceipts)
          ..where((r) => r.supplierId.equals(supplierId) & r.deletedAt.isNull()))
        .get();
    final drafts = (await _drafts()).where((d) => d.id != excludeDraftId && d.supplierId == supplierId);
    final draftReceipts = {
      for (final d in await _drafts())
        if (d.id == excludeDraftId && d.postedReceiptId != null) d.postedReceiptId!,
    };
    if (norm != null) {
      for (final r in receipts) {
        if (draftReceipts.contains(r.id)) continue;
        if (normalizeInvoiceNo(r.supplierInvoice) != norm) continue;
        DuplicateKind kind;
        if (r.status == ReceiptStatus.reversed) {
          kind = DuplicateKind.reversed;
        } else if (invoiceDate != null && r.createdAt.difference(invoiceDate).abs() > farApart) {
          kind = DuplicateKind.postedLongAgo;
        } else {
          kind = DuplicateKind.posted;
        }
        out.add(InvoiceDuplicate(kind,
            receiptId: r.id,
            receiptNumber: r.number,
            receiptDeviceCode: r.deviceCode,
            at: r.createdAt,
            by: r.userId,
            invoiceNo: r.supplierInvoice));
      }
      for (final d in drafts) {
        if (d.status != DraftStatus.open || d.invoiceNoNorm != norm) continue;
        out.add(InvoiceDuplicate(DuplicateKind.draft,
            draftId: d.id, at: d.updatedAt ?? d.createdAt, by: d.createdBy, invoiceNo: d.invoiceNo));
      }
    } else if (total != null && total > 0) {
      final day = invoiceDate ?? _clock();
      for (final r in receipts) {
        if (r.status != ReceiptStatus.posted || r.total != total || draftReceipts.contains(r.id)) continue;
        if (r.createdAt.difference(day).abs() > sameAmountWindow) continue;
        out.add(InvoiceDuplicate(DuplicateKind.sameAmount,
            receiptId: r.id,
            receiptNumber: r.number,
            receiptDeviceCode: r.deviceCode,
            at: r.createdAt,
            by: r.userId,
            invoiceNo: r.supplierInvoice));
      }
      for (final d in drafts) {
        if (d.status != DraftStatus.open || d.total != total) continue;
        final dd = d.invoiceDate ?? d.createdAt;
        if (dd != null && dd.difference(day).abs() > sameAmountWindow) continue;
        out.add(InvoiceDuplicate(DuplicateKind.sameAmount,
            draftId: d.id, at: d.updatedAt ?? d.createdAt, by: d.createdBy, invoiceNo: d.invoiceNo));
      }
    }
    out.sort((a, b) => a.kind.index.compareTo(b.kind.index));
    return out;
  }

  /// D2: drafts (any status) made from a photo with [imageHash].
  Future<List<InvoiceDuplicate>> samePhoto(String imageHash, {String? excludeDraftId}) async => [
        for (final d in await _drafts())
          if (d.imageHash == imageHash && d.id != excludeDraftId)
            InvoiceDuplicate(DuplicateKind.samePhoto,
                draftId: d.id,
                receiptId: d.postedReceiptId,
                at: d.updatedAt ?? d.createdAt,
                by: d.createdBy,
                invoiceNo: d.invoiceNo),
      ];

  /// G3: ids of non-reversed receipts that share supplier + normalized
  /// invoice № with another non-reversed receipt (after a sync brought in
  /// a receipt posted offline elsewhere). For the «Возможный дубль
  /// накладной» badge of the receipts journal.
  Future<Set<String>> duplicateInvoiceReceiptIds() async {
    final rows = await (db.select(db.goodsReceipts)
          ..where((r) =>
              r.deletedAt.isNull() &
              r.supplierId.isNotNull() &
              r.supplierInvoice.isNotNull() &
              r.status.equals(ReceiptStatus.posted)))
        .get();
    return duplicateReceiptIds(rows);
  }

  Future<List<ReceiptDraft>> _drafts() async {
    final rows = await (db.select(db.settings)..where((s) => s.key.like('$receiptDraftKeyPrefix%'))).get();
    return draftsFromSettings({for (final r in rows) r.key: r.value});
  }
}

/// Pure part of [InvoiceDuplicateChecker.duplicateInvoiceReceiptIds].
Set<String> duplicateReceiptIds(Iterable<GoodsReceipt> receipts) {
  final groups = <String, List<String>>{};
  for (final r in receipts) {
    if (r.status != ReceiptStatus.posted || r.supplierId == null) continue;
    final n = normalizeInvoiceNo(r.supplierInvoice);
    if (n == null) continue;
    (groups['${r.supplierId}|$n'] ??= []).add(r.id);
  }
  return {
    for (final g in groups.values)
      if (g.length > 1) ...g,
  };
}

/// D3: merges lines that are the same product (same [key]), unit and
/// price: quantities and sums added. Lines with the same key but another
/// price stay separate and are passed to [onPriceConflict]. Returns the
/// merged list and how many lines were folded into others.
({List<T> lines, int merged}) mergeSameLines<T>(
  List<T> lines, {
  required String? Function(T) key,
  required String Function(T) unitAndPrice,
  required T Function(T into, T other) combine,
  void Function(T)? onPriceConflict,
}) {
  final out = <T>[];
  final at = <String, int>{};
  final seenKeys = <String, String>{};
  var merged = 0;
  for (final l in lines) {
    final k = key(l);
    if (k == null) {
      out.add(l);
      continue;
    }
    final full = '$k|${unitAndPrice(l)}';
    final i = at[full];
    if (i != null) {
      out[i] = combine(out[i], l);
      merged++;
      continue;
    }
    final prev = seenKeys[k];
    if (prev != null && prev != full) {
      onPriceConflict?.call(l);
      for (final e in at.entries) {
        if (e.key.startsWith('$k|')) onPriceConflict?.call(out[e.value]);
      }
    }
    seenKeys[k] = full;
    at[full] = out.length;
    out.add(l);
  }
  return (lines: out, merged: merged);
}
