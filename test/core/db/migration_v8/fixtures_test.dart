// The frozen v7 fixtures load as v7 files (E5 G1a; guards the generator,
// test/fixtures/v7/GENERATOR.dart.txt). Since E5 G1b the v7 code is gone:
// the «v7 truth» is computed by the code of this build AFTER the migration
// (framework_test.dart, every migrating fixture) and must equal the recorded
// one; the recorded values never change. Here the files are checked raw
// (sqlite3, no migration): v7 version, exactly the v7 schema, integrity, the
// dangling references of the rich family and orphan_notnull.
import 'dart:convert';
import 'dart:io';

import 'package:dreampos/core/db/migration/legacy_v7/legacy_schema.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import 'fixture_loader.dart';
import 'v7_truth.dart';

void main() {
  tearDownAll(deleteFixtureTempDirs);

  test('legacy_schema.dart is schema_v7.sql', () {
    final statements = schemaV7Statements();
    expect([...legacyV7Tables.values, ...legacyV7Indexes.values, ...legacyV7Triggers.values], statements);
  });

  for (final name in v7Fixtures) {
    test('v7 fixture «$name»: loads as a v7 file with exactly the v7 schema', () {
      final file = loadV7Fixture(name);
      final db = sql.sqlite3.open(file.path, mode: sql.OpenMode.readOnly);
      addTearDown(db.dispose);
      expect(db.userVersion, 7);
      final master = db.select("SELECT sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%' "
          "ORDER BY CASE type WHEN 'table' THEN 0 WHEN 'index' THEN 1 ELSE 2 END, rowid");
      expect([for (final r in master) r['sql'] as String], schemaV7Statements());
      expect(db.select('PRAGMA integrity_check').single.values.single, 'ok');
      final fk = db.select('PRAGMA foreign_key_check');
      expect(fk.isNotEmpty, fixturesWithDanglingRefs.contains(name), reason: fk.join('; '));
      final recorded = readTruthFile(name);
      expect(recorded['truth'], isA<Map>());
      expect(TruthContext.fromJson((recorded['context']! as Map).cast()), isNotNull);
    });
  }

  test('the rich fixture covers its edge cases', () async {
    final file = loadV7Fixture('rich');
    // the v7 columns of `users` leave the table in v8 (E5 G2a): read raw
    final raw = sql.sqlite3.open(file.path, mode: sql.OpenMode.readOnly);
    int v7(String q) => raw.select(q).single.values.first! as int;
    final unknownRoles = v7("SELECT COUNT(*) FROM users WHERE role = 'supervisor'");
    final locked = v7('SELECT COUNT(*) FROM users WHERE locked_until IS NOT NULL');
    // the dangling category parent is set to NULL by the migration (P6, E5
    // G3): read raw
    final danglingParent = v7("SELECT COUNT(*) FROM categories c WHERE c.parent_id IS NOT NULL AND NOT EXISTS "
        '(SELECT 1 FROM categories p WHERE p.id = c.parent_id)');
    // the product columns of v7 leave `products` in v8 (E5 G4): read raw
    final dupSku = v7('SELECT COUNT(*) FROM (SELECT sku FROM products WHERE sku IS NOT NULL GROUP BY sku HAVING COUNT(*) > 1)');
    final negative = v7('SELECT COUNT(*) FROM products WHERE stock_qty < 0');
    final internalCode = v7("SELECT COUNT(*) FROM products WHERE barcode LIKE '200%'");
    final wholesale = v7('SELECT COUNT(*) FROM products WHERE wholesale_price IS NOT NULL');
    final syncMov = v7("SELECT COUNT(*) FROM stock_movements WHERE ref_type = 'sync'");
    final danglingRegister = v7('SELECT COUNT(*) FROM shifts s WHERE s.register_id IS NOT NULL AND NOT EXISTS '
        '(SELECT 1 FROM registers r WHERE r.id = s.register_id)');
    raw.dispose();
    final db = openFixture(file);
    addTearDown(db.close);
    Future<int> n(String sql) async => (await db.customSelect(sql).getSingle()).data.values.first! as int;
    expect(danglingParent, 1, reason: 'dangling category parent');
    expect(dupSku, 1);
    expect(await n("SELECT COUNT(*) FROM products WHERE unit = 'box'"), 1);
    expect(negative, 1);
    expect(await n('SELECT COUNT(*) FROM products WHERE track_stock = 0'), 2);
    expect(internalCode, 1);
    expect(wholesale, 2);
    expect(await n("SELECT COUNT(*) FROM goods_receipts WHERE status = 'reversed'"), 1);
    expect(await n("SELECT COUNT(*) FROM inventory_counts WHERE status = 'draft'"), 1);
    expect(await n("SELECT COUNT(*) FROM inventory_counts WHERE status = 'completed'"), 1);
    expect(await n('SELECT COUNT(*) FROM supplier_payments WHERE cancelled_at IS NOT NULL'), 1);
    expect(await n("SELECT COUNT(DISTINCT method) FROM supplier_payments WHERE method IN ('cash', 'card', 'transfer')"), 3);
    expect(await n("SELECT COUNT(*) FROM warranty_claims WHERE status = 'replaced'"), 1);
    expect(await n("SELECT COUNT(*) FROM warranty_claims WHERE status = 'received'"), 1);
    expect(unknownRoles, 1);
    expect(locked, 1);
    expect(await n("SELECT COUNT(DISTINCT device_code) FROM sales WHERE device_code IN ('A', 'B')"), 2);
    // the dangling register of a v7 shift is mapped by step 5 (E5 G6): read raw
    expect(danglingRegister, 1);
    expect(await n("SELECT COUNT(DISTINCT kind) FROM cash_movements"), 4);
    expect(await n('SELECT COUNT(*) FROM cash_movements c WHERE NOT EXISTS (SELECT 1 FROM shifts s WHERE s.id = c.shift_id)'), 1);
    expect(await n('SELECT COUNT(*) FROM sales WHERE shift_id IS NULL'), 1);
    expect(await n("SELECT COUNT(*) FROM customer_ledger WHERE kind = 'debt_payment' AND shift_id IS NULL"), 1);
    expect(await n("SELECT COUNT(*) FROM sales WHERE status = 'voided'"), 2);
    expect(await n("SELECT COUNT(DISTINCT refund_method) FROM returns"), 6);
    expect(await n('SELECT COUNT(*) FROM gift_cards WHERE sold_sale_id IS NULL'), 2);
    expect(await n("SELECT COUNT(*) FROM gift_card_sales WHERE status = 'voided'"), 1);
    expect(syncMov, 1);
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
