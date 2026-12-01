// Visual QA screenshots for the POS (run with SCREENSHOTS=1).
import 'dart:async';

import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart' show DocTypes;
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/app/approval_dialog.dart';
import 'package:dreampos/modules/m01_tenancy/domain/settings_logic.dart' show SettingKeys;
import 'package:dreampos/modules/m03_access/domain/access_rules.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart';
import 'package:dreampos/features/pos/widgets/product_area.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/dd_finders.dart';
import '../../ux/harness.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('pos screens', skip: !screenshotsEnabled, (tester) async {
    final h = await UxHarness.start(tester);
    // finders follow the screenshot language (SCREENSHOTS_LOCALE)
    final l = L.of(h.locale);
    final errors = <String>[];
    Future<void> shot(String n) async => errors.addAll(await h.shot('pos_$n'));
    Future<void> tap(Finder f) async {
      await tester.tap(f.first, warnIfMissed: false);
      await h.settle();
    }

    await tester.runAsync(() => h.db.setSetting('cash_rounding', '1000'));
    final cart = h.container.read(cartProvider.notifier);
    final customers = (await tester.runAsync(() => h.db.select(h.db.customers).get()))!;
    final Customer cust = customers.firstWhere((c) => c.debtLimit > 0, orElse: () => customers.first);

    for (final size in ['desktop', 'tablet', 'phone']) {
      h.setSize(size);
      cart.clear();
      await h.go('/pos');
      await shot('empty');

      // add 4 lines by tapping tiles
      for (var i = 0; i < 4; i++) {
        await tap(find.byType(ProductTile).at(i * 2));
      }
      await shot('cart');

      if (size == 'phone') {
        await tap(find.byKey(const Key('pos-open-cart')));
        await shot('cart_sheet');
        await tap(find.byKey(const Key('pos-cart-menu')));
        await shot('cart_menu');
        await tester.tapAt(const Offset(10, 820));
        await h.settle();
        // «Продать сертификат» from the cart page menu (D-023)
        await tap(find.byKey(const Key('pos-cart-menu')));
        await tap(find.text(l.posSellGiftCard));
        await shot('gift_sale');
        await tap(find.byTooltip(l.commonClose).last);
      } else {
        await tap(find.byTooltip(l.posCartActions));
        await tap(find.text(l.posSellGiftCard));
        await shot('gift_sale');
        await tap(find.byTooltip(l.commonClose).last);
      }

      // line discount
      await tap(find.byTooltip(l.posLineDiscount));
      await shot('discount_dialog');
      await tester.enterText(find.byType(TextFormField).last, '10');
      await h.settle();
      await tap(find.text(l.commonApply));

      cart.setCustomer(cust);
      await h.settle();
      await shot('cart_customer');

      await tap(find.byKey(const Key('pos-pay')));
      await shot('pay_simple');
      // the method rows are always visible: no "mixed" switch any more
      await tester.enterText(ddField(l.payCard), '50000');
      await h.settle();
      await shot('pay_split');
      final debtField = ddField(l.payDebt);
      if (debtField.evaluate().isNotEmpty) {
        await tester.enterText(ddField(l.payCard), '');
        await tester.enterText(debtField, '20000');
        await h.settle();
        await tester.ensureVisible(find.byKey(const Key('pay-debt-due')));
        await h.settle();
        await shot('pay_debt');
      }
      await tap(find.byTooltip(l.posCloseEsc));

      // parked list
      await tester.runAsync(
        () => h.container
            .read(parkedCartsProvider.notifier)
            .park(h.container.read(cartProvider), note: 'Азиз, вернётся через 5 минут', cashierName: 'Фаррух'),
      );
      await tester.runAsync(
        () =>
            h.container.read(parkedCartsProvider.notifier).park(h.container.read(cartProvider), cashierName: 'Фаррух'),
      );
      await h.settle();
      await tap(find.byTooltip(size == 'phone' ? l.posParkedReceipts : l.posParkedTooltip));
      await shot('parked');
      await tap(find.byTooltip(l.commonClose));
      for (final p in [...?h.container.read(parkedCartsProvider).value]) {
        await tester.runAsync(() => h.container.read(parkedCartsProvider.notifier).remove(p.id));
      }
      if (size == 'phone') {
        await tap(find.byType(BackButton));
      }
    }
    await h.finish();
    expect(errors, isEmpty);
  });

  // POS-13 (ROADMAP §7.1 rows 1, 14): PIN only, wrong PIN, busy, tile mode.
  testWidgets('pos approval dialog (POS-13)', skip: !screenshotsEnabled, (tester) async {
    final h = await UxHarness.start(tester, seed: seedApprovalStaff);
    final l = L.of(h.locale);
    final errors = <String>[];
    Future<void> shot(String n) async => errors.addAll(await h.shot('pos_$n'));
    final cashier = (await tester.runAsync(() => approvalCashier(h.db)))!;
    h.container.read(sessionProvider.notifier).login(cashier);
    const bases = [
      ApprovalBasis(PermKeys.posDiscountManual, docType: DocTypes.sales, values: {'max_pct': 8.02, 'manual_amount': 1000000}),
    ];
    Future<void> open() async {
      final ctx = tester.element(find.byType(Scaffold).first);
      unawaited(showApprovalDialog(ctx, bases: bases, reasons: [l.posApprovalDiscountReason(l.posOrderDiscount, '8.0', '5')]));
      await h.settle();
    }

    Future<void> typePin(String pin) async {
      for (final d in pin.split('')) {
        await tester.ensureVisible(find.widgetWithText(OutlinedButton, d).last);
        await tester.pump();
        await tester.tap(find.widgetWithText(OutlinedButton, d).last);
        await tester.pump();
      }
      await tester.ensureVisible(find.byIcon(Icons.arrow_forward).last);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.arrow_forward).last);
    }

    for (final size in ['desktop', 'tablet', 'phone']) {
      h.setSize(size);
      await h.go('/pos');
      await open();
      await shot('approval');
      await typePin('0000');
      await tester.pump();
      await shot('approval_busy');
      await h.settle();
      await shot('approval_error');
      await tester.tap(find.byKey(const Key('approval-cancel')));
      await h.settle();

      await tester.runAsync(() => h.db.setSetting(SettingKeys.loginPinOnly, '0'));
      await h.settle();
      await open();
      await shot('approval_tiles');
      await tester.tap(find.byKey(const Key('approval-cancel')));
      await h.settle();
      await tester.runAsync(() => h.db.setSetting(SettingKeys.loginPinOnly, '1'));
      await h.settle();
    }
    await h.finish();
    expect(errors, isEmpty);
  });
}
