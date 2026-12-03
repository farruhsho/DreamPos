// `stock_balances.last_receipt_cost`: the incremental writer (applyStockBalance,
// on every stock change) and the recomputation (recomputeStockBalances, used
// by sync and the migration) pick the same receipt. CI on 2026-12-02: the
// aggregates test failed on the Linux runner. Two receipts of one key were
// written in the same millisecond, and the one written second had the smaller
// UUID v7 id (random within a millisecond). The cache kept the cost of the
// receipt written last; the recomputation picked the newest by
// (effect_date, created_at, id).
import 'package:drift/drift.dart' show Variable;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/stock_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/catalog_builders.dart';

void main() {
  late AppDatabase db;
  late DriftLegacySql sql;

  setUp(() {
    db = memoryDb();
    sql = DriftLegacySql(db);
  });
  tearDown(() => db.close());

  int sec(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

  /// One receipt movement and its cache update, like StockService `_write`.
  Future<void> receive(String productId, String id, int cost, DateTime at, double qtyAfter) async {
    final wh = (await currentStockWarehouse(sql))!;
    await insertRawMovement(db, id: id, productId: productId, type: 'receipt', qty: 1, qtyAfter: qtyAfter, unitCost: cost, at: at);
    await applyStockBalance(sql,
        warehouseId: wh.warehouseId,
        variantId: productId,
        productId: productId,
        qty: 1,
        costAmount: cost,
        receipt: true,
        unitCost: cost,
        effectS: sec(at),
        nowS: sec(at));
  }

  Future<int?> cachedLastReceipt(String productId) async => (await db
          .customSelect('SELECT last_receipt_cost AS c FROM stock_balances WHERE variant_id = ?',
              variables: [Variable.withString(productId)])
          .getSingle())
      .readNullable<int>('c');

  Future<int?> recomputedLastReceipt(String productId) async {
    await recomputeStockBalances(sql, variantIds: [productId], nowS: sec(DateTime.now()));
    return cachedLastReceipt(productId);
  }

  test('two receipts in the same second: the cache keeps the receipt the recomputation picks', () async {
    final p = await insertProduct(db, name: 'Смеситель');
    final t = DateTime.fromMillisecondsSinceEpoch(1796241315 * 1000);
    // Written first but larger id ('b…' > 'a…'): the newest by the rule.
    await receive(p.id, 'b-receipt', 500, t, 1);
    await receive(p.id, 'a-receipt', 550, t, 2);
    final incremental = await cachedLastReceipt(p.id);
    expect(incremental, 500, reason: 'the newest receipt by (effect_date, created_at, id), not the one written last');
    expect(await recomputedLastReceipt(p.id), incremental);
  });

  test('a backdated receipt does not replace the cost of a newer receipt', () async {
    final p = await insertProduct(db, name: 'Унитаз');
    final newer = DateTime.fromMillisecondsSinceEpoch(1796241315 * 1000);
    await receive(p.id, newId(), 700, newer, 1);
    await receive(p.id, newId(), 600, newer.subtract(const Duration(days: 3)), 2);
    final incremental = await cachedLastReceipt(p.id);
    expect(incremental, 700);
    expect(await recomputedLastReceipt(p.id), incremental);
  });

  test('a single receipt: its own cost', () async {
    final p = await insertProduct(db, name: 'Кран');
    await receive(p.id, newId(), 480, DateTime.fromMillisecondsSinceEpoch(1796241315 * 1000), 1);
    expect(await cachedLastReceipt(p.id), 480);
    expect(await recomputedLastReceipt(p.id), 480);
  });
}
