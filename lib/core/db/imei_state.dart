// IMEI units: how a unit's status is derived from its document events
// (1.x line; the v8 `serial_units` caches work the same way, DB §3.4.6).
//
// Storage (lib/core/db/tables.dart): `imei_units` (one row per phone, id =
// naturalId('serial', [product_id, serial_key])) and `imei_events` (one
// append-only row per document line × unit × kind). The unit's `status`,
// `last_doc_*`, `last_moved_at` and the 1.x caches `sold_sale_id` /
// `sold_sale_item_id` are never trusted from a payload: they are derived
// here, by the services after every write and by `SyncAggregates.recompute`
// after every pull page (sync_tables.dart `cachedColumns`).
//
// The rule is order-independent where it matters (two registers offline):
//  * a reversal cancels what it reverses, one for one: a receipt reversal
//    its receipt (same receipt), a void its sale (same sale), a return the
//    sale it takes back (`returns.sale_id`). Neither counts any more: a
//    voided or returned sale is never «the sale» of the phone, also when
//    the clocks of two registers put it last.
//  * net = Σ qty of the facts that count. net ≥ 1 → `in_stock`.
//  * net ≤ 0 → the status of the latest «out» fact that counts: sale →
//    `sold`, write-off / inventory shortage → `written_off`, receipt
//    reversal → `receipt_reversed` (a reversal that cancelled its receipt
//    decides only when nothing else went out). No facts → `unknown` (v8: no
//    visible movements).
//  * a registration of a phone from before IMEIs (`legacy_manual` +1, at
//    the till or «Добавить IMEI») says «this phone was already in stock».
//    It counts only as the phone's first fact: a register that did not know
//    the unit yet (offline, or updated from 1.1.8 before its catch-up) and
//    registered a phone another register had received, sold or registered
//    adds no second phone (the receipt took its place, or it is ignored).
//    It changed no stock, so it is no anomaly either.
//  * a phone coming in while it is in (two receipts on two registers
//    offline) or net < 0 at the end (one phone sold twice) is an anomaly
//    the sync engine surfaces as a conflict.
//  * «latest» = by `effect_at`, then the natural order of kinds within one
//    second (in → sale → void/return → write-off), then the id.
//
// Mixed fleet (registers still on 1.1.8 sell, void and return phones without
// writing any IMEI event): a sale event whose sale is voided, or whose sale
// line was returned, without an IMEI event of that void / return counts as
// reversed by an «implicit» fact read from the documents themselves (a
// return without restock also writes the phone off, as on this build). So a
// phone returned on an old register is not shown as sold for ever. A phone
// SOLD on an old register cannot be seen here at all: the lookup compares
// the tracked units with the product's stock instead (ImeiAvailability).
//
// A return WITHOUT restock (the phone came back but is not for sale) writes
// two events: `return` (+1) and `writeoff` (−1, no movement): the unit ends
// `written_off`, not `sold` (it is no longer with the customer) and not
// `in_stock` (it is not in the stock count either).
import 'package:drift/drift.dart';

import 'database.dart';

/// Status values of an IMEI unit (the v8 subset used on 1.x).
abstract final class ImeiStatus {
  static const inStock = 'in_stock';
  static const sold = 'sold';
  static const writtenOff = 'written_off';
  static const receiptReversed = 'receipt_reversed';
  static const unknown = 'unknown';
  static const all = {inStock, sold, writtenOff, receiptReversed, unknown};
}

/// `imei_events.kind` values (v8 `stock_movements.type` vocabulary).
abstract final class ImeiEventKind {
  static const receipt = 'receipt';
  static const receiptReversal = 'receipt_reversal';
  static const sale = 'sale';
  static const saleVoid = 'sale_void';
  static const return_ = 'return';
  static const writeoff = 'writeoff';
  static const inventory = 'inventory';
  static const all = {receipt, receiptReversal, sale, saleVoid, return_, writeoff, inventory};
}

/// `imei_events.doc_type` values (registry document table names).
abstract final class ImeiDocType {
  static const goodsReceipts = 'goods_receipts';
  static const sales = 'sales';
  static const returns = 'returns';
  static const inventoryCounts = 'inventory_counts';
  static const warrantyClaims = 'warranty_claims';

  /// No document: an IMEI added to a phone already in stock, or a manual
  /// write-off (doc_id = the unit / the write-off movement).
  static const legacyManual = 'legacy_manual';
}

/// One fact of a unit's history: a stored `imei_events` row, or an
/// «implicit» one read from a document an old register wrote without IMEI
/// events (see the file header).
class ImeiFact {
  const ImeiFact({
    required this.id,
    required this.unitId,
    required this.kind,
    required this.qty,
    required this.docType,
    required this.docId,
    required this.docLineId,
    required this.effectAt,
    this.sortOrder = 0,
    this.movementId,
    this.userId,
    this.deviceCode,
    this.implicit = false,
    this.returnOfSaleId,
  });

  /// `imei_events.id` (implicit facts: `implicit:<event id>:<kind>`).
  final String id;
  final String unitId;
  final String kind;
  final int qty;
  final String docType;
  final String docId;
  final String docLineId;

  /// Epoch seconds (drift DateTime storage).
  final int effectAt;
  final int sortOrder;
  final String? movementId;
  final String? userId;
  final String? deviceCode;

  /// Read from a document without an IMEI event (mixed fleet).
  final bool implicit;

  /// A return: the sale it takes back (`returns.sale_id`; null when the
  /// return row is not here yet — then it pairs with nothing).
  final String? returnOfSaleId;

  /// A phone from before IMEIs registered (`legacy_manual` +1).
  bool get registration => qty > 0 && docType == ImeiDocType.legacyManual;

  /// Order of kinds within one second: in → sale → void / return → out.
  int get rank => switch (kind) {
        ImeiEventKind.sale => 1,
        ImeiEventKind.saleVoid || ImeiEventKind.return_ => 2,
        ImeiEventKind.writeoff || ImeiEventKind.receiptReversal => 3,
        ImeiEventKind.inventory => qty < 0 ? 3 : 0,
        _ => 0,
      };

  @override
  String toString() => 'ImeiFact($kind ${qty > 0 ? '+' : ''}$qty $docType:$docId at $effectAt${implicit ? ' implicit' : ''})';
}

/// What a unit's facts say (the cached columns of `imei_units`).
class ImeiDerived {
  const ImeiDerived({
    required this.status,
    required this.net,
    this.lastDocType,
    this.lastDocId,
    this.lastMovedAt,
    this.soldSaleId,
    this.soldSaleItemId,
    this.doubleIn = false,
    this.inactive = const {},
  });

  final String status;

  /// Σ qty of the facts that count (1 = in stock once; > 1 received twice;
  /// < 0 sold twice).
  final int net;
  final String? lastDocType;
  final String? lastDocId;

  /// Epoch seconds.
  final int? lastMovedAt;
  final String? soldSaleId;
  final String? soldSaleItemId;

  /// The same phone came in while it was in (two registers received it
  /// offline) and no reversal took one of them back:
  /// `serial_double_receipt`.
  final bool doubleIn;

  /// Ids of the facts that do not count: reversals with what they reversed,
  /// registrations another arrival made redundant (the card shows the
  /// facts that stand).
  final Set<String> inactive;

  /// The same phone went out twice (sold on two registers offline):
  /// `serial_double_sale`.
  bool get doubleOut => net < 0;

  /// The cached columns, SQL names → value (as stored).
  Map<String, Object?> get columns => {
        'status': status,
        'last_doc_type': lastDocType,
        'last_doc_id': lastDocId,
        'last_moved_at': lastMovedAt,
        'sold_sale_id': soldSaleId,
        'sold_sale_item_id': soldSaleItemId,
      };
}

/// [facts] in history order (see the file header).
List<ImeiFact> sortImeiFacts(Iterable<ImeiFact> facts) => facts.toList()
  ..sort((a, b) {
    final t = a.effectAt.compareTo(b.effectAt);
    if (t != 0) return t;
    final r = a.rank.compareTo(b.rank);
    return r != 0 ? r : a.id.compareTo(b.id);
  });

/// Derives a unit's status and caches from its [facts] (any order).
ImeiDerived deriveImeiState(Iterable<ImeiFact> facts) {
  final sorted = sortImeiFacts(facts);
  if (sorted.isEmpty) return const ImeiDerived(status: ImeiStatus.unknown, net: 0);
  // Reversals cancel what they reverse, one for one.
  final inactive = <String>{};
  for (final r in sorted) {
    final bool Function(ImeiFact)? reverses = switch (r.kind) {
      ImeiEventKind.receiptReversal => (f) => f.kind == ImeiEventKind.receipt && f.docId == r.docId,
      ImeiEventKind.saleVoid => (f) => f.kind == ImeiEventKind.sale && f.docId == r.docId,
      ImeiEventKind.return_ when r.returnOfSaleId != null => (f) =>
          f.kind == ImeiEventKind.sale && f.docId == r.returnOfSaleId,
      _ => null,
    };
    if (reverses == null) continue;
    for (final f in sorted) {
      if (!inactive.contains(f.id) && reverses(f)) {
        inactive
          ..add(f.id)
          ..add(r.id);
        break;
      }
    }
  }
  var net = 0;
  var doubleIn = false;
  var first = true;
  ImeiFact? lastOut, heldRegistration;
  for (final f in sorted) {
    if (inactive.contains(f.id)) continue;
    if (f.registration && !first) {
      inactive.add(f.id); // the phone was known here already
      continue;
    }
    first = false;
    if (f.qty > 0) {
      if (net >= 1) {
        final held = heldRegistration;
        if (held != null) {
          // in stock only by a registration: this arrival is that phone
          inactive.add(held.id);
          heldRegistration = null;
          continue;
        }
        doubleIn = true;
      }
      net += f.qty;
      if (f.registration) heldRegistration = f;
    } else {
      net += f.qty;
      heldRegistration = null;
      lastOut = f;
    }
  }
  // Everything that went out was reversed: the latest out decides (a
  // receipt reversal → `receipt_reversed`).
  if (lastOut == null && net < 1) {
    for (final f in sorted.reversed) {
      if (f.qty < 0) {
        lastOut = f;
        break;
      }
    }
  }
  final last = sorted.last;
  final String status;
  if (net >= 1 || lastOut == null) {
    status = net >= 1 ? ImeiStatus.inStock : ImeiStatus.unknown;
  } else {
    status = switch (lastOut.kind) {
      ImeiEventKind.sale => ImeiStatus.sold,
      ImeiEventKind.receiptReversal => ImeiStatus.receiptReversed,
      _ => ImeiStatus.writtenOff,
    };
  }
  final soldBySale = status == ImeiStatus.sold && lastOut!.docType == ImeiDocType.sales;
  return ImeiDerived(
    status: status,
    net: net,
    lastDocType: last.docType,
    lastDocId: last.docId,
    lastMovedAt: last.effectAt,
    soldSaleId: soldBySale ? lastOut.docId : null,
    soldSaleItemId: soldBySale ? lastOut.docLineId : null,
    doubleIn: doubleIn,
    inactive: inactive,
  );
}

const _chunk = 500;

/// The facts of [unitIds] (null: every unit), per unit id: the live
/// `imei_events` rows plus the implicit reversals of sales voided or
/// returned by registers that wrote no IMEI event (file header).
Future<Map<String, List<ImeiFact>>> loadImeiFacts(AppDatabase db, Set<String>? unitIds) async {
  const select = 'SELECT e.id, e.unit_id, e.kind, e.qty, e.doc_type, e.doc_id, e.doc_line_id, e.effect_at, '
      'e.sort_order, e.movement_id, e.user_id, e.device_code, '
      's.status AS sale_status, s.updated_at AS sale_at, r.sale_id AS return_sale_id '
      'FROM imei_events e '
      "LEFT JOIN sales s ON e.doc_type = 'sales' AND e.kind = 'sale' AND s.id = e.doc_id "
      "LEFT JOIN returns r ON e.doc_type = 'returns' AND r.id = e.doc_id "
      'WHERE e.deleted_at IS NULL';
  final rows = <QueryRow>[];
  if (unitIds == null) {
    rows.addAll(await db.customSelect(select).get());
  } else {
    final ids = unitIds.toList();
    for (var i = 0; i < ids.length; i += _chunk) {
      final part = ids.sublist(i, i + _chunk > ids.length ? ids.length : i + _chunk);
      rows.addAll(await db.customSelect('$select AND e.unit_id IN (${List.filled(part.length, '?').join(', ')})',
          variables: [for (final id in part) Variable.withString(id)]).get());
    }
  }
  final out = <String, List<ImeiFact>>{};
  // Explicit reversals per unit: voided sale ids, returned sale ids.
  final voidedSales = <String, Set<String>>{}, returnedSales = <String, Set<String>>{};
  final sales = <QueryRow>[];
  for (final r in rows) {
    final kind = r.read<String>('kind');
    final rs = kind == ImeiEventKind.return_ ? r.readNullable<String>('return_sale_id') : null;
    final f = ImeiFact(
      id: r.read<String>('id'),
      unitId: r.read<String>('unit_id'),
      kind: kind,
      qty: r.read<int>('qty'),
      docType: r.read<String>('doc_type'),
      docId: r.read<String>('doc_id'),
      docLineId: r.read<String>('doc_line_id'),
      effectAt: r.read<int>('effect_at'),
      sortOrder: r.read<int>('sort_order'),
      movementId: r.readNullable<String>('movement_id'),
      userId: r.readNullable<String>('user_id'),
      deviceCode: r.readNullable<String>('device_code'),
      returnOfSaleId: rs,
    );
    out.putIfAbsent(f.unitId, () => []).add(f);
    if (f.kind == ImeiEventKind.saleVoid && f.docType == ImeiDocType.sales) {
      voidedSales.putIfAbsent(f.unitId, () => {}).add(f.docId);
    }
    if (rs != null) returnedSales.putIfAbsent(f.unitId, () => {}).add(rs);
    if (f.kind == ImeiEventKind.sale && f.docType == ImeiDocType.sales && r.readNullable<String>('sale_status') != null) {
      sales.add(r);
    }
  }
  // Sales reversed on a register that wrote no IMEI event.
  final returnCandidates = <String, QueryRow>{};
  for (final r in sales) {
    final unit = r.read<String>('unit_id'), saleId = r.read<String>('doc_id');
    if (voidedSales[unit]?.contains(saleId) == true || returnedSales[unit]?.contains(saleId) == true) continue;
    final id = r.read<String>('id');
    if (r.read<String>('sale_status') == 'voided') {
      out[unit]!.add(ImeiFact(
        id: 'implicit:$id:${ImeiEventKind.saleVoid}',
        unitId: unit,
        kind: ImeiEventKind.saleVoid,
        qty: 1,
        docType: ImeiDocType.sales,
        docId: saleId,
        docLineId: r.read<String>('doc_line_id'),
        effectAt: r.read<int>('sale_at'),
        implicit: true,
      ));
    } else {
      returnCandidates[r.read<String>('doc_line_id')] = r;
    }
  }
  if (returnCandidates.isEmpty) return out;
  final lines = returnCandidates.keys.toList();
  final firstReturn = <String, QueryRow>{};
  for (var i = 0; i < lines.length; i += _chunk) {
    final part = lines.sublist(i, i + _chunk > lines.length ? lines.length : i + _chunk);
    final rr = await db.customSelect(
        'SELECT ri.sale_item_id, ri.id AS item_id, r.id AS return_id, r.created_at, r.restock '
        'FROM return_items ri JOIN returns r ON r.id = ri.return_id '
        'WHERE ri.deleted_at IS NULL AND r.deleted_at IS NULL '
        'AND ri.sale_item_id IN (${List.filled(part.length, '?').join(', ')}) ORDER BY r.created_at, r.id',
        variables: [for (final id in part) Variable.withString(id)]).get();
    for (final x in rr) {
      firstReturn.putIfAbsent(x.read<String>('sale_item_id'), () => x);
    }
  }
  for (final e in firstReturn.entries) {
    final sale = returnCandidates[e.key]!;
    final unit = sale.read<String>('unit_id');
    final x = e.value;
    final base = ImeiFact(
      id: 'implicit:${sale.read<String>('id')}:${ImeiEventKind.return_}',
      unitId: unit,
      kind: ImeiEventKind.return_,
      qty: 1,
      docType: ImeiDocType.returns,
      docId: x.read<String>('return_id'),
      docLineId: x.read<String>('item_id'),
      effectAt: x.read<int>('created_at'),
      implicit: true,
      returnOfSaleId: sale.read<String>('doc_id'),
    );
    out[unit]!.add(base);
    if (x.read<int>('restock') == 0) {
      out[unit]!.add(ImeiFact(
        id: 'implicit:${sale.read<String>('id')}:${ImeiEventKind.writeoff}',
        unitId: unit,
        kind: ImeiEventKind.writeoff,
        qty: -1,
        docType: ImeiDocType.returns,
        docId: base.docId,
        docLineId: base.docLineId,
        effectAt: base.effectAt,
        implicit: true,
      ));
    }
  }
  return out;
}
