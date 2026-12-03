// The stock cache of v8 (DATABASE_SCHEMA §3.4.1–§3.4.2, INVENTORY_LOGIC §2,
// ПР-ИЛ-01/02/03/19/23; E5 G4): SQL over [LegacySql], shared by the stock
// writer (StockService of M06), the cache recomputation of sync
// (SyncAggregates), the migration (M5, M10) and OrgFactory/DemoSeeder.
//
//  * `stock_balances` per (warehouse, variant, batch) = Σ `stock_movements`:
//    `qty_on_hand` = Qty.round(Σ qty), `value` = Σ `cost_amount`;
//  * `avg_cost` = `qty_on_hand > 0 AND value > 0` ? round(value / qty) : the
//    variant's `last_cost` (the v7 `cost_price` after the migration, the
//    last receipt cost afterwards; OQ-E5-75);
//  * `last_receipt_cost` = `unit_cost` of the last `receipt` of the key.
// The commutative sum keeps every register equal after an exchange (DB
// §3.4.2 «Почему „по сумме“»).
import 'migration/legacy_v7/legacy_sql.dart';

/// Movement types of the v8 journal that change only the value (`qty = 0`):
/// not shown in the 1.x stock journals (E5 G4).
const valueOnlyMovementTypes = ['cost_adjustment', 'cost_adjustment_reversal'];

/// SQL of the average cost of a key from its quantity, value and the
/// variant's last cost (expressions).
String stockAvgCostSql(String qty, String value, String lastCost) =>
    'CASE WHEN $qty > 0 AND $value > 0 THEN CAST(ROUND($value * 1.0 / $qty) AS INTEGER) ELSE IFNULL($lastCost, 0) END';

/// Dart twin of [stockAvgCostSql].
int stockAvgCost(double qty, int value, int lastCost) => qty > 0 && value > 0 ? (value / qty).round() : lastCost;

/// `ROUND(x, 3)` of a quantity (Qty.round of lib/core/money.dart).
double stockQtyRound(double v) => (v * 1000).round() / 1000;

/// The register's warehouse and its branch: the warehouse of the register
/// bound to this device (`device_settings.register_id`), else the sales
/// floor of the main branch. Null when the file has no organization yet.
Future<({String warehouseId, String? branchId})?> currentStockWarehouse(LegacySql db) async {
  final reg = await db.select(
      'SELECT w.id AS w, w.branch_id AS b FROM device_settings d JOIN registers r ON r.id = d.value '
      "JOIN warehouses w ON w.id = r.warehouse_id WHERE d.key = 'register_id' AND w.deleted_at IS NULL LIMIT 1");
  if (reg.isNotEmpty) return (warehouseId: reg.first['w']! as String, branchId: reg.first['b'] as String?);
  final main = await db.select(
      "SELECT w.id AS w, w.branch_id AS b FROM warehouses w JOIN branches br ON br.id = w.branch_id "
      "WHERE w.type = 'sales_floor' AND w.deleted_at IS NULL AND br.deleted_at IS NULL "
      "ORDER BY br.code <> 'MAIN', br.sort_order, br.created_at, w.sort_order, w.created_at, w.id LIMIT 1");
  if (main.isEmpty) return null;
  return (warehouseId: main.first['w']! as String, branchId: main.first['b'] as String?);
}

/// One `stock_balances` row whose stored values differ from the journal.
final class StockBalanceMismatch {
  const StockBalanceMismatch(this.key, this.column, this.cached, this.derived);

  /// `<warehouse>|<variant>|<batch_key>`.
  final String key;
  final String column;
  final Object? cached;
  final Object? derived;

  @override
  String toString() => 'stock_balances.$column[$key]: cached=$cached derived=$derived';
}

String _in(String column, int n) => '$column IN (${List.filled(n, '?').join(', ')})';

/// The derived rows of `stock_balances` (all keys, or the keys of
/// [variantIds]).
String _derivedSql(String where) => 'SELECT m.warehouse_id AS warehouse_id, m.variant_id AS variant_id, '
    "IFNULL(m.batch_id, '') AS batch_key, MIN(m.product_id) AS product_id, ROUND(TOTAL(m.qty), 3) AS qty, "
    'CAST(TOTAL(m.cost_amount) AS INTEGER) AS value, MAX(m.effect_date) AS last_at, '
    "(SELECT r.unit_cost FROM stock_movements r WHERE r.warehouse_id = m.warehouse_id AND r.variant_id = m.variant_id "
    "AND IFNULL(r.batch_id, '') = IFNULL(m.batch_id, '') AND r.type = 'receipt' AND r.deleted_at IS NULL "
    'ORDER BY r.effect_date DESC, r.created_at DESC, r.id DESC LIMIT 1) AS last_receipt_cost, '
    '(SELECT v.last_cost FROM product_variants v WHERE v.id = m.variant_id) AS last_cost '
    "FROM stock_movements m WHERE m.deleted_at IS NULL$where GROUP BY m.warehouse_id, m.variant_id, IFNULL(m.batch_id, '')";

/// Rebuilds `stock_balances` from the journal for [variantIds] (every key
/// when null). Keys without live movements lose their row.
Future<void> recomputeStockBalances(LegacySql db, {Iterable<String>? variantIds, required int nowS}) async {
  final ids = variantIds?.toSet().toList();
  for (var i = 0; i < (ids?.length ?? 1); i += 500) {
    final part = ids?.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
    if (part != null && part.isEmpty) continue;
    final args = part ?? const <String>[];
    await db.exec('DELETE FROM stock_balances${part == null ? '' : ' WHERE ${_in('variant_id', part.length)}'}', args);
    await db.exec(
        'INSERT INTO stock_balances (warehouse_id, variant_id, batch_key, product_id, qty_on_hand, qty_reserved, '
        'value, avg_cost, last_receipt_cost, last_movement_at, recomputed_at) SELECT warehouse_id, variant_id, '
        'batch_key, product_id, qty, 0, value, ${stockAvgCostSql('qty', 'value', 'last_cost')}, last_receipt_cost, '
        'last_at, ? FROM (${_derivedSql(part == null ? '' : ' AND ${_in('m.variant_id', part.length)}')})',
        [nowS, ...args]);
  }
}

/// Every `stock_balances` key whose quantity or value differs from the
/// journal (V18, DB §8.5): missing rows, extra rows, other values.
Future<List<StockBalanceMismatch>> stockBalanceMismatches(LegacySql db, {Iterable<String>? variantIds}) async {
  final ids = variantIds?.toSet().toList();
  final out = <StockBalanceMismatch>[];
  for (var i = 0; i < (ids?.length ?? 1); i += 500) {
    final part = ids?.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
    if (part != null && part.isEmpty) continue;
    final args = part ?? const <String>[];
    final whereD = part == null ? '' : ' AND ${_in('m.variant_id', part.length)}';
    final whereB = part == null ? '' : ' WHERE ${_in('b.variant_id', part.length)}';
    final rows = await db.select(
        'SELECT d.warehouse_id AS w, d.variant_id AS v, d.batch_key AS k, d.qty AS dq, d.value AS dv, '
        'b.qty_on_hand AS bq, b.value AS bv FROM (${_derivedSql(whereD)}) d LEFT JOIN stock_balances b '
        'ON b.warehouse_id = d.warehouse_id AND b.variant_id = d.variant_id AND b.batch_key = d.batch_key '
        'UNION ALL SELECT b.warehouse_id, b.variant_id, b.batch_key, NULL, NULL, b.qty_on_hand, b.value '
        'FROM stock_balances b$whereB${whereB.isEmpty ? ' WHERE' : ' AND'} NOT EXISTS (SELECT 1 FROM stock_movements m '
        "WHERE m.deleted_at IS NULL AND m.warehouse_id = b.warehouse_id AND m.variant_id = b.variant_id "
        "AND IFNULL(m.batch_id, '') = b.batch_key) AND (b.qty_on_hand <> 0 OR b.value <> 0) ORDER BY 1, 2, 3",
        [...args, ...args]);
    for (final r in rows) {
      final key = '${r['w']}|${r['v']}|${r['k']}';
      final dq = (r['dq'] as num?)?.toDouble() ?? 0, bq = (r['bq'] as num?)?.toDouble();
      final dv = (r['dv'] as num?)?.toInt() ?? 0, bv = (r['bv'] as num?)?.toInt();
      if (bq == null || (bq - dq).abs() > 1e-6) out.add(StockBalanceMismatch(key, 'qty_on_hand', bq, dq));
      if (bv == null || bv != dv) out.add(StockBalanceMismatch(key, 'value', bv, dv));
    }
  }
  return out;
}

/// Applies one movement to its `stock_balances` key in the writer's
/// transaction (DB §3.4.2 «Пишет: StockService (инкрементально)»).
Future<void> applyStockBalance(LegacySql db,
    {required String warehouseId,
    required String variantId,
    String batchKey = '',
    required String productId,
    required double qty,
    required int costAmount,
    required bool receipt,
    required int unitCost,
    required int effectS,
    required int nowS}) async {
  final cur = await db.select(
      'SELECT qty_on_hand AS q, value AS v, last_receipt_cost AS r, last_movement_at AS t FROM stock_balances '
      'WHERE warehouse_id = ? AND variant_id = ? AND batch_key = ?',
      [warehouseId, variantId, batchKey]);
  final lc = await db.select('SELECT last_cost AS c FROM product_variants WHERE id = ?', [variantId]);
  final lastCost = lc.isEmpty ? 0 : ((lc.first['c'] as num?)?.toInt() ?? 0);
  final q = stockQtyRound((cur.isEmpty ? 0.0 : (cur.first['q'] as num).toDouble()) + qty);
  final v = (cur.isEmpty ? 0 : (cur.first['v'] as num).toInt()) + costAmount;
  // `last_receipt_cost` follows the rule of the recomputation ([_derivedSql]):
  // the newest live receipt of the key by (`effect_date`, `created_at`, `id`).
  // Before, it was the cost of the receipt written last. The rules disagreed
  // when two receipts of one key fell in the same second: `created_at` has
  // seconds, and UUID v7 ids are random within a millisecond. A recomputation
  // then picked another cost than the incremental cache. Registers applying
  // synced receipts in another order disagreed too, and a backdated receipt
  // replaced a newer one. The movement row is already written (StockService
  // `_write`).
  final lastReceipt = receipt
      ? (await _lastReceiptCost(db, warehouseId, variantId, batchKey) ?? unitCost)
      : (cur.isEmpty ? null : (cur.first['r'] as num?)?.toInt());
  final prevAt = cur.isEmpty ? null : (cur.first['t'] as num?)?.toInt();
  final at = prevAt == null || effectS > prevAt ? effectS : prevAt;
  await db.exec(
      'INSERT OR REPLACE INTO stock_balances (warehouse_id, variant_id, batch_key, product_id, qty_on_hand, '
      'qty_reserved, value, avg_cost, last_receipt_cost, last_movement_at, recomputed_at) VALUES '
      '(?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?)',
      [warehouseId, variantId, batchKey, productId, q, v, stockAvgCost(q, v, lastCost), lastReceipt, at, nowS]);
}

/// `unit_cost` of the newest live receipt of a key: the same choice as the
/// `last_receipt_cost` subquery of [_derivedSql].
Future<int?> _lastReceiptCost(LegacySql db, String warehouseId, String variantId, String batchKey) async {
  final r = await db.select(
      "SELECT r.unit_cost AS c FROM stock_movements r WHERE r.warehouse_id = ? AND r.variant_id = ? "
      "AND IFNULL(r.batch_id, '') = ? AND r.type = 'receipt' AND r.deleted_at IS NULL "
      'ORDER BY r.effect_date DESC, r.created_at DESC, r.id DESC LIMIT 1',
      [warehouseId, variantId, batchKey]);
  return r.isEmpty ? null : (r.first['c'] as num?)?.toInt();
}

/// Recomputes `avg_cost` of every key of [variantId] from its quantity,
/// value and the variant's `last_cost` (after a receipt or a change of the
/// last cost; the writer stays incremental, DB §3.4.2).
Future<void> refreshStockAvgCost(LegacySql db, String variantId, {required int nowS}) => db.exec(
    'UPDATE stock_balances SET avg_cost = ${stockAvgCostSql('qty_on_hand', 'value', '(SELECT v.last_cost FROM product_variants v WHERE v.id = stock_balances.variant_id)')}, '
    'recomputed_at = ? WHERE variant_id = ?',
    [nowS, variantId]);

/// The stock of [variantId] in [warehouseId] (quantity and value; zeros
/// without a balance row).
Future<({double qty, int value, int avgCost})> stockBalanceOf(LegacySql db, String warehouseId, String variantId,
    {String batchKey = ''}) async {
  final r = await db.select(
      'SELECT qty_on_hand AS q, value AS v, avg_cost AS a FROM stock_balances WHERE warehouse_id = ? AND variant_id = ? '
      'AND batch_key = ?',
      [warehouseId, variantId, batchKey]);
  if (r.isNotEmpty) {
    return (
      qty: (r.first['q'] as num).toDouble(),
      value: (r.first['v'] as num).toInt(),
      avgCost: (r.first['a'] as num).toInt(),
    );
  }
  final lc = await db.select('SELECT last_cost AS c FROM product_variants WHERE id = ?', [variantId]);
  return (qty: 0.0, value: 0, avgCost: lc.isEmpty ? 0 : ((lc.first['c'] as num?)?.toInt() ?? 0));
}

/// The receipt statistics of a variant (DB §3.3.5 `last_cost`,
/// `last_receipt_at`: stat columns of the stock writer, DB §4.7 п. 2).
Future<void> setVariantReceiptStats(LegacySql db, String variantId, {required int unitCost, required int atS}) =>
    db.exec('UPDATE product_variants SET last_cost = ?, last_receipt_at = ? WHERE id = ?', [unitCost, atS, variantId]);

/// The last cost of a variant (the cost field of the product card, E5 G4).
Future<void> setVariantLastCost(LegacySql db, String variantId, int unitCost) =>
    db.exec('UPDATE product_variants SET last_cost = ? WHERE id = ?', [unitCost, variantId]);

/// A posted one-line `cost_adjustments` document of reason `manual` (DB
/// §3.4.13): the header and its line. The movement is the stock writer's
/// (StockService of M06, the writer of the stock effects; the document
/// table is M15's, written here in core like the other stock caches,
/// OQ-E5-82).
Future<void> insertManualCostAdjustment(LegacySql db,
    {required String id,
    required String itemId,
    required int number,
    required String? deviceCode,
    required String? branchId,
    required String warehouseId,
    required int atS,
    required String businessDate,
    required String? userId,
    required String currencyCode,
    required String variantId,
    required double qtyBasis,
    required int valueBefore,
    required int targetUnitCost,
    required int amount}) async {
  await db.exec(
      'INSERT INTO cost_adjustments (id, created_at, updated_at, number, device_code, branch_id, doc_date, business_date, '
      "status, posted_at, posted_by, created_by, currency_code, reason_code, warehouse_id, total_amount) VALUES "
      "(?, ?, ?, ?, ?, ?, ?, ?, 'posted', ?, ?, ?, ?, 'manual', ?, ?)",
      [id, atS, atS, number, deviceCode, branchId, atS, businessDate, atS, userId, userId, currencyCode, warehouseId, amount]);
  await db.exec(
      'INSERT INTO cost_adjustment_items (id, created_at, updated_at, cost_adjustment_id, line_no, warehouse_id, '
      'variant_id, product_id, qty_basis, value_before, target_unit_cost, amount) VALUES (?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?, ?)',
      [itemId, atS, atS, id, warehouseId, variantId, variantId, qtyBasis, valueBefore, targetUnitCost, amount]);
}
