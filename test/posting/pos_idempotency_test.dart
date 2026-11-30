// Idempotent repeat of the "pos" commands (DEVELOPMENT_ROADMAP §7.1 row 3,
// SA ПР-104, invariant I-3; plan_engine §7): a command repeated with the
// same command id (= document id) returns the document it posted and does
// not change the database — every row, id and timestamp stays as it was.
// Commands on an existing document (void, gift card sale void) keep their
// status refusal: the repeat is refused and changes nothing either.
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/domain/posting/posting_diagnostics.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m11_marketing/domain/gift_card_service.dart';
import 'package:dreampos/modules/m12_credit/domain/customer_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';
import 'pos_shadow_fixtures.dart';

const _cmd = '00000000-0000-4000-8000-0000000c0001';

CommandContext _ctx(String userId, [String id = _cmd]) => CommandContext(Actor.user(userId), commandId: id);

void main() {
  late AppDatabase db;
  setUp(() async {
    db = memoryDb();
    await seedPos(db);
  });
  tearDown(() => db.close());

  /// Runs [repeat] after [first] and checks the repeat changed nothing.
  Future<void> expectNoChange(Future<void> Function() repeat) async {
    final before = await rawDump(db);
    final replays = PostingDiagnostics.replays;
    await repeat();
    expect(await rawDump(db), before);
    expect(PostingDiagnostics.replays, greaterThan(replays));
  }

  Future<void> expectRefusedNoChange(Future<void> Function() repeat, {String? code}) async {
    final before = await rawDump(db);
    await expectLater(repeat(), throwsA(isA<BusinessException>().having((e) => e.code, 'code', code)));
    expect(await rawDump(db), before);
  }

  CheckoutRequest mixed() => sale(
      [line(milk, 2, 1000), line(bread, 1, 400)],
      [PaymentInput('gift_card', 1000, reference: 'GIFT0001'), PaymentInput('bonus', 500), PaymentInput('cash', 2000)],
      customer: ali);

  group('sale', () {
    test('the repeat returns the posted sale and writes nothing', () async {
      final svc = SaleService(db);
      final first = await svc.checkout(mixed(), ctx: _ctx(cashierId));
      expect(first.sale.id, _cmd);
      late CheckoutResult again;
      await expectNoChange(() async => again = await svc.checkout(mixed(), ctx: _ctx(cashierId)));
      expect(again.sale, first.sale);
      expect(again.changeDue, first.changeDue);
    });

    test('a repeat after a refusal posts once', () async {
      final svc = SaleService(db);
      final short = sale([line(milk, 1, 1000)], [PaymentInput('cash', 10)]);
      await expectLater(svc.checkout(short, ctx: _ctx(cashierId)), throwsA(isA<BusinessException>()));
      expect(await db.select(db.sales).get(), isEmpty);
      final ok = sale([line(milk, 1, 1000)], [PaymentInput('cash', 1000)]);
      final r = await svc.checkout(ok, ctx: _ctx(cashierId));
      await expectNoChange(() => svc.checkout(ok, ctx: _ctx(cashierId)));
      expect((await db.select(db.sales).get()).single.id, r.sale.id);
    });

    test('the id of another cashier\'s sale is already_posted', () async {
      final svc = SaleService(db);
      await svc.checkout(mixed(), ctx: _ctx(cashierId));
      final other = sale([line(milk, 1, 1000)], [PaymentInput('cash', 1000)], cashier: ownerId);
      await expectRefusedNoChange(() => svc.checkout(other, ctx: _ctx(ownerId)), code: ErrorCodes.alreadyPosted);
    });
  });

  group('return', () {
    test('the repeat returns the stored return and writes nothing', () async {
      final s = await SaleService(db).checkout(mixed(), ctx: _ctx(cashierId, '00000000-0000-4000-8000-0000000c0009'));
      final item = (await itemsOf(db, s.sale.number, milk)).single;
      Future<Return> ret() => SaleService(db).returnItems(
          saleId: s.sale.id,
          lines: [ReturnLineInput(item.id, 1)],
          refundMethod: 'bonus',
          userId: ownerId,
          shiftId: shiftOpen,
          now: now,
          ctx: _ctx(ownerId));
      final first = await ret();
      expect(first.id, _cmd);
      late Return again;
      await expectNoChange(() async => again = await ret());
      expect(again, first);
    });

    test('the id of a return of another author is already_posted', () async {
      final s = await SaleService(db).checkout(mixed(), ctx: _ctx(cashierId, '00000000-0000-4000-8000-0000000c0009'));
      final item = (await itemsOf(db, s.sale.number, milk)).single;
      Future<Return> ret(String userId) => SaleService(db).returnItems(
          saleId: s.sale.id,
          lines: [ReturnLineInput(item.id, 1)],
          // Not cash: the seeded drawer holds only this sale's 860 in cash
          // (cash refunds are capped by the drawer since Э0, §22 #2(d)).
          refundMethod: 'card',
          userId: userId,
          shiftId: shiftOpen,
          now: now,
          ctx: _ctx(userId));
      await ret(ownerId);
      await expectRefusedNoChange(() => ret(managerId), code: ErrorCodes.alreadyPosted);
    });
  });

  group('void (status refusal)', () {
    test('a repeated void is refused and changes nothing', () async {
      final s = await SaleService(db).checkout(mixed(), ctx: _ctx(cashierId));
      Future<void> v() => SaleService(db).voidSale(s.sale.id, userId: ownerId, reason: 'x', shiftId: shiftOpen);
      await v();
      await expectRefusedNoChange(v);
    });
  });

  group('debt payment', () {
    test('the repeat finds the ledger row and writes nothing', () async {
      Future<void> pay() => CustomerService(db).payDebt(
          customerId: debtor, amount: 1000, method: 'cash', userId: cashierId, shiftId: shiftOpen, ctx: _ctx(cashierId));
      await pay();
      final row = await (db.select(db.customerLedger)..where((l) => l.id.equals(_cmd))).getSingle();
      expect(row.kind, 'debt_payment');
      await expectNoChange(pay);
      expect((await (db.select(db.customers)..where((c) => c.id.equals(debtor))).getSingle()).debtBalance, 2000);
    });

    test('the id of another payment author is already_posted', () async {
      await CustomerService(db).payDebt(
          customerId: debtor, amount: 1000, method: 'card', userId: cashierId, ctx: _ctx(cashierId));
      await expectRefusedNoChange(
          () => CustomerService(db)
              .payDebt(customerId: debtor, amount: 1000, method: 'card', userId: ownerId, ctx: _ctx(ownerId)),
          code: ErrorCodes.alreadyPosted);
    });
  });

  group('gift card sale', () {
    GiftCardSaleRequest req() =>
        giftSale('IDEM0001', 3000, [const GiftSalePaymentInput('cash', 3000)], tendered: 5000);

    test('the repeat returns the posted sale and writes nothing', () async {
      final first = await GiftCardService(db).sell(req(), ctx: _ctx(cashierId));
      expect(first.saleId, _cmd);
      late GiftSaleResult again;
      await expectNoChange(() async => again = await GiftCardService(db).sell(req(), ctx: _ctx(cashierId)));
      expect(again.saleId, first.saleId);
      expect(again.number, first.number);
      expect(again.giftCard, first.giftCard);
      expect(again.changeDue, first.changeDue);
    });

    test('a repeated void is refused and changes nothing', () async {
      final s = await GiftCardService(db).sell(req(), ctx: _ctx(cashierId));
      Future<void> v() => GiftCardService(db).voidSale(s.saleId, reason: 'x', userId: ownerId, shiftId: shiftOpen);
      await v();
      await expectRefusedNoChange(v);
    });
  });

  test('without a command id every call posts a new document (legacy call sites)', () async {
    final svc = SaleService(db);
    final r = sale([line(milk, 1, 1000)], [PaymentInput('cash', 1000)]);
    await svc.checkout(r);
    await svc.checkout(r);
    expect(await db.select(db.sales).get(), hasLength(2));
    expect((await (db.select(db.products)..where((p) => p.id.equals(milk))).getSingle()).stockQty, 8);
  });
}
