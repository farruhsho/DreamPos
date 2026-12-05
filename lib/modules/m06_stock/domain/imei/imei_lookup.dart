// «Узнать по IMEI» (owner: «я сканирую IMEI и могу узнать: мы продали?
// когда, где, инфо детально»): find a phone by IMEI 1, IMEI 2, a corrected
// former number or the last digits, and its card — status, received (date,
// supplier, cost, receipt №, who), sold (date, receipt №, cashier, customer,
// price, register), voids, returns, write-offs, warranty claims, the whole
// timeline. Reads only (M06; the documents are joined by id).
//
// Honesty (mixed fleet): a register still on 1.1.8 sells phones without
// IMEI events, so «in stock» here can be stale. [ImeiCard.certain] is false
// when the product has more tracked phones in stock than its stock
// ([ImeiAvailability.uncertain]); implicit facts (a sale voided / returned
// on such a register) are marked [ImeiTimelineEntry.implicit].
import 'package:drift/drift.dart';

import '../../../../core/db/database.dart';
import '../../../../core/db/imei_state.dart';
import '../../../../core/doc_number.dart';
import 'imei_ledger.dart';
import 'imei_number.dart';

/// A unit found by a number.
class ImeiHit {
  const ImeiHit(this.unit, this.productName, this.matched);
  final ImeiUnit unit;
  final String productName;

  /// What matched: `imei1`, `imei2`, `prev` (a corrected former number) or
  /// `suffix` (the last digits).
  final String matched;
}

/// Tracked phones of a product against its stock.
class ImeiAvailability {
  const ImeiAvailability(
      {required this.productId, required this.stock, required this.trackedInStock, required this.trackStock});
  final String productId;

  /// `products.stock_qty`.
  final double stock;

  /// Units of the product with status `in_stock`.
  final int trackedInStock;

  /// The product's stock is counted (`products.track_stock`).
  final bool trackStock;

  /// Phones in stock without a recorded IMEI (never negative).
  double get untracked => trackStock && stock > trackedInStock ? stock - trackedInStock : 0;

  /// More tracked phones «in stock» than the stock: some left on a
  /// register that records no IMEIs (1.1.8), so «in stock» is not certain.
  bool get uncertain => trackStock && trackedInStock > stock + 1e-9;
}

/// One entry of a phone's history, with its document.
class ImeiTimelineEntry {
  const ImeiTimelineEntry({
    required this.fact,
    required this.at,
    this.docNo,
    this.userId,
    this.userName,
    this.counterpartyId,
    this.counterpartyName,
    this.counterpartyPhone,
    this.amount,
    this.registerName,
    this.deviceCode,
    this.reason,
    this.restock,
    this.refundMethod,
    this.warrantyUntil,
  });

  final ImeiFact fact;
  final DateTime at;
  String get kind => fact.kind;
  int get qty => fact.qty;
  String get docType => fact.docType;
  String get docId => fact.docId;

  /// Read from a document written without an IMEI event (old register).
  bool get implicit => fact.implicit;

  /// `docNo(number, device_code)` of the receipt / sale / return.
  final String? docNo;

  /// Who: the receipt's author, the cashier, the return's author, the user
  /// of the event.
  final String? userId;
  final String? userName;

  /// Supplier (receipt) or customer (sale).
  final String? counterpartyId;
  final String? counterpartyName;
  final String? counterpartyPhone;

  /// Minor units: the receipt line's unit cost, the sale line's total (the
  /// price paid), the refund of the return line.
  final int? amount;

  /// The register (`registers.name`) of a sale; [deviceCode] = its code.
  final String? registerName;
  final String? deviceCode;

  /// Void / return / reversal / write-off reason.
  final String? reason;

  /// Returns: back into stock or not.
  final bool? restock;
  final String? refundMethod;

  /// Sales: the warranty of the line.
  final DateTime? warrantyUntil;
}

/// A warranty claim of the phone: by its serial number (IMEI typed in the
/// claim) or by its sale line (no unit link on 1.x).
class ImeiWarrantyEntry {
  const ImeiWarrantyEntry({
    required this.claimId,
    required this.docNo,
    required this.at,
    required this.status,
    required this.problem,
    this.resolution,
    required this.bySerial,
  });
  final String claimId;
  final String docNo;
  final DateTime at;
  final String status;
  final String problem;
  final String? resolution;

  /// True when the claim names the IMEI; false: linked by the sale line.
  final bool bySerial;
}

/// Everything known about one phone.
class ImeiCard {
  const ImeiCard({
    required this.unit,
    required this.productName,
    required this.availability,
    required this.timeline,
    required this.warranty,
    required this.sameNumberElsewhere,
    this.received,
    this.sold,
  });
  final ImeiUnit unit;
  final String productName;
  final ImeiAvailability availability;

  /// Oldest first.
  final List<ImeiTimelineEntry> timeline;
  final List<ImeiWarrantyEntry> warranty;

  /// Units of OTHER products with the same IMEI 1 / IMEI 2 (a warning).
  final List<ImeiHit> sameNumberElsewhere;

  /// The latest receipt (or «Добавить IMEI» registration) that stands: a
  /// reversed receipt only when nothing else is left.
  final ImeiTimelineEntry? received;

  /// The sale that sold it, while it is sold (never a voided or returned
  /// sale).
  final ImeiTimelineEntry? sold;

  String get status => unit.status;

  /// False when «in stock» may be stale (see [ImeiAvailability.uncertain]).
  bool get certain => !(unit.status == ImeiStatus.inStock && availability.uncertain);
}

class ImeiLookup {
  ImeiLookup(this.db);
  final AppDatabase db;

  /// Units whose IMEI 1, IMEI 2 or corrected former number is [query]
  /// (15 digits; 14 digits = an IMEI without its check digit, 16 = an
  /// IMEISV: [ImeiNumber.lookupImeiOf]), or — for 4..14 digits — whose
  /// IMEI 1 / IMEI 2 ends with them. Live units only, at most [limit].
  Future<List<ImeiHit>> find(String query, {int limit = 50}) async {
    final raw = ImeiNumber.strip(query);
    final s = raw.length == ImeiNumber.length ? raw : (ImeiNumber.lookupImeiOf(raw) ?? raw);
    if (s.length == ImeiNumber.length) {
      final rows = await db.customSelect(
          'SELECT u.id, p.name AS product_name, '
          "CASE WHEN u.serial_key = ?1 THEN 'imei1' WHEN u.serial_key_2 = ?1 THEN 'imei2' ELSE 'prev' END AS matched "
          'FROM imei_units u JOIN products p ON p.id = u.product_id WHERE u.deleted_at IS NULL '
          'AND (u.serial_key = ?1 OR u.serial_key_2 = ?1 OR u.serial_key_prev = ?1) '
          'ORDER BY u.created_at, u.id LIMIT ?2',
          variables: [Variable.withString(s), Variable.withInt(limit)]).get();
      // 14 digits found nothing as an IMEI: they may still be the last 14
      if (rows.isNotEmpty || raw.length != 14) return _hits(rows);
    }
    final suffix = ImeiNumber.suffixQuery(raw);
    if (suffix == null) return const [];
    final rows = await db.customSelect(
        "SELECT u.id, p.name AS product_name, 'suffix' AS matched "
        'FROM imei_units u JOIN products p ON p.id = u.product_id WHERE u.deleted_at IS NULL '
        'AND (substr(u.serial_key, -?1) = ?2 OR substr(u.serial_key_2, -?1) = ?2) '
        'ORDER BY u.updated_at DESC, u.id LIMIT ?3',
        variables: [Variable.withInt(suffix.length), Variable.withString(suffix), Variable.withInt(limit)]).get();
    return _hits(rows);
  }

  Future<List<ImeiHit>> _hits(List<QueryRow> rows) async => [
        for (final r in rows)
          ImeiHit((await ImeiLedger(db).unitById(r.read<String>('id')))!, r.read<String>('product_name'),
              r.read<String>('matched')),
      ];

  /// True when [productId] has IMEI units (IMEI-tracked: the till requires
  /// the IMEI in a phone shop).
  Future<bool> isTracked(String productId) async =>
      (await ImeiLedger(db).trackedProducts([productId])).contains(productId);

  /// Tracked phones of [productId] against its stock.
  Future<ImeiAvailability> availability(String productId) async {
    final p = await (db.select(db.products)..where((t) => t.id.equals(productId))).getSingleOrNull();
    return ImeiAvailability(
      productId: productId,
      stock: p?.stockQty ?? 0,
      trackedInStock: await ImeiLedger(db).inStockCount(productId),
      trackStock: p?.trackStock ?? true,
    );
  }

  /// Live units of [productId] (with [status] only, when given), newest
  /// first.
  Future<List<ImeiUnit>> unitsOfProduct(String productId, {String? status}) => (db.select(db.imeiUnits)
        ..where((u) =>
            u.productId.equals(productId) & u.deletedAt.isNull() & (status == null ? const Constant(true) : u.status.equals(status)))
        ..orderBy([(u) => OrderingTerm.desc(u.createdAt), (u) => OrderingTerm.asc(u.id)]))
      .get();

  /// The phone sold on each IMEI line of sale [saleId] (sale line id →
  /// unit): the receipt, the sale detail and the return show the IMEI
  /// under the line.
  Future<Map<String, ImeiUnit>> unitsOfSale(String saleId) async {
    final rows = await db.customSelect(
        "SELECT e.doc_line_id, e.serial_unit_id FROM imei_events e WHERE e.doc_type = 'sales' AND e.doc_id = ? "
        "AND e.kind = 'sale' AND e.deleted_at IS NULL ORDER BY e.sort_order, e.id",
        variables: [Variable.withString(saleId)]).get();
    final out = <String, ImeiUnit>{};
    for (final r in rows) {
      final u = await ImeiLedger(db).unitById(r.read<String>('serial_unit_id'));
      if (u != null) out[r.read<String>('doc_line_id')] = u;
    }
    return out;
  }

  /// The phones received on each line of goods receipt [receiptId]
  /// (receipt line id → units in scan order): the document lists them.
  Future<Map<String, List<ImeiUnit>>> unitsOfReceipt(String receiptId) async {
    final rows = await db.customSelect(
        "SELECT e.doc_line_id, e.serial_unit_id FROM imei_events e WHERE e.doc_type = 'goods_receipts' AND e.doc_id = ? "
        "AND e.kind = 'receipt' AND e.deleted_at IS NULL ORDER BY e.doc_line_id, e.sort_order, e.id",
        variables: [Variable.withString(receiptId)]).get();
    final out = <String, List<ImeiUnit>>{};
    for (final r in rows) {
      final u = await ImeiLedger(db).unitById(r.read<String>('serial_unit_id'));
      if (u != null) out.putIfAbsent(r.read<String>('doc_line_id'), () => []).add(u);
    }
    return out;
  }

  /// The card of unit [unitId]; null when it is not here.
  Future<ImeiCard?> card(String unitId) async {
    final unit = await ImeiLedger(db).unitById(unitId);
    if (unit == null) return null;
    final product = await (db.select(db.products)..where((t) => t.id.equals(unit.productId))).getSingleOrNull();
    final facts = sortImeiFacts((await loadImeiFacts(db, {unitId}))[unitId] ?? const []);
    final timeline = <ImeiTimelineEntry>[for (final f in facts) await _entry(f)];
    final derived = deriveImeiState(facts);
    // Where it came from: the latest receipt / registration that stands (a
    // reversed receipt or a registration another arrival replaced is only
    // shown when nothing else is left, e.g. a reversed phone).
    bool arrival(ImeiTimelineEntry e) =>
        e.qty > 0 && (e.kind == ImeiEventKind.receipt || e.docType == ImeiDocType.legacyManual);
    final received = timeline.reversed.where((e) => arrival(e) && !derived.inactive.contains(e.fact.id)).firstOrNull ??
        timeline.reversed.where(arrival).firstOrNull;
    // The sale that stands (never a voided or returned one, whatever the
    // clocks say): the one the status was derived from.
    final sold = derived.status != ImeiStatus.sold || derived.soldSaleItemId == null
        ? null
        : timeline.reversed
            .where((e) =>
                e.kind == ImeiEventKind.sale && e.docId == derived.soldSaleId && e.fact.docLineId == derived.soldSaleItemId)
            .firstOrNull;
    final saleLines = {
      for (final f in facts)
        if (f.kind == ImeiEventKind.sale && f.docType == ImeiDocType.sales) f.docLineId,
      ?derived.soldSaleItemId,
    };
    final others = <ImeiHit>[];
    for (final k in {unit.serialKey, ?unit.serialKey2}) {
      for (final u in await ImeiLedger(db).unitsByKey(k)) {
        if (u.productId == unit.productId || others.any((h) => h.unit.id == u.id)) continue;
        final name = (await (db.select(db.products)..where((t) => t.id.equals(u.productId))).getSingleOrNull())?.name;
        others.add(ImeiHit(u, name ?? u.productId, u.serialKey == k ? 'imei1' : 'imei2'));
      }
    }
    return ImeiCard(
      unit: unit,
      productName: product?.name ?? unit.productId,
      availability: await availability(unit.productId),
      timeline: timeline,
      warranty: await _warranty(unit, saleLines),
      sameNumberElsewhere: others,
      received: received,
      sold: sold,
    );
  }

  Future<QueryRow?> _one(String sql, List<Object?> args) =>
      db.customSelect(sql, variables: [for (final a in args) Variable(a)]).getSingleOrNull();

  final _userNames = <String, String?>{};

  Future<String?> _userName(String? id) async {
    if (id == null) return null;
    if (_userNames.containsKey(id)) return _userNames[id];
    final r = await _one('SELECT name FROM users WHERE id = ?', [id]);
    return _userNames[id] = r?.readNullable<String>('name');
  }

  static DateTime _at(int seconds) => DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  static DateTime? _atOrNull(int? seconds) => seconds == null ? null : _at(seconds);

  /// The entry of fact [f] with its document.
  Future<ImeiTimelineEntry> _entry(ImeiFact f) async {
    final at = _at(f.effectAt);
    switch ((f.kind, f.docType)) {
      case (ImeiEventKind.receipt || ImeiEventKind.receiptReversal, ImeiDocType.goodsReceipts):
        final r = await _one(
            'SELECT g.number, g.device_code, g.user_id, g.supplier_id, s.name AS supplier, g.reversed_by, '
            'g.reverse_reason, (SELECT i.unit_cost FROM goods_receipt_items i WHERE i.id = ?) AS unit_cost '
            'FROM goods_receipts g LEFT JOIN suppliers s ON s.id = g.supplier_id WHERE g.id = ?',
            [f.docLineId, f.docId]);
        final reversal = f.kind == ImeiEventKind.receiptReversal;
        final user = reversal ? (r?.readNullable<String>('reversed_by') ?? f.userId) : (r?.readNullable<String>('user_id') ?? f.userId);
        return ImeiTimelineEntry(
          fact: f,
          at: at,
          docNo: r == null ? null : docNo(r.read<int>('number'), r.readNullable<String>('device_code')),
          userId: user,
          userName: await _userName(user),
          counterpartyId: r?.readNullable<String>('supplier_id'),
          counterpartyName: r?.readNullable<String>('supplier'),
          amount: r?.readNullable<int>('unit_cost'),
          deviceCode: r?.readNullable<String>('device_code'),
          reason: reversal ? r?.readNullable<String>('reverse_reason') : null,
        );
      case (ImeiEventKind.sale || ImeiEventKind.saleVoid, ImeiDocType.sales):
        final r = await _one(
            'SELECT sa.number, sa.device_code, sa.cashier_id, sa.customer_id, c.name AS customer, c.phone, '
            'sa.register_id, g.name AS register, sa.void_reason, si.total AS line_total, si.warranty_until '
            'FROM sales sa LEFT JOIN customers c ON c.id = sa.customer_id LEFT JOIN registers g ON g.id = sa.register_id '
            'LEFT JOIN sale_items si ON si.id = ? WHERE sa.id = ?',
            [f.docLineId, f.docId]);
        final isVoid = f.kind == ImeiEventKind.saleVoid;
        final user = isVoid ? (f.userId ?? r?.readNullable<String>('cashier_id')) : (r?.readNullable<String>('cashier_id') ?? f.userId);
        return ImeiTimelineEntry(
          fact: f,
          at: at,
          docNo: r == null ? null : docNo(r.read<int>('number'), r.readNullable<String>('device_code')),
          userId: user,
          userName: await _userName(user),
          counterpartyId: r?.readNullable<String>('customer_id'),
          counterpartyName: r?.readNullable<String>('customer'),
          counterpartyPhone: r?.readNullable<String>('phone'),
          amount: r?.readNullable<int>('line_total'),
          registerName: r?.readNullable<String>('register'),
          deviceCode: r?.readNullable<String>('device_code'),
          reason: isVoid ? r?.readNullable<String>('void_reason') : null,
          warrantyUntil: _atOrNull(r?.readNullable<int>('warranty_until')),
        );
      case (_, ImeiDocType.returns):
        final r = await _one(
            'SELECT rt.number, rt.device_code, rt.user_id, rt.reason, rt.restock, rt.refund_method, '
            'sa.customer_id, c.name AS customer, c.phone, (SELECT ri.amount FROM return_items ri WHERE ri.id = ?) AS amount '
            'FROM returns rt LEFT JOIN sales sa ON sa.id = rt.sale_id LEFT JOIN customers c ON c.id = sa.customer_id '
            'WHERE rt.id = ?',
            [f.docLineId, f.docId]);
        final user = r?.readNullable<String>('user_id') ?? f.userId;
        return ImeiTimelineEntry(
          fact: f,
          at: at,
          docNo: r == null ? null : docNo(r.read<int>('number'), r.readNullable<String>('device_code')),
          userId: user,
          userName: await _userName(user),
          counterpartyId: r?.readNullable<String>('customer_id'),
          counterpartyName: r?.readNullable<String>('customer'),
          counterpartyPhone: r?.readNullable<String>('phone'),
          amount: r?.readNullable<int>('amount'),
          deviceCode: r?.readNullable<String>('device_code'),
          reason: r?.readNullable<String>('reason'),
          restock: r == null ? null : r.read<int>('restock') == 1,
          refundMethod: r?.readNullable<String>('refund_method'),
        );
      default:
        // legacy_manual: an IMEI added to a phone in stock, a write-off.
        final m = f.movementId == null
            ? null
            : await _one('SELECT reason, user_id FROM stock_movements WHERE id = ?', [f.movementId]);
        final user = f.userId ?? m?.readNullable<String>('user_id');
        return ImeiTimelineEntry(
          fact: f,
          at: at,
          userId: user,
          userName: await _userName(user),
          deviceCode: f.deviceCode,
          reason: m?.readNullable<String>('reason'),
        );
    }
  }

  /// Warranty claims naming the phone's IMEI (digits of
  /// `warranty_claims.serial_number`) or made on one of its sale lines.
  Future<List<ImeiWarrantyEntry>> _warranty(ImeiUnit unit, Set<String> saleLines) async {
    final keys = {unit.serialKey, ?unit.serialKey2, ?unit.serialKeyPrev};
    final rows = await db.customSelect(
        'SELECT id, number, device_code, created_at, status, problem, resolution, serial_number, sale_item_id '
        'FROM warranty_claims WHERE deleted_at IS NULL AND (product_id = ? OR sale_item_id IN '
        "(SELECT doc_line_id FROM imei_events WHERE serial_unit_id = ? AND kind = 'sale')) ORDER BY created_at, id",
        variables: [Variable.withString(unit.productId), Variable.withString(unit.id)]).get();
    final out = <ImeiWarrantyEntry>[];
    for (final r in rows) {
      final serial = r.readNullable<String>('serial_number');
      final digits = serial == null ? '' : serial.replaceAll(RegExp(r'\D'), '');
      final bySerial = keys.any((k) => digits.contains(k));
      final bySale = saleLines.contains(r.readNullable<String>('sale_item_id'));
      if (!bySerial && !bySale) continue;
      out.add(ImeiWarrantyEntry(
        claimId: r.read<String>('id'),
        docNo: docNo(r.read<int>('number'), r.readNullable<String>('device_code')),
        at: _at(r.read<int>('created_at')),
        status: r.read<String>('status'),
        problem: r.read<String>('problem'),
        resolution: r.readNullable<String>('resolution'),
        bySerial: bySerial,
      ));
    }
    return out;
  }
}
