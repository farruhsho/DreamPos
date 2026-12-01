// Draft goods receipts (plan_final §5): a synced setting
// `rcpt_draft.<uuid>` holding JSON `v:1`, so a draft made on the phone
// reaches the till without a schema change. A draft is only a proposal:
// posting runs the normal receipt guard chain as the posting user.
//
// Learned invoice-name aliases (plan_final G4): per-device keys
// `inv_alias.<supplierId|_>.<deviceCode|_>`, merged on read (newest wins).
import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'invoice_numbers.dart' show normalizeInvoiceNo;

/// Settings key prefix of drafts.
const String receiptDraftKeyPrefix = 'rcpt_draft.';

/// Settings key prefix of learned aliases.
const String invoiceAliasKeyPrefix = 'inv_alias.';

/// Limits (Firestore document / commit sizes, G5).
const int draftMaxLines = 300;
const int draftMaxOcrText = 20 * 1024;
const int draftMaxBytes = 200 * 1024;
const int aliasCapPerKey = 500;

String receiptDraftKey(String id) => '$receiptDraftKeyPrefix$id';

String invoiceAliasKey(String? supplierId, String? deviceCode) =>
    '$invoiceAliasKeyPrefix${supplierId ?? '_'}.${deviceCode == null || deviceCode.isEmpty ? '_' : deviceCode}';

/// Namespace of [derivedReceiptId].
const String _receiptNs = '6f1c2a4e-9d3b-5e7a-8c1f-2b4d6e8a0c13';

/// Receipt id a draft gets when it is posted on the device with
/// [deviceCode] (G1): the same on every retry of that device, different on
/// each other device, so two devices posting one draft offline make two
/// visible receipts instead of one row with doubled stock.
String derivedReceiptId(String draftId, String? deviceCode) =>
    const Uuid().v5(_receiptNs, '$draftId:${deviceCode == null || deviceCode.isEmpty ? '_' : deviceCode}');

enum DraftStatus { open, posted, discarded }

enum DraftSource { invoicePhoto, manual, scan }

DraftStatus? _status(Object? v) => switch (v) {
      'open' => DraftStatus.open,
      'posted' => DraftStatus.posted,
      'discarded' => DraftStatus.discarded,
      _ => null,
    };

String _statusName(DraftStatus s) => s.name;

DraftSource _source(Object? v) => switch (v) {
      'invoice_photo' => DraftSource.invoicePhoto,
      'scan' => DraftSource.scan,
      _ => DraftSource.manual,
    };

String _sourceName(DraftSource s) => switch (s) {
      DraftSource.invoicePhoto => 'invoice_photo',
      DraftSource.scan => 'scan',
      DraftSource.manual => 'manual',
    };

/// One line of a draft. Money is in minor units.
class DraftLine {
  const DraftLine({
    this.productId,
    this.rawName,
    this.code,
    required this.qty,
    this.unit,
    required this.unitCost,
    this.newPrice,
    this.conf,
    this.flags = const [],
  });

  /// Null = not matched yet (the user picks a product before posting).
  final String? productId;

  /// Name as printed on the invoice.
  final String? rawName;
  final String? code;
  final double qty;
  final String? unit;
  final int unitCost;

  /// Proposed retail price (kept only when the author may edit prices, G6).
  final int? newPrice;

  /// Match confidence 0..1.
  final double? conf;
  final List<String> flags;

  DraftLine copyWith({String? productId, double? qty, int? unitCost, int? Function()? newPrice}) => DraftLine(
        productId: productId ?? this.productId,
        rawName: rawName,
        code: code,
        qty: qty ?? this.qty,
        unit: unit,
        unitCost: unitCost ?? this.unitCost,
        newPrice: newPrice != null ? newPrice() : this.newPrice,
        conf: conf,
        flags: flags,
      );

  Map<String, Object?> toJson() => {
        if (productId != null) 'productId': productId,
        if (rawName != null) 'rawName': rawName,
        if (code != null) 'code': code,
        'qty': qty,
        if (unit != null) 'unit': unit,
        'unitCost': unitCost,
        if (newPrice != null) 'newPrice': newPrice,
        if (conf != null) 'conf': (conf! * 100).round() / 100,
        if (flags.isNotEmpty) 'flags': flags,
      };

  static DraftLine? fromJson(Object? j) {
    if (j is! Map) return null;
    final qty = j['qty'];
    final cost = j['unitCost'];
    if (qty is! num || cost is! num) return null;
    return DraftLine(
      productId: j['productId'] as String?,
      rawName: j['rawName'] as String?,
      code: j['code'] as String?,
      qty: qty.toDouble(),
      unit: j['unit'] as String?,
      unitCost: cost.round(),
      newPrice: (j['newPrice'] as num?)?.round(),
      conf: (j['conf'] as num?)?.toDouble(),
      flags: [for (final f in (j['flags'] as List?) ?? const []) '$f'],
    );
  }
}

/// A draft goods receipt.
class ReceiptDraft {
  const ReceiptDraft({
    required this.id,
    this.rev = 0,
    this.status = DraftStatus.open,
    this.supplierId,
    this.invoiceNo,
    this.invoiceDate,
    this.invoiceTotal,
    this.imageHash,
    this.ocrMode,
    this.ocrText,
    this.source = DraftSource.manual,
    this.createdBy,
    this.createdDevice,
    this.createdAt,
    this.updatedBy,
    this.updatedDevice,
    this.updatedAt,
    this.lines = const [],
    this.pricesBy,
    this.overrideReason,
    this.postedReceiptId,
    this.postedDevice,
    this.postedAt,
    this.note,
  });

  final String id;

  /// Incremented on every save; a save with an older rev is refused (G2).
  final int rev;
  final DraftStatus status;
  final String? supplierId;
  final String? invoiceNo;
  final DateTime? invoiceDate;

  /// Printed total (minor units), for the totals check.
  final int? invoiceTotal;

  /// sha256 of the original photo bytes (D2).
  final String? imageHash;

  /// `hocr` or `text` (fallback).
  final String? ocrMode;

  /// What OCR read (≤ 20 KB), so the till can see it. The photo stays on
  /// the phone.
  final String? ocrText;
  final DraftSource source;
  final String? createdBy;
  final String? createdDevice;
  final DateTime? createdAt;
  final String? updatedBy;
  final String? updatedDevice;
  final DateTime? updatedAt;
  final List<DraftLine> lines;

  /// User who proposed the retail prices of [lines] (G6).
  final String? pricesBy;

  /// Reason given to post despite a duplicate invoice (D1).
  final String? overrideReason;
  final String? postedReceiptId;
  final String? postedDevice;
  final DateTime? postedAt;
  final String? note;

  String? get invoiceNoNorm => normalizeInvoiceNo(invoiceNo);

  ReceiptDraft copyWith({
    int? rev,
    DraftStatus? status,
    String? Function()? supplierId,
    String? Function()? invoiceNo,
    DateTime? Function()? invoiceDate,
    int? Function()? invoiceTotal,
    String? Function()? imageHash,
    String? ocrMode,
    String? Function()? ocrText,
    String? createdBy,
    String? createdDevice,
    DateTime? createdAt,
    String? updatedBy,
    String? Function()? updatedDevice,
    DateTime? updatedAt,
    List<DraftLine>? lines,
    String? Function()? pricesBy,
    String? Function()? overrideReason,
    String? postedReceiptId,
    String? Function()? postedDevice,
    DateTime? postedAt,
    String? Function()? note,
  }) =>
      ReceiptDraft(
        id: id,
        rev: rev ?? this.rev,
        status: status ?? this.status,
        supplierId: supplierId != null ? supplierId() : this.supplierId,
        invoiceNo: invoiceNo != null ? invoiceNo() : this.invoiceNo,
        invoiceDate: invoiceDate != null ? invoiceDate() : this.invoiceDate,
        invoiceTotal: invoiceTotal != null ? invoiceTotal() : this.invoiceTotal,
        imageHash: imageHash != null ? imageHash() : this.imageHash,
        ocrMode: ocrMode ?? this.ocrMode,
        ocrText: ocrText != null ? ocrText() : this.ocrText,
        source: source,
        createdBy: createdBy ?? this.createdBy,
        createdDevice: createdDevice ?? this.createdDevice,
        createdAt: createdAt ?? this.createdAt,
        updatedBy: updatedBy ?? this.updatedBy,
        updatedDevice: updatedDevice != null ? updatedDevice() : this.updatedDevice,
        updatedAt: updatedAt ?? this.updatedAt,
        lines: lines ?? this.lines,
        pricesBy: pricesBy != null ? pricesBy() : this.pricesBy,
        overrideReason: overrideReason != null ? overrideReason() : this.overrideReason,
        postedReceiptId: postedReceiptId ?? this.postedReceiptId,
        postedDevice: postedDevice != null ? postedDevice() : this.postedDevice,
        postedAt: postedAt ?? this.postedAt,
        note: note != null ? note() : this.note,
      );

  /// Σ qty × unitCost (minor units).
  int get total => lines.fold(0, (s, l) => s + (l.qty * l.unitCost).round());

  Map<String, Object?> toJson() => {
        'id': id,
        'v': 1,
        'rev': rev,
        'status': _statusName(status),
        if (supplierId != null) 'supplierId': supplierId,
        if (invoiceNo != null) 'invoiceNo': invoiceNo,
        if (invoiceNoNorm != null) 'invoiceNoNorm': invoiceNoNorm,
        if (invoiceDate != null) 'invoiceDate': _day(invoiceDate!),
        if (invoiceTotal != null) 'invoiceTotal': invoiceTotal,
        if (imageHash != null) 'imageHash': imageHash,
        if (ocrMode != null) 'ocrMode': ocrMode,
        if (ocrText != null) 'ocrText': ocrText,
        'source': _sourceName(source),
        if (createdBy != null) 'createdBy': createdBy,
        if (createdDevice != null) 'createdDevice': createdDevice,
        if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
        if (updatedBy != null) 'updatedBy': updatedBy,
        if (updatedDevice != null) 'updatedDevice': updatedDevice,
        if (updatedAt != null) 'updatedAt': updatedAt!.toUtc().toIso8601String(),
        'lines': [for (final l in lines) l.toJson()],
        if (pricesBy != null) 'pricesBy': pricesBy,
        if (overrideReason != null) 'overrideReason': overrideReason,
        if (postedReceiptId != null) 'postedReceiptId': postedReceiptId,
        if (postedDevice != null) 'postedDevice': postedDevice,
        if (postedAt != null) 'postedAt': postedAt!.toUtc().toIso8601String(),
        if (note != null) 'note': note,
      };

  String encode() => jsonEncode(toJson());

  /// Defensive decode: null for malformed JSON or an unknown version
  /// (the caller skips and logs it, G5).
  static ReceiptDraft? decode(String raw) {
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['v'] != 1 || j['id'] is! String) return null;
      final status = _status(j['status']);
      if (status == null) return null;
      final lines = <DraftLine>[];
      for (final l in (j['lines'] as List?) ?? const []) {
        final d = DraftLine.fromJson(l);
        if (d != null) lines.add(d);
      }
      return ReceiptDraft(
        id: j['id'] as String,
        rev: (j['rev'] as num?)?.toInt() ?? 0,
        status: status,
        supplierId: j['supplierId'] as String?,
        invoiceNo: j['invoiceNo'] as String?,
        invoiceDate: _date(j['invoiceDate']),
        invoiceTotal: (j['invoiceTotal'] as num?)?.round(),
        imageHash: j['imageHash'] as String?,
        ocrMode: j['ocrMode'] as String?,
        ocrText: j['ocrText'] as String?,
        source: _source(j['source']),
        createdBy: j['createdBy'] as String?,
        createdDevice: j['createdDevice'] as String?,
        createdAt: _date(j['createdAt']),
        updatedBy: j['updatedBy'] as String?,
        updatedDevice: j['updatedDevice'] as String?,
        updatedAt: _date(j['updatedAt']),
        lines: lines,
        pricesBy: j['pricesBy'] as String?,
        overrideReason: j['overrideReason'] as String?,
        postedReceiptId: j['postedReceiptId'] as String?,
        postedDevice: j['postedDevice'] as String?,
        postedAt: _date(j['postedAt']),
        note: j['note'] as String?,
      );
    } on Object {
      return null;
    }
  }
}

String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? _date(Object? v) {
  if (v is! String) return null;
  final d = DateTime.tryParse(v);
  if (d == null) return null;
  return v.length <= 10 ? d : d.toLocal();
}

// ------------------------------------------------------------------ aliases

/// One learned alias: invoice name → product, with the time it was set.
class AliasEntry {
  const AliasEntry(this.productId, this.ts);
  final String productId;
  final int ts;
}

/// Decodes one alias key value (`{"v":1,"m":{name:[productId, ts]}}`);
/// empty on malformed input.
Map<String, AliasEntry> decodeAliases(String? raw) {
  if (raw == null) return {};
  try {
    final j = jsonDecode(raw);
    if (j is! Map || j['v'] != 1 || j['m'] is! Map) return {};
    final out = <String, AliasEntry>{};
    (j['m'] as Map).forEach((k, v) {
      if (k is String && v is List && v.length == 2 && v[0] is String && v[1] is num) {
        out[k] = AliasEntry(v[0] as String, (v[1] as num).toInt());
      }
    });
    return out;
  } on Object {
    return {};
  }
}

/// Encodes [m], keeping the newest [aliasCapPerKey] entries.
String encodeAliases(Map<String, AliasEntry> m) {
  final entries = m.entries.toList()..sort((a, b) => b.value.ts.compareTo(a.value.ts));
  final kept = entries.take(aliasCapPerKey);
  return jsonEncode({
    'v': 1,
    'm': {for (final e in kept) e.key: [e.value.productId, e.value.ts]},
  });
}

/// Merges the alias keys of all devices: per name the newest entry wins.
Map<String, String> mergeAliases(Iterable<String?> raws) {
  final best = <String, AliasEntry>{};
  for (final r in raws) {
    decodeAliases(r).forEach((k, v) {
      final cur = best[k];
      if (cur == null || v.ts > cur.ts) best[k] = v;
    });
  }
  return {for (final e in best.entries) e.key: e.value.productId};
}
