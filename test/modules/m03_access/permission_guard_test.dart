// E4 (UR §14.2 adapted to v7): PermissionGuard in every mutating service
// method, approval grants (UR §6.2, RET-08), the manual-discount approver
// re-check (canon §22 #1), system and unattributed actors, stale sessions.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart' show DocTypes;
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/domain/posting/session_snapshots.dart';
import 'package:dreampos/modules/m03_access/domain/access_rules.dart';
import 'package:dreampos/modules/m03_access/domain/approval_service.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';
import 'package:dreampos/modules/m03_access/domain/permission_resolver.dart';
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart';
import 'package:dreampos/modules/m07_purchasing/domain/supplier_service.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m11_marketing/domain/gift_card_service.dart';
import 'package:dreampos/modules/m12_credit/domain/customer_service.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_logic.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

const ownerPin = '2580', cashierPin = '4826', managerPin = '7391', storePin = '5937', adminPin = '6284';

late Fixture f;
late User cashier, manager, storekeeper, admin;

Future<void> _users() async {
  final auth = AuthService(f.db);
  cashier = await auth.createUser(name: 'Кассир', role: Role.cashier, pin: cashierPin, maxDiscountPercent: 5);
  manager = await auth.createUser(name: 'Менеджер', role: Role.manager, pin: managerPin, maxDiscountPercent: 10);
  storekeeper = await auth.createUser(name: 'Кладовщик', role: Role.storekeeper, pin: storePin);
  admin = await auth.createUser(name: 'Админ', role: Role.admin, pin: adminPin);
}

/// Row counts of every table (a refused command writes nothing).
Future<Map<String, int>> _counts() async {
  final out = <String, int>{};
  final tables = await f.db.customSelect("SELECT name FROM sqlite_master WHERE type = 'table'").get();
  for (final t in tables) {
    final name = t.read<String>('name');
    if (name.startsWith('sqlite_')) continue;
    out[name] = (await f.db.customSelect('SELECT COUNT(*) AS c FROM "$name"').getSingle()).read<int>('c');
  }
  return out;
}

/// [run] is refused for [key] with one of [codes], and nothing is written.
Future<void> expectDenied(Future<Object?> Function() run, String key,
    {Set<String> codes = const {ErrorCodes.noPermission, ErrorCodes.approvalRequired}}) async {
  final before = await _counts();
  try {
    await run();
    fail('expected a refusal for $key');
  } on AccessDeniedException catch (e) {
    expect(e.key, key);
    expect(codes, contains(e.code), reason: '${e.code}: ${e.message}');
  }
  expect(await _counts(), before, reason: 'a refused command must not write');
}

Future<Sale> _sale({int qty = 2, int price = 1000, String? customerId, List<PaymentInput>? pays}) async {
  final p = await f.product('Товар ${DateTime.now().microsecondsSinceEpoch}', price: price, stock: 50);
  return (await SaleService(f.db).checkout(CheckoutRequest(
    lines: [CheckoutLine(productId: p.id, qty: qty.toDouble(), unitPrice: price)],
    payments: pays ?? [PaymentInput('cash', qty * price)],
    cashierId: f.owner.id,
    shiftId: f.shift.id,
    customerId: customerId,
  )))
      .sale;
}

Future<SaleItem> _item(Sale s) =>
    (f.db.select(f.db.saleItems)..where((i) => i.saleId.equals(s.id))).getSingle();

Future<Supplier> _supplier({int balance = 100000}) async {
  final id = newId();
  await f.db.into(f.db.suppliers).insert(SuppliersCompanion.insert(id: id, name: 'Поставщик $id'));
  if (balance != 0) {
    await SupplierLedgerService(f.db)
        .post(supplierId: id, kind: SupplierLedgerKind.adjustment, amount: balance, userId: f.owner.id);
  }
  return (f.db.select(f.db.suppliers)..where((s) => s.id.equals(id))).getSingle();
}

void main() {
  setUp(() async {
    SessionSnapshots.reset();
    f = await Fixture.create();
    await _users();
  });
  tearDown(() async {
    SessionSnapshots.reset();
    await f.db.close();
  });

  group('refusal without the right (one per command), nothing written', () {
    test('SaleService.checkout: pos.sell', () async {
      final p = await f.product('Чай');
      await expectDenied(
          () => SaleService(f.db).checkout(CheckoutRequest(
              lines: [CheckoutLine(productId: p.id, qty: 1, unitPrice: 1000)],
              payments: [PaymentInput('cash', 1000)],
              cashierId: storekeeper.id,
              shiftId: f.shift.id)),
          PermKeys.posSell);
    });

    test('SaleService.checkout: pos.price.override of the user who edited the price', () async {
      final p = await f.product('Чай');
      CheckoutRequest req(String editor) => CheckoutRequest(
          lines: [CheckoutLine(productId: p.id, qty: 1, unitPrice: 800, basePrice: 1000, priceEditedBy: editor)],
          payments: [PaymentInput('cash', 800)],
          cashierId: cashier.id,
          shiftId: f.shift.id);
      await expectDenied(() => SaleService(f.db).checkout(req(cashier.id)), PermKeys.posPriceOverride);
      // A manager edited the price, the cashier checks the cart out: allowed, as today.
      final res = await SaleService(f.db).checkout(req(manager.id));
      expect(res.sale.total, 800);
    });

    test('SaleService.checkout: an editor deactivated or demoted since the edit and signed out does not block the '
        'sale (v7 behaviour, OQ-E4-40)', () async {
      final p = await f.product('Чай', stock: 10);
      CheckoutRequest req() => CheckoutRequest(
          lines: [CheckoutLine(productId: p.id, qty: 1, unitPrice: 800, basePrice: 1000, priceEditedBy: manager.id)],
          payments: [PaymentInput('cash', 800)],
          cashierId: cashier.id,
          shiftId: f.shift.id);
      await (f.db.update(f.db.users)..where((u) => u.id.equals(manager.id)))
          .write(const UsersCompanion(isActive: Value(false)));
      expect((await SaleService(f.db).checkout(req())).sale.total, 800);
      await (f.db.update(f.db.users)..where((u) => u.id.equals(manager.id)))
          .write(const UsersCompanion(isActive: Value(true), role: Value('cashier')));
      expect((await SaleService(f.db).checkout(req())).sale.total, 800);
      // The editor still signed in (with the demoted role) is checked as before.
      SessionSnapshots.signIn(manager.id, 'cashier');
      await expectDenied(() => SaleService(f.db).checkout(req()), PermKeys.posPriceOverride);
    });

    test('SaleService.returnItems: pos.return.receipt', () async {
      final s = await _sale();
      await expectDenied(
          () async => SaleService(f.db).returnItems(
              saleId: s.id,
              lines: [ReturnLineInput((await _item(s)).id, 1)],
              refundMethod: 'cash',
              userId: cashier.id,
              shiftId: f.shift.id),
          PermKeys.posReturnReceipt);
    });

    test('SaleService.voidSale: pos.void', () async {
      final s = await _sale();
      await expectDenied(
          () => SaleService(f.db).voidSale(s.id, userId: cashier.id, reason: 'ошибка', shiftId: f.shift.id),
          PermKeys.posVoid);
      await SaleService(f.db).voidSale(s.id, userId: manager.id, reason: 'ошибка', shiftId: f.shift.id);
    });

    test('ReceiptService.post / reverse: stock.receive / stock.receive.reverse', () async {
      final p = await f.product('Чай');
      final lines = [ReceiptLineInput(productId: p.id, qty: 2, unitCost: 500)];
      await expectDenied(() => ReceiptService(f.db).post(lines: lines, userId: cashier.id), PermKeys.stockReceive);
      final r = await ReceiptService(f.db).post(lines: lines, userId: storekeeper.id);
      await expectDenied(() => ReceiptService(f.db).reverse(r.id, reason: 'ошибка', userId: cashier.id),
          PermKeys.stockReceiveReverse);
      await ReceiptService(f.db).reverse(r.id, reason: 'ошибка', userId: storekeeper.id);
    });

    test('ReceiptService.post: new retail prices only with catalog.price.edit (ignored otherwise, as before)',
        () async {
      final p = await f.product('Чай', price: 1000);
      final lines = [ReceiptLineInput(productId: p.id, qty: 1, unitCost: 500, newPrice: 1500)];
      await ReceiptService(f.db).post(lines: lines, userId: storekeeper.id);
      expect((await f.reload(p)).price, 1000);
      await ReceiptService(f.db).post(lines: lines, userId: manager.id);
      expect((await f.reload(p)).price, 1500);
    });

    test('SupplierLedgerService.pay: purchasing.payment; cash also cash.in_out', () async {
      final s = await _supplier();
      final svc = SupplierLedgerService(f.db);
      await expectDenied(
          () => svc.pay(supplierId: s.id, amount: 1000, method: 'card', userId: cashier.id), PermKeys.purchasingPayment);
      await expectDenied(
          () => svc.pay(supplierId: s.id, amount: 1000, method: 'cash', shiftId: f.shift.id, userId: storekeeper.id),
          PermKeys.cashInOut);
      await svc.pay(supplierId: s.id, amount: 1000, method: 'card', userId: storekeeper.id);
    });

    test('SupplierLedgerService.cancelPayment: purchasing.payment.cancel; cash also cash.in_out', () async {
      final s = await _supplier();
      final svc = SupplierLedgerService(f.db);
      final card = await svc.pay(supplierId: s.id, amount: 1000, method: 'card', userId: f.owner.id);
      final cash = await svc.pay(supplierId: s.id, amount: 1000, method: 'cash', shiftId: f.shift.id, userId: f.owner.id);
      await expectDenied(
          () => svc.cancelPayment(card, reason: 'ошибка', userId: cashier.id), PermKeys.purchasingPaymentCancel);
      await expectDenied(() => svc.cancelPayment(cash, reason: 'ошибка', userId: storekeeper.id), PermKeys.cashInOut);
      await svc.cancelPayment(card, reason: 'ошибка', userId: storekeeper.id);
    });

    test('SupplierLedgerService.adjust: purchasing.ledger.adjust', () async {
      final s = await _supplier();
      await expectDenied(() => SupplierLedgerService(f.db).adjust(s.id, 500, reason: 'сверка', userId: manager.id),
          PermKeys.purchasingLedgerAdjust);
      await SupplierLedgerService(f.db).adjust(s.id, 500, reason: 'сверка', userId: admin.id);
    });

    test('StockService.writeOff / setStock / completeCount', () async {
      final p = await f.product('Чай', stock: 10);
      final svc = StockService(f.db);
      await expectDenied(
          () => svc.writeOff(productId: p.id, qty: 1, reason: 'бой', userId: cashier.id), PermKeys.stockWriteoff);
      await expectDenied(
          () => svc.setStock(productId: p.id, newQty: 5, reason: 'пересорт', userId: cashier.id), PermKeys.stockAdjust);
      final countId = newId();
      await f.db.into(f.db.inventoryCounts).insert(InventoryCountsCompanion.insert(id: countId, number: 1));
      await f.db.into(f.db.inventoryCountItems).insert(InventoryCountItemsCompanion.insert(
          id: newId(),
          countId: countId,
          productId: p.id,
          expectedQty: 10,
          countedQty: const Value(7),
          // Counted an hour ago: the write-off below is after the counting moment
          // (CANON §22 #7, whole-second precision), not racing it under load.
          updatedAt: Value(DateTime.now().subtract(const Duration(hours: 1)))));
      await expectDenied(() => svc.completeCount(countId, userId: cashier.id), PermKeys.stockCountPost);
      await svc.writeOff(productId: p.id, qty: 1, reason: 'бой', userId: storekeeper.id);
      await svc.completeCount(countId, userId: storekeeper.id);
      // book 10 at the count, counted 7 → −3, applied after the write-off: 9 − 3
      expect((await f.reload(p)).stockQty, 6);
    });

    test('GiftCardService.sell / voidSale: gift_cards.sell / gift_cards.void_sale', () async {
      final svc = GiftCardService(f.db);
      GiftCardSaleRequest req(String code, String user) => GiftCardSaleRequest(
          code: code,
          amount: 5000,
          payments: const [GiftSalePaymentInput('cash', 5000)],
          cashierId: user,
          shiftId: f.shift.id);
      await expectDenied(() => svc.sell(req('GIFT000001', storekeeper.id)), PermKeys.giftCardsSell);
      final sold = await svc.sell(req('GIFT000002', cashier.id));
      await expectDenied(
          () => svc.voidSale(sold.saleId, reason: 'ошибка', userId: cashier.id, shiftId: f.shift.id),
          PermKeys.giftCardsVoidSale);
      await svc.voidSale(sold.saleId, reason: 'ошибка', userId: manager.id, shiftId: f.shift.id);
    });

    test('CustomerService.payDebt / adjustBonus', () async {
      final c = await f.customer('Клиент', bonus: 100);
      await (f.db.update(f.db.customers)..where((t) => t.id.equals(c.id)))
          .write(const CustomersCompanion(debtBalance: Value(5000)));
      final svc = CustomerService(f.db);
      await expectDenied(
          () => svc.payDebt(customerId: c.id, amount: 1000, method: 'card', userId: storekeeper.id),
          PermKeys.debtsPaymentAccept);
      await svc.payDebt(customerId: c.id, amount: 1000, method: 'card', userId: cashier.id);
      await expectDenied(
          () => svc.adjustBonus(customerId: c.id, delta: 10, userId: cashier.id, reason: 'акция'),
          PermKeys.loyaltyBonusAdjust);
      await svc.adjustBonus(customerId: c.id, delta: 10, userId: manager.id, reason: 'акция');
    });

    test('ShiftService.open / cashMovement / close and closeShiftWithCollection', () async {
      final svc = ShiftService(f.db);
      await expectDenied(
          () => svc.open(userId: storekeeper.id, openingCash: 0, registerId: 'r2'), PermKeys.shiftOpen);
      for (final (kind, key) in [
        ('pay_in', PermKeys.cashInOut),
        ('pay_out', PermKeys.cashInOut),
        ('expense', PermKeys.cashExpense),
        ('collection', PermKeys.cashCollection),
      ]) {
        await expectDenied(
            () => svc.cashMovement(shiftId: f.shift.id, kind: kind, amount: 100, userId: storekeeper.id), key);
        await svc.cashMovement(shiftId: f.shift.id, kind: kind, amount: 100, userId: cashier.id);
      }
      await expectDenied(
          () => svc.close(shiftId: f.shift.id, userId: storekeeper.id, countedCash: 0), PermKeys.shiftClose);
      await expectDenied(
          () => closeShiftWithCollection(f.db,
              shiftId: f.shift.id, userId: storekeeper.id, counted: 9800, collection: 1000),
          PermKeys.cashCollection);
      // A cashier closes the shift the owner opened (shift.close.other is not checked, OQ-P3).
      await closeShiftWithCollection(f.db, shiftId: f.shift.id, userId: cashier.id, counted: 9800, collection: 1000);
    });
  });

  group('approval grants (injected limits; UR §6.2, §14.2)', () {
    late PermissionGuard guard;
    late DateTime now;
    late Sale sale;
    late SaleItem item;

    setUp(() async {
      now = DateTime(2026, 12, 1, 10);
      guard = PermissionGuard.install(
          f.db,
          PermissionGuard(f.db,
              resolver: LegacyRolePermissionResolver(f.db, limitsOverride: {
                'manager': {'pos.return.receipt.max_amount': 1500},
                'admin': {'pos.return.receipt.max_amount': 800},
              }),
              clock: () => now));
      sale = await _sale(qty: 3);
      item = await _item(sale);
    });

    Future<Return> ret(String userId,
            {List<String> grants = const [], double qty = 1, String method = 'cash', String? shiftId = '', DateTime? at}) =>
        SaleService(f.db).returnItems(
            saleId: sale.id,
            lines: [ReturnLineInput(item.id, qty)],
            refundMethod: method,
            userId: userId,
            shiftId: shiftId == '' ? f.shift.id : shiftId,
            ctx: CommandContext(Actor.user(userId), approvalIds: grants, now: at));

    Future<List<ApprovalGrant>> grant(String pin, String actorId, {int amount = 2000, String? docId, String? key}) =>
        guard.approvals.verifyOnSite(pin: pin, actorId: actorId, bases: [
          ApprovalBasis(key ?? PermKeys.posReturnReceipt,
              docType: DocTypes.returns, docId: docId ?? sale.id, values: {'max_amount': amount}),
        ]);

    test('within the limit: no approval; cumulative per sale (UR §2.5 p.6): the second return needs one', () async {
      await ret(manager.id); // 1000 ≤ 1500
      try {
        await ret(manager.id); // 1000 + 1000 = 2000 > 1500
        fail('approval expected');
      } on AccessDeniedException catch (e) {
        expect(e.code, ErrorCodes.approvalRequired);
        expect(e.key, PermKeys.posReturnReceipt);
      }
    });

    test('over the limit: approval_required, then success with a grant that is consumed once', () async {
      await expectDenied(() => ret(manager.id, qty: 2), PermKeys.posReturnReceipt,
          codes: {ErrorCodes.approvalRequired});
      final g = await grant(ownerPin, manager.id);
      expect(g, hasLength(1));
      await ret(manager.id, qty: 2, grants: [g.single.id]);
      expect(g.single.consumed, isTrue);
      // re-use of a consumed grant
      await expectDenied(() => ret(manager.id, grants: [g.single.id], qty: 1), PermKeys.posReturnReceipt,
          codes: {ErrorCodes.approvalRequired, ErrorCodes.approvalInvalid});
    });

    test('self-approval is refused (approver_self) and creates no grant', () async {
      await expectLater(grant(managerPin, manager.id),
          throwsA(isA<AccessDeniedException>().having((e) => e.code, 'code', ErrorCodes.approverSelf)));
      expect(guard.approvals.grants, isEmpty);
    });

    test('approver without the right (approver_no_perm) and over his own limit (approver_limit)', () async {
      await expectLater(grant(cashierPin, manager.id),
          throwsA(isA<AccessDeniedException>().having((e) => e.code, 'code', ErrorCodes.approverNoPerm)));
      await expectLater(grant(adminPin, manager.id),
          throwsA(isA<AccessDeniedException>().having((e) => e.code, 'code', ErrorCodes.approverLimit)));
      expect(guard.approvals.grants, isEmpty);
    });

    test('expired, raised value, other document, other actor', () async {
      final g1 = await grant(ownerPin, manager.id);
      await expectDenied(
          () => ret(manager.id, qty: 2, grants: [g1.single.id], at: now.add(const Duration(seconds: 121))),
          PermKeys.posReturnReceipt,
          codes: {ErrorCodes.approvalExpired});
      final g2 = await grant(ownerPin, manager.id, amount: 2000);
      await expectDenied(() => ret(manager.id, qty: 3, grants: [g2.single.id]), PermKeys.posReturnReceipt,
          codes: {ErrorCodes.approvalChanged});
      final g3 = await grant(ownerPin, manager.id, docId: 'other-sale');
      await expectDenied(() => ret(manager.id, qty: 2, grants: [g3.single.id]), PermKeys.posReturnReceipt,
          codes: {ErrorCodes.approvalChanged});
      final g4 = await grant(ownerPin, admin.id);
      await expectDenied(() => ret(manager.id, qty: 2, grants: [g4.single.id]), PermKeys.posReturnReceipt,
          codes: {ErrorCodes.approvalInvalid});
    });

    test('approver deactivated or demoted after approving: re-checked in the transaction (UR §6.2 p.5)', () async {
      final second = await AuthService(f.db).createUser(name: 'Админ 2', role: Role.admin, pin: '3159');
      final g = await guard.approvals.verifyOnSite(pin: '3159', actorId: manager.id, bases: [
        ApprovalBasis(PermKeys.posReturnReceipt,
            docType: DocTypes.returns, docId: sale.id, values: const {'max_amount': 700}),
      ]);
      await (f.db.update(f.db.users)..where((u) => u.id.equals(second.id)))
          .write(const UsersCompanion(role: Value('cashier')));
      // 1000 is within the manager's own limit: no approval needed, grant untouched.
      final g2 = await guard.approvals.verifyOnSite(pin: ownerPin, actorId: manager.id, bases: [
        ApprovalBasis(PermKeys.posReturnReceipt,
            docType: DocTypes.returns, docId: sale.id, values: const {'max_amount': 2000}),
      ]);
      await (f.db.update(f.db.users)..where((u) => u.id.equals(f.owner.id)))
          .write(const UsersCompanion(isActive: Value(false)));
      await expectDenied(() => ret(manager.id, qty: 2, grants: [g2.single.id]), PermKeys.posReturnReceipt,
          codes: {ErrorCodes.userInactive});
      expect(g.single.consumed, isFalse);
    });

    test('a command that fails after the guard does not consume the grant', () async {
      final g = await grant(ownerPin, manager.id);
      // cash refund without a shift fails (since Э0 the shift is checked
      // before the approvals, §22 #2(d)); the grant stays unconsumed
      await expectLater(ret(manager.id, qty: 2, grants: [g.single.id], shiftId: null), throwsA(isA<BusinessException>()));
      expect(g.single.consumed, isFalse);
      await ret(manager.id, qty: 2, grants: [g.single.id]);
      expect(g.single.consumed, isTrue);
    });

    test('RET-08: one PIN entry creates a grant per basis; the document consumes all of them', () async {
      // The cashier has neither pos.return.receipt nor pos.return.method_override
      // (both «П+Л»): two bases, one PIN of the owner.
      List<ApprovalBasis> bases(int amount) => [
            ApprovalBasis(PermKeys.posReturnReceipt,
                docType: DocTypes.returns, docId: sale.id, values: {'max_amount': amount}),
            ApprovalBasis(PermKeys.posReturnMethodOverride, docType: DocTypes.returns, docId: sale.id),
          ];
      await expectDenied(() => ret(cashier.id, method: 'card'), PermKeys.posReturnReceipt,
          codes: {ErrorCodes.approvalRequired});
      // An approver who fails one basis gets no grant at all.
      await expectLater(guard.approvals.verifyOnSite(pin: managerPin, actorId: cashier.id, bases: bases(2000)),
          throwsA(isA<AccessDeniedException>()
              .having((e) => e.code, 'code', ErrorCodes.approverLimit)
              .having((e) => e.key, 'key', PermKeys.posReturnReceipt)));
      expect(guard.approvals.grants, isEmpty);
      final gs = await guard.approvals.verifyOnSite(pin: ownerPin, actorId: cashier.id, bases: bases(1000));
      expect(gs, hasLength(2));
      // Only one of the two grants: the second basis is still missing.
      await expectDenied(() => ret(cashier.id, method: 'card', grants: [gs.first.id]),
          PermKeys.posReturnMethodOverride,
          codes: {ErrorCodes.approvalRequired});
      expect(gs.first.consumed, isFalse);
      await ret(cashier.id, method: 'card', grants: [for (final g in gs) g.id]);
      expect(gs.every((g) => g.consumed), isTrue);
    });
  });

  group('manual discount approver (canon §22 #1, OQ-P4; PIN in the command since Э0)', () {
    late Product p;
    setUp(() async => p = await f.product('Лампа', price: 10000, stock: 10));

    CheckoutRequest req(String cashierId, {int discount = 1000, String? approver}) => CheckoutRequest(
          lines: [CheckoutLine(productId: p.id, qty: 1, unitPrice: 10000, manualDiscount: discount)],
          payments: [PaymentInput('cash', 10000 - discount)],
          cashierId: cashierId,
          shiftId: f.shift.id,
          discountApprovedBy: approver,
        );

    Future<void> refused(Future<Object?> Function() run, String code) async {
      final before = await _counts();
      await expectLater(run(), throwsA(isA<BusinessException>().having((e) => e.code, 'code', code)));
      expect(await _counts(), before);
    }

    // Since Э0 (§22 #1, ROADMAP §7.1 row 1, OQ-E0-01) the approver's id on
    // the cart (`discountApprovedBy`) is display data: these cases asserted
    // the pre-Э0 re-check of that id (user_inactive, approver_no_perm,
    // approver_limit, discount_limit). They now go through the grant (the
    // approver's PIN in the same command) and the bare id is `approval_required`.
    Future<List<ApprovalGrant>> discountGrant(String pin, String actorId, {double pct = 8, int amount = 800}) =>
        PermissionGuard.forDb(f.db).approvals.verifyOnSite(pin: pin, actorId: actorId, bases: [
          ApprovalBasis(PermKeys.posDiscountManual,
              docType: DocTypes.sales, values: {'max_pct': pct, 'manual_amount': amount}),
        ]);
    CommandContext withGrants(String actorId, List<ApprovalGrant> gs) =>
        CommandContext(Actor.user(actorId), approvalIds: [for (final g in gs) g.id]);

    test('the approver id alone is not an approval: approval_required with the basis', () async {
      final before = await _counts();
      await expectLater(
          SaleService(f.db).checkout(req(cashier.id, discount: 800, approver: manager.id)),
          throwsA(isA<ApprovalRequiredException>()
              .having((e) => e.code, 'code', ErrorCodes.approvalRequired)
              .having((e) => e.bases.single.key, 'key', PermKeys.posDiscountManual)
              .having((e) => e.bases.single.values['manual_amount'], 'amount', 800)
              .having((e) => (e.bases.single.values['max_pct'] as num).toDouble(), 'pct', closeTo(8, 0.001))));
      expect(await _counts(), before);
    });

    test('approver deactivated after approving: refused', () async {
      final gs = await discountGrant(managerPin, cashier.id);
      await (f.db.update(f.db.users)..where((u) => u.id.equals(manager.id)))
          .write(const UsersCompanion(isActive: Value(false)));
      await refused(
          () => SaleService(f.db)
              .checkout(req(cashier.id, discount: 800, approver: manager.id), ctx: withGrants(cashier.id, gs)),
          ErrorCodes.userInactive);
    });

    test('approver without applyDiscount (a cashier with a high limit): refused', () async {
      final c2 = await AuthService(f.db)
          .createUser(name: 'Кассир 2', role: Role.cashier, pin: '3159', maxDiscountPercent: 50);
      await refused(() => discountGrant('3159', cashier.id), ErrorCodes.approverNoPerm);
      await refused(() => SaleService(f.db).checkout(req(cashier.id, approver: c2.id)), ErrorCodes.approvalRequired);
    });

    test('approver limit too low: refused with the approver message', () async {
      await refused(() => discountGrant(managerPin, cashier.id, pct: 15, amount: 1500), ErrorCodes.approverLimit);
      // within the approver's limit: allowed, audited as before
      final gs = await discountGrant(managerPin, cashier.id);
      final res = await SaleService(f.db)
          .checkout(req(cashier.id, discount: 800, approver: manager.id), ctx: withGrants(cashier.id, gs));
      expect(res.sale.total, 9200);
      final audit = await (f.db.select(f.db.auditLog)..where((a) => a.action.equals('discount.override'))).get();
      expect(audit.single.userId, manager.id);
    });

    test('approver == actor: his own limit decides (over it: approval_required since Э0)', () async {
      await refused(() => SaleService(f.db).checkout(req(manager.id, discount: 1500, approver: manager.id)),
          ErrorCodes.approvalRequired);
      final res = await SaleService(f.db).checkout(req(manager.id, discount: 1000, approver: manager.id));
      expect(res.sale.total, 9000);
    });

    test('stale grants of a cart (expired, revoked, other cashier, consumed) count as none', () async {
      final guard = PermissionGuard.install(f.db, PermissionGuard(f.db, clock: () => DateTime(2026, 12, 1, 10)));
      Future<List<ApprovalGrant>> grant(String actorId) => guard.approvals.verifyOnSite(
          pin: managerPin,
          actorId: actorId,
          bases: const [
            ApprovalBasis(PermKeys.posDiscountManual, docType: DocTypes.sales, values: {'max_pct': 8, 'manual_amount': 800}),
          ]);
      Future<void> required(List<ApprovalGrant> gs, {DateTime? now}) => refused(
          () => SaleService(f.db).checkout(req(cashier.id, discount: 800),
              ctx: CommandContext(Actor.user(cashier.id), approvalIds: [for (final g in gs) g.id], now: now)),
          ErrorCodes.approvalRequired);
      // expired (30 min, approval_discount_grant_ttl_sec)
      await required(await grant(cashier.id), now: DateTime(2026, 12, 1, 10, 31));
      // revoked: the cart was cleared / the cashier signed out
      final revoked = await grant(cashier.id);
      guard.approvals.revoke([revoked.single.id]);
      await required(revoked);
      final signedOut = await grant(cashier.id);
      guard.approvals.revokeFor(cashier.id);
      await required(signedOut);
      // issued to another cashier (the cart was taken over)
      final c2 = await AuthService(f.db).createUser(name: 'Кассир 2', role: Role.cashier, pin: '3159', maxDiscountPercent: 5);
      await required(await grant(c2.id));
      // consumed by an earlier sale
      final once = await grant(cashier.id);
      await SaleService(f.db).checkout(req(cashier.id, discount: 800),
          ctx: CommandContext(Actor.user(cashier.id), approvalIds: [once.single.id]));
      await required(once);
    });

    test('grant path: PIN in this command; a raised discount needs a new approval', () async {
      final guard = PermissionGuard.forDb(f.db);
      final g = await guard.approvals.verifyOnSite(pin: managerPin, actorId: cashier.id, bases: const [
        ApprovalBasis(PermKeys.posDiscountManual,
            docType: DocTypes.sales, values: {'max_pct': 8, 'manual_amount': 800}),
      ]);
      CommandContext ctx() => CommandContext(Actor.user(cashier.id), approvalIds: [g.single.id]);
      await refused(() => SaleService(f.db).checkout(req(cashier.id, discount: 900), ctx: ctx()),
          ErrorCodes.approvalChanged);
      final res = await SaleService(f.db).checkout(req(cashier.id, discount: 800), ctx: ctx());
      expect(res.sale.total, 9200);
      expect(g.single.consumed, isTrue);
    });

    test('RET-08 at checkout: discount and debt over limits, one PIN, two grants', () async {
      final guard = PermissionGuard.install(
          f.db,
          PermissionGuard(f.db,
              resolver: LegacyRolePermissionResolver(f.db, limitsOverride: {
                'cashier': {'pos.sell.debt.max_amount': 0},
              })));
      final c = await f.customer('Должник', debtLimit: 100000);
      CheckoutRequest debtReq() => CheckoutRequest(
            lines: [CheckoutLine(productId: p.id, qty: 1, unitPrice: 10000, manualDiscount: 800)],
            payments: [PaymentInput('debt', 9200)],
            cashierId: cashier.id,
            shiftId: f.shift.id,
            customerId: c.id,
          );
      final gs = await guard.approvals.verifyOnSite(pin: ownerPin, actorId: cashier.id, bases: const [
        ApprovalBasis(PermKeys.posDiscountManual, docType: DocTypes.sales, values: {'max_pct': 8, 'manual_amount': 800}),
        ApprovalBasis(PermKeys.posSellDebt, docType: DocTypes.sales, values: {'max_amount': 9200}),
      ]);
      await expectDenied(
          () => SaleService(f.db)
              .checkout(debtReq(), ctx: CommandContext(Actor.user(cashier.id), approvalIds: [gs.first.id])),
          PermKeys.posSellDebt,
          codes: {ErrorCodes.approvalRequired});
      final res = await SaleService(f.db)
          .checkout(debtReq(), ctx: CommandContext(Actor.user(cashier.id), approvalIds: [for (final g in gs) g.id]));
      expect(res.sale.total, 9200);
      expect(gs.every((g) => g.consumed), isTrue);
    });
  });

  group('actors', () {
    test('system actor: replay rule codes pass without rights; any other rule code is refused', () async {
      final s = await _sale();
      await expectDenied(
          () => SaleService(f.db).voidSale(s.id,
              userId: cashier.id, reason: 'x', shiftId: f.shift.id, ctx: CommandContext.system('cleanup')),
          PermKeys.posVoid);
      await SaleService(f.db).voidSale(s.id,
          userId: cashier.id, reason: 'x', shiftId: f.shift.id, ctx: CommandContext.system(SystemRules.syncReplay));
      final guard = PermissionGuard.forDb(f.db);
      for (final rule in [...SystemRules.replay, ...SystemRules.regulatory]) {
        expect(await guard.allows(CommandContext.system(rule), PermKeys.posVoid), isTrue, reason: rule);
      }
    });

    test('a user context must name the user the rows are written with', () async {
      final s = await _sale();
      expect(
          () => SaleService(f.db).voidSale(s.id,
              userId: manager.id, reason: 'x', shiftId: f.shift.id, ctx: CommandContext(Actor.user(cashier.id))),
          throwsArgumentError);
    });

    test('a context without an actor cannot carry a real user id (the rows would name an unchecked user)', () async {
      final s = await _sale();
      final p = await f.product('Сахар', stock: 5);
      final before = await _counts();
      final unattributed = PermissionGuard.unattributedCalls;
      await expectLater(
          () => SaleService(f.db).voidSale(s.id,
              userId: cashier.id, reason: 'x', shiftId: f.shift.id, ctx: CommandContext.of(null)),
          throwsArgumentError);
      await expectLater(
          () => StockService(f.db)
              .writeOff(productId: p.id, qty: 1, reason: 'бой', userId: cashier.id, ctx: CommandContext.of(null)),
          throwsArgumentError);
      expect(await _counts(), before);
      expect(PermissionGuard.unattributedCalls, unattributed);
      expect((await (f.db.select(f.db.sales)..where((x) => x.id.equals(s.id))).getSingle()).status, isNot('voided'));
    });

    test('unattributed (userId == null): allowed and counted (OQ-P1)', () async {
      final p = await f.product('Чай', stock: 5);
      final before = PermissionGuard.unattributedCalls;
      await StockService(f.db).writeOff(productId: p.id, qty: 1, reason: 'бой');
      expect(PermissionGuard.unattributedCalls, before + 1);
    });

    test('stale session (OQ-P2): the signed-in role wins over a changed row, and is counted', () async {
      final s = await _sale();
      await (f.db.update(f.db.users)..where((u) => u.id.equals(manager.id)))
          .write(const UsersCompanion(role: Value('cashier')));
      await expectDenied(
          () => SaleService(f.db).voidSale(s.id, userId: manager.id, reason: 'x', shiftId: f.shift.id),
          PermKeys.posVoid);
      SessionSnapshots.signIn(manager.id, 'manager');
      await SaleService(f.db).voidSale(s.id, userId: manager.id, reason: 'x', shiftId: f.shift.id);
      // Counted per decision: the void checks its key first and its amount
      // limit after the shift and drawer checks (Э0, POS-48).
      expect(SessionSnapshots.mismatches, 2);
    });

    test('inactive user without a session is refused (user_inactive)', () async {
      final p = await f.product('Чай', stock: 5);
      await (f.db.update(f.db.users)..where((u) => u.id.equals(storekeeper.id)))
          .write(const UsersCompanion(isActive: Value(false)));
      await expectDenied(
          () => StockService(f.db).writeOff(productId: p.id, qty: 1, reason: 'бой', userId: storekeeper.id),
          PermKeys.stockWriteoff,
          codes: {ErrorCodes.userInactive});
    });
  });

  test('refusal messages name the permission the user knows (ПР‑211 labels)', () {
    expect(permissionDisplayName(PermKeys.posVoid), permLabel(Perm.voidSale));
    expect(permissionDisplayName(PermKeys.approvalsApprove), permLabel(Perm.applyDiscount));
    expect(permissionDisplayName(PermKeys.purchasingLedgerAdjust), permLabel(Perm.manageSettings));
  });
}
