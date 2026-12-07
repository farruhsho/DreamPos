// «Пречек» (pre-check, Shift+F12): the slip printed or shared before payment.
// It must price the cart as the sale will be made, say it is not a receipt,
// take no number, and leave an audit row only when it was printed or shared.
import 'package:dreampos/core/db/database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/features/pos/pos_screen.dart';
import 'package:dreampos/features/pos/widgets/pos_ui.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:dreampos/modules/m08_pos/application/pre_check.dart';
import 'package:dreampos/modules/m08_pos/application/providers.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';

class _TestSession extends SessionNotifier {
  _TestSession(this.user);
  final User user;
  @override
  Session? build() => Session(user);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// What the till handed to the printer or the share sheet.
class _Out {
  final calls = <(PreCheckData, bool)>[];
  bool result = true;
  Future<bool> call(PreCheckData d, {bool share = false}) async {
    calls.add((d, share));
    return result;
  }
}

Future<int> _audits(AppDatabase db) async =>
    (await (db.select(db.auditLog)..where((a) => a.action.equals(AuditCodes.posPrecheckPrint))).get()).length;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('PreCheckData', () {
    late Fixture f;
    late ProviderContainer c;
    setUp(() async {
      f = await Fixture.create();
      c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(f.db)]);
    });
    tearDown(() async {
      c.dispose();
      await f.db.close();
    });

    test('prices the cart like the payment and says it is not a receipt', () async {
      final bread = await f.product('Хлеб белый', price: 4000);
      final milk = await f.product('Молоко', price: 1500);
      final ivan = await f.customer('Иван');
      final cart = c.read(cartProvider.notifier);
      expect(cart.addProduct(bread, qty: 2), isNull);
      expect(cart.addProduct(milk), isNull);
      final k = c.read(cartProvider).lines.first.key;
      expect(cart.setLineDiscount(k, amount: 500), isNull);
      expect(cart.setOrderDiscount(percent: 10), isNull);
      cart.setCustomer(ivan);
      final st = c.read(cartProvider);

      final svc = SaleService(f.db);
      final d = await PreCheckData.load(f.db, svc, st, cashierId: f.owner.id, cashierName: 'Owner');
      final quote = await svc.quote(st.toRequest(cashierId: f.owner.id));
      expect(d.total, quote.total);
      expect(d.subtotal, quote.subtotal);
      expect(d.discountTotal, quote.discountTotal);
      expect(d.lines.map((l) => l.total).fold<int>(0, (a, b) => a + b), quote.total);
      expect(d.lines.first.gross, 8000);
      expect(d.cashTotal, isNull); // no cash rounding set
      expect(await f.db.select(f.db.sales).get(), isEmpty); // nothing posted

      final text = d.toText();
      expect(text, contains('ПРЕЧЕК'));
      expect(text, contains('Кассир: Owner'));
      expect(text, contains('Клиент: Иван'));
      expect(text, contains('Хлеб белый'));
      expect(text, contains('Молоко'));
      expect(text, contains(Money.format(quote.total)));
      expect(text, contains('Предварительный счёт, не является чеком'));
      expect(text, isNot(contains('ЧЕК №')));
      expect(text, isNot(contains('Наличными')));

      // the sale made from the same cart charges exactly what the slip says
      final res = await svc.checkout(st.toRequest(
          cashierId: f.owner.id, shiftId: f.shift.id, payments: [PaymentInput('card', d.total)]));
      expect(res.sale.total, d.total);
      expect(res.sale.subtotal, d.subtotal);
      expect(res.sale.discountTotal, d.discountTotal);
      final items = await (f.db.select(f.db.saleItems)..where((i) => i.saleId.equals(res.sale.id))).get();
      expect(items.map((i) => (i.productName, i.discount, i.total)).toSet(),
          d.lines.map((l) => (l.name, l.discount, l.total)).toSet());
    });

    test('refuses a cart whose product was deleted', () async {
      final p = await f.product('Старый товар', price: 1000);
      c.read(cartProvider.notifier).addProduct(p);
      await (f.db.update(f.db.products)..where((t) => t.id.equals(p.id)))
          .write(ProductsCompanion(deletedAt: Value(DateTime.now())));
      await expectLater(
          PreCheckData.load(f.db, SaleService(f.db), c.read(cartProvider), cashierId: f.owner.id),
          throwsA(isA<BusinessException>()));
    });

    test('shows the cash total when cash rounding changes it', () async {
      await f.db.setSetting('cash_rounding', '1000');
      final p = await f.product('Сыр', price: 5500);
      c.read(cartProvider.notifier).addProduct(p);
      final d = await PreCheckData.load(f.db, SaleService(f.db), c.read(cartProvider), cashierId: f.owner.id);
      expect(d.total, 5500);
      expect(d.cashTotal, 5000);
      expect(d.toText(), contains('Наличными'));
    });

    test('prints in the receipt language and lists the IMEI', () async {
      await f.db.setSetting('receipt_locale', 'uz');
      final p = await f.product('Phone A1', price: 100000);
      c.read(cartProvider.notifier).addProduct(p, imei: '356938035643809');
      final d = await PreCheckData.load(f.db, SaleService(f.db), c.read(cartProvider), cashierId: f.owner.id);
      final text = d.toText();
      expect(text, contains('DASTLABKI HISOB'));
      expect(text, contains('IMEI: 356938035643809'));
      expect(text, contains('chek emas'));
    });

    test('a narrow roll keeps the note within the width', () async {
      final p = await f.product('Чай', price: 900);
      c.read(cartProvider.notifier).addProduct(p);
      final d = await PreCheckData.load(f.db, SaleService(f.db), c.read(cartProvider), cashierId: f.owner.id);
      final rows = d.toText(width: 32).split('\n');
      final note = rows.indexWhere((r) => r.contains('Предварительный'));
      expect(note, greaterThan(0));
      for (final r in rows.skip(note)) {
        expect(r.length, lessThanOrEqualTo(32), reason: r);
      }
    });
  });

  testWidgets('the roll PDF builds', (tester) async {
    final d = PreCheckData(
      settings: const {'receipt_width_mm': '58'},
      at: DateTime(2026, 12, 7, 12),
      lines: const [PreCheckLine(name: 'Чай', qty: 1, unitPrice: 900, gross: 900, discount: 0, total: 900)],
      subtotal: 900,
      discountTotal: 0,
      total: 900,
      vatTotal: 0,
    );
    final bytes = (await tester.runAsync(() => buildPreCheckPdf(d, widthMm: 58)))!;
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  group('till', () {
    /// The products are made before the till is on screen: a DB write in
    /// `runAsync` would wait behind the till's stream queries.
    Future<(ProviderContainer, Fixture, _Out, Product)> pumpPos(WidgetTester tester,
        {Size size = const Size(1400, 900)}) async {
      final f = (await tester.runAsync(Fixture.create))!;
      final p = (await tester.runAsync(() => f.product('Хлеб', price: 4000)))!;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final out = _Out();
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(f.db),
        sessionProvider.overrideWith(() => _TestSession(f.owner)),
        preCheckOutputProvider.overrideWithValue(out.call),
      ]);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: PosScreen()),
      ));
      await _settle(tester);
      return (container, f, out, p);
    }

    Future<void> tearDownWidgets(WidgetTester tester, Fixture f, ProviderContainer c) async {
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() => f.db.close().timeout(const Duration(seconds: 5), onTimeout: () {}));
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> shiftF12(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f12);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }

    testWidgets('header button and Shift+F12 print the pre-check; the audit names it', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows; // the Windows till
      addTearDown(() => debugDefaultTargetPlatformOverride = null); // also when an expect fails
      final (c, f, out, p) = await pumpPos(tester);
      final btn = find.byKey(const Key('pos-precheck'));
      expect(btn, findsOneWidget);
      expect(tester.widget<PosIconButton>(btn).onPressed, isNull); // empty cart

      c.read(cartProvider.notifier).addProduct(p, qty: 2);
      await _settle(tester);
      expect(tester.widget<PosIconButton>(btn).onPressed, isNotNull);

      await tester.tap(btn);
      await _settle(tester);
      expect(out.calls, hasLength(1));
      final (d, share) = out.calls.single;
      expect(share, isFalse);
      expect(d.total, 8000);
      expect(d.cashier, 'Owner');
      expect(c.read(cartProvider).lines, hasLength(1)); // the cart stays
      expect((await tester.runAsync(() => _audits(f.db)))!, 1);

      await tester.tap(find.byKey(const Key('pos-search'))); // the scanner field has the focus
      await shiftF12(tester);
      await _settle(tester);
      expect(out.calls, hasLength(2));
      expect(find.byKey(const Key('pay-total')), findsNothing); // Shift+F12 does not pay
      expect((await tester.runAsync(() => _audits(f.db)))!, 2);
      final audit = (await tester.runAsync(() => (f.db.select(f.db.auditLog)
            ..where((a) => a.action.equals(AuditCodes.posPrecheckPrint)))
          .get()))!;
      expect(audit.first.details, contains('Хлеб × 2'));
      expect((await tester.runAsync(() => f.db.select(f.db.sales).get()))!, isEmpty);
      await tearDownWidgets(tester, f, c);
      debugDefaultTargetPlatformOverride = null; // the binding checks it right after the body
    });

    testWidgets('a cancelled print dialog leaves no audit row', (tester) async {
      final (c, f, out, p) = await pumpPos(tester);
      out.result = false;
      c.read(cartProvider.notifier).addProduct(p);
      await _settle(tester);
      await tester.tap(find.byKey(const Key('pos-precheck')));
      await _settle(tester);
      expect(out.calls, hasLength(1));
      expect((await tester.runAsync(() => _audits(f.db)))!, 0);
      await tearDownWidgets(tester, f, c);
    });

    testWidgets('Shift+F12 on an empty cart prints nothing and says why', (tester) async {
      final (c, f, out, _) = await pumpPos(tester);
      await tester.tap(find.byKey(const Key('pos-search')));
      await shiftF12(tester);
      await _settle(tester);
      expect(out.calls, isEmpty);
      expect(find.text('Чек пуст — добавьте товары'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tearDownWidgets(tester, f, c);
    });

    testWidgets('phone: the cart menu shares the pre-check', (tester) async {
      final (c, f, out, p) = await pumpPos(tester, size: const Size(390, 844));
      c.read(cartProvider.notifier).addProduct(p);
      await _settle(tester);
      await tester.tap(find.byKey(const Key('pos-open-cart')));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('pos-cart-menu')));
      await _settle(tester);
      expect(find.text('Пречек'), findsOneWidget);
      await tester.tap(find.text('Поделиться пречеком'));
      await _settle(tester);
      expect(out.calls, hasLength(1));
      expect(out.calls.single.$2, isTrue);
      expect((await tester.runAsync(() => _audits(f.db)))!, 1);
      expect(tester.takeException(), isNull);
      await tearDownWidgets(tester, f, c);
    });
  });
}
