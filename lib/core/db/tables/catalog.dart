// Catalog (DATABASE_SCHEMA part 1 §3.3; M04, M05).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
import 'package:drift/drift.dart';

import 'common.dart';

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
