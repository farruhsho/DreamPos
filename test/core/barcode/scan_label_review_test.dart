// Review fixes of the phone label rules (lib/core/barcode/scan_label.dart):
// the MEID next to the IMEI is no product code, a product's own barcode
// never takes an IMEI, two numbers of one model that do not follow each
// other are not sure to be one phone, a label read again completes the one
// before.
import 'package:dreampos/core/barcode/scan_label.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/imei_fixture.dart';

void main() {
  const ean = '4006381333931';
  final imei1 = imeiOf(123450);
  final imei2 = imeiOf(123451);
  const sn = 'R58W12ABCDE';

  /// An IMEI whose first 14 digits (its MEID) pass the GTIN-14 check by
  /// chance, with its consecutive IMEI 2.
  (String, String) meidPhone() {
    for (var n = 1000;; n += 2) {
      final a = imeiOf(n);
      if (gs1CheckDigitValid(a.substring(0, 14))) return (a, imeiOf(n + 1));
    }
  }

  group('MEID', () {
    test('the MEID printed next to IMEI 1 is never the product code', () {
      final (a, b) = meidPhone();
      final meid = a.substring(0, 14);
      expect(isProductBarcode(meid), isTrue, reason: 'the GTIN check alone takes it');
      expect(isMeidOf(meid, [a, b]), isTrue);
      expect(isMeidOf(meid, [imei1]), isFalse);
      // the EAN out of the window: the phone, not «Создать товар» with the MEID
      final p = pickScanCodes([a, b, meid, sn], ScanExpect.product) as ScanPickOne;
      expect(p.label.primary, a);
      expect(p.label.product, isNull);
      expect(p.label.imeis, [a, b]);
      // the EAN in view: no needless choice between the EAN and the MEID
      final q = pickScanCodes([ean, a, b, meid], ScanExpect.product) as ScanPickOne;
      expect(q.label.product, ean);
      expect(q.label.products, [ean]);
      // a code the catalog knows stays a product code
      final k = pickScanCodes([a, b, meid], ScanExpect.product, known: {meid}) as ScanPickOne;
      expect(k.label.product, meid);
    });
  });

  group('ScanExpect.barcode (a product card\'s barcode field)', () {
    test('never an IMEI: the EAN of the label, a hint when only IMEIs are in view', () {
      final p = pickScanCodes([imei1, ean, imei2, sn], ScanExpect.barcode) as ScanPickOne;
      expect(p.label.primary, ean);
      expect(pickScanCodes([imei1, imei2], ScanExpect.barcode), isA<ScanPickNoProduct>());
      expect(pickScanCodes([imei1], ScanExpect.barcode), isA<ScanPickNoProduct>());
      // an internal code with an IMEI next to it: that code
      final q = pickScanCodes([imei1, 'PH-0042'], ScanExpect.barcode) as ScanPickOne;
      expect(q.label.primary, 'PH-0042');
      // several non-IMEI codes, none a product: the user taps one
      final c = pickScanCodes([imei1, sn, 'PH-0042'], ScanExpect.barcode) as ScanPickChoose;
      expect(c.codes, [sn, 'PH-0042']);
      // the MEID is not offered either
      final (a, b) = meidPhone();
      expect(pickScanCodes([a, b, a.substring(0, 14)], ScanExpect.barcode), isA<ScanPickNoProduct>());
    });
  });

  group('one phone or two boxes', () {
    test('consecutive numbers are sure; one model numbered apart is not (the screen asks)', () {
      final sure = (pickScanCodes([ean, imei1, imei2], ScanExpect.product) as ScanPickOne).label;
      expect(sure.imeisSure, isTrue);
      // box A's IMEI and box B's IMEI of the same model, A's IMEI 2 out of view
      final b1 = imeiOf(200000);
      final mixed = (pickScanCodes([ean, imei1, b1], ScanExpect.product) as ScanPickOne).label;
      expect(mixed.imeis, [imei1, b1]);
      expect(mixed.imeisSure, isFalse);
      final tapped = chosenScanLabel(b1, [imei1, b1]);
      expect(tapped.imeisSure, isFalse);
      expect(ScanLabel.single(imei1).imeisSure, isTrue);
    });
  });

  test('completing: the codes handled before ride along', () {
    final l = ScanLabel.of(ean, [ean, imei1, imei2]);
    expect(l.completes, isFalse);
    expect(l.repeatsPrimary, isFalse);
    final c = l.completing({ean});
    expect(c.completes, isTrue);
    expect(c.repeatsPrimary, isTrue);
    expect(c.imeis, [imei1, imei2]);
    expect(l.completing({imei1}).repeatsPrimary, isFalse);
  });
}
