// The schema upgrade steps v3–v7 of DreamPOS (lib/core/db/database.dart
// :105-225 at main @ 5a58850), frozen as raw SQL of the v7 shapes (E5 G1a,
// E5_SCHEMA_FREEZE §4 «Цепочка с файлов v2–v6», Р-9). The v7 steps called
// `m.createTable` / `m.addColumn` and `SyncAggregates.normalize` on the drift
// classes, which describe the v8 shapes from E5 G1b on; these steps use the
// CREATE statements of a v7 file (legacy_schema.dart = schema_v7.sql), the
// v7 column definitions and the frozen normalisation, so a v2–v6 file still
// reaches exactly the v7 schema and data before the v8 step runs.
//
// Each step is idempotent, as in v7: CREATE … IF NOT EXISTS, ADD COLUMN only
// when the column is missing, triggers dropped and re-created, the outbox
// seconds → milliseconds conversion only touches values that are still
// seconds, the normalisation only inserts the differences.
//
// Frozen: never change a statement here.
import 'legacy_normalize.dart';
import 'legacy_schema.dart';
import 'legacy_sql.dart';

/// Note of the v3 supplier opening rows (D-022). Stored DB text stays
/// Russian (D-024).
const legacyOpeningNote = 'Начальный остаток'; // l10n-ignore: stored ledger note

/// Runs the v7 upgrade steps of a file at version [from] (< 7). Each step
/// runs inside [inTransaction] (v7: one transaction per step; E5 G1b wraps
/// the whole chain and the v8 step in one outer transaction). Finally every
/// index of the v7 schema is created (IF NOT EXISTS: the v2 report indexes,
/// the number indexes and the sync indexes, which v7 created on open).
Future<void> runLegacyV7Steps(
  LegacySql db,
  int from, {
  required Future<void> Function(Future<void> Function() body) inTransaction,
  DateTime? now,
}) async {
  if (from < 3) await inTransaction(() => legacyStepV3(db));
  if (from < 4) await inTransaction(() => legacyStepV4(db));
  if (from < 5) await inTransaction(() => legacyStepV5(db, now: now));
  if (from < 6) await inTransaction(() => legacyStepV6(db));
  if (from < 7) await inTransaction(() => legacyStepV7(db));
  for (final sql in legacyV7Indexes.values) {
    await db.exec(_ifNotExists(sql));
  }
}

/// v3: goods receipt documents + supplier ledger (D-021, D-022).
Future<void> legacyStepV3(LegacySql db) async {
  for (final t in const ['goods_receipts', 'goods_receipt_items', 'supplier_ledger']) {
    await _createTable(db, t);
  }
  await _addColumns(db, 'supplier_payments', const {
    'cancelled_at': 'INTEGER NULL',
    'cancel_reason': 'TEXT NULL',
  });
  await legacyInsertOpeningSupplierEntries(db);
}

/// v4: gift card sale documents (D-023). No back-fill.
Future<void> legacyStepV4(LegacySql db) async {
  await _createTable(db, 'gift_card_sales');
  await _createTable(db, 'gift_card_sale_payments');
}

/// v5: multi-register sync (D-025).
Future<void> legacyStepV5(LegacySql db, {DateTime? now}) async {
  for (final t in const ['sync_flags', 'sync_state', 'sync_row_versions', 'sync_conflicts']) {
    await _createTable(db, t);
  }
  for (final t in const [
    'sales',
    'returns',
    'shifts',
    'goods_receipts',
    'gift_card_sales',
    'purchase_orders',
    'inventory_counts',
    'warranty_claims',
  ]) {
    await _addColumns(db, t, const {'device_code': 'TEXT NULL'});
  }
  // sync_outbox.at: epoch seconds (drift DateTime) → milliseconds.
  await db.exec('UPDATE sync_outbox SET at = at * 1000 WHERE at < 100000000000');
  // Document numbers are unique per register code.
  for (final name in const ['ux_sales_number', 'ux_gift_sales_number']) {
    await db.exec('DROP INDEX IF EXISTS $name');
    await db.exec(_ifNotExists(legacyV7Indexes[name]!));
  }
  // The triggers and the normalisation read the v6 columns: add them first.
  await _addV6Columns(db);
  await _installSync(db);
  await legacyNormalize(db, now: now);
}

/// v6: gift card redemptions keep the card id; purchase order line-set
/// revision; UPDATE triggers split person edits from bookkeeping.
Future<void> legacyStepV6(LegacySql db) async {
  await _addV6Columns(db);
  await _installSync(db);
}

/// v7: login bookkeeping of `users` is a stat part; triggers re-created.
Future<void> legacyStepV7(LegacySql db) => _installSync(db);

/// The v3 back-fill: every supplier with a non-zero cached balance and no
/// ledger rows gets an `opening` row (`balance_after` = the balance). Safe to
/// run twice. Returns the number of rows inserted.
Future<int> legacyInsertOpeningSupplierEntries(LegacySql db) async {
  final sups = await db.select('SELECT id, balance FROM suppliers WHERE balance <> 0');
  var n = 0;
  for (final s in sups) {
    final has = await db.select('SELECT 1 FROM supplier_ledger WHERE supplier_id = ? LIMIT 1', [s['id']]);
    if (has.isNotEmpty) continue;
    await db.exec(
        'INSERT INTO supplier_ledger (id, supplier_id, kind, amount, balance_after, note) '
        "VALUES (?, ?, 'opening', ?, ?, ?)",
        [legacyNewId(), s['id'], s['balance'], s['balance'], legacyOpeningNote]);
    n++;
  }
  return n;
}

/// v6 columns (added only when missing) and the sync indexes of v7.
Future<void> _addV6Columns(LegacySql db) async {
  await _addColumns(db, 'sale_payments', const {'gift_card_id': 'TEXT NULL'});
  await _addColumns(db, 'purchase_orders', const {'lines_rev': 'TEXT NULL'});
  await _addColumns(db, 'purchase_order_items', const {'lines_rev': 'TEXT NULL'});
  for (final name in legacyV7SyncIndexes) {
    await db.exec(_ifNotExists(legacyV7Indexes[name]!));
  }
}

/// The `sync_flags` row and the v7 change-capture triggers (re-created).
Future<void> _installSync(LegacySql db) async {
  await db.exec('INSERT OR IGNORE INTO sync_flags (id, applying) VALUES (1, 0)');
  for (final e in legacyV7Triggers.entries) {
    await db.exec('DROP TRIGGER IF EXISTS ${e.key}');
    await db.exec(e.value);
  }
}

/// Indexes the v7 sync engine relies on (`AppDatabase._syncIndexes` of v7).
const legacyV7SyncIndexes = [
  'ix_sync_outbox_entity',
  'ix_sale_payments_gift_card',
  'ix_sale_payments_gift_ref',
  'ix_return_items_sale_item',
  'ix_goods_receipt_items_order_item',
  'ix_returns_code_number',
  'ix_shifts_code_number',
  'ix_goods_receipts_code_number',
  'ix_purchase_orders_code_number',
  'ix_inventory_counts_code_number',
  'ix_warranty_claims_code_number',
];

Future<void> _createTable(LegacySql db, String table) => db.exec(_ifNotExists(legacyV7Tables[table]!));

Future<void> _addColumns(LegacySql db, String table, Map<String, String> columns) async {
  final have = await legacyColumnNames(db, table);
  for (final e in columns.entries) {
    if (!have.contains(e.key)) await db.exec('ALTER TABLE $table ADD COLUMN "${e.key}" ${e.value}');
  }
}

/// `CREATE TABLE x` / `CREATE [UNIQUE] INDEX x` → `… IF NOT EXISTS x`.
String _ifNotExists(String ddl) => ddl.replaceFirstMapped(
    RegExp(r'^CREATE (TABLE|UNIQUE INDEX|INDEX) (?!IF NOT EXISTS)'), (m) => 'CREATE ${m[1]} IF NOT EXISTS ');
