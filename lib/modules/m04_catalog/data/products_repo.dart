// Data access for the products module: catalog queries (paged, filtered in
// SQL), reference-data writes (products, categories) and bulk / import ops.
// Stock is only changed through StockService (initial stock on creation).
import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/db/text_search.dart';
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
    this.generatedBarcode,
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

  /// The store code the generator suggested in the editor (R1): when the
  /// saved barcode equals it, the save is audited as `product.barcode_generate`.
  String? generatedBarcode;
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
  ProductsRepo(this.db, [StockService? stock]) : stock = stock ?? StockService(db);
  final AppDatabase db;
  final StockService stock;

  // ------------------------------------------------------------------ queries

  Expression<bool> _where($ProductsTable p, ProductQuery q) {
    Expression<bool> w = p.deletedAt.isNull();
    switch (q.active) {
      case ActiveFilter.active:
        w = w & p.isActive.equals(true);
      case ActiveFilter.archived:
        w = w & p.isActive.equals(false);
      case ActiveFilter.all:
        break;
    }
    if (q.categoryId == noCategoryId) {
      w = w & p.categoryId.isNull();
    } else if (q.categoryId != null) {
      w = w & p.categoryId.equals(q.categoryId!);
    }
    if (q.favoritesOnly) w = w & p.isFavorite.equals(true);
    final added = q.addedDays;
    if (added != null) w = w & p.createdAt.isBiggerOrEqualValue(addedSince(added, DateTime.now()));
    switch (q.stock) {
      case StockFilter.all:
        break;
      case StockFilter.inStock:
        // Untracked goods (services, bags…) are always available.
        w = w & (p.trackStock.equals(false) | p.stockQty.isBiggerThanValue(0));
      case StockFilter.low:
        w = w &
            p.trackStock.equals(true) &
            p.minStock.isBiggerThanValue(0) &
            p.stockQty.isBiggerThanValue(0) &
            p.stockQty.isSmallerOrEqual(p.minStock);
      case StockFilter.out:
        w = w & p.trackStock.equals(true) & p.stockQty.isSmallerOrEqualValue(0);
      case StockFilter.negative:
        w = w & p.trackStock.equals(true) & p.stockQty.isSmallerThanValue(0);
    }
    final s = likeSafe(q.search.trim());
    if (s.isNotEmpty) {
      // The rows of `barcode = s OR sku LIKE %s% OR barcode LIKE %s%` and of
      // `name / sku LIKE %v%` for every case variant: `like` ignores case,
      // so each test is asked once ([likeVariants] starts with s itself).
      Expression<bool> m = p.barcode.equals(s) | likeContains(p.barcode, s);
      for (final v in likeVariants(s)) {
        m = m | likeContains(p.name, v) | likeContains(p.sku, v);
      }
      w = w & m;
    }
    if (q.gap != null) w = w & _gapWhere(p, q.gap!, q.withPhoto);
    return w;
  }

  /// Rows of [p] with [gap] ([ProductGap.sql]; [withPhoto] for photos).
  Expression<bool> _gapWhere($ProductsTable p, ProductGap gap, Set<String> withPhoto) {
    final sql = gap.sql;
    if (sql != null) return CustomExpression<bool>(sql);
    return withPhoto.isEmpty ? const Constant(true) : p.id.isNotIn(withPhoto);
  }

  /// «Не заполнено» counts: products matching [q] (its own gap and paging
  /// ignored) per gap. [withPhoto] = ids of the products with a photo.
  Stream<Map<ProductGap, int>> watchGapCounts(ProductQuery q, {Set<String> withPhoto = const {}}) {
    final p = db.products;
    final counts = {for (final g in ProductGap.values) g: countAll(filter: _gapWhere(p, g, withPhoto))};
    final sel = db.selectOnly(p)
      ..addColumns(counts.values.toList())
      ..where(_where(p, q.copyWith(gap: () => null)));
    return sel.map((r) => {for (final e in counts.entries) e.key: r.read(e.value) ?? 0}).watchSingle();
  }

  /// The list's order: [ProductQuery.sort], then name, then id.
  List<OrderingTerm> _order($ProductsTable p, ProductQuery q) {
    final mode = q.descending ? OrderingMode.desc : OrderingMode.asc;
    return [
      switch (q.sort) {
        ProductSort.name => OrderingTerm(expression: p.name, mode: mode),
        ProductSort.price => OrderingTerm(expression: p.price, mode: mode),
        ProductSort.stock => OrderingTerm(expression: p.stockQty, mode: mode),
        ProductSort.margin => OrderingTerm(
            expression: const CustomExpression<double>(
                'CASE WHEN price > 0 THEN (price - cost_price) * 1.0 / price ELSE -1 END'),
            mode: mode),
        ProductSort.updated => OrderingTerm(expression: p.updatedAt, mode: mode),
        ProductSort.created => OrderingTerm(expression: p.createdAt, mode: mode),
      },
      OrderingTerm.asc(p.name),
      OrderingTerm.asc(p.id),
    ];
  }

  SimpleSelectStatement<$ProductsTable, Product> _select(ProductQuery q) {
    final sel = db.select(db.products)..where((p) => _where(p, q));
    sel.orderBy([for (final t in _order(db.products, q)) (_) => t]);
    if (q.limit > 0) sel.limit(q.limit);
    return sel;
  }

  Stream<List<Product>> watchProducts(ProductQuery q) => _select(q).watch();
  Future<List<Product>> listProducts(ProductQuery q) => _select(q).get();

  /// Ids of every product matching [q] in the list's order (its page
  /// ignored), read without the rows: «Выбрать все» over the whole catalog
  /// needs only the ids, and 20,000 full rows took half a second to load. The filter is
  /// the list's own ([_where]) as SQL; the ids are read from the plain rows
  /// (drift's typed results cost about 10 µs per row, 20 times the query).
  Future<List<String>> matchingIds(ProductQuery q) async {
    final ctx = GenerationContext.fromDb(db)..buffer.write('SELECT id FROM products WHERE ');
    _where(db.products, q).writeInto(ctx);
    // in the list's order, like the rows «Выбрать все» used to read
    ctx.buffer.write(' ');
    OrderBy(_order(db.products, q)).writeInto(ctx);
    final rows =
        await db.customSelect(ctx.sql, variables: ctx.introducedVariables, readsFrom: {db.products}).get();
    return [for (final r in rows) r.read<String>('id')];
  }

  Stream<int> watchCount(ProductQuery q) {
    final c = db.products.id.count();
    final sel = db.selectOnly(db.products)
      ..addColumns([c])
      ..where(_where(db.products, q));
    return sel.map((r) => r.read(c) ?? 0).watchSingle();
  }

  Stream<Product?> watchProduct(String id) =>
      (db.select(db.products)..where((p) => p.id.equals(id))).watchSingleOrNull();

  Future<List<Product>> byIds(Iterable<String> ids) async {
    final out = <Product>[];
    for (final chunk in ids.toList().slices(500)) {
      out.addAll(await (db.select(db.products)..where((p) => p.id.isIn(chunk))).get());
    }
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
            ..where((m) => m.productId.equals(productId) & m.deletedAt.isNull())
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
            "AND NOT (m.ref_type = 'receipt' AND m.ref_id IN "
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

  /// Returns the product (non-deleted) that already uses [barcode], except
  /// [excludeId]; null when the barcode is free.
  Future<Product?> barcodeOwner(String barcode, {String? excludeId}) async {
    final b = barcode.trim();
    if (b.isEmpty) return null;
    final sel = db.select(db.products)
      ..where((p) => p.deletedAt.isNull() & p.barcode.equals(b))
      ..limit(1);
    if (excludeId != null) sel.where((p) => p.id.equals(excludeId).not());
    return sel.getSingleOrNull();
  }

  /// Exact lookup for scanners: barcode first, then SKU (non-deleted).
  Future<Product?> findByCode(String code) async {
    final c = code.trim();
    if (c.isEmpty) return null;
    final byBarcode = await barcodeOwner(c);
    if (byBarcode != null) return byBarcode;
    return (db.select(db.products)
          ..where((p) => p.deletedAt.isNull() & p.sku.equals(c))
          ..limit(1))
        .getSingleOrNull();
  }

  Future<bool> isBarcodeTaken(String barcode, {String? excludeId}) async =>
      await barcodeOwner(barcode, excludeId: excludeId) != null;

  /// What the «похожий товар» warning compares a new product with: every
  /// non-deleted product (archived ones too), only the columns it needs.
  Future<List<ProductBrief>> productBriefs() async {
    final p = db.products;
    final q = db.selectOnly(p)
      ..addColumns([p.id, p.name, p.sku, p.barcode, p.unit, p.isActive, p.price])
      ..where(p.deletedAt.isNull());
    return [
      for (final r in await q.get())
        (
          id: r.read(p.id)!,
          name: r.read(p.name)!,
          sku: r.read(p.sku),
          barcode: r.read(p.barcode),
          unit: r.read(p.unit) ?? 'pcs',
          active: r.read(p.isActive) ?? true,
          price: r.read(p.price) ?? 0,
        ),
    ];
  }

  /// Gives an existing product without a barcode the [barcode] scanned for a
  /// new one (the «похожий товар» warning: «это он»). Refused when the
  /// product is deleted, already has a barcode, or the code belongs to
  /// another product.
  Future<void> linkBarcode(String productId, String barcode, {String? userId}) async {
    final l = L.current;
    final code = barcode.trim();
    if (code.isEmpty) return;
    await db.transaction(() async {
      final cur = await (db.select(db.products)..where((t) => t.id.equals(productId))).getSingleOrNull();
      if (cur == null || cur.deletedAt != null) throw BusinessException(l.prodErrAlreadyDeleted);
      if ((cur.barcode ?? '').trim().isNotEmpty) {
        throw BusinessException(l.prodErrBarcodeUsedOther(cur.barcode!), code: LegacyErrorCodes.barcode);
      }
      final owner = await barcodeOwner(code, excludeId: productId);
      if (owner != null) {
        throw BusinessException(l.prodErrBarcodeUsedBy(code, owner.name), code: LegacyErrorCodes.barcode);
      }
      await (db.update(db.products)..where((t) => t.id.equals(productId)))
          .write(ProductsCompanion(barcode: Value(code), updatedAt: Value(DateTime.now())));
      await db.markDirty('products', productId);
      await db.audit(AuditCodes.productUpdate,
          userId: userId, entity: 'product', entityId: productId, details: 'Штрихкод $code'); // l10n-ignore
    });
  }

  /// Device index (DDD of store codes) of this register: from its document
  /// code (unique per store, assigned by the cloud), 0 when never connected.
  Future<int> _deviceIndex() async {
    // A restored / copied file keeps the code of the register it came from
    // until it syncs: its sequence could repeat codes given out since.
    if (await db.storeCodesNeedSync()) {
      throw BusinessException(L.current.prodErrBarcodeSyncFirst, code: LegacyErrorCodes.barcode);
    }
    final code = await db.deviceCode();
    final idx = Ean13.deviceIndexOf(code);
    if (idx == null) {
      throw BusinessException(L.current.prodErrBarcodeDeviceRange(code ?? ''), code: LegacyErrorCodes.barcode);
    }
    return idx;
  }

  /// Next free store code of device [deviceIndex] at or after the highest
  /// sequence used so far (deleted products count too, so a deleted
  /// product's old label never scans as a new item). [taken] holds codes
  /// handed out in the same batch but not yet visible to the query.
  Future<String> _nextStoreCode(int deviceIndex, {Set<String> taken = const {}}) async {
    final prefix = '${Ean13.storePrefix}${deviceIndex.toString().padLeft(3, '0')}';
    final row = await db.customSelect(
      'SELECT MAX(CAST(SUBSTR(barcode, 7, 6) AS INTEGER)) AS m FROM products '
      "WHERE LENGTH(barcode) = 13 AND barcode GLOB ? AND barcode NOT GLOB '*[^0-9]*'",
      variables: [Variable.withString('$prefix[0-9]*')],
      readsFrom: {db.products},
    ).getSingle();
    var seq = (row.read<int?>('m') ?? 0) + 1;
    while (true) {
      if (seq > Ean13.maxStoreSeq) {
        throw BusinessException(L.current.prodErrBarcodeRangeFull, code: LegacyErrorCodes.barcode);
      }
      final code = Ean13.store(deviceIndex, seq);
      if (!taken.contains(code) && !await _barcodeEverUsed(code)) return code;
      seq++;
    }
  }

  /// True when any product, deleted ones included, has [code].
  Future<bool> _barcodeEverUsed(String code) async {
    final r = await db.customSelect('SELECT 1 FROM products WHERE barcode = ? LIMIT 1',
        variables: [Variable.withString(code)], readsFrom: {db.products}).getSingleOrNull();
    return r != null;
  }

  /// Next free store EAN-13 of this register (`201` + device + sequence,
  /// see [Ean13.store]). Only suggests a code: nothing is written.
  Future<String> nextStoreBarcode() async => _nextStoreCode(await _deviceIndex());

  /// How many products [generateMissingBarcodes] would give a code to.
  Future<int> countMissingBarcodes({Set<String>? ids}) async {
    if (ids != null && ids.isEmpty) return 0;
    final q = db.selectOnly(db.products)
      ..addColumns([db.products.id])
      ..where(db.products.deletedAt.isNull() &
          (db.products.barcode.isNull() | db.products.barcode.trim().equals('')));
    if (ids == null) q.where(db.products.isActive.equals(true));
    final rows = await q.map((r) => r.read(db.products.id)!).get();
    return ids == null ? rows.length : rows.where(ids.contains).length;
  }

  /// Gives a store code to every product WITHOUT a barcode: the products
  /// [ids] (non-deleted), or, when [ids] is null, every active product. A
  /// product that already has a barcode is never touched (checked inside
  /// the transaction). Returns (product id, new code) in catalog order.
  Future<List<(String, String)>> generateMissingBarcodes({Set<String>? ids, String? userId}) async {
    if (ids != null && ids.isEmpty) return const [];
    return db.transaction(() async {
      final idx = await _deviceIndex();
      final q = db.select(db.products)
        ..where((p) => p.deletedAt.isNull() & (p.barcode.isNull() | p.barcode.trim().equals('')))
        ..orderBy([(p) => OrderingTerm.asc(p.name), (p) => OrderingTerm.asc(p.id)]);
      if (ids == null) {
        q.where((p) => p.isActive.equals(true));
      }
      var rows = await q.get();
      if (ids != null) rows = rows.where((p) => ids.contains(p.id)).toList();
      if (rows.isEmpty) return const <(String, String)>[];
      final out = <(String, String)>[];
      final taken = <String>{};
      final now = DateTime.now();
      for (final p in rows) {
        final code = await _nextStoreCode(idx, taken: taken);
        taken.add(code);
        await (db.update(db.products)..where((t) => t.id.equals(p.id)))
            .write(ProductsCompanion(barcode: Value(code), updatedAt: Value(now)));
        await db.markDirty('products', p.id);
        out.add((p.id, code));
      }
      await db.audit(AuditCodes.productBarcodeGenerate,
          userId: userId,
          entity: 'product',
          entityId: out.length == 1 ? out.first.$1 : null,
          details: out.length == 1
              ? out.first.$2
              : '${out.length} товаров; ${out.first.$2}…${out.last.$2}'); // l10n-ignore
      return out;
    });
  }

  /// Suggests the next numeric SKU (max numeric SKU + 1, zero-padded to 5).
  Future<String> suggestSku() async {
    final row = await db.customSelect(
      "SELECT MAX(CAST(sku AS INTEGER)) AS m, MAX(LENGTH(sku)) AS l FROM products "
      "WHERE sku IS NOT NULL AND sku <> '' AND sku NOT GLOB '*[^0-9]*'",
      readsFrom: {db.products},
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
              price: d.price,
              costPrice: Value(d.costPrice),
              sku: Value(_blankToNull(d.sku)),
              barcode: Value(barcode),
              categoryId: Value(d.categoryId),
              unit: Value(d.unit),
              wholesalePrice: Value(d.wholesalePrice),
              vatPercent: Value(d.vatPercent),
              trackStock: Value(d.trackStock),
              allowNegativeStock: Value(d.allowNegativeStock),
              minStock: Value(Qty.round(d.minStock)),
              warrantyMonths: Value(d.warrantyMonths),
              isActive: Value(d.isActive),
              isFavorite: Value(d.isFavorite),
              description: Value(_blankToNull(d.description)),
              supplierId: Value(d.supplierId),
              createdAt: Value(now),
              updatedAt: Value(now),
            ));
        await db.markDirty('products', id);
        if (barcode != null && barcode == d.generatedBarcode) {
          await db.audit(AuditCodes.productBarcodeGenerate,
              userId: userId, entity: 'product', entityId: id, details: barcode);
        }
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
            refType: 'manual',
            userId: userId,
            reason: 'Начальный остаток', // l10n-ignore
          );
        }
        return id;
      }

      // Current row (may differ from the snapshot if someone else saved).
      final cur = await (db.select(db.products)..where((p) => p.id.equals(existing.id)))
          .getSingle();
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
      final priceChanged = e.price != d.price && cur.price != d.price;
      diff('цена', e.price, cur.price, d.price, (c) => c.copyWith(price: Value(d.price))); // l10n-ignore
      final costChanged = e.costPrice != d.costPrice && cur.costPrice != d.costPrice;
      diff('себестоимость', e.costPrice, cur.costPrice, d.costPrice, // l10n-ignore
          (c) => c.copyWith(costPrice: Value(d.costPrice)));
      diff('опт', e.wholesalePrice, cur.wholesalePrice, d.wholesalePrice, // l10n-ignore
          (c) => c.copyWith(wholesalePrice: Value(d.wholesalePrice)));
      diff('НДС', e.vatPercent, cur.vatPercent, d.vatPercent, (c) => c.copyWith(vatPercent: Value(d.vatPercent))); // l10n-ignore
      diff('штрихкод', e.barcode, cur.barcode, barcode, (c) => c.copyWith(barcode: Value(barcode))); // l10n-ignore
      final sku = _blankToNull(d.sku);
      diff('артикул', e.sku, cur.sku, sku, (c) => c.copyWith(sku: Value(sku))); // l10n-ignore
      diff('учёт остатка', e.trackStock, cur.trackStock, d.trackStock, // l10n-ignore
          (c) => c.copyWith(trackStock: Value(d.trackStock)));
      diff('минус', e.allowNegativeStock, cur.allowNegativeStock, d.allowNegativeStock, // l10n-ignore
          (c) => c.copyWith(allowNegativeStock: Value(d.allowNegativeStock)));
      final minStock = Qty.round(d.minStock);
      diff('мин. остаток', e.minStock, cur.minStock, minStock, (c) => c.copyWith(minStock: Value(minStock))); // l10n-ignore
      diff('гарантия', e.warrantyMonths, cur.warrantyMonths, d.warrantyMonths, // l10n-ignore
          (c) => c.copyWith(warrantyMonths: Value(d.warrantyMonths)));
      diff('поставщик', e.supplierId, cur.supplierId, d.supplierId, // l10n-ignore
          (c) => c.copyWith(supplierId: Value(d.supplierId)));
      if (changes.isEmpty) return cur.id;

      await (db.update(db.products)..where((p) => p.id.equals(cur.id)))
          .write(c.copyWith(updatedAt: Value(now)));
      await db.markDirty('products', cur.id);
      if (changes.contains('штрихкод') && barcode != null && barcode == d.generatedBarcode) { // l10n-ignore
        await db.audit(AuditCodes.productBarcodeGenerate,
            userId: userId, entity: 'product', entityId: cur.id, details: barcode);
      }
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

  /// Renames products («Привести телефоны к формату»): id → the name it had
  /// in the preview ([from]) and the new one ([to]). Only the name changes
  /// (barcodes, prices and stock stay); each rename is synced and audited
  /// like the editor's (`product.update`, «название: было → стало»). A
  /// product deleted or renamed by someone else since the preview is
  /// skipped. Returns how many were renamed.
  Future<int> renameProducts(Map<String, ({String from, String to})> renames, {String? userId}) async {
    final l = L.current;
    for (final r in renames.values) {
      final to = r.to.trim();
      if (to.isEmpty) throw BusinessException(l.prodErrEnterName);
      if (to.length > 200) throw BusinessException(l.prodNameTooLong);
    }
    var done = 0;
    await db.transaction(() async {
      final now = DateTime.now();
      for (final e in renames.entries) {
        final to = e.value.to.trim();
        final cur = await (db.select(db.products)..where((t) => t.id.equals(e.key))).getSingleOrNull();
        if (cur == null || cur.deletedAt != null || cur.name != e.value.from || cur.name == to) continue;
        await (db.update(db.products)..where((t) => t.id.equals(cur.id)))
            .write(ProductsCompanion(name: Value(to), updatedAt: Value(now)));
        await db.markDirty('products', cur.id);
        await db.audit(AuditCodes.productUpdate,
            userId: userId, entity: 'product', entityId: cur.id, details: 'название: ${cur.name} → $to'); // l10n-ignore
        done++;
      }
    });
    return done;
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
      await (db.update(db.products)..where((t) => t.id.equals(id))).write(ProductsCompanion(
          deletedAt: Value(DateTime.now()), isActive: const Value(false), updatedAt: Value(DateTime.now())));
      await db.markDirty('products', id, op: 'delete');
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
            .write(ProductsCompanion(price: Value(np), updatedAt: Value(now)));
        await db.markDirty('products', p.id);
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
            final cur = await (db.select(db.products)..where((p) => p.id.equals(pl.existing!.id)))
                .getSingle();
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

/// Key of [productGapCountsProvider]: the catalog filters that narrow the
/// counts (every filter of the list — «Новые» too — but not the gap itself,
/// the order or the page) and the photo index.
class GapCountsQuery {
  GapCountsQuery(ProductQuery q, this.withPhoto)
      : query = q.copyWith(
            gap: () => null, sort: ProductSort.name, descending: false, withPhoto: const {}, limit: 0);
  final ProductQuery query;
  final Set<String> withPhoto;

  @override
  bool operator ==(Object other) =>
      other is GapCountsQuery &&
      other.query == query &&
      other.withPhoto.length == withPhoto.length &&
      other.withPhoto.containsAll(withPhoto);

  @override
  int get hashCode => Object.hash(query, Object.hashAllUnordered(withPhoto));
}

/// «Не заполнено» counts of the catalog filter menu.
final productGapCountsProvider = StreamProvider.autoDispose.family<Map<ProductGap, int>, GapCountsQuery>(
    (ref, k) => ref.watch(productsRepoProvider).watchGapCounts(k.query, withPhoto: k.withPhoto));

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
