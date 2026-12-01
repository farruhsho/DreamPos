// The frozen v7 fixtures load, and their «v7 truth» recomputed by the current
// v7 code equals the recorded one (E5 G1a; guards the generator,
// test/fixtures/v7/GENERATOR.dart.txt). Later E5 groups compute the same
// truth with the v8 code after the migration; the recorded values never change.
import 'dart:convert';
import 'dart:io';

import 'package:dreampos/core/db/migration/legacy_v7/legacy_schema.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixture_loader.dart';
import 'v7_truth.dart';

void main() {
  tearDownAll(deleteFixtureTempDirs);

  test('legacy_schema.dart is schema_v7.sql', () {
    final statements = schemaV7Statements();
    expect([...legacyV7Tables.values, ...legacyV7Indexes.values, ...legacyV7Triggers.values], statements);
  });

  for (final name in v7Fixtures) {
    test('v7 fixture «$name»: loads as a v7 file and its truth is the v7 code\'s', () async {
      final file = loadV7Fixture(name);
      final db = openFixture(file);
      addTearDown(db.close);
      expect((await db.customSelect('PRAGMA user_version').getSingle()).data.values.first, 7);
      // the schema is exactly the frozen v7 one
      final master = await db
          .customSelect("SELECT sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%' "
              "ORDER BY CASE type WHEN 'table' THEN 0 WHEN 'index' THEN 1 ELSE 2 END, rowid")
          .get();
      expect([for (final r in master) r.read<String>('sql')], schemaV7Statements());
      expect((await db.customSelect('PRAGMA integrity_check').getSingle()).data.values.first, 'ok');
      final fk = await db.customSelect('PRAGMA foreign_key_check').get();
      expect(fk.isNotEmpty, fixturesWithDanglingRefs.contains(name),
          reason: fk.map((r) => r.data).join('\n'));

      final recorded = readTruthFile(name);
      final ctx = TruthContext.fromJson((recorded['context']! as Map).cast());
      final truth = await computeV7Truth(db, ctx);
      expect(canonicalJson(truth), canonicalJson(recorded['truth']));
    });
  }

  test('the rich fixture covers its edge cases', () async {
    final db = openFixture(loadV7Fixture('rich'));
    addTearDown(db.close);
    Future<int> n(String sql) async => (await db.customSelect(sql).getSingle()).data.values.first! as int;
    expect(await n("SELECT COUNT(*) FROM categories c WHERE c.parent_id IS NOT NULL AND NOT EXISTS "
        '(SELECT 1 FROM categories p WHERE p.id = c.parent_id)'), 1, reason: 'dangling category parent');
    expect(await n('SELECT COUNT(*) FROM (SELECT sku FROM products WHERE sku IS NOT NULL GROUP BY sku HAVING COUNT(*) > 1)'), 1);
    expect(await n("SELECT COUNT(*) FROM products WHERE unit = 'box'"), 1);
    expect(await n('SELECT COUNT(*) FROM products WHERE stock_qty < 0'), 1);
    expect(await n('SELECT COUNT(*) FROM products WHERE track_stock = 0'), 2);
    expect(await n("SELECT COUNT(*) FROM products WHERE barcode LIKE '200%'"), 1);
    expect(await n('SELECT COUNT(*) FROM products WHERE wholesale_price IS NOT NULL'), 2);
    expect(await n("SELECT COUNT(*) FROM goods_receipts WHERE status = 'reversed'"), 1);
    expect(await n("SELECT COUNT(*) FROM inventory_counts WHERE status = 'draft'"), 1);
    expect(await n("SELECT COUNT(*) FROM inventory_counts WHERE status = 'completed'"), 1);
    expect(await n('SELECT COUNT(*) FROM supplier_payments WHERE cancelled_at IS NOT NULL'), 1);
    expect(await n("SELECT COUNT(DISTINCT method) FROM supplier_payments WHERE method IN ('cash', 'card', 'transfer')"), 3);
    expect(await n("SELECT COUNT(*) FROM warranty_claims WHERE status = 'replaced'"), 1);
    expect(await n("SELECT COUNT(*) FROM warranty_claims WHERE status = 'received'"), 1);
    expect(await n("SELECT COUNT(*) FROM users WHERE role = 'supervisor'"), 1);
    expect(await n('SELECT COUNT(*) FROM users WHERE locked_until IS NOT NULL'), 1);
    expect(await n("SELECT COUNT(DISTINCT device_code) FROM sales WHERE device_code IN ('A', 'B')"), 2);
    expect(await n('SELECT COUNT(*) FROM shifts s WHERE s.register_id IS NOT NULL AND NOT EXISTS '
        '(SELECT 1 FROM registers r WHERE r.id = s.register_id)'), 1);
    expect(await n("SELECT COUNT(DISTINCT kind) FROM cash_movements"), 4);
    expect(await n('SELECT COUNT(*) FROM cash_movements c WHERE NOT EXISTS (SELECT 1 FROM shifts s WHERE s.id = c.shift_id)'), 1);
    expect(await n('SELECT COUNT(*) FROM sales WHERE shift_id IS NULL'), 1);
    expect(await n("SELECT COUNT(*) FROM customer_ledger WHERE kind = 'debt_payment' AND shift_id IS NULL"), 1);
    expect(await n("SELECT COUNT(*) FROM sales WHERE status = 'voided'"), 2);
    expect(await n("SELECT COUNT(DISTINCT refund_method) FROM returns"), 6);
    expect(await n('SELECT COUNT(*) FROM gift_cards WHERE sold_sale_id IS NULL'), 2);
    expect(await n("SELECT COUNT(*) FROM gift_card_sales WHERE status = 'voided'"), 1);
    expect(await n("SELECT COUNT(*) FROM stock_movements WHERE ref_type = 'sync'"), 1);
    expect(await n("SELECT COUNT(*) FROM customer_ledger WHERE ref_type = 'sync'"), 3);
    expect(await n('SELECT COUNT(*) FROM customers WHERE debt_balance < 0'), 1);
    expect(await n("SELECT COUNT(*) FROM settings WHERE key LIKE 'loyalty_%'"), 3);
    expect(await n('SELECT COUNT(*) FROM users WHERE commission_percent > 0 AND sales_plan > 0'), 2);
    expect(await n('SELECT COUNT(*) FROM sync_conflicts'), greaterThan(0));
    expect(await n('SELECT COUNT(*) FROM notifications'), greaterThan(0));
    expect(await n('SELECT COUNT(*) FROM audit_log'), greaterThan(0));
    final sales = (await db.customSelect('SELECT DISTINCT shift_id FROM sales').get()).length;
    expect(sales, greaterThan(5));
  });

  test('the parked receipts file of «rich» decodes and points at its products', () async {
    final carts = decodeParked(File('$v7FixtureDir/parked_carts.json').readAsStringSync());
    expect(carts, hasLength(2));
    final db = openFixture(loadV7Fixture('rich'));
    addTearDown(db.close);
    for (final c in carts) {
      for (final l in c.cart.lines) {
        expect(await (db.select(db.products)..where((p) => p.id.equals(l.productId))).getSingleOrNull(), isNotNull);
      }
    }
    expect(jsonDecode(File('$v7FixtureDir/parked_carts.json').readAsStringSync()), isA<List>());
  });
}
