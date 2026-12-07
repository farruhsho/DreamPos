// IMEI providers for the screens (receipt form, till, lookup card, «Добавить
// IMEI»). The domain: lib/modules/m06_stock/domain/imei/ (README in
// imei_rules.dart and lib/core/db/imei_state.dart).
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/db/imei_state.dart';
import '../../../core/providers.dart';
import '../domain/imei/imei_lookup.dart';
import '../domain/imei/imei_rules.dart';
import '../domain/imei/imei_service.dart';

export '../domain/imei/imei_lookup.dart';
export '../domain/imei/imei_number.dart';
export '../domain/imei/imei_postings.dart' show ImeiRoom, imeiRoom, imeiRoomOf;
export '../domain/imei/imei_rules.dart';
export '../domain/imei/imei_service.dart';

/// Commands: «Добавить IMEI», write-off, block, note, number correction.
final imeiServiceProvider = Provider((ref) => ImeiService(ref.watch(databaseProvider)));

/// Reads: find by IMEI / last digits, the card, availability.
final imeiLookupProvider = Provider((ref) => ImeiLookup(ref.watch(databaseProvider)));

/// Ticks whenever an IMEI table (or a document or person an IMEI card shows)
/// changes: the family providers below re-read on it. Every table
/// [ImeiLookup] reads: a sync page now tells only the tables it wrote.
final imeiChangesProvider = StreamProvider<int>((ref) {
  final db = ref.watch(databaseProvider);
  var n = 0;
  return db
      .tableUpdates(TableUpdateQuery.onAllTables([
        db.imeiUnits, db.imeiEvents, db.sales, db.returns, db.goodsReceipts, db.warrantyClaims, db.products,
        db.saleItems, db.returnItems, db.goodsReceiptItems, db.stockMovements, db.customers, db.suppliers,
        db.registers, db.users,
      ]))
      .map((_) => ++n);
});

/// Ids of the products that have IMEI units (IMEI-tracked: the till requires
/// the IMEI in a phone shop, [ImeiRules.atSale]). Live.
final imeiTrackedProductsProvider = StreamProvider<Set<String>>((ref) {
  final db = ref.watch(databaseProvider);
  return db
      .customSelect('SELECT DISTINCT product_id FROM imei_units WHERE deleted_at IS NULL', readsFrom: {db.imeiUnits})
      .watch()
      .map((rows) => {for (final r in rows) r.read<String>('product_id')});
});

/// Units found by an IMEI (15 digits) or its last digits ([ImeiLookup.find]).
final imeiFindProvider = FutureProvider.autoDispose.family<List<ImeiHit>, String>((ref, query) {
  ref.watch(imeiChangesProvider);
  return ref.watch(imeiLookupProvider).find(query);
});

/// The card of one unit (null when it is not here).
final imeiCardProvider = FutureProvider.autoDispose.family<ImeiCard?, String>((ref, unitId) {
  ref.watch(imeiChangesProvider);
  return ref.watch(imeiLookupProvider).card(unitId);
});

/// Tracked phones of a product against its stock.
final imeiAvailabilityProvider = FutureProvider.autoDispose.family<ImeiAvailability, String>((ref, productId) {
  ref.watch(imeiChangesProvider);
  return ref.watch(imeiLookupProvider).availability(productId);
});

/// The phone (IMEI unit) of each IMEI line of a sale (sale line id → unit).
final imeiOfSaleProvider = FutureProvider.autoDispose.family<Map<String, ImeiUnit>, String>((ref, saleId) {
  ref.watch(imeiChangesProvider);
  return ref.watch(imeiLookupProvider).unitsOfSale(saleId);
});

/// The phones received on each line of a goods receipt (line id → units).
final imeiOfReceiptProvider = FutureProvider.autoDispose.family<Map<String, List<ImeiUnit>>, String>((ref, receiptId) {
  ref.watch(imeiChangesProvider);
  return ref.watch(imeiLookupProvider).unitsOfReceipt(receiptId);
});

/// The phones of a product that are in stock (newest first).
final imeiUnitsInStockProvider = FutureProvider.autoDispose.family<List<ImeiUnit>, String>((ref, productId) {
  ref.watch(imeiChangesProvider);
  return ref.watch(imeiLookupProvider).unitsOfProduct(productId, status: ImeiStatus.inStock);
});
