// Data access for the products module: catalog queries (paged, filtered in
// SQL), reference-data writes (products, categories) and bulk / import ops.
// Stock is only changed through StockService (initial stock on creation).
//
// v8 (E5 G3, DB §3.3): reads go through CatalogReads (SKU of the default
// variant, primary barcode, prices of the retail / wholesale lists, default
// supplier); a write keeps those rows (product_variants, barcodes, the price
// register + price_list_current, product_suppliers) and the v7 columns of
// `products` as mirrors in the same transaction (catalog_store.dart).
import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/catalog_reads.dart';
import '../../../core/db/stock_store.dart' show valueOnlyMovementTypes;
import '../../../core/db/catalog_store.dart';
import '../../../core/db/database.dart';
import '../../../core/money.dart';
import '../../../core/providers.dart';
import '../../../domain/errors.dart';
import '../../m06_stock/domain/stock_service.dart';
import '../../../l10n/l10n.dart';
import '../domain/product_logic.dart';
import '../../m06_stock/application/providers.dart';
import '../../../core/registries/audit_codes.g.dart';
import '../../../core/registries/error_codes.g.dart';

/// Editable product fields (one form state -> one write).
class ProductDraft {
  ProductDraft({
    this.name = '',
    this.categoryId,
    this.unit = 'pcs',
    this.description,
    this.isActive = true,
    this.isFavorite = false,
    this.price = 0,
    this.costPrice = 0,
    this.wholesalePrice,
    this.vatPercent = 0,
    this.barcode,
    this.sku,
    this.trackStock = true,
    this.allowNegativeStock = false,
    this.minStock = 0,
    this.initialStock = 0,
    this.warrantyMonths = 0,
    this.supplierId,
  });

  factory ProductDraft.fromProduct(Product p) => ProductDraft(
        name: p.name,
        categoryId: p.categoryId,
        unit: p.unit,
        description: p.description,
        isActive: p.isActive,
        isFavorite: p.isFavorite,
        price: p.price,
        costPrice: p.costPrice,
        wholesalePrice: p.wholesalePrice,
        vatPercent: p.vatPercent,
        barcode: p.barcode,
        sku: p.sku,
        trackStock: p.trackStock,
        allowNegativeStock: p.allowNegativeStock,
        minStock: p.minStock,
        warrantyMonths: p.warrantyMonths,
        supplierId: p.supplierId,
      );

  String name;
  String? categoryId;
  String unit;
  String? description;
  bool isActive;
  bool isFavorite;
  int price;
  int costPrice;
  int? wholesalePrice;
  double vatPercent;
  String? barcode;
  String? sku;
  bool trackStock;
  bool allowNegativeStock;
  double minStock;
  double initialStock;
  int warrantyMonths;
  String? supplierId;
}

class ProductStats {
  const ProductStats({
    required this.soldQty,
    required this.revenue,
    required this.receipts,
    this.lastReceiptAt,
  });
  final double soldQty;
  final int revenue;
  final int receipts; // number of sale documents
  final DateTime? lastReceiptAt;
}

/// Result line of an import plan.
enum ImportAction { create, update, skip }

class PlannedImport {
  PlannedImport(this.row, this.action, {this.existing, this.note});
  final ImportRow row;
  final ImportAction action;
  final Product? existing;
  final String? note;
}

class ImportResult {
  ImportResult({this.created = 0, this.updated = 0, this.skipped = 0, this.categoriesCreated = 0});
  int created;
  int updated;
  int skipped;
  int categoriesCreated;
}

String? _blankToNull(String? s) {
  final t = s?.trim();
  return t == null || t.isEmpty ? null : t;
}

class ProductsRepo {
  ProductsRepo(this.db, [StockService? stock])
      : stock = stock ?? StockService(db),
        reads = CatalogReads(db),
        _sql = DriftLegacySql(db);
  final AppDatabase db;
  final StockService stock;
  final CatalogReads reads;
  final DriftLegacySql _sql;

  // ------------------------------------------------------------------ queries

  /// SQL condition (and its arguments) of [q] over `products p`.
  Future<(String, List<Object?>)> _where(ProductQuery q) async {
    final w = <String>['p.deleted_at IS NULL'];
    final args = <Object?>[];
    switch (q.active) {
      case ActiveFilter.active:
        w.add('p.is_active = 1');
      case ActiveFilter.archived:
        w.add('p.is_active = 0');
      case ActiveFilter.all:
        break;
    }
    if (q.categoryId == noCategoryId) {
      w.add('p.category_id IS NULL');
    } else if (q.categoryId != null) {
      w.add('p.category_id = ?');
      args.add(q.categoryId);
    }
    if (q.favoritesOnly) w.add('p.is_favorite = 1');
    // the stock and minimum of the v8 tables (E5 G4)
    final qty = CatalogSql.stockQty(), min = CatalogSql.minStock();
    switch (q.stock) {
      case StockFilter.all:
        break;
      case StockFilter.inStock:
        // Untracked goods (services, bags…) are always available.
        w.add('(p.track_stock = 0 OR $qty > 0)');
      case StockFilter.low:
        w.add('p.track_stock = 1 AND $min > 0 AND $qty > 0 AND $qty <= $min');
      case StockFilter.out:
        w.add('p.track_stock = 1 AND $qty <= 0');
      case StockFilter.negative:
        w.add('p.track_stock = 1 AND $qty < 0');
    }
    final s = likeSafe(q.search.trim());
    if (s.isNotEmpty) {
      final m = <String>[CatalogSql.hasBarcode(), CatalogSql.barcodeLike(), '${CatalogSql.sku()} LIKE ?'];
      args.addAll([s, '%$s%', '%$s%']);
      for (final v in caseVariants(s)) {
        m.addAll(['p.name LIKE ?', '${CatalogSql.sku()} LIKE ?']);
        args.addAll(['%$v%', '%$v%']);
      }
      // the FTS5 index adds word-prefix and transliterated matches (DB §7.2);
      // the substring LIKE of 1.x stays, so nothing found before is lost
      final fts = catalogFtsQuery(s);
      if (fts != null && await reads.hasFts()) {
        m.add(CatalogSql.ftsMatch());
        args.add(fts);
      }
      w.add('(${m.join(' OR ')})');
    }
    return (w.join(' AND '), args);
  }

  String _orderBy(ProductQuery q) {
    final dir = q.descending ? 'DESC' : 'ASC';
    final first = switch (q.sort) {
      ProductSort.name => 'p.name $dir',
      ProductSort.price => '${CatalogSql.price()} $dir',
      ProductSort.stock => '${CatalogSql.stockQty()} $dir',
      ProductSort.margin =>
        'CASE WHEN ${CatalogSql.price()} > 0 THEN (${CatalogSql.price()} - ${CatalogSql.costPrice()}) * 1.0 / ${CatalogSql.price()} '
            'ELSE -1 END $dir',
      ProductSort.updated => 'p.updated_at $dir',
    };
    return '$first, p.name ASC, p.id ASC';
  }

  Stream<List<Product>> watchProducts(ProductQuery q) async* {
    final (where, args) = await _where(q);
    yield* reads.watch(where: where, args: args, orderBy: _orderBy(q), limit: q.limit > 0 ? q.limit : null);
  }

  Future<List<Product>> listProducts(ProductQuery q) async {
    final (where, args) = await _where(q);
    return reads.list(where: where, args: args, orderBy: _orderBy(q), limit: q.limit > 0 ? q.limit : null);
  }

  Stream<int> watchCount(ProductQuery q) async* {
    final (where, args) = await _where(q);
    yield* db
        .customSelect('SELECT COUNT(*) AS n FROM products p WHERE $where',
            variables: [for (final a in args) Variable(a)], readsFrom: reads.readsFrom)
        .map((r) => r.read<int>('n'))
        .watchSingle();
  }

  Stream<Product?> watchProduct(String id) => reads.watchById(id);

  Future<List<Product>> byIds(Iterable<String> ids) async {
    final out = await reads.byIds(ids);
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  Stream<List<Category>> watchCategories() => (db.select(db.categories)
        ..where((c) => c.deletedAt.isNull())
        ..orderBy([(c) => OrderingTerm.asc(c.sortOrder), (c) => OrderingTerm.asc(c.name)]))
      .watch();

  /// Product count per category (null key = without category), non-deleted.
  Stream<Map<String?, int>> watchCategoryCounts() {
    final c = db.products.id.count();
    final sel = db.selectOnly(db.products)
      ..addColumns([db.products.categoryId, c])
      ..where(db.products.deletedAt.isNull())
      ..groupBy([db.products.categoryId]);
    return sel.watch().map((rows) =>
        {for (final r in rows) r.read(db.products.categoryId): r.read(c) ?? 0});
  }

  Stream<List<Supplier>> watchSuppliers() => (db.select(db.suppliers)
        ..where((s) => s.deletedAt.isNull())
        ..orderBy([(s) => OrderingTerm.asc(s.name)]))
      .watch();

  Stream<List<StockMovement>> watchMovements(String productId, {int limit = 50}) =>
      (db.select(db.stockMovements)
            ..where((m) =>
                m.productId.equals(productId) & m.deletedAt.isNull() & m.type.isNotIn(valueOnlyMovementTypes))
            ..orderBy([(m) => OrderingTerm.desc(m.createdAt)])
            ..limit(limit))
          .watch();

  Stream<ProductStats> watchStats(String productId, {int days = 30}) {
    final since = DateTime.now().subtract(Duration(days: days));
    // Net = sold in the window by sale date − returned in the window by
    // return date (FIN ПР-ФЛ-11, CANON §22 #13), the products report rule:
    // a return made today lowers today's figures, not the sale's day.
    final sales = db.customSelect(
      'SELECT COALESCE((SELECT SUM(si.qty) FROM sale_items si JOIN sales s ON s.id = si.sale_id '
      "  WHERE si.product_id = ?1 AND s.created_at >= ?2 AND s.status NOT IN ('voided', 'held') "
      '  AND si.deleted_at IS NULL AND s.deleted_at IS NULL), 0) '
      '- COALESCE((SELECT SUM(ri.qty) FROM return_items ri JOIN returns r ON r.id = ri.return_id '
      '  WHERE ri.product_id = ?1 AND r.created_at >= ?2 AND r.deleted_at IS NULL), 0) AS q, '
      'COALESCE((SELECT SUM(si.total) FROM sale_items si JOIN sales s ON s.id = si.sale_id '
      "  WHERE si.product_id = ?1 AND s.created_at >= ?2 AND s.status NOT IN ('voided', 'held') "
      '  AND si.deleted_at IS NULL AND s.deleted_at IS NULL), 0) '
      '- COALESCE((SELECT SUM(ri.amount) FROM return_items ri JOIN returns r ON r.id = ri.return_id '
      '  WHERE ri.product_id = ?1 AND r.created_at >= ?2 AND r.deleted_at IS NULL), 0) AS r, '
      '(SELECT COUNT(DISTINCT si.sale_id) FROM sale_items si JOIN sales s ON s.id = si.sale_id '
      "  WHERE si.product_id = ?1 AND s.created_at >= ?2 AND s.status NOT IN ('voided', 'held') "
      '  AND si.deleted_at IS NULL AND s.deleted_at IS NULL) AS n',
      variables: [Variable.withString(productId), Variable.withDateTime(since)],
      readsFrom: {db.saleItems, db.sales, db.returnItems, db.returns, db.stockMovements},
    ).watchSingle();
    return sales.asyncMap((row) async {
      // Last receipt, ignoring lines of reversed receipt documents.
      final last = await db
          .customSelect(
            'SELECT MAX(m.created_at) AS mx FROM stock_movements m '
            "WHERE m.product_id = ? AND m.type = 'receipt' AND m.deleted_at IS NULL "
            "AND NOT (m.doc_type = 'goods_receipts' AND m.doc_id IN "
            "(SELECT id FROM goods_receipts WHERE status = 'reversed'))",
            variables: [Variable.withString(productId)],
            readsFrom: {db.stockMovements, db.goodsReceipts},
          )
          .map((r) => r.readNullable<DateTime>('mx'))
          .getSingle();
      return ProductStats(
        soldQty: Qty.round((row.data['q'] as num? ?? 0).toDouble()),
        revenue: (row.data['r'] as num? ?? 0).round(),
        receipts: row.read<int>('n'),
        lastReceiptAt: last,
      );
    });
  }

  // ------------------------------------------------------------- validation

  /// Returns the product (non-deleted) that already uses [barcode] (a live
  /// row of `barcodes`), except [excludeId]; null when the barcode is free.
  Future<Product?> barcodeOwner(String barcode, {String? excludeId}) async {
    final b = barcode.trim();
    if (b.isEmpty) return null;
    return reads.byBarcode(b, excludeId: excludeId);
  }

  /// Exact lookup for scanners: barcode first, then SKU (non-deleted).
  Future<Product?> findByCode(String code) => reads.byCode(code);

  Future<bool> isBarcodeTaken(String barcode, {String? excludeId}) async =>
      await barcodeOwner(barcode, excludeId: excludeId) != null;

  /// Next free internal EAN-13 (200…). Removed barcodes and those of deleted
  /// products count too, so an old label never scans as a new item.
  Future<String> nextInternalBarcode() async {
    final rows = await db.customSelect(
      "SELECT MAX(CAST(SUBSTR(code, 4, 9) AS INTEGER)) AS m FROM barcodes "
      "WHERE LENGTH(code) = 13 AND code GLOB '200[0-9]*' AND code NOT GLOB '*[^0-9]*'",
      readsFrom: {db.barcodes},
    ).getSingle();
    var seq = (rows.read<int?>('m') ?? 0) + 1;
    while (true) {
      final code = Ean13.internal(seq);
      if (await barcodeOwner(code) == null) return code;
      seq++;
    }
  }

  /// Suggests the next numeric SKU (max numeric SKU + 1, zero-padded to 5).
  Future<String> suggestSku() async {
    final row = await db.customSelect(
      "SELECT MAX(CAST(sku AS INTEGER)) AS m, MAX(LENGTH(sku)) AS l FROM product_variants "
      "WHERE sku IS NOT NULL AND sku <> '' AND sku NOT GLOB '*[^0-9]*'",
      readsFrom: {db.productVariants},
    ).getSingle();
    final next = (row.read<int?>('m') ?? 0) + 1;
    final width = (row.read<int?>('l') ?? 5).clamp(5, 12);
    return next.toString().padLeft(width, '0');
  }

  /// True when the product has any document/ledger history and therefore
  /// may only be archived, never deleted.
  Future<bool> hasHistory(String productId) async {
    final row = await db.customSelect(
      'SELECT '
      '(SELECT COUNT(*) FROM stock_movements WHERE product_id = ?1) + '
      '(SELECT COUNT(*) FROM sale_items WHERE product_id = ?1) + '
      '(SELECT COUNT(*) FROM purchase_order_items WHERE product_id = ?1) + '
      '(SELECT COUNT(*) FROM inventory_count_items WHERE product_id = ?1) + '
      '(SELECT COUNT(*) FROM return_items WHERE product_id = ?1) + '
      '(SELECT COUNT(*) FROM warranty_claims WHERE product_id = ?1) AS n',
      variables: [Variable.withString(productId)],
    ).getSingle();
    return row.read<int>('n') > 0;
  }

  // ------------------------------------------------------------------ writes

  /// Creates ([existing] == null) or updates a product.
  ///
  /// On update [existing] is the snapshot the editor was opened with: only
  /// fields the user changed relative to that snapshot are written, so a
  /// concurrent change (e.g. a receipt recalculating the average cost on
  /// another register) is not overwritten with stale values.
  /// [canEditPrices] = false rejects any change of retail/wholesale/cost/VAT
  /// of an existing product. Returns the product id.
  Future<String> saveProduct(ProductDraft d,
      {Product? existing, String? userId, bool canEditPrices = true}) async {
    final l = L.current;
    final name = d.name.trim();
    if (name.isEmpty) throw BusinessException(l.prodErrEnterName);
    if (name.length > 200) throw BusinessException(l.prodNameTooLong);
    if (d.price < 0) throw BusinessException(l.prodErrPriceNegative);
    if (d.costPrice < 0) throw BusinessException(l.prodErrCostNegative);
    if ((d.wholesalePrice ?? 0) < 0) throw BusinessException(l.prodErrWholesaleNegative);
    if (d.vatPercent < 0 || d.vatPercent > 100) throw BusinessException(l.prodErrVatRange);
    if (d.minStock < 0) throw BusinessException(l.prodErrMinStockNegative);
    if (d.initialStock < 0) throw BusinessException(l.prodErrInitStockNegative);
    final barcode = _blankToNull(d.barcode);
    if (barcode != null) {
      final owner = await barcodeOwner(barcode, excludeId: existing?.id);
      if (owner != null) {
        throw BusinessException(l.prodErrBarcodeUsedBy(barcode, owner.name), code: LegacyErrorCodes.barcode);
      }
    }
    if (existing == null && d.trackStock && !Qty.isFractional(d.unit) &&
        d.initialStock != d.initialStock.roundToDouble()) {
      throw BusinessException(l.prodErrInitStockInteger(Qty.unitLabel(d.unit, l)));
    }
    if (existing != null && !canEditPrices) {
      if (d.price != existing.price ||
          d.costPrice != existing.costPrice ||
          d.wholesalePrice != existing.wholesalePrice ||
          d.vatPercent != existing.vatPercent) {
        throw BusinessException(l.prodNoPricePerm, code: ErrorCodeSynonyms.perm);
      }
    }
    final now = DateTime.now();
    return db.transaction(() async {
      // Re-check inside the transaction: another register may have saved the
      // same barcode a moment ago.
      if (barcode != null && await barcodeOwner(barcode, excludeId: existing?.id) != null) {
        throw BusinessException(l.prodErrBarcodeUsedOther(barcode), code: LegacyErrorCodes.barcode);
      }
      if (existing == null) {
        final id = newId();
        await db.into(db.products).insert(ProductsCompanion.insert(
              id: id,
              name: name,
              categoryId: Value(d.categoryId),
              unit: Value(d.unit),
              vatPercent: Value(d.vatPercent),
              trackStock: Value(d.trackStock),
              allowNegativeStock: Value(d.allowNegativeStock),
              warrantyMonths: Value(d.warrantyMonths),
              isActive: Value(d.isActive),
              isFavorite: Value(d.isFavorite),
              description: Value(_blankToNull(d.description)),
              createdAt: Value(now),
              updatedAt: Value(now),
              isWeighted: Value(d.unit == 'kg'),
            ));
        await db.markDirty('products', id);
        // the v8 rows of the card (DB §3.3.5, §3.3.9, §3.3.11, §3.5.2)
        final at = _s(now);
        await ensureDefaultVariant(_sql, id,
            sku: _blankToNull(d.sku), minStock: Qty.round(d.minStock), lastCost: d.costPrice, atS: at);
        if (barcode != null) await setPrimaryBarcode(_sql, id, barcode, atS: at);
        await _setPrice(PriceListCodes.retail, id, d.price, userId, at);
        if (d.wholesalePrice != null) await _setPrice(PriceListCodes.wholesale, id, d.wholesalePrice, userId, at);
        if (d.supplierId != null) await setDefaultSupplier(_sql, id, d.supplierId, atS: at);
        await refreshCatalogFts(_sql, productIds: [id]);
        await db.audit(AuditCodes.productCreate,
            userId: userId,
            entity: 'product',
            entityId: id,
            details: '$name; цена ${Money.format(d.price)}'); // l10n-ignore
        if (d.trackStock && d.initialStock > 0) {
          await stock.receive(
            productId: id,
            qty: Qty.round(d.initialStock),
            unitCost: d.costPrice,
            userId: userId,
            reason: 'Начальный остаток', // l10n-ignore
          );
        }
        return id;
      }

      // Current row (may differ from the snapshot if someone else saved).
      final cur = (await reads.byId(existing.id))!;
      if (cur.deletedAt != null) throw BusinessException(l.prodErrAlreadyDeleted);
      var c = const ProductsCompanion();
      final changes = <String>[];
      // Labels below go to the audit log (stored in the DB), so they stay
      // Russian (spec «Not translated»).
      // A field is written when the user changed it relative to the snapshot
      // and it differs from the current value.
      void diff<T>(String label, T base, T current, T newV, ProductsCompanion Function(ProductsCompanion) set) {
        if (base != newV && current != newV) {
          c = set(c);
          changes.add(label);
        }
      }

      final e = existing;
      diff('название', e.name, cur.name, name, (c) => c.copyWith(name: Value(name))); // l10n-ignore
      diff('категория', e.categoryId, cur.categoryId, d.categoryId, // l10n-ignore
          (c) => c.copyWith(categoryId: Value(d.categoryId)));
      final unitChanged = e.unit != d.unit && cur.unit != d.unit;
      if (unitChanged && cur.trackStock && !Qty.isFractional(d.unit) &&
          cur.stockQty != cur.stockQty.roundToDouble()) {
        throw BusinessException(
            l.prodErrFractionalStock(Qty.format(cur.stockQty, cur.unit, l), Qty.unitLabel(d.unit, l)));
      }
      diff('ед.', e.unit, cur.unit, d.unit, (c) => c.copyWith(unit: Value(d.unit))); // l10n-ignore
      final desc = _blankToNull(d.description);
      diff('описание', e.description, cur.description, desc, (c) => c.copyWith(description: Value(desc))); // l10n-ignore
      diff('активность', e.isActive, cur.isActive, d.isActive, (c) => c.copyWith(isActive: Value(d.isActive))); // l10n-ignore
      diff('избранное', e.isFavorite, cur.isFavorite, d.isFavorite, // l10n-ignore
          (c) => c.copyWith(isFavorite: Value(d.isFavorite)));
      // the values of the v8 rows (variant, barcode, prices, supplier, stock
      // cost): flags instead of product columns (E5 G4)
      final v8 = <String>{};
      void diffV8<T>(String key, String label, T base, T current, T newV) {
        if (base != newV && current != newV) {
          v8.add(key);
          changes.add(label);
        }
      }

      final priceChanged = e.price != d.price && cur.price != d.price;
      diffV8('price', 'цена', e.price, cur.price, d.price); // l10n-ignore
      final costChanged = e.costPrice != d.costPrice && cur.costPrice != d.costPrice;
      diffV8('cost', 'себестоимость', e.costPrice, cur.costPrice, d.costPrice); // l10n-ignore
      diffV8('wholesale', 'опт', e.wholesalePrice, cur.wholesalePrice, d.wholesalePrice); // l10n-ignore
      diff('НДС', e.vatPercent, cur.vatPercent, d.vatPercent, (c) => c.copyWith(vatPercent: Value(d.vatPercent))); // l10n-ignore
      diffV8('barcode', 'штрихкод', e.barcode, cur.barcode, barcode); // l10n-ignore
      final sku = _blankToNull(d.sku);
      diffV8('sku', 'артикул', e.sku, cur.sku, sku); // l10n-ignore
      diff('учёт остатка', e.trackStock, cur.trackStock, d.trackStock, // l10n-ignore
          (c) => c.copyWith(trackStock: Value(d.trackStock)));
      diff('минус', e.allowNegativeStock, cur.allowNegativeStock, d.allowNegativeStock, // l10n-ignore
          (c) => c.copyWith(allowNegativeStock: Value(d.allowNegativeStock)));
      final minStock = Qty.round(d.minStock);
      diffV8('min', 'мин. остаток', e.minStock, cur.minStock, minStock); // l10n-ignore
      diff('гарантия', e.warrantyMonths, cur.warrantyMonths, d.warrantyMonths, // l10n-ignore
          (c) => c.copyWith(warrantyMonths: Value(d.warrantyMonths)));
      diffV8('supplier', 'поставщик', e.supplierId, cur.supplierId, d.supplierId); // l10n-ignore
      if (changes.isEmpty) return cur.id;

      if (c.unit.present) c = c.copyWith(isWeighted: Value(d.unit == 'kg'));
      await (db.update(db.products)..where((p) => p.id.equals(cur.id)))
          .write(c.copyWith(updatedAt: Value(now)));
      await db.markDirty('products', cur.id);
      // the v8 rows of the changed fields (the columns above are mirrors)
      final at = _s(now);
      await ensureDefaultVariant(_sql, cur.id, atS: at);
      if (v8.contains('price')) await _setPrice(PriceListCodes.retail, cur.id, d.price, userId, at);
      if (v8.contains('wholesale')) {
        await _setPrice(PriceListCodes.wholesale, cur.id, d.wholesalePrice, userId, at);
      }
      if (v8.contains('barcode')) await setPrimaryBarcode(_sql, cur.id, barcode, atS: at);
      if (v8.contains('sku')) await setVariantSku(_sql, cur.id, sku, atS: at);
      if (v8.contains('min')) await setVariantMinStock(_sql, cur.id, minStock, atS: at);
      if (v8.contains('supplier')) await setDefaultSupplier(_sql, cur.id, d.supplierId, atS: at);
      // a new cost: the stock is revalued by a cost adjustment (DB §3.4.13)
      if (v8.contains('cost')) await stock.adjustUnitCost(productId: cur.id, unitCost: d.costPrice, userId: userId);
      await refreshCatalogFts(_sql, productIds: [cur.id]);
      if (priceChanged) {
        await db.audit(AuditCodes.productPrice,
            userId: userId,
            entity: 'product',
            entityId: cur.id,
            details: '${Money.format(cur.price)} → ${Money.format(d.price)}');
      }
      if (costChanged) {
        await db.audit(AuditCodes.productCost,
            userId: userId,
            entity: 'product',
            entityId: cur.id,
            details: '${Money.format(cur.costPrice)} → ${Money.format(d.costPrice)}');
      }
      await db.audit(AuditCodes.productUpdate,
          userId: userId, entity: 'product', entityId: cur.id, details: changes.join(', '));
      return cur.id;
    });
  }

  Future<void> setActive(Iterable<String> ids, bool active, {String? userId}) async {
    final list = ids.toList();
    if (list.isEmpty) return;
    await db.transaction(() async {
      for (final chunk in list.slices(500)) {
        await (db.update(db.products)..where((p) => p.id.isIn(chunk))).write(
            ProductsCompanion(isActive: Value(active), updatedAt: Value(DateTime.now())));
      }
      for (final id in list) {
        await db.markDirty('products', id);
      }
      await refreshCatalogFts(_sql, productIds: list);
      await db.audit(active ? AuditCodes.productUnarchive : AuditCodes.productArchive,
          userId: userId,
          entity: 'product',
          entityId: list.length == 1 ? list.first : null,
          details: list.length == 1 ? null : '${list.length} товаров'); // l10n-ignore
    });
  }

  Future<void> setFavorite(String id, bool fav) async {
    await (db.update(db.products)..where((p) => p.id.equals(id)))
        .write(ProductsCompanion(isFavorite: Value(fav), updatedAt: Value(DateTime.now())));
    await db.markDirty('products', id);
  }

  /// Soft-deletes a product. Throws when it has history (archive instead).
  Future<void> deleteProduct(String id, {String? userId}) async {
    await db.transaction(() async {
      // Checked inside the transaction so a sale made meanwhile blocks it.
      if (await hasHistory(id)) {
        throw BusinessException(L.current.prodErrHasHistory,
            code: ErrorCodes.hasHistory);
      }
      final p = await (db.select(db.products)..where((t) => t.id.equals(id))).getSingle();
      final now = DateTime.now();
      await (db.update(db.products)..where((t) => t.id.equals(id))).write(ProductsCompanion(
          deletedAt: Value(now), isActive: const Value(false), updatedAt: Value(now)));
      await db.markDirty('products', id, op: 'delete');
      // its variant, barcodes and supplier links go with it: the barcode is
      // free again, as in 1.x (the unique index covered live products)
      final at = _s(now);
      for (final t in ['barcodes', 'product_variants', 'product_suppliers']) {
        await _sql.exec(
            'UPDATE $t SET deleted_at = ?, updated_at = ? WHERE ${t == 'barcodes' ? 'variant_id IN (SELECT id FROM '
            'product_variants WHERE product_id = ?)' : 'product_id = ?'} AND deleted_at IS NULL',
            [at, at, id]);
      }
      await refreshCatalogFts(_sql, productIds: [id]);
      await db.audit(AuditCodes.productDelete, userId: userId, entity: 'product', entityId: id, details: p.name);
    });
  }

  Future<void> setCategory(Iterable<String> ids, String? categoryId, {String? userId}) async {
    final list = ids.toList();
    if (list.isEmpty) return;
    await db.transaction(() async {
      for (final chunk in list.slices(500)) {
        await (db.update(db.products)..where((p) => p.id.isIn(chunk))).write(
            ProductsCompanion(categoryId: Value(categoryId), updatedAt: Value(DateTime.now())));
      }
      for (final id in list) {
        await db.markDirty('products', id);
      }
      await refreshCatalogFts(_sql, productIds: list);
      await db.audit(AuditCodes.productBulkCategory,
          userId: userId, entity: 'category', entityId: categoryId, details: '${list.length} товаров'); // l10n-ignore
    });
  }

  /// Applies new retail prices (productId -> price). Each change is audited.
  Future<int> applyPrices(Map<String, int> newPrices, {String? userId, String? note}) async {
    var changed = 0;
    await db.transaction(() async {
      final products = await byIds(newPrices.keys);
      final now = DateTime.now();
      for (final p in products) {
        final np = newPrices[p.id]!;
        if (np < 0) throw BusinessException(L.current.prodErrPriceNegativeFor(p.name));
        if (np == p.price) continue;
        await (db.update(db.products)..where((t) => t.id.equals(p.id)))
            .write(ProductsCompanion(updatedAt: Value(now)));
        await db.markDirty('products', p.id);
        await _setPrice(PriceListCodes.retail, p.id, np, userId, _s(now));
        await db.audit(AuditCodes.productPrice,
            userId: userId,
            entity: 'product',
            entityId: p.id,
            details: '${Money.format(p.price)} → ${Money.format(np)}${note == null ? '' : '; $note'}');
        changed++;
      }
      await db.audit(AuditCodes.productBulkPrice,
          userId: userId, details: '${note ?? ''}; изменено $changed из ${newPrices.length}'); // l10n-ignore
    });
    return changed;
  }

  static int _s(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

  /// A price of the default variant in the list [code] (a row of the price
  /// register + `price_list_current`, DB §3.3.11); the list becomes active
  /// with its first price.
  Future<void> _setPrice(String code, String productId, int? price, String? userId, int at) async {
    final listId = code == PriceListCodes.retail ? await defaultPriceListId(_sql) : await wholesalePriceListId(_sql);
    if (listId == null) throw StateError('price list $code is missing');
    if (code == PriceListCodes.wholesale && price != null) {
      await _sql.exec('UPDATE price_lists SET is_active = 1, updated_at = ? WHERE id = ? AND is_active = 0', [at, listId]);
    }
    await addPrice(_sql,
        listId: listId,
        variantId: productId,
        productId: productId,
        price: price,
        docType: PriceDocTypes.products,
        docId: productId,
        userId: userId,
        atS: at);
  }

  // -------------------------------------------------------------- categories

  Future<String> saveCategory({String? id, required String name, required int color}) async {
    final n = name.trim();
    if (n.isEmpty) throw BusinessException(L.current.prodErrEnterCategoryName);
    if (n.length > 120) throw BusinessException(L.current.prodErrCategoryNameTooLong);
    final all = await (db.select(db.categories)..where((c) => c.deletedAt.isNull())).get();
    final dup = all.firstWhereOrNull((c) => c.id != id && c.name.toLowerCase() == n.toLowerCase());
    if (dup != null) throw BusinessException(L.current.prodErrCategoryExists(dup.name));
    final now = DateTime.now();
    if (id == null) {
      final newIdV = newId();
      final maxSort = all.isEmpty ? 0 : all.map((c) => c.sortOrder).max;
      await db.into(db.categories).insert(CategoriesCompanion.insert(
          id: newIdV,
          name: n,
          color: Value(color),
          sortOrder: Value(maxSort + 1),
          createdAt: Value(now),
          updatedAt: Value(now)));
      await db.markDirty('categories', newIdV);
      return newIdV;
    }
    await (db.update(db.categories)..where((c) => c.id.equals(id)))
        .write(CategoriesCompanion(name: Value(n), color: Value(color), updatedAt: Value(now)));
    await db.markDirty('categories', id);
    return id;
  }

  Future<void> reorderCategories(List<String> orderedIds) async {
    await db.transaction(() async {
      for (var i = 0; i < orderedIds.length; i++) {
        await (db.update(db.categories)..where((c) => c.id.equals(orderedIds[i])))
            .write(CategoriesCompanion(sortOrder: Value(i), updatedAt: Value(DateTime.now())));
        await db.markDirty('categories', orderedIds[i]);
      }
    });
  }

  Future<int> categoryProductCount(String categoryId) async {
    final c = db.products.id.count();
    return (db.selectOnly(db.products)
          ..addColumns([c])
          ..where(db.products.categoryId.equals(categoryId) & db.products.deletedAt.isNull()))
        .map((r) => r.read(c) ?? 0)
        .getSingle();
  }

  /// Soft-deletes a category. When it still has products, [moveTo] must be
  /// given: a category id, or null with [moveToNone] = true for "Без категории".
  Future<void> deleteCategory(String id,
      {String? moveTo, bool moveToNone = false, String? userId}) async {
    final count = await categoryProductCount(id);
    if (count > 0 && moveTo == null && !moveToNone) {
      throw BusinessException(L.current.prodErrCategoryInUse('$count'),
          code: ErrorCodes.categoryInUse);
    }
    if (moveTo == id) throw BusinessException(L.current.prodErrPickOtherCategory);
    await db.transaction(() async {
      final now = DateTime.now();
      // Move all referencing rows (deleted ones too) so nothing points to a
      // deleted category.
      final ids = await (db.selectOnly(db.products)
            ..addColumns([db.products.id])
            ..where(db.products.categoryId.equals(id)))
          .map((r) => r.read(db.products.id)!)
          .get();
      if (ids.isNotEmpty) {
        await (db.update(db.products)..where((p) => p.categoryId.equals(id)))
            .write(ProductsCompanion(categoryId: Value(moveTo), updatedAt: Value(now)));
        for (final pid in ids) {
          await db.markDirty('products', pid);
        }
      }
      await (db.update(db.categories)..where((c) => c.id.equals(id)))
          .write(CategoriesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      await db.markDirty('categories', id, op: 'delete');
      await db.audit(AuditCodes.categoryDelete,
          userId: userId, entity: 'category', entityId: id, details: 'перенесено товаров: ${ids.length}'); // l10n-ignore
    });
  }

  // ------------------------------------------------------------ import/export

  /// Matches parsed rows with the database. Rows with errors are skipped.
  Future<List<PlannedImport>> planImport(List<ImportRow> rows, {required bool updateExisting}) async {
    final out = <PlannedImport>[];
    for (final r in rows) {
      if (!r.isValid) {
        out.add(PlannedImport(r, ImportAction.skip, note: r.errors.join('; ')));
        continue;
      }
      final existing = r.barcode == null ? null : await barcodeOwner(r.barcode!);
      if (existing == null) {
        out.add(PlannedImport(r, ImportAction.create));
      } else if (updateExisting) {
        out.add(PlannedImport(r, ImportAction.update,
            existing: existing,
            note: r.stock != null ? L.current.prodImpNoteStockUnchanged : null));
      } else {
        out.add(PlannedImport(r, ImportAction.skip,
            existing: existing, note: L.current.prodImpNoteBarcodeTaken(existing.name)));
      }
    }
    return out;
  }

  Future<ImportResult> applyImport(List<PlannedImport> plan,
      {String? userId, bool canEditPrices = true, bool canSetCost = true}) async {
    final res = ImportResult();
    await db.transaction(() async {
      final cats = await (db.select(db.categories)..where((c) => c.deletedAt.isNull())).get();
      final byName = {for (final c in cats) c.name.toLowerCase(): c.id};
      var sort = cats.isEmpty ? 0 : cats.map((c) => c.sortOrder).max;
      Future<String?> catId(String? name) async {
        if (name == null) return null;
        final k = name.toLowerCase();
        final found = byName[k];
        if (found != null) return found;
        final id = newId();
        sort++;
        await db.into(db.categories).insert(CategoriesCompanion.insert(
            id: id,
            name: name,
            sortOrder: Value(sort),
            color: Value(categoryPalette[(sort) % categoryPalette.length])));
        await db.markDirty('categories', id);
        byName[k] = id;
        res.categoriesCreated++;
        return id;
      }

      for (final pl in plan) {
        final r = pl.row;
        switch (pl.action) {
          case ImportAction.skip:
            res.skipped++;
          case ImportAction.create:
            final draft = ProductDraft(
              name: r.name,
              barcode: r.barcode,
              sku: r.sku,
              categoryId: await catId(r.category),
              price: r.price ?? 0,
              costPrice: canSetCost ? (r.cost ?? 0) : 0,
              unit: r.unit,
              initialStock: r.stock ?? 0,
            );
            await saveProduct(draft, userId: userId);
            res.created++;
          case ImportAction.update:
            final cur = (await reads.byId(pl.existing!.id))!;
            final draft = ProductDraft.fromProduct(cur)..name = r.name;
            // An empty unit cell must not reset e.g. «кг» to «шт».
            if (r.unitGiven) draft.unit = r.unit;
            if (r.sku != null) draft.sku = r.sku;
            if (r.category != null) draft.categoryId = await catId(r.category);
            if (canEditPrices && r.price != null) draft.price = r.price!;
            await saveProduct(draft, existing: cur, userId: userId);
            res.updated++;
        }
      }
      await db.audit(AuditCodes.productImport,
          userId: userId,
          details: 'создано ${res.created}, обновлено ${res.updated}, пропущено ${res.skipped}'); // l10n-ignore
    });
    return res;
  }

  /// CSV of products matching [q] (no limit), or of [ids] when given.
  Future<String> exportCsv(ProductQuery q, {Iterable<String>? ids, bool includeCost = true}) async {
    final products = ids != null ? await byIds(ids) : await listProducts(q.unlimited);
    final cats = await (db.select(db.categories)).get();
    final catName = {for (final c in cats) c.id: c.name};
    final rows = <List<String>>[
      ['name', 'barcode', 'sku', 'category', 'price', if (includeCost) 'cost', 'unit', 'stock'],
      for (final p in products)
        [
          p.name,
          p.barcode ?? '',
          p.sku ?? '',
          p.categoryId == null ? '' : (catName[p.categoryId] ?? ''),
          moneyCsv(p.price),
          if (includeCost) moneyCsv(p.costPrice),
          // Language-independent so the file re-imports under any UI language.
          Qty.unitLabel(p.unit, L.of('ru')),
          qtyCsv(p.stockQty),
        ],
    ];
    return toCsv(rows);
  }
}

// ------------------------------------------------------------------ providers

final productsRepoProvider = Provider<ProductsRepo>(
    (ref) => ProductsRepo(ref.watch(databaseProvider), ref.watch(stockServiceProvider)));

final productListProvider = StreamProvider.autoDispose.family<List<Product>, ProductQuery>(
    (ref, q) => ref.watch(productsRepoProvider).watchProducts(q));

final productCountProvider = StreamProvider.autoDispose.family<int, ProductQuery>(
    (ref, q) => ref.watch(productsRepoProvider).watchCount(q.unlimited));

final productCategoriesProvider =
    StreamProvider<List<Category>>((ref) => ref.watch(productsRepoProvider).watchCategories());

final categoryCountsProvider = StreamProvider.autoDispose<Map<String?, int>>(
    (ref) => ref.watch(productsRepoProvider).watchCategoryCounts());

final productSuppliersProvider = StreamProvider.autoDispose<List<Supplier>>(
    (ref) => ref.watch(productsRepoProvider).watchSuppliers());

final productByIdProvider = StreamProvider.autoDispose.family<Product?, String>(
    (ref, id) => ref.watch(productsRepoProvider).watchProduct(id));

final productStatsProvider = StreamProvider.autoDispose.family<ProductStats, String>(
    (ref, id) => ref.watch(productsRepoProvider).watchStats(id));

final productMovementsProvider = StreamProvider.autoDispose.family<List<StockMovement>, String>(
    (ref, id) => ref.watch(productsRepoProvider).watchMovements(id));
