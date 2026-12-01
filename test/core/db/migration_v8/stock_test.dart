// E5 G4 — the stock in v8 (DB §3.4, §4.4 M5, §4.6 I-M3 … I-M5, §8.5 V18,
// V20; INVENTORY_LOGIC ПР-ИЛ-19, §13.1, §14.3; E5_SCHEMA_FREEZE §2.4, §3,
// §5 `dp_writeoff_reason`): every movement of v7 is kept with its document
// (`doc_type` / `doc_id` from `ref_type` / `ref_id`, the warranty
// replacement by its legacy id, `sale_void`), its value and its write-off
// reason code; the stock of every product equals its v7 cache and its value
// round(stock_qty × cost_price) at any sign (one opening value document);
// a cache difference of v7 is aligned by one `stock_fix`; the ONB-10
// decision «track with stock 0»; `products` loses its eight v7 columns;
// a movement changed by the migration rolls it back; a level-4 file and the
// rows its build wrote are completed by level 5; the write-off reason table
// knows the texts of every version and language.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/migration/v8/m5_stock.dart';
import 'package:dreampos/core/db/migration/v8/writeoff_reasons.g.dart';
import 'package:dreampos/core/db/stock_store.dart';
import 'package:dreampos/core/ids/effect_key.dart' show v8MigrationId;
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import 'fixture_loader.dart';
import 'harness.dart';
import 'v7_truth.dart';

/// Fixtures that migrate (orphan_notnull is refused by P6).
final _migrating = [for (final f in v7Fixtures) if (f != 'orphan_notnull') f];

List<Map<String, Object?>> _raw(File f, String q) {
  final c = sql.sqlite3.open(f.path, mode: sql.OpenMode.readOnly);
  try {
    return [for (final r in c.select(q)) {for (final k in r.keys) k: r[k]}];
  } finally {
    c.dispose();
  }
}

void _exec(File f, List<String> statements) {
  final c = sql.sqlite3.open(f.path);
  try {
    for (final s in statements) {
      c.execute(s);
    }
  } finally {
    c.dispose();
  }
}

const _docOf = {
  'receipt': 'goods_receipts',
  'purchase': 'purchase_orders',
  'sale': 'sales',
  'void': 'sales',
  'return': 'returns',
  'count': 'inventory_counts',
  'sync': 'sync_opening',
};

void _eq(Object? a, Object? b, String reason) => expect(a, b, reason: reason);

void main() {
  tearDownAll(deleteFixtureTempDirs);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('every fixture: journal, stock and value kept (I-M3, I-M3a, I-M4, I-M5, V18, V20)', () {
    for (final name in _migrating) {
      test('«$name»', () async {
        final f = loadV7Fixture(name);
        final v7Mov = {for (final m in _raw(f, 'SELECT * FROM stock_movements')) m['id']! as String: m};
        final v7Prod = _raw(f, 'SELECT * FROM products ORDER BY id');
        final claims = {for (final c in _raw(f, 'SELECT id FROM warranty_claims')) c['id']! as String};
        MigrationReport? report;
        final db = openWith(f, fixtureInputs(onReport: (r) => report = r));
        expect(await openError(db), isNull);
        addTearDown(db.close);
        final legacy = DriftLegacySql(db);
        final wh = (await rows(db, "SELECT id FROM warehouses WHERE code = 'MAIN'")).single['id'];

        // the journal of v7 (I-M3): every row, its document, value, reason
        final now = {for (final m in await rows(db, 'SELECT * FROM stock_movements')) m['id']! as String: m};
        final warranty = {for (final c in claims) legacyEffectIdOf('warranty_replacement', c): c};
        for (final e in v7Mov.entries) {
          final m = now[e.key];
          expect(m, isNotNull, reason: 'movement ${e.key} kept');
          final v = e.value;
          final claim = warranty[e.key];
          expect([m!['product_id'], m['variant_id'], m['qty'], m['qty_after'], m['unit_cost'], m['reason'], m['user_id']],
              [v['product_id'], v['product_id'], v['qty'], v['qty_after'], v['unit_cost'], v['reason'], v['user_id']]);
          expect([m['created_at'], m['updated_at'], m['deleted_at'], m['effect_date']],
              [v['created_at'], v['updated_at'], v['deleted_at'], v['created_at']]);
          expect(m['warehouse_id'], wh);
          expect(m['doc_type'], claim != null ? 'warranty_claims' : (_docOf[v['ref_type']] ?? 'legacy_manual'));
          expect(m['doc_id'],
              claim ?? (const {'receipt', 'purchase', 'sale', 'void', 'return', 'count'}.contains(v['ref_type']) ? v['ref_id'] : null));
          expect(m['type'], v['type'] == 'return' && v['ref_type'] == 'void' ? 'sale_void' : v['type']);
          expect(m['cost_amount'], ((v['qty']! as num) * (v['unit_cost']! as num)).round().toInt());
          expect(m['cost_estimated'], 0);
          expect(m['reason_code'],
              claim != null ? 'warranty_replacement' : (v['type'] == 'writeoff' ? writeoffReasonCode(v['reason'] as String?) : null));
        }
        // the rows the migration added are the stock_fix / opening value ones (I-M3a)
        final added = now.keys.where((id) => !v7Mov.containsKey(id)).toList();
        for (final id in added) {
          final m = now[id]!;
          expect(id == v8MigrationId('stock_fix:${m['product_id']}') || id == v8MigrationId('opening_value:${m['variant_id']}'),
              isTrue, reason: 'added movement $id');
        }
        // the stock and its value (I-M4, I-M5) at any sign; the minimum and
        // the last cost of the variant
        for (final p in v7Prod) {
          final id = p['id']! as String;
          final qty = (p['stock_qty']! as num).toDouble(), cost = (p['cost_price']! as num).toInt();
          final b = (await rows(db, 'SELECT ROUND(TOTAL(qty_on_hand), 3) AS q, CAST(TOTAL(value) AS INTEGER) AS v '
                  'FROM stock_balances WHERE variant_id = ?', [id]))
              .single;
          if (p['track_stock'] == 1) expect((b['q']! as num).toDouble(), closeTo(qty, 0.0005), reason: 'qty $id');
          expect(b['v'], (qty * cost).round(), reason: 'value $id');
          if (qty < 0) expect((b['v']! as num) <= 0, isTrue, reason: 'negative stock -> negative value $id');
          final v = (await rows(db, 'SELECT min_stock, last_cost FROM product_variants WHERE id = ?', [id])).single;
          expect([v['min_stock'], v['last_cost']], [p['min_stock'], p['cost_price']]);
        }
        // V18 and V20 are empty
        expect(await stockBalanceMismatches(legacy), isEmpty);
        expect(await v20(legacy), isEmpty);
        // the opening value document: one line and one movement per delta
        final opening = await rows(db, 'SELECT * FROM cost_adjustments WHERE id = ?', [openingValueDocId(report!.orgId!)]);
        final lines = await rows(db, 'SELECT * FROM cost_adjustment_items ORDER BY line_no');
        final openingMov = await rows(db, "SELECT * FROM stock_movements WHERE doc_type = 'cost_adjustments'");
        expect(lines.length, openingMov.length);
        expect(lines.length, report!.counts['opening_value_lines']);
        if (lines.isEmpty) {
          expect(opening, isEmpty);
        } else {
          final o = opening.single;
          expect([o['number'], o['device_code'], o['status'], o['reason_code']], [0, null, 'posted', 'migration_opening']);
          expect(o['total_amount'], lines.fold<int>(0, (s, l) => s + (l['amount']! as int)));
          for (final m in openingMov) {
            expect([m['type'], m['qty'], m['doc_id']], ['cost_adjustment', 0, o['id']]);
          }
        }
        // `products` lost its eight v7 columns; `unit` references `units`
        final cols = {for (final r in await rows(db, "SELECT name FROM pragma_table_info('products')")) r['name']};
        expect(cols.intersection({'sku', 'barcode', 'price', 'wholesale_price', 'supplier_id', 'stock_qty', 'cost_price', 'min_stock'}),
            isEmpty);
        expect({for (final r in await rows(db, "PRAGMA foreign_key_list('products')")) r['from']}, contains('unit'));
        final mcols = {for (final r in await rows(db, "SELECT name FROM pragma_table_info('stock_movements')")) r['name']};
        expect(mcols.intersection({'ref_type', 'ref_id'}), isEmpty);
      });
    }
  });

  test('rich: the warranty replacement, the write-off reasons, the voids, negative stock', () async {
    MigrationReport? report;
    final f = loadV7Fixture('rich');
    final claim = _raw(f, "SELECT id FROM warranty_claims WHERE status = 'replaced'").single['id']! as String;
    final (_, db) = await migrated('rich', inputs: fixtureInputs(onReport: (r) => report = r));
    addTearDown(db.close);
    final w = (await rows(db, 'SELECT * FROM stock_movements WHERE id = ?', [legacyEffectIdOf('warranty_replacement', claim)])).single;
    expect([w['doc_type'], w['doc_id'], w['reason_code'], w['type']], ['warranty_claims', claim, 'warranty_replacement', 'writeoff']);
    final other = (await rows(db, "SELECT reason_code FROM stock_movements WHERE type = 'writeoff' AND reason = 'damage'")).single;
    expect(other['reason_code'], 'other');
    expect(await rows(db, "SELECT id FROM stock_movements WHERE type = 'sale_void'"), hasLength(2));
    expect(report!.stock.where((i) => i.code == 'negative_stock_value'), hasLength(1));
    expect(report!.stock.where((i) => i.code == 'opening_value'), hasLength(1));
    expect(report!.counts['stock_fix'], 0);
  });

  test('a cache difference of v7 gets one stock_fix (sync_opening) with qty = stock_qty − Σ (I-M3a, I-M4)', () async {
    final f = loadV7Fixture('rich');
    final p = _raw(f, 'SELECT id, stock_qty, cost_price FROM products WHERE track_stock = 1 AND deleted_at IS NULL '
            'ORDER BY id LIMIT 1')
        .single;
    final id = p['id']! as String;
    _exec(f, ["UPDATE products SET stock_qty = stock_qty + 1.5 WHERE id = '$id'"]);
    MigrationReport? report;
    final db = openWith(f, fixtureInputs(onReport: (r) => report = r));
    expect(await openError(db), isNull);
    addTearDown(db.close);
    final fix = (await rows(db, 'SELECT * FROM stock_movements WHERE id = ?', [v8MigrationId('stock_fix:$id')])).single;
    expect([fix['doc_type'], fix['type'], fix['qty'], fix['unit_cost']], ['sync_opening', 'adjustment', 1.5, p['cost_price']]);
    expect(await rows(db, "SELECT id FROM stock_movements WHERE doc_type = 'sync_opening' AND id = ?", [v8MigrationId('stock_fix:$id')]),
        hasLength(1));
    final b = (await rows(db, 'SELECT ROUND(TOTAL(qty_on_hand), 3) AS q FROM stock_balances WHERE variant_id = ?', [id])).single;
    expect((b['q']! as num).toDouble(), closeTo((p['stock_qty']! as num).toDouble() + 1.5, 0.0005));
    expect(report!.stock.where((i) => i.code == 'stock_fix').single.data['products'], 1);
  });

  test('ONB-10 «track with stock 0»: untracked goods become tracked with stock 0 and value 0, reported', () async {
    final f = loadV7Fixture('rich');
    final untracked = [for (final r in _raw(f, 'SELECT id FROM products WHERE track_stock = 0 ORDER BY id')) r['id']! as String];
    expect(untracked, hasLength(2));
    MigrationReport? report;
    final db = openWith(
        f,
        V8MigrationInputs(
          orgId: fixtureOrgId,
          now: () => fixtureNow,
          decisions: const V8Decisions(trackStockZero: TrackStockZeroDecision.trackWithZero),
          onReport: (r) => report = r,
        ));
    expect(await openError(db), isNull);
    addTearDown(db.close);
    for (final id in untracked) {
      final p = (await rows(db, 'SELECT track_stock, type FROM products WHERE id = ?', [id])).single;
      expect([p['track_stock'], p['type']], [1, 'goods']);
      final b = await rows(db, 'SELECT ROUND(TOTAL(qty_on_hand), 3) AS q, CAST(TOTAL(value) AS INTEGER) AS v '
          'FROM stock_balances WHERE variant_id = ?', [id]);
      expect([b.single['q'], b.single['v']], [0.0, 0]);
    }
    expect(report!.counts['products_tracked_with_zero'], 2);
    expect(report!.stock.where((i) => i.code == 'tracked_with_zero').single.data['count'], 2);
    // the default (keep untracked) changes nothing
    final (_, db2) = await migrated('rich');
    addTearDown(db2.close);
    for (final id in untracked) {
      expect((await rows(db2, 'SELECT track_stock FROM products WHERE id = ?', [id])).single['track_stock'], 0);
    }
  });

  test('a movement changed by the migration rolls it back (I-M3 fatal): the file stays v7', () async {
    final f = loadV7Fixture('rich');
    final pristine = rawDump(f);
    final db = openWith(f, fixtureInputs(afterStep: {
      'M5': (s) => s.exec('UPDATE stock_movements SET qty = qty + 1 WHERE rowid = (SELECT MIN(rowid) FROM stock_movements)'),
    }));
    final err = await openError(db);
    await db.close();
    expect(err, isA<MigrationFailure>().having((e) => e.code, 'code', ErrorCodes.migrationCheckFailed));
    expect((err! as MigrationFailure).details['check'], anyOf('I-M3', 'I-M3a', 'I-M4', 'V18'));
    expectValidV7(f, pristine, _eq);
  });

  test('level 4 -> 5: the stock the level-4 build wrote is carried over; old truths unchanged', () async {
    final f = loadV7Fixture('rich');
    final level4 = openWith(f, const V8MigrationInputs(orgId: fixtureOrgId, untilLevel: 4));
    expect(await openError(level4), isNull);
    expect((await rows(level4, "SELECT value FROM sync_state WHERE key = 'schema_v8_level'")).single['value'], '4');
    expect(await rows(level4, "SELECT name FROM sqlite_master WHERE name = 'stock_balances'"), isEmpty);
    // the level-4 build: a product with its v7 stock cache and a receipt
    // movement of the v7 shape (and its catalog rows)
    for (final s in [
      "INSERT INTO products (id, created_at, updated_at, name, unit, price, cost_price, stock_qty, min_stock) "
          "VALUES ('level4-product', 1790000000, 1790000000, 'Товар уровня 4', 'pcs', 2500, 1500, 3, 1)",
      "INSERT INTO product_variants (id, created_at, updated_at, product_id, combo_key, is_default, is_active, sort_order, "
          "min_stock, last_cost) VALUES ('level4-product', 1790000000, 1790000000, 'level4-product', '', 1, 1, 0, 1, 1500)",
      "INSERT INTO stock_movements (id, created_at, updated_at, product_id, type, qty, qty_after, unit_cost, ref_type, ref_id) "
          "VALUES ('level4-move', 1790000000, 1790000000, 'level4-product', 'receipt', 3, 3, 1400, 'manual', NULL)",
    ]) {
      await level4.customStatement(s);
    }
    await level4.close();
    final recorded = readTruthFile('rich');
    final db = openWith(f, fixtureInputs());
    expect(await openError(db), isNull);
    addTearDown(db.close);
    expect((await rows(db, "SELECT value FROM sync_state WHERE key = 'schema_v8_level'")).single['value'], '$kV8MigrationLevel');
    final m = (await rows(db, "SELECT * FROM stock_movements WHERE id = 'level4-move'")).single;
    expect([m['doc_type'], m['cost_amount'], m['variant_id']], ['legacy_manual', 4200, 'level4-product']);
    final b = (await rows(db, "SELECT qty_on_hand, value FROM stock_balances WHERE variant_id = 'level4-product'")).single;
    expect([b['qty_on_hand'], b['value']], [3.0, 4500]);
    expect(await stockBalanceMismatches(DriftLegacySql(db)), isEmpty);
    final truth = await computeV7Truth(db, TruthContext.fromJson((recorded['context']! as Map).cast()));
    final old = {...(truth['products']! as Map)}..remove('level4-product');
    expect(canonicalJson(old), canonicalJson((recorded['truth']! as Map)['products']));
    expect(canonicalJson(truth['stock_value']), isNot(canonicalJson((recorded['truth']! as Map)['stock_value'])),
        reason: 'the new product is valued');
  });

  test('two registers of one shop derive the same stock rows (deterministic ids and times)', () async {
    final dir = fixtureTempDir();
    final a = loadV7Fixture('connected', dir);
    final b = File('${dir.path}${Platform.pathSeparator}b.sqlite');
    a.copySync(b.path);
    _exec(b, ["INSERT OR REPLACE INTO sync_state (key, value) VALUES ('device_id', 'b0000000-0000-4000-8000-00000000000b')"]);
    final dumps = <List<String>>[];
    for (final file in [a, b]) {
      final db = openWith(file, fixtureInputs(orgId: null));
      expect(await openError(db), isNull);
      dumps.add([
        for (final t in ['stock_movements', 'cost_adjustments', 'cost_adjustment_items', 'products', 'product_variants'])
          for (final r in await rows(db, 'SELECT * FROM $t ORDER BY id')) '$t $r',
      ]);
      await db.close();
    }
    expect(dumps[1], dumps[0]);
  });

  group('dp_writeoff_reason: the texts of every version and language', () {
    test('current texts of the four languages', () {
      const expected = {
        'Брак': 'defect', 'Просрочка': 'expired', 'Порча': 'spoilage', 'Недостача': 'shortage', //
        'Личное потребление': 'internal_use', 'Defect': 'defect', 'Expired': 'expired', 'Spoiled': 'spoilage',
        'Shortage': 'shortage', 'Personal use': 'internal_use',
      };
      for (final e in expected.entries) {
        expect(writeoffReasonCode(e.key), e.value, reason: e.key);
        expect(writeoffReasonCode('  ${e.key.toUpperCase()}  '), e.value, reason: 'normalised ${e.key}');
        expect(writeoffReasonCode('${e.key}: разбили при выгрузке'), e.value, reason: 'with a comment ${e.key}');
      }
      expect(writeoffReasonCode('damage'), 'other');
      expect(writeoffReasonCode(null), 'other');
    });

    test('every text of the frozen table (all versions, 4 languages) maps through the SQL function', () async {
      final (_, db) = await migrated('empty');
      addTearDown(db.close);
      for (final e in writeoffReasonCodes.entries) {
        final r = (await rows(db, 'SELECT dp_writeoff_reason(?) AS c', [e.key.toLowerCase()])).single;
        expect(r['c'], e.value, reason: e.key);
      }
      expect(writeoffReasonCodes.values.toSet(), containsAll(['defect', 'expired', 'spoilage', 'shortage', 'internal_use']));
    });

    test('every current ARB reason is in the frozen table', () {
      const keys = {
        'invReasonDefect': 'defect',
        'invReasonExpired': 'expired',
        'invReasonSpoiled': 'spoilage',
        'invReasonShortage': 'shortage',
        'invReasonPersonalUse': 'internal_use',
      };
      var seen = 0;
      for (final f in Directory('lib/l10n/src').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.arb')) continue;
        final text = f.readAsStringSync();
        for (final k in keys.entries) {
          final m = RegExp('"${k.key}"\\s*:\\s*"([^"]*)"').firstMatch(text);
          if (m == null) continue;
          seen++;
          expect(writeoffReasonCode(m.group(1)), k.value, reason: '${f.path} ${k.key}');
        }
      }
      expect(seen, 20, reason: '5 reasons × 4 languages');
    });
  });
}

/// `effectId(kind, source)` of v5-v7 (database.dart).
String legacyEffectIdOf(String kind, String source) => effectId(kind, source);
