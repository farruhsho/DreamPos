// Screenshots of a sale from the phone at 390x844 (docs/MOBILE.md «Продажа с
// телефона»): no shift → the camera says why, open the shift, the camera
// (a fake one feeds a plain product, a weighed one and the plain one again),
// the weight asked after the camera, the till, the receipt page, the
// payment, the success window with «Поделиться чеком», the «Склад» tiles.
// Run: SCREENSHOTS=1 SCREENSHOTS_DIR=<dir> SCREENSHOTS_LOCALE=uz \
//   flutter test test/ux/phone_sale_shots_test.dart
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/hardware/camera/camera_scan.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m08_pos/application/providers.dart' show receiptSharerProvider;
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

/// Feeds [codes] to the till as the scanner page would, then closes.
class _Camera extends CameraScanner {
  List<String> codes = const [];
  final feedback = <ScanFeedback>[];

  @override
  Future<String?> scanOne(BuildContext context, {String? title}) async => null;

  @override
  Future<void> scanMany(BuildContext context, {required ScanHandler onCode, String? title}) async {
    for (final c in codes) {
      feedback.add(await onCode(c));
    }
  }
}

/// The demo store with its shift closed (the phone opens its own).
Future<void> _closeShift(AppDatabase db) async {
  final svc = ShiftService(db);
  final shift = await svc.currentShift();
  final owner = await (db.select(db.users)..where((u) => u.role.equals(Role.owner.name))).getSingle();
  if (shift != null) await svc.close(shiftId: shift.id, userId: owner.id, countedCash: 0);
}

void main() {
  testWidgets(
    'capture a phone sale',
    (tester) async {
      final camera = _Camera();
      final h = await UxHarness.start(
        tester,
        size: 'phone',
        seed: _closeShift,
        overrides: [
          cameraScanSupportProvider.overrideWithValue(true),
          cameraScannerProvider.overrideWithValue(camera),
          receiptSharerProvider.overrideWithValue((db, saleId, {copy = false}) async {}),
        ],
      );
      final l = L.of(h.locale);
      final problems = <String>[];
      Future<void> shot(String name) async {
        final errs = await h.shot('sale_$name');
        if (errs.isNotEmpty) problems.add('$name: ${errs.first.split('\n').first}');
      }

      Future<void> quiet() async {
        await tester.pump(const Duration(seconds: 7));
        await h.settle(3);
      }

      final products = (await tester.runAsync(() => h.db.select(h.db.products).get()))!;
      final plain = products.firstWhere((p) => p.unit == 'pcs' && p.barcode != null && p.stockQty > 2);
      final weighed = products.firstWhere((p) => p.unit == 'kg' && p.barcode != null);

      await h.go('/pos');
      await shot('01_no_shift');
      await tester.tap(find.byKey(const Key('pos-camera-bar')));
      await h.settle(3);
      await shot('02_camera_needs_shift');
      await quiet();

      await tester.tap(find.byKey(const Key('pos-open-shift')));
      await h.settle();
      await shot('03_open_shift');
      await tester.tap(find.text(l.posOpenShift).last);
      await h.settle();
      await quiet();

      camera.codes = [plain.barcode!, weighed.barcode!, plain.barcode!];
      await tester.tap(find.byKey(const Key('pos-camera-bar')));
      await h.settle();
      expect(camera.feedback.map((f) => f.kind), [ScanFeedbackKind.ok, ScanFeedbackKind.info, ScanFeedbackKind.ok]);
      await shot('04_weight_after_camera');
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '0,75');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await h.settle();
      await shot('05_till');

      await tester.tap(find.byKey(const Key('pos-open-cart')));
      await h.settle();
      await shot('06_receipt_page');
      await tester.tap(find.byKey(const Key('pos-pay')));
      await h.settle();
      await shot('07_payment');
      // a round banknote sum above the total: the change shows
      final total = plain.price * 2 + (weighed.price * 0.75).round();
      await tester.enterText(find.byKey(const Key('pay-cash')), '${(total ~/ 100000 + 1) * 100000}');
      await h.settle(2);
      await tester.tap(find.byKey(const Key('pay-confirm')));
      await h.settle();
      await shot('08_success_share');
      await tester.tap(find.byKey(const Key('success-share')));
      await h.settle(2);
      await tester.tap(find.text(l.posNewSale));
      await h.settle();

      await h.go('/inventory');
      await shot('09_stock_tiles');

      // a small phone (360x640): the till and the empty receipt page
      tester.view.physicalSize = const Size(360, 640);
      await h.go('/pos');
      await shot('10_till_360');
      await tester.tap(find.byKey(const Key('pos-open-cart')));
      await h.settle();
      await shot('11_receipt_page_360');
      await h.finish();
      // ignore: avoid_print
      print(problems.isEmpty ? 'RENDER OK' : 'RENDER PROBLEMS:\n${problems.join('\n')}');
      expect(problems, isEmpty);
    },
    skip: !screenshotsEnabled,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
