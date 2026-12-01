// Finance: currencies, rates, the chart of accounts, money accounts, payment
// methods, the money journal and the finance documents (DATABASE_SCHEMA part
// 2 §5.5, §5.6.1; M13 / M15; E5 G6).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
// Money is INTEGER minor units of the row's currency; rates are `rate_e9`
// (base units per unit × 10⁹, DB §1.4); enums are TEXT checked in Dart.
import 'package:drift/drift.dart';

import 'access.dart';
import 'common.dart';
import 'shifts.dart';
import 'stock.dart' show DocHeaderColumns;
import 'tenancy.dart';

/// Currencies of the organization (DB §5.5.1): `id = UUIDv5('currency:{code}')`;
/// `is_base` caches `organizations.base_currency_code`.
class Currencies extends Table with SyncColumns {
  TextColumn get code => text()();
  TextColumn get numericCode => text().nullable()();
  TextColumn get name => text()();
  TextColumn get symbol => text()();
  IntColumn get decimals => integer()();
  BoolColumn get symbolBefore => boolean().withDefault(const Constant(false))();
  BoolColumn get isBase => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  /// Cash rounding step in minor units (D-015; `cash_rounding` of v7).
  IntColumn get cashRoundingStep => integer().nullable()();

  /// Banknotes for the quick buttons and the count (`pos_banknotes` of v7).
  TextColumn get banknotesJson => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Exchange rates (DB §5.5.2; empty in E5). rate_type: official | pos_buy |
/// pos_sell | accounting; source: manual | cbu_uz | nbkr_kg | nbk_kz.
class ExchangeRates extends Table with SyncColumns {
  TextColumn get currencyCode => text()();
  TextColumn get baseCurrencyCode => text()();
  TextColumn get rateType => text().withDefault(const Constant('official'))();
  TextColumn get rateDate => text()();
  DateTimeColumn get validFrom => dateTime()();
  IntColumn get rateE9 => integer()();
  TextColumn get source => text().withDefault(const Constant('manual'))();
  DateTimeColumn get fetchedAt => dateTime().nullable()();
  TextColumn get enteredBy => text().nullable().references(Users, #id)();
}

/// Management chart of accounts (DB §5.6.1; seeded from
/// docs/phase0/registries/gl_accounts.json, `id = UUIDv5('gl_account:{code}')`).
class GlAccounts extends Table with SyncColumns {
  TextColumn get code => text()();
  TextColumn get name => text()();
  TextColumn get nameKey => text().nullable()();
  TextColumn get parentCode => text().nullable()();

  /// asset | liability | equity | revenue | contra_revenue | cogs | expense |
  /// other_income | other_expense | tax
  TextColumn get accountClass => text().named('class')();
  TextColumn get normalBalance => text()();
  BoolColumn get isGroup => boolean().withDefault(const Constant(false))();
  BoolColumn get isSystem => boolean().withDefault(const Constant(false))();
  BoolColumn get allowManual => boolean().withDefault(const Constant(true))();
  BoolColumn get isExpenseCategory => boolean().withDefault(const Constant(false))();
  BoolColumn get isIncomeCategory => boolean().withDefault(const Constant(false))();
  BoolColumn get allowInExpense => boolean().withDefault(const Constant(false))();
  BoolColumn get allowInIncome => boolean().withDefault(const Constant(false))();
  TextColumn get subledger => text().withDefault(const Constant('none'))();
  TextColumn get cfArticle => text().nullable()();
  TextColumn get pnlLine => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

/// Money accounts (DB §5.5.3). type: cash_register | cash_safe | bank |
/// acquiring_clearing | e_wallet | employee_imprest. The cash account of a
/// register has `id = UUIDv5('fa:cash:{register_id}:{currency}')`;
/// `balance` caches Σ `money_movements.amount`.
class FinanceAccounts extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 120)();
  TextColumn get type => text()();
  TextColumn get currencyCode => text()();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get registerId => text().nullable().references(Registers, #id)();
  TextColumn get legalEntityId => text().nullable().references(LegalEntities, #id)();
  TextColumn get employeeId => text().nullable().references(Users, #id)();
  TextColumn get bankName => text().nullable()();
  TextColumn get bankAccountNo => text().nullable()();
  TextColumn get bankMfo => text().nullable()();
  TextColumn get provider => text().nullable()();
  TextColumn get settlementAccountId => text().nullable().references(FinanceAccounts, #id)();
  RealColumn get defaultFeePercent => real().withDefault(const Constant(0))();
  BoolColumn get isPrimary => boolean().withDefault(const Constant(false))();
  BoolColumn get allowNegative => boolean().withDefault(const Constant(false))();
  TextColumn get glAccountId => text().references(GlAccounts, #id)();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get balance => integer().withDefault(const Constant(0))();
}

/// Payment methods (DB §5.5.4): seeded `id = UUIDv5('payment_method:{code}')`.
/// account_mode: register_cash | fixed | per_branch | none.
class PaymentMethods extends Table with SyncColumns {
  TextColumn get code => text()();
  TextColumn get name => text()();
  TextColumn get nameKey => text().nullable()();
  TextColumn get type => text()();
  TextColumn get currencyCode => text().nullable()();
  TextColumn get accountMode => text()();

  /// `finance_accounts` of a `fixed` method (soft reference).
  TextColumn get accountId => text().nullable()();
  RealColumn get feePercent => real().withDefault(const Constant(0))();
  IntColumn get feeFixed => integer().withDefault(const Constant(0))();
  TextColumn get refundFeePolicy => text().withDefault(const Constant('keep'))();
  TextColumn get feeGlAccountId => text().nullable().references(GlAccounts, #id)();
  TextColumn get fiscalPaymentType => text()();
  BoolColumn get requiresCustomer => boolean().withDefault(const Constant(false))();
  BoolColumn get requiresReference => boolean().withDefault(const Constant(false))();
  BoolColumn get requiresOnline => boolean().withDefault(const Constant(false))();
  BoolColumn get allowChange => boolean().withDefault(const Constant(false))();
  BoolColumn get allowRefund => boolean().withDefault(const Constant(true))();
  BoolColumn get opensDrawer => boolean().withDefault(const Constant(false))();
  TextColumn get branchIdsJson => text().nullable()();
  BoolColumn get isSystem => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// The account of a `per_branch` method in a branch (DB §5.5.5):
/// `id = UUIDv5('payment_method_account:{payment_method_id}:{branch_id}')`.
class PaymentMethodAccounts extends Table with SyncColumns {
  TextColumn get paymentMethodId => text().references(PaymentMethods, #id)();
  TextColumn get branchId => text().references(Branches, #id)();

  /// `finance_accounts` (soft reference).
  TextColumn get accountId => text()();
}

/// The money journal (DB §5.5.6; set E): one row per effect, never changed;
/// `id` = effect key. `amount` is signed, in the account's currency.
class MoneyMovements extends Table with SyncColumns {
  TextColumn get docType => text()();
  TextColumn get docId => text().nullable()();
  TextColumn get docLineId => text().nullable()();
  IntColumn get lineNo => integer().nullable()();
  DateTimeColumn get effectDate => dateTime()();
  TextColumn get businessDate => text()();
  TextColumn get accountId => text().references(FinanceAccounts, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get kind => text()();
  IntColumn get amount => integer()();
  TextColumn get currencyCode => text()();
  IntColumn get rateE9 => integer().withDefault(const Constant(1000000000))();
  IntColumn get amountBase => integer()();
  TextColumn get cfArticle => text()();
  TextColumn get glAccountId => text().nullable().references(GlAccounts, #id)();
  TextColumn get counterpartyType => text().withDefault(const Constant('none'))();
  TextColumn get counterpartyId => text().nullable()();
  TextColumn get shiftId => text().nullable().references(Shifts, #id)();
  TextColumn get registerId => text().nullable().references(Registers, #id)();
  TextColumn get userId => text().nullable().references(Users, #id)();
  DateTimeColumn get reconciledAt => dateTime().nullable()();
  TextColumn get statementRef => text().nullable()();
  TextColumn get note => text().nullable()();
}

/// Transfers between accounts, collections in transit, currency exchange
/// (DB §5.5.7; set H, counter `transfer_money`). status: draft | in_transit
/// | posted | reversed. Empty in E5 (step 21 is E5 G9b).
class CashTransfers extends Table with SyncColumns, DocHeaderColumns {
  TextColumn get kind => text().withDefault(const Constant('transfer'))();

  /// `finance_accounts` (soft references).
  TextColumn get fromAccountId => text()();
  TextColumn get toAccountId => text()();
  IntColumn get amountFrom => integer()();
  IntColumn get feeAmount => integer().withDefault(const Constant(0))();
  IntColumn get amountTo => integer()();
  IntColumn get amountReceived => integer().nullable()();
  TextColumn get feeGlAccountId => text().nullable().references(GlAccounts, #id)();

  /// `shifts` (soft reference).
  TextColumn get shiftId => text().nullable()();
  DateTimeColumn get sentAt => dateTime().nullable()();
  TextColumn get sentBy => text().nullable().references(Users, #id)();
  DateTimeColumn get receivedAt => dateTime().nullable()();
  TextColumn get receivedBy => text().nullable().references(Users, #id)();
  TextColumn get reference => text().nullable()();
}

/// Opening balances and corrections of accounts (DB §5.5.8; set H, counter
/// `acc_adj`). kind: opening | correction. Empty in E5.
class AccountAdjustments extends Table with SyncColumns, DocHeaderColumns {
  TextColumn get kind => text()();
  TextColumn get accountId => text().references(FinanceAccounts, #id)();
  IntColumn get amount => integer()();
  TextColumn get glAccountId => text().references(GlAccounts, #id)();
  TextColumn get reason => text()();
}

/// Recurring expenses (DB §5.5.12). Empty in E5.
class RecurringExpenseTemplates extends Table with SyncColumns {
  TextColumn get name => text()();
  TextColumn get categoryGlAccountId => text().references(GlAccounts, #id)();
  IntColumn get amount => integer()();
  TextColumn get currencyCode => text()();
  TextColumn get branchId => text().nullable().references(Branches, #id)();

  /// `finance_accounts` (soft reference); NULL: on credit with a supplier.
  TextColumn get paymentAccountId => text().nullable()();
  TextColumn get counterpartyType => text().nullable()();
  TextColumn get counterpartyId => text().nullable()();
  TextColumn get scheduleKind => text().withDefault(const Constant('monthly'))();
  IntColumn get dayOfMonth => integer().nullable()();
  IntColumn get weekday => integer().nullable()();
  TextColumn get startDate => text()();
  TextColumn get endDate => text().nullable()();
  TextColumn get nextRunDate => text()();
  TextColumn get mode => text().withDefault(const Constant('create_draft'))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

/// Back office expenses (DB §5.5.9; set H, counter `expense`; `branch_id`
/// NULL = the organization). status: draft | posted | reversed. Empty in E5.
class Expenses extends Table with SyncColumns, DocHeaderColumns {
  TextColumn get categoryGlAccountId => text().references(GlAccounts, #id)();
  TextColumn get accrualDate => text()();
  IntColumn get amount => integer()();
  IntColumn get amountBase => integer()();
  IntColumn get vatAmount => integer().withDefault(const Constant(0))();
  TextColumn get paymentAccountId => text().nullable().references(FinanceAccounts, #id)();
  TextColumn get costBranchId => text().nullable().references(Branches, #id)();
  TextColumn get counterpartyType => text().withDefault(const Constant('none'))();
  TextColumn get counterpartyId => text().nullable()();
  TextColumn get counterpartyName => text().nullable()();
  TextColumn get templateId => text().nullable().references(RecurringExpenseTemplates, #id)();
  TextColumn get periodRef => text().nullable()();
  TextColumn get attachmentRef => text().nullable()();
}

/// Other income (DB §5.5.10; set H, counter `income`). status: draft |
/// posted | reversed. Empty in E5.
class Incomes extends Table with SyncColumns, DocHeaderColumns {
  TextColumn get categoryGlAccountId => text().references(GlAccounts, #id)();
  TextColumn get accrualDate => text()();
  TextColumn get accountId => text().references(FinanceAccounts, #id)();
  IntColumn get amount => integer()();
  IntColumn get amountBase => integer()();
  TextColumn get counterpartyType => text().withDefault(const Constant('none'))();
  TextColumn get counterpartyId => text().nullable()();
  TextColumn get counterpartyName => text().nullable()();
  TextColumn get claimDocType => text().nullable()();
  TextColumn get claimDocId => text().nullable()();
}
