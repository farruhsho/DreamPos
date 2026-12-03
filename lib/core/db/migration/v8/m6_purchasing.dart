// Migration step M6 «Документы склада и закупок» (DB §4.4 M6, §3.4.11,
// §3.5, §4.6 I-M8, I-M9, §8.5 V19, V21; INVENTORY_LOGIC ПР-ИЛ-28;
// E5_SCHEMA_FREEZE §2.4, §2.5, §3, Р-28, Р-29; E5 G5).
//
//  1. `suppliers` (ADD COLUMN in M1): `name_key = dp_norm(name)`, the base
//     currency, `balance_base = balance` (rate 10⁹);
//  2. ONE rebuild of `supplier_ledger` in its v8 shape: `doc_type` / `doc_id`
//     from `ref_type` / `ref_id` and the notes of v3 / v5 (DB §3.5.8
//     «Перенос legacy»), base currency, `amount_base = amount`,
//     `effect_date = created_at`, `business_date`; v7 ids kept (also the
//     legacy `payment_cancel` / `receipt_reversal` ids);
//  3. ONE rebuild of `goods_receipts`: branch and warehouse of the main
//     branch, `doc_date = created_at`, `business_date`, `posted_at`,
//     `posted_by`, base currency, `total_base = total`, no VAT
//     (`included_in_cost`: the v7 cost is the receipt price), `receipt_kind`
//     `opening` for the v5 «Начальный остаток» receipt (total 0), else
//     `purchase`; a dangling supplier / order was set to NULL by P6 (Р-29);
//     the reversals of v3–v7 stay in place (DB §1.8 п. 4);
//  4. ONE rebuild of `goods_receipt_items`: `line_no` by receipt (created_at,
//     id), `lines_rev` NULL, variant = product, `unit_factor` 1,
//     `unit_cost_doc = unit_cost`, VAT 0, `total = ROUND(qty × unit_cost)`;
//     a dangling order line was set to NULL by P6;
//  5. `purchase_orders` / `purchase_order_items` (ADD COLUMN): branch,
//     warehouse, dates, base currency, `total_base`, `source = manual`,
//     `posted_at` NULL (v7 does not store «Заказан»); `line_no` inside
//     (order, `lines_rev`), variant, `total`;
//  6. `inventory_counts` / `inventory_count_items` (ADD COLUMN): branch,
//     warehouse, dates, `scope = full`, `started_at`, `posted_by` of a
//     completed count; `line_no`, variant; on a completed count the
//     difference of the v7 movement `dp_uuid5('inventory_count:' || item)`
//     (0 without one: v7 writes no zero movement), `book_qty_at_count =
//     counted − diff`, `diff_amount`; one `inventory_count_entries` row
//     `dp_uuid5('v8:count_entry:' || item)` per counted line (`counted_qty`
//     becomes the cache Σ entries);
//  7. `supplier_payments` (ADD COLUMN): status `cancelled` / `posted`, branch,
//     dates, base currency, `amount_base = amount`, number NULL (DB §1.7 ¹).
// The write-offs and manual corrections of v7 stay movements
// (`legacy_manual`): no `write_offs` documents are made for them.
// Every fill touches only the rows that lack it (NULL / 0 / no entry), so a
// re-run of the level and the rows an earlier level's build wrote are
// handled alike; every derived row takes the time of its source row (Р-28).
import '../legacy_v7/legacy_normalize.dart' show legacySyncOpeningNote;
import '../legacy_v7/legacy_sql.dart';
import '../legacy_v7/legacy_steps.dart' show legacyOpeningNote;
import 'checks.dart' show CheckFinding;
import 'ddl.dart';
import 'm3_access.dart' show hasTempTable;
import 'migration_v8.dart';
import 'report.dart';

/// `_v7_g5_stats` (DB §4.4 M0 `_v7_stats`): count and Σ of the supplier
/// journal and the count of receipt lines of v7 (I-M8, I-M9).
const m6StatsSnapshot = M0Snapshot('_v7_g5_stats', {
  'supplier_ledger': ['id', 'amount', 'deleted_at', 'ref_type'],
  'goods_receipt_items': ['id'],
}, 'SELECT (SELECT COUNT(*) FROM supplier_ledger) AS sl_count, '
    '(SELECT TOTAL(amount) FROM supplier_ledger WHERE deleted_at IS NULL) AS sl_sum, '
    '(SELECT COUNT(*) FROM goods_receipt_items) AS gri_count');

/// `_v7_suppliers`: the balance of every supplier of v7 (I-M8).
const m6SuppliersSnapshot = M0Snapshot('_v7_suppliers', {
  'supplier_ledger': ['ref_type'],
  'suppliers': ['id', 'balance'],
}, 'SELECT id, balance FROM suppliers');

/// `_v7_receipt_items`: the receipt lines of v7 (I-M9).
const m6ReceiptItemsSnapshot = M0Snapshot('_v7_receipt_items', {
  'supplier_ledger': ['ref_type'],
  'goods_receipt_items': ['id', 'receipt_id', 'product_id', 'qty', 'unit_cost'],
}, 'SELECT id, receipt_id, product_id, qty, unit_cost FROM goods_receipt_items');

/// The receipt lines (temp) whose line number this run derived.
const m6LinesTable = '_v8_m6_lines';

/// Id of the counting entry M6 derives from a counted v7 line.
String m6CountEntryIdSql(String itemId) => "dp_uuid5('v8:count_entry:' || $itemId)";

Future<void> m6Purchasing(V8Run run) async {
  final db = run.db;
  final c = run.ctx;
  final off = c.tzOffsetS;
  final fresh = (await legacyColumnNames(db, 'supplier_ledger')).contains('ref_type');

  // (1) suppliers
  await db.exec("UPDATE suppliers SET name_key = dp_norm(name) WHERE name_key = ''");
  if (fresh) {
    await db.exec('UPDATE suppliers SET currency_code = ?, balance_base = balance WHERE currency_code IS NULL',
        [c.currency]);
  }
  await db.exec('UPDATE suppliers SET currency_code = ? WHERE currency_code IS NULL', [c.currency]);

  // (2) ONE rebuild of the supplier journal (DB §1.12 п. 2b).
  if (fresh) {
    await db.exec('DROP TABLE IF EXISTS supplier_ledger_v8');
    await db.exec(v8SupplierLedgerDdl);
    await db.exec(
        'INSERT INTO supplier_ledger_v8 (id, created_at, updated_at, deleted_at, supplier_id, kind, amount, '
        'currency_code, amount_base, rate_e9, balance_after, due_date, branch_id, doc_type, doc_id, doc_line_id, '
        'line_no, effect_date, business_date, user_id, note) SELECT l.id, l.created_at, l.updated_at, l.deleted_at, '
        'l.supplier_id, l.kind, l.amount, IFNULL(s.currency_code, ?), l.amount, 1000000000, l.balance_after, NULL, '
        "NULL, CASE WHEN l.ref_type = 'goods_receipt' AND l.ref_id IS NOT NULL THEN 'goods_receipts' "
        "WHEN l.ref_type = 'supplier_payment' AND l.ref_id IS NOT NULL THEN 'supplier_payments' "
        "WHEN l.kind IN ('opening', 'adjustment') AND l.note = ? THEN 'sync_opening' "
        "WHEN l.kind = 'opening' THEN 'legacy_opening' ELSE 'legacy_manual' END, "
        "CASE WHEN l.ref_type IN ('goods_receipt', 'supplier_payment') THEN l.ref_id ELSE NULL END, NULL, NULL, "
        "l.created_at, date(l.created_at + ?, 'unixepoch'), l.user_id, l.note FROM supplier_ledger l "
        'LEFT JOIN suppliers s ON s.id = l.supplier_id',
        [c.currency, legacySyncOpeningNote, off]);
    await db.exec('DROP TABLE supplier_ledger');
    await db.exec('ALTER TABLE supplier_ledger_v8 RENAME TO supplier_ledger');
    final legacyOpening = await db.select(
        "SELECT COUNT(*) AS n FROM supplier_ledger WHERE doc_type = 'legacy_opening' AND note IS NOT ?",
        [legacyOpeningNote]);
    final n = (legacyOpening.first['n']! as num).toInt();
    if (n > 0) run.report.warnings.add(ReportItem('supplier_opening_other_note', {'rows': n}));
  }

  // (3) ONE rebuild of the receipts.
  if ((await legacyColumnNames(db, 'goods_receipts')).contains('warehouse_id') == false) {
    await db.exec('DROP TABLE IF EXISTS goods_receipts_v8');
    await db.exec(v8GoodsReceiptsDdl);
    await db.exec(
        'INSERT INTO goods_receipts_v8 (id, created_at, updated_at, deleted_at, number, device_code, register_id, '
        'branch_id, doc_date, business_date, status, posted_at, posted_by, created_by, reversal_of, replaces_doc_id, '
        'source_doc_type, source_doc_id, approval_request_id, currency_code, rate_e9, lines_rev, note, supplier_id, '
        'receipt_kind, order_id, supplier_invoice, total, user_id, reversed_at, reversed_by, reverse_reason, '
        'warehouse_id, vat_total, input_vat_mode, total_base) SELECT r.id, r.created_at, r.updated_at, r.deleted_at, '
        "r.number, r.device_code, NULL, ?, r.created_at, date(r.created_at + ?, 'unixepoch'), r.status, "
        "CASE WHEN r.status IN ('posted', 'reversed') THEN r.created_at END, "
        "CASE WHEN r.status IN ('posted', 'reversed') THEN (SELECT u.id FROM users u WHERE u.id = r.user_id) END, "
        "NULL, NULL, NULL, CASE WHEN r.order_id IS NOT NULL THEN 'purchase_orders' END, r.order_id, NULL, "
        'IFNULL(s.currency_code, ?), 1000000000, NULL, r.note, r.supplier_id, '
        "CASE WHEN r.note = ? AND r.total = 0 THEN 'opening' ELSE 'purchase' END, r.order_id, r.supplier_invoice, "
        "r.total, r.user_id, r.reversed_at, r.reversed_by, r.reverse_reason, ?, 0, 'included_in_cost', r.total "
        'FROM goods_receipts r LEFT JOIN suppliers s ON s.id = r.supplier_id',
        [c.branch, off, c.currency, legacySyncOpeningNote, c.wh]);
    await db.exec('DROP TABLE goods_receipts');
    await db.exec('ALTER TABLE goods_receipts_v8 RENAME TO goods_receipts');
  }

  // (4) ONE rebuild of the receipt lines.
  if (!(await legacyColumnNames(db, 'goods_receipt_items')).contains('line_no')) {
    await db.exec('DROP TABLE IF EXISTS goods_receipt_items_v8');
    await db.exec(v8GoodsReceiptItemsDdl);
    await db.exec(
        'INSERT INTO goods_receipt_items_v8 (id, created_at, updated_at, deleted_at, receipt_id, product_id, '
        'order_item_id, qty, unit_cost, old_price, new_price, line_no, lines_rev, variant_id, unit_id, unit_factor, '
        'unit_cost_doc, vat_percent, vat_amount, total, total_base, vat_base, landed_cost_base) SELECT i.id, '
        'i.created_at, i.updated_at, i.deleted_at, i.receipt_id, i.product_id, i.order_item_id, i.qty, i.unit_cost, '
        'i.old_price, i.new_price, ROW_NUMBER() OVER (PARTITION BY i.receipt_id ORDER BY i.created_at, i.id), NULL, '
        'i.product_id, NULL, 1, i.unit_cost, 0, 0, CAST(ROUND(i.qty * i.unit_cost) AS INTEGER), '
        'CAST(ROUND(i.qty * i.unit_cost) AS INTEGER), 0, 0 FROM goods_receipt_items i');
    await db.exec('DROP TABLE goods_receipt_items');
    await db.exec('ALTER TABLE goods_receipt_items_v8 RENAME TO goods_receipt_items');
  }
  for (final sql in v8PurchasingRebuildIndexes) {
    await db.exec(sql);
  }
  // the v7 lookup of the sync engine (database.dart `_syncIndexes`)
  await db.exec('CREATE INDEX IF NOT EXISTS ix_goods_receipt_items_order_item ON goods_receipt_items(order_item_id)');

  // (5) purchase orders and their lines.
  await db.exec(
      "UPDATE purchase_orders SET branch_id = ?, warehouse_id = ?, doc_date = created_at, business_date = date(created_at + ?, 'unixepoch'), "
      'currency_code = IFNULL((SELECT s.currency_code FROM suppliers s WHERE s.id = purchase_orders.supplier_id), ?), '
      'total_base = total WHERE doc_date IS NULL',
      [c.branch, c.wh, off, c.currency]);
  await db.exec('CREATE INDEX IF NOT EXISTS ix_purchase_order_items_order ON purchase_order_items(order_id)');
  await _numberLines(db, 'purchase_order_items',
      partition: "t.order_id, ifnull(t.lines_rev, '')",
      match: "x.order_id = t.order_id AND ifnull(x.lines_rev, '') = ifnull(t.lines_rev, '')");
  await db.exec('UPDATE purchase_order_items SET variant_id = product_id, total = CAST(ROUND(qty * unit_cost) AS INTEGER) '
      'WHERE variant_id IS NULL');

  // (6) inventory counts, their lines and the counting journal.
  await db.exec(
      "UPDATE inventory_counts SET branch_id = ?, warehouse_id = ?, doc_date = created_at, business_date = date(created_at + ?, 'unixepoch'), "
      'started_at = created_at, posted_by = CASE WHEN status = \'completed\' THEN (SELECT u.id FROM users u '
      'WHERE u.id = inventory_counts.user_id) END WHERE doc_date IS NULL',
      [c.branch, c.wh, off]);
  await db.exec('CREATE INDEX IF NOT EXISTS ix_inventory_count_items_count ON inventory_count_items(count_id)');
  await _numberLines(db, 'inventory_count_items', partition: 't.count_id', match: 'x.count_id = t.count_id');
  final countedLegacy = await db.select('SELECT COUNT(*) AS n FROM inventory_count_items i WHERE i.counted_qty IS NOT NULL '
      'AND NOT EXISTS (SELECT 1 FROM inventory_count_entries e WHERE e.item_id = i.id)');
  await db.exec('UPDATE inventory_count_items SET variant_id = product_id WHERE variant_id IS NULL');
  await db.exec(
      'UPDATE inventory_count_items SET diff_qty = IFNULL((SELECT m.qty FROM stock_movements m '
      "WHERE m.id = dp_uuid5('inventory_count:' || inventory_count_items.id)), 0), counted_at = updated_at, "
      'posted_counted_qty = counted_qty WHERE diff_qty IS NULL AND counted_qty IS NOT NULL AND count_id IN '
      "(SELECT id FROM inventory_counts WHERE status = 'completed')");
  await db.exec(
      'UPDATE inventory_count_items SET book_qty_at_count = ROUND(counted_qty - diff_qty, 3), '
      'diff_amount = IFNULL(CAST(ROUND(diff_qty * unit_cost) AS INTEGER), 0) '
      'WHERE book_qty_at_count IS NULL AND diff_qty IS NOT NULL');
  await db.exec(
      'INSERT OR IGNORE INTO inventory_count_entries (id, created_at, updated_at, deleted_at, count_id, item_id, qty, '
      'zone, device_code, user_id, book_qty_at_entry) SELECT ${m6CountEntryIdSql('i.id')}, i.updated_at, '
      'i.updated_at, NULL, i.count_id, i.id, i.counted_qty, NULL, NULL, NULL, i.expected_qty '
      'FROM inventory_count_items i WHERE i.counted_qty IS NOT NULL AND NOT EXISTS '
      '(SELECT 1 FROM inventory_count_entries e WHERE e.item_id = i.id)');
  await db.exec("UPDATE inventory_count_items SET counted_at = updated_at WHERE counted_at IS NULL AND counted_qty IS NOT NULL "
      "AND count_id IN (SELECT id FROM inventory_counts WHERE status = 'draft')");
  run.report.counts['count_entries'] = ((countedLegacy.first['n'] as num?) ?? 0).toInt();

  // (7) supplier payments.
  await db.exec("UPDATE supplier_payments SET status = 'cancelled' WHERE cancelled_at IS NOT NULL AND status <> 'cancelled'");
  await db.exec(
      "UPDATE supplier_payments SET branch_id = ?, doc_date = created_at, business_date = date(created_at + ?, 'unixepoch'), "
      'posted_by = (SELECT u.id FROM users u WHERE u.id = supplier_payments.user_id), '
      'currency_code = IFNULL((SELECT s.currency_code FROM suppliers s WHERE s.id = supplier_payments.supplier_id), ?), '
      'amount_base = amount WHERE doc_date IS NULL',
      [c.branch, off, c.currency]);

  for (final sql in v8PurchasingAddedIndexes) {
    await db.exec(sql);
  }
}

/// `line_no` = ROW_NUMBER() inside the document ([partition] of `t`, rows of
/// `x` matching by [match]) by (created_at, id) for the lines of [table]
/// without one (`line_no = 0`, the ADD COLUMN default), after the numbers
/// its documents already use.
Future<void> _numberLines(LegacySql db, String table, {required String partition, required String match}) async {
  final missing = await db.select('SELECT 1 FROM "$table" WHERE line_no = 0 LIMIT 1');
  if (missing.isEmpty) return;
  await db.exec('DROP TABLE IF EXISTS temp.$m6LinesTable');
  await db.exec('CREATE TEMP TABLE $m6LinesTable (id TEXT PRIMARY KEY, n INTEGER NOT NULL)');
  await db.exec('INSERT INTO $m6LinesTable (id, n) SELECT t.id, (SELECT IFNULL(MAX(x.line_no), 0) FROM "$table" x '
      'WHERE $match) + ROW_NUMBER() OVER (PARTITION BY $partition ORDER BY t.created_at, t.id) '
      'FROM "$table" t WHERE t.line_no = 0');
  await db.exec('UPDATE "$table" SET line_no = (SELECT l.n FROM $m6LinesTable l WHERE l.id = "$table".id) '
      'WHERE id IN (SELECT id FROM $m6LinesTable)');
  await db.exec('DROP TABLE temp.$m6LinesTable');
}

/// M11 (DB §4.4 M11 (2), Р-34): the rows of the unsent v7 changes of the
/// group's tables — an unsent counted line gets its entry and itself (the
/// new columns); an unsent count, order, receipt or payment is queued again
/// (its v8 columns are the same on every register, but the user's v7 edit
/// must leave with a version newer than the leader's snapshot).
Future<List<(String, String)>> m11PurchasingRows(V8Run run) async {
  final db = run.db;
  if (!await hasTempTable(db, '_v8_pending')) return const [];
  final out = <(String, String)>[];
  for (final r in await db.select("SELECT pe.entity_id AS id FROM _v8_pending pe JOIN inventory_count_items i "
      "ON i.id = pe.entity_id WHERE pe.entity = 'inventory_count_items' ORDER BY pe.entity_id")) {
    final id = '${r['id']}';
    for (final e in await db.select('SELECT id FROM inventory_count_entries WHERE id = ${m6CountEntryIdSql('?')}', [id])) {
      out.add(('inventory_count_entries', '${e['id']}'));
    }
    out.add(('inventory_count_items', id));
  }
  for (final t in ['inventory_counts', 'purchase_orders', 'goods_receipts', 'supplier_payments']) {
    for (final r in await db.select(
        'SELECT pe.entity_id AS id FROM _v8_pending pe JOIN "$t" x ON x.id = pe.entity_id WHERE pe.entity = ? '
        'ORDER BY pe.entity_id',
        [t])) {
      out.add((t, '${r['id']}'));
    }
  }
  return out;
}

// ------------------------------------------------------------ checks

Future<double> _num(LegacySql db, String sql, [List<Object?> args = const []]) async =>
    ((await db.select(sql, args)).first.values.first as num?)?.toDouble() ?? 0;

/// I-M8 (DB §4.6): the supplier journal of v7 is all there (count, Σ
/// amount), every supplier keeps its v7 balance and its base balance equals
/// it (rate 10⁹); every row has its document type, currency and base amount.
Future<List<CheckFinding>> iM8(LegacySql db) async {
  final out = <CheckFinding>[];
  if (await hasTempTable(db, '_v7_g5_stats')) {
    final s = (await db.select('SELECT sl_count, sl_sum FROM _v7_g5_stats')).first;
    final n = await _num(db, 'SELECT COUNT(*) FROM supplier_ledger');
    final sum = await _num(db, 'SELECT TOTAL(amount) FROM supplier_ledger WHERE deleted_at IS NULL');
    if (n != (s['sl_count'] as num).toDouble() || sum != (s['sl_sum'] as num).toDouble()) {
      out.add(CheckFinding('I-M8', 'supplier_ledger', '',
          {'count': n, 'v7_count': s['sl_count'], 'sum': sum, 'v7_sum': s['sl_sum']}));
    }
  }
  if (await hasTempTable(db, '_v7_suppliers')) {
    for (final r in await db.select('SELECT v.id AS id, v.balance AS v7, s.balance AS balance, s.balance_base AS base '
        'FROM _v7_suppliers v LEFT JOIN suppliers s ON s.id = v.id ORDER BY v.id')) {
      if (r['balance'] != r['v7'] || r['base'] != r['v7']) {
        out.add(CheckFinding('I-M8', 'suppliers', '${r['id']}',
            {'balance': r['balance'], 'balance_base': r['base'], 'v7': r['v7']}));
      }
    }
  }
  for (final r in await db.select("SELECT id FROM supplier_ledger WHERE doc_type = '' OR currency_code = '' "
      'OR (rate_e9 = 1000000000 AND amount_base <> amount) ORDER BY id')) {
    out.add(CheckFinding('I-M8', 'supplier_ledger', '${r['id']}', const {'invalid': 'doc_type_currency_base'}));
  }
  return out;
}

/// I-M9 (DB §4.6): every receipt line of v7 is there with its product,
/// quantity and cost; every line has its number, variant and total.
Future<List<CheckFinding>> iM9(LegacySql db) async {
  final out = <CheckFinding>[];
  if (await hasTempTable(db, '_v7_g5_stats') && await hasTempTable(db, '_v7_receipt_items')) {
    final want = await _num(db, 'SELECT gri_count FROM _v7_g5_stats');
    final got = await _num(db, 'SELECT COUNT(*) FROM goods_receipt_items');
    if (want != got) out.add(CheckFinding('I-M9', 'goods_receipt_items', '', {'count': got, 'v7_count': want}));
    for (final r in await db.select('SELECT v.id AS id FROM _v7_receipt_items v LEFT JOIN goods_receipt_items i '
        'ON i.id = v.id WHERE i.id IS NULL OR i.receipt_id IS NOT v.receipt_id OR i.product_id IS NOT v.product_id '
        'OR i.qty IS NOT v.qty OR i.unit_cost IS NOT v.unit_cost ORDER BY v.id')) {
      out.add(CheckFinding('I-M9', 'goods_receipt_items', '${r['id']}', const {'changed': true}));
    }
  }
  for (final r in await db.select('SELECT id FROM goods_receipt_items WHERE line_no < 1 OR variant_id IS NULL '
      'OR (unit_factor = 1 AND vat_percent = 0 AND total <> CAST(ROUND(qty * unit_cost_doc) AS INTEGER)) ORDER BY id')) {
    out.add(CheckFinding('I-M9', 'goods_receipt_items', '${r['id']}', const {'invalid': 'line_variant_total'}));
  }
  for (final (t, where) in [
    ('purchase_order_items', 'line_no < 1 OR variant_id IS NULL'),
    ('inventory_count_items', 'line_no < 1 OR variant_id IS NULL'),
    ('goods_receipts', 'branch_id IS NULL OR warehouse_id IS NULL OR doc_date IS NULL OR currency_code IS NULL'),
    ('purchase_orders', 'branch_id IS NULL OR warehouse_id IS NULL OR doc_date IS NULL OR currency_code IS NULL'),
    ('inventory_counts', 'branch_id IS NULL OR warehouse_id IS NULL OR doc_date IS NULL OR started_at IS NULL'),
    ('supplier_payments', 'doc_date IS NULL OR currency_code IS NULL'),
  ]) {
    for (final r in await db.select('SELECT id FROM "$t" WHERE $where ORDER BY id')) {
      out.add(CheckFinding('I-M9', t, '${r['id']}', const {'invalid': 'v8_columns'}));
    }
  }
  // the counting journal: one entry per counted line of v7, Σ = counted_qty
  const window = 'e.item_id = i.id AND e.deleted_at IS NULL AND e.created_at > IFNULL(i.recount_started_at, -1)';
  for (final r in await db.select('SELECT i.id AS id FROM inventory_count_items i WHERE (i.counted_qty IS NULL) <> '
      '(NOT EXISTS (SELECT 1 FROM inventory_count_entries e WHERE $window)) '
      'OR ABS(IFNULL(i.counted_qty, 0) - (SELECT TOTAL(e.qty) FROM inventory_count_entries e WHERE $window)) > 0.0005 '
      'ORDER BY i.id')) {
    out.add(CheckFinding('I-M9', 'inventory_count_items', '${r['id']}', const {'invalid': 'counted_entries'}));
  }
  return out;
}

/// V19 (DB §8.5): `suppliers.balance` = Σ `supplier_ledger.amount` (the v7
/// check, classified §6.1) and the base balance follows it (a base
/// difference other than the inherited one is new).
Future<List<CheckFinding>> v19(LegacySql db) async {
  final base = (await legacyColumnNames(db, 'suppliers')).contains('balance_base') &&
      (await legacyColumnNames(db, 'supplier_ledger')).contains('amount_base');
  final out = <CheckFinding>[];
  for (final r in await db.select('SELECT s.id AS id, s.balance AS balance, '
      '(SELECT COALESCE(SUM(l.amount), 0) FROM supplier_ledger l WHERE l.supplier_id = s.id AND l.deleted_at IS NULL) AS d'
      '${base ? ', s.balance_base AS bb, (SELECT COALESCE(SUM(l.amount_base), 0) FROM supplier_ledger l '
          'WHERE l.supplier_id = s.id AND l.deleted_at IS NULL) AS db' : ''} FROM suppliers s ORDER BY s.id')) {
    final diff = (r['balance']! as num).toInt() - (r['d']! as num).toInt();
    if (diff != 0) {
      out.add(CheckFinding('V19', 'suppliers', '${r['id']}', {'cached': r['balance'], 'derived': r['d']}));
    }
    if (base && (r['bb']! as num).toInt() - (r['db']! as num).toInt() != diff) {
      out.add(CheckFinding('V19', 'suppliers', '${r['id']}', {'base_cached': r['bb'], 'base_derived': r['db']}));
    }
  }
  return out;
}

/// V21, purchase orders (DB §8.5): `paid` = Σ live payments of the order,
/// `received_qty` = Σ lines of its posted receipts (classified §6.1).
Future<List<CheckFinding>> v21Orders(LegacySql db) async => [
      for (final r in await db.select(
          'SELECT t.id AS id, t.paid AS cached, (SELECT COALESCE(SUM(p.amount), 0) FROM supplier_payments p '
          'WHERE p.order_id = t.id AND p.cancelled_at IS NULL AND p.deleted_at IS NULL) AS derived '
          'FROM purchase_orders t ORDER BY t.id'))
        if (r['cached'] != r['derived'])
          CheckFinding('V21', 'purchase_orders', '${r['id']}', {'column': 'paid', 'cached': r['cached'], 'derived': r['derived']}),
      for (final r in await db.select(
          'SELECT t.id AS id, t.received_qty AS cached, ROUND((SELECT COALESCE(SUM(i.qty), 0.0) FROM goods_receipt_items i '
          "JOIN goods_receipts g ON g.id = i.receipt_id WHERE i.order_item_id = t.id AND g.status = 'posted' "
          'AND i.deleted_at IS NULL AND g.deleted_at IS NULL), 3) AS derived FROM purchase_order_items t ORDER BY t.id'))
        if (((r['cached']! as num) - (r['derived']! as num)).abs() > 0.0005)
          CheckFinding('V21', 'purchase_order_items', '${r['id']}',
              {'column': 'received_qty', 'cached': r['cached'], 'derived': r['derived']}),
    ];
