// IMEI checks of the documents that move phones (M06 owns the IMEI tables;
// the posters of M07 goods receipts, M08 sales / voids and M09 returns call
// these from their `load`, inside the posting transaction, and add the
// effects [ImeiEffects] to their plans). Every refusal is a
// `BusinessException` with a registry code.
import 'package:drift/drift.dart';

import '../../../../core/db/database.dart';
import '../../../../core/db/imei_state.dart';
import '../../../../core/registries/error_codes.g.dart';
import '../../../../domain/errors.dart';
import '../../../../l10n/l10n.dart';
import 'imei_ledger.dart';
import 'imei_number.dart';
import 'imei_rules.dart';

/// A unit a document line moves: an existing unit, or one to create with
/// the event ([draft]).
class ImeiLineUnit {
  const ImeiLineUnit(this.unitId, this.numbers, {this.draft});
  final String unitId;
  final ImeiPair numbers;
  final ImeiUnitDraft? draft;
}

// ------------------------------------------------------------------ receipt

/// One line of a goods receipt as the IMEI check sees it.
typedef ImeiReceiptLine = ({String productId, double qty, int unitCost, List<ImeiPair> imeis});

/// The units of each receipt line (empty: no IMEIs) and the movement id of
/// each line with units (null when the product's stock is not tracked: no
/// movement is written).
class ImeiReceiptPlan {
  const ImeiReceiptPlan(this.units, this.movementIds);
  final List<List<ImeiLineUnit>> units;
  final List<String?> movementIds;
  bool get isEmpty => units.every((u) => u.isEmpty);
}

/// Checks the IMEIs of a goods receipt [lines] of [receiptId]: as many as
/// the line quantity (`units_count_mismatch`), each a valid IMEI, IMEI 2 ≠
/// IMEI 1 (`imei_invalid`), no number twice in the receipt and none of a
/// unit of the same product that is in stock (`serial_duplicate`). A unit
/// that was in stock before and left (sold, written off) is received again
/// under its id. Lines without IMEIs pass (phones may get them later).
Future<ImeiReceiptPlan> checkImeiReceipt(AppDatabase db, String receiptId, List<ImeiReceiptLine> lines,
    {required Map<String, Product> products}) async {
  final ledger = ImeiLedger(db);
  final seen = <String>{};
  final units = <List<ImeiLineUnit>>[];
  final movements = <String?>[];
  for (final l in lines) {
    if (l.imeis.isEmpty) {
      units.add(const []);
      movements.add(null);
      continue;
    }
    final product = products[l.productId]!;
    final name = product.name;
    if (l.imeis.length != l.qty) {
      throw BusinessException(L.current.errImeiCountMismatch(name, '${l.imeis.length}', _qty(l.qty)),
          code: ErrorCodes.unitsCountMismatch);
    }
    final out = <ImeiLineUnit>[];
    for (final raw in l.imeis) {
      final pair = ImeiNumber.parsePair(raw.imei1, raw.imei2);
      for (final k in pair.keys) {
        if (!seen.add(k)) throw BusinessException(L.current.errImeiRepeated(k), code: ErrorCodes.serialDuplicate);
      }
      final u1 = await ledger.unitOf(l.productId, [pair.imei1]);
      final u2 = pair.imei2 == null ? null : await ledger.unitOf(l.productId, [pair.imei2!]);
      if (u1 != null && u2 != null && u1.id != u2.id) {
        throw BusinessException(L.current.errImeiDuplicate(pair.imei2!), code: ErrorCodes.serialDuplicate);
      }
      final unit = u1 ?? u2;
      if (unit != null && unit.status == ImeiStatus.inStock) {
        throw BusinessException(L.current.errImeiDuplicate(unit.serialNo), code: ErrorCodes.serialDuplicate);
      }
      out.add(unit != null
          ? ImeiLineUnit(unit.id, pair)
          : ImeiLineUnit(imeiUnitId(l.productId, pair.imei1), pair,
              draft: ImeiUnitDraft(
                  productId: l.productId, numbers: pair, unitCost: l.unitCost, firstReceiptDocId: receiptId)));
    }
    units.add(out);
    movements.add(product.trackStock ? newId() : null);
  }
  return ImeiReceiptPlan(units, movements);
}

/// The units of each line of receipt [receiptId] (receipt line id → unit
/// ids in scan order), checked for its reversal: every unit must be in
/// stock, else the reversal is refused (`serial_already_sold`).
Future<Map<String, List<String>>> checkImeiReceiptReversal(AppDatabase db, String receiptId) async {
  final ledger = ImeiLedger(db);
  final out = <String, List<String>>{};
  for (final e in (await ledger.receivedUnitsOfReceipt(receiptId)).entries) {
    for (final ev in e.value) {
      final u = await ledger.unitById(ev.unitId);
      if (u == null) continue;
      if (u.status != ImeiStatus.inStock) {
        throw BusinessException(L.current.errImeiReverseNotInStock(u.serialNo), code: ErrorCodes.serialAlreadySold);
      }
      out.putIfAbsent(e.key, () => []).add(u.id);
    }
  }
  return out;
}

// --------------------------------------------------------------------- sale

/// One sale line as the IMEI check sees it.
typedef ImeiSaleLine = ({String productId, double qty, String? imei, bool skipped});

/// The unit of each sale line (null: none), the movement id of each product
/// that has a unit line (null when its stock is not tracked: no movement),
/// and the lines whose «Без IMEI» is audited.
class ImeiSalePlan {
  const ImeiSalePlan(this.units, this.movementIds, this.skipped);
  final List<ImeiLineUnit?> units;
  final Map<String, String?> movementIds;
  final List<int> skipped;
  bool get isEmpty => units.every((u) => u == null) && skipped.isEmpty;

  /// The unit of sale line [i] (null: none, also for a plan without lines).
  ImeiLineUnit? unitAt(int i) => i < units.length ? units[i] : null;
}

/// Checks the IMEIs of a sale: a line with an IMEI is one phone (qty 1,
/// `units_count_mismatch`), a valid IMEI, not twice in the sale
/// (`serial_duplicate`), a unit of the line's product that is in stock and
/// not blocked (`serial_already_sold`, `serial_not_in_stock`,
/// `serial_state`). An IMEI the product has no unit for is a phone that
/// was in stock before IMEIs were recorded: it is registered with the sale
/// (`legacy_manual`) while the product has stock without IMEIs
/// (`serial_not_in_stock` otherwise). In a phone shop ([phoneShop]) a
/// product with units cannot be sold without an IMEI (`serial_required`,
/// [ImeiRules.atSale]).
Future<ImeiSalePlan> checkImeiSale(AppDatabase db, List<ImeiSaleLine> lines,
    {required Map<String, Product> products, required bool phoneShop}) async {
  final ledger = ImeiLedger(db);
  final tracked = await ledger.trackedProducts(lines.map((l) => l.productId));
  final globalNegative = await db.getSetting('allow_negative_stock') == '1';
  final seenKeys = <String>{}, seenUnits = <String>{};
  final legacyCount = <String, int>{};
  final units = <ImeiLineUnit?>[];
  final skipped = <int>[];
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    final p = products[l.productId]!;
    final raw = l.imei == null ? '' : ImeiNumber.strip(l.imei!);
    if (raw.isEmpty) {
      final prompt = ImeiRules.atSale(phoneShop: phoneShop, tracked: tracked.contains(p.id), looksLikePhone: false);
      if (prompt == ImeiPrompt.required) {
        throw BusinessException(L.current.errImeiRequired(p.name), code: ErrorCodes.serialRequired);
      }
      if (l.skipped) skipped.add(i);
      units.add(null);
      continue;
    }
    final key = ImeiNumber.parse(raw);
    if ((l.qty - 1).abs() > 1e-9) {
      throw BusinessException(L.current.errImeiOneUnitPerLine, code: ErrorCodes.unitsCountMismatch);
    }
    if (!seenKeys.add(key)) throw BusinessException(L.current.errImeiRepeated(key), code: ErrorCodes.serialDuplicate);
    final unit = await ledger.unitOf(p.id, [key]);
    if (unit != null) {
      if (!seenUnits.add(unit.id)) {
        throw BusinessException(L.current.errImeiRepeated(key), code: ErrorCodes.serialDuplicate);
      }
      if (unit.isBlocked) throw BusinessException(L.current.errImeiBlocked(key), code: ErrorCodes.serialState);
      if (unit.status == ImeiStatus.sold) {
        throw BusinessException(L.current.errImeiSold(key), code: ErrorCodes.serialAlreadySold);
      }
      if (unit.status != ImeiStatus.inStock) {
        throw BusinessException(L.current.errImeiNotInStock(key), code: ErrorCodes.serialNotInStock);
      }
      units.add(ImeiLineUnit(unit.id, ImeiPair(unit.serialNo, unit.serialNo2)));
      continue;
    }
    // A phone in stock from before IMEIs were recorded for it.
    final need = (legacyCount[p.id] ?? 0) + 1;
    if (p.trackStock && !p.allowNegativeStock && !globalNegative) {
      final untracked = p.stockQty - await ledger.inStockCount(p.id);
      if (untracked < need - 1e-9) {
        throw BusinessException(L.current.errImeiNoUntracked(p.name, key), code: ErrorCodes.serialNotInStock);
      }
    }
    legacyCount[p.id] = need;
    final pair = ImeiPair(key);
    units.add(ImeiLineUnit(imeiUnitId(p.id, key), pair,
        draft: ImeiUnitDraft(productId: p.id, numbers: pair, unitCost: p.costPrice)));
  }
  final movements = <String, String?>{
    for (var i = 0; i < lines.length; i++)
      if (units[i] != null) lines[i].productId: products[lines[i].productId]!.trackStock ? newId() : null,
  };
  return ImeiSalePlan(units, movements, skipped);
}

/// The event that registers a phone from before IMEIs (a unit with a
/// [ImeiLineUnit.draft] at sale): `inventory` +1 of doc type
/// `legacy_manual`, doc id = line id = the unit id.
ImeiEventSpec legacyAddEvent(ImeiLineUnit u, {required DateTime at, String? userId}) => ImeiEventSpec(
      unitId: u.unitId,
      kind: ImeiEventKind.inventory,
      qty: 1,
      docType: ImeiDocType.legacyManual,
      docId: u.unitId,
      docLineId: u.unitId,
      effectAt: at,
      userId: userId,
      create: u.draft,
    );

// ------------------------------------------------------- void and return

/// The unit sold on each line of sale [saleId] (sale line id → unit id),
/// with a new movement id for the line's stock movement back (null when the
/// product's stock is not tracked). For its void and returns.
Future<Map<String, ({String unitId, String? movementId})>> imeiUnitsOfSale(AppDatabase db, String saleId) async {
  final sold = await ImeiLedger(db).soldUnitsOfSale(saleId);
  if (sold.isEmpty) return const {};
  final rows = await db.customSelect(
      'SELECT si.id, p.track_stock FROM sale_items si JOIN products p ON p.id = si.product_id '
      'WHERE si.id IN (${List.filled(sold.length, '?').join(', ')})',
      variables: [for (final id in sold.keys) Variable.withString(id)]).get();
  final track = {for (final r in rows) r.read<String>('id'): r.read<int>('track_stock') == 1};
  return {
    for (final e in sold.entries) e.key: (unitId: e.value, movementId: (track[e.key] ?? true) ? newId() : null),
  };
}

String _qty(double q) => q == q.roundToDouble() ? '${q.toInt()}' : '$q';
