// «Чек проведён» after selling a phone from a phone (review of 1.1.11): the
// row «Итого по чеку · 12 990 000 сум» did not fit 228 px; the label got
// 0 px and its letters stood in a column, the amount ran over the edge. A
// long amount now goes under its label; a short one stays on its line.
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/pos/widgets/sale_success_dialog.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  tearDown(() => L.setCurrent('ru'));

  Future<void> open(WidgetTester tester, {required int price, required Size size, double scale = 1, String lang = 'ru'}) async {
    L.setCurrent(lang);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() => f.product('iPhone 16 Pro Max 1 ТБ', price: price, stock: 2)))!;
    final res = (await tester.runAsync(() => SaleService(f.db).checkout(CheckoutRequest(
          lines: [CheckoutLine(productId: p.id, qty: 1, unitPrice: price)],
          payments: [PaymentInput('cash', price)],
          cashierId: f.owner.id,
          shiftId: f.shift.id,
        ))))!;
    final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(f.db)]);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: FilledButton(onPressed: () => showSaleSuccess(context, res), child: const Text('open')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await _settle(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() => f.db.close().timeout(const Duration(seconds: 5), onTimeout: () {}));
    });
    expect(find.text(Money.format(res.sale.total)), findsOneWidget);
  }

  Rect rectOf(WidgetTester tester, Finder f) => tester.getRect(f);

  for (final (size, scale) in [(const Size(390, 844), 1.0), (const Size(390, 844), 1.3), (const Size(360, 640), 1.15)]) {
    for (final lang in ['ru', 'uz', 'ky']) {
      testWidgets('a phone\'s price on a ${size.width.toInt()} px phone, text ×$scale, $lang: the label stays a line',
          (tester) async {
        await open(tester, price: 12990000, size: size, scale: scale, lang: lang);
        expect(tester.takeException(), isNull, reason: 'no overflow');
        final label = rectOf(tester, find.text(L.current.posReceiptTotalLabel));
        final total = rectOf(tester, find.byKey(const Key('success-total')));
        final dialog = rectOf(tester, find.byType(SaleSuccessDialog));
        expect(label.width, greaterThan(80), reason: 'the label is not squeezed to a column');
        expect(label.width, greaterThan(label.height), reason: 'a line of text, not a column of letters');
        expect(total.top, greaterThanOrEqualTo(label.bottom - 1), reason: 'the long amount goes under its label');
        expect(total.right, lessThanOrEqualTo(dialog.right), reason: 'the amount stays inside the window');
        expect(total.left, greaterThanOrEqualTo(dialog.left));
      });
    }
  }

  testWidgets('an ordinary total on a desktop till stays on the label\'s line', (tester) async {
    await open(tester, price: 81250, size: const Size(1280, 800));
    expect(tester.takeException(), isNull);
    final label = rectOf(tester, find.text(L.current.posReceiptTotalLabel));
    final total = rectOf(tester, find.byKey(const Key('success-total')));
    expect((label.center.dy - total.center.dy).abs(), lessThan(2), reason: 'one line');
    expect(total.left, greaterThan(label.left));
  });

  testWidgets('a small total on a 390 px phone stays on its line too', (tester) async {
    // (the test font draws every character 1 em wide: «500 сум» is about
    // as wide as «81 250 сум» in Roboto)
    await open(tester, price: 500, size: const Size(390, 844));
    expect(tester.takeException(), isNull);
    final label = rectOf(tester, find.text(L.current.posReceiptTotalLabel));
    final total = rectOf(tester, find.byKey(const Key('success-total')));
    expect((label.center.dy - total.center.dy).abs(), lessThan(2));
  });
}
