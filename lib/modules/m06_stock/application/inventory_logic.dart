// Warehouse (Склад) data layer: live providers, pure calculations and the
// few document writes that have no dedicated domain service (stocktake
// drafts). Receipt documents are posted/reversed by ReceiptService; all stock
// changes go through StockService.
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/catalog_reads.dart';
import '../../../core/db/database.dart';
import '../../../core/db/doc_context.dart';
import '../../../core/db/doc_number_sql.dart';
import '../../../core/money.dart';
import '../../../core/providers.dart';
import '../../../domain/errors.dart';
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/command_context.dart';
import '../../m07_purchasing/domain/receipt_service.dart';
import '../domain/stock_service.dart';
import '../../../l10n/l10n.dart';
import 'providers.dart';
import '../../m07_purchasing/application/providers.dart';
import '../../../core/registries/audit_codes.g.dart';

export '../../m07_purchasing/domain/receipt_service.dart' show PostedReceipt, ReceiptLineInput, ReceiptStatus;
export '../../../core/db/stock_store.dart' show valueOnlyMovementTypes;

// ------------------------------------------------------------------ labels

Map<String, String> movementTypeLabelsOf(AppLocalizations l) => {
  'sale': l.commonSale,
  'return': l.commonReturn,
  'receipt': l.invReceipt,
  'receipt_reversal': l.invMoveReceiptReversal,
  'writeoff': l.invWriteoff,
  'adjustment': l.invAdjustment,
  'inventory': l.invCount,
  'transfer': l.invMoveTransfer,
};

/// Movement type labels in the UI language.
Map<String, String> get movementTypeLabels => movementTypeLabelsOf(L.current);

String movementLabel(String type, [AppLocalizations? l]) =>
    movementTypeLabelsOf(l ?? L.current)[type == 'sale_void' ? 'return' : type] ?? type;

/// The journal types a type filter of the 1.x journal covers: «Возврат»
/// shows the voids of sales too, as 1.x did (v8 type `sale_void`).
List<String> movementTypesOf(String type) => type == 'return' ? const ['return', 'sale_void'] : [type];

/// Write-off reason chips; the last one is «Другое» (comment required).
/// The chosen label is written to the movement reason as typed text.
List<String> writeOffReasonsOf(AppLocalizations l) => [
  l.invReasonDefect,
  l.invReasonExpired,
  l.invReasonSpoiled,
  l.invReasonShortage,
  l.invReasonPersonalUse,
  l.invReasonOther,
];

List<String> get writeOffReasons => writeOffReasonsOf(L.current);

Map<String, String> receiptStatusLabelsOf(AppLocalizations l) => {
  'posted': l.invReceiptPosted,
  'reversed': l.invReceiptReversed,
};

/// Receipt status labels in the UI language (also used by purchasing).
Map<String, String> get receiptStatusLabels => receiptStatusLabelsOf(L.current);

Map<String, String> countStatusLabelsOf(AppLocalizations l) => {
  'draft': l.invCountDraft,
  'completed': l.invCountCompleted,
  'cancelled': l.invCountCancelled,
};

Map<String, String> get countStatusLabels => countStatusLabelsOf(L.current);

// ------------------------------------------------------------------ providers

/// All tracked, non-deleted products (live).
final invProductsProvider = StreamProvider<List<Product>>((ref) {
  final db = ref.watch(databaseProvider);
  return CatalogReads(db).watch(where: 'p.deleted_at IS NULL', orderBy: 'p.name');
});

/// Every product including deleted ones, by id (journals reference old rows).
final invProductMapProvider = StreamProvider<Map<String, Product>>((ref) {
  final db = ref.watch(databaseProvider);
  return CatalogReads(db).watch().map((l) => {for (final p in l) p.id: p});
});

final invCategoriesProvider = StreamProvider<List<Category>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.categories)
        ..where((c) => c.deletedAt.isNull())
        ..orderBy([(c) => OrderingTerm.asc(c.sortOrder), (c) => OrderingTerm.asc(c.name)]))
      .watch();
});

final invSuppliersProvider = StreamProvider<List<Supplier>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.suppliers)
        ..where((s) => s.deletedAt.isNull())
        ..orderBy([(s) => OrderingTerm.asc(s.name)]))
      .watch();
});

final invUserNamesProvider = StreamProvider<Map<String, String>>((ref) {
  final db = ref.watch(databaseProvider);
  return db.select(db.users).watch().map((l) => {for (final u in l) u.id: u.name});
});

/// The stocktakes of the counts screen. A manual stock correction is a
/// spot count of its own (E5 G5, Р-16): the screen lists the counts as in
/// 1.x, the corrections stay in the stock movements.
final inventoryCountsProvider = StreamProvider<List<InventoryCount>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.inventoryCounts)
        ..where((c) => c.deletedAt.isNull() & c.kind.equals(CountKinds.spot).not())
        ..orderBy([(c) => OrderingTerm.desc(c.createdAt), (c) => OrderingTerm.desc(c.number)]))
      .watch();
});

final inventoryCountProvider = StreamProvider.family<InventoryCount?, String>((ref, id) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.inventoryCounts)..where((c) => c.id.equals(id))).watchSingleOrNull();
});

/// Stock moved after each counted line of [countId] was counted (item id →
/// signed sum, whole seconds as v7 stores them). The count's own movements
/// are included, so a completed count still shows the book at the moment of
/// counting.
Selectable<({String id, double moved})> countMovedSince(AppDatabase db, String countId) => db
    .customSelect(
      'SELECT i.id AS id, COALESCE((SELECT SUM(m.qty) FROM stock_movements m '
      'WHERE m.product_id = i.product_id AND m.deleted_at IS NULL '
      "AND (m.created_at > i.updated_at OR (m.doc_type = 'inventory_counts' AND m.doc_id = i.count_id))), 0) AS moved "
      'FROM inventory_count_items i WHERE i.count_id = ?1 AND i.counted_qty IS NOT NULL',
      variables: [Variable.withString(countId)],
      readsFrom: {db.stockMovements, db.inventoryCountItems},
    )
    .map((r) => (id: r.read<String>('id'), moved: Qty.round(r.read<double>('moved'))));

/// [countMovedSince] as a live map for the count screen.
final countMovedSinceProvider = StreamProvider.family<Map<String, double>, String>((ref, countId) {
  final db = ref.watch(databaseProvider);
  return countMovedSince(db, countId).watch().map((rows) => {for (final r in rows) r.id: r.moved});
});

final inventoryCountItemsProvider = StreamProvider.family<List<InventoryCountItem>, String>((ref, id) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.inventoryCountItems)..where((i) => i.countId.equals(id) & i.deletedAt.isNull())).watch();
});

final inventoryRepoProvider = Provider(
  (ref) => InventoryRepo(
    ref.watch(databaseProvider),
    ref.watch(stockServiceProvider),
    ref.watch(receiptServiceProvider),
  ),
);

// ------------------------------------------------------------------ receipt documents

/// Filter for [goodsReceiptsProvider]. Records compare by value, so equal
/// filters share one provider instance.
/// * [from] inclusive, [to] exclusive (createdAt);
/// * [status]: `posted` | `reversed` | null (all);
/// * [search]: document number («15», «№15», «A-15») or part of the supplier invoice.
typedef ReceiptsFilter = ({DateTime? from, DateTime? to, String? supplierId, String? status, String? search});

const ReceiptsFilter allReceipts = (from: null, to: null, supplierId: null, status: null, search: null);

/// One row of the receipt document list.
class ReceiptListRow {
  const ReceiptListRow({required this.receipt, required this.lineCount, this.orderNumber, this.orderCode});
  final GoodsReceipt receipt;
  final int lineCount;

  /// Purchase order number when the receipt was made against an order.
  final int? orderNumber;

  /// Register code of that order (null when sync is off).
  final String? orderCode;

  /// Display number of the order («7» / «A-7»), null without an order.
  String? get orderNo => orderNumber == null ? null : docNo(orderNumber!, orderCode);
}

const receiptsLimit = 500;

/// Receipt documents, newest first (max [receiptsLimit]).
final goodsReceiptsProvider = StreamProvider.family<List<ReceiptListRow>, ReceiptsFilter>((ref, f) {
  return watchGoodsReceipts(ref.watch(databaseProvider), f);
});

/// Query behind [goodsReceiptsProvider] (also usable without Riverpod).
Stream<List<ReceiptListRow>> watchGoodsReceipts(AppDatabase db, ReceiptsFilter f) {
  // the antipode of a reversal is not a receipt of the list (DB §1.8 п. 3):
  // the receipt it reverses shows «Сторно», as in 1.x
  final where = <String>['r.deleted_at IS NULL', 'r.reversal_of IS NULL'];
  final vars = <Variable>[];
  if (f.from != null) {
    where.add('r.created_at >= ?');
    vars.add(Variable.withDateTime(f.from!));
  }
  if (f.to != null) {
    where.add('r.created_at < ?');
    vars.add(Variable.withDateTime(f.to!));
  }
  if (f.supplierId != null) {
    where.add('r.supplier_id = ?');
    vars.add(Variable.withString(f.supplierId!));
  }
  if (f.status != null) {
    where.add('r.status = ?');
    vars.add(Variable.withString(f.status!));
  }
  final q = f.search?.replaceAll('№', '').trim() ?? '';
  if (q.isNotEmpty) {
    final no = docNoWhere('r', q);
    where.add('(${no == null ? '' : '${no.sql} OR '}r.supplier_invoice LIKE ?)');
    vars
      ..addAll(no?.vars ?? const [])
      ..add(Variable.withString('%$q%'));
  }
  return db
      .customSelect(
        'SELECT r.*, '
        '(SELECT COUNT(*) FROM goods_receipt_items i WHERE i.receipt_id = r.id AND i.deleted_at IS NULL) AS line_count, '
        'o.number AS order_number, o.device_code AS order_code '
        'FROM goods_receipts r LEFT JOIN purchase_orders o ON o.id = r.order_id '
        'WHERE ${where.join(' AND ')} '
        'ORDER BY r.number DESC LIMIT $receiptsLimit',
        variables: vars,
        readsFrom: {db.goodsReceipts, db.goodsReceiptItems, db.purchaseOrders},
      )
      .watch()
      .map(
        (rows) => [
          for (final r in rows)
            ReceiptListRow(
              receipt: db.goodsReceipts.map(r.data),
              lineCount: r.read<int>('line_count'),
              orderNumber: r.readNullable<int>('order_number'),
              orderCode: r.readNullable<String>('order_code'),
            ),
        ],
      );
}

/// One receipt document (live; null when missing).
final goodsReceiptProvider = StreamProvider.family<GoodsReceipt?, String>((ref, id) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.goodsReceipts)..where((r) => r.id.equals(id))).watchSingleOrNull();
});

/// Lines of a receipt document in entry order.
final goodsReceiptItemsProvider = StreamProvider.family<List<GoodsReceiptItem>, String>((ref, receiptId) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.goodsReceiptItems)
        ..where((i) => i.receiptId.equals(receiptId) & i.deletedAt.isNull())
        ..orderBy([(i) => OrderingTerm.asc(i.createdAt), (i) => OrderingTerm.asc(i.rowId)]))
      .watch();
});

/// Receipt display number by id («15» / «A-15») — movements and supplier
/// ledger rows of a receipt show «Приход №N». The antipode of a reversed
/// receipt (DB §1.8 п. 3, E5 G5) shows the number of the receipt it
/// reverses, as the in-place reversal of 1.x did.
final goodsReceiptNumbersProvider = StreamProvider<Map<String, String>>((ref) {
  final db = ref.watch(databaseProvider);
  return db.select(db.goodsReceipts).watch().map((l) {
    final byId = {for (final r in l) r.id: r};
    return {
      for (final r in l)
        r.id: switch (byId[r.reversalOf]) {
          final GoodsReceipt o => docNo(o.number, o.deviceCode),
          null => docNo(r.number, r.deviceCode),
        },
    };
  });
});

/// Every supplier name by id, including deleted suppliers (documents keep
/// referencing them).
final invSupplierNamesProvider = StreamProvider<Map<String, String>>((ref) {
  final db = ref.watch(databaseProvider);
  return db.select(db.suppliers).watch().map((l) => {for (final s in l) s.id: s.name});
});

/// Purchase order number and register code by id (null when missing).
final invOrderNumberProvider = StreamProvider.family<ParsedDocNo?, String>((ref, id) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.purchaseOrders)..where((o) => o.id.equals(id)))
      .watchSingleOrNull()
      .map((o) => o == null ? null : (number: o.number, code: o.deviceCode));
});

/// One line of a receipt document joined with its product (may be deleted).
class ReceiptDocLine {
  const ReceiptDocLine(this.item, this.product);
  final GoodsReceiptItem item;
  final Product? product;

  String get name => product?.name ?? L.current.invDeletedProduct;
  String get unit => product?.unit ?? 'pcs';
  int get total => lineValue(item.qty, item.unitCost);

  /// Retail price changed by this receipt.
  bool get priceChanged => item.newPrice != null && item.newPrice != item.oldPrice;
}

List<ReceiptDocLine> receiptDocLines(List<GoodsReceiptItem> items, Map<String, Product> products) => [
  for (final i in items) ReceiptDocLine(i, products[i.productId]),
];

/// «Приход №N» reference text for a stock movement, or null.
/// [receiptNumbers]: receipt id → display number (or a bare int).
String? movementReference(StockMovement m, Map<String, Object> receiptNumbers) {
  if (m.docType != 'goods_receipts' || m.docId == null) return null;
  final n = receiptNumbers[m.docId];
  return n == null ? null : L.current.invReceiptRef('$n');
}

// ------------------------------------------------------------------ stock overview

enum StockFilter {
  all,
  low,
  out,
  negative;

  String labelIn(AppLocalizations l) => switch (this) {
    StockFilter.all => l.commonAll,
    StockFilter.low => l.invFilterLow,
    StockFilter.out => l.invFilterOut,
    StockFilter.negative => l.invFilterNegative,
  };

  String get label => labelIn(L.current);
}

bool isLow(Product p) => p.minStock > 0 && p.stockQty > 0 && p.stockQty <= p.minStock;
bool isOut(Product p) => p.stockQty == 0;
bool isNegative(Product p) => p.stockQty < 0;

bool matchesStockFilter(Product p, StockFilter f) => switch (f) {
  StockFilter.all => true,
  StockFilter.low => isLow(p),
  StockFilter.out => isOut(p),
  StockFilter.negative => isNegative(p),
};

bool matchesQuery(Product p, String q) {
  final s = q.trim().toLowerCase();
  if (s.isEmpty) return true;
  return p.name.toLowerCase().contains(s) ||
      (p.sku?.toLowerCase().contains(s) ?? false) ||
      (p.barcode?.contains(s) ?? false);
}

/// Stock valuation of a set of products. Negative stock is not valued.
class StockValuation {
  const StockValuation({
    required this.positions,
    required this.costValue,
    required this.retailValue,
    required this.lowCount,
    required this.outCount,
    required this.negativeCount,
  });
  final int positions;
  final int costValue;
  final int retailValue;
  final int lowCount;
  final int outCount;
  final int negativeCount;

  int get potentialMargin => retailValue - costValue;

  static StockValuation of(Iterable<Product> products) {
    var positions = 0, cost = 0, retail = 0, low = 0, out = 0, neg = 0;
    for (final p in products) {
      if (!p.trackStock) continue;
      positions++;
      if (p.stockQty > 0) {
        cost += (p.costPrice * p.stockQty).round();
        retail += (p.price * p.stockQty).round();
      }
      if (isLow(p)) low++;
      if (isOut(p)) out++;
      if (isNegative(p)) neg++;
    }
    return StockValuation(
      positions: positions,
      costValue: cost,
      retailValue: retail,
      lowCount: low,
      outCount: out,
      negativeCount: neg,
    );
  }
}

int lineValue(double qty, int unitCost) => (qty * unitCost).round();

/// Validates a quantity for the product's unit. Returns an error or null.
String? validateQty(double? q, String unit, {bool allowZero = false}) {
  final l = L.current;
  if (q == null) return l.invQtyRequired;
  if (q < 0) return l.invQtyNegative;
  if (!allowZero && q == 0) return l.invQtyPositive;
  if (!Qty.isFractional(unit) && q != q.roundToDouble()) {
    return l.invQtyIntegerOnly(Qty.unitLabel(unit, l));
  }
  if (q > 1e7) return l.invQtyTooLarge;
  return null;
}

// ------------------------------------------------------------------ receipt document

class ReceiptLine {
  ReceiptLine({required this.product, required this.qty, required this.unitCost, this.newPrice});
  final Product product;
  double qty;
  int unitCost;

  /// New retail price; null = keep current.
  int? newPrice;

  int get total => lineValue(qty, unitCost);

  ReceiptLineInput toInput() =>
      ReceiptLineInput(productId: product.id, qty: Qty.round(qty), unitCost: unitCost, newPrice: newPrice);
}

// ------------------------------------------------------------------ count

enum CountScope { all, category, selected }

/// One stocktake line joined with its product and live stock.
class CountLine {
  CountLine(this.item, this.product, {this.movedSinceCount = 0});
  final InventoryCountItem item;
  final Product? product;

  /// Stock moved after the line was counted (its `updated_at`): sales,
  /// receipts… made after counting, which the count keeps (INV §8.5).
  final double movedSinceCount;

  String get name => product?.name ?? L.current.invDeletedProduct;
  String get unit => product?.unit ?? 'pcs';
  double get currentQty => product?.stockQty ?? item.expectedQty;
  int get unitCost => item.unitCost;

  /// Stock moved (sales etc.) since the count was created.
  bool get stockChanged => Qty.round(currentQty - item.expectedQty) != 0;

  /// Book quantity at the moment the line was counted.
  double get bookQty => Qty.round(currentQty - movedSinceCount);

  /// Difference against the book at the moment of counting: this is what
  /// completion posts (CANON §22 #7).
  double? get diff => item.countedQty == null ? null : Qty.round(item.countedQty! - bookQty);
  int get diffValue => diff == null ? 0 : lineValue(diff!, unitCost);
}

class CountSummary {
  const CountSummary({
    required this.lines,
    required this.counted,
    required this.uncounted,
    required this.surplusLines,
    required this.shortageLines,
    required this.surplusValue,
    required this.shortageValue,
    required this.changedSinceStart,
  });
  final int lines;
  final int counted;
  final int uncounted;
  final int surplusLines;
  final int shortageLines;
  final int surplusValue; // positive
  final int shortageValue; // positive
  final int changedSinceStart;

  int get netValue => surplusValue - shortageValue;

  static CountSummary of(List<CountLine> lines) {
    var counted = 0, sL = 0, shL = 0, sV = 0, shV = 0, changed = 0;
    for (final l in lines) {
      if (l.stockChanged) changed++;
      final d = l.diff;
      if (d == null) continue;
      counted++;
      if (d > 0) {
        sL++;
        sV += l.diffValue;
      } else if (d < 0) {
        shL++;
        shV += -l.diffValue;
      }
    }
    return CountSummary(
      lines: lines.length,
      counted: counted,
      uncounted: lines.length - counted,
      surplusLines: sL,
      shortageLines: shL,
      surplusValue: sV,
      shortageValue: shV,
      changedSinceStart: changed,
    );
  }
}

// ------------------------------------------------------------------ repository

class InventoryRepo {
  InventoryRepo(this.db, this.stock, [ReceiptService? receipts]) : receipts = receipts ?? ReceiptService(db, stock);
  final AppDatabase db;
  final StockService stock;
  final ReceiptService receipts;

  /// Posts a goods receipt document (no purchase order) through
  /// [ReceiptService.post]: numbered document, stock via StockService,
  /// supplier debt via the supplier ledger. All-or-nothing.
  /// Returns the document id (= `refId` of the movements); use
  /// [postReceiptDoc] when the number is needed («Приход №N проведён»).
  Future<String> postReceipt({
    required List<ReceiptLine> lines,
    String? supplierId,
    String? userId,
    String? note,
    String? supplierInvoice,
    bool canEditPrices = true,
    CommandContext? ctx,
  }) async => (await postReceiptDoc(
    lines: lines,
    supplierId: supplierId,
    userId: userId,
    note: note,
    supplierInvoice: supplierInvoice,
    canEditPrices: canEditPrices,
    ctx: ctx,
  )).id;

  /// Same as [postReceipt] but returns id, number and total of the document.
  /// [ctx] may carry the command id of the form (a repeat returns the posted
  /// receipt).
  Future<PostedReceipt> postReceiptDoc({
    required List<ReceiptLine> lines,
    String? supplierId,
    String? userId,
    String? note,
    String? supplierInvoice,
    bool canEditPrices = true,
    CommandContext? ctx,
  }) async {
    if (lines.isEmpty) throw BusinessException(L.current.invAddAtLeastOneLine);
    for (final l in lines) {
      final err = validateQty(l.qty, l.product.unit);
      if (err != null) throw BusinessException('${l.product.name}: $err');
      if (l.unitCost < 0) throw BusinessException(L.current.invCostNegative(l.product.name));
      if (l.newPrice != null && l.newPrice! <= 0) {
        throw BusinessException(L.current.invRetailMustBePositive(l.product.name));
      }
    }
    return receipts.post(
      lines: [for (final l in lines) l.toInput()],
      supplierId: supplierId,
      supplierInvoice: supplierInvoice,
      note: note,
      userId: userId,
      canEditPrices: canEditPrices,
      ctx: ctx,
    );
  }

  /// Reverses («сторно») a posted receipt document (reason required).
  Future<void> reverseReceipt(String receiptId, {required String reason, String? userId}) =>
      receipts.reverse(receiptId, reason: reason, userId: userId);

  /// Creates a stocktake draft with an expected-qty snapshot (DB §3.4.11:
  /// set H of the main branch and its sales floor, `started_at`, the scope;
  /// lines `naturalId('count_item', count, variant, '*')`).
  Future<String> createCount({
    required CountScope scope,
    String? categoryId,
    List<String> productIds = const [],
    String? userId,
    String? note,
  }) async {
    final where = ['p.deleted_at IS NULL AND p.track_stock = 1'];
    final args = <Object?>[];
    switch (scope) {
      case CountScope.all:
        where.add('p.is_active = 1');
      case CountScope.category:
        if (categoryId == null) throw BusinessException(L.current.invSelectCategory);
        where.add('p.category_id = ? AND p.is_active = 1');
        args.add(categoryId);
      case CountScope.selected:
        if (productIds.isEmpty) throw BusinessException(L.current.invSelectProducts);
        where.add('p.id IN (${List.filled(productIds.toSet().length, '?').join(', ')})');
        args.addAll(productIds.toSet());
    }
    final products = await CatalogReads(db).list(where: where.join(' AND '), args: args, orderBy: 'p.name');
    if (products.isEmpty) throw BusinessException(L.current.invNoProductsToCount);
    final id = newId();
    await db.transaction(() async {
      final number = await db.nextNumber('inventory');
      final deviceCode = await db.deviceCode();
      final doc = await docContextOf(DriftLegacySql(db));
      final now = _wholeSeconds(DateTime.now());
      await db
          .into(db.inventoryCounts)
          .insert(
            InventoryCountsCompanion.insert(
              id: id,
              number: number,
              deviceCode: Value(deviceCode),
              userId: Value(userId),
              note: Value(note == null || note.trim().isEmpty ? null : note.trim()),
              branchId: Value(doc.branchId),
              warehouseId: Value(doc.warehouseId),
              docDate: Value(now),
              businessDate: Value(doc.businessDate(now)),
              scope: Value(switch (scope) {
                CountScope.all => 'full',
                CountScope.category => 'category',
                CountScope.selected => 'selected',
              }),
              scopeJson: Value(scope == CountScope.category ? '["$categoryId"]' : null),
              startedAt: Value(now),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      await db.batch((b) {
        b.insertAll(db.inventoryCountItems, [
          for (final (i, p) in products.indexed)
            InventoryCountItemsCompanion.insert(
              id: countItemId(id, p.id),
              countId: id,
              productId: p.id,
              expectedQty: p.stockQty,
              unitCost: Value(p.costPrice),
              lineNo: Value(i + 1),
              variantId: Value(p.id),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
        ]);
      });
      await db.markDirty('inventory_counts', id);
      await db.audit(
        AuditCodes.inventoryCreate,
        userId: userId,
        entity: 'inventory_count',
        entityId: id,
        details: '№$number; ${products.length} поз.', // l10n-ignore: audit text stored in the DB
      );
    });
    return id;
  }

  Future<InventoryCount> _draft(String countId) async {
    final c = await (db.select(db.inventoryCounts)..where((t) => t.id.equals(countId))).getSingle();
    if (c.status != 'draft') throw BusinessException(L.current.invCountClosed);
    return c;
  }

  /// Persists counted quantities (itemId -> qty, null clears).
  /// [countedAt] (itemId -> moment) is when the value was entered, e.g. the
  /// keystroke before the count screen's delayed save: it becomes the line's
  /// `counted_at` / `updated_at`, the counting moment of INV §8.5 (§22 #7),
  /// so a sale made while the save was pending counts as after the count.
  /// Missing or in the future → now.
  ///
  /// v8 (DB §3.4.11, E5 G5): a value is an entry of the counting journal
  /// `inventory_count_entries` (the signed increment to the new value, the
  /// book stock at the entry); `counted_qty` is the cache Σ entries since the
  /// line's last `recount_started_at`. Clearing a value starts that window
  /// again (the line is not counted, as in 1.x) without an entry.
  Future<void> saveCounted(String countId, Map<String, double?> values,
      {Map<String, DateTime> countedAt = const {}}) async {
    if (values.isEmpty) return;
    await db.transaction(() async {
      final count = await _draft(countId);
      final now = _wholeSeconds(DateTime.now());
      DateTime at(String itemId) {
        final t = countedAt[itemId];
        return t == null || t.isAfter(now) ? now : _wholeSeconds(t);
      }

      final current = {
        for (final i in await (db.select(db.inventoryCountItems)
              ..where((i) => i.countId.equals(countId) & i.id.isIn(values.keys)))
            .get())
          i.id: i,
      };
      final code = await db.deviceCode();
      var changed = false;
      for (final e in values.entries) {
        final v = e.value;
        if (v != null && v < 0) throw BusinessException(L.current.invQtyNegative);
        final item = current[e.key];
        if (item == null) continue;
        final next = v == null ? null : Qty.round(v);
        // `counted_at` is the moment the line was counted (INV §8.5): an
        // unchanged value keeps it.
        if (next == item.countedQty) continue;
        var t = at(e.key);
        if (next == null) {
          // the entries until the clear (whole seconds) are void: the window
          // starts after the last of them
          final last = await db
              .customSelect('SELECT MAX(created_at) AS m FROM inventory_count_entries WHERE item_id = ?',
                  variables: [Variable.withString(e.key)])
              .getSingle();
          final m = last.readNullable<DateTime>('m');
          if (m != null && m.isAfter(t)) t = m;
          await (db.update(db.inventoryCountItems)..where((i) => i.id.equals(e.key) & i.countId.equals(countId))).write(
            InventoryCountItemsCompanion(
                countedQty: const Value(null), countedAt: const Value(null), recountStartedAt: Value(t), updatedAt: Value(t)),
          );
        } else {
          // an entry belongs to the window after the last recount
          final start = item.recountStartedAt;
          if (start != null && !t.isAfter(start)) t = start.add(const Duration(seconds: 1));
          final entryId = newId();
          await db.into(db.inventoryCountEntries).insert(InventoryCountEntriesCompanion.insert(
                id: entryId,
                countId: countId,
                itemId: e.key,
                qty: Qty.round(next - (item.countedQty ?? 0)),
                deviceCode: Value(code),
                userId: Value(count.userId),
                bookQtyAtEntry: await _bookQty(item.productId),
                createdAt: Value(t),
                updatedAt: Value(t),
              ));
          await db.markDirty('inventory_count_entries', entryId);
          await (db.update(db.inventoryCountItems)..where((i) => i.id.equals(e.key) & i.countId.equals(countId))).write(
            InventoryCountItemsCompanion(countedQty: Value(next), countedAt: Value(t), updatedAt: Value(t)),
          );
        }
        changed = true;
      }
      if (!changed) return;
      await (db.update(
        db.inventoryCounts,
      )..where((c) => c.id.equals(countId))).write(InventoryCountsCompanion(updatedAt: Value(now)));
      await db.markDirty('inventory_counts', countId);
    });
  }

  /// The book stock of [productId] now (Σ of its balances).
  Future<double> _bookQty(String productId) async {
    final r = await db
        .customSelect('SELECT TOTAL(qty_on_hand) AS q FROM stock_balances WHERE variant_id = ?',
            variables: [Variable.withString(productId)])
        .getSingle();
    return Qty.round(r.read<double>('q'));
  }

  /// Adds a product to an open count (e.g. found while scanning): the line
  /// `naturalId('count_item', count, variant, '*')` (DB §3.4.11: found on
  /// two devices = one line) and, with [counted], its first entry.
  Future<String> addCountItem(String countId, Product p, {double? counted}) async {
    return db.transaction(() async {
      await _draft(countId);
      final existing = await (db.select(
        db.inventoryCountItems,
      )..where((i) => i.countId.equals(countId) & i.productId.equals(p.id))).getSingleOrNull();
      if (existing != null) return existing.id;
      final id = countItemId(countId, p.id);
      final fresh = (await CatalogReads(db).byId(p.id))!;
      final next = await db
          .customSelect('SELECT IFNULL(MAX(line_no), 0) + 1 AS n FROM inventory_count_items WHERE count_id = ?',
              variables: [Variable.withString(countId)])
          .getSingle();
      final now = _wholeSeconds(DateTime.now());
      await db
          .into(db.inventoryCountItems)
          .insert(
            InventoryCountItemsCompanion.insert(
              id: id,
              countId: countId,
              productId: p.id,
              expectedQty: fresh.stockQty,
              unitCost: Value(fresh.costPrice),
              lineNo: Value(next.read<int>('n')),
              variantId: Value(p.id),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      await db.markDirty('inventory_count_items', id);
      await db.markDirty('inventory_counts', countId);
      if (counted != null) await saveCounted(countId, {id: counted});
      return id;
    });
  }

  Future<void> cancelCount(String countId, {String? userId}) async {
    await db.transaction(() async {
      final c = await _draft(countId);
      await (db.update(db.inventoryCounts)..where((t) => t.id.equals(countId))).write(
        InventoryCountsCompanion(status: const Value('cancelled'), updatedAt: Value(DateTime.now())),
      );
      await db.markDirty('inventory_counts', countId);
      await db.audit(
        AuditCodes.inventoryCancel,
        userId: userId,
        entity: 'inventory_count',
        entityId: countId,
        details: '№${docNo(c.number, c.deviceCode)}',
      );
    });
  }

  /// Saves pending values and posts the count through StockService, in one
  /// posting scope (the count's events go out after this commits).
  Future<void> completeCount(String countId, {String? userId, Map<String, double?> pending = const {}}) async {
    await PostingEngine(db).scope(() async {
      await saveCounted(countId, pending);
      final counted = await (db.select(
        db.inventoryCountItems,
      )..where((i) => i.countId.equals(countId) & i.countedQty.isNotNull())).get();
      if (counted.isEmpty) throw BusinessException(L.current.invNoCountedQty);
      await stock.completeCount(countId, userId: userId);
    });
  }

  /// Loads count lines joined with current product state and the stock
  /// moved since each line was counted.
  Future<List<CountLine>> loadLines(String countId) async {
    final items = await (db.select(db.inventoryCountItems)..where((i) => i.countId.equals(countId))).get();
    final ids = items.map((i) => i.productId).toSet().toList();
    final products = await CatalogReads(db).byIds(ids);
    final map = {for (final p in products) p.id: p};
    final moved = {for (final r in await countMovedSince(db, countId).get()) r.id: r.moved};
    return [for (final i in items) CountLine(i, map[i.productId], movedSinceCount: moved[i.id] ?? 0)]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }
}


DateTime _wholeSeconds(DateTime t) => DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch ~/ 1000 * 1000);
