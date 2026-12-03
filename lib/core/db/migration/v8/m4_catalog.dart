// Migration step M4 «Каталог» (DB §4.4 M4, §4.2, §3.3; E5_SCHEMA_FREEZE
// §2.3, §3 `categories` / `products`, Р-12, Р-28, Р-29, Р-39; E5 G3).
//
//  * the catalog rows of the organization: system units (+ the unknown unit
//    codes of `products.unit`), the retail (default) and wholesale price
//    lists, the label templates `small` / `medium` / `large` (the same rows
//    as OrgFactory, catalog_store.dart);
//  * ONE rebuild of `categories` in its final shape (FK `parent_id`;
//    `is_active = 1`, `non_returnable = 0`); a dangling parent was set to
//    NULL by P6 with a `migration_v8` conflict (Р-29);
//  * for every product without its default variant (the products of v7 and
//    of a level-3 file; recorded in `v8_legacy_rows`): the default variant
//    (`id = products.id`; a SKU taken by an older live product -> NULL +
//    report), the barcode, the retail / wholesale price rows at the version
//    time of the user part of the row (`_v8_price_from`), the default
//    supplier link (a supplier that does not exist -> `migration_v8`
//    conflict, no link), the new product columns (`is_weighted` = unit kg)
//    and the ONB-10 decision «make service» for `track_stock = 0`;
//  * `registers.price_list_id` = the retail list (Р-39);
//  * `price_list_current` (M10 recompute) and `catalog_fts` (step 23).
// `products` keeps its v7 columns as mirrors: its one rebuild is G4's.
// Derived rows take the time stamps of their product row (Р-28).
import '../../catalog_store.dart';
import '../legacy_v7/legacy_sql.dart';
import 'ddl.dart';
import 'inputs.dart';
import 'm3_access.dart' show hasTempTable;
import 'migration_v8.dart';
import 'report.dart';

/// `_v7_products` (DB §4.4 M0): the product columns v8 moves (G3: SKU,
/// barcode, prices, supplier; G4: stock, cost, minimum).
const m4ProductsSnapshot = M0Snapshot('_v7_products', {
  'products': [
    'id', 'sku', 'barcode', 'price', 'cost_price', 'wholesale_price', 'stock_qty', 'min_stock', 'supplier_id', //
    'unit', 'track_stock', 'created_at', 'updated_at', 'deleted_at',
  ],
}, 'SELECT id, sku, barcode, price, cost_price, wholesale_price, stock_qty, min_stock, supplier_id, unit, '
    'track_stock, created_at, updated_at, deleted_at FROM products');

/// The products this run derives catalog rows for (temp table).
const m4ProductsTable = '_v8_m4_products';

Future<void> m4Catalog(V8Run run) async {
  final db = run.db;
  final c = run.ctx;
  // (a re-run of the level after the rebuild of `products`, E5 G4, finds
  // the lists already there: the flag does not matter then)
  final hasWholesale = (await legacyColumnNames(db, 'products')).contains('wholesale_price') &&
      (await db.select('SELECT 1 FROM products WHERE wholesale_price IS NOT NULL AND deleted_at IS NULL LIMIT 1'))
          .isNotEmpty;
  await seedOrgCatalog(db,
      org: c.org, ts: c.seedTs, locale: c.locale, currency: c.currency, wholesaleActive: hasWholesale);

  // ONE rebuild of `categories` in its final v8 shape (DB §1.12 п. 2b),
  // skipped on a v8 shape.
  if (!(await legacyColumnNames(db, 'categories')).contains('is_active')) {
    await db.exec('DROP TABLE IF EXISTS categories_v8');
    await db.exec(v8CategoriesDdl);
    await db.exec(
        'INSERT INTO categories_v8 (id, created_at, updated_at, deleted_at, name, parent_id, color, sort_order, '
        'is_active, non_returnable, ikpu_code_default) SELECT id, created_at, updated_at, deleted_at, name, parent_id, '
        'color, sort_order, 1, 0, NULL FROM categories');
    await db.exec('DROP TABLE categories');
    await db.exec('ALTER TABLE categories_v8 RENAME TO categories');
  }
  for (final sql in v8CategoriesIndexes) {
    await db.exec(sql);
  }

  // The products without their default variant: every product of a v7 file
  // (and of a file of level ≤ 3); none on a re-run of level 4.
  await db.exec('DROP TABLE IF EXISTS temp.$m4ProductsTable');
  await db.exec('CREATE TEMP TABLE $m4ProductsTable (id TEXT PRIMARY KEY)');
  if (await hasTempTable(db, '_v7_products')) {
    await db.exec('INSERT INTO $m4ProductsTable (id) SELECT p.id FROM _v7_products p '
        'WHERE NOT EXISTS (SELECT 1 FROM product_variants v WHERE v.id = p.id)');
    await db.exec("INSERT OR IGNORE INTO v8_legacy_rows (table_name, row_id) SELECT 'products', id FROM $m4ProductsTable");
  }
  final n = await db.select('SELECT COUNT(*) AS n FROM $m4ProductsTable');
  run.report.counts['products_migrated'] = (n.first['n']! as num).toInt();
  if (!await hasTempTable(db, '_v7_products')) {
    // a re-run of the level after the rebuild of `products` (E5 G4): no v7
    // product columns, nothing to derive
    run.report.counts['untracked_products'] = 0;
    run.report.counts['products_made_service'] = 0;
    await db.exec('UPDATE registers SET price_list_id = ? WHERE price_list_id IS NULL', [CatalogIds.retailList(c.org)]);
    return;
  }

  // Units: unit codes outside the system list (Qty.units of 1.x has six;
  // a hand-made file could hold any text) -> a unit of kind `count`.
  final unknown = await db.select(
      'SELECT DISTINCT p.unit AS u FROM _v7_products p JOIN $m4ProductsTable d ON d.id = p.id '
      'WHERE p.unit NOT IN (SELECT id FROM units) ORDER BY p.unit');
  for (final u in unknown) {
    final code = '${u['u']}';
    await db.exec(
        'INSERT OR IGNORE INTO units (id, created_at, updated_at, name, kind, is_fractional, decimals, is_system, '
        "is_active) VALUES (?, ?, ?, ?, 'count', 0, 0, 0, 1)",
        [code, c.seedTs, c.seedTs, code.length > 30 ? code.substring(0, 30) : code]);
    run.report.catalog.add(ReportItem('unit_unknown', {'unit': code}));
  }

  // Default variants (DB §3.3.5): id = product id; the SKU of a deleted
  // product is kept as it is (the unique index covers live rows only), a
  // live one goes to the oldest live product of that SKU.
  await db.exec(
      'INSERT OR IGNORE INTO product_variants (id, created_at, updated_at, deleted_at, product_id, sku, name_suffix, '
      'combo_key, is_default, is_active, sort_order, min_stock, last_cost) SELECT p.id, p.created_at, p.updated_at, '
      "p.deleted_at, p.id, CASE WHEN p.deleted_at IS NOT NULL THEN NULLIF(TRIM(p.sku), '') END, NULL, '', 1, 1, 0, "
      'p.min_stock, p.cost_price FROM _v7_products p JOIN $m4ProductsTable d ON d.id = p.id');
  final skus = await db.select(
      "SELECT p.id AS id, TRIM(p.sku) AS sku, ROW_NUMBER() OVER (PARTITION BY TRIM(p.sku) ORDER BY p.created_at, p.id) "
      'AS rn FROM _v7_products p JOIN $m4ProductsTable d ON d.id = p.id '
      "WHERE p.deleted_at IS NULL AND NULLIF(TRIM(p.sku), '') IS NOT NULL ORDER BY TRIM(p.sku), rn");
  final kept = <String, String>{};
  for (final s in skus) {
    final id = '${s['id']}', sku = '${s['sku']}';
    final taken = await db.select(
        'SELECT id FROM product_variants WHERE sku = ? AND deleted_at IS NULL AND id <> ? LIMIT 1', [sku, id]);
    if ((s['rn']! as num).toInt() == 1 && taken.isEmpty) {
      await db.exec('UPDATE product_variants SET sku = ? WHERE id = ?', [sku, id]);
      kept[sku] = id;
    } else {
      run.report.catalog.add(ReportItem('sku_duplicate', {
        'sku': sku,
        'product_id': id,
        'kept_by': kept[sku] ?? (taken.isEmpty ? null : taken.first['id']),
      }));
    }
  }

  // Barcodes (DB §3.3.9): one row per non-empty v7 barcode.
  await db.exec(
      'INSERT OR IGNORE INTO barcodes (id, created_at, updated_at, deleted_at, variant_id, code, symbology, kind, '
      "qty_factor, is_primary, source) SELECT dp_uuid5('v8:barcode:' || p.id), p.created_at, p.updated_at, "
      'p.deleted_at, p.id, p.barcode, ${barcodeSymbologySql('p.barcode')}, ${barcodeKindSql('p.barcode')}, 1, 1, '
      "'migration' FROM _v7_products p JOIN $m4ProductsTable d ON d.id = p.id "
      "WHERE p.barcode IS NOT NULL AND TRIM(p.barcode) <> ''");

  // Prices (DB §4.2): valid from the version of the user part of the row
  // (an unsent edit -> the sync version -> updated_at; ms / 1000), never
  // from `updated_at` alone (a stock movement moves it).
  await db.exec('DROP TABLE IF EXISTS temp._v8_price_from');
  final pending = await hasTempTable(db, '_v8_pending');
  await db.exec(
      'CREATE TEMP TABLE _v8_price_from AS SELECT p.id AS product_id, COALESCE('
      "${pending ? "(SELECT pe.upsert_at / 1000 FROM _v8_pending pe WHERE pe.entity = 'products' AND pe.entity_id = p.id "
          'AND pe.upsert_at IS NOT NULL), ' : ''}"
      "(SELECT rv.version / 1000 FROM sync_row_versions rv WHERE rv.entity = 'products' AND rv.entity_id = p.id), "
      'p.updated_at) AS valid_from FROM _v7_products p JOIN $m4ProductsTable d ON d.id = p.id');
  for (final (code, column, listId) in [
    (PriceListCodes.retail, 'price', CatalogIds.retailList(c.org)),
    (PriceListCodes.wholesale, 'wholesale_price', CatalogIds.wholesaleList(c.org)),
  ]) {
    await db.exec(
        'INSERT OR IGNORE INTO price_list_items (id, created_at, updated_at, deleted_at, price_list_id, variant_id, '
        'product_id, unit_id, min_qty, price, currency_code, valid_from, doc_type, doc_id, effect_date, business_date) '
        "SELECT dp_uuid5('v8:price:$code:' || p.id || ':' || f.valid_from || ':' || p.$column), p.created_at, "
        "p.created_at, p.deleted_at, ?, p.id, p.id, NULL, 0, p.$column, ?, f.valid_from, '${PriceDocTypes.migration}', "
        "NULL, f.valid_from, date(f.valid_from + ?, 'unixepoch') FROM _v7_products p JOIN $m4ProductsTable d "
        'ON d.id = p.id JOIN _v8_price_from f ON f.product_id = p.id WHERE p.$column IS NOT NULL',
        [listId, c.currency, c.tzOffsetS]);
  }

  // The default supplier (DB §3.5.2): only to a supplier that exists (v7 had
  // no FK); else a `migration_v8` conflict and no link.
  await db.exec(
      'INSERT OR IGNORE INTO product_suppliers (id, created_at, updated_at, deleted_at, product_id, variant_id, '
      "supplier_id, pack_factor, is_default, is_active) SELECT dp_uuid5('prod_sup:' || p.id || ':*:' || p.supplier_id), "
      'p.created_at, p.updated_at, p.deleted_at, p.id, NULL, p.supplier_id, 1, 1, 1 FROM _v7_products p '
      'JOIN $m4ProductsTable d ON d.id = p.id WHERE p.supplier_id IN (SELECT id FROM suppliers)');
  for (final r in await db.select(
      'SELECT p.id AS id, p.supplier_id AS s FROM _v7_products p JOIN $m4ProductsTable d ON d.id = p.id '
      "WHERE p.supplier_id IS NOT NULL AND p.supplier_id <> '' AND p.supplier_id NOT IN (SELECT id FROM suppliers) "
      'ORDER BY p.id')) {
    await run.conflict('products', '${r['id']}', {'reason': 'supplier_missing', 'supplier_id': r['s']});
    run.report.catalog.add(ReportItem('supplier_missing', {'product_id': r['id'], 'supplier_id': r['s']}));
  }

  // The new product columns (DB §4.4 M4): weighed goods are the kg goods
  // (the 1.x register already asks their weight); the rest keep the defaults.
  await db.exec(
      "UPDATE products SET is_weighted = CASE WHEN unit = 'kg' THEN 1 ELSE 0 END WHERE id IN (SELECT id FROM "
      '$m4ProductsTable)');

  // ONB-10 «товары без учёта остатка» (РВ-18 (1), OQ-E5-01): the default
  // keeps them untracked; «make service» turns them into services
  // (`type = service`, still untracked). «Track with stock 0» is M5's (G4).
  final decisions = run.inputs.decisions;
  final untracked = await db.select(
      'SELECT p.id AS id FROM products p JOIN $m4ProductsTable d ON d.id = p.id WHERE p.track_stock = 0 '
      "AND p.type = 'goods' ORDER BY p.id");
  var services = 0;
  for (final r in untracked) {
    final id = '${r['id']}';
    final decision = decisions.trackStockZeroByProduct[id] ?? decisions.trackStockZero;
    if (decision != TrackStockZeroDecision.makeService) continue;
    await db.exec("UPDATE products SET type = 'service' WHERE id = ?", [id]);
    services++;
  }
  run.report.counts['untracked_products'] = untracked.length;
  if (services > 0) {
    run.report.catalog.add(ReportItem('made_service', {'count': services}));
  }
  run.report.counts['products_made_service'] = services;

  // Р-39: every register sells from the retail list.
  await db.exec('UPDATE registers SET price_list_id = ? WHERE price_list_id IS NULL', [CatalogIds.retailList(c.org)]);
}

/// M10 (DB §4.4 M10): `price_list_current` of the whole file.
Future<void> m4RecomputePrices(V8Run run) => recomputePriceCurrent(run.db, nowS: run.ctx.nowS);

/// Step 23 (DB §8.3; Р-12): `catalog_fts` when the build has FTS5, rebuilt
/// from the catalog; without FTS5 the search stays LIKE (D-017).
Future<void> step23CatalogFts(V8Run run) async {
  final db = run.db;
  if (!await fts5Available(db)) {
    run.report.warnings.add(const ReportItem('fts5_unavailable'));
    return;
  }
  // built once: the services keep it current afterwards, so a re-run of the
  // level leaves it as it is (idempotency, DB §4.1 п. 2)
  if (await catalogFtsExists(db)) return;
  await db.exec(v8CatalogFtsDdl);
  await refreshCatalogFts(db);
}

/// M11 (DB §4.4 M11 (2)): for every product of this run with an unsent v7
/// edit, its default variant, barcode, the price rows of that version and
/// the default supplier link.
Future<List<(String, String)>> m11CatalogRows(V8Run run) async {
  final db = run.db;
  if (!await hasTempTable(db, '_v8_pending') || !await hasTempTable(db, m4ProductsTable)) return const [];
  final out = <(String, String)>[];
  final products = await db.select(
      "SELECT pe.entity_id AS id FROM _v8_pending pe JOIN $m4ProductsTable d ON d.id = pe.entity_id "
      "WHERE pe.entity = 'products' ORDER BY pe.entity_id");
  for (final p in products) {
    final id = '${p['id']}';
    out.add(('product_variants', id));
    for (final (table, sql) in [
      ('barcodes', 'SELECT id FROM barcodes WHERE variant_id = ? AND source = \'migration\' ORDER BY id'),
      (
        'price_list_items',
        "SELECT i.id FROM price_list_items i JOIN _v8_price_from f ON f.product_id = i.product_id "
            "AND f.valid_from = i.valid_from WHERE i.product_id = ? AND i.doc_type = 'migration' ORDER BY i.id",
      ),
      ('product_suppliers', 'SELECT id FROM product_suppliers WHERE product_id = ? ORDER BY id'),
    ]) {
      for (final r in await db.select(sql, [id])) {
        out.add((table, '${r['id']}'));
      }
    }
  }
  return out;
}
