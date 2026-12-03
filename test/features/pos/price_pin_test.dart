// ROADMAP §7.1 row 14 (PW ПР-POS-06, D-018): a cashier without the right to
// change prices changes a line price with a manager's PIN in POS-13 (the
// same dialog as returns and voids); the grant stays in the cart and the
// checkout command consumes it (`approval.consumed` for pos.price.override).
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/features/pos/pos_screen.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';
import '../../support/approval_pin.dart';
import '../../support/dd_finders.dart';

class _Session extends SessionNotifier {
  _Session(this.first);
  final User first;
  @override
  Session? build() => Session(first);
}

const _managerPin = '2468';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late Fixture f;
  late User cashier, manager;
  late ProviderContainer container;

  Future<void> pumpPos(WidgetTester tester) async {
    f = (await tester.runAsync(Fixture.create))!;
    await tester.runAsync(() async {
      final auth = AuthService(f.db);
      cashier = await auth.createUser(name: 'Кассир', role: Role.cashier, pin: '1357', maxDiscountPercent: 5);
      manager = await auth.createUser(name: 'Менеджер', role: Role.manager, pin: _managerPin, maxDiscountPercent: 20);
      await f.product('Пальто', price: 100000, stock: 5);
    });
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(f.db),
      sessionProvider.overrideWith(() => _Session(cashier)),
      parkedCartsFileProvider.overrideWithValue(() async => null),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MaterialApp(home: PosScreen())));
    await settleAsync(tester);
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => f.db.close().timeout(const Duration(seconds: 5), onTimeout: () {}));
  }

  testWidgets('a cashier changes a price: POS-13 → manager PIN → the sale consumes the grant', (tester) async {
    await pumpPos(tester);
    expect(Session(cashier).role, Role.cashier);
    expect(Session(cashier).can(Perm.editPrices), isFalse);
    await tester.tap(find.text('Пальто'));
    await settleAsync(tester);

    // the price is not a dead end: the hint names the way out
    final price = find.byTooltip('Изменить цену — нужен PIN менеджера');
    expect(price, findsOneWidget);
    expect(find.byTooltip('Нет права изменять цены'), findsNothing);
    await tester.tap(price);
    await settleAsync(tester);
    await tester.enterText(ddField('Новая цена'), '90000');
    await tester.pump();
    await tester.tap(find.text('Применить'));
    await settleAsync(tester);

    expect(find.text('Подтверждение менеджера'), findsOneWidget);
    expect(find.textContaining('Пальто: цена '), findsOneWidget, reason: 'the reason names the line and both prices');
    expect(container.read(cartProvider).lines.single.unitPrice, 100000, reason: 'not changed before the PIN');
    await enterPin(tester, _managerPin);
    expect(find.text('Подтверждение менеджера'), findsNothing);

    final cart = container.read(cartProvider);
    expect(cart.lines.single.unitPrice, 90000);
    expect(cart.lines.single.priceEditedBy, cashier.id);
    final grant = PermissionGuard.forDb(f.db).approvals.grant(cart.grantIds.single)!;
    expect(grant.key, PermKeys.posPriceOverride);
    expect(grant.approverId, manager.id);

    await tester.tap(find.byKey(const Key('pos-pay')));
    await settleAsync(tester);
    expect(find.text('Подтверждение менеджера'), findsNothing, reason: 'the grant of the cart is used');
    await tester.tap(find.byKey(const Key('pay-confirm')));
    await settleAsync(tester);
    expect(find.byKey(const Key('success-change')), findsOneWidget);
    final sale = (await tester.runAsync(() => f.db.select(f.db.sales).getSingle()))!;
    expect(sale.total, 90000);
    expect(sale.cashierId, cashier.id);
    expect(grant.consumed, isTrue);
    final rows = (await tester.runAsync(() => f.db.select(f.db.auditLog).get()))!;
    expect(rows.singleWhere((a) => a.action == AuditCodes.approvalConsumed).details,
        startsWith('${PermKeys.posPriceOverride} approved_by=${manager.id}'));
    expect(rows.singleWhere((a) => a.action == AuditCodes.posPriceEdit).details, contains('approved_by=${manager.id}'));
    await tester.tap(find.text('Новая продажа (Enter)'));
    await settleAsync(tester);
    await cleanup(tester);
  });

  testWidgets('cancelling POS-13 leaves the price as it was', (tester) async {
    await pumpPos(tester);
    await tester.tap(find.text('Пальто'));
    await settleAsync(tester);
    await tester.tap(find.byTooltip('Изменить цену — нужен PIN менеджера'));
    await settleAsync(tester);
    await tester.enterText(ddField('Новая цена'), '80000');
    await tester.pump();
    await tester.tap(find.text('Применить'));
    await settleAsync(tester);
    expect(find.text('Подтверждение менеджера'), findsOneWidget);
    await tester.tap(find.text('Отмена').last);
    await settleAsync(tester);
    final cart = container.read(cartProvider);
    expect(cart.lines.single.unitPrice, 100000);
    expect(cart.lines.single.priceEditedBy, isNull);
    expect(cart.grantIds, isEmpty);
    await cleanup(tester);
  });
}
