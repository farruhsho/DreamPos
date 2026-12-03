// `SyncAggregates.normalize` of v7 (lib/core/db/aggregates.dart at main
// @ 5a58850) — the v5 normalisation of the upgrade chain — frozen as raw SQL
// on the v7 columns (E5 G1a, E5_SCHEMA_FREEZE §4, Р-9). Same rows, same
// order, same conflicts as the v7 Dart code; proven on every v7 fixture by
// test/core/db/migration_v8/legacy_equivalence_test.dart.
//
// Frozen: never change a statement here.
import '../../../registries/conflict_kinds.g.dart';
import 'legacy_sql.dart';
import 'legacy_verify.dart';

/// Note of the v5 normalisation rows. Stored DB text stays Russian (D-024).
const legacySyncOpeningNote = 'Начальный остаток (синхронизация)'; // l10n-ignore: stored ledger note

/// Makes `cache == derived` hold on a v7 file: a difference row for the
/// ledger-backed caches (`balance_after`/`qty_after` = the cached value), one
/// posted opening receipt per order for lines received before v3, a
/// `sync_conflicts` row (kind `normalize`, deduplicated) for every other
/// mismatch. Idempotent. The caller runs it in a transaction. Returns the
/// mismatches found. [stock]: see [legacyVerifyAll] (false on a file whose
/// `products` lost its v7 cache, E5 G4; the queries are unchanged).
Future<List<LegacyMismatch>> legacyNormalize(LegacySql db, {DateTime? now, bool stock = true}) async {
  final found = await legacyVerifyAll(db, stock: stock);
  final at = legacySeconds(now ?? DateTime.now());
  final legacyReceived = <LegacyMismatch>[];
  for (final m in found) {
    final id = legacyNewId();
    switch ((m.table, m.column)) {
      case ('purchase_order_items', 'received_qty') when (m.cached! as num).toDouble() > (m.derived! as num).toDouble():
        legacyReceived.add(m);
      case ('products', 'stock_qty'):
        final cached = (m.cached! as num).toDouble();
        final p = (await db.select('SELECT cost_price FROM products WHERE id = ?', [m.id])).single;
        await db.exec(
            'INSERT INTO stock_movements (id, product_id, type, qty, qty_after, unit_cost, ref_type, reason, '
            "created_at, updated_at) VALUES (?, ?, 'adjustment', ?, ?, ?, 'sync', ?, ?, ?)",
            [
              id,
              m.id,
              legacyQtyRound(cached - (m.derived! as num).toDouble()),
              cached,
              p['cost_price'],
              legacySyncOpeningNote,
              at,
              at,
            ]);
      case ('customers', 'debt_balance' || 'bonus_balance'):
        final cached = m.cached! as int;
        await db.exec(
            'INSERT INTO customer_ledger (id, customer_id, kind, amount, balance_after, ref_type, note, created_at, '
            "updated_at) VALUES (?, ?, ?, ?, ?, 'sync', ?, ?, ?)",
            [
              id,
              m.id,
              m.column == 'debt_balance' ? 'debt_adjust' : 'bonus_adjust',
              cached - (m.derived! as int),
              cached,
              legacySyncOpeningNote,
              at,
              at,
            ]);
      case ('suppliers', 'balance'):
        final cached = m.cached! as int;
        final hasRows = (await db.select('SELECT 1 FROM supplier_ledger WHERE supplier_id = ? LIMIT 1', [m.id])).isNotEmpty;
        await db.exec(
            'INSERT INTO supplier_ledger (id, supplier_id, kind, amount, balance_after, note, created_at, updated_at) '
            'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
            [id, m.id, hasRows ? 'adjustment' : 'opening', cached - (m.derived! as int), cached, legacySyncOpeningNote, at, at]);
      default:
        final details = '${m.column}: cached=${m.cached}; derived=${m.derived}';
        final dup = await db.select(
            'SELECT 1 FROM sync_conflicts WHERE kind = ? AND entity = ? AND entity_id = ? AND details = ?',
            [ConflictKinds.normalize, m.table, m.id, details]);
        if (dup.isEmpty) {
          await db.exec('INSERT INTO sync_conflicts (kind, entity, entity_id, details) VALUES (?, ?, ?, ?)',
              [ConflictKinds.normalize, m.table, m.id, details]);
        }
    }
  }
  await _openingReceipts(db, legacyReceived, at);
  return found;
}

/// This file's document code (`settings.device_code`), null when sync is off.
Future<String?> legacyDeviceCode(LegacySql db) async {
  final rows = await db.select("SELECT value FROM settings WHERE key = 'device_code'");
  final v = rows.isEmpty ? null : (rows.single['value'] as String?)?.trim();
  return v == null || v.isEmpty ? null : v;
}

/// `AppDatabase.nextNumber` of v7 for the counter [name] of the numbered
/// document [table] (writes the counter).
Future<int> legacyNextNumber(LegacySql db, String name, String table) async {
  final row = await db.select('SELECT value FROM counters WHERE name = ?', [name]);
  var next = (row.isEmpty ? 0 : (row.single['value']! as num).toInt()) + 1;
  final code = await legacyDeviceCode(db);
  if (code != null) {
    final m = await db.select("SELECT MAX(number) AS m FROM $table WHERE ifnull(device_code, '') = ?", [code]);
    final max = (m.single['m'] as num?)?.toInt() ?? 0;
    if (max >= next) next = max + 1;
  }
  await db.exec('INSERT INTO counters (name, value) VALUES (?, ?) ON CONFLICT(name) DO UPDATE SET value = excluded.value',
      [name, next]);
  return next;
}

Future<void> _openingReceipts(LegacySql db, List<LegacyMismatch> lines, int now) async {
  if (lines.isEmpty) return;
  final byOrder = <String, List<(Map<String, Object?>, double)>>{};
  for (final m in lines) {
    final it = (await db.select('SELECT id, order_id, product_id, unit_cost FROM purchase_order_items WHERE id = ?', [m.id]))
        .single;
    byOrder.putIfAbsent(it['order_id']! as String, () => []).add(
        (it, legacyQtyRound((m.cached! as num).toDouble() - (m.derived! as num).toDouble())));
  }
  final code = await legacyDeviceCode(db);
  for (final e in byOrder.entries) {
    final order = await db.select('SELECT supplier_id, received_at FROM purchase_orders WHERE id = ?', [e.key]);
    final at = (order.isEmpty ? null : (order.single['received_at'] as num?)?.toInt()) ?? now;
    final rid = legacyNewId();
    await db.exec(
        'INSERT INTO goods_receipts (id, number, device_code, supplier_id, order_id, total, note, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, 0, ?, ?, ?)',
        [
          rid,
          await legacyNextNumber(db, 'receipt', 'goods_receipts'),
          code,
          order.isEmpty ? null : order.single['supplier_id'],
          e.key,
          legacySyncOpeningNote,
          at,
          now,
        ]);
    for (final (it, qty) in e.value) {
      await db.exec(
          'INSERT INTO goods_receipt_items (id, receipt_id, product_id, order_item_id, qty, unit_cost, created_at, '
          'updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
          [legacyNewId(), rid, it['product_id'], it['id'], qty, it['unit_cost'], at, now]);
    }
  }
}
