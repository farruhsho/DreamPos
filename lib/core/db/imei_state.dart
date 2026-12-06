// IMEI units: how a unit's status is derived from its document events
// (1.x line). v8 copies the rows 1:1 into `serial_units` /
// `serial_unit_events` (same ids, same column names) and derives the status
// with THIS rule, ported as is: [deriveImeiState] and [implicitImeiFacts]
// (DB §3.4.6а, E5_SCHEMA_FREEZE Р‑41…Р‑43; a cross-line test compares them).
//
// Storage (lib/core/db/tables.dart): `imei_units` (one row per phone, id =
// naturalId('serial', [product_id, serial_key])) and `imei_events` (one
// append-only row per document line × unit × kind; the unit in
// `serial_unit_id`; id = imeiEventId(doc_type, doc_line_id, serial_unit_id,
// kind), lib/core/ids/effect_key.dart). The unit's `status`, `last_doc_*`,
// `last_moved_at` and the 1.x caches `sold_sale_id` / `sold_sale_item_id`
// are never trusted from a payload: they are derived here, by the services
// after every write and by `SyncAggregates.recompute` after every pull page
// (sync_tables.dart `cachedColumns`).
//
// The rule is order-independent where it matters (two registers offline):
//  * history order = by `effect_at`, then the natural order of kinds within
//    one second (in → sale → void/return → write-off, [imeiKindRank]), then
//    the id ([sortImeiFacts]). «First» and «latest» below mean this order.
//  * an event is never stamped before a fact it follows. The writer (M06
//    `ImeiLedger.stampOf`) stamps each event after the live events of its
//    unit on its register: at its own moment when that is later than all of
//    them; else (the register's clock is behind the clock that stamped them,
//    another register's) in the second of the latest of them when its kind
//    sorts after theirs in that second ([imeiKindRank]), or one second
//    later. A sale or write-off needs the phone in stock there, a void its
//    sale, a reversal its receipt, so what it follows is always there.
//    Implicit facts are stamped not before their sale ([implicitImeiFacts]).
//    Without it, a sale stamped before the receipt of its phone would read
//    as the opening below: a sold phone in stock, sellable again.
//  * a reversal cancels what it reverses, one for one: a receipt reversal
//    its receipt (same receipt), a void its sale (same sale), a return the
//    sale it takes back (`returns.sale_id`). Each reversal, in history
//    order, takes the first fact it reverses that is not taken yet. Neither
//    counts any more: a voided or returned sale is never «the sale» of the
//    phone, also when the clocks of two registers put it last.
//  * the opening: a unit may start with an «out». When the first fact in
//    history order that is not a reversal that cancelled a fact (above) has
//    qty < 0, the phone was in stock before its IMEI was recorded (the IMEI
//    first seen at its sale; v8 writes no +1 for it), so an opening +1
//    counts before that fact. A cancelled sale is such a first fact (a
//    voided first sale opens); a reversal is not, wherever a clock put it (a
//    void stamped before its sale does not block the opening, a receipt
//    reversal stamped before its receipt does not open). The opening is read
//    exactly as the registration below (`legacy_manual` +1), which is what
//    1.x writes with such a sale: a unit that starts with a sale and one
//    that starts with a registration and that sale derive the same. Two
//    sales with no receipt still end at net −1 (sold twice); a sale that is
//    voided or returned leaves the phone in stock (the opening stays, the
//    sale and its reversal cancel). 1.x writes the registration with such a
//    sale, so on 1.x data a unit opens only while its +1 has not arrived
//    yet (a pull page with the sale but not the registration).
//  * net = the opening + Σ qty of the facts that count. net ≥ 1 →
//    `in_stock`.
//  * net ≤ 0 → the status of the latest «out» fact that counts: sale →
//    `sold`, write-off / inventory shortage → `written_off`, receipt
//    reversal → `receipt_reversed` (a reversal that cancelled its receipt
//    decides only when nothing else went out). No facts → `unknown` (v8: no
//    visible movements).
//  * a registration of a phone from before IMEIs (`legacy_manual` +1, at
//    the till or «Добавить IMEI») says «this phone was already in stock».
//    It counts only as the phone's first fact (the opening is a first fact
//    too): a register that did not know the unit yet (offline, or updated
//    from 1.1.8 before its catch-up) and registered a phone another
//    register had received, sold or registered adds no second phone. While
//    a registration (or the opening) is all that holds the phone in stock,
//    an arrival (a receipt) is that phone and takes its place. It changed
//    no stock, so it is no anomaly either.
//  * a phone coming in while it is in (two receipts on two registers
//    offline) or net < 0 at the end (one phone sold twice) is an anomaly
//    the sync engine surfaces as a conflict ([ImeiDerived.doubleIn],
//    [ImeiDerived.doubleOut], both over the net with the opening).
//
// Mixed fleet (registers still on 1.1.8 sell, void and return phones without
// writing any IMEI event): a sale event whose sale is voided, or whose sale
// line was returned, without an IMEI event of that void / return counts as
// reversed by an «implicit» fact read from the documents themselves
// ([implicitImeiFacts], one pure rule; [loadImeiFacts] only reads the rows).
// An implicit fact has the id the event of its document would have
// ([imeiEventId]: void = `sales` / the sale line / `sale_void`; return =
// `returns` / the return line / `return`; the write-off of a return without
// restock = `returns` / the return line / `writeoff`, as on this build), so
// the v8 import can write it as that event, and it never counts twice with
// a real one. A phone SOLD on an old register cannot be seen here at all: the
// lookup compares the tracked units with the product's stock instead
// (ImeiAvailability).
//
// A return WITHOUT restock (the phone came back but is not for sale) writes
// two events: `return` (+1) and `writeoff` (−1, no movement): the unit ends
// `written_off`, not `sold` (it is no longer with the customer) and not
// `in_stock` (it is not in the stock count either).
import 'package:drift/drift.dart';

import '../ids/effect_key.dart' show imeiEventId;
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
    required this.serialUnitId,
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

  /// `imei_events.id`. An implicit fact has the id its event would have
  /// ([imeiEventId] of its document line, unit and kind).
  final String id;

  /// `imei_events.serial_unit_id`: the unit (`imei_units.id`).
  final String serialUnitId;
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

  /// Order of kinds within one second ([imeiKindRank]).
  int get rank => imeiKindRank(kind, qty);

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
    this.opened = false,
    this.inactive = const {},
  });

  final String status;

  /// The opening + Σ qty of the facts that count (1 = in stock once; > 1
  /// received twice; < 0 sold twice).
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

  /// The unit starts with an «out» (its first fact that is not a reversal
  /// that cancelled a fact has qty < 0): an opening +1 counts before it (see
  /// the file header).
  final bool opened;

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

/// Order of the kinds of facts within one second: in (0) → sale (1) →
/// void / return (2) → write-off, receipt reversal, inventory shortage (3).
int imeiKindRank(String kind, int qty) => switch (kind) {
      ImeiEventKind.sale => 1,
      ImeiEventKind.saleVoid || ImeiEventKind.return_ => 2,
      ImeiEventKind.writeoff || ImeiEventKind.receiptReversal => 3,
      ImeiEventKind.inventory => qty < 0 ? 3 : 0,
      _ => 0,
    };

/// [facts] in history order (see the file header).
List<ImeiFact> sortImeiFacts(Iterable<ImeiFact> facts) => facts.toList()
  ..sort((a, b) {
    final t = a.effectAt.compareTo(b.effectAt);
    if (t != 0) return t;
    final r = a.rank.compareTo(b.rank);
    return r != 0 ? r : a.id.compareTo(b.id);
  });

/// Derives a unit's status and caches from its [facts] (any order; the
/// explicit events and the implicit facts of ONE unit).
ImeiDerived deriveImeiState(Iterable<ImeiFact> facts) {
  final sorted = sortImeiFacts(facts);
  if (sorted.isEmpty) return const ImeiDerived(status: ImeiStatus.unknown, net: 0);
  // Reversals cancel what they reverse, one for one.
  final inactive = <String>{};
  final reversals = <String>{}; // the reversals that cancelled a fact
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
        reversals.add(r.id);
        break;
      }
    }
  }
  // The opening: the unit starts with an «out». Decided after the pairing,
  // on the first fact that is not a reversal that cancelled a fact (a
  // reversal never comes before what it reverses: stamped there by a clock
  // behind, it neither opens nor blocks the opening). A sale it cancelled
  // still decides.
  final opened = sorted.firstWhere((f) => !reversals.contains(f.id)).qty < 0;
  // The opening is the first fact and a registration in every respect: it
  // counts +1 and holds the phone until something goes out.
  var net = opened ? 1 : 0;
  var doubleIn = false;
  var first = !opened;
  var heldOpening = opened;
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
        if (heldOpening || heldRegistration != null) {
          // in stock only by a registration (or the opening): this arrival
          // is that phone
          if (heldRegistration != null) inactive.add(heldRegistration.id);
          heldRegistration = null;
          heldOpening = false;
          continue;
        }
        doubleIn = true;
      }
      net += f.qty;
      if (f.registration) heldRegistration = f;
    } else {
      net += f.qty;
      heldRegistration = null;
      heldOpening = false;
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
    opened: opened,
    inactive: inactive,
  );
}

/// A sale that has an IMEI sale event, as [implicitImeiFacts] reads it:
/// `sales.status` and `sales.updated_at` (epoch seconds).
typedef ImeiSaleRow = ({String status, int updatedAt});

/// A return of a sale line, as [implicitImeiFacts] reads it: `returns.id`,
/// `return_items.id`, `returns.created_at` (epoch seconds),
/// `returns.restock`.
typedef ImeiLineReturn = ({String returnId, String returnItemId, int createdAt, bool restock});

/// The first of [returns] of one sale line: by `returns.created_at`, then
/// `returns.id`, then `return_items.id` (null when none).
ImeiLineReturn? firstImeiLineReturn(Iterable<ImeiLineReturn> returns) {
  ImeiLineReturn? first;
  for (final r in returns) {
    if (first == null) {
      first = r;
      continue;
    }
    var c = r.createdAt.compareTo(first.createdAt);
    if (c == 0) c = r.returnId.compareTo(first.returnId);
    if (c == 0) c = r.returnItemId.compareTo(first.returnItemId);
    if (c < 0) first = r;
  }
  return first;
}

/// The implicit facts of the units of [explicit], from the plain document
/// rows. Pure. Its inputs (what [loadImeiFacts] reads; the v8 import reads
/// the same rows of the v7 file):
///  * [explicit]: the LIVE `imei_events` rows of the units
///    (`deleted_at IS NULL`; a deleted event is no fact), as facts. A
///    `return` takes back the sale of its return row
///    ([ImeiFact.returnOfSaleId] = `returns.sale_id`; null when that row is
///    not here).
///  * [sales]: the `sales` row (status, `updated_at`) of each sale event's
///    sale, by `sales.id`, whether or not deleted. A sale missing here gives
///    nothing.
///  * [lineReturns]: every live return of each sale line of a sale event
///    (`return_items` and their `returns`, both `deleted_at IS NULL`), by
///    `return_items.sale_item_id`, in any order: the first one counts
///    ([firstImeiLineReturn]).
/// For each sale event (`sale` of doc type `sales`) of a unit whose sale no
/// explicit void (same sale) or return (of that sale) of the same unit
/// reverses:
///  * sale `voided` → `sale_void` +1 (`sales`, the sale, the sale line) at
///    the sale's `updated_at`;
///  * else, when its sale line has a return → `return` +1 (`returns`, the
///    first return, its return line, taking back the sale) at the return's
///    `created_at`; without restock also `writeoff` −1 (same return and
///    line, same moment).
/// A reversal never comes before the sale it reverses: when the clock of
/// the old register put it earlier, it is stamped at the sale event's
/// `effect_at` (as M06 `ImeiLedger.write` stamps the events of this build).
/// Each with the id its event would have ([imeiEventId]), and null
/// `movement_id`, `user_id`, `device_code`; none whose id is already an
/// explicit event (a real event of the same document counts, the implicit
/// one does not).
List<ImeiFact> implicitImeiFacts(Iterable<ImeiFact> explicit,
    {required Map<String, ImeiSaleRow> sales, required Map<String, Iterable<ImeiLineReturn>> lineReturns}) {
  final ids = <String>{};
  // Explicit reversals per (unit, sale): voided, returned.
  final voided = <(String, String)>{}, returned = <(String, String)>{};
  for (final f in explicit) {
    ids.add(f.id);
    if (f.kind == ImeiEventKind.saleVoid && f.docType == ImeiDocType.sales) voided.add((f.serialUnitId, f.docId));
    if (f.kind == ImeiEventKind.return_ && f.returnOfSaleId != null) returned.add((f.serialUnitId, f.returnOfSaleId!));
  }
  final out = <ImeiFact>[];
  void add(ImeiFact f) {
    if (ids.add(f.id)) out.add(f);
  }

  for (final s in explicit) {
    if (s.kind != ImeiEventKind.sale || s.docType != ImeiDocType.sales) continue;
    final sale = sales[s.docId];
    if (sale == null) continue;
    final unit = s.serialUnitId;
    if (voided.contains((unit, s.docId)) || returned.contains((unit, s.docId))) continue;
    // not before the sale it reverses
    int after(int at) => at < s.effectAt ? s.effectAt : at;
    if (sale.status == 'voided') {
      add(ImeiFact(
        id: imeiEventId(ImeiDocType.sales, s.docLineId, unit, ImeiEventKind.saleVoid),
        serialUnitId: unit,
        kind: ImeiEventKind.saleVoid,
        qty: 1,
        docType: ImeiDocType.sales,
        docId: s.docId,
        docLineId: s.docLineId,
        effectAt: after(sale.updatedAt),
        implicit: true,
      ));
      continue;
    }
    final r = firstImeiLineReturn(lineReturns[s.docLineId] ?? const []);
    if (r == null) continue;
    add(ImeiFact(
      id: imeiEventId(ImeiDocType.returns, r.returnItemId, unit, ImeiEventKind.return_),
      serialUnitId: unit,
      kind: ImeiEventKind.return_,
      qty: 1,
      docType: ImeiDocType.returns,
      docId: r.returnId,
      docLineId: r.returnItemId,
      effectAt: after(r.createdAt),
      implicit: true,
      returnOfSaleId: s.docId,
    ));
    if (!r.restock) {
      add(ImeiFact(
        id: imeiEventId(ImeiDocType.returns, r.returnItemId, unit, ImeiEventKind.writeoff),
        serialUnitId: unit,
        kind: ImeiEventKind.writeoff,
        qty: -1,
        docType: ImeiDocType.returns,
        docId: r.returnId,
        docLineId: r.returnItemId,
        effectAt: after(r.createdAt),
        implicit: true,
      ));
    }
  }
  return out;
}

const _chunk = 500;

/// The facts of [unitIds] (null: every unit), per unit id: the live
/// `imei_events` rows plus their [implicitImeiFacts]. Reads the rows only
/// (the inputs that rule names): the live events, the sales of their sale
/// events, the live returns of each of their sale lines.
Future<Map<String, List<ImeiFact>>> loadImeiFacts(AppDatabase db, Set<String>? unitIds) async {
  const select = 'SELECT e.id, e.serial_unit_id, e.kind, e.qty, e.doc_type, e.doc_id, e.doc_line_id, e.effect_at, '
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
      rows.addAll(await db.customSelect('$select AND e.serial_unit_id IN (${List.filled(part.length, '?').join(', ')})',
          variables: [for (final id in part) Variable.withString(id)]).get());
    }
  }
  final explicit = <ImeiFact>[];
  final sales = <String, ImeiSaleRow>{};
  for (final r in rows) {
    final kind = r.read<String>('kind');
    final f = ImeiFact(
      id: r.read<String>('id'),
      serialUnitId: r.read<String>('serial_unit_id'),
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
      returnOfSaleId: kind == ImeiEventKind.return_ ? r.readNullable<String>('return_sale_id') : null,
    );
    explicit.add(f);
    if (r.readNullable<String>('sale_status') case final status?) {
      sales[f.docId] = (status: status, updatedAt: r.read<int>('sale_at'));
    }
  }
  // The live returns of each sale line of a sale event whose sale is here.
  final lines = {
    for (final f in explicit)
      if (f.kind == ImeiEventKind.sale && f.docType == ImeiDocType.sales && sales.containsKey(f.docId)) f.docLineId,
  }.toList();
  final lineReturns = <String, List<ImeiLineReturn>>{};
  for (var i = 0; i < lines.length; i += _chunk) {
    final part = lines.sublist(i, i + _chunk > lines.length ? lines.length : i + _chunk);
    final rr = await db.customSelect(
        'SELECT ri.sale_item_id, ri.id AS item_id, r.id AS return_id, r.created_at, r.restock '
        'FROM return_items ri JOIN returns r ON r.id = ri.return_id '
        'WHERE ri.deleted_at IS NULL AND r.deleted_at IS NULL '
        'AND ri.sale_item_id IN (${List.filled(part.length, '?').join(', ')})',
        variables: [for (final id in part) Variable.withString(id)]).get();
    for (final x in rr) {
      lineReturns.putIfAbsent(x.read<String>('sale_item_id'), () => []).add((
        returnId: x.read<String>('return_id'),
        returnItemId: x.read<String>('item_id'),
        createdAt: x.read<int>('created_at'),
        restock: x.read<int>('restock') != 0,
      ));
    }
  }
  final out = <String, List<ImeiFact>>{};
  for (final f in [...explicit, ...implicitImeiFacts(explicit, sales: sales, lineReturns: lineReturns)]) {
    out.putIfAbsent(f.serialUnitId, () => []).add(f);
  }
  return out;
}
