// E5 G3 — the catalog in v8 (DB §3.3, §3.5.2, §4.2, §4.4 M4, §4.6 I-M2,
// I-M6, I-M7, §4.7; E5_SCHEMA_FREEZE §2.3, Р-12, Р-28, Р-29, Р-39): every
// fixture gets one default variant per product, its barcode and its prices
// in the price register with the POS price equal to the v7 price; duplicate
// SKUs, unknown units, dangling category parents and missing suppliers are
// reported; the ONB-10 decision «make service»; two registers derive
// identical catalog rows and an unsent price edit wins after the exchange;
// M11 queues the rows of an unsent product edit; a level-3 file is completed
// by level 4; OrgFactory writes the same seed rows.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show GeneratedDatabase, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:dreampos/core/db/catalog_reads.dart';
import 'package:dreampos/core/db/catalog_store.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:dreampos/core/ids/effect_key.dart' show naturalId, v8MigrationId;
import 'package:dreampos/core/registries/conflict_kinds.g.dart';
import 'package:dreampos/modules/m01_tenancy/data/org_factory.dart';
import 'package:dreampos/modules/m08_pos/application/scan_lookup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import 'fixture_loader.dart';
import 'harness.dart';
import 'v7_truth.dart';

/// Fixtures that migrate (orphan_notnull is refused by P6).
final _migrating = [for (final f in v7Fixtures) if (f != 'orphan_notnull') f];

/// Rows of a closed v7 file.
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

/// The synced catalog tables (DB §4.7 п. 1).
const _catalogTables = [
  'units', 'brands', 'categories', 'product_variants', 'barcodes', 'price_lists', 'price_list_items', //
  'label_templates', 'product_suppliers', 'registers',
];

void main() {
  tearDownAll(deleteFixtureTempDirs);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('every fixture: variants, barcodes, prices, POS price = v7 price (I-M2, I-M6, I-M7)', () {
    for (final name in _migrating) {
      test('«$name»', () async {
        final f = loadV7Fixture(name);
        final v7 = _raw(f, 'SELECT * FROM products ORDER BY id');
        MigrationReport? report;
        final db = openWith(f, fixtureInputs(onReport: (r) => report = r));
        expect(await openError(db), isNull);
        addTearDown(db.close);
        final org = report!.orgId!;
        final reads = CatalogReads(db);
        for (final p in v7) {
          final id = p['id']! as String;
          // I-M2: the default variant with the product's id
          final v = (await rows(db, 'SELECT * FROM product_variants WHERE product_id = ?', [id])).single;
          expect([v['id'], v['is_default'], v['combo_key'], v['deleted_at']], [id, 1, '', p['deleted_at']]);
          expect([v['min_stock'], v['last_cost']], [p['min_stock'], p['cost_price']]);
          // I-M7: the barcode
          final codes = await rows(db, 'SELECT * FROM barcodes WHERE variant_id = ?', [id]);
          final code = (p['barcode'] as String?)?.trim();
          if (code == null || code.isEmpty) {
            expect(codes, isEmpty);
          } else {
            expect(codes.single['code'], p['barcode']);
            expect(codes.single['id'], v8MigrationId('barcode:$id'));
            expect(codes.single['source'], 'migration');
            expect(codes.single['kind'],
                code.length == 13 && code.startsWith('200') ? 'legacy_internal' : 'manufacturer');
          }
          // I-M6: the price rows; the POS price of a live product = v7 price
          final retail = await rows(db, "SELECT * FROM price_list_items WHERE variant_id = ? AND doc_type = 'migration' "
              'AND price_list_id = ?', [id, CatalogIds.retailList(org)]);
          expect(retail.single['price'], p['price']);
          final wholesale = await rows(db, 'SELECT * FROM price_list_items WHERE variant_id = ? AND price_list_id = ?',
              [id, CatalogIds.wholesaleList(org)]);
          expect(wholesale.length, p['wholesale_price'] == null ? 0 : 1);
          if (p['deleted_at'] == null) {
            expect(await posPriceOf(db, id), p['price'], reason: 'retail $id');
            expect(await posPriceOf(db, id, wholesale: true), p['wholesale_price'], reason: 'wholesale $id');
            final read = (await reads.byId(id))!;
            expect([read.price, read.wholesalePrice, read.barcode, read.supplierId],
                [p['price'], p['wholesale_price'], p['barcode'], (await _supplierOf(db, p))]);
          }
        }
        // the seed rows: units, the two lists, the label templates, Р-39
        final lists = await rows(db, 'SELECT * FROM price_lists ORDER BY sort_order');
        expect([for (final l in lists) [l['code'], l['is_default']]], [
          ['retail', 1],
          ['wholesale', 0]
        ]);
        expect(lists[1]['is_active'], v7.any((p) => p['wholesale_price'] != null && p['deleted_at'] == null) ? 1 : 0);
        expect((await rows(db, 'SELECT COUNT(*) AS n FROM label_templates')).single['n'], 3);
        expect((await rows(db, 'SELECT COUNT(*) AS n FROM units WHERE is_system = 1')).single['n'], systemUnits.length);
        expect(await rows(db, 'SELECT id FROM registers WHERE price_list_id IS NOT ?', [CatalogIds.retailList(org)]),
            isEmpty);
        // the old barcode / SKU indexes are gone; the catalog ones exist
        final idx = {for (final r in await rows(db, "SELECT name FROM sqlite_master WHERE type = 'index'")) r['name']};
        expect(idx.contains('ux_products_barcode') || idx.contains('ix_products_sku'), isFalse);
        expect(idx.containsAll(['ux_barcodes_code', 'ux_product_variants_sku', 'ix_categories_parent']), isTrue);
        // E5 G4 (was: «the mirrors are untouched»): the eight v7 columns left
        // `products` in the one rebuild of M5; their values live in the v8
        // rows checked above (stock, cost, minimum: stock_test.dart)
        final cols = {for (final r in await rows(db, "SELECT name FROM pragma_table_info('products')")) r['name']};
        expect(
            cols.intersection(
                {'sku', 'barcode', 'price', 'wholesale_price', 'supplier_id', 'stock_qty', 'cost_price', 'min_stock'}),
            isEmpty);
      });
    }
  });

  test('rich: duplicate SKU, dangling parent, missing supplier, weighed goods, the search index', () async {
    MigrationReport? report;
    // the v7 SKUs (the column leaves `products` in E5 G4): read raw
    final v7Dup = [
      for (final r in _raw(loadV7Fixture('rich'), "SELECT id FROM products WHERE TRIM(sku) = 'DUP-SKU' "
          'ORDER BY created_at, id'))
        r['id'],
    ];
    final (_, db) = await migrated('rich', inputs: fixtureInputs(onReport: (r) => report = r));
    addTearDown(db.close);
    // the older live product keeps DUP-SKU, the other one gets NULL + report
    final dup = [
      for (final id in v7Dup) (await rows(db, 'SELECT id, sku FROM product_variants WHERE id = ?', [id])).single,
    ];
    expect([for (final d in dup) d['sku']], ['DUP-SKU', null]);
    expect(report!.catalog.where((i) => i.code == 'sku_duplicate').single.data['product_id'], dup[1]['id']);
    // a dangling category parent: NULL + conflict (P6, Р-29)
    final cats = await rows(db, "SELECT id, parent_id FROM categories WHERE id = '458530a7-fa98-5c60-9654-b0d7641c3739'");
    expect(cats.single['parent_id'], isNull);
    expect(report!.danglingNullified.any((i) => i.data['table'] == 'categories'), isTrue);
    final fk = {for (final r in await rows(db, "PRAGMA foreign_key_list('categories')")) r['from']};
    expect(fk, contains('parent_id'));
    // the missing supplier: conflict, no link
    const lost = '48d2c976-db82-5926-94b1-6786d23305fd';
    expect(await rows(db, 'SELECT * FROM product_suppliers WHERE product_id = ?', [lost]), isEmpty);
    expect(
        await rows(db, 'SELECT * FROM sync_conflicts WHERE kind = ? AND entity = ? AND entity_id = ?',
            [ConflictKinds.migrationV8, 'products', lost]),
        hasLength(1));
    expect(report!.catalog.where((i) => i.code == 'supplier_missing'), hasLength(1));
    // weighed = kg goods; the untracked goods stay goods (default decision)
    expect(await rows(db, "SELECT id FROM products WHERE (unit = 'kg') <> is_weighted"), isEmpty);
    expect(await rows(db, "SELECT id FROM products WHERE type <> 'goods'"), isEmpty);
    expect(report!.counts['untracked_products'], 2);
    // catalog_fts (Р-12): one row per live variant, found by a word prefix
    if (await fts5Available(DriftLegacySql(db))) {
      final n = (await rows(db, 'SELECT COUNT(*) AS n FROM catalog_fts')).single['n'];
      final live = (await rows(db, 'SELECT COUNT(*) AS n FROM product_variants v JOIN products p ON p.id = v.product_id '
              'WHERE v.deleted_at IS NULL AND p.deleted_at IS NULL'))
          .single['n'];
      expect(n, live);
    }
  });

  test('an unknown unit code becomes a unit of kind count, with a report line', () async {
    final f = loadV7Fixture('rich');
    _exec(f, ["UPDATE products SET unit = 'crate' WHERE rowid = (SELECT MIN(rowid) FROM products)"]);
    MigrationReport? report;
    final db = openWith(f, fixtureInputs(onReport: (r) => report = r));
    expect(await openError(db), isNull);
    addTearDown(db.close);
    final u = (await rows(db, "SELECT * FROM units WHERE id = 'crate'")).single;
    expect([u['kind'], u['is_system'], u['name']], ['count', 0, 'crate']);
    expect(report!.catalog.where((i) => i.code == 'unit_unknown').single.data['unit'], 'crate');
  });

  test('ONB-10 «make service»: untracked goods become services (count, type, report)', () async {
    MigrationReport? report;
    final f = loadV7Fixture('rich');
    final untracked = [for (final r in _raw(f, 'SELECT id FROM products WHERE track_stock = 0 ORDER BY id')) r['id']];
    expect(untracked, hasLength(2));
    final db = openWith(
        f,
        V8MigrationInputs(
          orgId: fixtureOrgId,
          now: () => fixtureNow,
          decisions: const V8Decisions(trackStockZero: TrackStockZeroDecision.makeService),
          onReport: (r) => report = r,
        ));
    expect(await openError(db), isNull);
    addTearDown(db.close);
    expect([for (final r in await rows(db, "SELECT id FROM products WHERE type = 'service' ORDER BY id")) r['id']],
        untracked);
    expect(await rows(db, "SELECT id FROM products WHERE type = 'service' AND track_stock <> 0"), isEmpty);
    expect(report!.counts['products_made_service'], 2);
    expect(report!.catalog.where((i) => i.code == 'made_service').single.data['count'], 2);
    // per product: only the chosen one
    final f2 = loadV7Fixture('rich');
    final db2 = openWith(
        f2,
        V8MigrationInputs(
            orgId: fixtureOrgId,
            now: () => fixtureNow,
            decisions: V8Decisions(trackStockZeroByProduct: {
              untracked.first! as String: TrackStockZeroDecision.makeService,
            })));
    expect(await openError(db2), isNull);
    addTearDown(db2.close);
    expect([for (final r in await rows(db2, "SELECT id FROM products WHERE type = 'service'")) r['id']],
        [untracked.first]);
  });

  test('two registers of one shop derive identical catalog rows (connected A/B, standalone A/B)', () async {
    for (final (fixture, orgId) in [('connected', null), ('rich', fixtureOrgId)]) {
      final dir = fixtureTempDir();
      final a = loadV7Fixture(fixture, dir);
      final b = File('${dir.path}/b.sqlite');
      a.copySync(b.path);
      _exec(b, [
        "INSERT OR REPLACE INTO sync_state (key, value) VALUES ('device_id', 'b0000000-0000-4000-8000-00000000000b')",
        "INSERT OR REPLACE INTO settings (key, value) VALUES ('device_code', 'B')",
      ]);
      for (final f in [a, b]) {
        final db = openWith(f, fixtureInputs(orgId: orgId));
        expect(await openError(db), isNull);
        await db.close();
      }
      final da = rawDump(a), dbb = rawDump(b);
      for (final t in _catalogTables) {
        expect(jsonEncode(dbb[t]), jsonEncode(da[t]), reason: '$fixture $t');
        expect(da[t], isNotNull);
      }
      expect(jsonEncode(dbb['price_list_current']), jsonEncode(da['price_list_current']), reason: fixture);
    }
  });

  test('an unsent price edit gets the later price row and wins on both registers after the exchange', () async {
    final dir = fixtureTempDir();
    final a = loadV7Fixture('connected', dir);
    final pending = _raw(a, "SELECT entity_id AS id, MAX(at) AS at FROM sync_outbox WHERE synced_at IS NULL "
        "AND entity = 'products' AND op = 'upsert' GROUP BY entity_id ORDER BY entity_id");
    expect(pending, isNotEmpty);
    final pid = pending.first['id']! as String;
    // register B: the same shop where that edit was sent long ago (no unsent
    // edit, an older version)
    final b = File('${dir.path}/b.sqlite');
    a.copySync(b.path);
    _exec(b, [
      "INSERT OR REPLACE INTO sync_state (key, value) VALUES ('device_id', 'b0000000-0000-4000-8000-00000000000b')",
      "INSERT OR REPLACE INTO settings (key, value) VALUES ('device_code', 'B')",
      "UPDATE sync_outbox SET synced_at = 1 WHERE entity = 'products' AND entity_id = '$pid'",
      // the older price, without a new outbox row (triggers silenced)
      'UPDATE sync_flags SET applying = 1 WHERE id = 1',
      "UPDATE products SET price = price - 100 WHERE id = '$pid'",
      'UPDATE sync_flags SET applying = 0 WHERE id = 1',
      "INSERT OR REPLACE INTO sync_row_versions (entity, entity_id, version, device_id) VALUES "
          "('products', '$pid', 1700000000000, 'b0000000-0000-4000-8000-00000000000b')",
    ]);
    final newPrice = _raw(a, "SELECT price FROM products WHERE id = '$pid'").single['price'];
    final dbs = <AppDatabase>[];
    for (final f in [a, b]) {
      final db = openWith(f, fixtureInputs(orgId: null));
      expect(await openError(db), isNull);
      dbs.add(db);
    }
    addTearDown(() async {
      for (final d in dbs) {
        await d.close();
      }
    });
    final rowsA = await rows(dbs[0], 'SELECT * FROM price_list_items WHERE variant_id = ?', [pid]);
    final rowsB = await rows(dbs[1], 'SELECT * FROM price_list_items WHERE variant_id = ?', [pid]);
    expect(rowsA.single['valid_from'], greaterThan(rowsB.single['valid_from']! as int));
    expect(rowsA.single['id'], isNot(rowsB.single['id']));
    // the exchange: both rows on both registers (append-only, no LWW)
    for (final (to, from) in [(dbs[0], rowsB), (dbs[1], rowsA)]) {
      for (final r in from) {
        await to.customStatement(
            'INSERT INTO price_list_items (${r.keys.join(', ')}) VALUES (${List.filled(r.length, '?').join(', ')})',
            [...r.values]);
      }
      await recomputePriceCurrent(DriftLegacySql(to), variantIds: [pid], nowS: fixtureNow.millisecondsSinceEpoch ~/ 1000);
    }
    for (final d in dbs) {
      expect(await posPriceOf(d, pid), newPrice);
    }
  });

  test('M11: a product with an unsent v7 edit queues its variant, barcode, price rows and supplier link once',
      () async {
    final (f, db) = await migrated('connected', inputs: fixtureInputs(orgId: null));
    final pending = (await rows(db, "SELECT DISTINCT entity_id AS id FROM sync_outbox WHERE synced_at IS NULL "
            "AND entity = 'products' ORDER BY entity_id"))
        .map((r) => r['id']! as String)
        .toList();
    expect(pending, isNotEmpty);
    Future<List<Map<String, Object?>>> queued(GeneratedDatabase d) => rows(d,
        "SELECT entity, entity_id FROM sync_outbox WHERE synced_at IS NULL AND entity IN ('product_variants', "
        "'barcodes', 'price_list_items', 'product_suppliers') ORDER BY entity, entity_id");
    final q = await queued(db);
    for (final id in pending) {
      expect(q.where((r) => r['entity'] == 'product_variants' && r['entity_id'] == id), hasLength(1));
      final prices = await rows(db, 'SELECT id FROM price_list_items WHERE variant_id = ?', [id]);
      for (final p in prices) {
        expect(q.where((r) => r['entity_id'] == p['id']), hasLength(1));
      }
      for (final b in await rows(db, 'SELECT id FROM barcodes WHERE variant_id = ?', [id])) {
        expect(q.where((r) => r['entity_id'] == b['id']), hasLength(1));
      }
    }
    // nothing of a product without an unsent edit
    final others = await rows(db, 'SELECT id FROM product_variants WHERE id NOT IN (${List.filled(pending.length, '?').join(', ')})',
        pending);
    for (final o in others) {
      expect(q.where((r) => r['entity_id'] == o['id']), isEmpty);
    }
    await db.close();
    // a re-run of the level queues nothing twice
    _exec(f, ["UPDATE sync_state SET value = '0' WHERE key = 'schema_v8_level'"]);
    final db2 = openWith(f, fixtureInputs(orgId: null));
    expect(await openError(db2), isNull);
    addTearDown(db2.close);
    expect(await queued(db2), q);
  });

  test('level 3 -> 4: products the level-3 build wrote get their catalog rows; old truths unchanged', () async {
    final f = loadV7Fixture('rich');
    final level3 = openWith(f, const V8MigrationInputs(orgId: fixtureOrgId, untilLevel: 3));
    expect(await openError(level3), isNull);
    expect((await rows(level3, "SELECT value FROM sync_state WHERE key = 'schema_v8_level'")).single['value'], '3');
    expect(await rows(level3, "SELECT name FROM sqlite_master WHERE name = 'product_variants'"), isEmpty);
    // the level-3 build: a product in the v7 columns only
    await level3.customStatement(
        "INSERT INTO products (id, created_at, updated_at, name, sku, barcode, unit, price, cost_price, wholesale_price) "
        "VALUES ('level3-product', 1790000000, 1790000000, 'Товар уровня 3', 'L3-SKU', '4600000000017', 'kg', 2500, "
        '1500, 2000)');
    await level3.close();
    final recorded = readTruthFile('rich');
    final db = openWith(f, fixtureInputs());
    expect(await openError(db), isNull);
    addTearDown(db.close);
    expect((await rows(db, "SELECT value FROM sync_state WHERE key = 'schema_v8_level'")).single['value'],
        '$kV8MigrationLevel');
    final p = (await CatalogReads(db).byId('level3-product'))!;
    expect([p.price, p.wholesalePrice, p.sku, p.barcode], [2500, 2000, 'L3-SKU', '4600000000017']);
    expect((await rows(db, "SELECT is_weighted FROM products WHERE id = 'level3-product'")).single['is_weighted'], 1);
    expect(await lookupScan(db, '4600000000017'), isNotNull);
    final truth = await computeV7Truth(db, TruthContext.fromJson((recorded['context']! as Map).cast()));
    final old = {...(truth['products']! as Map)}..remove('level3-product');
    expect(canonicalJson(old), canonicalJson((recorded['truth']! as Map)['products']));
  });

  test('a new organization (OrgFactory) has the catalog seed rows of a migrated one', () async {
    final (_, migratedDb) = await migrated('rich');
    addTearDown(migratedDb.close);
    final fresh = AppDatabase(NativeDatabase.memory(setup: registerSqlFunctions),
        V8MigrationInputs(onCreate: (s) => OrgFactory.raw(s).ensure(orgId: fixtureOrgId, at: kV8SeedTs)));
    addTearDown(fresh.close);
    Future<List<String>> shape(GeneratedDatabase d, String t, [String where = '1']) async => [
          for (final r in await rows(d, 'SELECT * FROM $t WHERE $where ORDER BY id'))
            jsonEncode({
              for (final e in r.entries)
                if (!{'created_at', 'updated_at', 'is_active'}.contains(e.key)) e.key: e.value,
            }),
        ];
    expect(await shape(fresh, 'units', 'is_system = 1'), await shape(migratedDb, 'units', 'is_system = 1'));
    for (final t in ['price_lists', 'label_templates']) {
      expect(await shape(fresh, t), await shape(migratedDb, t), reason: t);
    }
    // the ids of DB §4.2 / §3.5.2
    expect(CatalogIds.productSupplier('p', 's'), naturalId('prod_sup', ['p', null, 's']));
    expect(CatalogIds.retailList(fixtureOrgId), v8MigrationId('price_list:retail:$fixtureOrgId'));
  });
}

/// The supplier a live v7 product keeps (null when its supplier is missing).
Future<String?> _supplierOf(AppDatabase db, Map<String, Object?> p) async {
  final s = p['supplier_id'] as String?;
  if (s == null) return null;
  final r = await rows(db, 'SELECT 1 FROM suppliers WHERE id = ?', [s]);
  return r.isEmpty ? null : s;
}
