// The status of an IMEI unit is derived from its events (imei_state.dart):
// order-independent net count, the opening of a unit that starts with an
// «out», the latest «out» decides between sold / written off / receipt
// reversed, anomalies of two registers offline; the implicit facts of a
// mixed fleet (one pure rule, with the ids of the events this build writes).
import 'dart:math';

import 'package:dreampos/core/db/imei_state.dart';
import 'package:dreampos/core/ids/effect_key.dart' show imeiEventId;
import 'package:flutter_test/flutter_test.dart';

ImeiFact _f(String kind, int qty, int at, {String docType = 'sales', String doc = 'd', String line = 'l', String? id}) =>
    ImeiFact(
        id: id ?? '$kind-$at-$doc',
        serialUnitId: 'u',
        kind: kind,
        qty: qty,
        docType: docType,
        docId: doc,
        docLineId: line,
        effectAt: at);

ImeiFact _receipt(int at) => _f(ImeiEventKind.receipt, 1, at, docType: ImeiDocType.goodsReceipts, doc: 'r$at');
ImeiFact _sale(int at, [String sale = 's']) => _f(ImeiEventKind.sale, -1, at, doc: sale, line: '$sale-line');
ImeiFact _void(int at, [String sale = 's']) => _f(ImeiEventKind.saleVoid, 1, at, doc: sale, line: '$sale-line');
ImeiFact _return(int at, {String? of}) => ImeiFact(
    id: 'return-$at',
    serialUnitId: 'u',
    kind: ImeiEventKind.return_,
    qty: 1,
    docType: ImeiDocType.returns,
    docId: 'ret$at',
    docLineId: 'ret$at-line',
    effectAt: at,
    returnOfSaleId: of);
ImeiFact _registration(int at, {String unit = 'u'}) =>
    _f(ImeiEventKind.inventory, 1, at, docType: ImeiDocType.legacyManual, doc: unit, line: unit, id: 'reg');
ImeiFact _reversal(int at, String receipt) =>
    _f(ImeiEventKind.receiptReversal, -1, at, docType: ImeiDocType.goodsReceipts, doc: receipt);
ImeiFact _writeoff(int at, {String docType = ImeiDocType.legacyManual}) =>
    _f(ImeiEventKind.writeoff, -1, at, docType: docType, doc: 'w$at');

void main() {
  test('no events: unknown, no caches', () {
    final d = deriveImeiState(const []);
    expect(d.status, ImeiStatus.unknown);
    expect(d.columns.values.skip(1), everyElement(isNull));
  });

  test('receipt → in stock; sale → sold (with the sale and line); void → in stock; return → in stock', () {
    expect(deriveImeiState([_receipt(10)]).status, ImeiStatus.inStock);
    final sold = deriveImeiState([_receipt(10), _sale(20)]);
    expect(sold.status, ImeiStatus.sold);
    expect((sold.soldSaleId, sold.soldSaleItemId), ('s', 's-line'));
    expect((sold.lastDocType, sold.lastDocId, sold.lastMovedAt), ('sales', 's', 20));
    final voided = deriveImeiState([_receipt(10), _sale(20), _void(30)]);
    expect(voided.status, ImeiStatus.inStock);
    expect(voided.soldSaleId, isNull);
    expect(deriveImeiState([_receipt(10), _sale(20), _return(30)]).status, ImeiStatus.inStock);
    expect(deriveImeiState([_receipt(10), _sale(20), _return(30), _sale(40, 's2')]).soldSaleId, 's2');
  });

  test('write-off, receipt reversal, return without restock (return + write-off)', () {
    expect(deriveImeiState([_receipt(10), _writeoff(20)]).status, ImeiStatus.writtenOff);
    expect(
        deriveImeiState([
          _receipt(10),
          _f(ImeiEventKind.receiptReversal, -1, 20, docType: ImeiDocType.goodsReceipts, doc: 'r10'),
        ]).status,
        ImeiStatus.receiptReversed);
    // same second: the write-off of a return without restock comes last
    final noRestock = deriveImeiState([_receipt(10), _sale(20), _return(30), _writeoff(30, docType: ImeiDocType.returns)]);
    expect(noRestock.status, ImeiStatus.writtenOff);
    expect(noRestock.lastDocType, ImeiDocType.returns);
  });

  test('the order of arrival does not matter (two registers, clocks apart)', () {
    final facts = [_receipt(100), _sale(50), _void(60)];
    for (final perm in [
      facts,
      facts.reversed.toList(),
      [facts[1], facts[0], facts[2]],
    ]) {
      final d = deriveImeiState(perm);
      expect((d.status, d.net, d.doubleIn), (ImeiStatus.inStock, 1, false));
    }
    // The clocks decide what came first: a sale stamped before the receipt
    // of its phone reads as a phone sold from the stock before IMEIs, then
    // received again (the opening, DB §3.4.6а). The writers never stamp a
    // sale so (ImeiLedger.write: after the facts of the unit on the
    // register; imei_flow_test, imei_sync_test); see also below.
    final skew = deriveImeiState([_sale(5), _receipt(10)]);
    expect((skew.status, skew.net, skew.opened, skew.doubleIn), (ImeiStatus.inStock, 1, true, false));
  });

  // 2.0 alignment review F1: an «out» stamped before the receipt it follows
  // (the register that wrote it had a clock behind the one that received
  // the phone). The rule as agreed reads it as the opening; the writers of
  // this build never stamp so (ImeiLedger.stampOf: after the live events of
  // the unit on the register; imei_flow_test, imei_sync_test). Vectors for
  // the cross-line test: v8 writers must stamp the same way.
  test('an «out» stamped before the receipt it follows: the opening (never written so); as stamped: sold', () {
    // a sale before the receipt: the opening, in stock
    final sale = deriveImeiState([_receipt(100), _sale(50)]);
    expect((sale.status, sale.net, sale.opened), (ImeiStatus.inStock, 1, true));
    // ... and a second sale after the receipt: sold once, no double sale
    final twice = deriveImeiState([_receipt(100), _sale(50, 'a'), _sale(150, 'b')]);
    expect((twice.status, twice.net, twice.doubleOut), (ImeiStatus.sold, 0, false));
    // a write-off before the receipt: the opening, in stock
    final off = deriveImeiState([_receipt(100), _writeoff(95)]);
    expect((off.status, off.net, off.opened), (ImeiStatus.inStock, 1, true));
    // the same histories as the writers stamp them: in the second of the
    // receipt, after it by kind
    final s1 = deriveImeiState([_receipt(100), _sale(100)]);
    expect((s1.status, s1.net, s1.opened), (ImeiStatus.sold, 0, false));
    final s2 = deriveImeiState([_receipt(100), _sale(100, 'a'), _sale(150, 'b')]);
    expect((s2.status, s2.net, s2.doubleOut, s2.soldSaleId), (ImeiStatus.sold, -1, true, 'b'));
    final w1 = deriveImeiState([_receipt(100), _writeoff(100)]);
    expect((w1.status, w1.net, w1.opened), (ImeiStatus.writtenOff, 0, false));
  });

  // 2.0 alignment review F2: a reversal stamped before what it reverses (a
  // clock behind) neither opens nor blocks the opening: the opening is
  // decided after the pairing, on the first fact that is not a reversal
  // that cancelled a fact.
  test('a reversal stamped before what it reverses decides nothing about the opening', () {
    // a receipt reversal before its receipt: no opening, receipt reversed
    final rev = deriveImeiState([_receipt(100), _reversal(95, 'r100')]);
    expect((rev.status, rev.net, rev.opened, rev.inactive.length), (ImeiStatus.receiptReversed, 0, false, 2));
    // a void / return before the unit-first sale it reverses: the opening
    // stays, the sale and its reversal cancel → in stock
    final voided = deriveImeiState([_sale(100), _void(95)]);
    expect((voided.status, voided.net, voided.opened, voided.soldSaleId), (ImeiStatus.inStock, 1, true, null));
    final returned = deriveImeiState([_sale(100), _return(95, of: 's')]);
    expect((returned.status, returned.net, returned.opened), (ImeiStatus.inStock, 1, true));
    // two unit-first sales, the first voided by a clock behind it: sold once
    // by the other, no double sale
    final one = deriveImeiState([_sale(100, 'a'), _sale(200, 'b'), _void(95, 'a')]);
    expect((one.status, one.net, one.opened, one.doubleOut, one.soldSaleId), (ImeiStatus.sold, 0, true, false, 'b'));
    // a void before its sale on a unit received first: in stock, no opening
    final received = deriveImeiState([_receipt(10), _sale(100), _void(95)]);
    expect((received.status, received.net, received.opened), (ImeiStatus.inStock, 1, false));
    // the 1.x form (the registration in the second of the sale) derives the same
    for (final h in [
      [_sale(100), _void(95)],
      [_sale(100), _return(95, of: 's')],
      [_sale(100, 'a'), _sale(200, 'b'), _void(95, 'a')],
    ]) {
      expect(_summary(deriveImeiState([_registration(100), ...h])), _summary(deriveImeiState(h)), reason: '$h');
    }
    // an unpaired reversal (its sale not here yet) is a fact like any other
    final early = deriveImeiState([_void(95)]);
    expect((early.status, early.net, early.opened), (ImeiStatus.inStock, 1, false));
  });

  test('a phone from before IMEIs registered with its sale in the same second ends sold', () {
    final add = _f(ImeiEventKind.inventory, 1, 10, docType: ImeiDocType.legacyManual, doc: 'u', id: 'z');
    final d = deriveImeiState([_sale(10), add]);
    expect(d.status, ImeiStatus.sold);
    expect(d.lastDocType, 'sales');
  });

  test('anomalies: received twice (two registers offline), sold twice', () {
    final twice = deriveImeiState([_receipt(10), _f(ImeiEventKind.receipt, 1, 11, docType: 'goods_receipts', doc: 'r2')]);
    expect((twice.status, twice.net, twice.doubleIn), (ImeiStatus.inStock, 2, true));
    final sold2 = deriveImeiState([_receipt(10), _sale(20, 'a'), _sale(21, 'b')]);
    expect((sold2.status, sold2.net, sold2.doubleOut), (ImeiStatus.sold, -1, true));
    expect(sold2.soldSaleId, 'b', reason: 'the latest sale');
  });

  // Review F3: a voided / returned sale is never «the sale», whatever the
  // clocks of the registers say.
  test('the sale that stands: a voided or returned sale never decides, also when it is the latest', () {
    // A sells at 50 (clock behind), B sells at 59 and voids at 60
    final skew = deriveImeiState([_receipt(10), _sale(50, 'a'), _sale(59, 'b'), _void(60, 'b')]);
    expect((skew.status, skew.soldSaleId, skew.soldSaleItemId), (ImeiStatus.sold, 'a', 'a-line'));
    expect(skew.doubleOut, isFalse);
    // returned (the return names its sale), then sold again earlier by a skewed clock
    final ret = deriveImeiState([_receipt(10), _sale(30, 'b'), _return(40, of: 'b'), _sale(20, 'a')]);
    expect((ret.status, ret.soldSaleId), (ImeiStatus.sold, 'a'));
    expect(ret.inactive, containsAll(['sale-30-b', 'return-40']));
    // everything reversed: the receipt reversal decides
    final rev = deriveImeiState([_receipt(10), _reversal(20, 'r10')]);
    expect((rev.status, rev.net, rev.inactive.length), (ImeiStatus.receiptReversed, 0, 2));
  });

  // Review F1: a registration at the till of a register that did not know
  // the unit (offline, or updated from 1.1.8 before its catch-up).
  test('a registration of a phone another register received adds no second phone', () {
    // received on A, registered and sold on B: sold, not in stock
    final d = deriveImeiState([_receipt(10), _registration(20), _sale(20)]);
    expect((d.status, d.net, d.doubleIn, d.doubleOut), (ImeiStatus.sold, 0, false, false));
    expect(d.inactive, {'reg'});
    // the registration first (clock behind), then the receipt: one phone
    final e = deriveImeiState([_registration(5), _receipt(10)]);
    expect((e.status, e.net, e.doubleIn), (ImeiStatus.inStock, 1, false));
    expect(e.inactive, {'reg'}, reason: 'the receipt took its place');
    // sold on A, then «registered» and sold on B: sold twice
    final twice = deriveImeiState([_receipt(10), _sale(20, 'a'), _registration(30), _sale(30, 'b')]);
    expect((twice.status, twice.doubleOut), (ImeiStatus.sold, true));
    // registered first, sold, bought back with a receipt: in stock
    final back = deriveImeiState([_registration(10), _sale(10), _receipt(50)]);
    expect((back.status, back.net), (ImeiStatus.inStock, 1));
    expect(back.inactive, isEmpty);
    // a reversed receipt does not make a later registration redundant
    final after = deriveImeiState([_receipt(10), _reversal(20, 'r10'), _registration(30), _sale(30)]);
    expect((after.status, after.net, after.doubleOut), (ImeiStatus.sold, 0, false));
  });

  test('received twice stays surfaced after a sale; a reversal of one receipt clears it', () {
    final r2 = _f(ImeiEventKind.receipt, 1, 11, docType: ImeiDocType.goodsReceipts, doc: 'r2');
    final sold = deriveImeiState([_receipt(10), r2, _sale(20)]);
    expect((sold.status, sold.doubleIn), (ImeiStatus.inStock, true), reason: 'the stock counts it twice');
    final fixed = deriveImeiState([_receipt(10), r2, _sale(20), _reversal(30, 'r2')]);
    expect((fixed.status, fixed.doubleIn, fixed.soldSaleId), (ImeiStatus.sold, false, 's'));
  });

  // 2.0 alignment (DB §3.4.6а): a unit may start with an «out» — the IMEI
  // first seen at the sale of a phone from the stock before IMEIs. v8
  // writes no +1 for it; an opening +1 counts before the first fact.
  group('the opening: a unit that starts with an «out»', () {
    test('sale only → sold, net 0, no conflict', () {
      final d = deriveImeiState([_sale(10)]);
      expect((d.status, d.net, d.opened, d.doubleIn, d.doubleOut), (ImeiStatus.sold, 0, true, false, false));
      expect((d.soldSaleId, d.soldSaleItemId, d.lastDocType), ('s', 's-line', 'sales'));
      expect(d.inactive, isEmpty);
      final w = deriveImeiState([_writeoff(10)]);
      expect((w.status, w.net, w.doubleOut), (ImeiStatus.writtenOff, 0, false));
    });

    test('sale + void → in stock; sale + return → in stock; without restock → written off; sold again', () {
      final voided = deriveImeiState([_sale(10), _void(20)]);
      expect((voided.status, voided.net, voided.opened, voided.soldSaleId), (ImeiStatus.inStock, 1, true, null));
      expect(voided.inactive, {'sale-10-s', 'sale_void-20-s'});
      final returned = deriveImeiState([_sale(10), _return(20, of: 's')]);
      expect((returned.status, returned.net, returned.doubleIn), (ImeiStatus.inStock, 1, false));
      final kept = deriveImeiState([_sale(10), _return(20, of: 's'), _writeoff(20, docType: ImeiDocType.returns)]);
      expect((kept.status, kept.net), (ImeiStatus.writtenOff, 0));
      final again = deriveImeiState([_sale(10), _return(20, of: 's'), _sale(30, 's2')]);
      expect((again.status, again.net, again.soldSaleId, again.doubleOut), (ImeiStatus.sold, 0, 's2', false));
    });

    test('two sales with no receipt: sold twice (net −1); one of them voided: sold once', () {
      final d = deriveImeiState([_sale(10, 'a'), _sale(20, 'b')]);
      expect((d.status, d.net, d.doubleOut, d.soldSaleId), (ImeiStatus.sold, -1, true, 'b'));
      final second = deriveImeiState([_sale(10, 'a'), _sale(20, 'b'), _void(30, 'b')]);
      expect((second.status, second.net, second.doubleOut, second.soldSaleId), (ImeiStatus.sold, 0, false, 'a'));
      // a cancelled first sale still opens (only a reversal is skipped)
      final first = deriveImeiState([_sale(10, 'a'), _sale(20, 'b'), _void(30, 'a')]);
      expect((first.status, first.net, first.opened, first.soldSaleId), (ImeiStatus.sold, 0, true, 'b'));
    });

    test('with the pairing and the registration rule', () {
      // a voided first sale, then a receipt of the phone: the receipt is the
      // phone the opening stood for, not a second one
      final back = deriveImeiState([_sale(10), _void(20), _receipt(30)]);
      expect((back.status, back.net, back.doubleIn), (ImeiStatus.inStock, 1, false));
      // a second receipt on top: received twice
      final r2 = _f(ImeiEventKind.receipt, 1, 40, docType: ImeiDocType.goodsReceipts, doc: 'r2');
      final twice = deriveImeiState([_sale(10), _void(20), _receipt(30), r2]);
      expect((twice.status, twice.net, twice.doubleIn), (ImeiStatus.inStock, 2, true));
      // a registration after the opening is not the first fact: ignored
      final reg = deriveImeiState([_sale(10), _void(20), _registration(30)]);
      expect((reg.status, reg.net, reg.doubleIn), (ImeiStatus.inStock, 1, false));
      expect(reg.inactive, contains('reg'));
      // sold, «registered» and sold again on another register: sold twice
      final sold2 = deriveImeiState([_sale(10, 'a'), _registration(30), _sale(30, 'b')]);
      expect((sold2.status, sold2.net, sold2.doubleOut), (ImeiStatus.sold, -1, true));
      // a unit that starts with +1 never opens
      expect(deriveImeiState([_registration(10), _sale(10)]).opened, isFalse);
      expect(deriveImeiState([_receipt(10), _sale(20)]).opened, isFalse);
      expect(deriveImeiState(const []).opened, isFalse);
    });

    test('a unit that starts with an «out» derives as 1.x writes it: a registration in the same second first', () {
      for (final h in _opening) {
        final v8 = deriveImeiState(h);
        // in the second of the first fact that is not a reversal
        final first = sortImeiFacts(h).firstWhere((f) => !_reversalKinds.contains(f.kind)).effectAt;
        final reg = _f(ImeiEventKind.inventory, 1, first, docType: ImeiDocType.legacyManual, doc: 'u', line: 'u', id: 'reg0');
        final x1 = deriveImeiState([reg, ...h]);
        expect((v8.opened, x1.opened), (true, false), reason: '$h');
        expect(_summary(v8), _summary(x1), reason: '$h');
        expect(v8.inactive, x1.inactive.difference({'reg0'}), reason: '$h');
      }
    });

    test('the order of arrival never matters (each history shuffled)', () {
      final rnd = Random(20261206);
      for (final h in [..._opening, ..._started]) {
        final want = deriveImeiState(h);
        for (var i = 0; i < 25; i++) {
          final got = deriveImeiState([...h]..shuffle(rnd));
          expect((_summary(got), got.opened), (_summary(want), want.opened), reason: '$h');
          expect(got.inactive, want.inactive, reason: '$h');
        }
      }
    });
  });

  group('implicit facts: a sale voided / returned on a register that wrote no IMEI event', () {
    const unit = 'unit-1';
    ImeiFact sale(String saleId, String line, {String u = unit}) => ImeiFact(
        id: imeiEventId(ImeiDocType.sales, line, u, ImeiEventKind.sale),
        serialUnitId: u,
        kind: ImeiEventKind.sale,
        qty: -1,
        docType: ImeiDocType.sales,
        docId: saleId,
        docLineId: line,
        effectAt: 10);
    ImeiFact explicit(String kind, int qty, String docType, String docId, String line, {String? of}) => ImeiFact(
        id: imeiEventId(docType, line, unit, kind),
        serialUnitId: unit,
        kind: kind,
        qty: qty,
        docType: docType,
        docId: docId,
        docLineId: line,
        effectAt: 30,
        returnOfSaleId: of);

    test('a voided sale: `sale_void` +1 with the id of the void event (sales / sale line / sale_void)', () {
      final s = sale('s1', 'l1');
      final f = implicitImeiFacts([s], sales: {'s1': (status: 'voided', updatedAt: 50)}, lineReturns: const {}).single;
      expect(f.id, imeiEventId(ImeiDocType.sales, 'l1', unit, ImeiEventKind.saleVoid));
      expect((f.serialUnitId, f.kind, f.qty, f.docType, f.docId, f.docLineId, f.effectAt, f.implicit),
          (unit, ImeiEventKind.saleVoid, 1, ImeiDocType.sales, 's1', 'l1', 50, true));
      final d = deriveImeiState([s, f]);
      expect((d.status, d.net, d.opened), (ImeiStatus.inStock, 1, true), reason: 'the opening; the sale and its void cancel');
    });

    test('a returned line: `return` +1 (and `writeoff` −1 without restock) with the ids of the return events', () {
      final s = sale('s1', 'l1');
      final back = implicitImeiFacts([s],
          sales: {'s1': (status: 'returned', updatedAt: 40)},
          lineReturns: {
            'l1': [(returnId: 'r1', returnItemId: 'ri1', createdAt: 60, restock: true)]
          });
      final r = back.single;
      expect(r.id, imeiEventId(ImeiDocType.returns, 'ri1', unit, ImeiEventKind.return_));
      expect((r.kind, r.qty, r.docType, r.docId, r.docLineId, r.effectAt, r.returnOfSaleId, r.implicit),
          (ImeiEventKind.return_, 1, ImeiDocType.returns, 'r1', 'ri1', 60, 's1', true));
      expect(deriveImeiState([s, ...back]).status, ImeiStatus.inStock);
      final kept = implicitImeiFacts([s],
          sales: {'s1': (status: 'returned', updatedAt: 40)},
          lineReturns: {
            'l1': [(returnId: 'r1', returnItemId: 'ri1', createdAt: 60, restock: false)]
          });
      expect([for (final f in kept) (f.id, f.kind, f.qty, f.docType, f.docId, f.docLineId)], [
        (imeiEventId(ImeiDocType.returns, 'ri1', unit, ImeiEventKind.return_), ImeiEventKind.return_, 1, 'returns', 'r1', 'ri1'),
        (imeiEventId(ImeiDocType.returns, 'ri1', unit, ImeiEventKind.writeoff), ImeiEventKind.writeoff, -1, 'returns', 'r1', 'ri1'),
      ]);
      expect(deriveImeiState([s, ...kept]).status, ImeiStatus.writtenOff);
    });

    test('never counted twice: a real event of the same document wins', () {
      final s = sale('s1', 'l1');
      const voided = {'s1': (status: 'voided', updatedAt: 50)};
      // the void written on this build
      final v = explicit(ImeiEventKind.saleVoid, 1, ImeiDocType.sales, 's1', 'l1');
      expect(implicitImeiFacts([s, v], sales: voided, lineReturns: const {}), isEmpty);
      // the return written on this build (its return row here: it names the sale)
      const ret = {
        'l1': [(returnId: 'r1', returnItemId: 'ri1', createdAt: 60, restock: false)]
      };
      const returned = {'s1': (status: 'returned', updatedAt: 40)};
      final r = explicit(ImeiEventKind.return_, 1, ImeiDocType.returns, 'r1', 'ri1', of: 's1');
      final w = explicit(ImeiEventKind.writeoff, -1, ImeiDocType.returns, 'r1', 'ri1');
      expect(implicitImeiFacts([s, r, w], sales: returned, lineReturns: ret), isEmpty);
      // only the write-off arrived yet: the return is implicit, the write-off is the real one
      final part = implicitImeiFacts([s, w], sales: returned, lineReturns: ret);
      expect(part.map((f) => (f.id, f.kind)), [(r.id, ImeiEventKind.return_)]);
      final d = deriveImeiState([s, w, ...part]);
      expect((d.status, d.net), (ImeiStatus.writtenOff, 0));
      // a real return that does not name its sale yet (its return row not
      // here): the same id, so no second return
      final bare = explicit(ImeiEventKind.return_, 1, ImeiDocType.returns, 'r1', 'ri1');
      expect(implicitImeiFacts([s, bare, w], sales: returned, lineReturns: ret), isEmpty);
    });

    // 2.0 alignment review F2: an old register whose clock is behind the
    // one that sold the phone.
    test('a void / return stamped before its sale by an old register is stamped at the sale', () {
      final s = sale('s1', 'l1'); // effect_at 10
      final v = implicitImeiFacts([s], sales: {'s1': (status: 'voided', updatedAt: 5)}, lineReturns: const {}).single;
      expect(v.effectAt, 10);
      final back = implicitImeiFacts([s],
          sales: {'s1': (status: 'returned', updatedAt: 5)},
          lineReturns: {
            'l1': [(returnId: 'r1', returnItemId: 'ri1', createdAt: 4, restock: false)]
          });
      expect([for (final f in back) (f.kind, f.effectAt)], [(ImeiEventKind.return_, 10), (ImeiEventKind.writeoff, 10)]);
      // a unit first seen at that sale: the opening, the sale and its void
      // cancel → in stock (as with the registration 1.x writes)
      final d = deriveImeiState([s, v]);
      expect((d.status, d.net, d.opened), (ImeiStatus.inStock, 1, true));
      final reg = ImeiFact(
          id: 'reg',
          serialUnitId: unit,
          kind: ImeiEventKind.inventory,
          qty: 1,
          docType: ImeiDocType.legacyManual,
          docId: unit,
          docLineId: unit,
          effectAt: 10);
      expect(_summary(deriveImeiState([reg, s, v])), _summary(d));
      expect(deriveImeiState([s, ...back]).status, ImeiStatus.writtenOff);
      // later than the sale: its own moment
      expect(implicitImeiFacts([s], sales: {'s1': (status: 'voided', updatedAt: 50)}, lineReturns: const {}).single.effectAt,
          50);
    });

    // 2.0 alignment review F2 (v8-fidelity): the rule picks the first
    // return of a line itself, so the v8 import reads the same rows.
    test('a line returned twice (two old registers offline): the first by created_at, then return id, then line id', () {
      final s = sale('s1', 'l1');
      const r1 = (returnId: 'b-return', returnItemId: 'ri-b', createdAt: 600, restock: true);
      const r2 = (returnId: 'a-return', returnItemId: 'ri-a', createdAt: 599, restock: true);
      const r3 = (returnId: 'a-return', returnItemId: 'ri-0', createdAt: 600, restock: true);
      for (final order in [
        [r1, r2, r3],
        [r3, r2, r1],
        [r2, r1, r3],
      ]) {
        expect(firstImeiLineReturn(order), r2);
        final f = implicitImeiFacts([s], sales: {'s1': (status: 'returned', updatedAt: 40)}, lineReturns: {'l1': order});
        expect((f.single.docId, f.single.docLineId), ('a-return', 'ri-a'));
      }
      expect(firstImeiLineReturn([r1, r3]), r3, reason: 'same moment: by return id');
      expect(firstImeiLineReturn([r3, (returnId: 'a-return', returnItemId: 'ri-1', createdAt: 600, restock: true)]), r3,
          reason: 'same return: by return line id');
      expect(firstImeiLineReturn(const []), isNull);
    });

    test('nothing when the sale row is not here, the sale stands, or another unit voided its own line', () {
      final s = sale('s1', 'l1');
      expect(implicitImeiFacts([s], sales: const {}, lineReturns: const {}), isEmpty);
      expect(implicitImeiFacts([s], sales: {'s1': (status: 'completed', updatedAt: 40)}, lineReturns: const {}), isEmpty);
      // two phones of one sale voided on an old register: one implicit void each
      final s2 = sale('s1', 'l2', u: 'unit-2');
      final both = implicitImeiFacts([s, s2], sales: {'s1': (status: 'voided', updatedAt: 50)}, lineReturns: const {});
      expect({for (final f in both) (f.serialUnitId, f.id)}, {
        (unit, imeiEventId(ImeiDocType.sales, 'l1', unit, ImeiEventKind.saleVoid)),
        ('unit-2', imeiEventId(ImeiDocType.sales, 'l2', 'unit-2', ImeiEventKind.saleVoid)),
      });
    });
  });
}

/// What the derivation says (all but the opening flag and the inactive ids).
(String, int, bool, bool, String?, String?, String?, String?, int?) _summary(ImeiDerived d) => (
      d.status,
      d.net,
      d.doubleIn,
      d.doubleOut,
      d.soldSaleId,
      d.soldSaleItemId,
      d.lastDocType,
      d.lastDocId,
      d.lastMovedAt,
    );

/// Histories of units that start with an «out».
final _opening = <List<ImeiFact>>[
  [_sale(10)],
  [_writeoff(10)],
  [_sale(10), _void(20)],
  [_sale(10), _void(10)],
  [_sale(10), _return(20, of: 's')],
  [_sale(10), _return(20, of: 's'), _writeoff(20, docType: ImeiDocType.returns)],
  [_sale(10), _return(20, of: 's'), _sale(30, 's2')],
  [_sale(10, 'a'), _sale(20, 'b')],
  [_sale(10, 'a'), _sale(20, 'b'), _void(30, 'a')],
  [_sale(10, 'a'), _sale(20, 'b'), _void(30, 'b')],
  [_sale(10), _void(20), _receipt(30)],
  [_sale(10), _void(20), _receipt(30), _sale(40, 'b')],
  [_sale(10), _void(20), _receipt(30), _f(ImeiEventKind.receipt, 1, 40, docType: ImeiDocType.goodsReceipts, doc: 'r2')],
  [_sale(10), _receipt(20)],
  [_sale(10), _receipt(20), _reversal(30, 'r20')],
  // a reversal stamped before what it reverses (a clock behind)
  [_sale(100), _void(95)],
  [_sale(100), _return(95, of: 's')],
  [_sale(100, 'a'), _sale(200, 'b'), _void(95, 'a')],
  [_sale(100, 'a'), _sale(200, 'b'), _void(95, 'b')],
];

/// Histories of units that start with an «in».
final _started = <List<ImeiFact>>[
  [_receipt(10), _sale(20), _void(30)],
  [_receipt(10), _sale(20, 'a'), _sale(21, 'b')],
  [_receipt(10), _registration(20), _sale(20)],
  [_registration(5), _receipt(10)],
  [_receipt(10), _sale(50, 'a'), _sale(59, 'b'), _void(60, 'b')],
  [_receipt(10), _sale(30, 'b'), _return(40, of: 'b'), _sale(20, 'a')],
  [_receipt(10), _reversal(20, 'r10'), _registration(30), _sale(30)],
  // a reversal stamped before what it reverses (a clock behind)
  [_receipt(100), _reversal(95, 'r100')],
  [_receipt(10), _sale(100), _void(95)],
  [_receipt(10), _sale(100), _return(95, of: 's'), _sale(200, 's2')],
];

const _reversalKinds = {ImeiEventKind.saleVoid, ImeiEventKind.return_, ImeiEventKind.receiptReversal};
