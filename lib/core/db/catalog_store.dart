// Storage primitives of the v8 catalog (DATABASE_SCHEMA §3.3, §3.5.2, §7.2;
// E5 G3): ids and seed rows of an organization (units, price lists, label
// templates), the price register cache `price_list_current`, the default
// variant / primary barcode / price / default supplier rows the product card
// writes, and the local search index `catalog_fts`.
//
// Raw SQL over [LegacySql] so the same statements serve the migration (M4,
// step 23), OrgFactory / DemoSeeder, the owner services (ProductsRepo M04,
// ReceiptService M07) and sync apply (SyncAggregates.recompute). The callers
// own the transaction; the change-capture triggers queue the synced rows.
// Shared low-level storage, like conflict_writer.dart: the business rules
// (permissions, validation, audit) stay in the services.
import 'package:uuid/uuid.dart';

import '../ids/effect_key.dart';
import 'migration/legacy_v7/legacy_sql.dart';
import 'migration/v8/context.dart' show countryOffsets;
import 'migration/v8/seed_names.dart';

/// Codes of the seeded price lists (DB §3.3.10).
abstract final class PriceListCodes {
  static const retail = 'retail';
  static const wholesale = 'wholesale';
}

/// `doc_type` of the price register rows (DB §1.9 legacy set; §3.3.11).
abstract final class PriceDocTypes {
  /// Rows of the v7 -> v8 migration (M4).
  static const migration = 'migration';

  /// A price set on the product card, the bulk price dialog or a CSV import:
  /// a row of the product itself until the revaluation document of BL
  /// ПР-БЛ2-02 has its poster (OQ-E5-62).
  static const products = 'products';

  /// The new retail price of a goods receipt line (DB §3.3.11).
  static const goodsReceipts = 'goods_receipts';
}

/// Deterministic ids of the catalog seed / migration rows (DB §4.2).
abstract final class CatalogIds {
  static String retailList(String org) => v8MigrationId('price_list:retail:$org');
  static String wholesaleList(String org) => v8MigrationId('price_list:wholesale:$org');
  static String labelTemplate(String preset, String org) => v8MigrationId('label_template:$preset:$org');

  /// The barcode row made from `products.barcode` (M4).
  static String migrationBarcode(String productId) => v8MigrationId('barcode:$productId');

  /// The price row made from `products.price` / `wholesale_price` (M4).
  static String migrationPrice(String listCode, String productId, int validFrom, int price) =>
      v8MigrationId('price:$listCode:$productId:$validFrom:$price');

  /// `naturalId('prod_sup', product_id, variant_id ?? '*', supplier_id)` (DB §3.5.2).
  static String productSupplier(String productId, String supplierId, {String? variantId}) =>
      naturalId('prod_sup', [productId, variantId, supplierId]);
}

/// A unit of the system list (DB §3.3.3).
final class SystemUnit {
  const SystemUnit(this.code, this.kind, {this.fractional = false, this.decimals = 0, this.base, this.factor});

  final String code;
  final String kind;
  final bool fractional;
  final int decimals;
  final String? base;
  final double? factor;
}

/// The system units seeded for every organization (DB §3.3.3): the six codes
/// of 1.x (`Qty.units`, `g` not fractional as `Qty.isFractional`) and five
/// new ones.
const systemUnits = <SystemUnit>[
  SystemUnit('pcs', 'count'),
  SystemUnit('kg', 'weight', fractional: true, decimals: 3),
  SystemUnit('g', 'weight'),
  SystemUnit('l', 'volume', fractional: true, decimals: 3),
  SystemUnit('m', 'length', fractional: true, decimals: 3),
  SystemUnit('pack', 'count'),
  SystemUnit('box', 'count'),
  SystemUnit('pair', 'count'),
  SystemUnit('set', 'count'),
  SystemUnit('ml', 'volume', base: 'l', factor: 0.001),
  SystemUnit('m2', 'area', fractional: true, decimals: 3),
];

/// Label template presets (DB §3.3.15): the A4 grids of 1.x.
const labelPresets = <({String preset, int cols, int rows, double w, double h})>[
  (preset: 'small', cols: 4, rows: 10, w: 52, h: 29),
  (preset: 'medium', cols: 3, rows: 8, w: 70, h: 37),
  (preset: 'large', cols: 2, rows: 5, w: 105, h: 59),
];

/// Elements of a seeded price tag (DB §3.3.15 `layout_json`): the fields the
/// 1.x price tag prints.
const labelLayoutJson = '{"elements":["name","price","barcode","sku","date"]}';

/// Inserts (INSERT OR IGNORE) the catalog rows every organization has: the
/// system units, the retail (default) and wholesale price lists, the label
/// templates. Stamped [ts] (`:seed_ts`, Р-28), named in the document
/// language [locale] (`seed_names.dart`), prices in [currency].
/// [wholesaleActive]: the wholesale list is active (the migration: the file
/// has a wholesale price; a new organization: no). [quiet]: with the change
/// capture silenced (a new organization, OrgFactory).
Future<void> seedOrgCatalog(LegacySql db,
    {required String org,
    required int ts,
    required String locale,
    required String currency,
    bool wholesaleActive = false,
    bool quiet = false}) async {
  if (quiet) {
    // a new organization: identical rows on every register, never queued
    // (the migration silences the triggers itself, M0)
    final flag = await db.select('SELECT applying FROM sync_flags WHERE id = 1');
    if (flag.isNotEmpty) {
      await db.exec('UPDATE sync_flags SET applying = 1 WHERE id = 1');
      try {
        await seedOrgCatalog(db, org: org, ts: ts, locale: locale, currency: currency, wholesaleActive: wholesaleActive);
      } finally {
        await db.exec('UPDATE sync_flags SET applying = ? WHERE id = 1', [flag.first['applying']]);
      }
      return;
    }
  }
  final unitNames = unitSeedNames[locale] ?? unitSeedNames['ru']!;
  for (final u in systemUnits) {
    await db.exec(
        'INSERT OR IGNORE INTO units (id, created_at, updated_at, name, kind, is_fractional, decimals, base_unit_id, '
        'factor_to_base, is_system, is_active) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 1)',
        [u.code, ts, ts, unitNames[u.code], u.kind, u.fractional ? 1 : 0, u.decimals, u.base, u.factor]);
  }
  final names = priceListSeedNames[locale] ?? priceListSeedNames['ru']!;
  await db.exec(
      'INSERT OR IGNORE INTO price_lists (id, created_at, updated_at, code, name, kind, currency_code, includes_vat, '
      "rounding_step, rounding_mode, is_default, is_active, sort_order) VALUES (?, ?, ?, ?, ?, 'retail', ?, 1, 0, "
      "'none', 1, 1, 0)",
      [CatalogIds.retailList(org), ts, ts, PriceListCodes.retail, names.retail, currency]);
  await db.exec(
      'INSERT OR IGNORE INTO price_lists (id, created_at, updated_at, code, name, kind, currency_code, includes_vat, '
      "rounding_step, rounding_mode, is_default, is_active, sort_order) VALUES (?, ?, ?, ?, ?, 'wholesale', ?, 1, 0, "
      "'none', 0, ?, 1)",
      [CatalogIds.wholesaleList(org), ts, ts, PriceListCodes.wholesale, names.wholesale, currency, wholesaleActive ? 1 : 0]);
  final labelNames = labelTemplateSeedNames[locale] ?? labelTemplateSeedNames['ru']!;
  for (final p in labelPresets) {
    await db.exec(
        'INSERT OR IGNORE INTO label_templates (id, created_at, updated_at, name, kind, output, width_mm, height_mm, '
        "grid_cols, grid_rows, layout_json, is_system, is_default, is_active) VALUES (?, ?, ?, ?, 'price_tag', "
        "'pdf_a4', ?, ?, ?, ?, ?, 1, ?, 1)",
        [
          CatalogIds.labelTemplate(p.preset, org), ts, ts, labelNames[p.preset], p.w, p.h, p.cols, p.rows, //
          labelLayoutJson, p.preset == 'medium' ? 1 : 0,
        ]);
  }
}

/// Id of the default retail price list (`is_default = 1`; the oldest when a
/// joined file holds two organizations' lists, OQ-E5-38).
const defaultPriceListSql =
    '(SELECT id FROM price_lists WHERE is_default = 1 AND deleted_at IS NULL ORDER BY created_at, id LIMIT 1)';

/// Id of the wholesale price list (code `wholesale`).
const wholesalePriceListSql = "(SELECT id FROM price_lists WHERE code = 'wholesale' AND deleted_at IS NULL "
    'ORDER BY created_at, id LIMIT 1)';

Future<String?> _one(LegacySql db, String sql, [List<Object?> args = const []]) async {
  final r = await db.select(sql, args);
  if (r.isEmpty) return null;
  final v = r.first.values.first;
  return v == null ? null : '$v';
}

Future<String?> defaultPriceListId(LegacySql db) => _one(db, 'SELECT $defaultPriceListSql');
Future<String?> wholesalePriceListId(LegacySql db) => _one(db, 'SELECT $wholesalePriceListSql');

/// Base currency of the organization (`UZS` without one).
Future<String> baseCurrencyOf(LegacySql db) async =>
    await _one(db, 'SELECT base_currency_code FROM organizations WHERE deleted_at IS NULL ORDER BY created_at, id '
        'LIMIT 1') ??
    'UZS';

/// Fixed UTC offset (seconds) of the organization's country for business
/// dates (DB §1.5; the migration's `:tz_offset_s`).
Future<int> tzOffsetOf(LegacySql db) async {
  final c = await _one(
      db, 'SELECT country_code FROM organizations WHERE deleted_at IS NULL ORDER BY created_at, id LIMIT 1');
  return countryOffsets[c] ?? countryOffsets['UZ']!;
}

/// `YYYY-MM-DD` of [seconds] at [offsetS].
String businessDateOf(int seconds, int offsetS) {
  final d = DateTime.fromMillisecondsSinceEpoch((seconds + offsetS) * 1000, isUtc: true);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
}

// ------------------------------------------------------------ price_list_current

/// Rebuilds `price_list_current` (DB §3.3.12) for [variantIds] (all variants
/// when null) by the rule of DB §3.3.11: per key (list, variant, unit,
/// min_qty) the live row with the greatest (`valid_from`, `created_at`, `id`)
/// among the rows in force. In force: `valid_from <= now`, where «now» of a
/// key is lifted to the latest migration row of that key (the v7 price was
/// in force at the migration even when its version stamp is ahead of this
/// device's clock, OQ-E5-63). `next_valid_from`: the nearest later row.
Future<void> recomputePriceCurrent(LegacySql db, {Iterable<String>? variantIds, required int nowS}) async {
  if (variantIds == null) {
    await db.exec('DELETE FROM price_list_current');
    await db.exec(_priceCurrentInsert(''), [nowS, nowS]);
    return;
  }
  final ids = variantIds.toSet().toList()..sort();
  for (var i = 0; i < ids.length; i += 400) {
    final part = ids.sublist(i, i + 400 > ids.length ? ids.length : i + 400);
    final marks = List.filled(part.length, '?').join(', ');
    await db.exec('DELETE FROM price_list_current WHERE variant_id IN ($marks)', part);
    await db.exec(_priceCurrentInsert('AND variant_id IN ($marks)'), [nowS, nowS, ...part]);
  }
}

String _priceCurrentInsert(String filter) =>
    'INSERT INTO price_list_current (price_list_id, variant_id, unit_key, min_qty, price, currency_code, valid_from, '
    'price_list_item_id, next_valid_from, recomputed_at) '
    'SELECT price_list_id, variant_id, uk, min_qty, price, currency_code, valid_from, id, '
    '(SELECT MIN(f.valid_from) FROM price_list_items f WHERE f.price_list_id = c.price_list_id '
    "AND f.variant_id = c.variant_id AND ifnull(f.unit_id, '') = c.uk AND f.min_qty = c.min_qty "
    'AND f.deleted_at IS NULL AND f.valid_from > c.lift), ? FROM ('
    "SELECT i.*, ifnull(i.unit_id, '') AS uk, k.lift AS lift, ROW_NUMBER() OVER (PARTITION BY i.price_list_id, "
    "i.variant_id, ifnull(i.unit_id, ''), i.min_qty ORDER BY i.valid_from DESC, i.created_at DESC, i.id DESC) AS rn "
    'FROM price_list_items i JOIN (SELECT price_list_id AS l, variant_id AS v, ifnull(unit_id, \'\') AS u, '
    "min_qty AS q, MAX(?, ifnull(MAX(CASE WHEN doc_type = 'migration' THEN valid_from END), 0)) AS lift "
    'FROM price_list_items WHERE deleted_at IS NULL $filter GROUP BY 1, 2, 3, 4) k ON k.l = i.price_list_id '
    "AND k.v = i.variant_id AND k.u = ifnull(i.unit_id, '') AND k.q = i.min_qty "
    'WHERE i.deleted_at IS NULL AND i.valid_from <= k.lift) c WHERE rn = 1';

/// Differences between `price_list_current` and the rule (verifyAll; DB
/// §3.3.12): key -> (cached item id, derived item id).
Future<List<({String key, String? cached, String? derived})>> priceCurrentMismatches(LegacySql db,
    {Iterable<String>? variantIds, required int nowS}) async {
  final where = variantIds == null ? '' : 'WHERE variant_id IN (${variantIds.map((_) => '?').join(', ')})';
  final args = variantIds == null ? const <Object?>[] : [...variantIds];
  final cached = {
    for (final r in await db.select(
        'SELECT price_list_id, variant_id, unit_key, min_qty, price_list_item_id, price FROM price_list_current $where',
        args))
      '${r['price_list_id']}|${r['variant_id']}|${r['unit_key']}|${r['min_qty']}': '${r['price_list_item_id']}:${r['price']}',
  };
  await db.exec('DROP TABLE IF EXISTS temp._price_check');
  await db.exec('CREATE TEMP TABLE _price_check AS SELECT * FROM price_list_current WHERE 0');
  await db.exec(
      _priceCurrentInsert(variantIds == null ? '' : 'AND variant_id IN (${variantIds.map((_) => '?').join(', ')})')
          .replaceFirst('INSERT INTO price_list_current', 'INSERT INTO _price_check'),
      [nowS, nowS, ...args]);
  final derived = {
    for (final r in await db.select(
        'SELECT price_list_id, variant_id, unit_key, min_qty, price_list_item_id, price FROM _price_check'))
      '${r['price_list_id']}|${r['variant_id']}|${r['unit_key']}|${r['min_qty']}': '${r['price_list_item_id']}:${r['price']}',
  };
  await db.exec('DROP TABLE IF EXISTS temp._price_check');
  return [
    for (final k in ({...cached.keys, ...derived.keys}.toList()..sort()))
      if (cached[k] != derived[k]) (key: k, cached: cached[k], derived: derived[k]),
  ];
}

// ------------------------------------------------------------ product card rows

/// Symbology and kind of a barcode by its text (DB §4.4 M4): EAN-13 / EAN-8 /
/// UPC-A by the number of digits, else Code 128; a 13-digit `200…` code is the
/// 1.x internal range (`legacy_internal`, DB §3.3.9 «Политика префиксов»).
({String symbology, String kind}) barcodeClassOf(String code) {
  final digits = RegExp(r'^\d+$').hasMatch(code);
  final symbology = !digits
      ? 'code128'
      : switch (code.length) { 13 => 'ean13', 8 => 'ean8', 12 => 'upca', _ => 'code128' };
  final kind = digits && code.length == 13 && code.startsWith('200') ? 'legacy_internal' : 'manufacturer';
  return (symbology: symbology, kind: kind);
}

/// SQL twin of [barcodeClassOf] over the column [c] (symbology, kind).
String barcodeSymbologySql(String c) =>
    "CASE WHEN $c GLOB '*[^0-9]*' THEN 'code128' ELSE CASE length($c) WHEN 13 THEN 'ean13' WHEN 8 THEN 'ean8' "
    "WHEN 12 THEN 'upca' ELSE 'code128' END END";
String barcodeKindSql(String c) =>
    "CASE WHEN length($c) = 13 AND substr($c, 1, 3) = '200' AND $c NOT GLOB '*[^0-9]*' THEN 'legacy_internal' "
    "ELSE 'manufacturer' END";

/// The default variant of [productId] (`id = products.id`, DB §3.3.5);
/// created when missing (a new product, a product pulled from a register of
/// the same organization).
Future<void> ensureDefaultVariant(LegacySql db, String productId,
    {String? sku, double minStock = 0, int lastCost = 0, required int atS}) async {
  await db.exec(
      'INSERT OR IGNORE INTO product_variants (id, created_at, updated_at, product_id, sku, combo_key, is_default, '
      "is_active, sort_order, min_stock, last_cost) VALUES (?, ?, ?, ?, ?, '', 1, 1, 0, ?, ?)",
      [productId, atS, atS, productId, sku, minStock, lastCost]);
}

/// Sets the SKU of the default variant (null clears it).
Future<void> setVariantSku(LegacySql db, String productId, String? sku, {required int atS}) => db.exec(
    'UPDATE product_variants SET sku = ?, updated_at = ? WHERE id = ? AND sku IS NOT ?', [sku, atS, productId, sku]);

/// The minimum stock of a variant (DB §3.3.5; v7 `products.min_stock`).
Future<void> setVariantMinStock(LegacySql db, String productId, double minStock, {required int atS}) => db.exec(
    'UPDATE product_variants SET min_stock = ?, updated_at = ? WHERE id = ? AND min_stock IS NOT ?',
    [minStock, atS, productId, minStock]);

/// The live primary barcode of a variant (null: none).
Future<String?> primaryBarcodeOf(LegacySql db, String variantId) => _one(
    db,
    'SELECT code FROM barcodes WHERE variant_id = ? AND deleted_at IS NULL ORDER BY is_primary DESC, created_at, id '
    'LIMIT 1',
    [variantId]);

/// Makes [code] the primary barcode of [variantId] (the one barcode of the
/// 1.x card): the other live barcodes of the variant are soft-deleted; null
/// removes them all. Uniqueness among live codes is the caller's check
/// (`ux_barcodes_code` refuses a duplicate).
Future<void> setPrimaryBarcode(LegacySql db, String variantId, String? code,
    {required int atS, String source = 'manual'}) async {
  await db.exec(
      'UPDATE barcodes SET deleted_at = ?, updated_at = ? WHERE variant_id = ? AND deleted_at IS NULL AND code IS NOT ?',
      [atS, atS, variantId, code]);
  if (code == null) return;
  final live = await db.select(
      'SELECT id, is_primary FROM barcodes WHERE variant_id = ? AND code = ? AND deleted_at IS NULL', [variantId, code]);
  if (live.isNotEmpty) {
    if (live.first['is_primary'] != 1) {
      await db.exec('UPDATE barcodes SET is_primary = 1, updated_at = ? WHERE id = ?', [atS, live.first['id']]);
    }
    return;
  }
  final c = barcodeClassOf(code);
  await db.exec(
      'INSERT INTO barcodes (id, created_at, updated_at, variant_id, code, symbology, kind, qty_factor, is_primary, '
      'source) VALUES (?, ?, ?, ?, ?, ?, ?, 1, 1, ?)',
      [newRowId(), atS, atS, variantId, code, c.symbology, c.kind, source]);
}

/// Owner of a live barcode: the product of its variant (null: free).
Future<String?> barcodeOwnerProductId(LegacySql db, String code, {String? excludeProductId}) => _one(
    db,
    'SELECT v.product_id FROM barcodes b JOIN product_variants v ON v.id = b.variant_id JOIN products p '
    'ON p.id = v.product_id WHERE b.code = ? AND b.deleted_at IS NULL AND p.deleted_at IS NULL '
    'AND v.product_id IS NOT ? ORDER BY b.created_at, b.id LIMIT 1',
    [code, excludeProductId]);

/// A new random row id (UUID v7, ПР-БД1-01).
String newRowId() => const Uuid().v7();

/// The current price row of a key (null: none).
Future<Map<String, Object?>?> currentPriceRow(LegacySql db, String listId, String variantId) async {
  final r = await db.select(
      'SELECT i.id, i.price, i.valid_from, i.created_at FROM price_list_current c JOIN price_list_items i '
      "ON i.id = c.price_list_item_id WHERE c.price_list_id = ? AND c.variant_id = ? AND c.unit_key = '' "
      'AND c.min_qty = 0',
      [listId, variantId]);
  return r.isEmpty ? null : r.first;
}

/// Appends a price of [variantId] (default unit, step 0) to the list
/// [listId] (DB §3.3.11; NULL [price] removes it from the list) and updates
/// `price_list_current` of the variant in the same transaction. The row sorts
/// after the current one (its `valid_from` / `created_at` never earlier, its
/// id greater on a tie), so the newest edit wins on every device. Returns the
/// row id.
Future<String> addPrice(LegacySql db,
    {required String listId,
    required String variantId,
    required String productId,
    required int? price,
    required String docType,
    String? docId,
    String? docLineId,
    int? lineNo,
    String? userId,
    required int atS}) async {
  final cur = await currentPriceRow(db, listId, variantId);
  var validFrom = atS;
  var createdAt = atS;
  String id = newRowId();
  if (cur != null) {
    final cv = (cur['valid_from']! as num).toInt();
    final cc = (cur['created_at']! as num).toInt();
    if (cv > validFrom) validFrom = cv;
    if (validFrom == cv && cc > createdAt) createdAt = cc;
    while (validFrom == cv && createdAt == cc && id.compareTo('${cur['id']}') <= 0) {
      id = newRowId();
    }
  }
  final currency = await baseCurrencyOf(db);
  final offset = await tzOffsetOf(db);
  await db.exec(
      'INSERT INTO price_list_items (id, created_at, updated_at, price_list_id, variant_id, product_id, unit_id, '
      'min_qty, price, currency_code, valid_from, doc_type, doc_id, doc_line_id, line_no, effect_date, business_date, '
      'user_id) VALUES (?, ?, ?, ?, ?, ?, NULL, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        id, createdAt, createdAt, listId, variantId, productId, price, currency, validFrom, docType, docId, //
        docLineId, lineNo, validFrom, businessDateOf(validFrom, offset), userId,
      ]);
  await recomputePriceCurrent(db, variantIds: [variantId], nowS: atS);
  return id;
}

/// The current price of [variantId] in [listId] (null: no price).
Future<int?> currentPrice(LegacySql db, String listId, String variantId) async {
  final r = await db.select(
      "SELECT price FROM price_list_current WHERE price_list_id = ? AND variant_id = ? AND unit_key = '' "
      'AND min_qty = 0',
      [listId, variantId]);
  return r.isEmpty ? null : (r.first['price'] as num?)?.toInt();
}

/// Makes [supplierId] the default supplier of [productId] (the supplier
/// field of the 1.x card, DB §3.5.2); the previous default link is
/// soft-deleted; null removes it.
Future<void> setDefaultSupplier(LegacySql db, String productId, String? supplierId, {required int atS}) async {
  await db.exec(
      'UPDATE product_suppliers SET deleted_at = ?, updated_at = ? WHERE product_id = ? AND variant_id IS NULL '
      'AND is_default = 1 AND deleted_at IS NULL AND supplier_id IS NOT ?',
      [atS, atS, productId, supplierId]);
  if (supplierId == null) return;
  final id = CatalogIds.productSupplier(productId, supplierId);
  await db.exec(
      'INSERT OR IGNORE INTO product_suppliers (id, created_at, updated_at, product_id, variant_id, supplier_id, '
      'pack_factor, is_default, is_active) VALUES (?, ?, ?, ?, NULL, ?, 1, 1, 1)',
      [id, atS, atS, productId, supplierId]);
  await db.exec(
      'UPDATE product_suppliers SET deleted_at = NULL, is_default = 1, is_active = 1, updated_at = ? '
      'WHERE id = ? AND (deleted_at IS NOT NULL OR is_default = 0 OR is_active = 0)',
      [atS, id]);
}

// ------------------------------------------------------------------- catalog_fts

/// True when the build has FTS5 (Р-12).
Future<bool> fts5Available(LegacySql db) async {
  final r = await db.select("SELECT sqlite_compileoption_used('ENABLE_FTS5') AS f");
  return (r.first['f'] as num?)?.toInt() == 1;
}

/// True when the file has `catalog_fts`.
Future<bool> catalogFtsExists(LegacySql db) async =>
    (await db.select("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'catalog_fts'")).isNotEmpty;

/// Rewrites the `catalog_fts` rows of [productIds] (all when null): one row
/// per live variant of a live product (DB §3.3.16, §7.2).
Future<void> refreshCatalogFts(LegacySql db, {Iterable<String>? productIds}) async {
  if (!await catalogFtsExists(db)) return;
  final ids = productIds?.toSet().toList();
  if (ids != null && ids.isEmpty) return;
  const select = "SELECT v.id AS vid, v.product_id AS pid, p.name || ifnull(' ' || v.name_suffix, '') AS name, "
      "ifnull(v.sku, '') AS sku, ifnull((SELECT group_concat(b.code, ' ') FROM barcodes b WHERE b.variant_id = v.id "
      "AND b.deleted_at IS NULL), '') || ifnull(' ' || v.plu_code, '') AS codes, ifnull(br.name, '') AS brand, "
      "ifnull(c.name, '') AS category FROM product_variants v JOIN products p ON p.id = v.product_id "
      'LEFT JOIN brands br ON br.id = p.brand_id LEFT JOIN categories c ON c.id = p.category_id '
      'WHERE v.deleted_at IS NULL AND p.deleted_at IS NULL';
  Future<void> write(List<Map<String, Object?>> rows) async {
    for (var i = 0; i < rows.length; i += 100) {
      final part = rows.sublist(i, i + 100 > rows.length ? rows.length : i + 100);
      await db.exec(
          'INSERT INTO catalog_fts (variant_id, product_id, name, sku, codes, brand, category, translit) VALUES '
          '${List.filled(part.length, '(?, ?, ?, ?, ?, ?, ?, ?)').join(', ')}',
          [
            for (final r in part) ...[
              r['vid'], r['pid'], r['name'], r['sku'], r['codes'], r['brand'], r['category'], //
              translitLatin('${r['name']}'),
            ],
          ]);
    }
  }

  if (ids == null) {
    await db.exec('DELETE FROM catalog_fts');
    await write(await db.select('$select ORDER BY v.id'));
    return;
  }
  for (var i = 0; i < ids.length; i += 400) {
    final part = ids.sublist(i, i + 400 > ids.length ? ids.length : i + 400);
    final marks = List.filled(part.length, '?').join(', ');
    await db.exec('DELETE FROM catalog_fts WHERE product_id IN ($marks)', part);
    await write(await db.select('$select AND v.product_id IN ($marks) ORDER BY v.id', part));
  }
}

const _cyr = {
  'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'yo', 'ж': 'j', 'з': 'z', 'и': 'i', 'й': 'y', // l10n-ignore: transliteration table
  'к': 'k', 'л': 'l', 'м': 'm', 'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u', 'ф': 'f', // l10n-ignore: transliteration table
  'х': 'x', 'ц': 'ts', 'ч': 'ch', 'ш': 'sh', 'щ': 'sh', 'ъ': '', 'ы': 'i', 'ь': '', 'э': 'e', 'ю': 'yu', 'я': 'ya', // l10n-ignore: transliteration table
  'ў': 'o', 'қ': 'q', 'ғ': 'g', 'ҳ': 'h', 'ң': 'ng', 'ө': 'o', 'ү': 'u', // l10n-ignore: transliteration table
};

/// Latin transliteration of a name for the search (DB §7.2 `translit`):
/// Cyrillic letters (Russian, Uzbek, Kyrgyz) to Latin, lower case; other
/// characters as they are.
String translitLatin(String s) {
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    b.write(_cyr[ch] ?? ch);
  }
  return b.toString();
}

/// FTS5 query of a search input (DB §7.2): every word as a prefix, in the
/// name or its transliteration, all words required. Null for no words.
String? catalogFtsQuery(String input) {
  final words = input
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .map((w) => w.replaceAll('"', '').replaceAll(RegExp(r"[ʻʼ’‘`]"), "'"))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return null;
  return words.map((w) {
    final t = translitLatin(w);
    return t == w ? '"$w"*' : '("$w"* OR "$t"*)';
  }).join(' AND ');
}
