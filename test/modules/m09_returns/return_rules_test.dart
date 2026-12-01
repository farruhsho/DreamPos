// Stage Э0, CANON §22 #2 (ROADMAP §7.1 row 2 (a)–(d), row 8) and CSI POS-48
// as regression tests (R2 §13 A.1): the refund method is capped by what it
// paid in the receipt, a refund to a gift card restores the card, a refund
// to debt never takes the debt below zero, and cash leaves only an open
// shift of this register and only what its drawer holds — for returns and
// for voids.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/aggregates.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/invariants.dart';
import 'package:dreampos/core/db/sync_tables.dart' show deviceCodeSettingKey;
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/domain/posting/posting_guard.dart';
import 'package:dreampos/modules/m03_access/domain/approval_service.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';
import 'package:dreampos/modules/m03_access/domain/permission_resolver.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:dreampos/modules/m09_returns/domain/sales_logic.dart';
import 'package:dreampos/modules/m11_marketing/domain/gift_card_service.dart';
import 'package:dreampos/modules/m12_credit/domain/customer_service.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/sync/sync_harness.dart';
import '../../helpers.dart';
import '../../support/builders.dart';
import '../../support/fake_sync_server.dart';

const ownerPin = '2580', cashierPin = '4826', managerPin = '7391';

late Fixture f;
late User cashier, manager;
var _codes = 0;

/// Every row of every table: a refused command leaves it unchanged.
Future<String> _dbHash(AppDatabase db) async {
  final b = StringBuffer();
  final tables = await db.customSelect("SELECT name, sql FROM sqlite_master WHERE type = 'table' ORDER BY name").get();
  for (final t in tables) {
    final name = t.read<String>('name');
    if (name.startsWith('sqlite_')) continue;
    b.writeln('## $name');
    // a WITHOUT ROWID table (v8_legacy_rows) is ordered by its key
    final order = (t.read<String?>('sql') ?? '').contains('WITHOUT ROWID') ? '1, 2' : 'rowid';
    for (final r in await db.customSelect('SELECT * FROM "$name" ORDER BY $order').get()) {
      b.writeln(r.data.toString());
    }
  }
  return b.toString();
}

Future<Sale> _sale(List<PaymentInput> pays, {int qty = 2, int price = 1000, String? customerId, String? shiftId}) async {
  final p = await f.product('Товар ${_codes++}', price: price, stock: 0);
  await StockService(f.db).receive(productId: p.id, qty: 50, unitCost: 600, userId: f.owner.id);
  return (await SaleService(f.db).checkout(CheckoutRequest(
    lines: [CheckoutLine(productId: p.id, qty: qty.toDouble(), unitPrice: price)],
    payments: pays,
    cashierId: f.owner.id,
    shiftId: shiftId ?? f.shift.id,
    customerId: customerId,
  )))
      .sale;
}

Future<SaleItem> _item(Sale s) => (f.db.select(f.db.saleItems)..where((i) => i.saleId.equals(s.id))).getSingle();

Future<Return> _ret(Sale s, double qty, String method,
    {String? userId, List<String> grants = const [], String? shiftId = '', String? registerId}) async {
  final u = userId ?? manager.id;
  return SaleService(f.db).returnItems(
      saleId: s.id,
      lines: [ReturnLineInput((await _item(s)).id, qty)],
      refundMethod: method,
      userId: u,
      shiftId: shiftId == '' ? f.shift.id : shiftId,
      ctx: CommandContext(Actor.user(u), approvalIds: grants, registerId: registerId));
}

Future<List<AuditEntry>> _audit(String code) =>
    (f.db.select(f.db.auditLog)..where((a) => a.action.equals(code))).get();

Future<GiftCard> _card(String id) => (f.db.select(f.db.giftCards)..where((g) => g.id.equals(id))).getSingle();

Future<GiftSaleResult> _sellCard(int amount, {DateTime? expiresAt}) => GiftCardService(f.db).sell(GiftCardSaleRequest(
    code: 'GIFT${(100000000 + _codes++).toString()}',
    amount: amount,
    payments: [GiftSalePaymentInput('cash', amount)],
    cashierId: f.owner.id,
    shiftId: f.shift.id,
    expiresAt: expiresAt));

/// [run] is refused with [code] and writes nothing.
Future<BusinessException> _refused(Future<Object?> Function() run, String code) async {
  final before = await _dbHash(f.db);
  try {
    await run();
  } on BusinessException catch (e) {
    expect(e.code, code, reason: e.message);
    expect(await _dbHash(f.db), before, reason: 'a refused command must not write');
    return e;
  }
  fail('expected a refusal with $code');
}

Future<void> _clean([AppDatabase? db]) async {
  final d = db ?? f.db;
  expect(await SyncAggregates.verifyAll(d), isEmpty);
  final report = await Invariants.verifyAll(d);
  expect(report.violations, isEmpty, reason: report.violations.join('\n'));
}

/// The entitlement mask without `shift.expected_cash.view` (a role that may
/// return but not see the drawer, CSI POS-45).
final class _NoDrawerView implements EntitlementsPort {
  const _NoDrawerView();
  @override
  bool allows(String key) => key != PermKeys.shiftExpectedCashView;
}

void main() {
  setUp(() async {
    f = await Fixture.create();
    final auth = AuthService(f.db);
    cashier = await auth.createUser(name: 'Кассир', role: Role.cashier, pin: cashierPin);
    manager = await auth.createUser(name: 'Менеджер', role: Role.manager, pin: managerPin);
  });
  tearDown(() => f.db.close());

  group('(a) refund method ≤ what it paid (§22 #2(a))', () {
    test('cash+card sale: cash refunds its part, the cap is cumulative; more needs the override, audited', () async {
      final s = await _sale([PaymentInput('cash', 1000), PaymentInput('card', 2000)], qty: 3);
      await _ret(s, 1, 'cash'); // 1000 ≤ cash 1000
      expect(await _audit(AuditCodes.saleReturnMethodOverride), isEmpty);
      // The second unit by cash: cash already refunded 1000 → the manager
      // passes by key, and the override is audited.
      await _ret(s, 1, 'cash');
      final a = await _audit(AuditCodes.saleReturnMethodOverride);
      expect(a, hasLength(1));
      expect(a.single.details, contains('method=cash paid=1000 refunded=1000 total=1000'));
      // Card: 1000 of its 2000 is still refundable without an override.
      await _ret(s, 1, 'card');
      expect(await _audit(AuditCodes.saleReturnMethodOverride), hasLength(1));
      await _clean();
    });

    test('card over its part: the cashier gets ONE approval exception with both bases, then posts with grants',
        () async {
      final s = await _sale([PaymentInput('card', 1000), PaymentInput('cash', 2000)], qty: 3);
      final guard = PermissionGuard.forDb(f.db);
      try {
        await _ret(s, 2, 'card', userId: cashier.id); // 2000 > card 1000
        fail('approval expected');
      } on ApprovalRequiredException catch (e) {
        expect(e.code, ErrorCodes.approvalRequired);
        expect([for (final b in e.bases) b.key], [PermKeys.posReturnReceipt, PermKeys.posReturnMethodOverride]);
        expect(e.bases.first.values, {'max_amount': 2000});
        expect(e.bases.every((b) => b.docType == DocTypes.returns && b.docId == s.id), isTrue);
        expect(e.reasons.last, contains('1')); // «… не больше 1 000 …»
      }
      final grants = await guard.approvals.verifyOnSite(pin: ownerPin, actorId: cashier.id, bases: [
        ApprovalBasis(PermKeys.posReturnReceipt, docType: DocTypes.returns, docId: s.id, values: {'max_amount': 2000}),
        ApprovalBasis(PermKeys.posReturnMethodOverride, docType: DocTypes.returns, docId: s.id),
      ]);
      await _ret(s, 2, 'card', userId: cashier.id, grants: [for (final g in grants) g.id]);
      expect(grants.every((g) => g.consumed), isTrue);
      final a = await _audit(AuditCodes.saleReturnMethodOverride);
      expect(a.single.details, contains('method=card paid=1000 refunded=0 total=2000'));
      expect(a.single.userId, cashier.id);
      await _clean();
    });

    test('within its part the cashier needs only the receipt approval (one basis)', () async {
      final s = await _sale([PaymentInput('card', 1000), PaymentInput('cash', 2000)], qty: 3);
      try {
        await _ret(s, 1, 'card', userId: cashier.id);
        fail('approval expected');
      } on ApprovalRequiredException catch (e) {
        expect([for (final b in e.bases) b.key], [PermKeys.posReturnReceipt]);
      }
    });

    test('refundableBy / refundOptions (pure helpers of the wizard)', () async {
      final s = await _sale([PaymentInput('cash', 1000), PaymentInput('card', 2000)], qty: 3);
      await _ret(s, 1, 'cash');
      final pays = await (f.db.select(f.db.salePayments)..where((p) => p.saleId.equals(s.id))).get();
      final rets = await (f.db.select(f.db.returns)..where((r) => r.saleId.equals(s.id))).get();
      expect(refundableBy(pays, rets, 'cash'), 0);
      expect(refundableBy(pays, rets, 'card'), 2000);
      expect(refundableBy(pays, rets, 'transfer'), 0);
      final opts = refundOptions(pays, rets, hasCustomer: false, total: 1000);
      expect(opts.first.method, 'card');
      expect(opts.first.needsApproval, isFalse);
      expect([for (final o in opts) if (o.needsApproval) o.method], ['cash', 'transfer']);
      expect(defaultRefundMethod(pays, hasCustomer: false, returns: rets, total: 1000), 'card');
    });
  });

  group('(b) refund to the gift card (§22 #2(b), row 8)', () {
    test('restores the balance and used → active, audit gift_card.adjust, caches and invariants clean', () async {
      final g = await _sellCard(2000);
      final s = await _sale([PaymentInput('gift_card', 2000, reference: g.giftCard.code)]);
      expect((await _card(g.giftCard.id)).status, 'used');
      final r = await _ret(s, 1, 'gift_card');
      final card = await _card(g.giftCard.id);
      expect(card.balance, 1000);
      expect(card.status, 'active');
      final a = await _audit(AuditCodes.giftCardAdjust);
      expect(a.single.entityId, g.giftCard.id);
      expect(a.single.details, 'return #${r.number} +1000');
      expect(await _audit(AuditCodes.saleReturnMethodOverride), isEmpty);
      await _clean();
      // The second unit: 1000 more is still within what the card paid.
      await _ret(s, 1, 'gift_card');
      expect((await _card(g.giftCard.id)).balance, 2000);
      await _clean();
      // The card pays another sale, which is voided: the derivation stays exact.
      final s2 = await _sale([PaymentInput('gift_card', 1500, reference: g.giftCard.code)], qty: 1, price: 1500);
      await SaleService(f.db).voidSale(s2.id, userId: manager.id, reason: 'ошибка', shiftId: f.shift.id);
      expect((await _card(g.giftCard.id)).balance, 2000);
      await _clean();
    });

    test('more than the card paid is refused (no override: the card would exceed its nominal)', () async {
      final g = await _sellCard(5000);
      final s = await _sale([PaymentInput('gift_card', 1000, reference: g.giftCard.code), PaymentInput('cash', 1000)]);
      await _refused(() => _ret(s, 2, 'gift_card'), ErrorCodes.refundOverMethod);
    });

    test('blocked, expired or voided card, no card, two cards: gift_card_refund_blocked', () async {
      final g = await _sellCard(3000, expiresAt: DateTime.now().add(const Duration(days: 30)));
      final s = await _sale([PaymentInput('gift_card', 2000, reference: g.giftCard.code)]);
      await (f.db.update(f.db.giftCards)..where((t) => t.id.equals(g.giftCard.id)))
          .write(const GiftCardsCompanion(status: Value('blocked')));
      await _refused(() => _ret(s, 1, 'gift_card'), ErrorCodes.giftCardRefundBlocked);
      await (f.db.update(f.db.giftCards)..where((t) => t.id.equals(g.giftCard.id))).write(GiftCardsCompanion(
          status: const Value('active'), expiresAt: Value(DateTime.now().subtract(const Duration(days: 1)))));
      await _refused(() => _ret(s, 1, 'gift_card'), ErrorCodes.giftCardRefundBlocked);

      final cashSale = await _sale([PaymentInput('cash', 2000)]);
      await _refused(() => _ret(cashSale, 1, 'gift_card'), ErrorCodes.giftCardRefundBlocked);

      final g1 = await _sellCard(1000), g2 = await _sellCard(1000);
      final two = await _sale([
        PaymentInput('gift_card', 1000, reference: g1.giftCard.code),
        PaymentInput('gift_card', 1000, reference: g2.giftCard.code),
      ]);
      await _refused(() => _ret(two, 1, 'gift_card'), ErrorCodes.giftCardRefundBlocked);

      // The card's own sale voided (possibly on another register): blocked.
      final g3 = await _sellCard(2000);
      final s3 = await _sale([PaymentInput('gift_card', 1000, reference: g3.giftCard.code)], qty: 1);
      await f.db.customStatement(
          "UPDATE gift_card_sales SET status = 'voided' WHERE gift_card_id = ?", [g3.giftCard.id]);
      await (f.db.update(f.db.giftCards)..where((t) => t.id.equals(g3.giftCard.id)))
          .write(const GiftCardsCompanion(status: Value('active')));
      await _refused(() => _ret(s3, 1, 'gift_card'), ErrorCodes.giftCardRefundBlocked);
    });

    test('sync replay: the second register derives the same card balance; caches clean on both', () async {
      final server = FakeSyncServer()..addUser(testEmail, testPassword);
      final ds = await cluster(2, server: server);
      addTearDown(() async {
        for (final d in ds) {
          await d.close();
        }
      });
      final a = ds[0], b = ds[1];
      final card = await a.gifts.sell(GiftCardSaleRequest(
          code: 'GIFTSYNC0001',
          amount: 3000,
          payments: const [GiftSalePaymentInput('cash', 3000)],
          cashierId: a.userId,
          shiftId: a.shift!.id));
      final p = await a.product('Синк', price: 1000);
      final sale = await a.sell(p.id, 3, pays: [PaymentInput('gift_card', 3000, reference: 'GIFTSYNC0001')]);
      await syncAll(ds);
      expect((await b.giftById(card.giftCard.id)).balance, 0);
      final item = await (a.db.select(a.db.saleItems)..where((i) => i.saleId.equals(sale.sale.id))).getSingle();
      await a.sales.returnItems(
          saleId: sale.sale.id,
          lines: [ReturnLineInput(item.id, 2)],
          refundMethod: 'gift_card',
          userId: a.userId,
          shiftId: a.shift!.id);
      expect((await a.giftById(card.giftCard.id)).balance, 2000);
      await syncAll(ds);
      final onB = await b.giftById(card.giftCard.id);
      expect(onB.balance, 2000);
      expect(onB.status, 'active');
      for (final d in ds) {
        expect(await SyncAggregates.verifyAll(d.db), isEmpty, reason: d.name);
        expect((await Invariants.verifyAll(d.db, only: {'I-9'})).violations, isEmpty, reason: d.name);
      }
    });
  });

  group('(c) refund to debt never below zero (§22 #2(c))', () {
    test('over the open debt: return_credit_over, nothing written; within it: posts', () async {
      final c = await f.customer('Должник', debtLimit: 100000);
      final s = await _sale([PaymentInput('debt', 2000)], qty: 4, price: 500, customerId: c.id);
      await CustomerService(f.db).payDebt(customerId: c.id, amount: 1500, method: 'cash', userId: f.owner.id, shiftId: f.shift.id);
      expect((await f.reloadC(c)).debtBalance, 500);
      final e = await _refused(() => _ret(s, 2, 'debt'), ErrorCodes.returnCreditOver);
      expect(e.message, contains('500'));
      await _ret(s, 1, 'debt');
      expect((await f.reloadC(c)).debtBalance, 0);
      await _clean();
    });
  });

  group('(d) cash refund: open shift of this register, within the drawer (§22 #2(d))', () {
    test('no shift / closed shift / another register / over the drawer: refused, nothing written', () async {
      final s = await _sale([PaymentInput('cash', 2000)]);
      await _refused(() => _ret(s, 1, 'cash', shiftId: null), ErrorCodes.shiftRequired);

      // another register: by register id, and by device code (synced shift)
      final other = newId();
      await insertShift(f.db, id: other, number: 99, openedBy: f.owner.id, openedAt: DateTime.now(), registerId: 'r2');
      await _refused(() => _ret(s, 1, 'cash', shiftId: other, registerId: 'r1'), ErrorCodes.cashOpOtherShift);
      await f.db.setSetting(deviceCodeSettingKey, 'A');
      await f.db.customStatement("UPDATE shifts SET device_code = 'A' WHERE id = ?", [f.shift.id]);
      await f.db.customStatement("UPDATE shifts SET device_code = 'B' WHERE id = ?", [other]);
      await _refused(() => _ret(s, 1, 'cash', shiftId: other), ErrorCodes.cashOpOtherShift);

      // over the drawer: 10 000 opening + 2 000 sale − 11 500 paid out = 500
      await ShiftService(f.db)
          .cashMovement(shiftId: f.shift.id, kind: 'pay_out', amount: 11500, userId: f.owner.id, reason: 'инкассация');
      final e = await _refused(() => _ret(s, 1, 'cash'), ErrorCodes.cashInsufficient);
      expect(e.message, contains('500')); // the manager may see the expected cash

      // closed shift
      await ShiftService(f.db).close(shiftId: f.shift.id, userId: f.owner.id, countedCash: 500);
      await _refused(() => _ret(s, 1, 'cash'), ErrorCodes.shiftRequired);
      // a card return into the closed shift is refused too
      await _refused(() => _ret(s, 1, 'card'), ErrorCodes.shiftRequired);
    });

    test('without shift.expected_cash.view the refusal shows no amounts', () async {
      PermissionGuard.install(
          f.db, PermissionGuard(f.db, resolver: TablePermissionResolver(f.db, entitlements: const _NoDrawerView())));
      final s = await _sale([PaymentInput('cash', 2000)]);
      await ShiftService(f.db)
          .cashMovement(shiftId: f.shift.id, kind: 'pay_out', amount: 11500, userId: f.owner.id, reason: 'инкассация');
      final e = await _refused(() => _ret(s, 1, 'cash'), ErrorCodes.cashInsufficient);
      expect(e.message, isNot(contains('500')));
    });

    test('a card return keeps today\'s rules (no drawer check)', () async {
      final s = await _sale([PaymentInput('card', 2000)]);
      await ShiftService(f.db)
          .cashMovement(shiftId: f.shift.id, kind: 'pay_out', amount: 10000, userId: f.owner.id, reason: 'инкассация');
      await _ret(s, 2, 'card');
      await _clean();
    });
  });

  group('void (POS-48, OQ-E0-04)', () {
    test('the cash part over the drawer is refused; within it the void posts', () async {
      final s = await _sale([PaymentInput('cash', 2000)]);
      await ShiftService(f.db)
          .cashMovement(shiftId: f.shift.id, kind: 'pay_out', amount: 10500, userId: f.owner.id, reason: 'инкассация');
      await _refused(() => SaleService(f.db).voidSale(s.id, userId: manager.id, reason: 'ошибка', shiftId: f.shift.id),
          ErrorCodes.cashInsufficient);
      await ShiftService(f.db).cashMovement(shiftId: f.shift.id, kind: 'pay_in', amount: 500, userId: f.owner.id);
      await SaleService(f.db).voidSale(s.id, userId: manager.id, reason: 'ошибка', shiftId: f.shift.id);
      expect((await (f.db.select(f.db.sales)..where((t) => t.id.equals(s.id))).getSingle()).status, 'voided');
      await _clean();
    });

    test('a closed shift or another register is refused', () async {
      final s = await _sale([PaymentInput('card', 2000)]);
      await ShiftService(f.db).close(shiftId: f.shift.id, userId: f.owner.id, countedCash: 10000);
      await _refused(() => SaleService(f.db).voidSale(s.id, userId: manager.id, reason: 'ошибка', shiftId: f.shift.id),
          ErrorCodes.voidShiftClosed);

      await ensureRegister(f.db, 'r2');
      final shift2 = await ShiftService(f.db).open(userId: f.owner.id, openingCash: 0, registerId: 'r2');
      final s2 = await _sale([PaymentInput('card', 2000)], shiftId: shift2.id);
      await _refused(
          () => SaleService(f.db).voidSale(s2.id,
              userId: manager.id,
              reason: 'ошибка',
              shiftId: shift2.id,
              ctx: CommandContext(Actor.user(manager.id), registerId: 'r1')),
          ErrorCodes.cashOpOtherShift);
    });

    test('a cashier gets one approval exception (pos.void, max_amount = total) after the shift checks', () async {
      final s = await _sale([PaymentInput('cash', 2000)]);
      try {
        await SaleService(f.db).voidSale(s.id, userId: cashier.id, reason: 'ошибка', shiftId: f.shift.id);
        fail('approval expected');
      } on ApprovalRequiredException catch (e) {
        expect(e.bases.single.key, PermKeys.posVoid);
        expect(e.bases.single.values, {'max_amount': 2000});
        expect(e.bases.single.docType, DocTypes.sales);
      }
      final g = await PermissionGuard.forDb(f.db).approvals.verifyOnSite(pin: ownerPin, actorId: cashier.id, bases: [
        ApprovalBasis(PermKeys.posVoid, docType: DocTypes.sales, docId: s.id, values: const {'max_amount': 2000}),
      ]);
      await SaleService(f.db).voidSale(s.id,
          userId: cashier.id,
          reason: 'ошибка',
          shiftId: f.shift.id,
          ctx: CommandContext(Actor.user(cashier.id), approvalIds: [g.single.id]));
      expect(g.single.consumed, isTrue);
    });
  });
}
