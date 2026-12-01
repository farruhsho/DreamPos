// E5 G5 — purchasing, suppliers, counts and write-offs on v8 documents (DB
// §1.8, §1.14, §3.4.11, §3.4.12, §3.5.5–§3.5.9; INVENTORY_LOGIC ПР-ИЛ-09,
// ПР-ИЛ-28; E5_SCHEMA_FREEZE Р-16, Р-36):
//  * a receipt writes the set H, its numbered lines and a supplier journal
//    row with the receipt as its document (effect key ids);
//  * its reversal is an antipode (`reversalId`, own number, `reversal_of`,
//    no lines) whose effects mirror the receipt's; the receipts list keeps
//    showing one receipt; a reversal cannot be reversed;
//  * a supplier payment has a number of its series and a sticky status;
//  * a manual write-off is a posted `write_offs` document with the same
//    stock effect as before; `setStock` is a spot count posted at once with
//    the same effect (the counts screen does not list it);
//  * counting writes the journal of entries (`counted_qty` = their Σ since
//    the last recount; a cleared value is not counted, as in 1.x); posting
//    writes counted − book with the v8 keys, the line differences and the
//    totals; a draft whose legacy key is here is `effect_done`.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/aggregates.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/ids/effect_key.dart' show effectKey, reversalId;
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/core/roles.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/modules/m06_stock/application/inventory_logic.dart';
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:dreampos/modules/m07_purchasing/application/purchasing_logic.dart';
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart';
import 'package:dreampos/modules/m07_purchasing/domain/supplier_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/builders.dart';
import '../../support/catalog_builders.dart';

void main() {
  late AppDatabase db;
  late String owner;
  late String pid;
  late String sid;

  setUp(() async {
    db = memoryDb();
    owner = (await createUser(db, name: 'Владелец', role: Role.owner)).id;
    pid = (await insertProduct(db, name: 'Молоко', price: 2000, cost: 100)).id;
    sid = newId();
    await db.into(db.suppliers).insert(SuppliersCompanion.insert(id: sid, name: 'Поставщик'));
  });
  tearDown(() => db.close());

  Future<List<Map<String, Object?>>> q(String sql, [List<Object?> args = const []]) => DriftLegacySql(db).select(sql, args);

  test('a receipt: set H, numbered lines, the supplier row of its document (effect keys)', () async {
    final r = await ReceiptService(db).post(
        supplierId: sid,
        userId: owner,
        lines: [ReceiptLineInput(productId: pid, qty: 3, unitCost: 150)]);
    final h = (await q('SELECT * FROM goods_receipts WHERE id = ?', [r.id])).single;
    final wh = (await q("SELECT id, branch_id FROM warehouses WHERE type = 'sales_floor'")).single;
    expect([h['status'], h['receipt_kind'], h['warehouse_id'], h['branch_id'], h['posted_by'], h['total_base']],
        ['posted', 'purchase', wh['id'], wh['branch_id'], owner, 450]);
    expect(h['currency_code'], isNotNull);
    expect([h['rate_e9'], h['reversal_of']], [1000000000, null]);
    final lines = await q('SELECT * FROM goods_receipt_items WHERE receipt_id = ?', [r.id]);
    expect([lines.single['line_no'], lines.single['variant_id'], lines.single['total'], lines.single['unit_cost_doc']],
        [1, pid, 450, 150]);
    final l = (await q('SELECT * FROM supplier_ledger WHERE supplier_id = ?', [sid])).single;
    expect([l['doc_type'], l['doc_id'], l['line_no'], l['amount'], l['amount_base']], ['goods_receipts', r.id, 0, 450, 450]);
    expect(l['id'], effectKey('goods_receipts', r.id, 'supplier', 0));
    final s = (await q('SELECT balance, balance_base FROM suppliers WHERE id = ?', [sid])).single;
    expect([s['balance'], s['balance_base']], [450, 450]);
    expect(await SyncAggregates.verifyAll(db), isEmpty);
  });

  test('the reversal of a receipt is its antipode with mirrored effects; never reversed again', () async {
    final svc = ReceiptService(db);
    final r = await svc.post(
        supplierId: sid, userId: owner, lines: [ReceiptLineInput(productId: pid, qty: 3, unitCost: 150, newPrice: 2500)]);
    expect(await priceOf(db, pid), 2500);
    await svc.reverse(r.id, reason: 'Ошибка', userId: owner);
    final a = reversalId('goods_receipts', r.id);
    final anti = (await q('SELECT * FROM goods_receipts WHERE id = ?', [a])).single;
    expect([anti['reversal_of'], anti['status'], anti['number'], anti['order_id']], [r.id, 'posted', -r.number, null]);
    expect(await q('SELECT 1 FROM goods_receipt_items WHERE receipt_id = ?', [a]), isEmpty, reason: 'no lines');
    final orig = (await q('SELECT status, reverse_reason FROM goods_receipts WHERE id = ?', [r.id])).single;
    expect([orig['status'], orig['reverse_reason']], ['reversed', 'Ошибка']);
    final mv = (await q('SELECT * FROM stock_movements WHERE doc_id = ?', [a])).single;
    expect([mv['id'], mv['type'], mv['qty']], [effectKey('goods_receipts', a, 'void.stock', 1), 'receipt_reversal', -3.0]);
    final sl = (await q('SELECT * FROM supplier_ledger WHERE doc_id = ?', [a])).single;
    expect([sl['id'], sl['kind'], sl['amount']], [effectKey('goods_receipts', a, 'void.supplier', 0), 'receipt_reversal', -450]);
    expect(await stockOf(db, pid), 0);
    expect(await priceOf(db, pid), 2000, reason: 'the old retail price is back');
    expect((await q('SELECT balance FROM suppliers WHERE id = ?', [sid])).single['balance'], 0);
    await expectLater(svc.reverse(r.id, reason: 'ещё', userId: owner), throwsA(isA<BusinessException>()));
    await expectLater(svc.reverse(a, reason: 'сторно сторно', userId: owner),
        throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.reverseBlocked)));
    // the receipts list shows the receipt once (as «Сторно»), not the antipode
    final listed = await q('SELECT id FROM goods_receipts WHERE reversal_of IS NULL');
    expect(listed.map((e) => e['id']), [r.id]);
    expect(await SyncAggregates.verifyAll(db), isEmpty);
  });

  test('a supplier payment: number of its series, sticky status on cancel', () async {
    final ledger = SupplierLedgerService(db);
    await ledger.post(docType: 'legacy_manual', supplierId: sid, kind: SupplierLedgerKind.opening, amount: 5000);
    final p1 = await ledger.pay(supplierId: sid, amount: 1000, method: 'transfer', userId: owner);
    final p2 = await ledger.pay(supplierId: sid, amount: 500, method: 'card', userId: owner);
    final rows = await q('SELECT id, number, status, amount_base, posted_by FROM supplier_payments ORDER BY number');
    expect(rows.map((r) => [r['id'], r['number'], r['status'], r['amount_base'], r['posted_by']]), [
      [p1, 1, 'posted', 1000, owner],
      [p2, 2, 'posted', 500, owner],
    ]);
    await ledger.cancelPayment(p1, reason: 'Ошибка', userId: owner);
    final c = (await q('SELECT status, cancelled_by FROM supplier_payments WHERE id = ?', [p1])).single;
    expect([c['status'], c['cancelled_by']], ['cancelled', owner]);
    final row = (await q("SELECT doc_type, doc_id FROM supplier_ledger WHERE kind = 'payment_cancel'")).single;
    expect([row['doc_type'], row['doc_id']], ['supplier_payments', p1]);
    expect(await SyncAggregates.verifyAll(db), isEmpty);
  });

  test('a manual write-off is a posted write_offs document with the same stock effect; a repeat is one', () async {
    final stock = StockService(db);
    await stock.setStock(productId: pid, newQty: 10, reason: 'ввод', userId: owner);
    final ctx = CommandContext.of(owner, commandId: newId());
    await stock.writeOff(productId: pid, qty: 2, reason: 'Брак: разбили', userId: owner, ctx: ctx);
    await stock.writeOff(productId: pid, qty: 2, reason: 'Брак: разбили', userId: owner, ctx: ctx);
    expect(await stockOf(db, pid), 8, reason: 'the stock effect of 1.x, once');
    final w = (await q('SELECT * FROM write_offs')).single;
    expect([w['id'], w['number'], w['status'], w['reason_code'], w['posted_by']],
        [ctx.commandId, 1, 'posted', 'defect', owner]);
    final line = (await q('SELECT * FROM write_off_items')).single;
    expect([line['line_no'], line['qty'], line['product_id'], line['variant_id']], [1, 2.0, pid, pid]);
    final m = (await q("SELECT * FROM stock_movements WHERE doc_type = 'write_offs'")).single;
    expect([m['id'], m['doc_id'], m['type'], m['qty'], m['reason_code']],
        [effectKey('write_offs', ctx.commandId!, 'stock', 1), ctx.commandId, 'writeoff', -2.0, 'defect']);
  });

  test('setStock is a spot count posted at once with the same effect; the counts screen does not list it', () async {
    final stock = StockService(db);
    final cid = newId();
    await stock.setStock(
        productId: pid, newQty: 7, reason: 'пересчёт', userId: owner, ctx: CommandContext.of(owner, commandId: cid));
    await stock.setStock(
        productId: pid, newQty: 7, reason: 'пересчёт', userId: owner, ctx: CommandContext.of(owner, commandId: cid));
    expect(await stockOf(db, pid), 7);
    final c = (await q('SELECT * FROM inventory_counts WHERE id = ?', [cid])).single;
    expect([c['kind'], c['status'], c['number'], c['posted_by']], ['spot', 'completed', -1, owner]);
    final item = (await q('SELECT * FROM inventory_count_items WHERE count_id = ?', [cid])).single;
    expect([item['id'], item['counted_qty'], item['diff_qty'], item['book_qty_at_count'], item['expected_qty']],
        [countItemId(cid, pid), 7.0, 7.0, 0.0, 0.0]);
    final e = (await q('SELECT * FROM inventory_count_entries WHERE item_id = ?', [item['id']])).single;
    expect(e['qty'], 7.0);
    final m = (await q("SELECT * FROM stock_movements WHERE doc_type = 'inventory_counts'")).single;
    expect([m['id'], m['type'], m['qty']], [effectKey('inventory_counts', cid, 'count', item['id']!), 'adjustment', 7.0]);
    // the screen's list (inventoryCountsProvider) leaves the spot counts out
    final listed = await (db.select(db.inventoryCounts)..where((t) => t.kind.equals(CountKinds.spot).not())).get();
    expect(listed, isEmpty);
    expect(await SyncAggregates.verifyAll(db), isEmpty);
  });

  test('counting writes entries (Σ since the last recount); posting writes counted − book with v8 keys', () async {
    final stock = StockService(db);
    await stock.setStock(productId: pid, newQty: 10, reason: 'ввод', userId: owner);
    final repo = InventoryRepo(db, stock);
    final cid = await repo.createCount(scope: CountScope.selected, productIds: [pid], userId: owner);
    final c = (await q('SELECT * FROM inventory_counts WHERE id = ?', [cid])).single;
    expect([c['kind'], c['scope'], c['status']], ['count', 'selected', 'draft']);
    expect([c['warehouse_id'], c['started_at'], c['doc_date']], everyElement(isNotNull));
    final itemId = countItemId(cid, pid);
    await repo.saveCounted(cid, {itemId: 6});
    await repo.saveCounted(cid, {itemId: 8});
    var entries = await q('SELECT qty, book_qty_at_entry FROM inventory_count_entries WHERE item_id = ? ORDER BY rowid', [itemId]);
    expect(entries.map((e) => e['qty']), [6.0, 2.0]);
    expect(entries.first['book_qty_at_entry'], 10.0);
    // cleared: not counted (as 1.x), no entry; counted again: a new window
    await repo.saveCounted(cid, {itemId: null});
    expect((await q('SELECT counted_qty FROM inventory_count_items WHERE id = ?', [itemId])).single['counted_qty'], isNull);
    expect(await SyncAggregates.verifyAll(db), isEmpty);
    await repo.saveCounted(cid, {itemId: 9});
    entries = await q('SELECT qty FROM inventory_count_entries WHERE item_id = ? ORDER BY rowid', [itemId]);
    expect(entries.map((e) => e['qty']), [6.0, 2.0, 9.0]);
    expect(await SyncAggregates.verifyAll(db), isEmpty, reason: 'counted_qty = Σ entries of the window');
    await repo.completeCount(cid, userId: owner);
    final item = (await q('SELECT * FROM inventory_count_items WHERE id = ?', [itemId])).single;
    expect([item['diff_qty'], item['book_qty_at_count'], item['posted_counted_qty']], [-1.0, 10.0, 9.0]);
    final m = (await q('SELECT id, qty, type FROM stock_movements WHERE doc_id = ?', [cid])).single;
    expect([m['id'], m['qty'], m['type']], [effectKey('inventory_counts', cid, 'count', itemId), -1.0, 'inventory']);
    final done = (await q('SELECT status, posted_by, shortage_amount FROM inventory_counts WHERE id = ?', [cid])).single;
    expect([done['status'], done['posted_by'], (done['shortage_amount']! as int) > 0], ['completed', owner, true]);
    expect(await stockOf(db, pid), 9);
  });

  test('a draft whose legacy key is here (posted on another register, ПР-ИЛ-28) is effect_done', () async {
    final stock = StockService(db);
    final repo = InventoryRepo(db, stock);
    final cid = await repo.createCount(scope: CountScope.selected, productIds: [pid], userId: owner);
    final itemId = countItemId(cid, pid);
    await repo.saveCounted(cid, {itemId: 4});
    final wh = (await q("SELECT id, branch_id FROM warehouses WHERE type = 'sales_floor'")).single;
    await db.withSyncSuppressed(() => db.customStatement(
        'INSERT INTO stock_movements (id, doc_type, doc_id, effect_date, business_date, type, warehouse_id, variant_id, '
        "product_id, qty, qty_after) VALUES (?, 'inventory_counts', ?, 0, '2026-01-01', 'inventory', ?, ?, ?, 4, 4)",
        [effectId('inventory_count', itemId), cid, wh['id'], pid, pid]));
    await expectLater(stock.completeCount(cid, userId: owner),
        throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.effectDone)));
    expect((await q('SELECT status FROM inventory_counts WHERE id = ?', [cid])).single['status'], 'draft');
  });

  test('a new supplier gets its name key and the base currency', () async {
    final id = await PurchasingRepo(db, StockService(db)).saveSupplier(const SupplierInput(name: ' ООО  «Оптовик» '));
    final s = (await q('SELECT name, name_key, currency_code, is_active FROM suppliers WHERE id = ?', [id])).single;
    expect([s['name_key'], s['currency_code'], s['is_active']], ['ООО «ОПТОВИК»', isNotNull, 1]);
  });
}
