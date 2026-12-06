// The IMEI journal of M06 (owner of `imei_units` / `imei_events`): the
// effects posters add to their plans and the writer that applies them, plus
// the reads the posters check before writing.
//
// An IMEI event rides the stock journal ([StockLedgerWriter] applies it):
// the document's posting writes it in the same transaction as the stock
// movement, after it, with the movement's id. Its effect key is the stock
// effect of its line with the unit index as `sub` (v8 per-unit movement
// keys, BUSINESS_LOGIC: one movement per unit, sub = 0..n-1). 1.x stock
// posting is unchanged: still one movement per sale and product, per receipt
// line, per return line.
import 'package:drift/drift.dart';

import '../../../../core/db/database.dart';
import '../../../../core/db/imei_state.dart';
import '../../../../core/db/aggregates.dart';
import '../../../../domain/posting/effects.dart';
import 'imei_number.dart';

/// A unit to create with its first event (when it does not exist yet).
class ImeiUnitDraft {
  const ImeiUnitDraft({
    required this.productId,
    required this.numbers,
    this.unitCost = 0,
    this.firstReceiptDocId,
  });
  final String productId;
  final ImeiPair numbers;
  final int unitCost;
  final String? firstReceiptDocId;

  /// The id of the new unit.
  String get id => imeiUnitId(productId, numbers.imei1);
}

/// One event to write.
class ImeiEventSpec {
  const ImeiEventSpec({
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
    this.create,
    this.refresh,
  });

  /// The unit (`imei_events.serial_unit_id`).
  final String serialUnitId;
  final String kind;
  final int qty;
  final String docType;
  final String docId;
  final String docLineId;
  final DateTime effectAt;
  final int sortOrder;
  final String? movementId;
  final String? userId;

  /// Creates the unit first when it is not there.
  final ImeiUnitDraft? create;

  /// An existing unit takes this cost and first receipt (a receipt of a
  /// unit whose recorded receipt was reversed).
  final ImeiUnitDraft? refresh;

  String get id => imeiEventId(docType, docLineId, serialUnitId, kind);
}

/// Builds the IMEI effects of a plan (applied by `StockLedgerWriter`).
abstract final class ImeiEffects {
  /// Data key of an IMEI effect of the stock journal.
  static const dataKey = 'imei';

  /// The event [spec] of the unit [sub] (0..n-1) of line [lineRef] of a
  /// [docType] document. [effectKind] is the stock effect kind of that line
  /// (`stock`, `void.stock`, `return.in` …).
  static Effect event({
    required String docType,
    required String docId,
    required String effectKind,
    required Object lineRef,
    required int sub,
    required ImeiEventSpec spec,
  }) =>
      Effect(
        journal: EffectJournal.stock,
        docType: docType,
        docId: docId,
        kind: effectKind,
        lineRef: lineRef,
        sub: sub,
        data: {dataKey: spec},
      );
}

/// Reads and writes of the IMEI tables (inside the caller's transaction).
class ImeiLedger {
  ImeiLedger(this.db);
  final AppDatabase db;

  /// Applies [spec]: the unit (when [ImeiEventSpec.create] and it is not
  /// there), the event (once: a pulled copy of it is kept) stamped by
  /// [stampOf], then the unit's cached status ([SyncAggregates.recompute]).
  Future<void> write(ImeiEventSpec spec) async {
    final now = DateTime.now();
    final draft = spec.create;
    if (draft != null && await unitById(spec.serialUnitId) == null) {
      await db.into(db.imeiUnits).insert(ImeiUnitsCompanion.insert(
            id: spec.serialUnitId,
            productId: draft.productId,
            serialNo: draft.numbers.imei1,
            serialNo2: Value(draft.numbers.imei2),
            serialKey: draft.numbers.imei1,
            serialKey2: Value(draft.numbers.imei2),
            unitCost: Value(draft.unitCost),
            firstReceiptDocId: Value(draft.firstReceiptDocId),
            createdAt: Value(now),
            updatedAt: Value(now),
          ));
    } else if (spec.refresh case final r?) {
      await (db.update(db.imeiUnits)..where((u) => u.id.equals(spec.serialUnitId))).write(ImeiUnitsCompanion(
          unitCost: Value(r.unitCost), firstReceiptDocId: Value(r.firstReceiptDocId), updatedAt: Value(now)));
    }
    final id = spec.id;
    final exists = await (db.select(db.imeiEvents)..where((e) => e.id.equals(id))).getSingleOrNull();
    if (exists == null) {
      await db.into(db.imeiEvents).insert(ImeiEventsCompanion.insert(
            id: id,
            serialUnitId: spec.serialUnitId,
            kind: spec.kind,
            qty: spec.qty,
            docType: spec.docType,
            docId: spec.docId,
            docLineId: spec.docLineId,
            sortOrder: Value(spec.sortOrder),
            movementId: Value(spec.movementId),
            effectAt: await stampOf(spec),
            userId: Value(spec.userId),
            deviceCode: Value(await db.deviceCode()),
            createdAt: Value(now),
            updatedAt: Value(now),
          ));
    }
    await SyncAggregates.recompute(db, {
      'imei_units': [spec.serialUnitId],
    });
  }

  /// The `effect_at` of the event of [spec] (not written yet): never before
  /// a live event of its unit here, in history order ([sortImeiFacts]).
  /// [ImeiEventSpec.effectAt] when it is later than all of them; else, when
  /// this register's clock is behind the one that stamped them (pulled from
  /// another register), the second of the latest of them when its kind
  /// sorts after theirs there ([imeiKindRank]), or the next second. The
  /// event follows them: a sale or write-off needs the phone in stock here,
  /// a void its sale, a reversal its receipt. Stamped before them, a sale
  /// would read as the opening of a phone sold before IMEIs (imei_state.dart)
  /// and the phone as in stock. The events of one document (a registration
  /// and its sale, a return and its write-off) keep one second.
  Future<DateTime> stampOf(ImeiEventSpec spec) async {
    final own = spec.effectAt.millisecondsSinceEpoch ~/ 1000; // drift stores seconds
    final rows = await db.customSelect(
        'SELECT effect_at, kind, qty FROM imei_events WHERE serial_unit_id = ? AND deleted_at IS NULL AND effect_at >= ?',
        variables: [Variable.withString(spec.serialUnitId), Variable.withInt(own)]).get();
    var latest = own, rank = -1;
    for (final r in rows) {
      final at = r.read<int>('effect_at'), k = imeiKindRank(r.read<String>('kind'), r.read<int>('qty'));
      if (at > latest) {
        (latest, rank) = (at, k);
      } else if (at == latest && k > rank) {
        rank = k;
      }
    }
    final after = imeiKindRank(spec.kind, spec.qty) > rank;
    if (latest == own && after) return spec.effectAt;
    return DateTime.fromMillisecondsSinceEpoch((after ? latest : latest + 1) * 1000);
  }

  // ------------------------------------------------------------------ reads

  Future<ImeiUnit?> unitById(String id) =>
      (db.select(db.imeiUnits)..where((u) => u.id.equals(id))).getSingleOrNull();

  /// The live unit of [productId] with any of [keys] as IMEI 1, IMEI 2 or a
  /// corrected former number; the unit with the formula id first.
  Future<ImeiUnit?> unitOf(String productId, Iterable<String> keys) async {
    final ks = keys.toSet();
    if (ks.isEmpty) return null;
    for (final k in ks) {
      final byId = await unitById(imeiUnitId(productId, k));
      if (byId != null && byId.deletedAt == null) return byId;
    }
    final marks = List.filled(ks.length, '?').join(', ');
    final rows = await db.customSelect(
        'SELECT id FROM imei_units WHERE product_id = ? AND deleted_at IS NULL '
        'AND (serial_key IN ($marks) OR serial_key_2 IN ($marks) OR serial_key_prev IN ($marks)) '
        'ORDER BY created_at, id LIMIT 1',
        variables: [
          Variable.withString(productId),
          for (var i = 0; i < 3; i++) ...[for (final k in ks) Variable.withString(k)],
        ]).get();
    return rows.isEmpty ? null : unitById(rows.first.read<String>('id'));
  }

  /// Live units of any product with [key] as IMEI 1 or IMEI 2 (exact).
  Future<List<ImeiUnit>> unitsByKey(String key) => (db.select(db.imeiUnits)
        ..where((u) => u.deletedAt.isNull() & (u.serialKey.equals(key) | u.serialKey2.equals(key)))
        ..orderBy([(u) => OrderingTerm.asc(u.createdAt), (u) => OrderingTerm.asc(u.id)]))
      .get();

  /// The products among [productIds] that have IMEI units (tracked).
  Future<Set<String>> trackedProducts(Iterable<String> productIds) async {
    final ids = productIds.toSet().toList();
    if (ids.isEmpty) return const {};
    final rows = await db.customSelect(
        'SELECT DISTINCT product_id FROM imei_units WHERE deleted_at IS NULL '
        'AND product_id IN (${List.filled(ids.length, '?').join(', ')})',
        variables: [for (final id in ids) Variable.withString(id)]).get();
    return {for (final r in rows) r.read<String>('product_id')};
  }

  /// Units of [productId] in stock.
  Future<int> inStockCount(String productId) async => (await db.customSelect(
          "SELECT COUNT(*) AS n FROM imei_units WHERE product_id = ? AND deleted_at IS NULL AND status = 'in_stock'",
          variables: [Variable.withString(productId)]).getSingle())
      .read<int>('n');

  /// Phones of [productId] that left the stock without an IMEI event since
  /// its first unit was recorded: a sale on a register still on 1.1.8 or
  /// while the store was no phone shop, a write-off, correction or count
  /// without an IMEI (a receipt reversal of phones without IMEIs is not
  /// counted: those were phones without an IMEI). Each of them may have
  /// been a phone whose unit is still shown in stock.
  Future<double> leftWithoutImei(String productId) async => (await db.customSelect(
          'SELECT COALESCE(SUM(max(0, -m.qty - (SELECT COUNT(*) FROM imei_events e '
          'WHERE e.movement_id = m.id AND e.qty < 0 AND e.deleted_at IS NULL))), 0.0) AS n '
          'FROM stock_movements m WHERE m.product_id = ?1 AND m.qty < 0 AND m.deleted_at IS NULL '
          "AND COALESCE(m.ref_type, '') <> 'receipt' "
          'AND m.created_at >= (SELECT MIN(u.created_at) FROM imei_units u WHERE u.product_id = ?1)',
          variables: [Variable.withString(productId)]).getSingle())
      .read<double>('n');

  /// Live events of document [docId] of [docType] with [kind], in line and
  /// unit order.
  Future<List<ImeiEvent>> eventsOfDoc(String docType, String docId, String kind) => (db.select(db.imeiEvents)
        ..where((e) => e.docType.equals(docType) & e.docId.equals(docId) & e.kind.equals(kind) & e.deletedAt.isNull())
        ..orderBy([(e) => OrderingTerm.asc(e.docLineId), (e) => OrderingTerm.asc(e.sortOrder)]))
      .get();

  /// The unit sold on each sale line of [saleId] (sale line id → unit id).
  Future<Map<String, String>> soldUnitsOfSale(String saleId) async => {
        for (final e in await eventsOfDoc(ImeiDocType.sales, saleId, ImeiEventKind.sale)) e.docLineId: e.serialUnitId,
      };

  /// The units received on each line of receipt [receiptId] (receipt line
  /// id → events in scan order).
  Future<Map<String, List<ImeiEvent>>> receivedUnitsOfReceipt(String receiptId) async {
    final out = <String, List<ImeiEvent>>{};
    for (final e in await eventsOfDoc(ImeiDocType.goodsReceipts, receiptId, ImeiEventKind.receipt)) {
      out.putIfAbsent(e.docLineId, () => []).add(e);
    }
    return out;
  }
}
