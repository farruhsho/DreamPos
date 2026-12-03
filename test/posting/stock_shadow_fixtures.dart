// Seed and helpers of the Э4 shadow comparison of the "stock" documents
// (goods receipt and its reversal, supplier payment and its cancel, write-off,
// stock adjustment, inventory count, warranty replacement). Builds on the pos
// seed (users of every role, products, shifts) and adds suppliers, purchase
// orders, inventory counts and warranty claims — every row with an explicit
// id (test/support/golden_harness.dart).
import 'package:drift/drift.dart' hide isNull;
import 'package:dreampos/core/db/aggregates.dart' show syncOpeningNote;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/stock_store.dart' show currentStockWarehouse;
import 'package:dreampos/core/registries/effect_kinds.g.dart' show LegacyEffectKinds;
import 'package:dreampos/modules/m07_purchasing/application/purchasing_logic.dart' show ReceiveResult;
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart';

import 'pos_shadow_fixtures.dart';
import '../support/catalog_builders.dart';

export 'pos_shadow_fixtures.dart';

const supA = '00000000-0000-4000-8000-0000000a5001'; // balance 0
const supB = '00000000-0000-4000-8000-0000000a5002'; // balance 50 000
const supDeleted = '00000000-0000-4000-8000-0000000a5003'; // deleted, balance 0

const po1 = '00000000-0000-4000-8000-0000000a6001'; // supA, ordered: milk 10, bread 5, milk 4
const po1Milk = '00000000-0000-4000-8000-0000000a6011';
const po1Bread = '00000000-0000-4000-8000-0000000a6012';
const po1Milk2 = '00000000-0000-4000-8000-0000000a6013';
const po2 = '00000000-0000-4000-8000-0000000a6002'; // supB, draft: phone 2
const po2Phone = '00000000-0000-4000-8000-0000000a6021';
const po3 = '00000000-0000-4000-8000-0000000a6003'; // supA, cancelled: bread 1
const po3Bread = '00000000-0000-4000-8000-0000000a6031';
const po4 = '00000000-0000-4000-8000-0000000a6004'; // supB, ordered: milk 3, milk 3
const po4Milk = '00000000-0000-4000-8000-0000000a6041';
const po4Milk2 = '00000000-0000-4000-8000-0000000a6042';

const zeroStock = '00000000-0000-4000-8000-0000000a7001'; // tracked, stock 0

const openingReceipt = '00000000-0000-4000-8000-0000000a8001'; // sync opening, total 0

const count1 = '00000000-0000-4000-8000-0000000a9001'; // draft, several lines
const count2 = '00000000-0000-4000-8000-0000000a9002'; // draft, bread counted
const count3 = '00000000-0000-4000-8000-0000000a9003'; // completed
const count4 = '00000000-0000-4000-8000-0000000a9004'; // draft, nothing counted
const count5 = '00000000-0000-4000-8000-0000000a9005'; // draft, its effect already here
const count2Bread = '00000000-0000-4000-8000-0000000a9021';
const count2Sugar = '00000000-0000-4000-8000-0000000a9022';
const count4Milk = '00000000-0000-4000-8000-0000000a9041';
const count5Milk = '00000000-0000-4000-8000-0000000a9051';

const claim1 = '00000000-0000-4000-8000-0000000aa001'; // phone, received
const claim2 = '00000000-0000-4000-8000-0000000aa002'; // milk, in repair
const claim3 = '00000000-0000-4000-8000-0000000aa003'; // no product
const claim4 = '00000000-0000-4000-8000-0000000aa004'; // zero stock product
const claim5 = '00000000-0000-4000-8000-0000000aa005'; // bread, write-off already here
const claim6 = '00000000-0000-4000-8000-0000000aa006'; // sugar, received
const claim7 = '00000000-0000-4000-8000-0000000aa007'; // not tracked service, received

/// Moment every seeded count line was counted (`inventory_count_items
/// .updated_at`): fixed in the past, so every movement of the scenario is
/// after it and the count posts the difference from the book at that moment
/// (CANON §22 #7) the same way on every run.
final countedAt = DateTime(2026, 1, 1, 10);

/// Seeds the pos catalog plus the purchasing, count and warranty rows.
Future<void> seedStock(AppDatabase db, {String? deviceCode}) async {
  await seedPos(db, deviceCode: deviceCode);
  await insertProduct(db, id: zeroStock, name: 'Empty', price: 500, cost: 300, stock: 0);

  Future<void> supplier(String id, String name, {int balance = 0, DateTime? deletedAt}) =>
      db.into(db.suppliers).insert(
          SuppliersCompanion.insert(id: id, name: name, balance: Value(balance), deletedAt: Value(deletedAt)));
  await supplier(supA, 'Alpha');
  await supplier(supB, 'Beta', balance: 50000);
  await supplier(supDeleted, 'Gone', deletedAt: DateTime(2026, 1, 1));

  Future<void> order(String id, int number, String supplierId, String status, List<(String, String, double, int)> items,
      {int total = 0}) async {
    await db.into(db.purchaseOrders).insert(PurchaseOrdersCompanion.insert(
        id: id, number: number, supplierId: supplierId, status: Value(status), total: Value(total)));
    for (final (i, (itemId, productId, qty, cost)) in items.indexed) {
      // v8 lines are numbered inside their revision (E5 G5, DB §1.14)
      await db.into(db.purchaseOrderItems).insert(PurchaseOrderItemsCompanion.insert(
          id: itemId, orderId: id, productId: productId, qty: qty, unitCost: cost, lineNo: Value(i + 1), variantId: Value(productId)));
    }
  }

  await order(po1, 1, supA, 'ordered', [(po1Milk, milk, 10, 500), (po1Bread, bread, 5, 200), (po1Milk2, milk, 4, 550)],
      total: 8200);
  await order(po2, 2, supB, 'draft', [(po2Phone, phone, 2, 28000)], total: 56000);
  await order(po3, 3, supA, 'cancelled', [(po3Bread, bread, 1, 200)], total: 200);
  await order(po4, 4, supB, 'ordered', [(po4Milk, milk, 3, 500), (po4Milk2, milk, 3, 520)], total: 3060);

  await db.into(db.goodsReceipts).insert(
      GoodsReceiptsCompanion.insert(
          id: openingReceipt,
          number: 900,
          note: const Value(syncOpeningNote),
          status: const Value('posted'),
          receiptKind: const Value('opening'),
          docDate: DateTime.utc(2026),
          businessDate: '2026-01-01',
          currencyCode: 'UZS',
          warehouseId: (await currentStockWarehouse(DriftLegacySql(db)))!.warehouseId));

  Future<void> count(String id, int number, String status, List<(String, String, double, double?)> items) async {
    await db.into(db.inventoryCounts).insert(
        InventoryCountsCompanion.insert(id: id, number: number, status: Value(status), userId: const Value(ownerId)));
    for (final (itemId, productId, expected, counted) in items) {
      await db.into(db.inventoryCountItems).insert(InventoryCountItemsCompanion.insert(
          id: itemId,
          countId: id,
          productId: productId,
          expectedQty: expected,
          countedQty: Value(counted),
          updatedAt: Value(countedAt)));
    }
  }

  await count(count1, 1, 'draft', [
    ('00000000-0000-4000-8000-0000000a9011', milk, 10, 12),
    ('00000000-0000-4000-8000-0000000a9012', bread, 5, null),
    ('00000000-0000-4000-8000-0000000a9013', sugar, 2.5, 2.2),
    ('00000000-0000-4000-8000-0000000a9014', milk, 10, 11), // the same product on a second line
    ('00000000-0000-4000-8000-0000000a9015', service, 0, 3), // not tracked
    ('00000000-0000-4000-8000-0000000a9016', phone, 2, 2), // no difference
    ('00000000-0000-4000-8000-0000000a9017', zeroStock, 0, 0.5),
  ]);
  await count(count2, 2, 'draft', [(count2Bread, bread, 5, 4), (count2Sugar, sugar, 2.5, null)]);
  await count(count3, 3, 'completed', [('00000000-0000-4000-8000-0000000a9031', milk, 10, 9)]);
  await count(count4, 4, 'draft', [(count4Milk, milk, 10, null)]);
  await count(count5, 5, 'draft', [(count5Milk, milk, 10, 8)]);

  // The count5 correction was already pulled from another register.
  await insertRawMovement(db,
      id: effectId(LegacyEffectKinds.inventoryCount, count5Milk),
      productId: milk,
      type: 'inventory',
      qty: -2,
      qtyAfter: 8,
      docType: 'inventory_counts',
      docId: count5);

  Future<void> claim(String id, int number, String? productId, String status) => db.into(db.warrantyClaims).insert(
      WarrantyClaimsCompanion.insert(
          id: id, number: number, productId: Value(productId), problem: 'broken', status: Value(status)));
  await claim(claim1, 1, phone, 'received');
  await claim(claim2, 2, milk, 'in_repair');
  await claim(claim3, 3, null, 'received');
  await claim(claim4, 4, zeroStock, 'received');
  await claim(claim5, 5, bread, 'received');
  await claim(claim6, 6, sugar, 'received');
  await claim(claim7, 7, service, 'received');
  // The claim5 replacement unit was already written off on another register.
  await insertRawMovement(db,
      id: effectId(LegacyEffectKinds.warrantyReplacement, claim5),
      productId: bread,
      type: 'writeoff',
      qty: -1,
      qtyAfter: 5,
      docType: 'warranty_claims',
      docId: claim5,
      reasonCode: 'warranty_replacement');
}

/// The receipt with document [number].
Future<GoodsReceipt> receiptNo(AppDatabase db, int number) =>
    (db.select(db.goodsReceipts)..where((r) => r.number.equals(number))).getSingle();

/// The supplier payments of [supplierId] in insertion order.
Future<List<SupplierPayment>> paymentsOf(AppDatabase db, String supplierId) =>
    (db.select(db.supplierPayments)
          ..where((p) => p.supplierId.equals(supplierId))
          ..orderBy([(p) => OrderingTerm.asc(p.rowId)]))
        .get();

String describeReceipt(Object? v) {
  final r = v! as PostedReceipt;
  return 'receipt #${r.number} total=${r.total}';
}

String describeReceive(Object? v) {
  final r = v! as ({ReceiveResult result, PostedReceipt receipt});
  return 'received value=${r.result.value} full=${r.result.fullyReceived} lines=${r.result.lines} '
      '${describeReceipt(r.receipt)}';
}
