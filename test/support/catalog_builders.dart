// Test builders of the catalog (E5 plan §2 п. 3, E5 G3/G4): one place that
// writes a product the way the app does since schema v8 — the `products`
// row, the default variant (`id = products.id`, minimum and last cost), the
// primary barcode, the retail / wholesale price rows of the price register
// with `price_list_current`, the default supplier link, the search index and
// a stock given by the test (the `stock_balances` cache of the register's
// warehouse, like the v7 tests set `products.stock_qty`) — and reads it back
// with the v8 values (CatalogReads). Tests call [insertProduct] /
// [updateProduct] instead of writing `ProductsCompanion` rows, and read
// stock and cost through [stockOf] / [costOf] / [minStockOf]
// (`stock_balances` / `product_variants`, E5 G4).
import 'package:drift/drift.dart';
import 'package:dreampos/core/db/catalog_reads.dart';
import 'package:dreampos/core/db/catalog_store.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/migration/legacy_v7/legacy_sql.dart';
import 'package:dreampos/core/db/stock_store.dart';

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
          trackStock: Value(trackStock),
          allowNegativeStock: Value(allowNegativeStock),
          unit: Value(unit),
          categoryId: Value(categoryId),
          vatPercent: Value(vat),
          warrantyMonths: Value(warrantyMonths),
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
    if (stock != 0) await _setStock(sql, pid, stock, cost);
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

/// Writes [values] to the product [id] like the app: the `products`
/// columns and, for a given price, wholesale price, SKU, barcode, supplier
/// or minimum, the v8 row of that value; [stock] / [cost] set the stock
/// cache and the variant's last cost as a test fixture (not a movement).
Future<void> updateProduct(AppDatabase db, String id,
    {ProductsCompanion values = const ProductsCompanion(),
    Value<int> price = const Value.absent(),
    Value<int?> wholesale = const Value.absent(),
    Value<String?> sku = const Value.absent(),
    Value<String?> barcode = const Value.absent(),
    Value<String?> supplierId = const Value.absent(),
    Value<double> minStock = const Value.absent(),
    Value<double> stock = const Value.absent(),
    Value<int> cost = const Value.absent()}) async {
  final sql = DriftLegacySql(db);
  await db.transaction(() async {
    if (values.toColumns(false).isNotEmpty) {
      await (db.update(db.products)..where((p) => p.id.equals(id))).write(values);
    }
    final at = _s(values.updatedAt.present ? values.updatedAt.value : DateTime.now());
    if (price.present) await _price(sql, PriceListCodes.retail, id, price.value, at);
    if (wholesale.present) await _price(sql, PriceListCodes.wholesale, id, wholesale.value, at);
    if (sku.present) await setVariantSku(sql, id, sku.value, atS: at);
    if (barcode.present) await setPrimaryBarcode(sql, id, barcode.value, atS: at);
    if (supplierId.present) await setDefaultSupplier(sql, id, supplierId.value, atS: at);
    if (minStock.present) await setVariantMinStock(sql, id, minStock.value, atS: at);
    if (stock.present || cost.present) {
      final qty = stock.present ? stock.value : await stockOf(db, id);
      final c = cost.present ? cost.value : await costOf(db, id);
      if (cost.present) await sql.exec('UPDATE product_variants SET last_cost = ? WHERE id = ?', [c, id]);
      await _setStock(sql, id, qty, c);
    }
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

/// The stock cache of [productId] in the register's warehouse set to [qty]
/// at [cost] (value round(qty × cost)), like a v7 test set `stock_qty`: a
/// fixture, not a stock movement.
Future<void> _setStock(LegacySql sql, String productId, double qty, int cost) async {
  final wh = (await currentStockWarehouse(sql))!;
  final nowS = _s(DateTime.now());
  await sql.exec('DELETE FROM stock_balances WHERE variant_id = ?', [productId]);
  if (qty == 0) return;
  final value = (qty * cost).round();
  await sql.exec(
      'INSERT INTO stock_balances (warehouse_id, variant_id, batch_key, product_id, qty_on_hand, qty_reserved, value, '
      "avg_cost, last_receipt_cost, last_movement_at, recomputed_at) VALUES (?, ?, '', ?, ?, 0, ?, ?, NULL, ?, ?)",
      [wh.warehouseId, productId, productId, qty, value, stockAvgCost(qty, value, cost), nowS, nowS]);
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

/// Stock of [id] (Σ `stock_balances.qty_on_hand`, E5 G4).
Future<double> stockOf(AppDatabase db, String id) async {
  final r = await DriftLegacySql(db)
      .select('SELECT ROUND(TOTAL(qty_on_hand), 3) AS q FROM stock_balances WHERE product_id = ?', [id]);
  return (r.first['q'] as num?)?.toDouble() ?? 0;
}

/// Average cost of [id] as the app reads it (`stock_balances.avg_cost`,
/// else the variant's `last_cost`; E5 G4).
Future<int> costOf(AppDatabase db, String id) async => (await CatalogReads(db).byId(id))!.costPrice;

/// Stock value of [id] (Σ `stock_balances.value`, E5 G4).
Future<int> stockValueOf(AppDatabase db, String id) async {
  final r = await DriftLegacySql(db)
      .select('SELECT CAST(TOTAL(value) AS INTEGER) AS v FROM stock_balances WHERE product_id = ?', [id]);
  return (r.first['v'] as num?)?.toInt() ?? 0;
}

/// Minimum stock of [id] (`product_variants.min_stock`, E5 G4).
Future<double> minStockOf(AppDatabase db, String id) async {
  final r = await DriftLegacySql(db).select('SELECT min_stock AS m FROM product_variants WHERE id = ?', [id]);
  return r.isEmpty ? 0 : ((r.first['m'] as num?)?.toDouble() ?? 0);
}

/// Writes one `stock_movements` row in its v8 shape as another register's
/// row pulled by sync would arrive (E5 G4: the warehouse of this register,
/// variant = product); the `stock_balances` cache is not touched.
Future<void> insertRawMovement(AppDatabase db,
    {required String id,
    required String productId,
    required String type,
    required double qty,
    required double qtyAfter,
    String docType = 'legacy_manual',
    String? docId,
    int unitCost = 0,
    String? reason,
    String? reasonCode,
    DateTime? at}) async {
  final wh = (await currentStockWarehouse(DriftLegacySql(db)))!;
  final t = at ?? DateTime.now();
  await db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
        id: id,
        docType: docType,
        docId: Value(docId),
        effectDate: t,
        businessDate: businessDateOf(_s(t), 18000),
        type: type,
        warehouseId: wh.warehouseId,
        branchId: Value(wh.branchId),
        variantId: productId,
        productId: productId,
        qty: qty,
        qtyAfter: qtyAfter,
        unitCost: Value(unitCost),
        costAmount: Value((qty * unitCost).round()),
        reason: Value(reason),
        reasonCode: Value(reasonCode),
        createdAt: Value(t),
        updatedAt: Value(t),
      ));
}
