// Test builders of the catalog (E5 plan §2 п. 3, E5 G3): one place that
// writes a product the way the app does since schema v8 — the `products`
// row (the v7 columns as mirrors), the default variant (`id = products.id`),
// the primary barcode, the retail / wholesale price rows of the price
// register with `price_list_current`, the default supplier link and the
// search index — and reads it back with the v8 values (CatalogReads).
// Tests call [insertProduct] / [updateProduct] instead of writing
// `ProductsCompanion` rows, and read stock and cost through [stockOf] /
// [costOf] (still the `products` columns at level 4; E5 G4 switches these
// helpers to `stock_balances` / `product_variants`).
import 'package:drift/drift.dart';
import 'package:dreampos/core/db/catalog_reads.dart';
import 'package:dreampos/core/db/catalog_store.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/migration/legacy_v7/legacy_sql.dart';

int _s(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// Writes a product with its v8 catalog rows; returns it as the app reads it.
Future<Product> insertProduct(
  AppDatabase db, {
  String? id,
  String name = 'Товар',
  int price = 1000,
  int? wholesale,
  String? sku,
  String? barcode,
  double stock = 0,
  int cost = 0,
  double minStock = 0,
  bool trackStock = true,
  bool allowNegativeStock = false,
  String unit = 'pcs',
  String? categoryId,
  double vat = 0,
  int warrantyMonths = 0,
  String? supplierId,
  bool isActive = true,
  bool isFavorite = false,
  String? description,
  DateTime? createdAt,
  DateTime? updatedAt,
  DateTime? deletedAt,
}) async {
  final pid = id ?? newId();
  final now = DateTime.now();
  final created = createdAt ?? now;
  final updated = updatedAt ?? created;
  final sql = DriftLegacySql(db);
  await db.transaction(() async {
    await db.into(db.products).insert(ProductsCompanion.insert(
          id: pid,
          name: name,
          price: price,
          wholesalePrice: Value(wholesale),
          sku: Value(sku),
          barcode: Value(barcode),
          costPrice: Value(cost),
          stockQty: Value(stock),
          minStock: Value(minStock),
          trackStock: Value(trackStock),
          allowNegativeStock: Value(allowNegativeStock),
          unit: Value(unit),
          categoryId: Value(categoryId),
          vatPercent: Value(vat),
          warrantyMonths: Value(warrantyMonths),
          supplierId: Value(supplierId),
          isActive: Value(isActive),
          isFavorite: Value(isFavorite),
          description: Value(description),
          isWeighted: Value(unit == 'kg'),
          createdAt: Value(created),
          updatedAt: Value(updated),
          deletedAt: Value(deletedAt),
        ));
    // a price in force now (a back-dated product has its price from then)
    final at = _s(created.isAfter(now) ? now : created);
    await ensureDefaultVariant(sql, pid, sku: sku, minStock: minStock, lastCost: cost, atS: at);
    if (barcode != null) await setPrimaryBarcode(sql, pid, barcode, atS: at);
    await _price(sql, PriceListCodes.retail, pid, price, at);
    if (wholesale != null) await _price(sql, PriceListCodes.wholesale, pid, wholesale, at);
    if (supplierId != null) await setDefaultSupplier(sql, pid, supplierId, atS: at);
    if (deletedAt != null) {
      for (final t in ['barcodes', 'product_variants', 'product_suppliers']) {
        await sql.exec(
            'UPDATE $t SET deleted_at = ? WHERE ${t == 'barcodes' ? 'variant_id' : 'product_id'} = ?', [_s(deletedAt), pid]);
      }
    }
    await refreshCatalogFts(sql, productIds: [pid]);
  });
  return (await CatalogReads(db).byId(pid))!;
}

Future<void> _price(LegacySql sql, String code, String productId, int? price, int at) async {
  final list = code == PriceListCodes.retail ? await defaultPriceListId(sql) : await wholesalePriceListId(sql);
  await addPrice(sql,
      listId: list!, variantId: productId, productId: productId, price: price, docType: 'products', docId: productId, atS: at);
}

/// Writes [values] to the product [id] like the app: the columns (mirrors
/// included) and, for a changed price, wholesale price, SKU, barcode or
/// supplier, the v8 row of that value.
Future<void> updateProduct(AppDatabase db, String id, ProductsCompanion values) async {
  final sql = DriftLegacySql(db);
  await db.transaction(() async {
    await (db.update(db.products)..where((p) => p.id.equals(id))).write(values);
    final at = _s(values.updatedAt.present ? values.updatedAt.value : DateTime.now());
    if (values.price.present) await _price(sql, PriceListCodes.retail, id, values.price.value, at);
    if (values.wholesalePrice.present) await _price(sql, PriceListCodes.wholesale, id, values.wholesalePrice.value, at);
    if (values.sku.present) await setVariantSku(sql, id, values.sku.value, atS: at);
    if (values.barcode.present) await setPrimaryBarcode(sql, id, values.barcode.value, atS: at);
    if (values.supplierId.present) await setDefaultSupplier(sql, id, values.supplierId.value, atS: at);
    if (values.deletedAt.present && values.deletedAt.value != null) {
      for (final t in ['barcodes', 'product_variants', 'product_suppliers']) {
        await sql.exec(
            'UPDATE $t SET deleted_at = ? WHERE ${t == 'barcodes' ? 'variant_id IN (SELECT id FROM product_variants '
                'WHERE product_id = ?)' : 'product_id = ?'} AND deleted_at IS NULL',
            [_s(values.deletedAt.value!), id]);
      }
    }
    await refreshCatalogFts(sql, productIds: [id]);
  });
}

/// The product as the app reads it (v8 catalog values; null: no such row).
Future<Product?> productOf(AppDatabase db, String id) => CatalogReads(db).byId(id);

/// Reloads [id] as the app reads it.
Future<Product> reloadProduct(AppDatabase db, String id) async => (await CatalogReads(db).byId(id))!;

/// Current retail price (`price_list_current` of the default list).
Future<int?> priceOf(AppDatabase db, String id) async {
  final list = await defaultPriceListId(DriftLegacySql(db));
  return list == null ? null : CatalogReads(db).priceIn(list, id);
}

/// Current wholesale price.
Future<int?> wholesaleOf(AppDatabase db, String id) async {
  final list = await wholesalePriceListId(DriftLegacySql(db));
  return list == null ? null : CatalogReads(db).priceIn(list, id);
}

/// Stock of [id] (`products.stock_qty` at level 4; G4: `stock_balances`).
Future<double> stockOf(AppDatabase db, String id) async =>
    (await (db.select(db.products)..where((p) => p.id.equals(id))).getSingle()).stockQty;

/// Average cost of [id] (`products.cost_price` at level 4; G4: the stock value).
Future<int> costOf(AppDatabase db, String id) async =>
    (await (db.select(db.products)..where((p) => p.id.equals(id))).getSingle()).costPrice;

/// Minimum stock of [id] (`products.min_stock` at level 4).
Future<double> minStockOf(AppDatabase db, String id) async =>
    (await (db.select(db.products)..where((p) => p.id.equals(id))).getSingle()).minStock;
