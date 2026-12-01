// Widget tests of the payment dialog alone (it does not depend on printing,
// so it compiles even while the printing packages are broken).
import 'package:drift/drift.dart' show Value;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/widgets/widgets.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:dreampos/features/pos/widgets/payment_dialog.dart';
import 'package:dreampos/modules/m22_data/application/subscription_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/dd_finders.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  Future<(ProviderContainer, List<CheckoutResult?>)> pumpDialog(
      WidgetTester tester, Fixture f, CartState cart, int total,
      {Customer? customer, List<Customer>? picked, Size size = const Size(1200, 900), SubscriptionState? sub}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(f.db),
      if (sub != null) subscriptionProvider.overrideWithValue(sub),
    ]);
    final results = <CheckoutResult?>[];
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: FilledButton(
              onPressed: () async {
                results.add(await showDialog<CheckoutResult>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => PaymentDialog(
                      cart: cart,
                      total: total,
                      cashierId: f.owner.id,
                      shiftId: f.shift.id,
                      customer: customer,
                      onCustomerChanged: picked?.add),
                ));
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await _settle(tester);
    return (container, results);
  }

  Future<void> finish(WidgetTester tester, Fixture f, ProviderContainer c) async {
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => f.db.close().timeout(const Duration(seconds: 5), onTimeout: () {}));
    await tester.pump(const Duration(seconds: 1));
  }

  CartState cartOf(Product p, double qty, {Customer? customer}) {
    final c = ProviderContainer();
    c.read(cartProvider.notifier).addProduct(p, qty: qty);
    if (customer != null) c.read(cartProvider.notifier).setCustomer(customer);
    final s = c.read(cartProvider);
    c.dispose();
    return s;
  }

  testWidgets('card in one tap, Enter confirms once; stock decreases', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() => f.product('Наушники', price: 25000, stock: 3)))!;
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 2), 50000);

    expect(find.byKey(const Key('pay-total')), findsOneWidget);
    await tester.tap(find.byKey(const Key('pay-method-card')));
    await tester.pump();
    await tester.pump();
    // nothing is left to pay in cash
    expect(tester.widget<Text>(find.byKey(const Key('pay-change'))).data, contains('0'));

    // Enter twice quickly (focus is back in the cash field): exactly one sale
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);

    expect(results.single, isNotNull);
    final sales = (await tester.runAsync(() => f.db.select(f.db.sales).get()))!;
    expect(sales, hasLength(1));
    final pays = (await tester.runAsync(() => f.db.select(f.db.salePayments).get()))!;
    expect(pays.single.method, 'card');
    expect(pays.single.amount, 50000);
    expect((await tester.runAsync(() => f.reload(p)))!.stockQty, 1);
    await finish(tester, f, c);
  });

  testWidgets('not enough cash keeps the dialog open with a clear message', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() => f.product('Чай', price: 7000)))!;
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 1), 7000);

    await tester.enterText(find.byKey(const Key('pay-cash')), '5000');
    await tester.pump();
    expect(find.textContaining('Осталось распределить'), findsWidgets);
    expect(tester.widget<Text>(find.byKey(const Key('pay-remaining'))).data, Money.format(2000));
    expect(tester.widget<ButtonStyleButton>(find.byKey(const Key('pay-confirm'))).onPressed, isNull);
    expect(results, isEmpty);
    await finish(tester, f, c);
  });

  testWidgets('gift card: code is validated, balance shown, card is charged', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() async {
      await f.db.into(f.db.giftCards).insert(GiftCardsCompanion.insert(
          id: newId(), code: 'GC100', initialAmount: 10000, balance: 10000));
      await f.db.into(f.db.giftCards).insert(GiftCardsCompanion.insert(
          id: newId(), code: 'GCOLD', initialAmount: 10000, balance: 0, status: const Value('used')));
      return f.product('Книга', price: 15000);
    }))!;
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 1), 15000);

    final codeField = ddField('Код сертификата');
    await tester.ensureVisible(find.text('Проверить'));
    await tester.pump();

    await tester.enterText(codeField, 'GC-OLD');
    await tester.tap(find.text('Проверить'));
    await _settle(tester);
    expect(find.textContaining('не активен'), findsOneWidget);

    await tester.enterText(codeField, 'GC-100');
    await tester.tap(find.text('Проверить'));
    await _settle(tester);
    expect(find.textContaining('Баланс'), findsWidgets);
    // the rest (5000) remains in cash, prefilled
    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);

    expect(results.single, isNotNull);
    final card = (await tester.runAsync(() =>
        (f.db.select(f.db.giftCards)..where((g) => g.code.equals('GC100'))).getSingle()))!;
    expect(card.balance, 0);
    expect(card.status, 'used');
    await finish(tester, f, c);
  });

  String text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(Key(key))).data!;

  testWidgets('cash rounding: cash-only shows and charges the rounded total', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() async {
      await f.db.setSetting('cash_rounding', '1000');
      return f.product('Сахар', price: 12500);
    }))!;
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 1), 12500);

    expect(text(tester, 'pay-total'), contains(Money.format(12000, withSymbol: false)));
    expect(text(tester, 'pay-rounding'), 'Округление: −${Money.format(500)}');
    // cash is prefilled with the rounded amount: no change, nothing missing
    expect(tester.widget<TextFormField>(find.byKey(const Key('pay-cash'))).controller!.text,
        Money.toInput(12000));
    expect(text(tester, 'pay-change'), contains('0'));

    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    expect(results.single!.sale.total, 12000);
    expect(results.single!.changeDue, 0);
    await finish(tester, f, c);
  });

  testWidgets('cash rounding: mixed payment uses the exact total', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() async {
      await f.db.setSetting('cash_rounding', '1000');
      return f.product('Сахар', price: 12500);
    }))!;
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 1), 12500);
    expect(find.byKey(const Key('pay-rounding')), findsOneWidget);

    await tester.enterText(ddField('Карта'), '5000');
    await tester.pump();
    expect(text(tester, 'pay-total'), contains(Money.format(12500, withSymbol: false)));
    expect(find.byKey(const Key('pay-rounding')), findsNothing);
    // the rest in cash follows the exact total
    expect(tester.widget<TextFormField>(find.byKey(const Key('pay-cash'))).controller!.text,
        Money.toInput(7500));

    // card removed again -> back to the rounded cash total
    await tester.enterText(ddField('Карта'), '');
    await tester.pump();
    expect(text(tester, 'pay-total'), contains(Money.format(12000, withSymbol: false)));
    await tester.enterText(ddField('Карта'), '5000');
    await tester.pump();

    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    expect(results.single!.sale.total, 12500);
    final pays = (await tester.runAsync(() => f.db.select(f.db.salePayments).get()))!;
    expect({for (final p in pays) p.method: p.amount}, {'card': 5000, 'cash': 7500});
    await finish(tester, f, c);
  });

  testWidgets('cash rounding: change and quick tenders use the rounded total', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() async {
      await f.db.setSetting('cash_rounding', '1000');
      await f.db.setSetting('pos_banknotes', '5000,10000');
      return f.product('Сахар', price: 12500);
    }))!;
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 1), 12500);

    // tenders are built from the rounded 12000: 15000 and 20000 (not 12500-based)
    expect(find.widgetWithText(ChoiceChip, Money.format(15000, withSymbol: false)), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, Money.format(20000, withSymbol: false)), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, Money.format(20000, withSymbol: false)));
    await tester.pump();
    expect(text(tester, 'pay-change'), Money.format(8000));

    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    expect(results.single!.sale.total, 12000);
    expect(results.single!.changeDue, 8000);
    final pays = (await tester.runAsync(() => f.db.select(f.db.salePayments).get()))!;
    expect({for (final p in pays) p.method: p.amount}, {'cash': 12000});
    await finish(tester, f, c);
  });

  testWidgets('cash rounding off: no rounding line, exact total', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() => f.product('Сахар', price: 12500)))!;
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 1), 12500);
    expect(find.byKey(const Key('pay-rounding')), findsNothing);
    expect(text(tester, 'pay-total'), contains(Money.format(12500, withSymbol: false)));
    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    expect(results.single!.sale.total, 12500);
    await finish(tester, f, c);
  });

  testWidgets('quick tenders follow the pos_banknotes setting', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() async {
      await f.db.setSetting('pos_banknotes', '3000,7000');
      return f.product('Мука', price: 12500);
    }))!;
    final (c, _) = await pumpDialog(tester, f, cartOf(p, 1), 12500);
    // 12500 rounded up to 7000s and 3000s: 14000 and 15000
    expect(find.widgetWithText(ChoiceChip, Money.format(14000, withSymbol: false)), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, Money.format(15000, withSymbol: false)), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, Money.format(20000, withSymbol: false)), findsNothing);
    await finish(tester, f, c);
  });

  testWidgets('debt: due date picker (default +14 days) is sent with the sale', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final (p, cust) = (await tester.runAsync(() async =>
        (await f.product('Ковёр', price: 50000), await f.customer('Анвар', debtLimit: 100000))))!;
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 1, customer: cust), 50000, customer: cust);

    expect(find.byKey(const Key('pay-debt-due')), findsNothing);
    await tester.enterText(ddField('В долг'), '20000');
    await tester.pump();
    expect(find.byKey(const Key('pay-debt-due')), findsOneWidget);
    final now = DateTime.now();
    final d14 = DateTime(now.year, now.month, now.day + 14);
    expect(find.text('до ${formatDate(d14)}'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '14 дн.')).selected, isTrue);

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, '30 дн.'));
    await tester.tap(find.widgetWithText(ChoiceChip, '30 дн.'));
    await tester.pump();
    final d30 = DateTime(now.year, now.month, now.day + 30);
    expect(find.text('до ${formatDate(d30)}'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    final errs = find.byKey(const Key('pay-error'));
    expect(errs.evaluate().isEmpty ? null : tester.widget<Text>(errs).data, isNull);
    expect(results.single, isNotNull);
    final ledger = (await tester.runAsync(() => f.db.select(f.db.customerLedger).get()))!;
    final debt = ledger.singleWhere((l) => l.kind == 'debt_sale');
    expect(debt.dueDate, d30);
    await finish(tester, f, c);
  });

  // ---- split rows with "Остаток" and the customer picked in the dialog

  Finder field(String m) =>
      find.descendant(of: find.byKey(Key('pay-field-$m')), matching: find.byType(TextField));
  int amountIn(WidgetTester tester, String m) =>
      Money.parse(tester.widget<TextField>(field(m)).controller!.text) ?? 0;
  int cashIn(WidgetTester tester) =>
      Money.parse(tester.widget<TextFormField>(find.byKey(const Key('pay-cash'))).controller!.text) ?? 0;
  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pump();
    await tester.tap(find.byKey(Key(key)));
    await tester.pump();
    await tester.pump();
  }

  Future<void> typeIn(WidgetTester tester, String m, String v) async {
    await tester.enterText(m == 'cash' ? find.byKey(const Key('pay-cash')) : field(m), v);
    await tester.pump();
  }

  bool confirmEnabled(WidgetTester tester) =>
      tester.widget<ButtonStyleButton>(find.byKey(const Key('pay-confirm'))).onPressed != null;

  Future<Map<String, int>> paymentsOf(WidgetTester tester, Fixture f) async {
    final pays = (await tester.runAsync(() => f.db.select(f.db.salePayments).get()))!;
    return {for (final p in pays) p.method: p.amount};
  }

  testWidgets('owner split: cash 300k + card 200k + debt rest 500k in one press', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final (p, cust) = (await tester.runAsync(() async =>
        (await f.product('Диван', price: 1000000, stock: 2), await f.customer('Анвар', debtLimit: 2000000))))!;
    final (c, results) =
        await pumpDialog(tester, f, cartOf(p, 1, customer: cust), 1000000, customer: cust);

    await typeIn(tester, 'cash', '300000');
    await typeIn(tester, 'card', '200000');
    await tapKey(tester, 'pay-rest-debt');
    expect(amountIn(tester, 'debt'), 500000);
    expect(find.text('Распределено полностью'), findsOneWidget);
    expect(text(tester, 'pay-remaining'), Money.format(0));
    expect(confirmEnabled(tester), isTrue);

    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    expect(results.single, isNotNull);
    expect(results.single!.changeDue, 0);
    expect(await paymentsOf(tester, f), {'cash': 300000, 'card': 200000, 'debt': 500000});
    final ledger = (await tester.runAsync(() => f.db.select(f.db.customerLedger).get()))!;
    expect(ledger.singleWhere((l) => l.kind == 'debt_sale').amount.abs(), 500000);
    await finish(tester, f, c);
  });

  testWidgets('split in any order: the debt rest gives way to typed card and cash', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final (p, cust) = (await tester.runAsync(() async =>
        (await f.product('Диван', price: 1000000, stock: 2), await f.customer('Анвар', debtLimit: 2000000))))!;
    final (c, results) =
        await pumpDialog(tester, f, cartOf(p, 1, customer: cust), 1000000, customer: cust);

    await tapKey(tester, 'pay-rest-debt');
    expect(amountIn(tester, 'debt'), 1000000);
    expect(cashIn(tester), 0);
    await typeIn(tester, 'card', '200000');
    expect(amountIn(tester, 'debt'), 800000);
    await typeIn(tester, 'cash', '300000');
    expect(amountIn(tester, 'debt'), 500000);

    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    expect(results.single, isNotNull);
    expect(await paymentsOf(tester, f), {'cash': 300000, 'card': 200000, 'debt': 500000});
    await finish(tester, f, c);
  });

  testWidgets('"Остаток" puts the rest, not the total; a typed amount stays fixed', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() => f.product('Стол', price: 100000, stock: 2)))!;
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 1), 100000);

    await typeIn(tester, 'cash', '30000');
    await tapKey(tester, 'pay-rest-card');
    expect(amountIn(tester, 'card'), 70000);
    // a filled amount is grouped like a typed one
    expect(tester.widget<TextField>(field('card')).controller!.text, Money.groupInput(Money.toInput(70000)));
    // the auto amount follows the cash
    await typeIn(tester, 'cash', '50000');
    expect(amountIn(tester, 'card'), 50000);
    // typed: fixed from now on, a gap disables confirm
    await typeIn(tester, 'card', '20000');
    await typeIn(tester, 'cash', '30000');
    expect(amountIn(tester, 'card'), 20000);
    expect(text(tester, 'pay-remaining'), Money.format(50000));
    expect(find.text('Осталось распределить'), findsWidgets);
    expect(confirmEnabled(tester), isFalse);
    expect(results, isEmpty);
    await finish(tester, f, c);
  });

  testWidgets('card tile then debt tile moves the whole amount to debt', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final (p, cust) = (await tester.runAsync(() async =>
        (await f.product('Стол', price: 100000, stock: 2), await f.customer('Анвар'))))!;
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 1, customer: cust), 100000, customer: cust);

    await tapKey(tester, 'pay-method-card');
    expect(amountIn(tester, 'card'), 100000);
    expect(cashIn(tester), 0);
    await tapKey(tester, 'pay-method-debt');
    expect(amountIn(tester, 'card'), 0);
    expect(amountIn(tester, 'debt'), 100000);

    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    expect(results.single, isNotNull);
    expect(await paymentsOf(tester, f), {'debt': 100000});
    await finish(tester, f, c);
  });

  testWidgets('R3: sale on credit outside the tariff: no debt method, no debt row', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final (p, cust) = (await tester.runAsync(() async =>
        (await f.product('Стол', price: 100000, stock: 2), await f.customer('Анвар'))))!;
    final now = DateTime.now();
    final start = SubscriptionState.of(
        CachedSubscription(
            storeId: 's',
            subscription: StoreSubscription(tariff: Tariff.start, paidUntil: now.add(const Duration(days: 30))),
            fetchedAt: now),
        storeId: 's',
        now: now);
    final (c, _) = await pumpDialog(tester, f, cartOf(p, 1, customer: cust), 100000, customer: cust, sub: start);
    expect(find.byKey(const Key('pay-method-debt')), findsNothing);
    expect(find.byKey(const Key('pay-row-debt')), findsNothing);
    expect(find.byKey(const Key('pay-debt-customer')), findsNothing);
    expect(find.byKey(const Key('pay-method-card')), findsOneWidget);
    await finish(tester, f, c);
  });

  testWidgets('debt: customer picked inside the dialog goes to the sale and the cart', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final (p, cust) = (await tester.runAsync(() async =>
        (await f.product('Ковёр', price: 50000, stock: 2), await f.customer('Анвар', debtLimit: 100000))))!;
    final picked = <Customer>[];
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 1), 50000, picked: picked);

    expect(find.text('Для долга нужен клиент'), findsOneWidget);
    await tapKey(tester, 'pay-debt-pick-customer');
    await _settle(tester);
    await tester.tap(find.text('Анвар'));
    await _settle(tester);

    expect(picked.single.id, cust.id);
    expect(text(tester, 'pay-debt-customer'), 'Анвар');
    expect(find.byKey(const Key('pay-debt-available')), findsOneWidget);
    // picked from the debt row: the rest goes to debt
    expect(amountIn(tester, 'debt'), 50000);
    expect(find.byKey(const Key('pay-debt-due')), findsOneWidget);

    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    expect(results.single, isNotNull);
    expect(results.single!.sale.customerId, cust.id);
    final ledger = (await tester.runAsync(() => f.db.select(f.db.customerLedger).get()))!;
    final debt = ledger.singleWhere((l) => l.kind == 'debt_sale');
    expect(debt.customerId, cust.id);
    expect(debt.amount.abs(), 50000);
    await finish(tester, f, c);
  });

  testWidgets('customer picked in the dialog re-quotes the total with the discount', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() async {
      await f.customer('Бек', discount: 10);
      return f.product('Ковёр', price: 50000, stock: 2);
    }))!;
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 1), 50000);

    await tapKey(tester, 'pay-debt-pick-customer');
    await _settle(tester);
    await tester.tap(find.text('Бек'));
    await _settle(tester);
    expect(text(tester, 'pay-total'), contains(Money.format(45000, withSymbol: false)));
    expect(find.byKey(const Key('pay-total-note')), findsOneWidget);
    expect(amountIn(tester, 'debt'), 45000);

    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    expect(results.single!.sale.total, 45000);
    await finish(tester, f, c);
  });

  testWidgets('debt limit: the rest is capped, cash takes the remainder; over the limit blocks', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final (p, cust) = (await tester.runAsync(() async =>
        (await f.product('Стол', price: 100000, stock: 2), await f.customer('Анвар', debtLimit: 30000))))!;
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 1, customer: cust), 100000, customer: cust);

    await tapKey(tester, 'pay-rest-debt');
    expect(amountIn(tester, 'debt'), 30000);
    expect(cashIn(tester), 70000);
    expect(confirmEnabled(tester), isTrue);

    await typeIn(tester, 'debt', '40000');
    expect(cashIn(tester), 60000);
    expect(text(tester, 'pay-error'), contains('Превышен кредитный лимит'));
    expect(confirmEnabled(tester), isFalse);
    expect(results, isEmpty);
    await finish(tester, f, c);
  });

  testWidgets('debt_requires_limit: a customer without a limit gets no credit', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final (p, cust) = (await tester.runAsync(() async {
      await f.db.setSetting('debt_requires_limit', '1');
      return (await f.product('Стол', price: 100000, stock: 2), await f.customer('Анвар'));
    }))!;
    final (c, _) = await pumpDialog(tester, f, cartOf(p, 1, customer: cust), 100000, customer: cust);

    expect(find.text('Клиенту не открыт кредит'), findsOneWidget);
    await tapKey(tester, 'pay-rest-debt');
    expect(amountIn(tester, 'debt'), 0);
    await typeIn(tester, 'debt', '10000');
    expect(text(tester, 'pay-error'), 'Клиенту не открыт кредит');
    expect(confirmEnabled(tester), isFalse);
    await finish(tester, f, c);
  });

  testWidgets('F4 picks a customer without putting money on debt', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() async {
      await f.customer('Анвар', debtLimit: 100000);
      return f.product('Стол', price: 100000, stock: 2);
    }))!;
    final picked = <Customer>[];
    final (c, _) = await pumpDialog(tester, f, cartOf(p, 1), 100000, picked: picked);

    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await _settle(tester);
    await tester.tap(find.text('Анвар'));
    await _settle(tester);
    expect(picked, hasLength(1));
    expect(text(tester, 'pay-debt-customer'), 'Анвар');
    expect(amountIn(tester, 'debt'), 0);
    expect(cashIn(tester), 100000);
    await finish(tester, f, c);
  });

  testWidgets('Alt+2 puts the rest on card', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() => f.product('Стол', price: 100000, stock: 2)))!;
    final (c, _) = await pumpDialog(tester, f, cartOf(p, 1), 100000);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    await tester.pump();
    expect(amountIn(tester, 'card'), 100000);
    expect(cashIn(tester), 0);
    await finish(tester, f, c);
  });
  testWidgets('cash rounding: "Без сдачи" then card moves the whole exact sum to card', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() async {
      await f.db.setSetting('cash_rounding', '1000');
      return f.product('Сахар', price: 12500, stock: 2);
    }))!;
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 1), 12500);

    await tapKey(tester, 'pay-exact');
    expect(cashIn(tester), 12000);
    await tapKey(tester, 'pay-method-card');
    // not just the 500 rounding gap on card with 12000 left in cash
    expect(amountIn(tester, 'card'), 12500);
    expect(cashIn(tester), 0);

    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    expect(results.single!.sale.total, 12500);
    expect(await paymentsOf(tester, f), {'card': 12500});
    await finish(tester, f, c);
  });

  testWidgets('cash rounding: typed part of cash plus card still splits the rest', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() async {
      await f.db.setSetting('cash_rounding', '1000');
      return f.product('Сахар', price: 12500, stock: 2);
    }))!;
    final (c, _) = await pumpDialog(tester, f, cartOf(p, 1), 12500);

    await typeIn(tester, 'cash', '5000');
    await tapKey(tester, 'pay-rest-card');
    expect(amountIn(tester, 'card'), 7500);
    expect(cashIn(tester), 5000);
    await finish(tester, f, c);
  });

  testWidgets('Esc closes the dialog without a sale', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final p = (await tester.runAsync(() => f.product('Стол', price: 100000, stock: 2)))!;
    final (c, results) = await pumpDialog(tester, f, cartOf(p, 1), 100000);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(find.byKey(const Key('pay-total')), findsNothing);
    expect(results.single, isNull);
    final sales = (await tester.runAsync(() => f.db.select(f.db.sales).get()))!;
    expect(sales, isEmpty);
    await finish(tester, f, c);
  });

  testWidgets('phone: remaining box does not repeat its headline; debt chips are not cut', (tester) async {
    final f = (await tester.runAsync(Fixture.create))!;
    final (p, cust) = (await tester.runAsync(() async =>
        (await f.product('Диван', price: 1000000, stock: 2), await f.customer('Анвар', debtLimit: 2000000))))!;
    final (c, _) = await pumpDialog(tester, f, cartOf(p, 1, customer: cust), 1000000,
        customer: cust, size: const Size(390, 844));

    await typeIn(tester, 'cash', '300000');
    await typeIn(tester, 'card', '200000');
    expect(find.text('Осталось распределить'), findsOneWidget);
    expect(find.byKey(const Key('pay-remaining')), findsNothing);
    expect(text(tester, 'pay-entered'), 'Распределено: ${Money.format(500000)}');
    expect(text(tester, 'pay-change'), Money.format(500000));

    // the "available" chip gets the full row width, its text is not cut off
    await tester.ensureVisible(find.byKey(const Key('pay-debt-available')));
    await tester.pump();
    final chip = find.descendant(of: find.byKey(const Key('pay-debt-available')), matching: find.byType(Text));
    final para = tester.renderObject<RenderParagraph>(chip.first);
    expect(para.didExceedMaxLines, isFalse);
    await finish(tester, f, c);
  });
}
