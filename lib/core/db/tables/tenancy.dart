// Platform and tenants (DATABASE_SCHEMA part 1 §3.1; M01, M02).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
// New in v8 (E5 G1b): organizations, legal_entities, branches, warehouses,
// devices, branch_settings, device_settings; registers + tenancy columns.
// The columns that point at tables of later E5 groups are added by those
// groups with their FK (SQLite refuses a row whose FK names a table that does
// not exist yet, even with a NULL value): `price_list_id` of branches and
// registers -> price_lists in E5 G3.
import 'package:drift/drift.dart';

import 'access.dart';
import 'catalog.dart';
import 'common.dart';

/// Key/value settings of the organization (store name, currency, receipt
/// footer, ...; DB §3.1.7). Synced by key. Device-local keys live in
/// [DeviceSettings] since v8 (`AppDatabase.getSetting` routes by the scope of
/// docs/phase0/registries/settings_keys.json).
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// The organization (tenant) of this file (DB §3.1.1): one live row.
class Organizations extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 120)();

  /// ISO 3166-1 alpha-2: UZ, KG, KZ, TJ, RU.
  TextColumn get countryCode => text().withDefault(const Constant('UZ'))();

  /// ISO 4217; fixed after the first money document (D-004).
  TextColumn get baseCurrencyCode => text()();
  TextColumn get businessProfile => text().withDefault(const Constant('general'))();

  /// ru | uz | ky | en (D-024): language of documents.
  TextColumn get defaultLocale => text().withDefault(const Constant('ru'))();

  /// IANA time zone (Asia/Tashkent ...).
  TextColumn get timezone => text()();

  /// test | production (D-026); never changes.
  TextColumn get environment => text().withDefault(const Constant('production'))();
  BoolColumn get isDemo => boolean().withDefault(const Constant(false))();
  TextColumn get phone => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get logoPath => text().nullable()();
  DateTimeColumn get onboardingCompletedAt => dateTime().nullable()();

  /// The primary owner (SUBSCRIPTION_LOGIC §1.2). Required by the service;
  /// physically nullable (a file without users).
  TextColumn get primaryOwnerUserId => text().nullable().references(Users, #id)();

  /// Epoch of the PIN pepper (SA ПР-116, E6); 1 until then (E5_SCHEMA_FREEZE Р-8).
  IntColumn get pinKeyEpoch => integer().withDefault(const Constant(1))();
}

/// Tax regimes of a legal entity (DB §3.1.2, CANON §21, LEG-10 (a); Р-13).
/// The v7 -> v8 migration writes [vatGeneral] or [turnoverTax] only.
abstract final class TaxRegimes {
  static const vatGeneral = 'vat_general';
  static const vatTurnover = 'vat_turnover';
  static const turnoverTax = 'turnover_tax';
  static const kgVatSalesTax = 'kg_vat_sales_tax';
  static const kzVat = 'kz_vat';
  static const exempt = 'exempt';
  static const kgSingleTax = 'kg_single_tax';
  static const kgSalesTaxOnly = 'kg_sales_tax_only';
  static const kzSimplified = 'kz_simplified';

  static const all = [
    vatGeneral, vatTurnover, turnoverTax, kgVatSalesTax, kzVat, exempt, kgSingleTax, kgSalesTaxOnly, kzSimplified, //
  ];
}

/// Legal entities / sole proprietors (DB §3.1.2).
class LegalEntities extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get shortName => text().nullable()();

  /// llc | sole_proprietor | jsc | other
  TextColumn get kind => text().withDefault(const Constant('llc'))();

  /// Taxpayer number: digits only, 9-14.
  TextColumn get tin => text().nullable()();

  /// [TaxRegimes].
  TextColumn get taxRegime => text().withDefault(const Constant('vat_general'))();
  RealColumn get turnoverTaxPercent => real().nullable()();
  RealColumn get salesTaxCashPercent => real().nullable()();
  RealColumn get salesTaxNoncashPercent => real().nullable()();

  /// net_revenue | net_revenue_and_other_income
  TextColumn get turnoverTaxBase => text().withDefault(const Constant('net_revenue'))();

  /// gross_inclusive | gross_exclusive (vat_turnover only)
  TextColumn get vatTurnoverBase => text().nullable()();

  /// month | quarter
  TextColumn get taxPeriod => text().withDefault(const Constant('month'))();
  BoolColumn get vatPayer => boolean().withDefault(const Constant(true))();
  TextColumn get vatRegistrationCode => text().nullable()();
  TextColumn get legalAddress => text().nullable()();
  TextColumn get bankName => text().nullable()();
  TextColumn get bankMfo => text().nullable()();
  TextColumn get bankAccount => text().nullable()();
  TextColumn get directorName => text().nullable()();
  TextColumn get accountantName => text().nullable()();

  /// didox | faktura_uz | other
  TextColumn get esfOperator => text().nullable()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  /// manual | over_limit
  TextColumn get inactiveReason => text().nullable()();

  /// When the owner confirmed the tax regime (a migrated regime is derived
  /// from the v7 VAT rate until then, РВ-18 (3)).
  DateTimeColumn get taxRegimeConfirmedAt => dateTime().nullable()();
}

/// Branches / points of sale (DB §3.1.3).
class Branches extends Table with SyncColumns {
  TextColumn get legalEntityId => text().references(LegalEntities, #id)();
  TextColumn get name => text().withLength(min: 1, max: 120)();

  /// `^[A-Z0-9]{2,6}$`, unique in the organization (`MAIN` after migration).
  TextColumn get code => text()();

  /// store | warehouse | office
  TextColumn get kind => text().withDefault(const Constant('store'))();
  TextColumn get receiptName => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get timezone => text()();

  /// Soft reference to warehouses (no FK: branches <-> warehouses would be a
  /// cycle, DB §1.12 п. 2a).
  TextColumn get defaultWarehouseId => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get inactiveReason => text().nullable()();

  /// Price list of the branch (DB §3.1.3; E5 G3); NULL: the default list.
  TextColumn get priceListId => text().nullable().references(PriceLists, #id)();
}

/// Warehouses (DB §3.1.4). `branch_id` is NULL only for the transit warehouse.
class Warehouses extends Table with SyncColumns {
  TextColumn get branchId => text().nullable().references(Branches, #id)();

  /// `^[A-Z0-9-]{1,12}$`, unique in the organization.
  TextColumn get code => text()();
  TextColumn get name => text().withLength(min: 1, max: 120)();

  /// sales_floor | storage | central | transit | defect
  TextColumn get type => text().withDefault(const Constant('sales_floor'))();
  BoolColumn get isSellable => boolean().withDefault(const Constant(true))();

  /// NULL: inherit the branch / organization setting.
  BoolColumn get allowNegativeStock => boolean().nullable()();
  TextColumn get address => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get inactiveReason => text().nullable()();
}

/// Physical cash registers / terminals (DB §3.1.5). The tenancy columns are
/// added by `ALTER TABLE ADD COLUMN` on a v7 file, so the required ones are
/// physically nullable (DB §1.12 п. 2b; the service and I-M11 enforce them).
class Registers extends Table with SyncColumns {
  TextColumn get name => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get branchId => text().nullable().references(Branches, #id)();

  /// `^[A-Z]{1,3}$`: the register's code (reserved by the cloud).
  TextColumn get code => text().nullable()();
  TextColumn get warehouseId => text().nullable().references(Warehouses, #id)();

  /// Soft reference to the `cash_register` finance account (part 2).
  TextColumn get cashAccountId => text().nullable()();

  /// none | provider
  TextColumn get fiscalMode => text().withDefault(const Constant('none'))();
  TextColumn get inactiveReason => text().nullable()();

  /// Price list of the register (DB §3.1.5, Р-39; E5 G3): the default retail
  /// list after the migration and for new registers.
  TextColumn get priceListId => text().nullable().references(PriceLists, #id)();
}

/// Installations of the app in the organization (DB §3.1.6).
class Devices extends Table with SyncColumns {
  /// Numbering series (`device_code`): `^[A-Z]{1,4}$`.
  TextColumn get code => text()();
  TextColumn get name => text()();

  /// pos | backoffice | owner_mobile
  TextColumn get kind => text().withDefault(const Constant('pos'))();

  /// windows | android | ios | macos | linux
  TextColumn get platform => text()();
  TextColumn get registerId => text().nullable().references(Registers, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();

  /// active | blocked | retired
  TextColumn get status => text().withDefault(const Constant('active'))();
  TextColumn get appVersion => text().nullable()();
  IntColumn get schemaVersion => integer().withDefault(const Constant(8))();
  DateTimeColumn get boundAt => dateTime().nullable()();
  TextColumn get boundBy => text().nullable().references(Users, #id)();
  DateTimeColumn get retiredAt => dateTime().nullable()();

  /// Why the device was revoked (E6).
  TextColumn get revokeReason => text().nullable()();
  BoolColumn get wipeOnRevoke => boolean().withDefault(const Constant(false))();
}

/// Branch overrides of organization settings (DB §3.1.7):
/// `id = naturalId('branch_setting', branch_id, key)`.
@DataClassName('BranchSetting')
class BranchSettings extends Table with SyncColumns {
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get key => text()();
  TextColumn get value => text()();
}

/// Settings of this device x organization (DB §3.1.7). Local (no triggers).
@DataClassName('DeviceSetting')
class DeviceSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  @override
  Set<Column<Object>> get primaryKey => {key};
}
