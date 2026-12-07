// The stock journals keep their latest rows (review of 1.1.11, perf/lag's
// withProducts). A sale or a write-off writes a movement of a product that
// is already listed and its stock in one commit; the products query comes
// back last and must not put the old list back. Nor may a later change of
// a listed product (a price edit, a sync pull) bring back an old list.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/stock/movements_tab.dart' show MovementQuery, movementRowsProvider;
import 'package:dreampos/modules/m06_stock/application/inventory_logic.dart' show RowsWithProducts;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

/// A movement of [p] and its stock, in one commit (as the stock posters do).
Future<void> _move(AppDatabase db, Product p, double qty, String type) => db.transaction(() async {
      final before = (await (db.select(db.products)..where((t) => t.id.equals(p.id))).getSingle()).stockQty;
      await db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
          id: newId(), productId: p.id, type: type, qty: qty, qtyAfter: before + qty));
      await (db.update(db.products)..where((t) => t.id.equals(p.id)))
          .write(ProductsCompanion(stockQty: Value(before + qty)));
    });

/// Lets the live queries run: drift re-runs them on the next ticks.
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 80));

void main() {
  late Fixture f;
  late ProviderContainer c;

  setUp(() async {
    f = await Fixture.create();
    c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(f.db)]);
  });
  tearDown(() async {
    c.dispose();
    await f.db.close();
  });

  Future<RowsWithProducts<StockMovement>> watch(MovementQuery q) async {
    final sub = c.listen(movementRowsProvider(q), (_, _) {});
    addTearDown(sub.close);
    await c.read(movementRowsProvider(q).future);
    await _settle();
    return c.read(movementRowsProvider(q)).value!;
  }

  RowsWithProducts<StockMovement> now(MovementQuery q) => c.read(movementRowsProvider(q)).value!;

  test('«Движения» of one product: a sale of it shows, and stays after a price edit', () async {
    final p = await f.product('Хлеб', stock: 10);
    await _move(f.db, p, 5, 'receipt');
    final q = MovementQuery(productId: p.id);
    expect((await watch(q)).list, hasLength(1));

    await _move(f.db, p, -1, 'sale');
    await _settle();
    expect(now(q).list, hasLength(2), reason: 'the sale of a product already listed');
    expect(now(q).list.first.type, 'sale');
    expect(now(q).products[p.id]!.stockQty, 14);

    // A change of the product alone (a price edit, a product pulled by sync).
    await (f.db.update(f.db.products)..where((t) => t.id.equals(p.id))).write(const ProductsCompanion(price: Value(1500)));
    await _settle();
    expect(now(q).list, hasLength(2), reason: 'a price edit brings no old list back');
    expect(now(q).products[p.id]!.price, 1500);
  });

  test('«Последние списания»: a second write-off of the same product shows, and the sum follows', () async {
    final p = await f.product('Молоко', stock: 10);
    final other = await f.product('Сыр', stock: 10);
    await _move(f.db, p, -1, 'writeoff');
    const q = MovementQuery(type: 'writeoff');
    expect((await watch(q)).list, hasLength(1));

    await _move(f.db, p, -2, 'writeoff');
    await _settle();
    expect(now(q).list.map((m) => m.qty), [-2, -1]);

    // A sale of another product (its stock only) changes nothing listed.
    await _move(f.db, other, -1, 'sale');
    await (f.db.update(f.db.products)..where((t) => t.id.equals(p.id))).write(const ProductsCompanion(price: Value(900)));
    await _settle();
    expect(now(q).list.map((m) => m.qty), [-2, -1]);
    expect(now(q).list.fold<double>(0, (s, m) => s + m.qty), -3);
  });
}
