// Fixed vectors of the effect id formulas (DATABASE_SCHEMA §1.1, §1.9,
// §5.0.3; SYSTEM_ARCHITECTURE ПР-104; DEVELOPMENT_ROADMAP §3.1 row 1).
//
// The four legacy ids are stored in user databases since v5: their values
// must never change. The new-key vectors pin the formula of
// lib/core/ids/effect_key.dart, and an independent UUID v5 (SHA-1, RFC 4122)
// shows that both use the registry namespace.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/ids/effect_key.dart';
import 'package:flutter_test/flutter_test.dart';

const _id = '0f3c2b1a-9d8e-4c7b-a6f5-e4d3c2b1a090';

/// UUID v5 written from RFC 4122 §4.3, without package:uuid.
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

void main() {
  test('the namespace is the one effectId has used since v5', () {
    expect(EffectKeyFormat.namespace, '6b1f9a52-3c4e-4d8b-9e57-2f0c8d1a7b33');
  });

  test('legacy effect ids are frozen (stored in user databases)', () {
    const frozen = {
      'receipt_reversal': '3e1717ad-0e6e-5e4a-874d-16aa38bc59f7',
      'inventory_count': 'd8adce7d-b320-5b90-ab5b-44f7a7df979b',
      'payment_cancel': '4d03d6e1-1bd6-5280-8934-004e370857e5',
      'warranty_replacement': 'da5d386b-4efc-5c88-983a-afa728df98c9',
    };
    expect(LegacyEffectKinds.all, frozen.keys.toSet());
    for (final e in frozen.entries) {
      expect(effectId(e.key, _id), e.value, reason: 'database.dart effectId(${e.key})');
      expect(legacyEffectId(e.key, _id), e.value, reason: 'effect_key.dart legacyEffectId(${e.key})');
      expect(uuidV5(EffectKeyFormat.namespace, '${e.key}:$_id'), e.value);
    }
    expect(() => legacyEffectId('stock', _id), throwsArgumentError);
  });

  test('effectKey / reversalId vectors', () {
    expect(effectKey('goods_receipts', _id, 'stock', 1), '60a30532-98eb-58d8-9fa9-d17bac81c6ab');
    expect(effectKey('goods_receipts', _id, 'stock', 1, 0), '74ba935d-a1b2-5303-af71-38ecfe3f08dd');
    expect(effectKey('stock_transfers', _id, 'ship_out', 2, 'ship.1'), 'f0feef3e-3e2d-5706-8d60-8bdca8d99951');
    expect(effectKey('goods_receipts', _id, 'void.stock', 1), 'd4a20785-4687-567d-9160-be4b98b755c8');
    expect(reversalId('goods_receipts', _id), '856f8d4e-323d-5996-8073-76a0f7cc4149');
    expect(effectKey('goods_receipts', _id, 'stock', 1), uuidV5(EffectKeyFormat.namespace, 'goods_receipts:$_id:stock:1'));
    expect(effectKey('goods_receipts', _id, 'stock', 1, 0),
        uuidV5(EffectKeyFormat.namespace, 'goods_receipts:$_id:stock:1:0'));
    expect(reversalId('goods_receipts', _id), uuidV5(EffectKeyFormat.namespace, 'reversal:goods_receipts:$_id'));
  });

  test('the three input families never collide (DB §1.1)', () {
    // legacy "<kind>:<id>" has 1 colon before the id; reversal starts with
    // "reversal:" (not a doc type); new keys start with a doc type and have
    // at least 3 colons outside the id.
    expect(DocTypes.documents.contains(EffectKeyFormat.reversalPrefix), isFalse);
    expect(LegacyEffectKinds.all.intersection(DocTypes.documents), isEmpty);
    expect(LegacyEffectKinds.all.contains(EffectKeyFormat.reversalPrefix), isFalse);
    for (final k in LegacyEffectKinds.all) {
      expect(legacyEffectId(k, _id), isNot(effectKey('goods_receipts', _id, 'stock', 1)));
    }
  });

  test('validation: unknown doc types and kinds, void.void, bad line refs', () {
    expect(() => effectKey('sale', _id, 'stock', 1), throwsArgumentError, reason: 'doc_type is the table name (С-2)');
    expect(() => effectKey('sales', _id, 'no_such_kind', 1), throwsArgumentError);
    expect(() => effectKey('sales', _id, 'void.void.stock', 1), throwsArgumentError);
    expect(() => effectKey('sales', _id, 'stock', -1), throwsArgumentError);
    expect(() => effectKey('sales', _id, 'stock', ''), throwsArgumentError);
    expect(() => effectKey('sales', '', 'stock', 1), throwsArgumentError);
    expect(() => reversalId('customer_ledger', _id), throwsArgumentError);
    expect(effectKey('gift_cards', _id, 'adjust', 'fix:20261201'), isNotEmpty);
    expect(effectKey('sales', _id, 'gl.sale.revenue', 1), isNotEmpty);
    expect(effectKey('write_offs', _id, 'gl.wo.damage', 1), isNotEmpty);
    expect(effectKey('sales', _id, 'void.gl.sale.revenue', 1), isNotEmpty);
    expect(mirrorOf('sale.pay'), 'void.sale.pay');
    expect(() => mirrorOf('void.sale.pay'), throwsArgumentError);
    expect(isMirrorKind('void.stock'), isTrue);
  });
}
