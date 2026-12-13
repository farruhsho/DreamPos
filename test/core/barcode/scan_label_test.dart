// Several codes in one view (a phone box label): what each code is, and
// which one the screen gets (lib/core/barcode/scan_label.dart).
import 'package:dreampos/core/barcode/scan_label.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_number.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/imei_fixture.dart';

/// [twelve] digits with the EAN-13 check digit.
String ean13(String twelve) {
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    final d = twelve.codeUnitAt(i) - 0x30;
    sum += i.isOdd ? d * 3 : d;
  }
  return '$twelve${(10 - sum % 10) % 10}';
}

void main() {
  final ean = ean13('460123456789'); // the phone's box barcode
  final ean2 = ean13('460123456790'); // another product
  final imei1 = imeiOf(123450, prefix: '35'); // same TAC as imei2
  final imei2 = imeiOf(123451, prefix: '35');
  const sn = 'R58W12ABCDE';

  group('classifyScanCode', () {
    test('EAN-13 / EAN-8 / UPC-A / GTIN-14 with a valid check digit is a product code', () {
      expect(classifyScanCode(ean), ScanCodeKind.product);
      expect(classifyScanCode('4006381333931'), ScanCodeKind.product);
      expect(classifyScanCode('96385074'), ScanCodeKind.product); // EAN-8
      expect(classifyScanCode('036000291452'), ScanCodeKind.product); // UPC-A
      expect(classifyScanCode('0$ean'), ScanCodeKind.product); // GTIN-14
      // a wrong check digit: not a product code (unless the catalog knows it)
      final bad = '${ean.substring(0, 12)}${(int.parse(ean[12]) + 1) % 10}';
      expect(classifyScanCode(bad), ScanCodeKind.other);
      expect(classifyScanCode(bad, known: true), ScanCodeKind.product);
    });

    test('15 digits with the Luhn digit are an IMEI, separators allowed; the IMEI rule matches the domain', () {
      expect(classifyScanCode(imei1), ScanCodeKind.imei);
      expect(classifyScanCode('${imei1.substring(0, 8)}-${imei1.substring(8)}'), ScanCodeKind.imei);
      for (var n = 0; n < 200; n++) {
        final x = imeiOf(n * 7919);
        expect(imeiDigitsOf(x) != null, ImeiNumber.isValid(x), reason: x);
        final broken = '${x.substring(0, 14)}${(int.parse(x[14]) + 3) % 10}';
        expect(imeiDigitsOf(broken) != null, ImeiNumber.isValid(broken), reason: broken);
      }
      // a known code that is an IMEI stays an IMEI
      expect(classifyScanCode(imei1, known: true), ScanCodeKind.imei);
    });

    test('letters and digits are a serial number; anything else is other', () {
      expect(classifyScanCode(sn), ScanCodeKind.serial);
      expect(classifyScanCode('SM-A556E'), ScanCodeKind.other); // a model with a dash
      expect(classifyScanCode('12345'), ScanCodeKind.other);
      expect(classifyScanCode('https://example.com/x'), ScanCodeKind.other);
    });

    test('a GS1 marking code carries a product', () {
      expect(classifyScanCode('010460123456789021ABC\u001d93XYZ'), ScanCodeKind.product);
    });
  });

  group('IMEIs of one phone', () {
    test('same TAC; consecutive; IMEI 1 is the smaller', () {
      expect(sameImeiPhone(imei1, imei2), isTrue);
      expect(sameImeiPhone(imei1, imeiOf(5, prefix: '86')), isFalse);
      expect(consecutiveImeis(imei2, imei1), isTrue);
      expect(consecutiveImeis(imei1, imeiOf(123452, prefix: '35')), isFalse);
      expect(orderImeiPair(imei2, imei1), (imei1, imei2));
    });
  });

  group('pickScanCodes', () {
    test('one code is taken whatever it is', () {
      for (final e in ScanExpect.values) {
        final p = pickScanCodes([sn], e);
        expect(p, isA<ScanPickOne>(), reason: '$e');
        expect((p as ScanPickOne).label.primary, sn);
      }
    });

    test('a phone label (EAN + IMEI 1 + IMEI 2 + S/N): product → the EAN with both IMEIs', () {
      final p = pickScanCodes([sn, imei2, ean, imei1], ScanExpect.product) as ScanPickOne;
      expect(p.label.primary, ean);
      expect(p.label.product, ean);
      expect(p.label.imeis, [imei1, imei2]);
      expect(p.label.others, [sn]);
      expect(p.label.isLabel, isTrue);
    });

    test('a phone label: IMEI → the phone (IMEI 1 first, also when read swapped) with its EAN', () {
      for (final order in [
        [ean, imei1, imei2, sn],
        [imei2, sn, imei1, ean],
      ]) {
        final p = pickScanCodes(order, ScanExpect.imei) as ScanPickOne;
        expect(p.label.primary, imei1, reason: '$order');
        expect(p.label.imeis, [imei1, imei2]);
        expect(p.label.product, ean);
      }
    });

    test('IMEI expected, the window holds the EAN and the S/N only: point at the IMEI', () {
      expect(pickScanCodes([ean, sn], ScanExpect.imei), isA<ScanPickNoImei>());
    });

    test('two products\' EANs: the user chooses', () {
      final p = pickScanCodes([ean, ean2], ScanExpect.product);
      expect(p, isA<ScanPickChoose>());
      expect((p as ScanPickChoose).codes, [ean, ean2]);
    });

    test('product expected, IMEIs only (the barcode out of the window): the phone\'s IMEIs', () {
      final p = pickScanCodes([imei2, imei1, sn], ScanExpect.product) as ScanPickOne;
      expect(p.label.primary, imei1);
      expect(p.label.imeis, [imei1, imei2]);
      expect(p.label.product, isNull);
    });

    test('IMEIs of two phones (different models): the user chooses among the IMEIs', () {
      final other = imeiOf(777, prefix: '86');
      expect(pickScanCodes([imei1, other], ScanExpect.imei), isA<ScanPickChoose>());
      final p = pickScanCodes([imei1, imei2, other, ean], ScanExpect.imei) as ScanPickChoose;
      expect(p.codes, [imei1, imei2, other]);
      // tapping one takes its partner along
      final chosen = chosenScanLabel(imei2, [imei1, imei2, other, ean]);
      expect(chosen.primary, imei2);
      expect(chosen.imeis, [imei1, imei2]);
    });

    test('two boxes of one model (4 IMEIs, one TAC): a tap takes the consecutive partner when it is clear', () {
      final a1 = imeiOf(500, prefix: '35'), a2 = imeiOf(501, prefix: '35');
      final b1 = imeiOf(600, prefix: '35'), b2 = imeiOf(601, prefix: '35');
      expect(pickScanCodes([a1, a2, b1, b2], ScanExpect.imei), isA<ScanPickChoose>());
      expect(chosenScanLabel(b1, [a1, a2, b1, b2]).imeis, [b1, b2]);
      expect(chosenScanLabel(a2, [a1, a2, b1, b2]).imeis, [a1, a2]);
      // boxes numbered back to back (501 and 502 follow each other too): the
      // tapped number alone; its IMEI 2 is joined by the next scan
      final c1 = imeiOf(502, prefix: '35');
      expect(chosenScanLabel(a2, [a1, a2, c1]).imeis, [a2]);
    });

    test('a code the catalog knows (an internal Code 128) counts as the product code', () {
      const internal = 'PH-0042';
      expect(pickScanCodes([internal, sn], ScanExpect.product), isA<ScanPickChoose>());
      final p = pickScanCodes([internal, sn], ScanExpect.product, known: {internal}) as ScanPickOne;
      expect(p.label.primary, internal);
    });

    test('any code expected: several codes are always a choice', () {
      expect(pickScanCodes([ean, imei1], ScanExpect.any), isA<ScanPickChoose>());
    });

    test('duplicates and blanks are dropped', () {
      final p = pickScanCodes([' $ean', ean, '', '  '], ScanExpect.product) as ScanPickOne;
      expect(p.label.codes, [ean]);
    });
  });

  test('ScanLabel.single: one code, classified', () {
    expect(ScanLabel.single(imei1).imeis, [imei1]);
    expect(ScanLabel.single(ean).product, ean);
    expect(ScanLabel.single(sn).others, [sn]);
    expect(ScanLabel.single(sn).isLabel, isFalse);
  });
}
