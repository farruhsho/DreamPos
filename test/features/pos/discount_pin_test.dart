// W13 (ROADMAP §7.1 row 1, CANON §22 #1, OQ-E0-01): a manual discount over
// the cashier's limit is confirmed by a manager's PIN in POS-13; the grant
// lives in the cart's memory only and the checkout command consumes it.
// A parked and restored cart, or another cashier taking over the till,
// has no grant: the PIN is asked again before the sale.
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/features/pos/pos_screen.dart';
import 'package:dreampos/modules/m01_tenancy/domain/settings_logic.dart' show SettingKeys;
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
  late User cashier, cashier2, manager;
  late ProviderContainer container;

  Future<void> pumpPos(WidgetTester tester) async {
    f = (await tester.runAsync(Fixture.create))!;
    await tester.runAsync(() async {
      final auth = AuthService(f.db);
      cashier = await auth.createUser(name: 'Кассир', role: Role.cashier, pin: '1357', maxDiscountPercent: 5);
      cashier2 = await auth.createUser(name: 'Кассир 2', role: Role.cashier, pin: '3579', maxDiscountPercent: 5);
      manager = await auth.createUser(name: 'Менеджер', role: Role.manager, pin: _managerPin, maxDiscountPercent: 20);
      await f.product('Пальто', price: 100000, stock: 5);
    });
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(f.db),
      sessionProvider.overrideWith(() => _Session(cashier)),
      parkedCartsFileProvider.overrideWithValue(() async => null), // in memory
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

  /// A 10 % line discount, confirmed by the manager's PIN in POS-13.
  Future<void> discountWithPin(WidgetTester tester) async {
    await tester.tap(find.text('Пальто'));
    await settleAsync(tester);
    await tester.tap(find.byTooltip('Скидка на позицию'));
    await settleAsync(tester);
    await tester.enterText(ddField('Скидка, %'), '10');
    await tester.pump();
    await tester.tap(find.text('Применить'));
    await settleAsync(tester);
    expect(find.text('Подтверждение менеджера'), findsOneWidget);
    expect(find.text('Что подтвердить'), findsOneWidget);
    await enterPin(tester, _managerPin);
    expect(find.text('Подтверждение менеджера'), findsNothing);
  }

  /// Pay → (POS-13 when asked) → cash → the sale.
  Future<Sale> pay(WidgetTester tester, {bool expectPin = false}) async {
    await tester.tap(find.byKey(const Key('pos-pay')));
    await settleAsync(tester);
    if (expectPin) {
      expect(find.text('Подтверждение менеджера'), findsOneWidget, reason: 'the PIN is asked again');
      await enterPin(tester, _managerPin);
    } else {
      expect(find.text('Подтверждение менеджера'), findsNothing);
    }
    await tester.tap(find.byKey(const Key('pay-confirm')));
    await settleAsync(tester);
    expect(find.byKey(const Key('success-change')), findsOneWidget);
    final sale = (await tester.runAsync(() => f.db.select(f.db.sales).getSingle()))!;
    await tester.tap(find.text('Новая продажа (Enter)'));
    await settleAsync(tester);
    return sale;
  }

  testWidgets('over the limit → manager PIN → the grant is consumed by the sale', (tester) async {
    await pumpPos(tester);
    await discountWithPin(tester);
    final cart = container.read(cartProvider);
    expect(cart.grantIds, hasLength(1));
    expect(cart.approverId, manager.id);
    final grant = PermissionGuard.forDb(f.db).approvals.grant(cart.grantIds.single)!;
    expect(grant.key, PermKeys.posDiscountManual);
    expect(grant.consumed, isFalse);

    final sale = await pay(tester);
    expect(sale.total, 90000);
    expect(grant.consumed, isTrue);
    final rows = (await tester.runAsync(() => f.db.select(f.db.auditLog).get()))!;
    expect(rows.singleWhere((a) => a.action == AuditCodes.approvalConsumed).details,
        startsWith('${PermKeys.posDiscountManual} approved_by=${manager.id}'));
    expect(rows.singleWhere((a) => a.action == 'discount.override').userId, manager.id);
    expect(container.read(cartProvider).grantIds, isEmpty);
    await cleanup(tester);
  });

  testWidgets('a parked cart comes back without its grant: the PIN is asked again at payment', (tester) async {
    await pumpPos(tester);
    await discountWithPin(tester);
    final grantId = container.read(cartProvider).grantIds.single;
    final parked = (await tester.runAsync(
        () => container.read(parkedCartsProvider.notifier).park(container.read(cartProvider), cashierName: 'Кассир')))!;
    container.read(cartProvider.notifier).clear();
    final approvals = PermissionGuard.forDb(f.db).approvals;
    expect(approvals.grant(grantId)!.revoked, isTrue, reason: 'clearing the cart withdraws its grants');
    expect(parked.cart.grantIds, isEmpty);
    final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
    expect(prefs.getString(ParkedCartsController.prefsKey), isNot(contains(grantId)), reason: 'never in the parked JSON');

    final back = (await tester.runAsync(() => container.read(parkedCartsProvider.notifier).take(parked.id)))!;
    container.read(cartProvider.notifier).restore(back.cart);
    await settleAsync(tester);
    expect(container.read(cartProvider).approverId, manager.id, reason: 'the approver stays as display data');
    expect(container.read(cartProvider).grantIds, isEmpty);

    final sale = await pay(tester, expectPin: true);
    expect(sale.total, 90000);
    await cleanup(tester);
  });

  testWidgets('another cashier takes over the till: grants withdrawn, the PIN is asked (tile mode)', (tester) async {
    await pumpPos(tester);
    await tester.runAsync(() => f.db.setSetting(SettingKeys.loginPinOnly, '0'));
    await settleAsync(tester);
    await tester.tap(find.text('Пальто'));
    await settleAsync(tester);
    await tester.tap(find.byTooltip('Скидка на позицию'));
    await settleAsync(tester);
    await tester.enterText(ddField('Скидка, %'), '10');
    await tester.pump();
    await tester.tap(find.text('Применить'));
    await settleAsync(tester);
    // tile mode: the approvers are listed (not the cashier); choose the manager
    expect(find.text('Кто подтверждает'), findsOneWidget);
    expect(find.byKey(Key('approver-${cashier.id}')), findsNothing);
    await tester.tap(find.byKey(Key('approver-${manager.id}')));
    await tester.pump();
    expect(find.text('PIN — Менеджер'), findsOneWidget);
    await enterPin(tester, _managerPin);
    final grantId = container.read(cartProvider).grantIds.single;

    container.read(sessionProvider.notifier).login(cashier2);
    await settleAsync(tester);
    expect(PermissionGuard.forDb(f.db).approvals.grant(grantId)!.revoked, isTrue);
    expect(container.read(cartProvider).grantIds, isEmpty);
    expect(container.read(cartProvider).lines.single.manualDiscount, 10000);

    await tester.tap(find.byKey(const Key('pos-pay')));
    await settleAsync(tester);
    expect(find.text('Подтверждение менеджера'), findsOneWidget);
    await tester.tap(find.byKey(Key('approver-${manager.id}')));
    await tester.pump();
    await enterPin(tester, _managerPin);
    await tester.tap(find.byKey(const Key('pay-confirm')));
    await settleAsync(tester);
    final sale = (await tester.runAsync(() => f.db.select(f.db.sales).getSingle()))!;
    expect(sale.cashierId, cashier2.id);
    expect(sale.total, 90000);
    await tester.tap(find.text('Новая продажа (Enter)'));
    await settleAsync(tester);
    await cleanup(tester);
  });
}
