import 'package:dreampos/core/barcode/scan_code.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const gs = '\u001d';

  test('blank code has no candidates; raw code always first', () {
    expect(scanCodeCandidates('   '), isEmpty);
    expect(scanCodeCandidates(' 4780001234567 ').first, '4780001234567');
  });

  test('UPC-A (camera, 12 digits) <-> EAN-13 with a leading 0 (HID)', () {
    expect(scanCodeCandidates('012345678905'), ['012345678905', '0012345678905']);
    expect(scanCodeCandidates('0012345678905'), ['0012345678905', '012345678905']);
    // An EAN-13 that does not start with 0 has no other spelling.
    expect(scanCodeCandidates('4780001234567'), ['4780001234567']);
  });

  test('EAN-8 stays as is', () {
    expect(scanCodeCandidates('96385074'), ['96385074']);
  });

  test('GS1 DataMatrix marking code (Asl belgisi): GTIN-14 -> EAN-13', () {
    // 01 <GTIN-14> 21 <serial> GS 93 <crypto tail>
    const raw = '0104780069000130215Z8!fG3kL1p${gs}93dGVz';
    final c = scanCodeCandidates(raw);
    expect(c.first, raw);
    expect(c, contains('04780069000130'));
    expect(c, contains('4780069000130'));
    expect(c.indexOf('04780069000130'), lessThan(c.indexOf('4780069000130')));
  });

  test('GS1 with symbology identifier and leading FNC1, AI 91/92', () {
    const raw = ']d2${gs}010460123456789021ABCDEFGHIJKLM${gs}91EE07${gs}92abcdefghij';
    final c = scanCodeCandidates(raw);
    expect(gs1Gtin(raw), '04601234567890');
    expect(c, containsAll(['04601234567890', '4601234567890']));
  });

  test('GTIN-14 of an EAN-8 and of a UPC-A', () {
    expect(scanCodeCandidates('01000000963850742112345'), containsAll(['00000096385074', '96385074']));
    final upc = scanCodeCandidates('010001234567890521X');
    expect(upc, containsAll(['00012345678905', '0012345678905', '012345678905']));
  });

  test('GS1 Digital Link QR carries the GTIN in its path', () {
    final c = scanCodeCandidates('https://id.gs1.org/01/04780069000130/21/ABC123');
    expect(c, contains('4780069000130'));
  });

  test('arbitrary QR text and a plain 16-digit number stay raw', () {
    expect(scanCodeCandidates('WIFI:S:shop;T:WPA;P:secret;;'), ['WIFI:S:shop;T:WPA;P:secret;;']);
    expect(gs1Gtin('0104780069000130'), isNull, reason: 'AI 01 without anything after it is just a number');
    expect(scanCodeCandidates('ABC-123'), ['ABC-123']);
  });
}
