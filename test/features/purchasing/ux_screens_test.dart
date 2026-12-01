// Visual QA screenshots for the «Закупки» module. Run with:
//   SCREENSHOTS=1 SCREENSHOTS_DIR=build/screens_purchasing flutter test test/features/purchasing/ux_screens_test.dart
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:dreampos/modules/m07_purchasing/application/purchasing_logic.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../ux/harness.dart';
import 'package:dreampos/core/db/catalog_reads.dart';

/// Strings of the screenshot language (SCREENSHOTS_LOCALE), ru by default.
final AppLocalizations _l = L.of(screenshotsLocale);

Finder _tab(String label) => find.descendant(
  of: find.ancestor(of: find.text(_l.purTabSuppliers), matching: find.byType(TabBar)),
  matching: find.text(label),
);

Future<void> _openTab(UxHarness h, String label) async {
  await h.tester.ensureVisible(_tab(label));
  await h.tester.pump();
  await h.tester.tap(_tab(label));
  await h.settle();
}

Future<void> _closeDialog(UxHarness h) async {
  final d = find.byType(Dialog);
  if (d.evaluate().isEmpty) return;
  Navigator.of(h.tester.element(d.last), rootNavigator: true).pop();
  await h.settle();
}

Future<void> _closeAlert(UxHarness h) async {
  final d = find.byType(AlertDialog);
  if (d.evaluate().isEmpty) return;
  Navigator.of(h.tester.element(d.last), rootNavigator: true).pop();
  await h.settle();
}

Future<void> _back(UxHarness h) async {
  final b = find.byType(BackButton);
  if (b.evaluate().isNotEmpty) {
    await h.tester.tap(b.last);
    await h.settle();
  }
}

/// Runs DB work while pumping, so drift locks held by app streams (fake-async
/// zone) can be released; a plain runAsync would deadlock.
Future<T> _drive<T>(UxHarness h, Future<T> Function() fn) async {
  T? result;
  Object? error;
  var done = false;
  fn().then(
    (v) {
      result = v;
      done = true;
    },
    onError: (Object e) {
      error = e;
      done = true;
    },
  );
  for (var i = 0; !done && i < 200; i++) {
    await h.settle(1);
  }
  if (error != null) throw error!;
  return result as T;
}

Future<void> _run(WidgetTester tester, String size) async {
  final h = await UxHarness.start(tester, size: size);
  await _drive(h, () async {
    final db = h.db;
    final repo = PurchasingRepo(db, StockService(db));
    final sup = await (db.select(db.suppliers)..limit(1)).getSingle();
    final products = await CatalogReads(db).list(orderBy: 'p.rowid', limit: 6);
    final p2 = await repo.saveSupplier(
      const SupplierInput(
        name: 'ИП Каримов — бытовая химия и хозтовары',
        phone: '+998 97 765 43 21',
        contactPerson: 'Бахтиёр',
      ),
    );
    final ordered = await repo.saveDraftOrder(
      supplierId: sup.id,
      note: 'Доставка до 10:00',
      lines: [for (final p in products.take(4)) PoLineInput(productId: p.id, qty: 24, unitCost: p.costPrice)],
    );
    await repo.markOrdered(ordered, userId: h.owner.id);
    await repo.receiveOrder(ordered, [
      ReceiveLineInput(
        itemId:
            (await (db.select(db.purchaseOrderItems)
                      ..where((i) => i.orderId.equals(ordered))
                      ..limit(1))
                    .getSingle())
                .id,
        qty: 24,
        unitCost: products.first.costPrice,
      ),
    ], userId: h.owner.id);
    // Ledger variety: a payment, a cancelled payment and a correction.
    await repo.paySupplier(
      supplierId: sup.id,
      amount: 150000,
      method: 'transfer',
      note: 'п/п 118',
      userId: h.owner.id,
      allowOverpay: true,
    );
    final wrong = await repo.paySupplier(
      supplierId: sup.id,
      amount: 90000,
      method: 'card',
      userId: h.owner.id,
      allowOverpay: true,
    );
    await repo.cancelSupplierPayment(wrong, reason: 'Ошибочная сумма', userId: h.owner.id);
    await repo.adjustSupplierBalance(sup.id, -5000, reason: 'Скидка по акту сверки', userId: h.owner.id);
    await repo.saveDraftOrder(
      supplierId: p2,
      lines: [for (final p in products.skip(4)) PoLineInput(productId: p.id, qty: 10, unitCost: p.costPrice)],
    );
  });
  await h.go('/purchasing');
  await h.shot('purchasing_suppliers');
  await tester.tap(find.text('ООО «Оптовик»').first);
  await h.settle();
  expect(await h.shot('purchasing_supplier_detail'), isEmpty);
  // «Взаиморасчёты» is the first tab: cancel dialog, correction, act menu.
  // Phones (long locales): the first cancellable row may be below the fold.
  if (find.byTooltip(_l.purCancelPayment).evaluate().isEmpty) {
    await tester.dragUntilVisible(
      find.byTooltip(_l.purCancelPayment),
      find.byType(NestedScrollView),
      const Offset(0, -150),
    );
    await h.settle();
  }
  await tester.tap(find.byTooltip(_l.purCancelPayment).first);
  await h.settle();
  expect(await h.shot('purchasing_ledger_cancel_payment'), isEmpty);
  await _closeAlert(h);
  await tester.ensureVisible(find.text(_l.purLedgerAdjustment).first);
  await tester.tap(find.text(_l.purLedgerAdjustment).first);
  await h.settle();
  expect(await h.shot('purchasing_ledger_adjust'), isEmpty);
  await _closeDialog(h);
  await tester.ensureVisible(find.text(_l.purActShort).first);
  await tester.tap(find.text(_l.purActShort).first);
  await h.settle();
  expect(await h.shot('purchasing_ledger_act_menu'), isEmpty);
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await h.settle();
  // Phones: the supplier header scrolls away with the ledger; bring it back.
  final nested = find.byType(NestedScrollView);
  if (nested.evaluate().isNotEmpty) {
    // Jump both scroll positions back (a fling may land on the act menu).
    final st = tester.state<NestedScrollViewState>(nested);
    st.innerController.jumpTo(0);
    st.outerController.jumpTo(0);
    await h.settle();
  }
  await tester.tap(find.text(_l.purPay).first);
  await h.settle();
  await h.shot('purchasing_supplier_payment');
  await _closeDialog(h);
  await tester.tap(find.byTooltip(_l.commonEdit).first);
  await h.settle();
  await h.shot('purchasing_supplier_form');
  await _closeDialog(h);
  await tester.tap(find.text(_l.purTabPayments).last);
  await h.settle();
  expect(await h.shot('purchasing_supplier_payments'), isEmpty);
  await _back(h);

  await _openTab(h, _l.purTabOrders);
  await h.shot('purchasing_orders');
  await tester.tap(find.textContaining('ООО «Оптовик»').first);
  await h.settle();
  expect(await h.shot('purchasing_order_detail'), isEmpty);
  // The receipts card sits below the items table: scroll the detail to it.
  await tester.scrollUntilVisible(
    find.text(_l.purOrderReceipts),
    300,
    scrollable: find.ancestor(of: find.text(_l.purOrderDebtLabel), matching: find.byType(Scrollable)).first,
  );
  await h.settle();
  expect(await h.shot('purchasing_order_receipts'), isEmpty);
  // Back to the top, where the header actions are.
  tester
      .state<ScrollableState>(
        find.ancestor(of: find.text(_l.purOrderReceipts), matching: find.byType(Scrollable)).first,
      )
      .position
      .jumpTo(0);
  await h.settle();
  await tester.ensureVisible(find.text(_l.purReceiveGoods).first);
  await h.settle();
  await tester.tap(find.text(_l.purReceiveGoods).first);
  await h.settle();
  expect(find.text(_l.purSupplierInvoiceNo), findsOneWidget);
  expect(await h.shot('purchasing_receive_dialog'), isEmpty);
  await _closeDialog(h);
  await _back(h);
  await tester.tap(find.textContaining('ИП Каримов').first);
  await h.settle();
  await h.shot('purchasing_order_draft');
  await tester.tap(find.text(_l.commonEdit).first);
  await h.settle();
  await h.shot('purchasing_po_editor');
  await _closeDialog(h);
  await _back(h);
  await tester.tap(find.text(_l.purOrderButton).first);
  await h.settle();
  await h.shot('purchasing_po_editor_new');
  await _closeDialog(h);

  await _openTab(h, _l.purTabReorder);
  await h.shot('purchasing_reorder');
  await _openTab(h, _l.purTabPrices);
  await h.shot('purchasing_prices');
  await h.finish();
}

void main() {
  for (final size in ['desktop', 'tablet', 'phone']) {
    testWidgets('purchasing screens $size', (tester) => _run(tester, size), skip: !screenshotsEnabled);
  }
}
