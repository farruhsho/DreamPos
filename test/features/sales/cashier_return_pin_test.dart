// W27 (ROADMAP §7.1 row 14, CANON §22 #14): a cashier returns a receipt —
// the wizard (POS-45) submits, the service asks for the approval, POS-13
// takes a manager's PIN and the SAME command is posted with the grants; the
// audit names the approver (`approval.consumed`, `sale.return …
// approved_by=`, OQ-E0-05). A wrong PIN and the cashier's own PIN are
// refused in the dialog; a method override plus the amount is one PIN for
// two grants (RET-08).
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/features/sales/sales_screen.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/approval_pin.dart';

class _LoggedIn extends SessionNotifier {
  _LoggedIn(this.user);
  final User user;
  @override
  Session? build() => Session(user);
}

const _cashierPin = '4826', _managerPin = '7391';

void main() {
  late Fixture f;
  late Sale sale;
  late User cashier, manager;

  setUp(() async {
    f = await Fixture.create();
    final auth = AuthService(f.db);
    cashier = await auth.createUser(name: 'Кассир Дилноза', role: Role.cashier, pin: _cashierPin);
    manager = await auth.createUser(name: 'Менеджер Шахзод', role: Role.manager, pin: _managerPin);
    final p = await f.product('Наушники', price: 25000, stock: 5);
    sale = (await SaleService(f.db).checkout(CheckoutRequest(
      lines: [CheckoutLine(productId: p.id, qty: 2, unitPrice: 25000)],
      payments: [PaymentInput('cash', 50000)],
      cashierId: f.owner.id,
      shiftId: f.shift.id,
    )))
        .sale;
  });

  Future<void> openWizard(WidgetTester tester) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(f.db), sessionProvider.overrideWith(() => _LoggedIn(cashier))],
      child: const MaterialApp(home: SalesScreen()),
    ));
    await settleAsync(tester);
    await tester.tap(find.text('№${sale.number}'));
    await settleAsync(tester);
    // every seller sees «Возврат»; without the key it hints at the PIN
    expect(find.byTooltip('Нужен PIN менеджера'), findsWidgets);
    await tester.tap(find.text('Возврат'));
    await settleAsync(tester);
    expect(find.textContaining('Возврат по чеку'), findsOneWidget);
    expect(find.textContaining('Возврат у кассира — с PIN менеджера'), findsOneWidget);
  }

  /// Picks one unit, a reason and [method], submits and confirms.
  Future<void> submit(WidgetTester tester, {String method = 'cash'}) async {
    final item = await tester.runAsync(() => f.db.select(f.db.saleItems).getSingle());
    await tester.enterText(find.byKey(Key('qty-${item!.id}')), '1');
    await tester.pump();
    await tester.tap(find.text('Не подошёл'));
    await tester.pump();
    await tester.tap(find.byKey(Key('refund-$method')));
    await tester.pump();
    await tester.tap(find.text('Оформить возврат'));
    await settleAsync(tester);
    await tester.tap(find.text('Оформить возврат').last); // confirmation
    await settleAsync(tester);
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settleAsync(tester, rounds: 2);
    await tester.runAsync(f.db.close);
  }

  testWidgets('cashier → POS-13 → manager PIN → the return is posted; the approver is audited', (tester) async {
    await openWizard(tester);
    await submit(tester);
    // POS-13 lists what is approved and the amount
    expect(find.text('Подтверждение менеджера'), findsOneWidget);
    expect(find.text('Что подтвердить'), findsOneWidget);
    expect(find.textContaining(Money.format(25000)), findsWidgets);
    expect(await tester.runAsync(() => f.db.select(f.db.returns).get()), isEmpty);

    await enterPin(tester, _managerPin);
    expect(find.text('Подтверждение менеджера'), findsNothing);
    expect(find.textContaining('оформлен'), findsOneWidget);

    final ret = (await tester.runAsync(() => f.db.select(f.db.returns).getSingle()))!;
    expect(ret.total, 25000);
    expect(ret.userId, cashier.id);
    final audit = (await tester.runAsync(() => f.db.select(f.db.auditLog).get()))!;
    final consumed = audit.where((a) => a.action == AuditCodes.approvalConsumed).toList();
    expect(consumed, hasLength(1));
    expect(consumed.single.details, startsWith('${PermKeys.posReturnReceipt} approved_by=${manager.id}'));
    expect(consumed.single.userId, cashier.id);
    final saleReturn = audit.singleWhere((a) => a.action == AuditCodes.saleReturn);
    expect(saleReturn.details, endsWith(' approved_by=${manager.id}'));
    await cleanup(tester);
  });

  testWidgets('a wrong PIN and the cashier\'s own PIN are refused in the dialog; Esc cancels', (tester) async {
    await openWizard(tester);
    await submit(tester);

    await enterPin(tester, '9999');
    expect(find.text('Подтверждение менеджера'), findsOneWidget);
    expect(find.text('Неверный PIN'), findsOneWidget);

    await enterPin(tester, _cashierPin);
    expect(find.text('Подтверждающий не может быть кассиром этого чека'), findsOneWidget);
    expect(PermissionGuard.forDb(f.db).approvals.grants, isEmpty);

    // Esc closes POS-13 and the wizard stays open, nothing posted
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settleAsync(tester);
    expect(find.text('Подтверждение менеджера'), findsNothing);
    expect(find.textContaining('Возврат по чеку'), findsOneWidget);
    expect(await tester.runAsync(() => f.db.select(f.db.returns).get()), isEmpty);

    // the same wizard (same command id) goes through on the next try
    await tester.tap(find.text('Оформить возврат'));
    await settleAsync(tester);
    await tester.tap(find.text('Оформить возврат').last);
    await settleAsync(tester);
    await enterPin(tester, _managerPin);
    expect((await tester.runAsync(() => f.db.select(f.db.returns).get()))!, hasLength(1));
    await cleanup(tester);
  });

  testWidgets('another method plus the amount: one PIN, two grants (RET-08)', (tester) async {
    await openWizard(tester);
    // the receipt was paid in cash: a transfer refund is «с PIN менеджера»
    expect(find.descendant(of: find.byKey(const Key('refund-transfer')), matching: find.textContaining('с PIN менеджера')),
        findsOneWidget);
    await submit(tester, method: 'transfer');
    expect(find.textContaining('Чек не оплачивался способом'), findsOneWidget);
    await enterPin(tester, _managerPin);

    final ret = (await tester.runAsync(() => f.db.select(f.db.returns).getSingle()))!;
    expect(ret.refundMethod, 'transfer');
    final grants = PermissionGuard.forDb(f.db).approvals.grants.toList();
    expect(grants.map((g) => g.key), unorderedEquals([PermKeys.posReturnReceipt, PermKeys.posReturnMethodOverride]));
    expect(grants.every((g) => g.consumed && g.approverId == manager.id), isTrue);
    final audit = (await tester.runAsync(() => f.db.select(f.db.auditLog).get()))!;
    expect(audit.where((a) => a.action == AuditCodes.approvalConsumed), hasLength(2));
    expect(audit.where((a) => a.action == AuditCodes.saleReturnMethodOverride), hasLength(1));
    await cleanup(tester);
  });
}
