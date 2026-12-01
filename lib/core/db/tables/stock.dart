// Stock (DATABASE_SCHEMA part 1 §3.4; M06).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
import 'package:drift/drift.dart';

import 'common.dart';
import 'catalog.dart';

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
