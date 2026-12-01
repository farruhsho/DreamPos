// Э4 shadow comparison of the "stock" documents (DEVELOPMENT_ROADMAP §7
// «Э4» «Готово, когда»; plan_engine §12.8–§12.13, §13.2–13.4): goods receipt
// (direct and by purchase order) and its reversal, supplier payment and its
// cancel, write-off, stock adjustment, inventory count completion (direct and
// through InventoryRepo) and the warranty replacement write-off. Each step
// runs through the frozen pre-engine code (test/posting/legacy/) on one
// database and through today's services — the posting engine — on an
// identically seeded other one; after every step the outcomes and the
// canonical dumps must be equal (no allowed differences).
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/modules/m06_stock/application/inventory_logic.dart';
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:dreampos/modules/m07_purchasing/application/purchasing_logic.dart';
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart';
import 'package:dreampos/modules/m07_purchasing/domain/supplier_service.dart';
import 'package:dreampos/modules/m23_service/data/warranty_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart' show memoryDb;
import '../support/shadow_harness.dart';
import 'legacy/legacy_composites.dart';
import 'legacy/legacy_receipt_service.dart';
import 'legacy/legacy_stock_service.dart';
import 'legacy/legacy_supplier_service.dart';
import 'stock_shadow_fixtures.dart';

/// A step and whether it must succeed (on the legacy side).
typedef _Case = (ShadowStep, bool ok);

_Case _step(String name, Future<Object?> Function(AppDatabase db) legacy, Future<Object?> Function(AppDatabase db) engine,
        {bool ok = true, String Function(Object?)? describe}) =>
    (ShadowStep(name, legacy: legacy, engine: engine, describe: describe), ok);

ReceiptLineInput _l(String product, double qty, int cost, {int? price, String? item}) =>
    ReceiptLineInput(productId: product, qty: qty, unitCost: cost, newPrice: price, orderItemId: item);

_Case _receipt(String name, List<ReceiptLineInput> lines,
        {String? supplier,
        String? order,
        String? invoice,
        String? note,
        String? userId = ownerId,
        bool prices = true,
        CommandContext? ctx,
        bool ok = true}) =>
    _step(
        name,
        (db) => LegacyReceiptService(db).post(
            lines: lines,
            supplierId: supplier,
            orderId: order,
            supplierInvoice: invoice,
            note: note,
            userId: userId,
            canEditPrices: prices,
            ctx: ctx),
        (db) => ReceiptService(db).post(
            lines: lines,
            supplierId: supplier,
            orderId: order,
            supplierInvoice: invoice,
            note: note,
            userId: userId,
            canEditPrices: prices,
            ctx: ctx),
        ok: ok,
        describe: describeReceipt);

_Case _reverse(String name, int? number, {String reason = ' wrong goods ', String? userId = ownerId, bool ok = true}) {
  Future<String> id(AppDatabase db) async =>
      number == null ? '00000000-0000-4000-8000-0000000affff' : (await receiptNo(db, number)).id;
  return _step(name, (db) async => LegacyReceiptService(db).reverse(await id(db), reason: reason, userId: userId),
      (db) async => ReceiptService(db).reverse(await id(db), reason: reason, userId: userId),
      ok: ok);
}

_Case _receive(String name, String order, List<ReceiveLineInput> lines, {String userId = ownerId, bool ok = true}) =>
    _step(
        name,
        (db) => LegacyPurchasingReceive(db).receiveOrderDoc(order, lines, userId: userId, supplierInvoice: 'INV', note: 'po'),
        (db) => PurchasingRepo(db, StockService(db))
            .receiveOrderDoc(order, lines, userId: userId, supplierInvoice: 'INV', note: 'po'),
        ok: ok,
        describe: describeReceive);

_Case _pay(String name, String supplier, int amount, String method,
        {String? shift = shiftOpen, String userId = ownerId, String? order, bool overpay = false, bool ok = true}) =>
    _step(
        name,
        (db) => LegacySupplierLedgerService(db).pay(
            supplierId: supplier,
            amount: amount,
            method: method,
            shiftId: shift,
            userId: userId,
            orderId: order,
            note: ' paid ',
            allowOverpay: overpay),
        (db) => SupplierLedgerService(db).pay(
            supplierId: supplier,
            amount: amount,
            method: method,
            shiftId: shift,
            userId: userId,
            orderId: order,
            note: ' paid ',
            allowOverpay: overpay),
        ok: ok);

/// Cancels payment [index] (insertion order) of [supplier].
_Case _cancel(String name, String supplier, int index,
    {String reason = ' typo ', String userId = ownerId, bool ok = true}) {
  Future<String> id(AppDatabase db) async => (await paymentsOf(db, supplier))[index].id;
  return _step(name, (db) async => LegacySupplierLedgerService(db).cancelPayment(await id(db), reason: reason, userId: userId),
      (db) async => SupplierLedgerService(db).cancelPayment(await id(db), reason: reason, userId: userId),
      ok: ok);
}

_Case _writeOff(String name, String product, double qty, {String reason = 'damaged', String? userId = ownerId, bool ok = true}) =>
    _step(name, (db) => LegacyStockService(db).writeOff(productId: product, qty: qty, reason: reason, userId: userId),
        (db) => StockService(db).writeOff(productId: product, qty: qty, reason: reason, userId: userId),
        ok: ok);

_Case _setStock(String name, String product, double qty, {String reason = 'recount', String? userId = ownerId, bool ok = true}) =>
    _step(name, (db) => LegacyStockService(db).setStock(productId: product, newQty: qty, reason: reason, userId: userId),
        (db) => StockService(db).setStock(productId: product, newQty: qty, reason: reason, userId: userId),
        ok: ok);

_Case _count(String name, String count, {String? userId = ownerId, bool ok = true}) => _step(
    name,
    (db) => LegacyStockService(db).completeCount(count, userId: userId),
    (db) => StockService(db).completeCount(count, userId: userId),
    ok: ok);

_Case _countRepo(String name, String count, Map<String, double?> pending, {String? userId = ownerId, bool ok = true}) =>
    _step(name, (db) => LegacyInventoryComplete(db).completeCount(count, userId: userId, pending: pending),
        (db) => InventoryRepo(db, StockService(db)).completeCount(count, userId: userId, pending: pending),
        ok: ok);

/// A status change: the legacy side writes off when [to] is a replacement
/// (its flag), today's replacement always does (CANON §22 #10).
_Case _warranty(String name, String claim, String to,
        {String? note, String userId = ownerId, bool stock = true, bool ok = true}) =>
    _step(
        name,
        (db) => LegacyWarrantyChangeStatus(db).changeStatus(
            claimId: claim,
            to: to,
            userId: userId,
            note: note,
            writeOff: to == 'replaced',
            stock: stock ? LegacyStockService(db) : null),
        (db) => WarrantyRepository(db).changeStatus(
            claimId: claim, to: to, userId: userId, note: note, stock: stock ? StockService(db) : null),
        ok: ok);

/// The scenario: receipts #1…, reversals, receiving by order, supplier
/// payments and cancels, write-offs, adjustments, counts and warranty
/// replacements on the states the earlier steps left.
List<_Case> _scenario() => [
      // ---- goods receipt (§12.8)
      _receipt('R1 supplier, new retail price, two products',
          [_l(milk, 5, 650, price: 1100), _l(bread, 3, 260)], supplier: supA, invoice: ' INV-1 ', note: ' first '), // #1
      _receipt('R2 no supplier, fractional kg', [_l(sugar, 1.25, 610)]), // #2
      _receipt('R3 not tracked product (cost only)', [_l(service, 2, 100)], supplier: supB), // #3
      _receipt('R4 price edit not allowed by the caller', [_l(bread, 2, 270, price: 450)],
          supplier: supB, prices: false), // #4
      _receipt('R5 storekeeper: price ignored without catalog.price.edit', [_l(milk, 1, 640, price: 1200)],
          userId: storekeeperId), // #5
      _receipt('R6 zero cost with a supplier (no ledger row)', [_l(zeroStock, 2, 0)], supplier: supA), // #6
      _receipt('R7 same price as today (no price change)', [_l(phone, 3, 29000, price: 50000)], supplier: supB), // #7
      _receipt('R8 null user (unattributed)', [_l(minusOk, 1, 900)], userId: null), // #8
      _receipt('R9 no lines (refused)', const [], ok: false),
      _receipt('R10 negative cost (refused)', [_l(milk, 1, -1)], ok: false),
      _receipt('R11 zero retail price (refused)', [_l(milk, 1, 100, price: 0)], ok: false),
      _receipt('R12 same product twice (refused)', [_l(milk, 1, 100), _l(milk, 2, 100)], ok: false),
      _receipt('R13 deleted product (refused)', [_l(deleted, 1, 100)], ok: false),
      _receipt('R14 unknown product (refused)', [_l(supA, 1, 100)], ok: false),
      _receipt('R15 fractional pieces (refused)', [_l(milk, 1.5, 100)], ok: false),
      _receipt('R16 too large (refused)', [_l(milk, 2e7, 1)], ok: false),
      _receipt('R17 deleted supplier (refused)', [_l(milk, 1, 100)], supplier: supDeleted, ok: false),
      _receipt('R18 order of another supplier (refused)', [_l(milk, 1, 100, item: po1Milk)],
          supplier: supB, order: po1, ok: false),
      _receipt('R19 cancelled order (refused)', [_l(bread, 1, 200, item: po3Bread)], order: po3, ok: false),
      _receipt('R20 order line of another product (refused)', [_l(bread, 1, 200, item: po1Milk)], order: po1, ok: false),
      _receipt('R21 order line without an order (refused)', [_l(milk, 1, 100, item: po1Milk)], ok: false),
      _receipt('R22 cashier (refused)', [_l(milk, 1, 100)], userId: cashierId, ok: false),
      _receipt('R23 ctx of the owner', [_l(bread, 1, 255)], ctx: const CommandContext(Actor.user(ownerId))), // #9

      // ---- receiving by order (§12.8, composite)
      _receive('O1 partial, cost override', po1,
          const [ReceiveLineInput(itemId: po1Milk, qty: 6, unitCost: 520), ReceiveLineInput(itemId: po1Bread, qty: 5)]), // #10
      _receive('O2 too much (refused)', po1, const [ReceiveLineInput(itemId: po1Milk, qty: 5)], ok: false),
      _receive('O3 the rest: two lines of one product', po1,
          const [ReceiveLineInput(itemId: po1Milk, qty: 4), ReceiveLineInput(itemId: po1Milk2, qty: 4)]), // #11
      _receive('O4 order already received (refused)', po1, const [ReceiveLineInput(itemId: po1Bread, qty: 1)], ok: false),
      _receive('O5 draft order', po2, const [ReceiveLineInput(itemId: po2Phone, qty: 1, unitCost: 28500)]), // #12
      _receive('O6 cashier (refused)', po2, const [ReceiveLineInput(itemId: po2Phone, qty: 1)],
          userId: cashierId, ok: false),

      // ---- reversal (§12.9)
      _reverse('RV1 price restored, cost recomputed', 1),
      _reverse('RV2 again (refused)', 1, ok: false),
      _reverse('RV3 empty reason (refused)', 2, reason: '  ', ok: false),
      _reverse('RV4 unknown receipt (refused)', null, ok: false),
      _reverse('RV5 cashier (refused)', 2, userId: cashierId, ok: false),
      _reverse('RV6 no supplier, kg', 2),
      _reverse('RV7 not tracked product', 3),
      _reverse('RV8 the full order receipt: order back to ordered', 11),
      _reverse('RV9 partial order receipt', 10),
      _reverse('RV10 the draft order receipt', 12),
      _reverse('RV11 null user', 8, userId: null),
      _step('RV12 the sync opening receipt (refused)',
          (db) => LegacyReceiptService(db).reverse(openingReceipt, reason: 'x', userId: ownerId),
          (db) => ReceiptService(db).reverse(openingReceipt, reason: 'x', userId: ownerId),
          ok: false),
      _writeOff('W0 sell the phones of receipt #7 off', phone, 5),
      _reverse('RV13 stock already gone (refused)', 7, ok: false),
      _receipt('R24 bread new price', [_l(bread, 2, 250, price: 500)], supplier: supA), // #13
      _receipt('R25 bread price changed again', [_l(bread, 1, 250, price: 520)]), // #14
      _reverse('RV14 price changed since: not restored', 13),
      _receipt('R26 one product on two order lines, two new prices',
          [_l(milk, 3, 500, price: 1300, item: po4Milk), _l(milk, 3, 520, price: 1350, item: po4Milk2)],
          order: po4), // #15
      _reverse('RV15 two lines of one product: the last price restored', 15),
      _step('SA1 supplier balance correction',
          (db) => LegacySupplierLedgerService(db).adjust(supB, -1500, reason: ' agreed ', userId: ownerId),
          (db) => SupplierLedgerService(db).adjust(supB, -1500, reason: ' agreed ', userId: ownerId),
          describe: (v) => 'balance $v'),
      _step('SA2 zero (refused)', (db) => LegacySupplierLedgerService(db).adjust(supB, 0, reason: 'x', userId: ownerId),
          (db) => SupplierLedgerService(db).adjust(supB, 0, reason: 'x', userId: ownerId),
          ok: false),
      _step('SA3 empty reason (refused)',
          (db) => LegacySupplierLedgerService(db).adjust(supB, 10, reason: ' ', userId: ownerId),
          (db) => SupplierLedgerService(db).adjust(supB, 10, reason: ' ', userId: ownerId),
          ok: false),
      _step('SA4 deleted supplier (refused)',
          (db) => LegacySupplierLedgerService(db).adjust(supDeleted, 10, reason: 'x', userId: ownerId),
          (db) => SupplierLedgerService(db).adjust(supDeleted, 10, reason: 'x', userId: ownerId),
          ok: false),
      _step('SA5 cashier (refused)',
          (db) => LegacySupplierLedgerService(db).adjust(supB, 10, reason: 'x', userId: cashierId),
          (db) => SupplierLedgerService(db).adjust(supB, 10, reason: 'x', userId: cashierId),
          ok: false),

      // ---- supplier payment (§12.10)
      _pay('P1 card', supB, 10000, 'card'), // supB #0
      _pay('P2 cash in the open shift', supB, 5000, 'cash'), // supB #1
      _pay('P3 transfer against the draft order', supB, 3000, 'transfer', order: po2), // supB #2
      _pay('P4 cash in another register\'s open shift', supB, 1000, 'cash', shift: shiftOther), // supB #3
      _pay('P5 overpay allowed', supA, 100000, 'card', overpay: true), // supA #0
      _pay('P6 overpay (refused)', supB, 1000000, 'card', ok: false),
      _pay('P7 cash without a shift (refused)', supB, 100, 'cash', shift: null, ok: false),
      _pay('P8 cash in a closed shift (refused)', supB, 100, 'cash', shift: shiftClosed, ok: false),
      _pay('P9 card with a closed shift id', supB, 100, 'card', shift: shiftClosed), // supB #4
      _pay('P10 zero (refused)', supB, 0, 'card', ok: false),
      _pay('P11 unknown method (refused)', supB, 100, 'bonus', ok: false),
      _pay('P12 deleted supplier (refused)', supDeleted, 100, 'card', overpay: true, ok: false),
      _pay('P13 order of another supplier (refused)', supB, 100, 'card', order: po1, ok: false),
      _pay('P14 cancelled order (refused)', supA, 100, 'card', order: po3, overpay: true, ok: false),
      _pay('P15 cashier (refused)', supB, 100, 'card', userId: cashierId, ok: false),
      _pay('P16 manager cash', supB, 700, 'cash', userId: managerId), // supB #5
      _pay('P17 storekeeper cash: no cash.in_out (refused)', supB, 300, 'cash', userId: storekeeperId, ok: false),

      // ---- payment cancel (§12.10)
      _cancel('C1 card payment', supB, 0),
      _cancel('C2 again (refused)', supB, 0, ok: false),
      _cancel('C3 cash payment, own open shift', supB, 1),
      _cancel('C4 empty reason (refused)', supB, 2, reason: ' ', ok: false),
      _cancel('C5 payment against an order', supB, 2),
      _cancel('C6 cash payment of the other register\'s shift', supB, 3),
      _cancel('C7 overpay of supplier A', supA, 0),
      _cancel('C8 cashier (refused)', supB, 4, userId: cashierId, ok: false),
      _cancel('C9 manager', supB, 4, userId: managerId),
      _step('C10 unknown payment (refused)',
          (db) => LegacySupplierLedgerService(db).cancelPayment('00000000-0000-4000-8000-0000000affff', reason: 'x'),
          (db) => SupplierLedgerService(db).cancelPayment('00000000-0000-4000-8000-0000000affff', reason: 'x'),
          ok: false),

      // ---- write-off (§12.11)
      _writeOff('W1 damaged milk', milk, 2),
      _writeOff('W2 fractional kg', sugar, 0.333),
      _writeOff('W3 more than in stock (refused)', bread, 1000, ok: false),
      _writeOff('W4 negative stock allowed for the product', minusOk, 5),
      _writeOff('W5 not tracked product (audit only)', service, 1),
      _writeOff('W6 zero (refused)', milk, 0, ok: false),
      _writeOff('W7 cashier (refused)', milk, 1, userId: cashierId, ok: false),
      _writeOff('W8 null user', milk, 1, userId: null),
      _step('W9 unknown product (refused)',
          (db) => LegacyStockService(db).writeOff(productId: supA, qty: 1, reason: 'x', userId: ownerId),
          (db) => StockService(db).writeOff(productId: supA, qty: 1, reason: 'x', userId: ownerId),
          ok: false),

      // ---- adjustment (§12.11)
      _setStock('A1 bread to 7', bread, 7),
      _setStock('A2 the same again (nothing written)', bread, 7),
      _setStock('A3 milk below zero', milk, -1),
      _setStock('A4 fractional', sugar, 1.1111),
      _setStock('A5 not tracked product', service, 4),
      _setStock('A6 cashier (refused)', bread, 1, userId: cashierId, ok: false),
      _setStock('A7 null user', bread, 6, userId: null),
      _step('A8 unknown product (refused)',
          (db) => LegacyStockService(db).setStock(productId: supA, newQty: 1, reason: 'x', userId: ownerId),
          (db) => StockService(db).setStock(productId: supA, newQty: 1, reason: 'x', userId: ownerId),
          ok: false),

      // ---- inventory count (§12.12); K2, K3, K7, K8 moved to [_changedSinceE0]
      _count('K1 cashier (refused)', count1, userId: cashierId, ok: false),
      _count('K4 completed count (refused)', count3, ok: false),
      _count('K5 its correction is already here (refused)', count5, ok: false),
      _countRepo('K6 nothing counted (refused)', count4, const {}, ok: false),
      _count('K9 nothing counted, direct call with a null user (completes empty)', count4, userId: null),

      // ---- warranty replacement (§12.13); WR1, WR3, WR5, WR11 moved to
      // [_changedSinceE0], WR2 dropped (the phone is never replaced now);
      // WR7 (a write-off flag on a non-replacement) is gone with the flag.
      _warranty('WR4 no product (refused)', claim3, 'replaced', note: 'x', ok: false),
      _warranty('WR6 write-off already here (status only)', claim5, 'replaced', note: 'done'),
      _warranty('WR8 no stock service (refused)', claim6, 'replaced', note: 'x', stock: false, ok: false),
      _warranty('WR9 cashier write-off (refused)', claim6, 'replaced', note: 'x', userId: cashierId, ok: false),
      _warranty('WR10 status change without write-off', claim6, 'in_repair', note: 'sent'),
    ];

/// Steps whose engine outcome differs from the frozen legacy services since
/// stage Э0, so they run on the engine only, after the compared scenario,
/// with the outcome Э0 prescribes — a refusal [code] (null: any refusal of
/// a step expected to fail) or success with the audit row [audit]:
/// - §22 #7 (INV §8.5): a count posts counted − book at the moment the line
///   was counted ([countedAt]), so the movements of the scenario made after
///   it are kept; the old absolute rule (counted − current) was the bug;
/// - §22 #10: a replacement always issues a unit and needs one in stock
///   and is refused for a not tracked product. With the movements after
///   counting kept, the phone and the milk have no unit to give (WR1, WR3)
///   while the «empty» product does (WR5).
final _changedSinceE0 = <(_Case, {String? code, String? audit})>[
  (_count('K2 several lines, one product twice, not tracked, no difference', count1),
      code: null, audit: AuditCodes.stockAdjust),
  (_count('K3 again (refused)', count1, ok: false), code: null, audit: null),
  (_countRepo('K7 with pending values', count2, const {count2Sugar: 2.0, count2Bread: 3.0}),
      code: null, audit: AuditCodes.stockAdjust),
  (_countRepo('K8 pending value on a completed count (refused)', count2, const {count2Bread: 1.0}, ok: false),
      code: null, audit: null),
  // The phone was counted 2; after that 3 came in (R7) and 5 went out (W0).
  (_warranty('WR1 replace the phone: written off after counting (refused)', claim1, 'replaced', note: 'new unit',
          ok: false),
      code: ErrorCodes.replacementStock, audit: null),
  // Milk was counted 12 and 11 (the second line wins) and then went down
  // by more after counting: below one unit now.
  (_warranty('WR3 in repair → replaced, milk short after counting (refused)', claim2, 'replaced', note: 'swap',
          ok: false),
      code: ErrorCodes.replacementStock, audit: null),
  // The «empty» product got 2 by R6 after it was counted 0.5: the count
  // keeps the receipt (2.5 now), so its replacement goes through.
  (_warranty('WR5 counted product with a receipt after counting', claim4, 'replaced', note: 'x'),
      code: null, audit: AuditCodes.warrantyStatus),
  (_warranty('WR12 not tracked product (refused)', claim7, 'replaced', note: 'x', ok: false),
      code: ErrorCodes.replacementStock, audit: null),
  (_warranty('WR11 handed back without a decision (refused)', claim1, 'returned_to_client', ok: false),
      code: null, audit: null),
];

/// The compared scenario on the engine only, then [_changedSinceE0].
Future<void> _expectChangedSinceE0() async {
  final db = memoryDb();
  addTearDown(db.close);
  await seedStock(db);
  for (final c in _scenario()) {
    try {
      await c.$1.engine(db);
    } catch (_) {
      // the compared test checks these outcomes
    }
  }
  for (final (c, :code, :audit) in _changedSinceE0) {
    final before = await (db.select(db.auditLog)).get();
    try {
      await c.$1.engine(db);
      expect(c.$2, isTrue, reason: '${c.$1.name}: expected a refusal');
      final added = (await (db.select(db.auditLog)).get()).skip(before.length).map((a) => a.action);
      expect(added, contains(audit), reason: c.$1.name);
    } on BusinessException catch (e) {
      expect(c.$2, isFalse, reason: '${c.$1.name}: ${e.message}');
      if (code != null) expect(e.code, code, reason: '${c.$1.name}: ${e.message}');
      expect((await (db.select(db.auditLog)).get()).length, before.length, reason: c.$1.name);
    }
  }
}

Future<void> _expectClean(List<_Case> cases, {String? deviceCode}) async {
  final report = await runShadow(
    seed: (db) => seedStock(db, deviceCode: deviceCode),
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
  test('stock documents: legacy and engine write the same rows, step by step', () => _expectClean(_scenario()));

  test('changed since Э0 (§22 #7, #10): engine-only steps with the prescribed outcome', _expectChangedSinceE0);

  test('stock documents with sync numbering (device code) as well', () async {
    // With a device code the seeded shifts are other registers' shifts: the
    // cash cancels are refused there (the same on both sides).
    final cases = [
      for (final c in _scenario())
        if (c.$1.name.startsWith('C3') || c.$1.name.startsWith('C6')) (c.$1, false) else c,
    ];
    await _expectClean(cases, deviceCode: 'A');
  });
}
