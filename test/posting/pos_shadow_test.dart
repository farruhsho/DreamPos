// Э4 shadow comparison of the "pos" documents (DEVELOPMENT_ROADMAP §7 «Э4»
// «Готово, когда»; plan_engine §13.2–13.4): sale checkout (mixed payment,
// debt, gift card tender, discounts, approvals, rounding, promo code),
// return (refund methods and their checks), void, debt payment, gift card
// sale and its void. Each step runs through the frozen pre-engine services
// (test/posting/legacy/) on one database and through today's services — the
// posting engine — on an identically seeded other one; after every step the
// outcomes and the canonical dumps must be equal (no allowed differences).
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m11_marketing/domain/gift_card_service.dart';
import 'package:dreampos/modules/m12_credit/domain/customer_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';
import '../support/shadow_harness.dart';
import 'legacy/legacy_customer_service.dart';
import 'legacy/legacy_gift_card_service.dart';
import 'legacy/legacy_sale_service.dart';
import 'pos_shadow_fixtures.dart';

/// A step and whether it must succeed (keeps the scenario honest: a step
/// meant to post must post, a refusal must refuse — on the legacy side).
typedef _Case = (ShadowStep, bool ok);

_Case _checkout(String name, CheckoutRequest r, {bool ok = true}) => (
      ShadowStep(name,
          legacy: (db) => LegacySaleService(db).checkout(r),
          engine: (db) => SaleService(db).checkout(r),
          describe: describeCheckout),
      ok
    );

/// A return of sale [saleNumber]: lines (product, index among its items, qty).
_Case _return(String name, int saleNumber, List<(String, int, double)> lines, String method,
    {String userId = ownerId, String? shift = shiftOpen, bool restock = true, String? reason, DateTime? at, bool ok = true}) {
  Future<Return> run(AppDatabase db, bool legacy) async {
    final input = [
      for (final (product, index, qty) in lines) ReturnLineInput((await itemsOf(db, saleNumber, product))[index].id, qty),
    ];
    final s = await saleNo(db, saleNumber);
    final args = (
      saleId: s.id,
      lines: input,
      refundMethod: method,
      userId: userId,
      shiftId: shift,
      reason: reason,
      restock: restock,
      now: at ?? now.add(const Duration(days: 1)),
    );
    return legacy
        ? LegacySaleService(db).returnItems(
            saleId: args.saleId,
            lines: args.lines,
            refundMethod: args.refundMethod,
            userId: args.userId,
            shiftId: args.shiftId,
            reason: args.reason,
            restock: args.restock,
            now: args.now)
        : SaleService(db).returnItems(
            saleId: args.saleId,
            lines: args.lines,
            refundMethod: args.refundMethod,
            userId: args.userId,
            shiftId: args.shiftId,
            reason: args.reason,
            restock: args.restock,
            now: args.now);
  }

  return (
    ShadowStep(name, legacy: (db) => run(db, true), engine: (db) => run(db, false), describe: describeReturn),
    ok
  );
}

_Case _void(String name, int? saleNumber,
    {String userId = ownerId, String reason = 'mistake', String? shift = shiftOpen, bool ok = true}) {
  Future<Object?> run(AppDatabase db, bool legacy) async {
    final id = saleNumber == null ? '00000000-0000-4000-8000-0000000fffff' : (await saleNo(db, saleNumber)).id;
    legacy
        ? await LegacySaleService(db).voidSale(id, userId: userId, reason: reason, shiftId: shift)
        : await SaleService(db).voidSale(id, userId: userId, reason: reason, shiftId: shift);
    return null;
  }

  return (ShadowStep(name, legacy: (db) => run(db, true), engine: (db) => run(db, false)), ok);
}

_Case _payDebt(String name, String customer, int amount, String method,
    {String? shift = shiftOpen, String userId = cashierId, bool ok = true}) {
  Future<Object?> run(AppDatabase db, bool legacy) async {
    legacy
        ? await LegacyCustomerService(db)
            .payDebt(customerId: customer, amount: amount, method: method, userId: userId, shiftId: shift, note: 'n')
        : await CustomerService(db)
            .payDebt(customerId: customer, amount: amount, method: method, userId: userId, shiftId: shift, note: 'n');
    return null;
  }

  return (ShadowStep(name, legacy: (db) => run(db, true), engine: (db) => run(db, false)), ok);
}

_Case _giftSell(String name, GiftCardSaleRequest r, {bool ok = true}) => (
      ShadowStep(name,
          legacy: (db) => LegacyGiftCardService(db).sell(r),
          engine: (db) => GiftCardService(db).sell(r),
          describe: describeGiftSale),
      ok
    );

_Case _giftVoid(String name, int giftNumber,
    {String userId = ownerId, String reason = ' wrong card ', String? shift = shiftOpen, bool ok = true}) {
  Future<Object?> run(AppDatabase db, bool legacy) async {
    final id = (await giftSaleNo(db, giftNumber)).id;
    legacy
        ? await LegacyGiftCardService(db).voidSale(id, reason: reason, userId: userId, shiftId: shift, now: now)
        : await GiftCardService(db).voidSale(id, reason: reason, userId: userId, shiftId: shift, now: now);
    return null;
  }

  return (ShadowStep(name, legacy: (db) => run(db, true), engine: (db) => run(db, false)), ok);
}

PaymentInput _cash(int a) => PaymentInput('cash', a);

/// The scenario: sales #1…#11, then returns, voids, debt payments, gift card
/// sales and voids on the states the sales left.
List<_Case> _scenario() => [
      // ---- sale (§12.1)
      _checkout('S1 cash, change, promo line, one product on two lines',
          sale([line(milk, 2, 1000), line(bread, 1, 400), line(milk, 1, 1000)], [_cash(5000)])), // #1
      _checkout('S2 card + cash, customer earns bonus, warranty line',
          sale([line(phone, 1, 50000)], [PaymentInput('card', 40000), _cash(10000)], customer: ali)), // #2
      _checkout('S3 bonus over max redeem (refused)',
          sale([line(milk, 3, 1000)], [PaymentInput('bonus', 2000), _cash(1000)], customer: ali),
          ok: false),
      _checkout('S4 bonus + cash', sale([line(milk, 3, 1000)], [PaymentInput('bonus', 1000), _cash(2000)], customer: ali)), // #3
      _checkout(
          'S5 debt with due date, fractional and untracked lines',
          sale([line(sugar, 1.25, 800), line(service, 1, 2000)], [PaymentInput('debt', 3000)],
              customer: ali, due: DateTime(2026, 7, 1))), // #4
      _checkout('S6 debt over the credit limit (refused)',
          sale([line(minusOk, 3, 3000)], [PaymentInput('debt', 9000)], customer: debtor),
          ok: false),
      _checkout('S7 debt without a limit, negative stock allowed',
          sale([line(minusOk, 1, 3000)], [PaymentInput('debt', 1000), _cash(2000)], customer: noCredit)), // #5
      _checkout(
          'S8 gift card tender + cash',
          sale([line(milk, 1, 1000), line(service, 1, 2000)],
              [PaymentInput('gift_card', 2500, reference: 'gift-0001'), _cash(500)])), // #6
      _checkout('S9 blocked gift card (refused)',
          sale([line(service, 1, 2000)], [PaymentInput('gift_card', 2000, reference: 'BLOCK0001')]),
          ok: false),
      _checkout('S10 expired gift card (refused)',
          sale([line(service, 1, 2000)], [PaymentInput('gift_card', 2000, reference: 'EXPIRE001')]),
          ok: false),
      _checkout('S11 gift card balance short (refused)',
          sale([line(service, 2, 2000)], [PaymentInput('gift_card', 4000, reference: 'GIFT0001')]),
          ok: false),
      _checkout('S12 manual discount within the cashier limit', sale([line(milk, 1, 1000)], [_cash(1000)], orderPct: 3)), // #7
      // S13 (approved by a manager's id), S14, S15 moved to [_changedSinceE0]
      // (§22 #1: the approver's PIN in the same command); this sale keeps #8.
      // The cart's approver id (= the actor) moved to S13b in
      // [_auditDroppedSinceE0] (§22 #14 review fix: no `discount.override`
      // without a consumed grant); the same sale without it keeps #8.
      _checkout('S13a manual discount within the manager limit',
          sale([line(milk, 1, 1000)], [_cash(1000)], orderPct: 20, cashier: managerId)), // #8
      _checkout('S16 cash rounding', sale([line(sugar, 0.33, 800)], [_cash(300)], rounding: true)), // #9
      _checkout('S17 promo code', sale([line(bread, 2, 400)], [_cash(800)], promoCode: 'SALE5', note: 'promo')), // #10
      _checkout('S18 unknown promo code (refused)', sale([line(bread, 1, 400)], [_cash(400)], promoCode: 'NOPE'),
          ok: false),
      _checkout('S19 not enough stock (refused)', sale([line(phone, 5, 50000)], [_cash(250000)]), ok: false),
      _checkout('S20 no shift (refused)', sale([line(milk, 1, 1000)], [_cash(1000)], shift: null), ok: false),
      _checkout('S21 closed shift (refused)', sale([line(milk, 1, 1000)], [_cash(1000)], shift: shiftClosed),
          ok: false),
      _checkout('S22 deleted product (refused)', sale([line(deleted, 1, 100)], [_cash(100)]), ok: false),
      _checkout('S23 non-cash over the total (refused)', sale([line(milk, 1, 1000)], [PaymentInput('card', 2000)]),
          ok: false),
      _checkout('S24 payment short (refused)', sale([line(milk, 1, 1000)], [_cash(10)]), ok: false),
      _checkout('S25 bonus without a customer (refused)', sale([line(milk, 1, 1000)], [PaymentInput('bonus', 1000)]),
          ok: false),
      _checkout('S26 price edited by a cashier',
          sale([line(bread, 1, 300, basePrice: 400, editedBy: cashierId)], [_cash(300)]),
          ok: false),
      _checkout('S27 price edited by the owner',
          sale([line(bread, 1, 300, basePrice: 400, editedBy: ownerId)], [_cash(300)])), // #11
      _checkout('S28 storekeeper cannot sell (refused)', sale([line(milk, 1, 1000)], [_cash(1000)], cashier: storekeeperId),
          ok: false),
      _checkout('S29 customer discount, bonus earned', sale([line(milk, 1, 1000)], [_cash(1000)], customer: vip)), // #12

      // ---- return (§12.2); R5, R9, R12, R13 moved to [_changedSinceE0]
      _return('R1 partial cash return with restock', 1, [(milk, 0, 1)], 'cash', reason: 'defect'),
      _return('R2 one line in two halves (same item twice)', 1, [(milk, 1, 0.5), (milk, 1, 0.5)], 'cash'),
      _return('R3 the rest of the sale (fully returned, remainder)', 1, [(milk, 0, 1), (bread, 0, 1)], 'cash'),
      _return('R4 fully returned sale again (refused)', 1, [(milk, 0, 1)], 'cash', ok: false),
      _return('R6 refund to bonus, partial claw-back', 3, [(milk, 0, 1)], 'bonus'),
      _return('R7 refund to debt without restock', 4, [(sugar, 0, 0.5)], 'debt', restock: false),
      _return('R8 more than sold (refused)', 3, [(milk, 0, 5)], 'cash', ok: false),
      _return('R10 debt refund, sale without a customer (refused)', 7, [(milk, 0, 1)], 'debt', ok: false),
      _return('R11 return period over (refused)', 7, [(milk, 0, 1)], 'cash',
          at: now.add(const Duration(days: 30)), ok: false),

      // ---- void (§12.3); V7 moved to [_changedSinceE0]
      _void('V1 void a cash sale', 8),
      _void('V2 void a gift card sale: card restored', 6),
      _void('V3 void a debt sale: debt and visit back', 5),
      _void('V4 void a returned sale (refused)', 1, ok: false),
      _void('V5 void from another shift (refused)', 9, shift: shiftOther, ok: false),
      _void('V6 void the same sale again (refused)', 8, ok: false),
      _void('V8 void with an empty reason (refused)', 11, reason: '  ', ok: false),
      _void('V9 void a sale with earned bonus', 12),
      _void('V10 unknown sale (refused)', null, ok: false),

      // ---- debt payment (§12.4)
      _payDebt('D1 cash in the shift', debtor, 1000, 'cash'),
      _payDebt('D2 card without a shift', ali, 2000, 'card', shift: null),
      _payDebt('D3 more than the debt (refused)', debtor, 999999, 'cash', ok: false),
      _payDebt('D4 no debt (refused)', noCredit, 100, 'cash', ok: false),
      _payDebt('D5 cash without a shift (refused)', debtor, 100, 'cash', shift: null, ok: false),
      _payDebt('D6 zero (refused)', debtor, 0, 'cash', ok: false),
      _payDebt('D7 storekeeper (refused)', debtor, 100, 'card', userId: storekeeperId, ok: false),

      // ---- gift card sale (§12.6)
      _giftSell('G1 cash with change', giftSale('NEWCARD01', 5000, [const GiftSalePaymentInput('cash', 5000)], tendered: 6000)), // gift #1
      _giftSell(
          'G2 card + cash, customer, expiry',
          giftSale('new-card-02', 5000,
              [const GiftSalePaymentInput('card', 2000, reference: ' slip '), const GiftSalePaymentInput('cash', 3000)],
              customer: ali, expires: DateTime(2027, 1, 1))), // gift #2
      _giftSell('G3 code taken (refused)', giftSale('NEWCARD01', 1000, [const GiftSalePaymentInput('cash', 1000)]),
          ok: false),
      _giftSell('G4 closed shift (refused)',
          giftSale('NEWCARD04', 1000, [const GiftSalePaymentInput('cash', 1000)], shift: shiftClosed),
          ok: false),
      _giftSell('G5 payments differ from the nominal (refused)',
          giftSale('NEWCARD05', 1000, [const GiftSalePaymentInput('cash', 900)]),
          ok: false),
      _giftSell('G6 bonus is not money (refused)', giftSale('NEWCARD06', 1000, [const GiftSalePaymentInput('bonus', 1000)]),
          ok: false),
      _giftSell('G7 unknown customer (refused)',
          giftSale('NEWCARD07', 1000, [const GiftSalePaymentInput('cash', 1000)], customer: milk),
          ok: false),
      _giftSell('G8 no shift (refused)', giftSale('NEWCARD08', 1000, [const GiftSalePaymentInput('cash', 1000)], shift: null),
          ok: false),
      _giftSell('G9 storekeeper (refused)',
          giftSale('NEWCARD09', 1000, [const GiftSalePaymentInput('cash', 1000)], cashier: storekeeperId),
          ok: false),
      _checkout('S30 pay with the new card',
          sale([line(service, 1, 2000)], [PaymentInput('gift_card', 1000, reference: 'NEWCARD02'), _cash(1000)])), // #13

      // ---- gift card sale void (§12.7)
      _giftVoid('GV1 used card (refused)', 2, ok: false),
      _giftVoid('GV2 void', 1),
      _giftVoid('GV3 void again (refused)', 1, ok: false),
      _giftVoid('GV4 closed shift (refused)', 2, shift: shiftClosed, ok: false),
      _giftVoid('GV5 empty reason (refused)', 2, reason: ' ', ok: false),
      _checkout('S31 the voided card is blocked (refused)',
          sale([line(service, 1, 2000)], [PaymentInput('gift_card', 1000, reference: 'NEWCARD01'), _cash(1000)]),
          ok: false),
      _void('V11 void the sale paid with the new card', 13),
    ];

/// Steps whose engine outcome differs from the frozen legacy services since
/// stage Э0 (CANON §22 #2, CSI POS-48), so they cannot be compared with it:
/// they run on the engine only, after the compared scenario (their sales
/// are untouched by it), with the outcome Э0 prescribes — a refusal [code],
/// or success with the audit row [audit].
final _changedSinceE0 = <(_Case, {String? code, String? audit})>[
  // §22 #1 (ROADMAP §7.1 row 1, OQ-E0-01): the cart's approver id is display
  // data; over the cashier's limit the command needs a `pos.discount.manual`
  // grant (PIN in this command), else `approval_required` with the basis.
  (_checkout('S13 manual discount with an approver id only (refused)',
          sale([line(milk, 1, 1000)], [_cash(1000)], orderPct: 20, approvedBy: managerId),
          ok: false),
      code: ErrorCodes.approvalRequired, audit: null),
  (_checkout('S14 manual discount over the limit, no approver (refused)',
          sale([line(milk, 1, 1000)], [_cash(1000)], orderPct: 20),
          ok: false),
      code: ErrorCodes.approvalRequired, audit: null),
  (_checkout('S15 discount over the approver limit (refused)',
          sale([line(milk, 1, 1000)], [_cash(1000)], orderPct: 40, approvedBy: managerId),
          ok: false),
      code: ErrorCodes.approvalRequired, audit: null),
  // §22 #2(a): the card paid 40 000 of 50 000 → the owner passes the
  // override by key, and it is audited.
  (_return('R5 refund to card over its part (override, audited)', 2, [(phone, 0, 1)], 'card'),
      code: null, audit: AuditCodes.saleReturnMethodOverride),
  // §22 #2(d): the refusal now carries its registry code.
  (_return('R9 cash refund without a shift (refused)', 7, [(milk, 0, 1)], 'cash', shift: null, ok: false),
      code: ErrorCodes.shiftRequired, audit: null),
  // §22 #2(a): a method that did not pay → override, audited.
  (_return('R12 refund by another method (override, audited)', 7, [(milk, 0, 1)], 'transfer'),
      code: null, audit: AuditCodes.saleReturnMethodOverride),
  // One approval exception listing every basis (POS-13).
  (_return('R13 cashier returns (refused)', 10, [(bread, 0, 1)], 'cash', userId: cashierId, ok: false),
      code: ErrorCodes.approvalRequired, audit: null),
  (_void('V7 cashier voids (refused)', 11, userId: cashierId, ok: false),
      code: ErrorCodes.approvalRequired, audit: null),
];

/// Successful steps that no longer write an audit row since the Э0 review
/// (ROADMAP §7.1 row 14: the approver in the audit is the one who approved
/// this document): `discount.override` only with a consumed
/// `pos.discount.manual` grant, never from the cart's display-only
/// `discountApprovedBy` (legacy wrote it with that id).
final _auditDroppedSinceE0 = <(_Case, String)>[
  (_checkout('S13b manual discount within the manager limit, approver id = actor (no override row)',
          sale([line(milk, 1, 1000)], [_cash(1000)], orderPct: 20, approvedBy: managerId, cashier: managerId)),
      'discount.override'),
  (_checkout('S12b discount within the cashier limit with a manager id on the cart (no override row)',
          sale([line(milk, 1, 1000)], [_cash(1000)], orderPct: 3, approvedBy: managerId)),
      'discount.override'),
];

/// The compared scenario on the engine only, then [_changedSinceE0].
Future<void> _expectChangedSinceE0() async {
  final db = memoryDb();
  addTearDown(db.close);
  await seedPos(db);
  for (final c in _scenario()) {
    try {
      await c.$1.engine(db);
    } catch (_) {
      // the compared test checks these outcomes (V10 fails with a StateError)
    }
  }
  for (final (c, :code, :audit) in _changedSinceE0) {
    final before = await (db.select(db.auditLog)).get();
    try {
      await c.$1.engine(db);
      expect(code, isNull, reason: '${c.$1.name}: expected a refusal $code');
      final added = (await (db.select(db.auditLog)).get()).skip(before.length).map((a) => a.action);
      expect(added, contains(audit), reason: c.$1.name);
    } on BusinessException catch (e) {
      expect(e.code, code, reason: '${c.$1.name}: ${e.message}');
      expect(c.$2, isFalse, reason: c.$1.name);
      expect((await (db.select(db.auditLog)).get()).length, before.length, reason: c.$1.name);
    }
  }
  for (final (c, action) in _auditDroppedSinceE0) {
    final before = await (db.select(db.auditLog)).get();
    await c.$1.engine(db);
    final added = (await (db.select(db.auditLog)).get()).skip(before.length).map((a) => a.action);
    expect(added, isNot(contains(action)), reason: c.$1.name);
    expect(added, contains('sale.discount'), reason: c.$1.name);
  }
}

Future<void> _expectClean(List<_Case> cases, {String? deviceCode}) async {
  final report = await runShadow(
    seed: (db) => seedPos(db, deviceCode: deviceCode),
    steps: [for (final c in cases) c.$1],
    exactTimestamps: exactTimestamps,
  );
  expect(report.isClean, isTrue, reason: report.toString());
  final wrong = [
    for (var i = 0; i < cases.length; i++)
      if ((report.steps[i].legacy.error == null) != cases[i].$2)
        '${cases[i].$1.name}: expected ${cases[i].$2 ? 'success' : 'refusal'}, got ${report.steps[i].legacy}',
  ];
  expect(wrong, isEmpty, reason: wrong.join('\n'));
}

void main() {
  test('pos documents: legacy and engine write the same rows, step by step', () => _expectClean(_scenario()));

  test('pos documents with sync numbering (device code) as well', () => _expectClean(_scenario(), deviceCode: 'A'));

  test('changed since Э0 (§22 #1, #2, #14, POS-48): engine-only steps with the prescribed outcome',
      _expectChangedSinceE0);

  test('a manager with an approval grant context and a cashier context post the same', () async {
    // The context path (ctx with the user actor) and the legacy id path.
    final r = sale([line(milk, 1, 1000)], [_cash(1000)], cashier: managerId, orderPct: 25);
    final ctx = CommandContext(Actor.user(managerId), now: now);
    await _expectClean([
      (
        ShadowStep('checkout with ctx',
            legacy: (db) => LegacySaleService(db).checkout(r, ctx: ctx),
            engine: (db) => SaleService(db).checkout(r, ctx: ctx),
            describe: describeCheckout),
        true
      ),
    ]);
  });
}
