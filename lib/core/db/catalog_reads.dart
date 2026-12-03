// Reads of the catalog in its v8 shape (DATABASE_SCHEMA §3.3, §3.4, §3.5.2;
// E5 G3, G4).
//
// A product is read with the values of its default variant (`id =
// products.id`): SKU from `product_variants`, the primary live barcode from
// `barcodes`, the retail and wholesale prices from `price_list_current` of
// the default retail list and of the wholesale list, the supplier from the
// default `product_suppliers` row, the stock and the average cost from
// `stock_balances` (the variant's `last_cost` without a balance row), the
// minimum from `product_variants`. The result is the view model [Product]
// (product_model.dart) the screens use, so every screen and text stays as in
// 1.x after the rebuild of `products` without its eight v7 columns (G4).
import 'package:drift/drift.dart';

import 'catalog_store.dart';
import 'database.dart';

/// Expressions of the v8 values of product `p` (SQL).
abstract final class CatalogSql {
  /// Current price of the default variant in [listSql] (a list id
  /// expression); null when the list has none.
  static String priceIn(String listSql, [String p = 'p']) =>
      "(SELECT c.price FROM price_list_current c WHERE c.price_list_id = $listSql AND c.variant_id = $p.id "
      "AND c.unit_key = '' AND c.min_qty = 0)";

  /// Retail price (0 when the product has no retail price, as the NOT NULL
  /// `products.price` of 1.x).
  static String price([String p = 'p']) => 'COALESCE(${priceIn(defaultPriceListSql, p)}, 0)';
  static String wholesalePrice([String p = 'p']) => priceIn(wholesalePriceListSql, p);
  static String sku([String p = 'p']) => '(SELECT v.sku FROM product_variants v WHERE v.id = $p.id)';
  static String barcode([String p = 'p']) =>
      '(SELECT b.code FROM barcodes b WHERE b.variant_id = $p.id AND b.deleted_at IS NULL '
      'ORDER BY b.is_primary DESC, b.created_at, b.id LIMIT 1)';
  static String supplierId([String p = 'p']) =>
      '(SELECT s.supplier_id FROM product_suppliers s WHERE s.product_id = $p.id AND s.variant_id IS NULL '
      'AND s.is_default = 1 AND s.deleted_at IS NULL ORDER BY s.created_at, s.id LIMIT 1)';

  /// Stock on hand of the product (Σ of its balances; one warehouse per
  /// shop in E5, DEVELOPMENT_ROADMAP §4.1).
  static String stockQty([String p = 'p']) =>
      '(SELECT ROUND(TOTAL(sb.qty_on_hand), 3) FROM stock_balances sb WHERE sb.product_id = $p.id)';

  /// Average cost: the balance of the product's default variant (the sales
  /// floor first), else the variant's last cost (DB §3.4.2).
  static String costPrice([String p = 'p']) =>
      '(SELECT COALESCE((SELECT sb.avg_cost FROM stock_balances sb WHERE sb.variant_id = $p.id '
      "ORDER BY sb.batch_key, sb.warehouse_id LIMIT 1), v.last_cost, 0) FROM product_variants v WHERE v.id = $p.id)";
  static String minStock([String p = 'p']) =>
      '(SELECT v.min_stock FROM product_variants v WHERE v.id = $p.id)';

  /// `p` has a live barcode [code] (`?` argument).
  static String hasBarcode([String p = 'p']) =>
      'EXISTS (SELECT 1 FROM barcodes b WHERE b.variant_id = $p.id AND b.code = ? AND b.deleted_at IS NULL)';

  /// `p` has a live barcode LIKE `?`.
  static String barcodeLike([String p = 'p']) =>
      'EXISTS (SELECT 1 FROM barcodes b WHERE b.variant_id = $p.id AND b.code LIKE ? AND b.deleted_at IS NULL)';

  /// `p` matches the FTS5 query `?` of `catalog_fts` (DB §7.2).
  static String ftsMatch([String p = 'p']) =>
      '$p.id IN (SELECT product_id FROM catalog_fts WHERE catalog_fts MATCH ?)';
}

/// The columns of a [Product] read of `products p`: the table's columns and
/// the v8 values of the default variant.
String productColumnsSql(AppDatabase db, [String p = 'p']) => [
      for (final c in db.products.$columns) '$p."${c.name}" AS "${c.name}"',
      '${CatalogSql.price(p)} AS price',
      '${CatalogSql.wholesalePrice(p)} AS wholesale_price',
      '${CatalogSql.sku(p)} AS sku',
      '${CatalogSql.barcode(p)} AS barcode',
      '${CatalogSql.supplierId(p)} AS supplier_id',
      'COALESCE(${CatalogSql.stockQty(p)}, 0) AS stock_qty',
      'COALESCE(${CatalogSql.costPrice(p)}, 0) AS cost_price',
      'COALESCE(${CatalogSql.minStock(p)}, 0) AS min_stock',
    ].join(', ');

/// The [Product] of a row read with [productColumnsSql].
Product productFromRow(AppDatabase db, Map<String, Object?> data) {
  final r = db.products.map(data);
  return Product(
    id: r.id,
    createdAt: r.createdAt,
    updatedAt: r.updatedAt,
    deletedAt: r.deletedAt,
    name: r.name,
    sku: data['sku'] as String?,
    barcode: data['barcode'] as String?,
    categoryId: r.categoryId,
    unit: r.unit,
    price: (data['price'] as num?)?.toInt() ?? 0,
    costPrice: (data['cost_price'] as num?)?.toInt() ?? 0,
    wholesalePrice: (data['wholesale_price'] as num?)?.toInt(),
    vatPercent: r.vatPercent,
    trackStock: r.trackStock,
    allowNegativeStock: r.allowNegativeStock,
    stockQty: (data['stock_qty'] as num?)?.toDouble() ?? 0,
    minStock: (data['min_stock'] as num?)?.toDouble() ?? 0,
    warrantyMonths: r.warrantyMonths,
    isActive: r.isActive,
    isFavorite: r.isFavorite,
    description: r.description,
    supplierId: data['supplier_id'] as String?,
    brandId: r.brandId,
    type: r.type,
    vatMode: r.vatMode,
    tracking: r.tracking,
    marking: r.marking,
    markingGroup: r.markingGroup,
    ikpuCode: r.ikpuCode,
    isWeighted: r.isWeighted,
    ageRestricted: r.ageRestricted,
    nonReturnable: r.nonReturnable,
    imagePath: r.imagePath,
  );
}

/// Reads [Product]s with their v8 catalog values.
final class CatalogReads {
  CatalogReads(this.db);

  final AppDatabase db;

  /// The tables a product read depends on (stream invalidation).
  Set<ResultSetImplementation> get readsFrom => {
        db.products,
        db.productVariants,
        db.barcodes,
        db.priceListCurrent,
        db.priceLists,
        db.productSuppliers,
        db.stockBalances,
      };

  /// `SELECT <product> FROM products p WHERE [where] ORDER BY [orderBy]`.
  String selectSql({String where = '1', String? orderBy, int? limit, int? offset}) =>
      'SELECT ${productColumnsSql(db)} FROM products p WHERE $where'
      '${orderBy == null ? '' : ' ORDER BY $orderBy'}'
      '${limit == null ? '' : ' LIMIT $limit'}${offset == null ? '' : ' OFFSET $offset'}';

  Selectable<Product> query({String where = '1', List<Object?> args = const [], String? orderBy, int? limit, int? offset}) =>
      db
          .customSelect(selectSql(where: where, orderBy: orderBy, limit: limit, offset: offset),
              variables: [for (final a in args) Variable(a)], readsFrom: readsFrom)
          .map((r) => productFromRow(db, r.data));

  Future<List<Product>> list({String where = '1', List<Object?> args = const [], String? orderBy, int? limit}) =>
      query(where: where, args: args, orderBy: orderBy, limit: limit).get();

  Stream<List<Product>> watch({String where = '1', List<Object?> args = const [], String? orderBy, int? limit}) =>
      query(where: where, args: args, orderBy: orderBy, limit: limit).watch();

  Future<Product?> byId(String id) => query(where: 'p.id = ?', args: [id]).getSingleOrNull();
  Stream<Product?> watchById(String id) => query(where: 'p.id = ?', args: [id]).watchSingleOrNull();

  /// The products of [ids] (any order), chunked.
  Future<List<Product>> byIds(Iterable<String> ids) async {
    final list = ids.toSet().toList();
    final out = <Product>[];
    for (var i = 0; i < list.length; i += 500) {
      final part = list.sublist(i, i + 500 > list.length ? list.length : i + 500);
      out.addAll(await query(where: 'p.id IN (${List.filled(part.length, '?').join(', ')})', args: part).get());
    }
    return out;
  }

  /// The live product with the live barcode [code] (null: none).
  Future<Product?> byBarcode(String code, {String? excludeId}) => query(
      where: 'p.deleted_at IS NULL AND ${CatalogSql.hasBarcode()}${excludeId == null ? '' : ' AND p.id <> ?'}',
      args: [code, ?excludeId],
      orderBy: 'p.created_at, p.id',
      limit: 1).getSingleOrNull();

  /// The live product whose default variant has the SKU [sku].
  Future<Product?> bySku(String sku) => query(
      where: 'p.deleted_at IS NULL AND EXISTS (SELECT 1 FROM product_variants v WHERE v.id = p.id AND v.sku = ?)',
      args: [sku],
      orderBy: 'p.created_at, p.id',
      limit: 1).getSingleOrNull();

  /// Exact lookup of a scanner / typed code: barcode first, then SKU.
  Future<Product?> byCode(String code) async {
    final c = code.trim();
    if (c.isEmpty) return null;
    return await byBarcode(c) ?? await bySku(c);
  }

  /// Current price of [productId] in the list [listId] (null: no price).
  Future<int?> priceIn(String listId, String productId) async {
    final r = await db.customSelect(
        "SELECT price FROM price_list_current WHERE price_list_id = ? AND variant_id = ? AND unit_key = '' "
        'AND min_qty = 0',
        variables: [Variable.withString(listId), Variable.withString(productId)],
        readsFrom: {db.priceListCurrent}).getSingleOrNull();
    return r?.readNullable<int>('price');
  }

  /// True when the file has `catalog_fts` (built with FTS5).
  Future<bool> hasFts() async => (await db
          .customSelect("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'catalog_fts'")
          .get())
      .isNotEmpty;
}
