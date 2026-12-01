// Customers, loyalty, gift cards (DATABASE_SCHEMA part 2 §5.3; M10, M11, M12).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
import 'package:drift/drift.dart';

import 'common.dart';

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
