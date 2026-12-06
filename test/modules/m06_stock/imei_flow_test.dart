// IMEI tracking through the documents (one transaction with the stock
// movement): receipt → sale → void → return → write-off, reversal, the
// «Добавить IMEI» registration and the till's «IMEI обязателен» rule, the
// lookup card and the mixed fleet (documents of registers without IMEI
// events). After every flow the derived caches equal the derivation
// (SyncAggregates.verifyAll is empty).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/aggregates.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/imei_state.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_lookup.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_number.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_postings.dart' show imeiRoomOf;
import 'package:dreampos/modules/m06_stock/domain/imei/imei_service.dart';
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/imei_fixture.dart';

Matcher _refused(String code) => throwsA(isA<BusinessException>().having((e) => e.code, 'code', code));

void main() {
  late Fixture f;
  late AppDatabase db;
  setUp(() async {
    f = await Fixture.create();
    db = f.db;
  });
  tearDown(() async {
    expect(await SyncAggregates.verifyAll(db), isEmpty, reason: 'the IMEI caches equal their derivation');
    await db.close();
  });

  final a = imeiOf(1), b = imeiOf(2), c = imeiOf(3), a2 = imeiOf(101);

  Future<ImeiUnit> unit(String productId, String key) async =>
      (db.select(db.imeiUnits)..where((u) => u.id.equals(imeiUnitId(productId, key)))).getSingle();
  Future<List<ImeiEvent>> events(String unitId) => (db.select(db.imeiEvents)
        ..where((e) => e.serialUnitId.equals(unitId))
        ..orderBy([(e) => OrderingTerm.asc(e.effectAt), (e) => OrderingTerm.asc(e.kind)]))
      .get();
  Future<String> itemOf(String saleId) async =>
      (await (db.select(db.saleItems)..where((i) => i.saleId.equals(saleId))).getSingle()).id;
  Future<StockMovement> movement(String id) => (db.select(db.stockMovements)..where((m) => m.id.equals(id))).getSingle();

  test('receipt: one unit per IMEI in stock with the line cost; events name the line and its movement', () async {
    final p = await phoneProduct(db, 'iPhone 15, 128 ГБ');
    final r = await receivePhones(db, p.id, [a, b], cost: 310000, userId: f.owner.id, imei2: [a2, null]);
    final ua = await unit(p.id, a);
    expect((ua.status, ua.serialNo, ua.serialNo2, ua.serialKey, ua.serialKey2), (ImeiStatus.inStock, a, a2, a, a2));
    expect((ua.unitCost, ua.firstReceiptDocId, ua.serialKind, ua.lastDocType, ua.lastDocId),
        (310000, r.id, 'imei', 'goods_receipts', r.id));
    final item = await (db.select(db.goodsReceiptItems)..where((i) => i.receiptId.equals(r.id))).getSingle();
    final ev = (await events(ua.id)).single;
    expect((ev.kind, ev.qty, ev.docType, ev.docId, ev.docLineId, ev.sortOrder),
        ('receipt', 1, 'goods_receipts', r.id, item.id, 0));
    expect(ev.id, imeiEventId('goods_receipts', item.id, ua.id, 'receipt'));
    final m = await movement(ev.movementId!);
    expect((m.productId, m.qty, m.refId), (p.id, 2.0, r.id), reason: 'one movement per line, as in 1.1.8');
    expect((await events((await unit(p.id, b)).id)).single.sortOrder, 1);
    expect((await f.reload(p)).stockQty, 2);
  });

  test('receipt refusals leave nothing: count, Luhn, IMEISV, IMEI 2 = IMEI 1, twice, already in stock', () async {
    final p = await phoneProduct(db, 'Phone');
    Future<void> post(List<ImeiPair> imeis, {double? qty}) => ReceiptService(db).post(lines: [
          ReceiptLineInput(productId: p.id, qty: qty ?? imeis.length.toDouble(), unitCost: 100, imeis: imeis),
        ], userId: f.owner.id);
    await expectLater(post([ImeiPair(a), ImeiPair(b)], qty: 3), _refused(ErrorCodes.unitsCountMismatch));
    await expectLater(post([const ImeiPair('352099001761482')]), _refused(ErrorCodes.imeiInvalid));
    await expectLater(post([const ImeiPair('3520990017614801')]), _refused(ErrorCodes.imeiInvalid));
    await expectLater(post([ImeiPair(a, a)]), _refused(ErrorCodes.imeiInvalid));
    await expectLater(post([ImeiPair(a), ImeiPair(b, a)]), _refused(ErrorCodes.serialDuplicate));
    expect(await db.select(db.imeiUnits).get(), isEmpty);
    expect(await db.select(db.goodsReceipts).get(), isEmpty);
    await post([ImeiPair(a)]);
    await expectLater(post([ImeiPair(a)]), _refused(ErrorCodes.serialDuplicate));
    await expectLater(post([ImeiPair(c, a)]), _refused(ErrorCodes.serialDuplicate), reason: 'IMEI 2 of a unit in stock');
    // a line without IMEIs is still a receipt (phones get IMEIs later)
    await ReceiptService(db).post(lines: [ReceiptLineInput(productId: p.id, qty: 2, unitCost: 100)], userId: f.owner.id);
    expect((await f.reload(p)).stockQty, 3);
  });

  test('sale → sold (sale, line, movement); void → in stock; return → in stock; return without restock → written off',
      () async {
    final p = await phoneProduct(db, 'Phone');
    await receivePhones(db, p.id, [a, b], userId: f.owner.id);
    final cust = await f.customer('Алишер');
    final sale = await sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id, customerId: cust.id);
    final line = await itemOf(sale.sale.id);
    var ua = await unit(p.id, a);
    expect((ua.status, ua.soldSaleId, ua.soldSaleItemId, ua.lastDocType), (ImeiStatus.sold, sale.sale.id, line, 'sales'));
    final saleEv = (await events(ua.id)).firstWhere((e) => e.kind == 'sale');
    expect((saleEv.qty, saleEv.docLineId, saleEv.userId), (-1, line, f.owner.id));
    final sm = await movement(saleEv.movementId!);
    expect((sm.type, sm.refId, sm.qty), ('sale', sale.sale.id, -1.0));
    await expectLater(sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id), _refused(ErrorCodes.serialAlreadySold));

    await SaleService(db).voidSale(sale.sale.id, userId: f.owner.id, reason: 'ошибка', shiftId: f.shift.id);
    ua = await unit(p.id, a);
    expect((ua.status, ua.soldSaleId), (ImeiStatus.inStock, null));
    final voidEv = (await events(ua.id)).firstWhere((e) => e.kind == 'sale_void');
    expect((voidEv.qty, voidEv.docId, voidEv.docLineId), (1, sale.sale.id, line));
    expect((await movement(voidEv.movementId!)).refType, 'void');

    // sold again, returned into stock
    final s2 = await sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id);
    await SaleService(db).returnItems(
        saleId: s2.sale.id, lines: [ReturnLineInput(await itemOf(s2.sale.id), 1)], refundMethod: 'cash', userId: f.owner.id,
        shiftId: f.shift.id);
    ua = await unit(p.id, a);
    expect(ua.status, ImeiStatus.inStock);
    final ret = (await events(ua.id)).firstWhere((e) => e.kind == 'return');
    expect((await movement(ret.movementId!)).type, 'return');

    // b: sold, returned without restock → written off, no movement
    final s3 = await sellPhone(db, p.id, b, cashierId: f.owner.id, shiftId: f.shift.id);
    await SaleService(db).returnItems(
        saleId: s3.sale.id, lines: [ReturnLineInput(await itemOf(s3.sale.id), 1)], refundMethod: 'cash', userId: f.owner.id,
        shiftId: f.shift.id, restock: false);
    final ub = await unit(p.id, b);
    expect(ub.status, ImeiStatus.writtenOff);
    final kinds = [for (final e in await events(ub.id)) (e.kind, e.qty, e.movementId == null)];
    expect(kinds, containsAll([('return', 1, true), ('writeoff', -1, true)]));
    expect((await f.reload(p)).stockQty, 1, reason: 'a is back in stock, b is not');
  });

  test('sale refusals: one phone per line, twice in a sale, blocked, not in stock', () async {
    final p = await phoneProduct(db, 'Phone');
    await receivePhones(db, p.id, [a, b], userId: f.owner.id);
    await expectLater(
        SaleService(db).checkout(CheckoutRequest(
          lines: [CheckoutLine(productId: p.id, qty: 2, unitPrice: 100, imei: a)],
          payments: [PaymentInput('cash', 200)],
          cashierId: f.owner.id,
          shiftId: f.shift.id,
        )),
        _refused(ErrorCodes.unitsCountMismatch));
    await expectLater(
        SaleService(db).checkout(CheckoutRequest(
          lines: [
            CheckoutLine(productId: p.id, qty: 1, unitPrice: 100, imei: a),
            CheckoutLine(productId: p.id, qty: 1, unitPrice: 100, imei: ' ${a.substring(0, 5)} ${a.substring(5)}'),
          ],
          payments: [PaymentInput('cash', 200)],
          cashierId: f.owner.id,
          shiftId: f.shift.id,
        )),
        _refused(ErrorCodes.serialDuplicate));
    final ua = await unit(p.id, a);
    await ImeiService(db).setBlocked(ua.id, blocked: true, reason: 'украден', userId: f.owner.id);
    await expectLater(sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id), _refused(ErrorCodes.serialState));
    await ImeiService(db).setBlocked(ua.id, blocked: false, userId: f.owner.id);
    await ImeiService(db).writeOff(ua.id, reason: 'брак', userId: f.owner.id);
    await expectLater(
        sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id), _refused(ErrorCodes.serialNotInStock));
    final audits = await (db.select(db.auditLog)..where((l) => l.action.equals(AuditCodes.serialStatusChange))).get();
    expect(audits.map((l) => l.details), [contains('blocked=1; украден'), contains('blocked=0')]);
  });

  test('IMEI required at the till: phone shop on and the product has units; offered «Без IMEI» is audited', () async {
    final p = await phoneProduct(db, 'Phone');
    final plain = await phoneProduct(db, 'Чехол', stock: 5);
    await receivePhones(db, p.id, [a], userId: f.owner.id);
    setPhoneShop(db, true);
    await expectLater(sellPhone(db, p.id, null, cashierId: f.owner.id, shiftId: f.shift.id), _refused(ErrorCodes.serialRequired));
    // a product without units sells without; «Без IMEI» leaves an audit row
    final s = await sellPhone(db, plain.id, null, cashierId: f.owner.id, shiftId: f.shift.id, skipped: true);
    final audit = await (db.select(db.auditLog)..where((l) => l.action.equals(AuditCodes.serialStatusChange))).getSingle();
    expect((audit.entityId, audit.details), (plain.id, 'imei_skipped; sale=${s.sale.id}'));
    // not a phone shop: the IMEI is not required (but checked when given)
    setPhoneShop(db, false);
    await sellPhone(db, p.id, null, cashierId: f.owner.id, shiftId: f.shift.id, price: 1);
    expect((await unit(p.id, a)).status, ImeiStatus.inStock);
  });

  test('a phone from before IMEIs: «Добавить IMEI», or scanned at the till (registered and sold in one go)', () async {
    final p = await phoneProduct(db, 'Phone', stock: 2);
    final id = await ImeiService(db).addToStock(productId: p.id, imei1: a, imei2: a2, userId: f.owner.id);
    expect(id, imeiUnitId(p.id, a));
    final ua = await unit(p.id, a);
    expect((ua.status, ua.unitCost, ua.serialNo2), (ImeiStatus.inStock, p.costPrice, a2));
    final ev = (await events(id)).single;
    expect((ev.kind, ev.qty, ev.docType, ev.docId, ev.movementId), ('inventory', 1, 'legacy_manual', id, null));
    expect((await f.reload(p)).stockQty, 2, reason: 'no stock change');
    await expectLater(ImeiService(db).addToStock(productId: p.id, imei1: a2, userId: f.owner.id),
        _refused(ErrorCodes.serialDuplicate));
    // one phone of 2 left without IMEI: scanned at the till
    final s = await sellPhone(db, p.id, b, cashierId: f.owner.id, shiftId: f.shift.id);
    final ub = await unit(p.id, b);
    expect((ub.status, ub.soldSaleId), (ImeiStatus.sold, s.sale.id));
    expect([for (final e in await events(ub.id)) (e.kind, e.docType)], [('inventory', 'legacy_manual'), ('sale', 'sales')]);
    // every phone in stock now has an IMEI: an unknown one is refused
    await expectLater(sellPhone(db, p.id, c, cashierId: f.owner.id, shiftId: f.shift.id), _refused(ErrorCodes.serialNotInStock));
    await expectLater(
        ImeiService(db).addToStock(productId: p.id, imei1: c, userId: f.owner.id), _refused(ErrorCodes.serialNotInStock));
    // a sold phone is not «added» again
    await expectLater(ImeiService(db).addToStock(productId: p.id, imei1: b, userId: f.owner.id), _refused(ErrorCodes.serialState));
  });

  test('receipt reversal: refused while a phone of it is sold; else every phone is receipt_reversed', () async {
    final p = await phoneProduct(db, 'Phone');
    final r = await receivePhones(db, p.id, [a, b], userId: f.owner.id);
    final s = await sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id);
    await expectLater(ReceiptService(db).reverse(r.id, reason: 'ошибка', userId: f.owner.id),
        _refused(ErrorCodes.serialAlreadySold));
    await SaleService(db).voidSale(s.sale.id, userId: f.owner.id, reason: 'x', shiftId: f.shift.id);
    await ReceiptService(db).reverse(r.id, reason: 'ошибка', userId: f.owner.id);
    for (final k in [a, b]) {
      final u = await unit(p.id, k);
      expect(u.status, ImeiStatus.receiptReversed);
      final rev = (await events(u.id)).firstWhere((e) => e.kind == 'receipt_reversal');
      expect((await movement(rev.movementId!)).type, 'receipt_reversal');
    }
    // received again later: the same unit (same id) comes back in stock
    await receivePhones(db, p.id, [a], userId: f.owner.id);
    expect((await unit(p.id, a)).status, ImeiStatus.inStock);
  });

  test('lookup: by IMEI 1, IMEI 2, last digits, a corrected number; the card with documents and warranty', () async {
    final p = await phoneProduct(db, 'iPhone 15');
    final other = await phoneProduct(db, 'iPhone 15 (витрина)');
    final sup = newId();
    await db.into(db.suppliers).insert(SuppliersCompanion.insert(id: sup, name: 'ООО Поставщик'));
    final r = await ReceiptService(db).post(lines: [
      ReceiptLineInput(productId: p.id, qty: 1, unitCost: 310000, imeis: [ImeiPair(a, a2)]),
    ], supplierId: sup, userId: f.owner.id);
    await receivePhones(db, other.id, [a], userId: f.owner.id);
    final cust = await f.customer('Алишер');
    await db.customStatement("UPDATE customers SET phone = '+998901234567' WHERE id = ?", [cust.id]);
    final s = await sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id, customerId: cust.id, price: 499000);
    final line = await itemOf(s.sale.id);
    await db.into(db.warrantyClaims).insert(WarrantyClaimsCompanion.insert(
        id: 'w1', number: 7, problem: 'не включается', serialNumber: Value('IMEI $a'), productId: Value(p.id)));
    await db.into(db.warrantyClaims).insert(WarrantyClaimsCompanion.insert(
        id: 'w2', number: 8, problem: 'экран', saleItemId: Value(line), productId: Value(p.id)));
    await db.into(db.warrantyClaims).insert(WarrantyClaimsCompanion.insert(
        id: 'w3', number: 9, problem: 'другой телефон', serialNumber: Value(imeiOf(999)), productId: Value(p.id)));

    final look = ImeiLookup(db);
    final hits = await look.find(a);
    expect({for (final h in hits) (h.productName, h.matched)}, {('iPhone 15', 'imei1'), ('iPhone 15 (витрина)', 'imei1')});
    expect((await look.find(a2)).single.matched, 'imei2');
    expect((await look.find(a.substring(a.length - 6))).map((h) => h.unit.productId).toSet(), {p.id, other.id});
    expect(await look.find('12'), isEmpty);

    final card = (await look.card(imeiUnitId(p.id, a)))!;
    expect((card.status, card.certain, card.productName), (ImeiStatus.sold, true, 'iPhone 15'));
    expect((card.received!.docNo, card.received!.counterpartyName, card.received!.amount, card.received!.userName),
        ('${r.number}', 'ООО Поставщик', 310000, 'Owner'));
    final sold = card.sold!;
    expect((sold.docNo, sold.userName, sold.counterpartyName, sold.counterpartyPhone, sold.amount),
        ('${s.sale.number}', 'Owner', 'Алишер', '+998901234567', 499000));
    expect(card.timeline.map((e) => e.kind), ['receipt', 'sale']);
    expect(card.sameNumberElsewhere.single.unit.productId, other.id);
    expect({for (final w in card.warranty) (w.claimId, w.bySerial)}, {('w1', true), ('w2', false)});

    // a corrected number: found by the new one and by the old one
    await ImeiService(db).correctNumber(card.unit.id, imei1: c, imei2: a2, reason: 'опечатка', userId: f.owner.id);
    final fixed = (await look.find(c)).single;
    expect((fixed.unit.id, fixed.unit.serialNoPrev, fixed.matched), (card.unit.id, a, 'imei1'));
    expect((await look.find(a)).map((h) => h.matched), containsAll(['prev', 'imei1']));
    // the number of another phone of the product is refused
    await receivePhones(db, p.id, [b], userId: f.owner.id);
    await expectLater(ImeiService(db).correctNumber(card.unit.id, imei1: b, reason: 'x', userId: f.owner.id),
        _refused(ErrorCodes.serialDuplicate));
    final audits = await (db.select(db.auditLog)..where((l) => l.action.equals(AuditCodes.serialStatusChange))).get();
    expect(audits.single.details, 'imei=$a/$a2 -> $c/$a2; опечатка');
  });

  test('mixed fleet: a sale voided / returned on a register without IMEI events still frees the phone', () async {
    final p = await phoneProduct(db, 'Phone');
    await receivePhones(db, p.id, [a, b], userId: f.owner.id);
    final s1 = await sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id);
    final s2 = await sellPhone(db, p.id, b, cashierId: f.owner.id, shiftId: f.shift.id);
    // what a 1.1.8 register writes (no IMEI events), as a pull applies it:
    // the void and the return with their movements back into stock
    Future<String> mov(double qty, String type) async {
      final id = newId();
      await db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
          id: id, productId: p.id, type: type, qty: qty, qtyAfter: 0, refType: Value(type)));
      return id;
    }

    await db.withSyncSuppressed(() async {
      await db.customStatement("UPDATE sales SET status = 'voided' WHERE id = ?", [s1.sale.id]);
      final rid = newId();
      await db.into(db.returns).insert(ReturnsCompanion.insert(
          id: rid, number: 1, saleId: s2.sale.id, total: 500000, refundMethod: 'cash', restock: const Value(true)));
      await db.into(db.returnItems).insert(ReturnItemsCompanion.insert(
          id: newId(), returnId: rid, saleItemId: await itemOf(s2.sale.id), productId: p.id, qty: 1, amount: 500000));
      await SyncAggregates.recompute(db, {
        'sales': [s1.sale.id, s2.sale.id],
        'returns': [rid],
        'stock_movements': [await mov(1, 'return'), await mov(1, 'return')],
      });
    });
    expect((await unit(p.id, a)).status, ImeiStatus.inStock);
    expect((await unit(p.id, b)).status, ImeiStatus.inStock);
    final card = (await ImeiLookup(db).card(imeiUnitId(p.id, a)))!;
    expect([for (final e in card.timeline) (e.kind, e.implicit)], [('receipt', false), ('sale', false), ('sale_void', true)]);
    // the id the void event of this build would have (v8 imports it as that event)
    expect(card.timeline.last.fact.id,
        imeiEventId(ImeiDocType.sales, await itemOf(s1.sale.id), imeiUnitId(p.id, a), ImeiEventKind.saleVoid));

    // a phone sold on an old register: the product's stock drops, the unit
    // still says in stock — the lookup does not claim certainty
    await db.withSyncSuppressed(() async => SyncAggregates.recompute(db, {
          'stock_movements': [await mov(-1, 'sale')],
        }));
    final av = await ImeiLookup(db).availability(p.id);
    expect((av.stock, av.trackedInStock, av.uncertain, av.untracked), (1.0, 2, true, 0.0));
    expect((await ImeiLookup(db).card(imeiUnitId(p.id, a)))!.certain, isFalse);
  });

  Future<List<String?>> serialAudits() async => [
        for (final l in await (db.select(db.auditLog)..where((l) => l.action.equals(AuditCodes.serialStatusChange))).get())
          l.details,
      ];

  // Review N3.
  test('«Добавить IMEI» writes an audit row', () async {
    final p = await phoneProduct(db, 'Phone', stock: 1);
    final id = await ImeiService(db).addToStock(productId: p.id, imei1: a, imei2: a2, userId: f.owner.id);
    final row = await (db.select(db.auditLog)..where((l) => l.action.equals(AuditCodes.serialStatusChange))).getSingle();
    expect((row.entity, row.entityId, row.userId, row.details), ('imei_unit', id, f.owner.id, 'imei=$a/$a2; added'));
  });

  // Review R3 / UI-2: one rule for the till's check and the posting.
  test('the room for phones from before IMEIs: the stock without IMEIs; more when phones left without one', () {
    expect(imeiRoomOf(counted: false, stock: 0, inStock: 3, leftWithout: 0).room, isNull, reason: 'negative stock allowed');
    expect(imeiRoomOf(counted: true, stock: 3, inStock: 1, leftWithout: 0), (room: 2.0, strict: 2.0));
    expect(imeiRoomOf(counted: true, stock: 1, inStock: 1, leftWithout: 0).room, 0.0);
    expect(imeiRoomOf(counted: true, stock: 1, inStock: 1, leftWithout: 1), (room: 1.0, strict: 0.0));
    expect(imeiRoomOf(counted: true, stock: 2, inStock: 3, leftWithout: 9).room, 2.0, reason: 'never above the stock');
    expect(imeiRoomOf(counted: true, stock: 0, inStock: 2, leftWithout: 1).room, 0.0);
  });

  test('mixed fleet: a phone that left without an IMEI event does not block the phone on the shelf', () async {
    // phone X without an IMEI, phone U received with its IMEI
    final p = await phoneProduct(db, 'Phone', stock: 1);
    await receivePhones(db, p.id, [a], userId: f.owner.id);
    // U leaves without an IMEI event (a register on 1.1.8, or before the
    // store was a phone shop): nothing says which phone left
    await sellPhone(db, p.id, null, cashierId: f.owner.id, shiftId: f.shift.id);
    expect((await f.reload(p)).stockQty, 1);
    expect((await unit(p.id, a)).status, ImeiStatus.inStock);
    setPhoneShop(db, true);
    // X is on the shelf: sold with its IMEI, registered beyond the count
    final s = await sellPhone(db, p.id, b, cashierId: f.owner.id, shiftId: f.shift.id);
    expect((await unit(p.id, b)).status, ImeiStatus.sold);
    expect((await f.reload(p)).stockQty, 0);
    expect(await serialAudits(), ['imei=$b; registered_over_count; sale=${s.sale.id}']);
    // the stock still bounds it
    await expectLater(sellPhone(db, p.id, c, cashierId: f.owner.id, shiftId: f.shift.id), _refused(ErrorCodes.serialNotInStock));
    expect((await ImeiLookup(db).card(imeiUnitId(p.id, a)))!.certain, isFalse, reason: 'U may be the phone that left');
  });

  test('mixed fleet: «Добавить IMEI» for the phone on the shelf after a phone left without an IMEI event', () async {
    final p = await phoneProduct(db, 'Phone', stock: 1);
    await receivePhones(db, p.id, [a], userId: f.owner.id);
    await sellPhone(db, p.id, null, cashierId: f.owner.id, shiftId: f.shift.id);
    await ImeiService(db).addToStock(productId: p.id, imei1: b, userId: f.owner.id);
    expect((await unit(p.id, b)).status, ImeiStatus.inStock);
    expect(await serialAudits(), ['imei=$b; added; over_count']);
    await expectLater(
        ImeiService(db).addToStock(productId: p.id, imei1: c, userId: f.owner.id), _refused(ErrorCodes.serialNotInStock));
    expect((await ImeiLookup(db).availability(p.id)).uncertain, isTrue);
  });

  // Review N1.
  test('a phone comes back whole: a partial return of an IMEI line is refused', () async {
    final p = await phoneProduct(db, 'Phone');
    await receivePhones(db, p.id, [a], userId: f.owner.id);
    final s = await sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id);
    final line = await itemOf(s.sale.id);
    await expectLater(
        SaleService(db).returnItems(
            saleId: s.sale.id, lines: [ReturnLineInput(line, 0.5)], refundMethod: 'cash', userId: f.owner.id, shiftId: f.shift.id),
        _refused(ErrorCodes.unitsCountMismatch));
    expect(await db.select(db.returns).get(), isEmpty);
    expect((await unit(p.id, a)).status, ImeiStatus.sold);
  });

  // Review UI-1: a reversed receipt is not where the phone came from.
  test('received, reversed, received again: the card shows the receipt that stands; the unit takes its cost', () async {
    final p = await phoneProduct(db, 'Phone');
    final wrong = newId(), right = newId();
    await db.into(db.suppliers).insert(SuppliersCompanion.insert(id: wrong, name: 'WRONG supplier'));
    await db.into(db.suppliers).insert(SuppliersCompanion.insert(id: right, name: 'RIGHT'));
    final r1 = await ReceiptService(db).post(
        lines: [ReceiptLineInput(productId: p.id, qty: 1, unitCost: 999, imeis: [ImeiPair(a)])],
        supplierId: wrong,
        userId: f.owner.id);
    await ReceiptService(db).reverse(r1.id, reason: 'не тот поставщик', userId: f.owner.id);
    final r2 = await ReceiptService(db).post(
        lines: [ReceiptLineInput(productId: p.id, qty: 1, unitCost: 310000, imeis: [ImeiPair(a)])],
        supplierId: right,
        userId: f.owner.id);
    final u = await unit(p.id, a);
    expect((u.status, u.unitCost, u.firstReceiptDocId), (ImeiStatus.inStock, 310000, r2.id));
    final card = (await ImeiLookup(db).card(u.id))!;
    expect((card.received!.docId, card.received!.counterpartyName, card.received!.amount), (r2.id, 'RIGHT', 310000));
    expect(card.timeline.map((e) => e.kind), unorderedEquals(['receipt', 'receipt_reversal', 'receipt']),
        reason: 'all in one second here');
    // sold and bought back later: the first receipt stays, the card shows the latest
    final s = await sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id);
    await SaleService(db).returnItems(
        saleId: s.sale.id, lines: [ReturnLineInput(await itemOf(s.sale.id), 1)], refundMethod: 'cash', userId: f.owner.id,
        shiftId: f.shift.id, restock: false);
    await Future<void>.delayed(const Duration(milliseconds: 1100)); // events are stamped in seconds
    final r3 = await ReceiptService(db).post(
        lines: [ReceiptLineInput(productId: p.id, qty: 1, unitCost: 200000, imeis: [ImeiPair(a)])], userId: f.owner.id);
    final u3 = await unit(p.id, a);
    expect((u3.status, u3.unitCost, u3.firstReceiptDocId), (ImeiStatus.inStock, 310000, r2.id));
    expect((await ImeiLookup(db).card(u.id))!.received!.docId, r3.id);
  });

  // Review F6.
  test('lookup: 14 digits (no check digit), an IMEISV, and 14 last digits', () async {
    final p = await phoneProduct(db, 'Phone');
    await receivePhones(db, p.id, [a], userId: f.owner.id);
    final look = ImeiLookup(db);
    expect(ImeiNumber.lookupImeiOf(a.substring(0, 14)), a);
    expect(ImeiNumber.lookupImeiOf('${a.substring(0, 14)}01'), a);
    expect((await look.find(a.substring(0, 14))).single.matched, 'imei1');
    expect((await look.find('${a.substring(0, 14)}01')).single.matched, 'imei1');
    final tail = (await look.find(a.substring(1))).single;
    expect((tail.unit.serialKey, tail.matched), (a, 'suffix'), reason: '14 digits that are the end of the IMEI');
  });

  // 2.0 alignment: v8 writes no registration for a phone whose IMEI is first
  // seen at its sale; the opening of imei_state.dart stands for it.
  test('a unit that starts with its sale: sold; returned or voided → in stock and sold again at the till', () async {
    final p = await phoneProduct(db, 'Phone', stock: 2);
    final s1 = await sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id);
    final s2 = await sellPhone(db, p.id, b, cashierId: f.owner.id, shiftId: f.shift.id);
    final ua = imeiUnitId(p.id, a), ub = imeiUnitId(p.id, b);
    // these sales as v8 writes them: without the registration
    await db.withSyncSuppressed(() async {
      await db.customStatement("DELETE FROM imei_events WHERE doc_type = 'legacy_manual'");
      await SyncAggregates.recompute(db, {
        'imei_units': [ua, ub],
      });
    });
    for (final id in [ua, ub]) {
      expect([for (final e in await events(id)) e.kind], ['sale']);
      final u = (await (db.select(db.imeiUnits)..where((t) => t.id.equals(id))).getSingle());
      expect(u.status, ImeiStatus.sold);
      final d = deriveImeiState((await loadImeiFacts(db, {id}))[id]!);
      expect((d.net, d.opened, d.doubleOut), (0, true, false));
    }
    // a: returned into stock → in stock, sold again at the till
    await SaleService(db).returnItems(
        saleId: s1.sale.id, lines: [ReturnLineInput(await itemOf(s1.sale.id), 1)], refundMethod: 'cash', userId: f.owner.id,
        shiftId: f.shift.id);
    expect((await unit(p.id, a)).status, ImeiStatus.inStock);
    final again = await sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id);
    final ra = await unit(p.id, a);
    expect((ra.status, ra.soldSaleId), (ImeiStatus.sold, again.sale.id));
    expect([for (final e in await events(ua)) e.kind], unorderedEquals(['sale', 'return', 'sale']), reason: 'no registration');
    // b: voided → in stock, sold again at the till
    await SaleService(db).voidSale(s2.sale.id, userId: f.owner.id, reason: 'ошибка', shiftId: f.shift.id);
    expect((await unit(p.id, b)).status, ImeiStatus.inStock);
    final again2 = await sellPhone(db, p.id, b, cashierId: f.owner.id, shiftId: f.shift.id);
    expect(((await unit(p.id, b)).status, (await unit(p.id, b)).soldSaleId), (ImeiStatus.sold, again2.sale.id));
    expect((await f.reload(p)).stockQty, 0);
    // ... and a second time: refused (sold)
    await expectLater(sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id), _refused(ErrorCodes.serialAlreadySold));
  });

  // 2.0 alignment review F1 / F2: this register's clock is behind the one
  // that stamped the facts of a phone (pulled from another register). Each
  // IMEI event is stamped after the live facts of its unit here
  // (ImeiLedger.write): in their second when its kind sorts after theirs,
  // else one second later. Stamped before them, a sale, write-off or
  // reversal would be the unit's first fact and read as the opening of a
  // phone sold before IMEIs (imei_state.dart): a sold phone in stock.
  test('a clock behind the facts here: sale, write-off, reversal, void, sale again, buy-back are stamped after them',
      () async {
    final p = await phoneProduct(db, 'Phone');
    await receivePhones(db, p.id, [a, b], userId: f.owner.id);
    final r2 = await receivePhones(db, p.id, [c], userId: f.owner.id);
    final ua = imeiUnitId(p.id, a), ub = imeiUnitId(p.id, b), uc = imeiUnitId(p.id, c);
    // the receipts as pulled from a register whose clock is 2 min ahead
    await db.withSyncSuppressed(() async {
      await db.customStatement('UPDATE imei_events SET effect_at = effect_at + 120');
      await SyncAggregates.recompute(db, {
        'imei_units': [ua, ub, uc],
      });
    });
    final received = (await events(ua)).single.effectAt;
    Future<ImeiEvent> eventOf(String unitId, String kind, String docId) async =>
        (await events(unitId)).singleWhere((e) => e.kind == kind && e.docId == docId);

    final s = await sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id);
    expect((await unit(p.id, a)).status, ImeiStatus.sold);
    expect((await eventOf(ua, 'sale', s.sale.id)).effectAt, received, reason: 'the receipt\'s second, after it by kind');
    await expectLater(sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id), _refused(ErrorCodes.serialAlreadySold));
    await ImeiService(db).writeOff(ub, reason: 'брак', userId: f.owner.id);
    expect((await unit(p.id, b)).status, ImeiStatus.writtenOff);
    await ReceiptService(db).reverse(r2.id, reason: 'ошибка', userId: f.owner.id);
    expect((await unit(p.id, c)).status, ImeiStatus.receiptReversed);
    // voided, then sold again: a sale sorts before a void in one second, so
    // the second sale is stamped one second after the void
    await SaleService(db).voidSale(s.sale.id, userId: f.owner.id, reason: 'ошибка', shiftId: f.shift.id);
    expect((await unit(p.id, a)).status, ImeiStatus.inStock);
    expect((await eventOf(ua, 'sale_void', s.sale.id)).effectAt, received);
    final again = await sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id);
    expect(((await unit(p.id, a)).status, (await unit(p.id, a)).soldSaleId), (ImeiStatus.sold, again.sale.id));
    expect((await eventOf(ua, 'sale', again.sale.id)).effectAt, received.add(const Duration(seconds: 1)));
    // bought back with a receipt: in stock, no «received twice»
    final back = await receivePhones(db, p.id, [a], userId: f.owner.id);
    expect((await eventOf(ua, 'receipt', back.id)).effectAt, received.add(const Duration(seconds: 2)));
    final d = deriveImeiState((await loadImeiFacts(db, {ua}))[ua]!);
    expect((d.status, d.net, d.doubleIn, d.opened), (ImeiStatus.inStock, 1, false, false));
    // every fact follows the one before it in history order
    expect([for (final x in sortImeiFacts((await loadImeiFacts(db, {ua}))[ua]!)) x.kind],
        ['receipt', 'sale', 'sale_void', 'sale', 'receipt']);
  });

  test('a unit that starts with its sale, voided / returned by a clock behind the sale: in stock, sold again',
      () async {
    final p = await phoneProduct(db, 'Phone', stock: 2);
    // sold on a register whose clock is 2 min ahead of this one
    final ahead = DateTime.now().add(const Duration(minutes: 2));
    final s1 = await sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id, now: ahead);
    final s2 = await sellPhone(db, p.id, b, cashierId: f.owner.id, shiftId: f.shift.id, now: ahead);
    final ua = imeiUnitId(p.id, a), ub = imeiUnitId(p.id, b);
    // as v8 writes them: without the registration
    await db.withSyncSuppressed(() async {
      await db.customStatement("DELETE FROM imei_events WHERE doc_type = 'legacy_manual'");
      await SyncAggregates.recompute(db, {
        'imei_units': [ua, ub],
      });
    });
    await SaleService(db).voidSale(s1.sale.id, userId: f.owner.id, reason: 'ошибка', shiftId: f.shift.id);
    await SaleService(db).returnItems(
        saleId: s2.sale.id, lines: [ReturnLineInput(await itemOf(s2.sale.id), 1)], refundMethod: 'cash', userId: f.owner.id,
        shiftId: f.shift.id);
    for (final (k, id) in [(a, ua), (b, ub)]) {
      final facts = sortImeiFacts((await loadImeiFacts(db, {id}))[id]!);
      expect(facts.first.kind, 'sale', reason: 'the reversal is stamped after its sale');
      expect((await unit(p.id, k)).status, ImeiStatus.inStock, reason: k);
      final again = await sellPhone(db, p.id, k, cashierId: f.owner.id, shiftId: f.shift.id);
      expect((await unit(p.id, k)).soldSaleId, again.sale.id, reason: k);
    }
  });

  test('implicit facts are the events this build writes for the same document: same id, kind, qty, document', () async {
    final p = await phoneProduct(db, 'Phone');
    await receivePhones(db, p.id, [a, b, c], userId: f.owner.id);
    final s1 = await sellPhone(db, p.id, a, cashierId: f.owner.id, shiftId: f.shift.id);
    final s2 = await sellPhone(db, p.id, b, cashierId: f.owner.id, shiftId: f.shift.id);
    final s3 = await sellPhone(db, p.id, c, cashierId: f.owner.id, shiftId: f.shift.id);
    await SaleService(db).voidSale(s1.sale.id, userId: f.owner.id, reason: 'ошибка', shiftId: f.shift.id);
    await SaleService(db).returnItems(
        saleId: s2.sale.id, lines: [ReturnLineInput(await itemOf(s2.sale.id), 1)], refundMethod: 'cash', userId: f.owner.id,
        shiftId: f.shift.id);
    await SaleService(db).returnItems(
        saleId: s3.sale.id, lines: [ReturnLineInput(await itemOf(s3.sale.id), 1)], refundMethod: 'cash', userId: f.owner.id,
        shiftId: f.shift.id, restock: false);
    final all = await loadImeiFacts(db, null);
    expect(all.values.expand((x) => x).where((x) => x.implicit), isEmpty, reason: 'the real events stand; nothing twice');
    // The same documents as a register on 1.1.8 leaves them: the sale
    // events only. The rule reads the plain document rows.
    final sales = {
      for (final r in await db.customSelect('SELECT id, status, updated_at FROM sales').get())
        r.read<String>('id'): (status: r.read<String>('status'), updatedAt: r.read<int>('updated_at')),
    };
    final lineReturns = {
      for (final r in await db
          .customSelect('SELECT ri.sale_item_id, ri.id AS item_id, r.id AS return_id, r.created_at, r.restock '
              'FROM return_items ri JOIN returns r ON r.id = ri.return_id')
          .get())
        r.read<String>('sale_item_id'): [
          (
            returnId: r.read<String>('return_id'),
            returnItemId: r.read<String>('item_id'),
            createdAt: r.read<int>('created_at'),
            restock: r.read<int>('restock') != 0,
          )
        ],
    };
    final expected = {
      a: [ImeiEventKind.saleVoid],
      b: [ImeiEventKind.return_],
      c: [ImeiEventKind.return_, ImeiEventKind.writeoff],
    };
    for (final k in [a, b, c]) {
      final id = imeiUnitId(p.id, k);
      final real = all[id]!;
      final kept = [for (final e in real) if (e.kind == ImeiEventKind.receipt || e.kind == ImeiEventKind.sale) e];
      final implicit = implicitImeiFacts(kept, sales: sales, lineReturns: lineReturns);
      expect(implicit.map((i) => i.kind), expected[k], reason: k);
      for (final i in implicit) {
        final e = real.singleWhere((e) => e.id == i.id, orElse: () => throw StateError('no real event ${i.id}'));
        expect((i.kind, i.qty, i.docType, i.docId, i.docLineId, i.effectAt, i.implicit),
            (e.kind, e.qty, e.docType, e.docId, e.docLineId, e.effectAt, true));
      }
      expect({for (final i in implicit) i.id}, {for (final e in real) if (!kept.contains(e)) e.id});
      expect(deriveImeiState([...kept, ...implicit]).status, deriveImeiState(real).status);
    }
  });
}
