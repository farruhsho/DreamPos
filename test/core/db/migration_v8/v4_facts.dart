// Facts of a v4 file after the upgrade to v7 (E5 G1a): recorded with the v7
// drift-class chain into test/fixtures/v4/<name>.truth.json by the generator,
// checked against the frozen SQL chain by test/core/sync/migration_v5_test.dart.
// Every value is deterministic (fixed ids, no row ids of the normalisation).
//
// Since E5 G1b the file goes on to v8 in the same open: the facts are those
// of the v7 part — the triggers and indexes that v7 has (the v8 step adds its
// own and re-creates the triggers), the conflicts other than `migration_v8`;
// `user_version` (8) is checked by the tests themselves, not compared with
// the recorded 7. The v7 indexes the v8 step drops (M8, E5 G3) are left out.
// E5 G4: the journal and the stock cache are read in their v8 shape and
// shown as v7 saw them (`ref_type`/`ref_id` from `doc_type`/`doc_id`, the
// stock of `stock_balances`), without the rows M5 adds (`stock_fix`, the
// opening value); `ix_stock_mov_type` is rebuilt by `effect_date` in M5.
import 'package:dreampos/core/db/aggregates.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/migration/legacy_v7/legacy_schema.dart';
import 'package:dreampos/core/db/migration/v8/migration_v8.dart' show v8DroppedIndexes, v8UniqueNumberTables;

import 'fixture_loader.dart';

/// The v7 indexes the v8 step replaces (M8: `ux_products_barcode`,
/// `ix_products_sku` since E5 G3): left out of the comparison.
/// E5 G5: the numbers of receipts, orders and counts become unique (M8:
/// `ux_<t>_number` replaces `ix_<t>_code_number`), `ix_supplier_ledger_supplier`
/// is rebuilt by `effect_date` with its table (M6).
final _dropped = {
  for (final (name, _) in v8DroppedIndexes) name,
  'ix_stock_mov_type',
  for (final (t, _) in v8UniqueNumberTables) 'ix_${t}_code_number',
  'ix_supplier_ledger_supplier',
};

/// The recorded facts without `user_version` (see the header) and without
/// the v7 indexes the v8 step drops.
Map<String, Object?> v4RecordedFacts(String name) {
  final f = {...readTruthFile(name, dir: v4FixtureDir)}..remove('user_version');
  f['indexes'] = [for (final i in f['indexes']! as List) if (!_dropped.contains('$i'.split(':').first)) i];
  // E5 G4: `products` has no stat columns in v8 (DB §4.7 п. 2: `stock_qty`,
  // `cost_price` left), so no `upds` trigger
  f['triggers'] = [for (final t in f['triggers']! as List) if (t != 'trg_sync_products_upds') t];
  return f;
}

/// Facts of an upgraded v4 file (also computed by migration_v5_test.dart).
Future<Map<String, Object?>> v4UpgradeFacts(AppDatabase db) async {
  Future<List<Map<String, Object?>>> rows(String sql) async => [for (final r in await db.customSelect(sql).get()) r.data];
  return {
    'verify_all': [for (final m in await SyncAggregates.verifyAll(db)) '$m'],
    'triggers': [
      for (final r in await rows("SELECT name FROM sqlite_master WHERE type = 'trigger' ORDER BY name"))
        if (legacyV7Triggers.containsKey(r['name'])) r['name'],
    ],
    'indexes': [
      for (final r in await rows("SELECT name, sql FROM sqlite_master WHERE type = 'index' AND sql IS NOT NULL ORDER BY name"))
        if (legacyV7Indexes.containsKey(r['name']) && !_dropped.contains(r['name'])) '${r['name']}: ${r['sql']}',
    ],
    'stock_movements': await rows("SELECT product_id, CASE WHEN type = 'sale_void' THEN 'return' ELSE type END AS type, "
        'qty, qty_after, unit_cost, CASE doc_type '
        "WHEN 'goods_receipts' THEN 'receipt' WHEN 'purchase_orders' THEN 'purchase' "
        "WHEN 'sales' THEN CASE WHEN type = 'sale_void' THEN 'void' ELSE 'sale' END WHEN 'returns' THEN 'return' "
        "WHEN 'inventory_counts' THEN 'count' WHEN 'sync_opening' THEN 'sync' ELSE 'manual' END AS ref_type, "
        "CASE WHEN doc_type IN ('goods_receipts', 'purchase_orders', 'sales', 'returns', 'inventory_counts') THEN doc_id "
        'END AS ref_id, reason FROM stock_movements '
        "WHERE doc_type <> 'cost_adjustments' AND id <> dp_uuid5('v8:stock_fix:' || product_id) "
        'ORDER BY product_id, type'),
    'customer_ledger': await rows('SELECT customer_id, kind, amount, balance_after, ref_type, note FROM customer_ledger ORDER BY customer_id, kind'),
    'supplier_ledger': await rows('SELECT supplier_id, kind, amount, balance_after, note FROM supplier_ledger ORDER BY supplier_id, kind'),
    'goods_receipts': await rows('SELECT number, device_code, supplier_id, order_id, status, total, note FROM goods_receipts ORDER BY number'),
    'sync_conflicts': await rows("SELECT kind, entity, entity_id, details FROM sync_conflicts WHERE kind <> 'migration_v8' ORDER BY id"),
    'sync_flags': await rows('SELECT id, applying FROM sync_flags'),
    'sales': await rows('SELECT id, number, device_code FROM sales ORDER BY number'),
    'outbox': await rows('SELECT entity, entity_id, op FROM sync_outbox ORDER BY seq'),
    'caches': {
      'products': await rows('SELECT p.id AS id, (SELECT ROUND(TOTAL(b.qty_on_hand), 3) FROM stock_balances b '
          'WHERE b.product_id = p.id) AS stock_qty FROM products p ORDER BY p.id'),
      'customers': await rows('SELECT id, debt_balance, bonus_balance FROM customers ORDER BY id'),
      'suppliers': await rows('SELECT id, balance FROM suppliers ORDER BY id'),
      'gift_cards': await rows('SELECT id, code, balance, status FROM gift_cards ORDER BY id'),
    },
  };
}

