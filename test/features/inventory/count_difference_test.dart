// CANON §22 #7 (ROADMAP §7.1 row 7, INV §8.5, ПР-ИЛ-09, J06 simplified):
// an inventory count posts counted − book at the moment the line was
// counted (`inventory_count_items.updated_at`), so sales and receipts made
// between counting a line and posting the count are not lost.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';
import 'package:dreampos/modules/m03_access/domain/permission_resolver.dart';
import 'package:dreampos/modules/m06_stock/application/inventory_logic.dart';
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/core/ids/effect_key.dart' show effectKey;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/catalog_builders.dart';

void main() {
  late Fixture f;
  late InventoryRepo repo;
  setUp(() async {
    f = await Fixture.create();
    repo = InventoryRepo(f.db, StockService(f.db));
  });
  tearDown(() => f.db.close());

  final t1 = DateTime.now().subtract(const Duration(minutes: 10));
  final t2 = DateTime.now().subtract(const Duration(minutes: 5));

  /// A count of [p] whose line was counted [qty] at [at].
  Future<(String countId, String itemId)> countedAt(Product p, double qty, DateTime at) async {
    final id = await repo.createCount(scope: CountScope.selected, productIds: [p.id], userId: f.owner.id);
    final item = (await repo.loadLines(id)).single.item;
    await repo.saveCounted(id, {item.id: qty});
    await (f.db.update(f.db.inventoryCountItems)..where((i) => i.id.equals(item.id)))
        .write(InventoryCountItemsCompanion(updatedAt: Value(at)));
    return (id, item.id);
  }

  /// Moves every movement of [p] written now to [at] (v7 created_at).
  Future<void> movedAt(Product p, DateTime at) => (f.db.update(f.db.stockMovements)
        ..where((m) => m.productId.equals(p.id) & m.docType.isNotValue('inventory_counts')))
      .write(StockMovementsCompanion(createdAt: Value(at)));

  Future<void> sell(Product p, double qty) => SaleService(f.db).checkout(CheckoutRequest(
        lines: [CheckoutLine(productId: p.id, qty: qty, unitPrice: p.price)],
        payments: [PaymentInput('cash', (p.price * qty).round())],
        cashierId: f.owner.id,
        shiftId: f.shift.id,
      ));

  Future<List<StockMovement>> countMoves(String countId) =>
      (f.db.select(f.db.stockMovements)..where((m) => m.docId.equals(countId) & m.docType.equals('inventory_counts'))).get();

  test('J06: counted 8 of 10, a sale of 1 after counting, then post → stock 7, movement −2', () async {
    final p = await f.product('Молоко', stock: 10, cost: 500);
    final (countId, _) = await countedAt(p, 8, t1);
    await sell(p, 1);
    await movedAt(p, t2);
    expect((await stockOf(f.db, p.id)), 9);

    final line = (await repo.loadLines(countId)).single;
    expect(line.movedSinceCount, -1);
    expect(line.bookQty, 10);
    expect(line.diff, -2);

    await repo.completeCount(countId, userId: f.owner.id);
    expect((await stockOf(f.db, p.id)), 7);
    final moves = await countMoves(countId);
    expect(moves.single.qty, -2);
    expect(moves.single.qtyAfter, 7);
    // E5 G5 (v7-only assertion changed): a count posted on v8 has the v8
    // key `inventory_counts:<count>:count:<item>` (DB §3.4.11); the legacy
    // id stays only on the counts of v7 (checked before posting, Р-36)
    expect(moves.single.id, effectKey('inventory_counts', countId, 'count', line.item.id));
    final audit = await (f.db.select(f.db.auditLog)..where((a) => a.action.equals(AuditCodes.stockAdjust))).get();
    expect(audit.single.details, startsWith('10.0 → 8.0 (9.0 → 7.0)'));
  });

  test('a sale in the same second as the delayed save of the line is after the count (keystroke time)', () async {
    // The count screen saves 700 ms after the last keystroke; v7 stores whole
    // seconds. Typed at S+0.5 s, a sale at S+1.1 s, the save at S+1.2 s: the
    // counting moment is the keystroke (S), so the sale (S+1) is after it.
    final p = await f.product('Кефир', stock: 10);
    final id = await repo.createCount(scope: CountScope.selected, productIds: [p.id], userId: f.owner.id);
    final item = (await repo.loadLines(id)).single.item;
    final now = DateTime.now();
    final s = DateTime(now.year, now.month, now.day, now.hour, now.minute, now.second)
        .subtract(const Duration(minutes: 1));
    final typed = s.add(const Duration(milliseconds: 500));
    await sell(p, 1);
    await movedAt(p, s.add(const Duration(seconds: 1)));
    await repo.saveCounted(id, {item.id: 10}, countedAt: {item.id: typed});
    final line = (await repo.loadLines(id)).single;
    expect(line.item.updatedAt.isAfter(s.add(const Duration(seconds: 1))), isFalse,
        reason: 'the counting moment is the keystroke, not the save');
    expect(line.movedSinceCount, -1);
    expect(line.bookQty, 10);
    expect(line.diff, 0);
    await repo.completeCount(id, userId: f.owner.id);
    expect((await stockOf(f.db, p.id)), 9, reason: 'the shelf holds 9: the sold unit is not restored');
    expect(await countMoves(id), isEmpty);
  });

  test('a counting moment in the future is clamped to the save', () async {
    final p = await f.product('Сыр', stock: 10);
    final id = await repo.createCount(scope: CountScope.selected, productIds: [p.id], userId: f.owner.id);
    final item = (await repo.loadLines(id)).single.item;
    final before = DateTime.now().subtract(const Duration(seconds: 1));
    await repo.saveCounted(id, {item.id: 9}, countedAt: {item.id: DateTime.now().add(const Duration(days: 1))});
    final saved = (await repo.loadLines(id)).single.item.updatedAt;
    expect(saved.isAfter(before), isTrue);
    expect(saved.isAfter(DateTime.now().add(const Duration(seconds: 1))), isFalse);
  });

  test('a receipt of +5 after counting is kept: 15 − 2 = 13', () async {
    final p = await f.product('Сахар', stock: 10);
    final (countId, _) = await countedAt(p, 8, t1);
    await StockService(f.db).receive(productId: p.id, qty: 5, unitCost: 600, userId: f.owner.id);
    await movedAt(p, t2);
    await repo.completeCount(countId, userId: f.owner.id);
    expect((await stockOf(f.db, p.id)), 13);
    expect((await countMoves(countId)).single.qty, -2);
  });

  test('an unchanged re-save does not move the moment of counting', () async {
    final p = await f.product('Хлеб', stock: 10);
    final (countId, itemId) = await countedAt(p, 8, t1);
    Future<InventoryCountItem> item() =>
        (f.db.select(f.db.inventoryCountItems)..where((i) => i.id.equals(itemId))).getSingle();
    Future<InventoryCount> count() =>
        (f.db.select(f.db.inventoryCounts)..where((c) => c.id.equals(countId))).getSingle();
    final before = (await item()).updatedAt;
    final countBefore = (await count()).updatedAt;
    await repo.saveCounted(countId, {itemId: 8});
    expect((await item()).updatedAt, before);
    expect((await count()).updatedAt, countBefore, reason: 'nothing changed: the count is not touched');
    // a changed value (the scanner +1) is counted now
    await repo.saveCounted(countId, {itemId: 9});
    expect((await item()).updatedAt.isAfter(before), isTrue);
    expect((await item()).countedQty, 9);
  });

  test('a line counted after the sale posts as before (book = current)', () async {
    final p = await f.product('Масло', stock: 10);
    await sell(p, 1);
    await movedAt(p, t1);
    final (countId, _) = await countedAt(p, 8, t2);
    await repo.completeCount(countId, userId: f.owner.id);
    expect((await stockOf(f.db, p.id)), 8);
    expect((await countMoves(countId)).single.qty, -1);
  });

  test('a zero difference from the book writes no movement', () async {
    final p = await f.product('Соль', stock: 10);
    final (countId, _) = await countedAt(p, 10, t1);
    await sell(p, 3);
    await movedAt(p, t2);
    await repo.completeCount(countId, userId: f.owner.id);
    expect((await stockOf(f.db, p.id)), 7);
    expect(await countMoves(countId), isEmpty);
  });

  test('the shortage value of stock.count.post is the posted difference, not counted − current', () async {
    // cost 100: posted shortage −2 → 200; the old rule (15 − 8) would be 700
    final p = await f.product('Кофе', stock: 10, cost: 100);
    final (countId, _) = await countedAt(p, 8, t1);
    await StockService(f.db).receive(productId: p.id, qty: 5, unitCost: 100, userId: f.owner.id);
    await movedAt(p, t2);
    PermissionGuard.install(
        f.db,
        PermissionGuard(f.db,
            resolver: TablePermissionResolver(f.db, limitsOverride: {
              'owner': {'stock.count.post.max_shortage_value': 150},
            })));
    try {
      await InventoryRepo(f.db, StockService(f.db)).completeCount(countId, userId: f.owner.id);
      fail('200 is over the limit 150');
    } on BusinessException catch (e) {
      expect(e.code, ErrorCodes.approvalRequired);
    }
    PermissionGuard.install(
        f.db,
        PermissionGuard(f.db,
            resolver: TablePermissionResolver(f.db, limitsOverride: {
              'owner': {'stock.count.post.max_shortage_value': 250},
            })));
    await InventoryRepo(f.db, StockService(f.db)).completeCount(countId, userId: f.owner.id);
    expect((await stockOf(f.db, p.id)), 13);
  });
}
