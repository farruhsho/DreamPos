// IMEI ids on the 1.x line are the ids main (v8) computes for the same
// phone, byte for byte: unit id = naturalId('serial', [product_id,
// serial_key]) (main lib/core/ids/effect_key.dart), so two registers that
// record one phone offline write ONE row, and a v8 import keeps the ids.
//
// The vectors were computed by running main's own naturalId
// (`git show origin/main:lib/core/ids/effect_key.dart`, 2026-12-05) and
// match Python's uuid.uuid5 with the same namespace.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dreampos/core/ids/effect_key.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_number.dart';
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

  test('event id = UUIDv5(imei_event:<doc_type>:<doc_line_id>:<unit_id>:<kind>)', () {
    expect(imeiEventId('sales', 'line-1', 'unit-1', 'sale'), '0609527f-34c0-56d5-8b74-9005158bdf89');
    expect(imeiEventId('sales', 'line-1', 'unit-1', 'sale'),
        uuidV5(EffectKeyFormat.namespace, 'imei_event:sales:line-1:unit-1:sale'));
    // a reversal is another row (another kind), never the same id
    expect(imeiEventId('sales', 'line-1', 'unit-1', 'sale_void'), isNot(imeiEventId('sales', 'line-1', 'unit-1', 'sale')));
  });
}
