// W30 (ROADMAP §7.1 row 14, CSI POS-48): a cashier voids a receipt — the
// void dialog shows what goes back (cash, debt, stock), requires a reason,
// then POS-13 takes a manager's PIN and the same void is posted; the audit
// names the approver.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/features/sales/sales_screen.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:flutter/material.dart';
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
  late Customer customer;
  late User cashier, manager;

  setUp(() async {
    f = await Fixture.create();
    final auth = AuthService(f.db);
    cashier = await auth.createUser(name: 'Кассир Дилноза', role: Role.cashier, pin: _cashierPin);
    manager = await auth.createUser(name: 'Менеджер Шахзод', role: Role.manager, pin: _managerPin);
    customer = await f.customer('Бахтиёр', debtLimit: 100000);
    final p = await f.product('Наушники', price: 25000, stock: 5);
    sale = (await SaleService(f.db).checkout(CheckoutRequest(
      lines: [CheckoutLine(productId: p.id, qty: 2, unitPrice: 25000)],
      payments: [PaymentInput('cash', 30000), PaymentInput('debt', 20000)],
      cashierId: f.owner.id,
      shiftId: f.shift.id,
      customerId: customer.id,
    )))
        .sale;
  });

  Future<void> openVoid(WidgetTester tester) async {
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
    await tester.tap(find.text('Аннулировать'));
    await settleAsync(tester);
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settleAsync(tester, rounds: 2);
    await tester.runAsync(f.db.close);
  }

  testWidgets('POS-48 shows what goes back, needs a reason, then POS-13 and the manager PIN', (tester) async {
    await openVoid(tester);
    expect(find.textContaining('Аннулировать чек №'), findsOneWidget);
    expect(find.text('Что произойдёт'), findsOneWidget);
    expect(find.text('Выдайте покупателю ${Money.format(30000)} наличными'), findsOneWidget);
    expect(find.text('Долг клиента уменьшится на ${Money.format(20000)}'), findsOneWidget);
    expect(find.text('Товары вернутся на склад: позиций 1'), findsOneWidget);
    expect(find.textContaining('Аннулирование у кассира — с PIN менеджера'), findsOneWidget);

    // no reason yet: nothing happens, the field says why
    await tester.tap(find.byKey(const Key('void-submit')));
    await settleAsync(tester);
    expect(find.text('Подтверждение менеджера'), findsNothing);
    expect(find.text('Укажите причину'), findsOneWidget);
    // «Другое» needs a comment
    await tester.tap(find.byKey(const Key('void-reason-2')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('void-submit')));
    await settleAsync(tester);
    expect(find.text('Для «Другое» комментарий обязателен'), findsOneWidget);

    await tester.tap(find.byKey(const Key('void-reason-0')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('void-submit')));
    await settleAsync(tester);
    expect(find.text('Подтверждение менеджера'), findsOneWidget);
    expect(find.textContaining(Money.format(50000)), findsWidgets);

    // the cashier's own PIN is refused, the manager's goes through
    await enterPin(tester, _cashierPin);
    expect(find.text('Подтверждающий не может быть кассиром этого чека'), findsOneWidget);
    await enterPin(tester, _managerPin);
    expect(find.text('Подтверждение менеджера'), findsNothing);
    expect(find.textContaining('аннулирован'), findsWidgets);

    final s = (await tester.runAsync(() => (f.db.select(f.db.sales)..where((t) => t.id.equals(sale.id))).getSingle()))!;
    expect(s.status, 'voided');
    expect(s.voidReason, 'Ошибка кассира');
    expect((await tester.runAsync(() => f.reloadC(customer)))!.debtBalance, 0);
    final audit = (await tester.runAsync(() => f.db.select(f.db.auditLog).get()))!;
    expect(audit.singleWhere((a) => a.action == AuditCodes.saleVoid).details, 'Ошибка кассира approved_by=${manager.id}');
    final consumed = audit.singleWhere((a) => a.action == AuditCodes.approvalConsumed);
    expect(consumed.details, startsWith('${PermKeys.posVoid} approved_by=${manager.id}'));
    expect(consumed.entityId, sale.id);
    await cleanup(tester);
  });

  testWidgets('cancelling POS-13 leaves the receipt as it was', (tester) async {
    await openVoid(tester);
    await tester.tap(find.byKey(const Key('void-reason-1')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('void-submit')));
    await settleAsync(tester);
    await tester.tap(find.byKey(const Key('approval-cancel')));
    await settleAsync(tester);
    expect(find.text('Подтверждение менеджера'), findsNothing);
    expect(find.text('Что произойдёт'), findsOneWidget, reason: 'the void dialog stays open');
    final s = (await tester.runAsync(() => (f.db.select(f.db.sales)..where((t) => t.id.equals(sale.id))).getSingle()))!;
    expect(s.status, 'completed');
    await cleanup(tester);
  });
}
