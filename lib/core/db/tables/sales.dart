// Sales and returns (DATABASE_SCHEMA part 2 §5.1; M08, M09).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
import 'package:drift/drift.dart';

import 'common.dart';
import 'catalog.dart';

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
