// IMEI ids on the 1.x line are the ids main (v8) computes for the same
// phone, byte for byte: unit id = naturalId('serial', [product_id,
// serial_key]) (main lib/core/ids/effect_key.dart), so two registers that
// record one phone offline write ONE row, and a v8 import keeps the ids.
// Event id = UUIDv5('imei_event:<doc_type>:<doc_line_id>:<serial_unit_id>:
// <kind>'): v8 imports the events with their ids and writes the implicit
// facts of 1.x (a void / return made on 1.1.8) as events with the same
// formula (E5 Р‑41 п. 5), so the vectors below are the cross-line contract.
//
// The unit vectors were computed by running main's own naturalId
// (`git show origin/main:lib/core/ids/effect_key.dart`, 2026-12-05); every
// vector matches Python's uuid.uuid5 with the same namespace.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dreampos/core/db/imei_state.dart';
import 'package:dreampos/core/ids/effect_key.dart';
import 'package:flutter_test/flutter_test.dart';

/// UUID v5 written from RFC 4122 §4.3, without package:uuid (as main's
/// test/registries/effect_key_vectors_test.dart).
String uuidV5(String namespace, String name) {
  final ns = [
    for (var i = 0; i < 32; i += 2) int.parse(namespace.replaceAll('-', '').substring(i, i + 2), radix: 16),
  ];
  final h = sha1.convert([...ns, ...utf8.encode(name)]).bytes.sublist(0, 16);
  h[6] = (h[6] & 0x0f) | 0x50;
  h[8] = (h[8] & 0x3f) | 0x80;
  final hex = h.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

const _pid = '0f3c2b1a-9d8e-4c7b-a6f5-e4d3c2b1a090';

void main() {
  test('the namespace is the one of main and of every v5+ effect id', () {
    expect(EffectKeyFormat.namespace, '6b1f9a52-3c4e-4d8b-9e57-2f0c8d1a7b33');
  });

  test('unit id = main naturalId(serial, [product_id, serial_key]): fixed vectors from main', () {
    const vectors = {
      ('p1', '490154203237518'): '69f703de-db48-5270-acc2-dcb5fc988f82',
      (_pid, '352099001761481'): 'd94357d1-c030-51f1-819c-5f827376010b',
      (_pid, '356938035643809'): 'b18964f4-3ed1-59ee-95fe-59066dbc95d8',
      ('8a1f5d0e-2b3c-4d5e-9f60-718293a4b5c6', '013960003316425'): '46d3fc3d-222e-5b9c-8835-094faaacc2eb',
    };
    for (final e in vectors.entries) {
      final (product, key) = e.key;
      expect(imeiUnitId(product, key), e.value, reason: '$product $key');
      expect(naturalId('serial', [product, key]), e.value);
      expect(uuidV5(EffectKeyFormat.namespace, 'serial:$product:$key'), e.value, reason: 'independent RFC 4122 v5');
    }
  });

  test('naturalId is main\'s: null / empty parts are *, the entity is checked', () {
    expect(naturalId('serial', [_pid, null]), uuidV5(EffectKeyFormat.namespace, 'serial:$_pid:*'));
    expect(naturalId('serial', [_pid, '']), '466bacdf-134e-55b9-a2c9-9dbc9df0b50a');
    expect(() => naturalId('Serial', ['x']), throwsArgumentError);
    expect(() => naturalId('serial', const []), throwsArgumentError);
    expect(uuid5Of('x:y'), uuidV5(EffectKeyFormat.namespace, 'x:y'));
  });

  test('event id = UUIDv5(imei_event:<doc_type>:<doc_line_id>:<serial_unit_id>:<kind>)', () {
    expect(imeiEventId('sales', 'line-1', 'unit-1', 'sale'), '0609527f-34c0-56d5-8b74-9005158bdf89');
    expect(imeiEventId('sales', 'line-1', 'unit-1', 'sale'),
        uuidV5(EffectKeyFormat.namespace, 'imei_event:sales:line-1:unit-1:sale'));
    // a reversal is another row (another kind), never the same id
    expect(imeiEventId('sales', 'line-1', 'unit-1', 'sale_void'), isNot(imeiEventId('sales', 'line-1', 'unit-1', 'sale')));
  });

  // Cross-line vectors (Python uuid.uuid5, namespace above): the events of
  // one phone's sale, its void, its return and the write-off of a return
  // without restock, as this build writes them and as the implicit facts
  // (and v8's import of them) name them.
  test('event ids of a sale, its void, its return and the write-off of a return: fixed vectors', () {
    const unit = 'd94357d1-c030-51f1-819c-5f827376010b'; // imeiUnitId(_pid, '352099001761481')
    const saleLine = 'a3c1e5f7-0b2d-4e6f-8a1c-3e5f7a9b1d2f';
    const returnLine = '7e9a1c3e-5f7a-4b1d-8f2a-4c6e8a0b2d4f';
    const receiptLine = '5b7d9f1a-3c5e-4a7b-9d1f-2b4d6f8a0c1e';
    expect(imeiUnitId(_pid, '352099001761481'), unit);
    final vectors = {
      (ImeiDocType.sales, saleLine, ImeiEventKind.sale): 'cc94634c-0ed8-5fd9-ba55-b4d4ce6cfb60',
      (ImeiDocType.sales, saleLine, ImeiEventKind.saleVoid): '4b849ef8-ca23-5f1f-bf8c-55afbb8dd557',
      (ImeiDocType.returns, returnLine, ImeiEventKind.return_): '00efbde1-634c-55bb-b4ee-7e715297d31f',
      (ImeiDocType.returns, returnLine, ImeiEventKind.writeoff): '5af67ea3-8599-53f4-9c7d-988d7de77ebd',
      (ImeiDocType.legacyManual, unit, ImeiEventKind.inventory): '0aef1cda-e607-5c24-8fbe-b73f79344a50',
      (ImeiDocType.goodsReceipts, receiptLine, ImeiEventKind.receipt): 'cdbcac73-53e9-5f42-8f8c-f8a01649929a',
    };
    for (final e in vectors.entries) {
      final (docType, line, kind) = e.key;
      expect(imeiEventId(docType, line, unit, kind), e.value, reason: '$docType $kind');
      expect(uuidV5(EffectKeyFormat.namespace, 'imei_event:$docType:$line:$unit:$kind'), e.value,
          reason: 'independent RFC 4122 v5');
    }
    // the implicit facts of a sale voided / returned without restock on a
    // register on 1.1.8 carry exactly these ids
    final sale = ImeiFact(
        id: vectors[(ImeiDocType.sales, saleLine, ImeiEventKind.sale)]!,
        serialUnitId: unit,
        kind: ImeiEventKind.sale,
        qty: -1,
        docType: ImeiDocType.sales,
        docId: 'sale-1',
        docLineId: saleLine,
        effectAt: 100);
    final voided = implicitImeiFacts([sale], sales: {'sale-1': (status: 'voided', updatedAt: 200)}, lineReturns: const {});
    expect(voided.single.id, '4b849ef8-ca23-5f1f-bf8c-55afbb8dd557');
    final returned = implicitImeiFacts([sale],
        sales: {'sale-1': (status: 'returned', updatedAt: 200)},
        lineReturns: {
          saleLine: [(returnId: 'return-1', returnItemId: returnLine, createdAt: 300, restock: false)]
        });
    expect(returned.map((f) => f.id), ['00efbde1-634c-55bb-b4ee-7e715297d31f', '5af67ea3-8599-53f4-9c7d-988d7de77ebd']);
  });
}
