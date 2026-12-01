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
import 'package:dreampos/core/db/aggregates.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/migration/legacy_v7/legacy_schema.dart';
import 'package:dreampos/core/db/migration/v8/migration_v8.dart' show v8DroppedIndexes;

import 'fixture_loader.dart';

/// The v7 indexes the v8 step replaces (M8: `ux_products_barcode`,
/// `ix_products_sku` since E5 G3): left out of the comparison.
final _dropped = {for (final (name, _) in v8DroppedIndexes) name};

/// The recorded facts without `user_version` (see the header) and without
/// the v7 indexes the v8 step drops.
Map<String, Object?> v4RecordedFacts(String name) {
  final f = {...readTruthFile(name, dir: v4FixtureDir)}..remove('user_version');
  f['indexes'] = [for (final i in f['indexes']! as List) if (!_dropped.contains('$i'.split(':').first)) i];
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
        if (legacyV7Indexes.containsKey(r['name'])) '${r['name']}: ${r['sql']}',
    ],
    'stock_movements': await rows('SELECT product_id, type, qty, qty_after, unit_cost, ref_type, ref_id, reason FROM stock_movements ORDER BY product_id, type'),
    'customer_ledger': await rows('SELECT customer_id, kind, amount, balance_after, ref_type, note FROM customer_ledger ORDER BY customer_id, kind'),
    'supplier_ledger': await rows('SELECT supplier_id, kind, amount, balance_after, note FROM supplier_ledger ORDER BY supplier_id, kind'),
    'goods_receipts': await rows('SELECT number, device_code, supplier_id, order_id, status, total, note FROM goods_receipts ORDER BY number'),
    'sync_conflicts': await rows("SELECT kind, entity, entity_id, details FROM sync_conflicts WHERE kind <> 'migration_v8' ORDER BY id"),
    'sync_flags': await rows('SELECT id, applying FROM sync_flags'),
    'sales': await rows('SELECT id, number, device_code FROM sales ORDER BY number'),
    'outbox': await rows('SELECT entity, entity_id, op FROM sync_outbox ORDER BY seq'),
    'caches': {
      'products': await rows('SELECT id, stock_qty FROM products ORDER BY id'),
      'customers': await rows('SELECT id, debt_balance, bonus_balance FROM customers ORDER BY id'),
      'suppliers': await rows('SELECT id, balance FROM suppliers ORDER BY id'),
      'gift_cards': await rows('SELECT id, code, balance, status FROM gift_cards ORDER BY id'),
    },
  };
}

