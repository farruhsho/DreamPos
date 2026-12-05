// The status of an IMEI unit is derived from its events (imei_state.dart):
// order-independent net count, the latest «out» decides between sold /
// written off / receipt reversed, anomalies of two registers offline.
import 'package:dreampos/core/db/imei_state.dart';
import 'package:flutter_test/flutter_test.dart';

ImeiFact _f(String kind, int qty, int at, {String docType = 'sales', String doc = 'd', String line = 'l', String? id}) =>
    ImeiFact(
        id: id ?? '$kind-$at-$doc',
        unitId: 'u',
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
    unitId: 'u',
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
      expect(deriveImeiState(perm).status, ImeiStatus.inStock);
    }
    // a sale recorded with a clock behind the receipt: still sold
    expect(deriveImeiState([_sale(5), _receipt(10)]).status, ImeiStatus.sold);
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
}
