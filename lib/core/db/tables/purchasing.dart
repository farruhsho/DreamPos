// Purchasing and suppliers (DATABASE_SCHEMA part 1 §3.5; M07).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
import 'package:drift/drift.dart';

import 'common.dart';
import 'catalog.dart';

class Suppliers extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 160)();
  TextColumn get phone => text().nullable()();
  TextColumn get contactPerson => text().nullable()();
  TextColumn get taxId => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get note => text().nullable()();
  /// Positive = store owes the supplier.
  IntColumn get balance => integer().withDefault(const Constant(0))();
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

/// status: draft | ordered | received | cancelled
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
}

class PurchaseOrderItems extends Table with SyncColumns {
  TextColumn get orderId => text().references(PurchaseOrders, #id)();
  TextColumn get productId => text().references(Products, #id)();
  RealColumn get qty => real()();
  RealColumn get receivedQty => real().withDefault(const Constant(0))();
  IntColumn get unitCost => integer()();
  /// `purchase_orders.lines_rev` of the save that wrote this line (v6).
  TextColumn get linesRev => text().nullable()();
}

/// Supplier payments (decrease balance).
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
}

/// Numbered goods receipt document («Приход №N»). status: posted | reversed
class GoodsReceipts extends Table with SyncColumns {
  IntColumn get number => integer()(); // db.nextNumber('receipt')
  /// Register code (`A`, `B`…) when sync is on, else null (D-025). Display: `docNo`.
  TextColumn get deviceCode => text().nullable()();
  TextColumn get supplierId => text().nullable()();
  TextColumn get orderId => text().nullable()(); // purchase order, if any
  TextColumn get supplierInvoice => text().nullable()(); // № накладной поставщика
  TextColumn get status => text().withDefault(const Constant('posted'))();
  IntColumn get total => integer().withDefault(const Constant(0))();
  TextColumn get userId => text().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get reversedAt => dateTime().nullable()();
  TextColumn get reversedBy => text().nullable()();
  TextColumn get reverseReason => text().nullable()();
}

class GoodsReceiptItems extends Table with SyncColumns {
  TextColumn get receiptId => text().references(GoodsReceipts, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get orderItemId => text().nullable()(); // purchase_order_items.id
  RealColumn get qty => real()();
  IntColumn get unitCost => integer()();
  IntColumn get oldPrice => integer().nullable()(); // retail price before, if changed
  IntColumn get newPrice => integer().nullable()(); // retail price set by this receipt
}

/// Immutable ledger of every supplier balance change.
/// kind: opening | receipt | receipt_reversal | payment | payment_cancel | adjustment
/// amount signed: positive = store owes supplier MORE.
@DataClassName('SupplierLedgerEntry')
class SupplierLedger extends Table with SyncColumns {
  TextColumn get supplierId => text().references(Suppliers, #id)();
  TextColumn get kind => text()();
  IntColumn get amount => integer()();
  IntColumn get balanceAfter => integer()();
  TextColumn get refType => text().nullable()(); // goods_receipt | supplier_payment
  TextColumn get refId => text().nullable()();
  TextColumn get userId => text().nullable()();
  TextColumn get note => text().nullable()();
}
