// E5 G4 — the stock writer on v8 (DB §3.4.1 «Себестоимость по типам»,
// §3.4.2; INVENTORY_LOGIC ПР-ИЛ-01/02/03/05/19/23): every movement is a row of
// the register's warehouse with variant = product and its exact value
// (`cost_amount`): a receipt at the exact line sum, an outgoing movement at
// the average of the key (the one that empties the key takes its whole
// value), beyond the stock an estimate (`cost_estimated`), an incoming
// movement into a negative key with a true-up (`cost_adjustment`, qty 0) to
// round(A × qty_after / q), the stock back of a voided sale at the exact
// share of the sale; `stock_balances` follows the journal in the same
// transaction (I-1 v8: quantity and value).
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/invariants.dart';
import 'package:dreampos/core/db/stock_store.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart' show DocTypes;
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/catalog_builders.dart';

void main() {
  late AppDatabase db;
  late StockService stock;
  late String pid;

  setUp(() async {
    db = memoryDb();
    stock = StockService(db);
    pid = (await insertProduct(db, name: 'Молоко', price: 2000, cost: 100, allowNegativeStock: true)).id;
  });
  tearDown(() => db.close());

  Future<List<StockMovement>> moves() =>
      (db.select(db.stockMovements)..where((m) => m.productId.equals(pid))).get();

  Future<({double qty, int value, int avg})> balance() async {
    final r = await DriftLegacySql(db).select(
        'SELECT qty_on_hand AS q, value AS v, avg_cost AS a FROM stock_balances WHERE variant_id = ?', [pid]);
    return (qty: (r.single['q']! as num).toDouble(), value: (r.single['v']! as num).toInt(), avg: (r.single['a']! as num).toInt());
  }

  test('receipt, sale at average, emptying sale, estimate beyond the stock, true-up of a negative key, void share',
      () async {
    final wh = (await currentStockWarehouse(DriftLegacySql(db)))!;
    await db.transaction(() async {
      await stock.receive(productId: pid, qty: 3, unitCost: 100, docType: DocTypes.goodsReceipts, docId: 'r1', lineRef: 1);
      await stock.receive(productId: pid, qty: 2, unitCost: 130, docType: DocTypes.goodsReceipts, docId: 'r2', lineRef: 1);
    });
    var b = await balance();
    expect([b.qty, b.value, b.avg], [5.0, 560, 112], reason: 'exact receipt sums (ПР-ИЛ-02)');
    final first = (await moves()).first;
    expect([first.warehouseId, first.variantId, first.docType, first.costAmount], [wh.warehouseId, pid, 'goods_receipts', 300]);

    final sale1 = await stock.moveRow(
        productId: pid, delta: -1, type: 'sale', docType: DocTypes.sales, docId: 's1', lineRef: 1, enforce: true);
    expect([sale1!.costAmount, sale1.estimated], [-112, false], reason: 'the average of the key (ПР-ИЛ-01)');
    final sale2 = await stock.moveRow(
        productId: pid, delta: -4, type: 'sale', docType: DocTypes.sales, docId: 's2', lineRef: 1, enforce: true);
    expect(sale2!.costAmount, -448, reason: 'the movement that empties the key takes its whole value');
    b = await balance();
    expect([b.qty, b.value], [0.0, 0]);

    final sale3 = await stock.moveRow(
        productId: pid, delta: -1, type: 'sale', docType: DocTypes.sales, docId: 's3', lineRef: 1, enforce: true);
    expect([sale3!.costAmount, sale3.estimated], [-130, true], reason: 'beyond the stock: estimated at the last cost (ПР-ИЛ-03)');
    b = await balance();
    expect([b.qty, b.value], [-1.0, -130], reason: 'negative stock carries a negative value (ПР-ИЛ-19)');

    // a receipt into the negative key: A = 300 for 2; value after = round(300 × 1 / 2) = 150
    final r3 = await stock.moveRow(
        productId: pid, delta: 2, type: 'receipt', unitCost: 150, docType: DocTypes.goodsReceipts, docId: 'r3', lineRef: 1);
    expect(r3!.costAmount, 300 - 20, reason: 'the line sum and its true-up (ПР-ИЛ-23)');
    final trueup = (await moves()).where((m) => m.type == 'cost_adjustment').single;
    expect([trueup.qty, trueup.costAmount, trueup.docType, trueup.docId], [0.0, -20, 'goods_receipts', 'r3']);
    b = await balance();
    expect([b.qty, b.value, b.avg], [1.0, 150, 150]);

    // the stock back of a voided sale negates the sale's exact share (ПР-ИЛ-05)
    final back = await stock.moveRow(
        productId: pid, delta: 1, type: 'sale_void', docType: DocTypes.sales, docId: 's1', lineRef: 1, sourceSaleId: 's1');
    expect(back!.costAmount, 112);

    // the cache follows the journal (I-1 v8: quantity and value per key)
    expect(await stockBalanceMismatches(DriftLegacySql(db)), isEmpty);
    final inv = await Invariants.verifyAll(db);
    expect(inv.findings.where((f) => f.invariant == 'I-1'), isEmpty, reason: '$inv');
  });

  test('the cost field of the product card moves the value by a posted cost adjustment (qty 0)', () async {
    await stock.receive(productId: pid, qty: 4, unitCost: 100, docType: DocTypes.goodsReceipts, docId: 'r1', lineRef: 1);
    final doc = await db.transaction(() => stock.adjustUnitCost(productId: pid, unitCost: 125));
    expect(doc, isNotNull);
    final b = await balance();
    expect([b.qty, b.value, b.avg], [4.0, 500, 125]);
    final a = (await db.select(db.costAdjustments).get()).single;
    expect([a.id, a.status, a.reasonCode, a.totalAmount], [doc, 'posted', 'manual', 100]);
    final m = (await moves()).where((m) => m.type == 'cost_adjustment').single;
    expect([m.qty, m.costAmount, m.docType, m.docId], [0.0, 100, 'cost_adjustments', doc]);
    expect(await costOf(db, pid), 125);
  });

  test('an untracked product: no movement, a receipt still sets its cost', () async {
    final s = (await insertProduct(db, name: 'Пакет', cost: 10, trackStock: false)).id;
    await stock.receive(productId: s, qty: 5, unitCost: 15);
    expect(await (db.select(db.stockMovements)..where((m) => m.productId.equals(s))).get(), isEmpty);
    expect(await costOf(db, s), 15);
    expect(await stockOf(db, s), 0);
  });
}
