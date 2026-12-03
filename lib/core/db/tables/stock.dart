// Stock (DATABASE_SCHEMA part 1 §3.4, App. Б.1; M06, M05, M15).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
// E5 G4: `stock_movements` in its final v8 shape (one rebuild in M5: the set
// E, warehouse, branch, variant, batch, serial unit, `cost_amount`,
// `cost_estimated`, `reason_code`; `ref_type` / `ref_id` dropped after their
// copy to `doc_type` / `doc_id`); the cache `stock_balances` replaces
// `products.stock_qty`; the other tables of §3.4 are created empty (their
// writers come with Э7+), `cost_adjustments` holds the migration's
// «Начальная стоимость запасов» document. E5 G5: `inventory_counts` /
// `_items` get their v8 columns by ADD COLUMN; the counting journal
// `inventory_count_entries`, the zones and the `write_offs` documents.
import 'package:drift/drift.dart';

import 'access.dart';
import 'catalog.dart';
import 'common.dart';
import 'purchasing.dart';
import 'tenancy.dart';

/// The columns of a document header (DB §1.7, set H).
mixin DocHeaderColumns on Table {
  IntColumn get number => integer()();
  TextColumn get deviceCode => text().nullable()();
  TextColumn get registerId => text().nullable().references(Registers, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  DateTimeColumn get docDate => dateTime()();
  TextColumn get businessDate => text()();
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
}

/// The stock journal (DB §3.4.1): one row per effect, never changed.
///
/// type: receipt | receipt_reversal | sale | sale_void | return |
/// supplier_return | supplier_return_reversal | transfer_out | transfer_in |
/// transfer_surplus | transfer_loss | transfer_reversal | writeoff |
/// writeoff_reversal | inventory | inventory_reversal | cost_adjustment |
/// cost_adjustment_reversal | adjustment | return_void | warranty_in
/// (`adjustment`: the manual corrections of v7 and the migration's
/// `stock_fix`)
class StockMovements extends Table with SyncColumns {
  /// Document table of the effect; `legacy_manual` / `sync_opening` for the
  /// v7 rows without a document (DB §3.4.1 «Перенос legacy‑строк v7»).
  TextColumn get docType => text()();
  TextColumn get docId => text().nullable()();
  TextColumn get docLineId => text().nullable()();
  IntColumn get lineNo => integer().nullable()();
  DateTimeColumn get effectDate => dateTime()();
  TextColumn get businessDate => text()();
  TextColumn get type => text()();
  TextColumn get warehouseId => text().references(Warehouses, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get variantId => text().references(ProductVariants, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get batchId => text().nullable().references(Batches, #id)();
  TextColumn get serialUnitId => text().nullable().references(SerialUnits, #id)();
  RealColumn get qty => real()(); // signed delta, base unit
  RealColumn get qtyAfter => real()();

  /// For display: `round(|cost_amount| / |qty|)`.
  IntColumn get unitCost => integer().withDefault(const Constant(0))();

  /// Signed change of the stock value (base currency, minor units): the only
  /// value that counts (DB §3.4.1, INV §2).
  IntColumn get costAmount => integer().withDefault(const Constant(0))();
  BoolColumn get costEstimated => boolean().withDefault(const Constant(false))();
  TextColumn get reasonCode => text().nullable()();
  TextColumn get reason => text().nullable()();
  TextColumn get userId => text().nullable()();
}

/// Cache of the stock per (warehouse, variant, batch) (DB §3.4.2; local).
class StockBalances extends Table {
  TextColumn get warehouseId => text()();
  TextColumn get variantId => text()();

  /// `batch_id` or `''`.
  TextColumn get batchKey => text().withDefault(const Constant(''))();
  TextColumn get productId => text()();
  RealColumn get qtyOnHand => real().withDefault(const Constant(0))();
  RealColumn get qtyReserved => real().withDefault(const Constant(0))();
  IntColumn get value => integer().withDefault(const Constant(0))();
  IntColumn get avgCost => integer().withDefault(const Constant(0))();
  IntColumn get lastReceiptCost => integer().nullable()();
  DateTimeColumn get lastMovementAt => dateTime().nullable()();
  DateTimeColumn get recomputedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {warehouseId, variantId, batchKey};
}

/// Snapshots of the stock of warehouses this device does not receive (DB
/// §3.4.3; local, empty until E6).
class StockBalanceSnapshots extends Table {
  TextColumn get warehouseId => text()();
  TextColumn get variantId => text()();
  RealColumn get qtyOnHand => real().withDefault(const Constant(0))();
  RealColumn get qtyReserved => real().withDefault(const Constant(0))();
  DateTimeColumn get asOf => dateTime()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {warehouseId, variantId};
}

/// Stock norms per warehouse (DB §3.4.4).
class StockNorms extends Table with SyncColumns {
  TextColumn get warehouseId => text().references(Warehouses, #id)();
  TextColumn get variantId => text().references(ProductVariants, #id)();
  RealColumn get minQty => real().withDefault(const Constant(0))();
  RealColumn get maxQty => real().nullable()();
  RealColumn get reorderQty => real().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

/// Batches (DB §3.4.5).
class Batches extends Table with SyncColumns {
  TextColumn get variantId => text().references(ProductVariants, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get batchNo => text().withLength(min: 1, max: 60)();
  TextColumn get expiryDate => text().nullable()();
  TextColumn get manufacturedDate => text().nullable()();
  IntColumn get unitCost => integer().withDefault(const Constant(0))();
  TextColumn get supplierId => text().nullable().references(Suppliers, #id)();
  TextColumn get firstReceiptDocId => text().nullable()();

  /// active | blocked | recalled
  TextColumn get status => text().withDefault(const Constant('active'))();
  TextColumn get note => text().nullable()();
}

/// Serial units / IMEI (DB §3.4.6).
class SerialUnits extends Table with SyncColumns {
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get variantId => text().references(ProductVariants, #id)();
  TextColumn get serialNo => text().withLength(min: 1, max: 64)();
  TextColumn get serialNo2 => text().named('serial_no_2').nullable()();
  TextColumn get serialNoPrev => text().nullable()();
  TextColumn get serialKey => text()();
  TextColumn get serialKey2 => text().named('serial_key_2').nullable()();
  TextColumn get serialKeyPrev => text().nullable()();

  /// imei | serial | other
  TextColumn get serialKind => text().withDefault(const Constant('serial'))();
  IntColumn get unitCost => integer().withDefault(const Constant(0))();
  TextColumn get firstReceiptDocId => text().nullable()();
  BoolColumn get isBlocked => boolean().withDefault(const Constant(false))();
  TextColumn get note => text().nullable()();

  /// cache: in_stock | reserved | in_transit | defective | sold |
  /// returned_to_supplier | written_off | receipt_reversed | unknown
  TextColumn get status => text().withDefault(const Constant('unknown'))();
  TextColumn get warehouseId => text().nullable().references(Warehouses, #id)();
  TextColumn get lastDocType => text().nullable()();
  TextColumn get lastDocId => text().nullable()();
  DateTimeColumn get lastMovedAt => dateTime().nullable()();
}

/// DataMatrix marking codes (DB §3.4.7).
class MarkingCodes extends Table with SyncColumns {
  TextColumn get codeRaw => text()();
  TextColumn get gtin => text().withLength(min: 14, max: 14)();
  TextColumn get serial => text()();
  TextColumn get cryptoTail => text().nullable()();

  /// unit | group | transport
  TextColumn get kind => text().withDefault(const Constant('unit'))();
  TextColumn get parentId => text().nullable().references(MarkingCodes, #id)();
  TextColumn get productId => text().nullable().references(Products, #id)();
  TextColumn get variantId => text().nullable().references(ProductVariants, #id)();
  TextColumn get batchId => text().nullable().references(Batches, #id)();
  TextColumn get expiryDate => text().nullable()();

  /// cache: unknown | in_stock | in_transit | sold | written_off |
  /// returned_to_supplier
  TextColumn get status => text().withDefault(const Constant('unknown'))();
  TextColumn get warehouseId => text().nullable().references(Warehouses, #id)();
  DateTimeColumn get lastEventAt => dateTime().nullable()();
  DateTimeColumn get lastCheckAt => dateTime().nullable()();
  TextColumn get lastCheckResult => text().nullable()();
  TextColumn get lastCheckRef => text().nullable()();
}

/// Events of a marking code (DB §3.4.7): one row per effect.
class MarkingCodeEvents extends Table with SyncColumns {
  TextColumn get docType => text()();
  TextColumn get docId => text().nullable()();
  TextColumn get docLineId => text().nullable()();
  IntColumn get lineNo => integer().nullable()();
  DateTimeColumn get effectDate => dateTime()();
  TextColumn get businessDate => text()();
  TextColumn get markingCodeId => text().references(MarkingCodes, #id)();

  /// received | sold | customer_returned | written_off | transferred_out |
  /// transferred_in | returned_to_supplier | reversed
  TextColumn get event => text()();
  TextColumn get reversedEventId => text().nullable()();
  TextColumn get warehouseId => text().references(Warehouses, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get externalRef => text().nullable()();
}

/// Units (serials, marking codes) in document lines (DB §3.4.8).
class DocumentLineUnits extends Table with SyncColumns {
  TextColumn get docType => text()();
  TextColumn get docId => text()();
  TextColumn get docLineId => text()();
  TextColumn get serialUnitId => text().nullable().references(SerialUnits, #id)();
  TextColumn get markingCodeId => text().nullable().references(MarkingCodes, #id)();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// received | lost | returned | late_received (transfer lines only)
  TextColumn get recvState => text().nullable()();
}

/// Reservations (DB §3.4.9).
class StockReservations extends Table with SyncColumns {
  TextColumn get warehouseId => text().references(Warehouses, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get variantId => text().references(ProductVariants, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get batchId => text().nullable().references(Batches, #id)();
  TextColumn get serialUnitId => text().nullable().references(SerialUnits, #id)();
  RealColumn get qty => real()();
  TextColumn get sourceDocType => text()();
  TextColumn get sourceDocId => text().nullable()();
  TextColumn get sourceLineId => text().nullable()();

  /// active | fulfilled | released | expired
  TextColumn get status => text().withDefault(const Constant('active'))();
  DateTimeColumn get expiresAt => dateTime().nullable()();
  DateTimeColumn get closedAt => dateTime().nullable()();
  TextColumn get closedDocType => text().nullable()();
  TextColumn get closedDocId => text().nullable()();
  TextColumn get reason => text().nullable()();
  TextColumn get userId => text().nullable()();
}

/// Transfers between warehouses (DB §3.4.10; set H).
///
/// status: draft | shipped | partially_received | received | cancelled |
/// reversed | posted (antipode only)
class StockTransfers extends Table with SyncColumns, DocHeaderColumns {
  TextColumn get fromWarehouseId => text().references(Warehouses, #id)();
  TextColumn get toWarehouseId => text().references(Warehouses, #id)();
  TextColumn get fromBranchId => text().nullable().references(Branches, #id)();
  TextColumn get toBranchId => text().nullable().references(Branches, #id)();
  TextColumn get transitWarehouseId => text().references(Warehouses, #id)();
  BoolColumn get reserveOnDraft => boolean().withDefault(const Constant(false))();
  DateTimeColumn get expectedAt => dateTime().nullable()();
  DateTimeColumn get shippedAt => dateTime().nullable()();
  TextColumn get shippedBy => text().nullable()();
  DateTimeColumn get receivedAt => dateTime().nullable()();
  TextColumn get receivedBy => text().nullable()();

  /// none | open | resolved
  TextColumn get discrepancyStatus => text().withDefault(const Constant('none'))();
  DateTimeColumn get resolvedAt => dateTime().nullable()();
  TextColumn get resolvedBy => text().nullable()();
  IntColumn get totalCost => integer().withDefault(const Constant(0))();
  TextColumn get carrier => text().nullable()();
}

/// Lines of a transfer (DB §3.4.10).
class StockTransferItems extends Table with SyncColumns {
  TextColumn get transferId => text().references(StockTransfers, #id)();
  IntColumn get lineNo => integer()();
  TextColumn get linesRev => text().nullable()();
  TextColumn get variantId => text().references(ProductVariants, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get batchId => text().nullable().references(Batches, #id)();
  TextColumn get unitId => text().nullable().references(Units, #id)();
  RealColumn get unitFactor => real().withDefault(const Constant(1))();
  RealColumn get qtyRequested => real()();
  RealColumn get qtyShipped => real().nullable()();
  RealColumn get qtyReceived => real().nullable()();
  RealColumn get qtyLost => real().withDefault(const Constant(0))();
  RealColumn get qtyReturned => real().withDefault(const Constant(0))();
  RealColumn get qtyLateReceived => real().withDefault(const Constant(0))();
  IntColumn get unitCost => integer().withDefault(const Constant(0))();
  IntColumn get costAmount => integer().withDefault(const Constant(0))();
  TextColumn get note => text().nullable()();

  /// write_off | employee | carrier_claim
  TextColumn get lossResolution => text().nullable()();
  TextColumn get liableUserId => text().nullable().references(Users, #id)();
  TextColumn get discrepancyNote => text().nullable()();
}

/// Steps of multi-step documents (App. Б.1; insert only):
/// `id = naturalId('doc_step', doc_type, doc_id, step_id)`.
class DocumentSteps extends Table with SyncColumns {
  TextColumn get docType => text()();
  TextColumn get docId => text()();

  /// receive | resolve | close …
  TextColumn get step => text()();

  /// UUID v7 of a repeatable step; the step name of a one-time step.
  TextColumn get stepId => text()();
  DateTimeColumn get stepAt => dateTime()();
  TextColumn get businessDate => text()();
  TextColumn get actorId => text().references(Users, #id)();
  TextColumn get deviceId => text()();
  TextColumn get payloadJson => text().nullable()();
}

/// Cost adjustments (DB §3.4.13; set H; M15). The migration writes the
/// «Начальная стоимость запасов» document (`migration_opening`, number 0).
/// `finance_account_id` and `offset_gl_account_id` come with their tables
/// (E5 G6, ADD COLUMN).
///
/// status: draft | posted | reversed | cancelled
class CostAdjustments extends Table with SyncColumns, DocHeaderColumns {
  /// manual | landed_cost | supplier_price_correction | estimate_confirm |
  /// migration_opening | other
  TextColumn get reasonCode => text().withDefault(const Constant('manual'))();
  TextColumn get supplierId => text().nullable().references(Suppliers, #id)();
  IntColumn get grossAmount => integer().withDefault(const Constant(0))();
  IntColumn get vatAmount => integer().withDefault(const Constant(0))();

  /// recoverable | included_in_cost
  TextColumn get inputVatMode => text().withDefault(const Constant('included_in_cost'))();
  IntColumn get grossBase => integer().withDefault(const Constant(0))();
  IntColumn get vatBase => integer().withDefault(const Constant(0))();
  TextColumn get warehouseId => text().nullable().references(Warehouses, #id)();
  IntColumn get totalAmount => integer().withDefault(const Constant(0))();
}

/// Lines of a cost adjustment (DB §3.4.13).
class CostAdjustmentItems extends Table with SyncColumns {
  TextColumn get costAdjustmentId => text().references(CostAdjustments, #id)();
  IntColumn get lineNo => integer()();
  TextColumn get linesRev => text().nullable()();
  TextColumn get warehouseId => text().references(Warehouses, #id)();
  TextColumn get variantId => text().references(ProductVariants, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get batchId => text().nullable().references(Batches, #id)();
  TextColumn get serialUnitId => text().nullable().references(SerialUnits, #id)();
  RealColumn get qtyBasis => real()();
  IntColumn get valueBefore => integer()();
  IntColumn get targetUnitCost => integer().nullable()();
  IntColumn get amount => integer()();
  IntColumn get expensedAmount => integer().withDefault(const Constant(0))();
  TextColumn get note => text().nullable()();
}

/// Inventory count (stocktake; DB §3.4.11). status: draft | pending_approval
/// | rejected | completed | cancelled | reversed (`completed` = posted, also
/// for the antipode, DB §1.8 ⚠). The v8 columns came by ADD COLUMN (E5 G5;
/// NN by the service, nullable for ADD COLUMN, DB §1.12 п. 2b).
class InventoryCounts extends Table with SyncColumns {
  IntColumn get number => integer()();
  /// Register code (`A`, `B`…) when sync is on, else null (D-025). Display: `docNo`.
  TextColumn get deviceCode => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('draft'))();
  TextColumn get userId => text().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get completedAt => dateTime().nullable()();

  // v8 (set H)
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get warehouseId => text().nullable().references(Warehouses, #id)();
  DateTimeColumn get docDate => dateTime().nullable()();
  TextColumn get businessDate => text().nullable()();
  TextColumn get postedBy => text().nullable().references(Users, #id)();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get approvalRequestId => text().nullable().references(ApprovalRequests, #id)();

  /// full | category | selected | zone
  TextColumn get scope => text().withDefault(const Constant('full'))();
  TextColumn get scopeJson => text().nullable()();
  BoolColumn get isBlind => boolean().withDefault(const Constant(false))();

  /// The moment of the `expected_qty` snapshot.
  DateTimeColumn get startedAt => dateTime().nullable()();
  TextColumn get liableUserId => text().nullable().references(Users, #id)();
  IntColumn get liableAmount => integer().withDefault(const Constant(0))();
  IntColumn get surplusAmount => integer().withDefault(const Constant(0))();
  IntColumn get shortageAmount => integer().withDefault(const Constant(0))();

  /// count | spot | fix
  TextColumn get kind => text().withDefault(const Constant('count'))();
  TextColumn get correctsCountId => text().nullable().references(InventoryCounts, #id)();

  /// `inventory_count_items` of the corrected count: a soft reference (a FK
  /// would make a cycle counts <-> items, DB §1.12 п. 2a).
  TextColumn get correctsItemId => text().nullable()();
}

/// Lines of a count (DB §3.4.11). `counted_qty` is the cache Σ
/// `inventory_count_entries.qty` (NULL: not counted).
class InventoryCountItems extends Table with SyncColumns {
  TextColumn get countId => text().references(InventoryCounts, #id)();
  TextColumn get productId => text().references(Products, #id)();
  RealColumn get expectedQty => real()();
  RealColumn get countedQty => real().nullable()();
  IntColumn get unitCost => integer().withDefault(const Constant(0))();

  // v8
  IntColumn get lineNo => integer().withDefault(const Constant(0))();
  TextColumn get variantId => text().nullable().references(ProductVariants, #id)();
  TextColumn get batchId => text().nullable().references(Batches, #id)();
  RealColumn get bookQtyAtCount => real().nullable()();
  DateTimeColumn get countedAt => dateTime().nullable()();
  RealColumn get diffQty => real().nullable()();
  IntColumn get diffAmount => integer().nullable()();

  /// none | required | done
  TextColumn get recountStatus => text().withDefault(const Constant('none'))();
  DateTimeColumn get recountStartedAt => dateTime().nullable()();
  RealColumn get postedCountedQty => real().nullable()();
  TextColumn get note => text().nullable()();
}

/// The journal of the counting (DB §3.4.11; insert only, random ids): a
/// signed increment of the counted quantity of a line.
class InventoryCountEntries extends Table with SyncColumns {
  TextColumn get countId => text().references(InventoryCounts, #id)();
  TextColumn get itemId => text().references(InventoryCountItems, #id)();
  RealColumn get qty => real()();
  TextColumn get zone => text().nullable()();
  TextColumn get deviceCode => text().nullable()();
  TextColumn get userId => text().nullable()();
  RealColumn get bookQtyAtEntry => real()();
}

/// «Zone counted» marks of a count (App. Б.1, INVENTORY §8.2; empty in E5):
/// `id = naturalId('count_zone', count_id, zone)`.
class InventoryCountZones extends Table with SyncColumns {
  TextColumn get countId => text().references(InventoryCounts, #id)();
  TextColumn get zone => text()();

  /// open | done
  TextColumn get status => text().withDefault(const Constant('open'))();
  TextColumn get doneBy => text().nullable()();
  DateTimeColumn get doneAt => dateTime().nullable()();
}

/// Write-offs (DB §3.4.12; set H). status: draft | pending_approval |
/// rejected | posted | reversed | cancelled. The write-offs of v7 stay
/// movements (`legacy_manual`).
class WriteOffs extends Table with SyncColumns, DocHeaderColumns {
  TextColumn get warehouseId => text().references(Warehouses, #id)();

  /// spoilage | expired | defect | theft | shortage | internal_use | sample |
  /// warranty_replacement | repair_parts | marking_blocked | other
  TextColumn get reasonCode => text()();
  TextColumn get liableUserId => text().nullable().references(Users, #id)();
  IntColumn get totalCost => integer().withDefault(const Constant(0))();
}

/// Lines of a write-off (DB §3.4.12).
class WriteOffItems extends Table with SyncColumns {
  TextColumn get writeOffId => text().references(WriteOffs, #id)();
  IntColumn get lineNo => integer()();
  TextColumn get linesRev => text().nullable()();
  TextColumn get variantId => text().references(ProductVariants, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get batchId => text().nullable().references(Batches, #id)();
  TextColumn get unitId => text().nullable().references(Units, #id)();
  RealColumn get unitFactor => real().withDefault(const Constant(1))();
  RealColumn get qty => real()();
  IntColumn get unitCost => integer().withDefault(const Constant(0))();
  IntColumn get costAmount => integer().withDefault(const Constant(0))();
  TextColumn get reasonCode => text().nullable()();
  TextColumn get note => text().nullable()();
}
