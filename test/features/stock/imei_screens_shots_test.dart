// Screenshots of the IMEI screens of phone shops (ux harness):
//   SCREENSHOTS=1 flutter test test/features/stock/imei_screens_shots_test.dart
//   SCREENSHOTS=1 SCREENSHOTS_LOCALE=uz flutter test test/features/stock/imei_screens_shots_test.dart
// Files: build/screens/<size>_imei_*.png (…_uz.png) at 1440×900, 1024×768
// and 390×844: the receipt line with «IMEI: 1 из 2» and the scan dialog
// («Отсканировано 1 из 2»), the till's «Сканируйте IMEI» (required) with a
// sold phone's error, the receipt with an IMEI line, «Узнать по IMEI» with
// the card of a sold phone, «IMEI не найден», «Добавить IMEI».
// The test fails on any overflow or render error.
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:dreampos/app/app_hooks.dart';
import 'package:dreampos/app/routes.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/hardware/camera/camera_scan.dart';
import 'package:dreampos/features/stock/imei_add.dart';
import 'package:dreampos/features/stock/imei_card.dart';
import 'package:dreampos/features/stock/stock_phone.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_number.dart';
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart' show cartProvider;
import 'package:dreampos/modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/imei_fixture.dart';
import '../../ux/harness.dart';

const _phoneCode = '4006381333931';
const _offerName = 'Samsung Galaxy A55, 256 ГБ, ОЗУ 8 ГБ, Голубой';

/// A phone shop's phones on top of the demo store: an iPhone received from
/// a supplier with IMEIs (two in stock, one sold to a customer), a Galaxy
/// in stock without IMEIs.
Future<void> _seedPhones(AppDatabase db) async {
  setPhoneShop(db, true);
  final owner = await (db.select(db.users)..where((u) => u.role.equals('owner'))).get().then((u) => u.first);
  final shift = await (db.select(db.shifts)..where((s) => s.status.equals('open'))).getSingle();
  final sup = newId();
  await db.into(db.suppliers).insert(SuppliersCompanion.insert(id: sup, name: 'Mobile Distribution'));
  final phone = await phoneProduct(db, 'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный', price: 12990000, cost: 11000000);
  await (db.update(db.products)..where((t) => t.id.equals(phone.id)))
      .write(const ProductsCompanion(barcode: Value(_phoneCode), warrantyMonths: Value(12)));
  await ReceiptService(db).post(lines: [
    ReceiptLineInput(
      productId: phone.id,
      qty: 3,
      unitCost: 11000000,
      imeis: [ImeiPair(imeiOf(1), imeiOf(51)), ImeiPair(imeiOf(2), imeiOf(52)), ImeiPair(imeiOf(3))],
    ),
  ], supplierId: sup, userId: owner.id);
  final buyer = await (db.select(db.customers)).get().then((c) => c.first);
  await sellPhone(db, phone.id, imeiOf(2), cashierId: owner.id, shiftId: shift.id, price: 12990000, customerId: buyer.id);
  await phoneProduct(db, _offerName, price: 5490000, cost: 4500000, stock: 3);
}

void main() {
  setUp(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets('IMEI: receipt capture, the till prompt, the card, not found, «Добавить IMEI»', (tester) async {
    final h = await UxHarness.start(tester, seed: _seedPhones, overrides: [
      ...appHookOverrides,
      phoneShopProvider.overrideWithValue(true),
      cameraScanSupportProvider.overrideWithValue(true),
    ]);
    final l = L.of(h.locale);
    final errors = <String, List<String>>{};
    Future<void> shot(String name) async {
      final e = await h.shot(name);
      if (e.isNotEmpty) errors['${h.sizeName}_$name'] = e;
    }

    Future<void> tap(Finder f, [int rounds = 6]) async {
      await tester.ensureVisible(f.first);
      await tester.pump();
      await tester.tap(f.first, warnIfMissed: false);
      await h.settle(rounds);
    }

    Future<void> submit(Finder f, String text, [int rounds = 8]) async {
      await tester.enterText(f.first, text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await h.settle(rounds);
    }

    final imeiField = find.byKey(const ValueKey('imei-field'));
    final offer = (await tester.runAsync(
        () => (h.db.select(h.db.products)..where((p) => p.name.equals(_offerName))).getSingle()))!;

    for (final size in ['desktop', 'tablet', 'phone']) {
      h.setSize(size);

      // ---- goods receipt: two phones, one IMEI scanned
      h.container.read(stockPhoneSectionProvider.notifier).open(StockSection.receipt);
      await h.go(AppRoutes.stockBalances);
      final scan = find.widgetWithText(TextField, size == 'phone' ? l.invScanShort : l.invScanLong);
      await submit(scan, _phoneCode);
      await submit(scan, _phoneCode);
      await submit(scan, imeiOf(4));
      await shot('imei_receipt_line');
      await tap(find.byKey(const ValueKey('receipt-imei-1')), 8);
      await submit(imeiField, imeiOf(1));
      await shot('imei_receipt_capture');
      await tap(find.byTooltip(l.commonClose).last);

      // ---- the till: the box barcode asks the IMEI (required)
      await h.go(AppRoutes.pos);
      final search = find.byKey(const Key('pos-search'));
      await submit(search, _phoneCode, 10);
      await shot('imei_pos_prompt');
      await submit(imeiField, imeiOf(2), 10);
      await shot('imei_pos_sold');
      await submit(imeiField, imeiOf(3), 10);
      await submit(search, imeiOf(1), 10);
      await shot('imei_pos_lines');

      // ---- «Узнать по IMEI»: the sold phone, then an unknown IMEI
      final ctx = tester.element(find.byType(Scaffold).first);
      // ignore: unawaited_futures
      openImeiLookup(ctx, query: imeiOf(2));
      await h.settle(12);
      await shot('imei_card');
      if (size != 'desktop') {
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -700));
        await h.settle(4);
        await shot('imei_card_history');
      }
      await tester.enterText(find.byKey(const ValueKey('imei-lookup-field')), imeiOf(99));
      await h.settle(10);
      await shot('imei_not_found');

      // ---- «Добавить IMEI» for phones already in stock
      final ref = tester.element(find.byType(ImeiLookupPage)) as WidgetRef;
      // ignore: unawaited_futures
      showAddImeiDialog(tester.element(find.byType(ImeiLookupPage)), ref, offer);
      await h.settle(8);
      await submit(imeiField, imeiOf(21));
      await shot('imei_add');
      await tap(find.byTooltip(l.commonClose).last);
      await tap(find.byType(BackButton).first);

      // leave the till empty for the next size
      h.container.read(cartProvider.notifier).clear();
      h.container.read(stockPhoneSectionProvider.notifier).open(null);
      await h.go(AppRoutes.dashboard);
    }
    await h.finish();
    expect(errors, isEmpty, reason: errors.entries.map((e) => '${e.key}: ${e.value.first}').join('\n'));
  }, skip: !screenshotsEnabled, timeout: const Timeout(Duration(minutes: 10)));
}
