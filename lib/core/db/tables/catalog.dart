// Catalog (DATABASE_SCHEMA part 1 §3.3; M04, M05).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
// E5 G3: categories in their final v8 shape (one rebuild in M4); the new
// catalog tables (units, brands, variants, characteristics, packages,
// barcodes, price lists and the price register, revaluations, kits, label
// templates); `products` gets its new v8 columns by ADD COLUMN and keeps the
// eight v7 columns (`sku`, `barcode`, `price`, `wholesale_price`,
// `supplier_id` written as mirrors of the v8 rows; `stock_qty`, `cost_price`,
// `min_stock` untouched) until the one rebuild of G4 (E5_SCHEMA_FREEZE rule
// «Правило пересборки»). `catalog_fts` is a virtual FTS5 table created by SQL
// when the build has FTS5 (lib/core/db/catalog_store.dart; DB §3.3.16, Р-12).
import 'package:drift/drift.dart';

import 'access.dart';
import 'common.dart';
import 'tenancy.dart';

/// Category tree (DB §3.3.1).
class Categories extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 120)();
  TextColumn get parentId => text().nullable().references(Categories, #id)();
  IntColumn get color => integer().withDefault(const Constant(0xFF4F46E5))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  /// Goods of the category are not returnable in proper quality (R6 C1.6).
  BoolColumn get nonReturnable => boolean().withDefault(const Constant(false))();
  TextColumn get ikpuCodeDefault => text().nullable()();
}

/// Brands / manufacturers (DB §3.3.2).
class Brands extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 120)();

  /// `norm(name)` (dp_norm); unique among live rows.
  TextColumn get nameKey => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get note => text().nullable()();
}

/// Units of measure (DB §3.3.3): `id` is the unit code (`pcs`, `kg` …).
@DataClassName('UnitRow')
class Units extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 30)();

  /// count | weight | volume | length | area | time
  TextColumn get kind => text().withDefault(const Constant('count'))();
  BoolColumn get isFractional => boolean().withDefault(const Constant(false))();
  IntColumn get decimals => integer().withDefault(const Constant(0))();
  TextColumn get baseUnitId => text().nullable().references(Units, #id)();
  RealColumn get factorToBase => real().nullable()();
  TextColumn get fiscalUnitCode => text().nullable()();
  BoolColumn get isSystem => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

/// unit: a code of [Units] (pcs | kg | g | l | m | pack …).
///
/// v8 (DB §3.3.4): the sellable unit is the variant ([ProductVariants]); the
/// columns `sku`, `barcode`, `price`, `wholesale_price`, `supplier_id` are
/// written as mirrors of the variant, barcode, price register and supplier
/// rows until the rebuild of E5 G4; nothing reads them.
class Products extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get sku => text().nullable()();
  TextColumn get barcode => text().nullable()();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  TextColumn get unit => text().withDefault(const Constant('pcs'))();
  IntColumn get price => integer()(); // mirror of the retail price list
  IntColumn get costPrice => integer().withDefault(const Constant(0))(); // last/avg purchase cost
  IntColumn get wholesalePrice => integer().nullable()(); // mirror of the wholesale price list
  RealColumn get vatPercent => real().withDefault(const Constant(0))();
  BoolColumn get trackStock => boolean().withDefault(const Constant(true))();
  BoolColumn get allowNegativeStock => boolean().withDefault(const Constant(false))();
  RealColumn get stockQty => real().withDefault(const Constant(0))();
  RealColumn get minStock => real().withDefault(const Constant(0))();
  IntColumn get warrantyMonths => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  TextColumn get description => text().nullable()();
  TextColumn get supplierId => text().nullable()(); // mirror of the default product_suppliers row

  // v8 columns (ADD COLUMN in M4; DB §3.3.4, §1.12 п. 2b)
  TextColumn get brandId => text().nullable().references(Brands, #id)();

  /// goods | service | kit
  TextColumn get type => text().withDefault(const Constant('goods'))();

  /// standard | zero_rated | exempt
  TextColumn get vatMode => text().withDefault(const Constant('standard'))();

  /// none | serial | batch
  TextColumn get tracking => text().withDefault(const Constant('none'))();

  /// none | datamatrix
  TextColumn get marking => text().withDefault(const Constant('none'))();
  TextColumn get markingGroup => text().nullable()();
  TextColumn get ikpuCode => text().nullable()();
  BoolColumn get isWeighted => boolean().withDefault(const Constant(false))();
  BoolColumn get ageRestricted => boolean().withDefault(const Constant(false))();

  /// NULL: as the category.
  BoolColumn get nonReturnable => boolean().nullable()();
  TextColumn get imagePath => text().nullable()();
}

/// Variants / SKUs (DB §3.3.5): the default variant has `id = products.id`.
class ProductVariants extends Table with SyncColumns {
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get sku => text().nullable()();
  TextColumn get nameSuffix => text().nullable()();
  TextColumn get comboKey => text().withDefault(const Constant(''))();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  TextColumn get ikpuCode => text().nullable()();
  TextColumn get packageCode => text().nullable()();
  IntColumn get pluCode => integer().nullable()();
  RealColumn get minStock => real().withDefault(const Constant(0))();

  /// stat: cost of the last receipt (minor units, base currency).
  IntColumn get lastCost => integer().withDefault(const Constant(0))();
  DateTimeColumn get lastReceiptAt => dateTime().nullable()();
  TextColumn get imagePath => text().nullable()();
}

/// Characteristics (DB §3.3.6).
@DataClassName('AttributeRow')
class Attributes extends Table with SyncColumns {
  TextColumn get code => text()();
  TextColumn get name => text().withLength(min: 1, max: 60)();

  /// select | color | size | number | text
  TextColumn get kind => text().withDefault(const Constant('select'))();
  TextColumn get unitLabel => text().nullable()();
  BoolColumn get isVariantAxis => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

class AttributeValues extends Table with SyncColumns {
  TextColumn get attributeId => text().references(Attributes, #id)();
  TextColumn get value => text().withLength(min: 1, max: 60)();
  TextColumn get valueKey => text()();
  TextColumn get colorHex => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

class AttributeValueSets extends Table with SyncColumns {
  TextColumn get attributeId => text().references(Attributes, #id)();
  TextColumn get name => text()();
  TextColumn get valueIdsJson => text()();
  TextColumn get businessProfile => text().nullable()();
  BoolColumn get isSystem => boolean().withDefault(const Constant(false))();
}

/// Matrix axes of a product (DB §3.3.7).
@DataClassName('ProductAxis')
class ProductAxes extends Table with SyncColumns {
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get attributeId => text().references(Attributes, #id)();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

class VariantAttributeValues extends Table with SyncColumns {
  TextColumn get variantId => text().references(ProductVariants, #id)();
  TextColumn get attributeId => text().references(Attributes, #id)();
  TextColumn get attributeValueId => text().references(AttributeValues, #id)();
}

class ProductAttributeValues extends Table with SyncColumns {
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get attributeId => text().references(Attributes, #id)();
  TextColumn get attributeValueId => text().nullable().references(AttributeValues, #id)();
  TextColumn get valueText => text().nullable()();
  RealColumn get valueNumber => real().nullable()();
}

/// Packages and purchase / sale units (DB §3.3.8).
class UnitConversions extends Table with SyncColumns {
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get variantId => text().nullable().references(ProductVariants, #id)();
  TextColumn get unitId => text().references(Units, #id)();
  RealColumn get factor => real()();
  BoolColumn get isPurchaseDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isSaleDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get saleAllowed => boolean().withDefault(const Constant(true))();
  BoolColumn get purchaseAllowed => boolean().withDefault(const Constant(true))();
  TextColumn get packageCode => text().nullable()();
}

/// Barcodes (DB §3.3.9; M05).
@DataClassName('BarcodeRow')
class Barcodes extends Table with SyncColumns {
  TextColumn get variantId => text().references(ProductVariants, #id)();
  TextColumn get code => text().withLength(min: 1, max: 64)();

  /// ean13 | ean8 | upca | upce | code128 | code39 | itf14 | gs1_128 | qr | other
  TextColumn get symbology => text().withDefault(const Constant('ean13'))();

  /// manufacturer | internal | package | supplier | legacy_internal
  TextColumn get kind => text().withDefault(const Constant('manufacturer'))();
  TextColumn get unitConversionId => text().nullable().references(UnitConversions, #id)();
  RealColumn get qtyFactor => real().withDefault(const Constant(1))();
  BoolColumn get isPrimary => boolean().withDefault(const Constant(false))();

  /// manual | generated | import | migration
  TextColumn get source => text().withDefault(const Constant('manual'))();
}

/// Price lists (DB §3.3.10).
class PriceLists extends Table with SyncColumns {
  TextColumn get code => text()();
  TextColumn get name => text().withLength(min: 1, max: 80)();

  /// retail | wholesale | vip | branch | custom
  TextColumn get kind => text().withDefault(const Constant('retail'))();
  TextColumn get currencyCode => text()();
  BoolColumn get includesVat => boolean().withDefault(const Constant(true))();
  TextColumn get basePriceListId => text().nullable().references(PriceLists, #id)();
  RealColumn get baseMarkupPercent => real().nullable()();
  IntColumn get roundingStep => integer().withDefault(const Constant(0))();

  /// none | nearest | up | down
  TextColumn get roundingMode => text().withDefault(const Constant('none'))();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  TextColumn get note => text().nullable()();
}

/// The price register (DB §3.3.11, append-only): the current price of a key
/// (list, variant, unit, min_qty) is the row with the greatest `valid_from`
/// in force, then (`created_at`, `id`).
class PriceListItems extends Table with SyncColumns {
  TextColumn get priceListId => text().references(PriceLists, #id)();
  TextColumn get variantId => text().references(ProductVariants, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get unitId => text().nullable().references(Units, #id)();
  RealColumn get minQty => real().withDefault(const Constant(0))();

  /// Minor units of [currencyCode]; NULL: the price is removed from the list.
  IntColumn get price => integer().nullable()();
  TextColumn get currencyCode => text()();
  DateTimeColumn get validFrom => dateTime()();

  /// price_revaluations | goods_receipts | migration | products (a card edit).
  TextColumn get docType => text().nullable()();
  TextColumn get docId => text().nullable()();
  TextColumn get docLineId => text().nullable()();
  IntColumn get lineNo => integer().nullable()();
  DateTimeColumn get effectDate => dateTime()();

  /// `YYYY-MM-DD` in the time zone of the organization.
  TextColumn get businessDate => text()();
  TextColumn get userId => text().nullable()();
}

/// Cache of the current prices (DB §3.3.12; local, recomputed).
@DataClassName('PriceListCurrentRow')
class PriceListCurrent extends Table {
  TextColumn get priceListId => text()();
  TextColumn get variantId => text()();

  /// `ifnull(unit_id, '')`.
  TextColumn get unitKey => text().withDefault(const Constant(''))();
  RealColumn get minQty => real()();
  IntColumn get price => integer().nullable()();
  TextColumn get currencyCode => text()();
  DateTimeColumn get validFrom => dateTime()();
  TextColumn get priceListItemId => text()();
  DateTimeColumn get nextValidFrom => dateTime().nullable()();
  DateTimeColumn get recomputedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {priceListId, variantId, unitKey, minQty};
}

/// Revaluation documents (DB §3.3.13; set H).
class PriceRevaluations extends Table with SyncColumns {
  IntColumn get number => integer()();
  TextColumn get deviceCode => text().nullable()();
  TextColumn get registerId => text().nullable().references(Registers, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  DateTimeColumn get docDate => dateTime()();
  TextColumn get businessDate => text()();

  /// draft | posted | reversed | cancelled
  TextColumn get status => text().withDefault(const Constant('draft'))();
  DateTimeColumn get postedAt => dateTime().nullable()();
  TextColumn get postedBy => text().nullable().references(Users, #id)();
  TextColumn get createdBy => text().nullable().references(Users, #id)();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get replacesDocId => text().nullable()();
  TextColumn get sourceDocType => text().nullable()();
  TextColumn get sourceDocId => text().nullable()();
  TextColumn get approvalRequestId => text().nullable().references(ApprovalRequests, #id)();
  TextColumn get currencyCode => text()();
  IntColumn get rateE9 => integer().withDefault(const Constant(1000000000))();
  TextColumn get linesRev => text().nullable()();
  TextColumn get note => text().nullable()();
  TextColumn get priceListId => text().nullable().references(PriceLists, #id)();
  DateTimeColumn get effectiveAt => dateTime()();

  /// supplier_price | markdown | expiry_markdown | promo | market | correction
  /// | import | quick_edit | other
  TextColumn get reasonCode => text().withDefault(const Constant('market'))();

  /// none | pending | printed
  TextColumn get labelsStatus => text().withDefault(const Constant('pending'))();
}

class PriceRevaluationItems extends Table with SyncColumns {
  TextColumn get revaluationId => text().references(PriceRevaluations, #id)();
  IntColumn get lineNo => integer()();
  TextColumn get linesRev => text().nullable()();
  TextColumn get priceListId => text().references(PriceLists, #id)();
  TextColumn get variantId => text().references(ProductVariants, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get unitId => text().nullable().references(Units, #id)();
  RealColumn get minQty => real().withDefault(const Constant(0))();
  IntColumn get oldPrice => integer().nullable()();
  IntColumn get newPrice => integer().nullable()();
  BoolColumn get remove => boolean().withDefault(const Constant(false))();
  TextColumn get currencyCode => text()();
  RealColumn get changePercent => real().nullable()();
  IntColumn get labelsQty => integer().withDefault(const Constant(0))();
  TextColumn get note => text().nullable()();
}

/// Kit composition (DB §3.3.14).
class KitComponents extends Table with SyncColumns {
  TextColumn get kitVariantId => text().references(ProductVariants, #id)();
  TextColumn get componentVariantId => text().references(ProductVariants, #id)();
  RealColumn get qty => real()();
  RealColumn get priceSharePercent => real().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Label and price tag templates (DB §3.3.15; M05).
class LabelTemplates extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 80)();

  /// price_tag | shelf_label | barcode_label | weight_label
  TextColumn get kind => text().withDefault(const Constant('price_tag'))();

  /// pdf_a4 | tspl | zpl
  TextColumn get output => text().withDefault(const Constant('pdf_a4'))();
  RealColumn get widthMm => real()();
  RealColumn get heightMm => real()();
  IntColumn get gridCols => integer().nullable()();
  IntColumn get gridRows => integer().nullable()();
  RealColumn get gapMm => real().nullable()();
  IntColumn get dpi => integer().nullable()();
  TextColumn get layoutJson => text()();
  TextColumn get barcodeSymbology => text().nullable()();
  BoolColumn get isSystem => boolean().withDefault(const Constant(false))();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}
