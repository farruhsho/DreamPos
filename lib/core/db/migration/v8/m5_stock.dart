// Migration step M5 «Склад» (DB §4.4 M5, §3.4, §4.6 I-M3 … I-M5; INVENTORY_LOGIC
// ПР-ИЛ-19, §13.1, §14.3; E5_SCHEMA_FREEZE §2.4, §3 `products` /
// `stock_movements`, §5 `dp_writeoff_reason`, Р-28, Р-29; E5 G4).
//
//  1. the cache of v7 aligned with its journal: a `stock_fix` movement
//     (`doc_type = sync_opening`, id `dp_uuid5('v8:stock_fix:' || product)`)
//     for every tracked product whose ROUND(Σ qty, 3) differs from
//     `stock_qty` (usually none: v5 aligned the caches);
//  2. ONE rebuild of `stock_movements` in its final v8 shape: warehouse and
//     branch of the main branch, variant = product, `doc_type` / `doc_id`
//     from `ref_type` / `ref_id` (the warranty replacement by its legacy id),
//     `sale_void` for the stock back of a voided sale, `effect_date`,
//     `business_date` on the country offset, `cost_amount = ROUND(qty ×
//     unit_cost)`, `reason_code` of a write-off by `dp_writeoff_reason`;
//     `ref_type` / `ref_id` are not carried over (skipped on a v8 shape);
//  3. `stock_balances` recomputed from the journal (stock_store.dart);
//  4. the opening value document (`cost_adjustments`, reason
//     `migration_opening`, number 0): one line and one `cost_adjustment`
//     movement (`qty = 0`) per product whose value differs from
//     round(stock_qty × cost_price) — at ANY sign of the stock (ПР-ИЛ-19:
//     a negative stock of v7 keeps its negative value); the variant's
//     `last_cost` / `min_stock` from v7; the ONB-10 decision «track with
//     stock 0» (РВ-18 (1), OQ-E5-01);
//  5. ONE rebuild of `products` without the eight v7 columns (`sku`,
//     `barcode`, `price`, `wholesale_price`, `supplier_id` -> E5 G3 rows;
//     `stock_qty`, `cost_price`, `min_stock` -> `stock_balances`,
//     `product_variants`) and with the FK `unit -> units` (skipped on a v8
//     shape).
// Every derived row takes the time of its source row or `:seed_ts` (Р-28),
// so two registers of one shop derive the same rows. The movements the
// migration adds are listed in `_v8_added_mov` for I-M3a.
import '../../../ids/effect_key.dart' show v8MigrationId;
import '../../stock_store.dart';
import '../legacy_v7/legacy_normalize.dart' show legacySyncOpeningNote;
import '../legacy_v7/legacy_sql.dart';
import 'checks.dart' show CheckFinding;
import 'ddl.dart';
import 'inputs.dart';
import 'm3_access.dart' show hasTempTable;
import 'migration_v8.dart';
import 'report.dart';
import 'seed_names.dart';

/// `_v7_stats` (DB §4.4 M0): count and Σ qty of the v7 journal (I-M3).
const m5StatsSnapshot = M0Snapshot('_v7_stats', {
  'stock_movements': ['id', 'qty', 'deleted_at', 'ref_type'],
}, 'SELECT (SELECT COUNT(*) FROM stock_movements) AS mov_count, '
    '(SELECT ROUND(TOTAL(qty), 3) FROM stock_movements WHERE deleted_at IS NULL) AS mov_qty, '
    '(SELECT COUNT(*) FROM products WHERE deleted_at IS NULL) AS prod_live');

/// `_v7_mov_ids` (DB §4.4 M0): the ids of the v7 journal (I-M3, I-M3a).
const m5MovIdsSnapshot = M0Snapshot('_v7_mov_ids', {
  'stock_movements': ['id', 'ref_type'],
}, 'SELECT id FROM stock_movements');

/// `_v8_warranty_mov` (DB §4.4 M0): the legacy id of the stock movement of
/// a warranty replacement (`effectId('warranty_replacement', claim)`) ->
/// its claim.
const m5WarrantySnapshot = M0Snapshot('_v8_warranty_mov', {
  'stock_movements': ['ref_type'],
  'warranty_claims': ['id'],
}, "SELECT dp_uuid5('warranty_replacement:' || id) AS mov_id, id AS claim_id FROM warranty_claims");

/// The products this run values (temp table): the v7 stock, cost and
/// minimum, the effective tracking after the ONB-10 decision.
const m5ProductsTable = '_v8_m5_products';

/// The movements the migration adds (DB §4.4 M0; I-M3a): kind `stock_fix` |
/// `opening_value`.
const m5AddedTable = '_v8_added_mov';

/// The columns of a v8 movement in the order the inserts below write them.
const _movColumns = 'id, created_at, updated_at, deleted_at, doc_type, doc_id, doc_line_id, line_no, effect_date, '
    'business_date, type, warehouse_id, branch_id, variant_id, product_id, batch_id, serial_unit_id, qty, qty_after, '
    'unit_cost, cost_amount, cost_estimated, reason_code, reason, user_id';

Future<void> m5Stock(V8Run run) async {
  final db = run.db;
  final c = run.ctx;
  final snap = await hasTempTable(db, '_v7_products');

  await db.exec('DROP TABLE IF EXISTS temp.$m5ProductsTable');
  await db.exec('CREATE TEMP TABLE $m5ProductsTable (id TEXT PRIMARY KEY, stock_qty REAL NOT NULL, '
      'cost_price INTEGER NOT NULL, min_stock REAL NOT NULL, track INTEGER NOT NULL, zero INTEGER NOT NULL)');
  await db.exec('DROP TABLE IF EXISTS temp.$m5AddedTable');
  await db.exec('CREATE TEMP TABLE $m5AddedTable (id TEXT PRIMARY KEY, kind TEXT NOT NULL, variant_id TEXT NOT NULL, '
      'qty REAL NOT NULL, cost_amount INTEGER NOT NULL)');
  // the snapshots of M0 are plain tables: index the lookups of this step and
  // of its checks (a file of a year of sales has millions of movements)
  if (await hasTempTable(db, '_v7_mov_ids')) {
    await db.exec('CREATE UNIQUE INDEX IF NOT EXISTS temp.ux_v7_mov_ids ON _v7_mov_ids(id)');
  }
  if (await hasTempTable(db, '_v8_warranty_mov')) {
    await db.exec('CREATE INDEX IF NOT EXISTS temp.ix_v8_warranty_mov ON _v8_warranty_mov(mov_id)');
  }
  if (snap) {
    await db.exec('INSERT INTO $m5ProductsTable (id, stock_qty, cost_price, min_stock, track, zero) '
        'SELECT id, stock_qty, cost_price, min_stock, track_stock, 0 FROM _v7_products');
    await _trackWithZero(run);
  }

  // (2) ONE rebuild of the journal (DB §1.12 п. 2b), skipped on a v8 shape.
  if ((await legacyColumnNames(db, 'stock_movements')).contains('ref_type')) {
    final warranty = await hasTempTable(db, '_v8_warranty_mov');
    final isWarranty = warranty ? 'w.mov_id IS NOT NULL' : '0';
    await db.exec('DROP TABLE IF EXISTS stock_movements_v8');
    await db.exec(v8StockMovementsDdl);
    await db.exec(
        'INSERT INTO stock_movements_v8 ($_movColumns) SELECT m.id, m.created_at, m.updated_at, m.deleted_at, '
        "CASE WHEN $isWarranty THEN 'warranty_claims' "
        "WHEN m.ref_type = 'receipt' THEN 'goods_receipts' "
        "WHEN m.ref_type = 'purchase' THEN 'purchase_orders' "
        "WHEN m.ref_type IN ('sale', 'void') THEN 'sales' "
        "WHEN m.ref_type = 'return' THEN 'returns' "
        "WHEN m.ref_type = 'count' THEN 'inventory_counts' "
        "WHEN m.ref_type = 'sync' THEN 'sync_opening' "
        "ELSE 'legacy_manual' END, "
        'CASE WHEN $isWarranty THEN ${warranty ? 'w.claim_id' : 'NULL'} '
        "WHEN m.ref_type IN ('receipt', 'purchase', 'sale', 'void', 'return', 'count') THEN m.ref_id ELSE NULL END, "
        'NULL, NULL, m.created_at, date(m.created_at + ?, \'unixepoch\'), '
        "CASE WHEN m.type = 'return' AND m.ref_type = 'void' THEN 'sale_void' ELSE m.type END, "
        '?, ?, m.product_id, m.product_id, NULL, NULL, m.qty, m.qty_after, m.unit_cost, '
        'CAST(ROUND(m.qty * m.unit_cost) AS INTEGER), 0, '
        "CASE WHEN $isWarranty THEN 'warranty_replacement' WHEN m.type = 'writeoff' THEN dp_writeoff_reason(m.reason) "
        'ELSE NULL END, m.reason, m.user_id FROM stock_movements m'
        '${warranty ? ' LEFT JOIN _v8_warranty_mov w ON w.mov_id = m.id' : ''}',
        [c.tzOffsetS, c.wh, c.branch]);
    await db.exec('DROP TABLE stock_movements');
    await db.exec('ALTER TABLE stock_movements_v8 RENAME TO stock_movements');
  }
  for (final sql in v8StockMovementsIndexes) {
    await db.exec(sql);
  }

  if (snap) {
    // (1) the cache of v7 aligned with its journal (one row per product with
    // a difference; the decision «track with 0» aligns to 0).
    await db.exec(
        'INSERT INTO stock_movements ($_movColumns) SELECT dp_uuid5(\'v8:stock_fix:\' || p.id), pr.updated_at, '
        "pr.updated_at, NULL, 'sync_opening', NULL, NULL, NULL, pr.updated_at, date(pr.updated_at + ?, 'unixepoch'), "
        "'adjustment', ?, ?, p.id, p.id, NULL, NULL, ROUND(p.stock_qty - IFNULL(s.q, 0), 3), p.stock_qty, p.cost_price, "
        'CAST(ROUND(ROUND(p.stock_qty - IFNULL(s.q, 0), 3) * p.cost_price) AS INTEGER), 0, NULL, ?, NULL '
        'FROM $m5ProductsTable p JOIN products pr ON pr.id = p.id LEFT JOIN (SELECT product_id, '
        'ROUND(TOTAL(qty), 3) AS q FROM stock_movements WHERE deleted_at IS NULL GROUP BY product_id) s '
        'ON s.product_id = p.id WHERE p.track = 1 AND ABS(p.stock_qty - IFNULL(s.q, 0)) > 0.0005 ORDER BY p.id',
        [c.tzOffsetS, c.wh, c.branch, legacySyncOpeningNote]);
    await db.exec("INSERT INTO $m5AddedTable (id, kind, variant_id, qty, cost_amount) SELECT m.id, 'stock_fix', "
        'm.variant_id, m.qty, m.cost_amount FROM stock_movements m JOIN $m5ProductsTable p '
        "ON m.id = dp_uuid5('v8:stock_fix:' || p.id)");
    final fixes = await db.select("SELECT COUNT(*) AS n FROM $m5AddedTable WHERE kind = 'stock_fix'");
    final nFix = (fixes.first['n']! as num).toInt();
    run.report.counts['stock_fix'] = nFix;
    if (nFix > 0) run.report.stock.add(ReportItem('stock_fix', {'products': nFix}));

    // the receipt statistics and the minimum of the variant (DB §3.3.5):
    // stat / user columns, the row version stays (Р-28)
    await db.exec('UPDATE product_variants SET last_cost = (SELECT p.cost_price FROM $m5ProductsTable p '
        'WHERE p.id = product_variants.id), min_stock = (SELECT p.min_stock FROM $m5ProductsTable p '
        'WHERE p.id = product_variants.id) WHERE id IN (SELECT id FROM $m5ProductsTable)');
  }

  // (3) the cache of the whole file from its journal.
  await recomputeStockBalances(db, nowS: c.nowS);

  if (snap) {
    await _openingValue(run);
    final neg = await db.select(
        'SELECT COUNT(*) AS n FROM stock_balances WHERE qty_on_hand < 0 AND value < 0 AND variant_id IN '
        '(SELECT id FROM $m5ProductsTable)');
    final nNeg = (neg.first['n']! as num).toInt();
    if (nNeg > 0) run.report.stock.add(ReportItem('negative_stock_value', {'products': nNeg}));
  }

  // (5) ONE rebuild of `products` in its final v8 shape (DB §1.12 п. 2b).
  if ((await legacyColumnNames(db, 'products')).contains('stock_qty')) {
    await db.exec('DROP TABLE IF EXISTS products_v8');
    await db.exec(v8ProductsDdl);
    final cols = [for (final c in await db.select('PRAGMA table_info("products_v8")')) '"${c['name']}"'].join(', ');
    await db.exec('INSERT INTO products_v8 ($cols) SELECT $cols FROM products');
    await db.exec('DROP TABLE products');
    await db.exec('ALTER TABLE products_v8 RENAME TO products');
  }
  for (final sql in v8ProductsIndexes) {
    await db.exec(sql);
  }
}

/// ONB-10 «track with stock 0» (РВ-18 (1), OQ-E5-01): goods without stock
/// tracking whose decision is [TrackStockZeroDecision.trackWithZero] become
/// tracked with a stock of 0 (a `stock_fix` to 0 when their journal holds a
/// quantity, the value 0). The default keeps them untracked (M4).
Future<void> _trackWithZero(V8Run run) async {
  final db = run.db;
  final d = run.inputs.decisions;
  final untracked = await db.select('SELECT p.id AS id FROM products p JOIN $m5ProductsTable m ON m.id = p.id '
      "WHERE p.track_stock = 0 AND p.type = 'goods' ORDER BY p.id");
  var n = 0;
  for (final r in untracked) {
    final id = '${r['id']}';
    if ((d.trackStockZeroByProduct[id] ?? d.trackStockZero) != TrackStockZeroDecision.trackWithZero) continue;
    await db.exec('UPDATE products SET track_stock = 1 WHERE id = ?', [id]);
    await db.exec('UPDATE $m5ProductsTable SET track = 1, zero = 1, stock_qty = 0 WHERE id = ?', [id]);
    n++;
  }
  run.report.counts['products_tracked_with_zero'] = n;
  if (n > 0) run.report.stock.add(ReportItem('tracked_with_zero', {'count': n}));
}

/// (4) The opening value document (DB §4.4 M5 п. 4; ПР-ИЛ-19, §14.3).
Future<void> _openingValue(V8Run run) async {
  final db = run.db;
  final c = run.ctx;
  final docId = openingValueDocId(c.org);
  await db.exec('DROP TABLE IF EXISTS temp._v8_opening');
  await db.exec(
      'CREATE TEMP TABLE _v8_opening AS SELECT p.id AS id, ROW_NUMBER() OVER (ORDER BY p.id) AS line_no, '
      'IFNULL(b.q, 0) AS qty, IFNULL(b.v, 0) AS value_before, p.cost_price AS cost_price, '
      'CAST(ROUND(p.stock_qty * p.cost_price) AS INTEGER) - IFNULL(b.v, 0) AS delta FROM $m5ProductsTable p '
      'LEFT JOIN (SELECT variant_id, ROUND(TOTAL(qty_on_hand), 3) AS q, CAST(TOTAL(value) AS INTEGER) AS v '
      'FROM stock_balances GROUP BY variant_id) b ON b.variant_id = p.id '
      'WHERE CAST(ROUND(p.stock_qty * p.cost_price) AS INTEGER) - IFNULL(b.v, 0) <> 0');
  final sum = await db.select('SELECT COUNT(*) AS n, CAST(TOTAL(delta) AS INTEGER) AS s FROM _v8_opening');
  final lines = (sum.first['n']! as num).toInt();
  final total = (sum.first['s'] as num?)?.toInt() ?? 0;
  run.report.counts['opening_value_lines'] = lines;
  if (lines == 0) {
    await db.exec('DROP TABLE temp._v8_opening');
    return;
  }
  final ts = c.seedTs;
  final note = openingValueNotes[c.locale] ?? openingValueNotes['ru']!;
  await db.exec(
      'INSERT OR IGNORE INTO cost_adjustments (id, created_at, updated_at, number, device_code, register_id, branch_id, '
      'doc_date, business_date, status, posted_at, currency_code, note, reason_code, warehouse_id, total_amount) '
      "VALUES (?, ?, ?, 0, NULL, NULL, ?, ?, date(? + ?, 'unixepoch'), 'posted', ?, ?, ?, 'migration_opening', ?, ?)",
      [docId, ts, ts, c.branch, ts, ts, c.tzOffsetS, ts, c.currency, note, c.wh, total]);
  await db.exec(
      'INSERT OR IGNORE INTO cost_adjustment_items (id, created_at, updated_at, cost_adjustment_id, line_no, '
      'warehouse_id, variant_id, product_id, qty_basis, value_before, target_unit_cost, amount) '
      "SELECT dp_uuid5('v8:cost_adj_item:' || o.id), ?, ?, ?, o.line_no, ?, o.id, o.id, o.qty, o.value_before, "
      'o.cost_price, o.delta FROM _v8_opening o',
      [ts, ts, docId, c.wh]);
  await db.exec(
      'INSERT OR IGNORE INTO stock_movements ($_movColumns) SELECT dp_uuid5(\'v8:opening_value:\' || o.id), ?, ?, NULL, '
      "'cost_adjustments', ?, dp_uuid5('v8:cost_adj_item:' || o.id), o.line_no, ?, date(? + ?, 'unixepoch'), "
      "'cost_adjustment', ?, ?, o.id, o.id, NULL, NULL, 0, o.qty, 0, o.delta, 0, 'migration_opening', NULL, NULL "
      'FROM _v8_opening o',
      [ts, ts, docId, ts, ts, c.tzOffsetS, c.wh, c.branch]);
  await db.exec("INSERT INTO $m5AddedTable (id, kind, variant_id, qty, cost_amount) SELECT "
      "dp_uuid5('v8:opening_value:' || o.id), 'opening_value', o.id, 0, o.delta FROM _v8_opening o");
  run.report.stock.add(ReportItem('opening_value', {'lines': lines, 'amount': total}));
  // the cache of the opening movements (one key per product, the main
  // warehouse): value + delta, then the average (stock_store.dart formula)
  await db.exec(
      'INSERT OR IGNORE INTO stock_balances (warehouse_id, variant_id, batch_key, product_id, qty_on_hand, qty_reserved, '
      "value, avg_cost, last_receipt_cost, last_movement_at, recomputed_at) SELECT ?, o.id, '', o.id, 0, 0, 0, 0, NULL, ?, ? "
      'FROM _v8_opening o',
      [c.wh, ts, c.nowS]);
  await db.exec(
      'UPDATE stock_balances SET value = value + (SELECT o.delta FROM _v8_opening o WHERE o.id = stock_balances.variant_id), '
      'last_movement_at = MAX(IFNULL(last_movement_at, 0), ?), recomputed_at = ? '
      "WHERE warehouse_id = ? AND batch_key = '' AND variant_id IN (SELECT id FROM _v8_opening)",
      [ts, c.nowS, c.wh]);
  await db.exec(
      'UPDATE stock_balances SET avg_cost = ${stockAvgCostSql('qty_on_hand', 'value', '(SELECT v.last_cost FROM product_variants v WHERE v.id = stock_balances.variant_id)')} '
      "WHERE warehouse_id = ? AND batch_key = '' AND variant_id IN (SELECT id FROM _v8_opening)",
      [c.wh]);
  await db.exec('DROP TABLE temp._v8_opening');
}

/// Id of the opening value document of [org] (DB §4.2, §4.4 M5 п. 4).
String openingValueDocId(String org) => v8MigrationId('cost_adjustment:opening:$org');

// ------------------------------------------------------------ checks

Future<double> _num(LegacySql db, String sql, [List<Object?> args = const []]) async =>
    ((await db.select(sql, args)).first.values.first as num?)?.toDouble() ?? 0;

/// I-M3 (DB §4.6): the v7 journal is all there (count, Σ qty of the live
/// rows by the v7 ids); every movement has a warehouse, variant, doc type.
Future<List<CheckFinding>> iM3(LegacySql db) async {
  final out = <CheckFinding>[];
  if (await hasTempTable(db, '_v7_stats') && await hasTempTable(db, '_v7_mov_ids')) {
    final s = (await db.select('SELECT mov_count, mov_qty FROM _v7_stats')).first;
    final r = (await db.select('SELECT COUNT(*) AS n, ROUND(TOTAL(CASE WHEN m.deleted_at IS NULL THEN m.qty END), 3) AS q '
            'FROM _v7_mov_ids v JOIN stock_movements m ON m.id = v.id'))
        .first;
    final n = (r['n'] as num?)?.toDouble() ?? 0, q = (r['q'] as num?)?.toDouble() ?? 0;
    final wantN = (s['mov_count'] as num?)?.toDouble() ?? 0, wantQ = (s['mov_qty'] as num?)?.toDouble() ?? 0;
    if (n != wantN || (q - wantQ).abs() > 0.0005) {
      out.add(CheckFinding('I-M3', 'stock_movements', '', {'count': n, 'v7_count': wantN, 'qty': q, 'v7_qty': wantQ}));
    }
  }
  for (final r in await db.select("SELECT id FROM stock_movements WHERE warehouse_id IS NULL OR warehouse_id = '' "
      "OR variant_id IS NULL OR variant_id = '' OR doc_type IS NULL OR doc_type = '' ORDER BY id")) {
    out.add(CheckFinding('I-M3', 'stock_movements', '${r['id']}', const {'missing': 'warehouse_variant_doc_type'}));
  }
  return out;
}

/// I-M3a (DB §4.6): the movements without a v7 id are exactly the rows of
/// `_v8_added_mov` (same ids, qty, cost); one `stock_fix` per product whose
/// cache differed, with `qty = stock_qty − Σ`. The full scan for unexpected
/// rows runs only when the counts differ (I-M3, checked before, holds every
/// v7 id).
Future<List<CheckFinding>> iM3a(LegacySql db) async {
  if (!await hasTempTable(db, '_v7_mov_ids') || !await hasTempTable(db, m5AddedTable)) return const [];
  final total = await _num(db, 'SELECT COUNT(*) FROM stock_movements');
  final v7 = await _num(db, 'SELECT COUNT(*) FROM _v7_mov_ids');
  final added = await _num(db, 'SELECT COUNT(*) FROM $m5AddedTable a JOIN stock_movements m ON m.id = a.id');
  final out = <CheckFinding>[
    if (total != v7 + added)
      for (final r in await db.select('SELECT m.id, m.variant_id, m.qty, m.cost_amount FROM stock_movements m '
          'LEFT JOIN _v7_mov_ids v ON v.id = m.id WHERE v.id IS NULL EXCEPT SELECT id, variant_id, qty, cost_amount '
          'FROM $m5AddedTable ORDER BY 1'))
        CheckFinding('I-M3a', 'stock_movements', '${r['id']}', const {'unexpected': true}),
    for (final r in await db.select('SELECT a.id, a.variant_id, a.qty, a.cost_amount FROM $m5AddedTable a EXCEPT '
        'SELECT m.id, m.variant_id, m.qty, m.cost_amount FROM $m5AddedTable a JOIN stock_movements m ON m.id = a.id '
        'ORDER BY 1'))
      CheckFinding('I-M3a', 'stock_movements', '${r['id']}', const {'missing': true}),
  ];
  if (await hasTempTable(db, m5ProductsTable)) {
    for (final r in await db.select(
        'SELECT p.id AS id, ROUND(p.stock_qty - IFNULL(s.q, 0), 3) AS want, a.qty AS got FROM $m5ProductsTable p '
        'LEFT JOIN (SELECT m.product_id AS product_id, TOTAL(m.qty) AS q FROM stock_movements m JOIN _v7_mov_ids v '
        'ON v.id = m.id WHERE m.deleted_at IS NULL GROUP BY m.product_id) s ON s.product_id = p.id '
        "LEFT JOIN $m5AddedTable a ON a.kind = 'stock_fix' AND a.variant_id = p.id WHERE p.track = 1 ORDER BY p.id")) {
      final want = (r['want'] as num?)?.toDouble() ?? 0;
      final got = (r['got'] as num?)?.toDouble();
      if (want.abs() > 0.0005 ? (got == null || (got - want).abs() > 0.0005) : got != null) {
        out.add(CheckFinding('I-M3a', 'products', '${r['id']}', {'stock_fix': got, 'expected': want}));
      }
    }
  }
  return out;
}

/// I-M4 (DB §4.6): the stock of every tracked product = the v7 `stock_qty`
/// (0 after the decision «track with 0»), ±0.0005.
Future<List<CheckFinding>> iM4(LegacySql db) async {
  if (!await hasTempTable(db, m5ProductsTable)) return const [];
  return [
    for (final r in await db.select(
        'SELECT p.id AS id, p.stock_qty AS want, b.q AS got FROM $m5ProductsTable p LEFT JOIN (SELECT variant_id, '
        'ROUND(TOTAL(qty_on_hand), 3) AS q FROM stock_balances GROUP BY variant_id) b ON b.variant_id = p.id '
        'WHERE p.track = 1 ORDER BY p.id'))
      if ((((r['got'] as num?)?.toDouble() ?? 0) - ((r['want'] as num?)?.toDouble() ?? 0)).abs() > 0.0005)
        CheckFinding('I-M4', 'products', '${r['id']}', {'qty': r['got'], 'v7': r['want']}),
  ];
}

/// I-M5 (DB §4.6; ПР-ИЛ-19): the value of every product = round(stock_qty ×
/// cost_price) at any sign of the stock.
Future<List<CheckFinding>> iM5(LegacySql db) async {
  if (!await hasTempTable(db, m5ProductsTable)) return const [];
  return [
    for (final r in await db.select(
        'SELECT p.id AS id, CAST(ROUND(p.stock_qty * p.cost_price) AS INTEGER) AS want, b.v AS got FROM $m5ProductsTable p '
        'LEFT JOIN (SELECT variant_id, CAST(TOTAL(value) AS INTEGER) AS v FROM stock_balances GROUP BY variant_id) b '
        'ON b.variant_id = p.id ORDER BY p.id'))
      if (((r['got'] as num?)?.toInt() ?? 0) != (r['want'] as num).toInt())
        CheckFinding('I-M5', 'products', '${r['id']}', {'value': r['got'], 'v7': r['want']}),
  ];
}

/// V18 (DB §8.5): `stock_balances` = Σ `stock_movements` (qty and value).
Future<List<CheckFinding>> v18(LegacySql db) async => [
      for (final m in await stockBalanceMismatches(db))
        CheckFinding('V18', 'stock_balances', m.key, {'column': m.column, 'cached': m.cached, 'derived': m.derived}),
    ];

/// V20 (DB §8.5, §3.4.6): the cached state of every serial unit (warehouse,
/// status in stock / out) follows its last movement.
Future<List<CheckFinding>> v20(LegacySql db) async => [
      for (final r in await db.select(
          'SELECT u.id AS id, u.status AS status, u.warehouse_id AS wh, m.qty AS qty, m.warehouse_id AS mwh '
          'FROM serial_units u JOIN stock_movements m ON m.id = (SELECT x.id FROM stock_movements x '
          'WHERE x.serial_unit_id = u.id AND x.deleted_at IS NULL AND x.qty <> 0 '
          'ORDER BY x.effect_date DESC, x.created_at DESC, x.id DESC LIMIT 1) WHERE u.deleted_at IS NULL ORDER BY u.id'))
        if ((r['qty']! as num) > 0 ? r['wh'] != r['mwh'] : r['wh'] != null)
          CheckFinding('V20', 'serial_units', '${r['id']}', {'status': r['status'], 'warehouse_id': r['wh']}),
    ];
