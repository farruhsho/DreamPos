// DreamPOS database schema.
//
// Conventions (see DECISIONS.md):
//  * Every syncable row has a TEXT UUID primary key `id`, `createdAt`,
//    `updatedAt` and soft-delete `deletedAt` so that a future multi-terminal
//    sync (outbox -> server) never needs a schema rewrite.
//  * Money is stored as INTEGER minor units (e.g. tiyin / cents). Never double.
//  * Quantities are REAL rounded to 3 decimals (weighted goods are supported).
//  * Stock is a ledger (`stock_movements`); `products.stockQty` is a cache that
//    is updated in the same transaction as the movement.
import 'package:drift/drift.dart';

mixin SyncColumns on Table {
  TextColumn get id => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Key/value store settings (store name, currency, receipt footer, ...).
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Staff. Role: owner | admin | manager | cashier | storekeeper.
class Users extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 120)();
  TextColumn get phone => text().nullable()();
  TextColumn get role => text()();
  TextColumn get pinHash => text()();
  TextColumn get pinSalt => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  /// Max manual discount percent this user may grant without approval.
  RealColumn get maxDiscountPercent => real().withDefault(const Constant(0))();
  /// Monthly sales plan in minor units (0 = none).
  IntColumn get salesPlan => integer().withDefault(const Constant(0))();
  /// Commission percent from own sales (seller motivation).
  RealColumn get commissionPercent => real().withDefault(const Constant(0))();
  DateTimeColumn get lastLoginAt => dateTime().nullable()();
  IntColumn get failedPinAttempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get lockedUntil => dateTime().nullable()();
}

/// Clock-in / clock-out (time tracking).
class WorkSessions extends Table with SyncColumns {
  TextColumn get userId => text().references(Users, #id)();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  TextColumn get note => text().nullable()();
}

/// Physical cash registers / terminals.
class Registers extends Table with SyncColumns {
  TextColumn get name => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

class Categories extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 120)();
  TextColumn get parentId => text().nullable()();
  IntColumn get color => integer().withDefault(const Constant(0xFF4F46E5))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// unit: pcs | kg | g | l | m | pack
class Products extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get sku => text().nullable()();
  TextColumn get barcode => text().nullable()();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  TextColumn get unit => text().withDefault(const Constant('pcs'))();
  IntColumn get price => integer()(); // retail price, minor units
  IntColumn get costPrice => integer().withDefault(const Constant(0))(); // last/avg purchase cost
  IntColumn get wholesalePrice => integer().nullable()();
  RealColumn get vatPercent => real().withDefault(const Constant(0))();
  BoolColumn get trackStock => boolean().withDefault(const Constant(true))();
  BoolColumn get allowNegativeStock => boolean().withDefault(const Constant(false))();
  RealColumn get stockQty => real().withDefault(const Constant(0))();
  RealColumn get minStock => real().withDefault(const Constant(0))();
  IntColumn get warrantyMonths => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  TextColumn get description => text().nullable()();
  TextColumn get supplierId => text().nullable()();
}

/// type: sale | return | receipt | receipt_reversal | writeoff | adjustment |
/// inventory | transfer
class StockMovements extends Table with SyncColumns {
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get type => text()();
  RealColumn get qty => real()(); // signed delta
  RealColumn get qtyAfter => real()();
  IntColumn get unitCost => integer().withDefault(const Constant(0))();
  // sale | return | receipt (goods_receipts.id) | count | manual
  // (legacy rows may still carry 'purchase' with a purchase order id)
  TextColumn get refType => text().nullable()();
  TextColumn get refId => text().nullable()();
  TextColumn get userId => text().nullable()();
  TextColumn get reason => text().nullable()();
}

/// CRM.
class Customers extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 160)();
  TextColumn get phone => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get cardNumber => text().nullable()(); // loyalty card / barcode
  DateTimeColumn get birthday => dateTime().nullable()();
  TextColumn get note => text().nullable()();
  RealColumn get discountPercent => real().withDefault(const Constant(0))();
  IntColumn get bonusBalance => integer().withDefault(const Constant(0))(); // minor units
  /// Positive = customer owes the store.
  IntColumn get debtBalance => integer().withDefault(const Constant(0))();
  IntColumn get debtLimit => integer().withDefault(const Constant(0))(); // 0 = no credit
  IntColumn get totalSpent => integer().withDefault(const Constant(0))();
  IntColumn get visits => integer().withDefault(const Constant(0))();
  DateTimeColumn get lastVisitAt => dateTime().nullable()();
  TextColumn get tags => text().nullable()(); // comma separated
}

/// Ledger of customer debt and bonus changes.
/// kind: debt_sale | debt_payment | debt_adjust | bonus_earn | bonus_spend | bonus_adjust
@DataClassName('LedgerEntry')
class CustomerLedger extends Table with SyncColumns {
  TextColumn get customerId => text().references(Customers, #id)();
  TextColumn get kind => text()();
  IntColumn get amount => integer()(); // signed
  IntColumn get balanceAfter => integer()();
  TextColumn get refType => text().nullable()();
  TextColumn get refId => text().nullable()();
  TextColumn get userId => text().nullable()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get paymentMethod => text().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get dueDate => dateTime().nullable()();
}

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

/// Cash register shift. status: open | closed
class Shifts extends Table with SyncColumns {
  IntColumn get number => integer()();
  /// Register code (`A`, `B`…) when sync is on, else null (D-025). Display: `docNo`.
  TextColumn get deviceCode => text().nullable()();
  TextColumn get registerId => text().nullable()();
  TextColumn get openedBy => text().references(Users, #id)();
  TextColumn get closedBy => text().nullable()();
  DateTimeColumn get openedAt => dateTime()();
  DateTimeColumn get closedAt => dateTime().nullable()();
  IntColumn get openingCash => integer().withDefault(const Constant(0))();
  IntColumn get expectedCash => integer().nullable()();
  IntColumn get countedCash => integer().nullable()();
  TextColumn get status => text().withDefault(const Constant('open'))();
  TextColumn get note => text().nullable()();
}

/// Cash in/out not tied to a sale. kind: pay_in | pay_out | expense | collection
class CashMovements extends Table with SyncColumns {
  TextColumn get shiftId => text().references(Shifts, #id)();
  TextColumn get kind => text()();
  IntColumn get amount => integer()(); // positive; sign derived from kind
  TextColumn get reason => text().nullable()();
  TextColumn get expenseCategory => text().nullable()();
  TextColumn get userId => text().nullable()();
}

/// status: completed | voided | partially_returned | returned | held (parked)
class Sales extends Table with SyncColumns {
  IntColumn get number => integer()();
  /// Register code (`A`, `B`…) when sync is on, else null (D-025). Display: `docNo`.
  TextColumn get deviceCode => text().nullable()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get registerId => text().nullable()();
  TextColumn get cashierId => text().nullable()();
  TextColumn get sellerId => text().nullable()(); // consultant credited for motivation
  TextColumn get customerId => text().nullable()();
  TextColumn get status => text()();
  IntColumn get subtotal => integer()(); // before discounts
  IntColumn get discountTotal => integer().withDefault(const Constant(0))();
  IntColumn get total => integer()(); // to pay
  IntColumn get costTotal => integer().withDefault(const Constant(0))();
  IntColumn get vatTotal => integer().withDefault(const Constant(0))();
  IntColumn get paidTotal => integer().withDefault(const Constant(0))();
  IntColumn get changeDue => integer().withDefault(const Constant(0))();
  IntColumn get bonusEarned => integer().withDefault(const Constant(0))();
  IntColumn get refundedTotal => integer().withDefault(const Constant(0))();
  TextColumn get promoCode => text().nullable()();
  TextColumn get note => text().nullable()();
  TextColumn get voidReason => text().nullable()();
}

class SaleItems extends Table with SyncColumns {
  TextColumn get saleId => text().references(Sales, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get productName => text()(); // snapshot
  RealColumn get qty => real()();
  RealColumn get returnedQty => real().withDefault(const Constant(0))();
  IntColumn get unitPrice => integer()();
  IntColumn get unitCost => integer().withDefault(const Constant(0))();
  IntColumn get discount => integer().withDefault(const Constant(0))(); // line discount total
  IntColumn get total => integer()(); // qty*price - discount
  RealColumn get vatPercent => real().withDefault(const Constant(0))();
  DateTimeColumn get warrantyUntil => dateTime().nullable()();
}

/// method: cash | card | transfer | bonus | debt | gift_card
class SalePayments extends Table with SyncColumns {
  TextColumn get saleId => text().references(Sales, #id)();
  TextColumn get method => text()();
  IntColumn get amount => integer()();
  TextColumn get reference => text().nullable()(); // gift card code / txn id
  /// Redeemed gift card (method gift_card, v6). The code in [reference] can
  /// change when two registers issued the same code offline (D-025); the
  /// balance is derived by this id. Null on rows from before v6.
  TextColumn get giftCardId => text().nullable()();
}

class Returns extends Table with SyncColumns {
  IntColumn get number => integer()();
  /// Register code (`A`, `B`…) when sync is on, else null (D-025). Display: `docNo`.
  TextColumn get deviceCode => text().nullable()();
  TextColumn get saleId => text().references(Sales, #id)();
  TextColumn get shiftId => text().nullable()();
  TextColumn get userId => text().nullable()();
  IntColumn get total => integer()();
  TextColumn get refundMethod => text()(); // cash | card | debt | bonus ...
  TextColumn get reason => text().nullable()();
  BoolColumn get restock => boolean().withDefault(const Constant(true))();
}

class ReturnItems extends Table with SyncColumns {
  TextColumn get returnId => text().references(Returns, #id)();
  TextColumn get saleItemId => text().references(SaleItems, #id)();
  TextColumn get productId => text().references(Products, #id)();
  RealColumn get qty => real()();
  IntColumn get amount => integer()();
}

/// status: active | used | expired | blocked
class GiftCards extends Table with SyncColumns {
  TextColumn get code => text()();
  IntColumn get initialAmount => integer()();
  IntColumn get balance => integer()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  DateTimeColumn get expiresAt => dateTime().nullable()();
  TextColumn get soldSaleId => text().nullable()(); // gift_card_sales.id
  TextColumn get customerId => text().nullable()();
}

/// Gift card sale document («Продажа сертификата №N», D-023). The money is an
/// advance (liability), not revenue: these rows are never part of `sales`.
/// status: completed | voided
class GiftCardSales extends Table with SyncColumns {
  IntColumn get number => integer()(); // db.nextNumber('gift_sale')
  /// Register code (`A`, `B`…) when sync is on, else null (D-025). Display: `docNo`.
  TextColumn get deviceCode => text().nullable()();
  TextColumn get giftCardId => text().references(GiftCards, #id)();
  IntColumn get amount => integer()(); // nominal = sum of payments
  TextColumn get shiftId => text().nullable()();
  TextColumn get registerId => text().nullable()();
  TextColumn get cashierId => text().nullable()();
  TextColumn get customerId => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('completed'))();
  IntColumn get changeDue => integer().withDefault(const Constant(0))();
  DateTimeColumn get voidedAt => dateTime().nullable()();
  TextColumn get voidedBy => text().nullable()();
  TextColumn get voidShiftId => text().nullable()();
  TextColumn get voidReason => text().nullable()();
  TextColumn get note => text().nullable()();
}

/// Payments of a gift card sale. method: cash | card | transfer
/// (amount > 0; the cash amount is net of change).
class GiftCardSalePayments extends Table with SyncColumns {
  TextColumn get saleId => text().references(GiftCardSales, #id)();
  TextColumn get method => text()();
  IntColumn get amount => integer()();
  TextColumn get reference => text().nullable()(); // card slip / transfer id
}

/// Marketing promotions.
/// type: percent_order | amount_order | percent_category | percent_product |
///       buy_x_get_y | promo_code
class Promotions extends Table with SyncColumns {
  TextColumn get name => text()();
  TextColumn get type => text()();
  RealColumn get value => real()(); // percent or minor-unit amount
  TextColumn get targetId => text().nullable()(); // category/product id
  TextColumn get code => text().nullable()();
  IntColumn get minOrderTotal => integer().withDefault(const Constant(0))();
  IntColumn get buyQty => integer().withDefault(const Constant(0))();
  IntColumn get getQty => integer().withDefault(const Constant(0))();
  DateTimeColumn get startsAt => dateTime().nullable()();
  DateTimeColumn get endsAt => dateTime().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

/// Inventory count (stocktake). status: draft | completed | cancelled
class InventoryCounts extends Table with SyncColumns {
  IntColumn get number => integer()();
  /// Register code (`A`, `B`…) when sync is on, else null (D-025). Display: `docNo`.
  TextColumn get deviceCode => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('draft'))();
  TextColumn get userId => text().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get completedAt => dateTime().nullable()();
}

class InventoryCountItems extends Table with SyncColumns {
  TextColumn get countId => text().references(InventoryCounts, #id)();
  TextColumn get productId => text().references(Products, #id)();
  RealColumn get expectedQty => real()();
  RealColumn get countedQty => real().nullable()();
  IntColumn get unitCost => integer().withDefault(const Constant(0))();
}

/// Warranty / service claims.
/// status: received | in_repair | replaced | refunded | rejected | returned_to_client
class WarrantyClaims extends Table with SyncColumns {
  IntColumn get number => integer()();
  /// Register code (`A`, `B`…) when sync is on, else null (D-025). Display: `docNo`.
  TextColumn get deviceCode => text().nullable()();
  TextColumn get saleItemId => text().nullable()();
  TextColumn get productId => text().nullable()();
  TextColumn get customerId => text().nullable()();
  TextColumn get serialNumber => text().nullable()();
  TextColumn get problem => text()();
  TextColumn get status => text().withDefault(const Constant('received'))();
  TextColumn get resolution => text().nullable()();
  TextColumn get userId => text().nullable()();
}

/// IMEI units of phones (phone shops, 1.x; docs: lib/core/db/imei_state.dart).
///
/// Columns carry the v8 `serial_units` SQL names (DB §3.4.6) so a v8 import
/// is a column copy; there is no `variant_id` / `warehouse_id` (the importer
/// derives them). The id is deterministic, main's
/// `naturalId('serial', [product_id, serial_key])` ([imeiUnitId]): two
/// registers that record the same phone offline write ONE row. No UNIQUE
/// index (a pulled row hitting it would be rejected for good): duplicates
/// are checked in Dart. `status`, `last_doc_type`, `last_doc_id`,
/// `last_moved_at` and the 1.x caches `sold_sale_id` / `sold_sale_item_id`
/// are derived from [ImeiEvents] (`cachedColumns`, never synced as values).
/// Only FKs to id columns: the product (document links are soft).
class ImeiUnits extends Table with SyncColumns {
  TextColumn get productId => text().references(Products, #id)();

  /// IMEI 1: 15 digits (digits only).
  TextColumn get serialNo => text()();

  /// IMEI 2 (dual SIM), digits only; null when not entered.
  TextColumn get serialNo2 => text().named('serial_no_2').nullable()();

  /// The number before the last correction (audit `serial.status_change`).
  TextColumn get serialNoPrev => text().nullable()();

  /// Normalised [serialNo] (= the digits; the id is computed from it).
  TextColumn get serialKey => text()();
  TextColumn get serialKey2 => text().named('serial_key_2').nullable()();
  TextColumn get serialKeyPrev => text().nullable()();

  /// `imei` (v8: imei | serial | other).
  TextColumn get serialKind => text().withDefault(const Constant('imei'))();

  /// Purchase cost of this phone, minor units (from its first receipt line).
  IntColumn get unitCost => integer().withDefault(const Constant(0))();

  /// `goods_receipts.id` of the first receipt (soft reference).
  TextColumn get firstReceiptDocId => text().nullable()();
  BoolColumn get isBlocked => boolean().withDefault(const Constant(false))();
  TextColumn get note => text().nullable()();

  /// Cache: in_stock | sold | written_off | receipt_reversed | unknown.
  TextColumn get status => text().withDefault(const Constant('unknown'))();

  /// Cache: the document of the last event (table name, soft reference).
  TextColumn get lastDocType => text().nullable()();
  TextColumn get lastDocId => text().nullable()();
  DateTimeColumn get lastMovedAt => dateTime().nullable()();

  /// 1.x caches (rebuilt from the events): the sale and sale line of a sold
  /// unit, null otherwise.
  TextColumn get soldSaleId => text().nullable()();
  TextColumn get soldSaleItemId => text().nullable()();
}

/// Document events of an IMEI unit: one row per (document line, unit, kind),
/// append-only — a reversal is a new row, never an update. Id =
/// [imeiEventId] (`UUIDv5('imei_event:<doc_type>:<doc_line_id>:<serial_unit_id>:<kind>')`),
/// so a document posted on two registers offline gives one row. Block, note
/// and number correction are not events: audit `serial.status_change`.
/// Columns carry the v8 `serial_unit_events` SQL names (DB §3.4.6а): the v8
/// import copies the rows by column name with the same ids.
class ImeiEvents extends Table with SyncColumns {
  /// The unit (`imei_units.id`; v8 `serial_unit_events.serial_unit_id`).
  TextColumn get serialUnitId => text().references(ImeiUnits, #id)();

  /// receipt | receipt_reversal | sale | sale_void | return | writeoff | inventory
  TextColumn get kind => text()();

  /// +1 (the phone came in) or −1 (it went out).
  IntColumn get qty => integer()();

  /// goods_receipts | sales | returns | inventory_counts | warranty_claims |
  /// legacy_manual (soft references).
  TextColumn get docType => text()();
  TextColumn get docId => text()();

  /// goods_receipt_items.id, sale_items.id, return_items.id … (soft).
  TextColumn get docLineId => text()();

  /// Unit index within the line (scan order, 0..n-1).
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// The v7 `stock_movements.id` the unit belongs to (null: none, e.g. a
  /// return without restock or an IMEI added to a phone already in stock).
  TextColumn get movementId => text().nullable()();

  /// When it happened (the document's moment).
  DateTimeColumn get effectAt => dateTime()();
  TextColumn get userId => text().nullable()();

  /// Register code (`A`, `B`…) that wrote it; null when sync is off.
  TextColumn get deviceCode => text().nullable()();
}

/// Customer support / tasks / internal notifications.
/// kind: low_stock | debt_due | birthday | shift | system | task
@DataClassName('AppNotification')
class Notifications extends Table with SyncColumns {
  TextColumn get kind => text()();
  TextColumn get title => text()();
  TextColumn get body => text().nullable()();
  TextColumn get refType => text().nullable()();
  TextColumn get refId => text().nullable()();
  BoolColumn get isRead => boolean().withDefault(const Constant(false))();
}

/// Immutable audit trail of sensitive actions.
@DataClassName('AuditEntry')
class AuditLog extends Table {
  IntColumn get seq => integer().autoIncrement()();
  DateTimeColumn get at => dateTime().withDefault(currentDateAndTime)();
  TextColumn get userId => text().nullable()();
  TextColumn get action => text()();
  TextColumn get entity => text().nullable()();
  TextColumn get entityId => text().nullable()();
  TextColumn get details => text().nullable()();
}

/// SQL expression: wall-clock time in epoch milliseconds (used by the sync
/// triggers and as the default of `sync_outbox.at`).
const sqlNowMs = "CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)";

/// Sync outbox (D-025). Written only by the SQLite triggers created from
/// `lib/core/sync/sync_tables.dart` (one row per insert/update/delete of a
/// synced row). Local-only table.
///
/// `at` is epoch **milliseconds** since schema v5. Up to v4 it was a drift
/// DateTime (INTEGER epoch seconds); both are SQLite INTEGER columns, so the
/// column was kept and the v5 upgrade multiplies the old values by 1000. On a
/// database created before v5 the column DEFAULT still yields seconds, but
/// nothing inserts without `at` any more (the triggers always pass it).
class SyncOutbox extends Table {
  IntColumn get seq => integer().autoIncrement()();
  TextColumn get entity => text()();
  TextColumn get entityId => text()();
  TextColumn get op => text()(); // upsert | stat | delete (see sync_tables.dart statColumns)
  IntColumn get at => integer().withDefault(const CustomExpression<int>(sqlNowMs))();
  DateTimeColumn get syncedAt => dateTime().nullable()();
}

/// One-row flag table read by the sync triggers: `applying = 1` suppresses
/// outbox writes while the sync engine applies remote changes or recomputes
/// caches (a normal table because triggers cannot read TEMP objects).
/// Local-only. Use `AppDatabase.withSyncSuppressed`.
@DataClassName('SyncFlag')
class SyncFlags extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  IntColumn get applying => integer().withDefault(const Constant(0))();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Device-local sync bookkeeping (key/value): device_id, hlc, pull_cursor,
/// store_id, last_push_at, last_pull_at, last_error, tokens… Local-only.
@DataClassName('SyncStateEntry')
class SyncState extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Version (hybrid logical clock) and device that produced the current local
/// row of a synced entity. Local-only.
@DataClassName('SyncRowVersion')
class SyncRowVersions extends Table {
  TextColumn get entity => text()();
  TextColumn get entityId => text()();
  IntColumn get version => integer()();
  TextColumn get deviceId => text()();
  @override
  Set<Column<Object>> get primaryKey => {entity, entityId};
}

/// Local log of sync conflicts / normalisation findings shown on the sync
/// screen. kind: unique_barcode | unique_card | unique_gift_code |
/// negative_stock | negative_gift_balance | negative_bonus | normalize …
/// Local-only.
@DataClassName('SyncConflict')
class SyncConflicts extends Table {
  IntColumn get id => integer().autoIncrement()();
  DateTimeColumn get at => dateTime().withDefault(currentDateAndTime)();
  TextColumn get kind => text()();
  TextColumn get entity => text().nullable()();
  TextColumn get entityId => text().nullable()();
  TextColumn get details => text().nullable()();
  BoolColumn get resolved => boolean().withDefault(const Constant(false))();
}

/// Monotonic document counters (receipt numbers etc.).
class Counters extends Table {
  TextColumn get name => text()();
  IntColumn get value => integer()();
  @override
  Set<Column<Object>> get primaryKey => {name};
}
