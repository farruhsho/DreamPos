// Business-fact projection of a database (E5 G1a; replaces the Э4 shadow
// comparison with the frozen legacy services): what a document did, without
// ids, timestamps or table layout details —
//  * row counts per table and per kind / status / method column;
//  * journal sums per kind (stock qty, customer and supplier ledgers, cash
//    operations, payments, refunds);
//  * stock, cost and price per product; customer, supplier and gift card
//    balances;
//  * numbered documents by «<device code>#<number>» with their status and
//    totals;
//  * the audit action sequence and the outbox (entity, op) multiset;
//  * counters.
// Entities are named by their seeded ids (fixed in the scenario seeds), gift
// cards by code, documents by number. test/posting/golden_v7/<scenario>.json
// holds the projection of the v7 legacy services after every step of the
// shadow scenarios; the posting engine must reproduce it (golden_harness.dart).
// When later E5 groups change the tables, they change the queries here so
// that the projection of the same business facts stays the same. E5 G4: the
// journal is read as v7 wrote it — `sale_void` (the stock back of a voided
// sale) counts as v7's `return`, the value-only movements of v8
// (`cost_adjustment`: the true-up of a receipt into a negative stock, the
// cost of the product card) are not v7 facts; stock and cost of a product
// come from `stock_balances` / the average cost as the app reads it.
import 'dart:convert';

import 'package:dreampos/core/db/catalog_reads.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/migration/legacy_v7/legacy_schema.dart' show legacyV7Tables;

/// Discriminator columns: `rows.<table>.<column>=<value>` counts.
const _kinds = <String, String>{
  'stock_movements': 'type',
  'customer_ledger': 'kind',
  'supplier_ledger': 'kind',
  'cash_movements': 'kind',
  'sale_payments': 'method',
  'gift_card_sale_payments': 'method',
  'supplier_payments': 'method',
  'sales': 'status',
  'returns': 'refund_method',
  'gift_card_sales': 'status',
  'gift_cards': 'status',
  'goods_receipts': 'status',
  'purchase_orders': 'status',
  'inventory_counts': 'status',
  'warranty_claims': 'status',
  'shifts': 'status',
  'notifications': 'kind',
  'sync_conflicts': 'kind',
};

/// Journal sums: `sum.<table>.<group>` of the amount column per group column.
const _sums = <(String table, String group, String amount)>[
  ('stock_movements', _v7MovementType, 'qty'),
  ('customer_ledger', 'kind', 'amount'),
  ('supplier_ledger', 'kind', 'amount'),
  ('cash_movements', 'kind', 'amount'),
  ('sale_payments', 'method', 'amount'),
  ('gift_card_sale_payments', 'method', 'amount'),
  ('supplier_payments', "method || CASE WHEN cancelled_at IS NULL THEN '' ELSE '.cancelled' END", 'amount'),
  ('returns', 'refund_method', 'total'),
  ('sale_items', "'all'", 'qty'),
  ('return_items', "'all'", 'amount'),
  ('goods_receipt_items', "'all'", 'qty'),
];

/// Numbered documents: `doc.<table>.<code>#<number>` with these columns.
const _documents = <String, List<String>>{
  'sales': [
    'status',
    'subtotal',
    'discount_total',
    'total',
    'cost_total',
    'vat_total',
    'paid_total',
    'change_due',
    'bonus_earned',
    'refunded_total',
    'promo_code',
    'customer_id',
    'void_reason',
  ],
  'returns': ['total', 'refund_method', 'restock', 'reason'],
  'shifts': ['status', 'opening_cash', 'expected_cash', 'counted_cash'],
  'goods_receipts': ['status', 'total', 'supplier_id', 'supplier_invoice', 'reverse_reason'],
  'purchase_orders': ['status', 'total', 'paid'],
  'gift_card_sales': ['status', 'amount', 'change_due', 'void_reason'],
  'inventory_counts': ['status'],
  'warranty_claims': ['status', 'resolution'],
};

/// The v7 `type` of a v8 movement (E5 G4).
const _v7MovementType = "CASE WHEN type = 'sale_void' THEN 'return' ELSE type END";

/// The v8 movements v7 never wrote (value only, `qty = 0`).
const _valueOnly = "type NOT IN ('cost_adjustment', 'cost_adjustment_reversal')";

/// The projection of [db] (a flat, JSON-ready map; keys sorted by the caller).
Future<Map<String, Object?>> factProjection(AppDatabase db) async {
  Future<List<Map<String, Object?>>> q(String sql) async => [for (final r in await db.customSelect(sql).get()) r.data];
  Object? num6(Object? v) => v is double ? double.parse(v.toStringAsFixed(6)) : v;
  final out = <String, Object?>{};

  final tables = [
    for (final r in await q("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name"))
      r['name']! as String,
  ];
  for (final t in tables) {
    if (t == 'sync_outbox' || t == 'audit_log') continue;
    // the goldens record the v7 tables (E5 G1a); the tables E5 adds are
    // projected by the group that writes them
    if (!legacyV7Tables.containsKey(t)) continue;
    out['rows.$t'] = switch (t) {
      // v7 kept the device-local keys in `settings` (device_settings since
      // E5 G1b; `org_id` is new) ...
      'settings' => ((await q('SELECT COUNT(*) AS n FROM settings')).single['n']! as int) +
          // (org_id: G1b; own_device_id: the installation id of the first
          // audit row, E5 G2b — neither exists in v7)
          ((await q("SELECT COUNT(*) AS n FROM device_settings WHERE key NOT IN ('org_id', 'own_device_id')"))
              .single['n']! as int),
      // ... and had no migration keys in sync_state
      'sync_state' => (await q("SELECT COUNT(*) AS n FROM sync_state WHERE key NOT IN ('schema_v8_level', 'v8_epoch')"))
          .single['n'],
      'stock_movements' => (await q('SELECT COUNT(*) AS n FROM stock_movements WHERE $_valueOnly')).single['n'],
      // E5 G5: the antipode of a reversal is a v8 document (v7 reversed in
      // place); the manual corrections are spot counts (v7: a movement)
      'goods_receipts' => (await q('SELECT COUNT(*) AS n FROM goods_receipts WHERE $_notAntipode')).single['n'],
      'inventory_counts' => (await q("SELECT COUNT(*) AS n FROM inventory_counts WHERE $_notSpot")).single['n'],
      'inventory_count_items' => (await q('SELECT COUNT(*) AS n FROM inventory_count_items WHERE count_id IN '
              "(SELECT id FROM inventory_counts WHERE $_notSpot)"))
          .single['n'],
      _ => (await q('SELECT COUNT(*) AS n FROM "$t"')).single['n'],
    };
  }
  for (final e in _kinds.entries) {
    final stock = e.key == 'stock_movements';
    final where = switch (e.key) {
      'stock_movements' => ' WHERE $_valueOnly',
      'goods_receipts' => ' WHERE $_notAntipode',
      'inventory_counts' => ' WHERE $_notSpot',
      _ => '',
    };
    for (final r in await q('SELECT ${stock ? _v7MovementType : e.value} AS k, COUNT(*) AS n FROM ${e.key}$where '
        'GROUP BY 1')) {
      out['rows.${e.key}.${e.value}=${r['k']}'] = r['n'];
    }
  }
  for (final (t, group, amount) in _sums) {
    final where = t == 'stock_movements' ? ' AND $_valueOnly' : '';
    for (final r in await q('SELECT $group AS k, SUM($amount) AS s FROM $t WHERE deleted_at IS NULL$where GROUP BY 1')) {
      out['sum.$t.${r['k']}'] = num6(r['s']);
    }
  }
  // E5 G3: the price from the price register as the POS reads it (a deleted
  // product: its last price row); stock and cost still from `products`
  const list = '(SELECT id FROM price_lists WHERE is_default = 1 AND deleted_at IS NULL ORDER BY created_at, id LIMIT 1)';
  final v8 = (await q("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'price_list_current'")).isNotEmpty;
  final price = v8
      ? 'CASE WHEN p.deleted_at IS NULL THEN COALESCE(${CatalogSql.priceIn(list)}, 0) ELSE (SELECT i.price FROM '
          'price_list_items i WHERE i.price_list_id = $list AND i.variant_id = p.id ORDER BY i.valid_from DESC, '
          'i.created_at DESC, i.id DESC LIMIT 1) END'
      : 'p.price';
  for (final r in await q('SELECT p.id AS id, COALESCE(${CatalogSql.stockQty()}, 0) AS stock_qty, '
      'COALESCE(${CatalogSql.costPrice()}, 0) AS cost_price, $price AS price FROM products p')) {
    out['product.${r['id']}'] = {'stock_qty': num6(r['stock_qty']), 'cost_price': r['cost_price'], 'price': r['price']};
  }
  for (final r in await q('SELECT id, debt_balance, bonus_balance, total_spent, visits FROM customers')) {
    out['customer.${r['id']}'] = {
      'debt': r['debt_balance'],
      'bonus': r['bonus_balance'],
      'total_spent': r['total_spent'],
      'visits': r['visits'],
    };
  }
  for (final r in await q('SELECT id, balance FROM suppliers')) {
    out['supplier.${r['id']}'] = r['balance'];
  }
  for (final r in await q('SELECT code, initial_amount, balance, status, customer_id FROM gift_cards')) {
    out['gift.${r['code']}'] = {
      'initial': r['initial_amount'],
      'balance': r['balance'],
      'status': r['status'],
      'customer': r['customer_id'],
    };
  }
  for (final e in _documents.entries) {
    final where = switch (e.key) {
      'goods_receipts' => ' WHERE $_notAntipode',
      'inventory_counts' => ' WHERE $_notSpot',
      _ => '',
    };
    for (final r in await q("SELECT ifnull(device_code, '') AS c, number, ${e.value.join(', ')} FROM ${e.key}$where")) {
      out['doc.${e.key}.${r['c']}#${r['number']}'] = {for (final c in e.value) c: num6(r[c])};
    }
  }
  out['audit'] = [for (final r in await q('SELECT action FROM audit_log ORDER BY rowid')) r['action']];
  for (final r in await q('SELECT entity, op, COUNT(*) AS n FROM sync_outbox WHERE NOT ('
      "(entity = 'goods_receipts' AND entity_id IN (SELECT id FROM goods_receipts WHERE NOT ($_notAntipode))) OR "
      "(entity IN ('inventory_counts', 'inventory_count_items') AND entity_id IN (SELECT id FROM inventory_counts "
      "WHERE NOT ($_notSpot) UNION SELECT i.id FROM inventory_count_items i JOIN inventory_counts c ON c.id = i.count_id "
      "WHERE NOT ($_notSpot)))) GROUP BY entity, op")) {
    // the v7 entities (E5 G2a: a user also queues its role, PIN and limit
    // rows, and the first owner fills `organizations.primary_owner_user_id`;
    // the goldens record v7 facts, the access rows are checked by
    // test/core/db/migration_v8/access_test.dart)
    if (!legacyV7Tables.containsKey(r['entity'])) continue;
    // E5 G2b: the journal and the conflicts are synced since v8; v7 kept
    // them local. The journal is the `audit` fact above; its outbox rows
    // follow it one to one (test/core/db/migration_v8/audit_conflicts_test).
    if (r['entity'] == 'audit_log' || r['entity'] == 'sync_conflicts') continue;
    out['outbox.${r['entity']}.${r['op']}'] = r['n'];
  }
  for (final r in await q('SELECT name, value FROM counters')) {
    out['counter.${r['name']}'] = r['value'];
  }
  return out;
}

/// A goods receipt of v7's layout (not an antipode, E5 G5).
const _notAntipode = 'reversal_of IS NULL';

/// A count of v7's layout (not a spot count of a manual correction, E5 G5).
const _notSpot = "kind <> 'spot'";

/// Value of a removed key in a [factDelta].
const removedFact = '<removed>';

/// Keys of [after] that differ from [before] (removed keys → [removedFact]).
Map<String, Object?> factDelta(Map<String, Object?> before, Map<String, Object?> after) => {
      for (final k in {...before.keys, ...after.keys})
        if (!after.containsKey(k))
          k: removedFact
        else if (!before.containsKey(k) || factsJson(before[k]) != factsJson(after[k]))
          k: after[k],
    };

/// JSON with sorted keys (golden files, exact comparison).
String factsJson(Object? v) => const JsonEncoder.withIndent(' ').convert(_sorted(v));

Object? _sorted(Object? v) => switch (v) {
      Map() => {for (final k in (v.keys.map((k) => '$k').toList()..sort())) k: _sorted(v[k])},
      Iterable() => [for (final e in v) _sorted(e)],
      _ => v,
    };
