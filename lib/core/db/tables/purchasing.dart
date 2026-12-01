// Purchasing and suppliers (DATABASE_SCHEMA part 1 §3.5, App. Б.1; M07).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
// E5 G5: `goods_receipts`, `goods_receipt_items` and `supplier_ledger` in
// their final v8 shape (one rebuild each in M6); `suppliers`,
// `purchase_orders`, `purchase_order_items` and `supplier_payments` get their
// v8 columns by ADD COLUMN (DB §1.12 п. 2b: a column with REFERENCES and a
// column a v7 row cannot get a constant default for are nullable here; the
// services always write them and the migration fills them, M6); the new
// tables `goods_receipt_costs`, `supplier_returns` (+ items) and
// `supplier_adjustments` are created empty (their writers come with Э7+).
// `goods_receipts.offset_gl_account_id` and
// `goods_receipt_costs.finance_account_id` reference tables of E5 G6: they
// are added there by ADD COLUMN (SQLite refuses a row whose FK names a table
// that does not exist yet).
import 'package:drift/drift.dart';

import 'access.dart';
import 'catalog.dart';
import 'common.dart';
import 'stock.dart';
import 'tenancy.dart';

/// Suppliers (DB §3.5.1).
class Suppliers extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 160)();
  TextColumn get phone => text().nullable()();
  TextColumn get contactPerson => text().nullable()();
  TextColumn get taxId => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get note => text().nullable()();
  /// Positive = store owes the supplier (cache: Σ `supplier_ledger.amount`).
  IntColumn get balance => integer().withDefault(const Constant(0))();

  /// `norm(name)` (dp_norm): the duplicate warning, not unique.
  TextColumn get nameKey => text().withDefault(const Constant(''))();
  TextColumn get legalName => text().nullable()();
  TextColumn get email => text().nullable()();
  BoolColumn get vatPayer => boolean().withDefault(const Constant(false))();
  TextColumn get bankName => text().nullable()();
  TextColumn get bankMfo => text().nullable()();
  TextColumn get bankAccount => text().nullable()();

  /// Currency of the settlements (NN by the service; the migration: base).
  TextColumn get currencyCode => text().nullable()();
  IntColumn get paymentTermsDays => integer().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  /// Cache: Σ `supplier_ledger.amount_base`.
  IntColumn get balanceBase => integer().withDefault(const Constant(0))();
}

/// The supplier's assortment (DB §3.5.2; M07): replaces the single
/// `products.supplier_id` of v7 (the default row, `is_default = 1`).
class ProductSuppliers extends Table with SyncColumns {
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get variantId => text().nullable().references(ProductVariants, #id)();
  TextColumn get supplierId => text().references(Suppliers, #id)();
  TextColumn get supplierSku => text().nullable()();
  TextColumn get supplierItemName => text().nullable()();
  TextColumn get purchaseUnitId => text().nullable().references(Units, #id)();
  RealColumn get packFactor => real().withDefault(const Constant(1))();
  RealColumn get minOrderQty => real().nullable()();
  IntColumn get leadTimeDays => integer().nullable()();

  /// stat: price of the last receipt in [currencyCode].
  IntColumn get lastPrice => integer().nullable()();
  TextColumn get currencyCode => text().nullable()();
  DateTimeColumn get lastPriceAt => dateTime().nullable()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

/// Purchase orders (DB §3.5.3). status: draft | pending_approval | rejected |
/// ordered | received | closed | cancelled
class PurchaseOrders extends Table with SyncColumns {
  IntColumn get number => integer()();
  /// Register code (`A`, `B`…) when sync is on, else null (D-025). Display: `docNo`.
  TextColumn get deviceCode => text().nullable()();
  TextColumn get supplierId => text().references(Suppliers, #id)();
  TextColumn get status => text().withDefault(const Constant('draft'))();
  IntColumn get total => integer().withDefault(const Constant(0))();
  IntColumn get paid => integer().withDefault(const Constant(0))();
  DateTimeColumn get expectedAt => dateTime().nullable()();
  DateTimeColumn get receivedAt => dateTime().nullable()();
  TextColumn get userId => text().nullable()();
  TextColumn get note => text().nullable()();
  /// Revision of the line set written by the last draft save (v6, D-025).
  /// Lines whose `linesRev` differs belong to a concurrent save that lost
  /// (sync removes them), see `PurchasingRepo.saveDraftOrder`.
  TextColumn get linesRev => text().nullable()();

  // v8 (set H; NN by the service, nullable for ADD COLUMN)
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get warehouseId => text().nullable().references(Warehouses, #id)();
  DateTimeColumn get docDate => dateTime().nullable()();
  TextColumn get businessDate => text().nullable()();

  /// The moment «Заказан» (NULL on v7 rows: v7 does not store it).
  DateTimeColumn get postedAt => dateTime().nullable()();
  TextColumn get postedBy => text().nullable().references(Users, #id)();
  TextColumn get approvalRequestId => text().nullable().references(ApprovalRequests, #id)();
  TextColumn get currencyCode => text().nullable()();
  IntColumn get rateE9 => integer().withDefault(const Constant(1000000000))();
  IntColumn get vatTotal => integer().withDefault(const Constant(0))();
  IntColumn get totalBase => integer().withDefault(const Constant(0))();
  IntColumn get paymentTermsDays => integer().nullable()();

  /// manual | auto_reorder | customer_order
  TextColumn get source => text().withDefault(const Constant('manual'))();
  DateTimeColumn get sentAt => dateTime().nullable()();
  TextColumn get closedReason => text().nullable()();
}

/// Lines of a purchase order (DB §3.5.4).
class PurchaseOrderItems extends Table with SyncColumns {
  TextColumn get orderId => text().references(PurchaseOrders, #id)();
  TextColumn get productId => text().references(Products, #id)();
  RealColumn get qty => real()();
  RealColumn get receivedQty => real().withDefault(const Constant(0))();
  IntColumn get unitCost => integer()();
  /// `purchase_orders.lines_rev` of the save that wrote this line (v6).
  TextColumn get linesRev => text().nullable()();

  // v8
  IntColumn get lineNo => integer().withDefault(const Constant(0))();
  TextColumn get variantId => text().nullable().references(ProductVariants, #id)();
  TextColumn get unitId => text().nullable().references(Units, #id)();
  RealColumn get unitFactor => real().withDefault(const Constant(1))();
  RealColumn get vatPercent => real().withDefault(const Constant(0))();
  IntColumn get total => integer().withDefault(const Constant(0))();
  TextColumn get note => text().nullable()();
}

/// Supplier payments (DB §3.5.9; decrease the balance). status: posted |
/// cancelled (in place, sticky).
class SupplierPayments extends Table with SyncColumns {
  TextColumn get supplierId => text().references(Suppliers, #id)();
  TextColumn get orderId => text().nullable()();
  IntColumn get amount => integer()();
  TextColumn get method => text().withDefault(const Constant('cash'))();
  TextColumn get shiftId => text().nullable()();
  TextColumn get userId => text().nullable()();
  TextColumn get note => text().nullable()();
  /// Set when the payment was cancelled (a `payment_cancel` ledger entry
  /// restores the balance). Cancelled payments are ignored by cash reports.
  DateTimeColumn get cancelledAt => dateTime().nullable()();
  TextColumn get cancelReason => text().nullable()();

  // v8 (set H)
  /// NULL only on the rows of v7 (DB §1.7 ¹).
  IntColumn get number => integer().nullable()();
  TextColumn get deviceCode => text().nullable()();
  TextColumn get registerId => text().nullable().references(Registers, #id)();

  /// NULL: a payment of the organization (partition `org`).
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  DateTimeColumn get docDate => dateTime().nullable()();
  TextColumn get businessDate => text().nullable()();
  TextColumn get postedBy => text().nullable().references(Users, #id)();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  TextColumn get cancelledBy => text().nullable()();

  /// `finance_accounts` (part 2; soft reference).
  TextColumn get accountId => text().nullable()();
  TextColumn get currencyCode => text().nullable()();
  IntColumn get rateE9 => integer().withDefault(const Constant(1000000000))();
  IntColumn get amountBase => integer().withDefault(const Constant(0))();
}

/// Numbered goods receipt document («Приход №N»; DB §3.5.5). status: draft |
/// posted | reversed | cancelled. A reversal of a v8 receipt is its antipode
/// (`reversal_of`, DB §1.8 п. 3); the reversals of v3–v7 stay in place.
class GoodsReceipts extends Table with SyncColumns, DocHeaderColumns {
  /// NULL: a receipt without a supplier (opening stock).
  TextColumn get supplierId => text().nullable().references(Suppliers, #id)();

  /// purchase | opening | other_inflow
  TextColumn get receiptKind => text().withDefault(const Constant('purchase'))();
  TextColumn get orderId => text().nullable().references(PurchaseOrders, #id)();
  TextColumn get supplierInvoice => text().nullable()(); // № накладной поставщика
  IntColumn get total => integer().withDefault(const Constant(0))();
  TextColumn get userId => text().nullable()();
  DateTimeColumn get reversedAt => dateTime().nullable()();
  TextColumn get reversedBy => text().nullable()();
  TextColumn get reverseReason => text().nullable()();
  TextColumn get warehouseId => text().references(Warehouses, #id)();
  IntColumn get vatTotal => integer().withDefault(const Constant(0))();

  /// recoverable | included_in_cost
  TextColumn get inputVatMode => text().withDefault(const Constant('included_in_cost'))();
  IntColumn get totalBase => integer().withDefault(const Constant(0))();
  TextColumn get supplierInvoiceDate => text().nullable()();
  TextColumn get dueDate => text().nullable()();
  TextColumn get esfId => text().nullable()();
  TextColumn get esfNumber => text().nullable()();
  TextColumn get esfDate => text().nullable()();
}

/// Lines of a goods receipt (DB §3.5.6).
class GoodsReceiptItems extends Table with SyncColumns {
  TextColumn get receiptId => text().references(GoodsReceipts, #id)();
  TextColumn get productId => text().references(Products, #id)();
  /// The order line (a soft reference, as in v7, not the FK of DB §3.5.6:
  /// a draft edit on one register and a receipt of the line on another
  /// offline would park the receipt line for ever, OQ-E5-88).
  TextColumn get orderItemId => text().nullable()();
  RealColumn get qty => real()();
  IntColumn get unitCost => integer()();
  IntColumn get oldPrice => integer().nullable()(); // retail price before, if changed
  IntColumn get newPrice => integer().nullable()(); // retail price set by this receipt
  IntColumn get lineNo => integer()();
  TextColumn get linesRev => text().nullable()();
  TextColumn get variantId => text().references(ProductVariants, #id)();
  TextColumn get unitId => text().nullable().references(Units, #id)();
  RealColumn get unitFactor => real().withDefault(const Constant(1))();

  /// Supplier price per base unit with VAT, in the document currency.
  IntColumn get unitCostDoc => integer()();
  RealColumn get vatPercent => real().withDefault(const Constant(0))();
  IntColumn get vatAmount => integer().withDefault(const Constant(0))();

  /// round(qty × unit_cost_doc) with VAT.
  IntColumn get total => integer()();
  TextColumn get batchNo => text().nullable()();
  TextColumn get expiryDate => text().nullable()();
  TextColumn get manufacturedDate => text().nullable()();
  IntColumn get totalBase => integer().withDefault(const Constant(0))();
  IntColumn get vatBase => integer().withDefault(const Constant(0))();
  IntColumn get landedCostBase => integer().withDefault(const Constant(0))();
  TextColumn get batchId => text().nullable().references(Batches, #id)();
  TextColumn get priceListId => text().nullable().references(PriceLists, #id)();
}

/// Extra costs of a receipt (App. Б.1, INVENTORY §2.7; empty in E5).
class GoodsReceiptCosts extends Table with SyncColumns {
  TextColumn get receiptId => text().references(GoodsReceipts, #id)();
  IntColumn get lineNo => integer()();
  TextColumn get linesRev => text().nullable()();

  /// freight | customs | broker | insurance | other
  TextColumn get kind => text()();
  TextColumn get supplierId => text().nullable().references(Suppliers, #id)();
  TextColumn get currencyCode => text()();
  IntColumn get rateE9 => integer().withDefault(const Constant(1000000000))();
  IntColumn get amount => integer()();
  RealColumn get vatPercent => real().withDefault(const Constant(0))();
  IntColumn get vatAmount => integer().withDefault(const Constant(0))();
  IntColumn get amountBase => integer()();
  IntColumn get vatBase => integer().withDefault(const Constant(0))();

  /// recoverable | included_in_cost
  TextColumn get inputVatMode => text().withDefault(const Constant('included_in_cost'))();
  IntColumn get allocBase => integer()();

  /// value | qty | weight
  TextColumn get allocation => text().withDefault(const Constant('value'))();

  /// same_supplier | other_supplier | paid_now | carried_over
  TextColumn get settlement => text().withDefault(const Constant('other_supplier'))();
  @ReferenceName('carriedCosts')
  TextColumn get carriedFromReceiptId => text().nullable().references(GoodsReceipts, #id)();
  TextColumn get supplierInvoice => text().nullable()();
  TextColumn get note => text().nullable()();
}

/// Returns to the supplier (DB §3.5.7; empty in E5). status: draft | posted |
/// reversed | cancelled
class SupplierReturns extends Table with SyncColumns, DocHeaderColumns {
  TextColumn get supplierId => text().references(Suppliers, #id)();
  TextColumn get warehouseId => text().references(Warehouses, #id)();

  /// Soft reference (the receipt may belong to another branch).
  TextColumn get goodsReceiptId => text().nullable()();

  /// defect | expired | wrong_item | surplus | price_dispute | recall | other
  TextColumn get reasonCode => text().withDefault(const Constant('defect'))();
  TextColumn get supplierDocNo => text().nullable()();
  IntColumn get total => integer().withDefault(const Constant(0))();
  IntColumn get totalBase => integer().withDefault(const Constant(0))();
}

/// Lines of a return to the supplier (DB §3.5.7).
class SupplierReturnItems extends Table with SyncColumns {
  TextColumn get supplierReturnId => text().references(SupplierReturns, #id)();
  IntColumn get lineNo => integer()();
  TextColumn get linesRev => text().nullable()();
  TextColumn get variantId => text().references(ProductVariants, #id)();
  TextColumn get productId => text().references(Products, #id)();

  /// Soft reference to `goods_receipt_items`.
  TextColumn get receiptItemId => text().nullable()();
  TextColumn get batchId => text().nullable().references(Batches, #id)();
  TextColumn get unitId => text().nullable().references(Units, #id)();
  RealColumn get unitFactor => real().withDefault(const Constant(1))();
  RealColumn get qty => real()();
  IntColumn get unitCost => integer().withDefault(const Constant(0))();
  IntColumn get priceDoc => integer()();
  RealColumn get vatPercent => real().withDefault(const Constant(0))();
  IntColumn get vatAmount => integer().withDefault(const Constant(0))();
  IntColumn get total => integer()();
  TextColumn get note => text().nullable()();
}

/// Immutable ledger of every supplier balance change (DB §3.5.8; set E).
/// kind: opening | receipt | receipt_reversal | payment | payment_cancel |
/// adjustment | supplier_return | supplier_return_reversal |
/// adjustment_reversal | fx_revaluation | expense | expense_reversal.
/// amount signed: positive = store owes supplier MORE. `doc_type`: the
/// document table, or `legacy_opening` / `sync_opening` / `legacy_manual`
/// for the v7 rows without a document.
@DataClassName('SupplierLedgerEntry')
class SupplierLedger extends Table with SyncColumns {
  TextColumn get supplierId => text().references(Suppliers, #id)();
  TextColumn get kind => text()();
  IntColumn get amount => integer()();
  TextColumn get currencyCode => text()();
  IntColumn get amountBase => integer()();
  IntColumn get rateE9 => integer().withDefault(const Constant(1000000000))();
  IntColumn get balanceAfter => integer()();
  TextColumn get dueDate => text().nullable()();

  /// Branch of the source document (soft reference).
  TextColumn get branchId => text().nullable()();
  TextColumn get docType => text()();
  TextColumn get docId => text().nullable()();
  TextColumn get docLineId => text().nullable()();
  IntColumn get lineNo => integer().nullable()();
  DateTimeColumn get effectDate => dateTime()();
  TextColumn get businessDate => text()();
  TextColumn get userId => text().nullable()();
  TextColumn get note => text().nullable()();
}

/// Corrections of a supplier balance (DB §3.5.10; empty in E5: the v7
/// correction stays a ledger row of its own). status: draft | posted |
/// reversed | cancelled
class SupplierAdjustments extends Table with SyncColumns, DocHeaderColumns {
  TextColumn get supplierId => text().references(Suppliers, #id)();
  IntColumn get amount => integer()();
  IntColumn get amountBase => integer()();
  TextColumn get reason => text()();
}
