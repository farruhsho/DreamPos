// Idempotent repeat of the "stock" commands (DEVELOPMENT_ROADMAP §7.1 row 3,
// SA ПР-104, invariant I-3; plan_engine §7): a create-and-post command
// repeated with the same command id returns what it posted and does not
// change the database — every row, id and timestamp stays as it was. The
// command id is the receipt id, the payment id, or (v7 has no header) the id
// of the single movement of a write-off / adjustment and of the ledger row
// of a supplier correction. Commands on an existing document (receipt
// reversal, payment cancel, count completion, warranty replacement) keep
// their status refusal: the repeat is refused and changes nothing either.
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/core/events/event_names.dart';
import 'package:dreampos/domain/posting/event_outbox.dart';
import 'package:dreampos/domain/posting/posting_diagnostics.dart';
import 'package:dreampos/domain/posting/posting_registry.dart';
import 'package:dreampos/modules/m06_stock/application/inventory_logic.dart';
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:dreampos/modules/m07_purchasing/application/purchasing_logic.dart';
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart';
import 'package:dreampos/modules/m07_purchasing/domain/supplier_service.dart';
import 'package:dreampos/modules/m23_service/data/warranty_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';
import 'stock_shadow_fixtures.dart';
import '../support/catalog_builders.dart';

const _cmd = '00000000-0000-4000-8000-0000000c1001';

CommandContext _ctx(String? userId, [String id = _cmd]) => CommandContext.of(userId, commandId: id);

void main() {
  late AppDatabase db;
  setUp(() async {
    db = memoryDb();
    await seedStock(db);
  });
  tearDown(() => db.close());

  /// Runs [repeat] and checks it changed nothing and was served as a repeat.
  Future<void> expectNoChange(Future<void> Function() repeat) async {
    final before = await rawDump(db);
    final replays = PostingDiagnostics.replays;
    await repeat();
    expect(await rawDump(db), before);
    expect(PostingDiagnostics.replays, greaterThan(replays));
  }

  Future<void> expectRefusedNoChange(Future<void> Function() repeat, {String? code}) async {
    final before = await rawDump(db);
    await expectLater(
        repeat(), throwsA(isA<BusinessException>().having((e) => code == null || e.code == code, 'code $code', isTrue)));
    expect(await rawDump(db), before);
  }

  group('goods receipt', () {
    List<ReceiptLineInput> lines() => const [
          ReceiptLineInput(productId: milk, qty: 5, unitCost: 650, newPrice: 1100),
          ReceiptLineInput(productId: bread, qty: 3, unitCost: 260),
        ];

    test('the repeat returns the posted receipt and writes nothing', () async {
      final svc = ReceiptService(db);
      final first = await svc.post(lines: lines(), supplierId: supA, userId: ownerId, ctx: _ctx(ownerId));
      expect(first.id, _cmd);
      late PostedReceipt again;
      await expectNoChange(
          () async => again = await svc.post(lines: lines(), supplierId: supA, userId: ownerId, ctx: _ctx(ownerId)));
      expect((again.id, again.number, again.total), (first.id, first.number, first.total));
    });

    test('a repeat after a refusal posts once', () async {
      final svc = ReceiptService(db);
      await expectLater(svc.post(lines: lines(), supplierId: supDeleted, userId: ownerId, ctx: _ctx(ownerId)),
          throwsA(isA<BusinessException>()));
      final r = await svc.post(lines: lines(), supplierId: supA, userId: ownerId, ctx: _ctx(ownerId));
      await expectNoChange(() => svc.post(lines: lines(), supplierId: supA, userId: ownerId, ctx: _ctx(ownerId)));
      expect((await (db.select(db.goodsReceipts)..where((g) => g.id.equals(r.id))).get()), hasLength(1));
    });

    test('the id of another author\'s receipt is already_posted', () async {
      final svc = ReceiptService(db);
      await svc.post(lines: lines(), userId: ownerId, ctx: _ctx(ownerId));
      await expectRefusedNoChange(() => svc.post(lines: lines(), userId: managerId, ctx: _ctx(managerId)),
          code: ErrorCodes.alreadyPosted);
    });

    test('through InventoryRepo (the receipt form)', () async {
      final repo = InventoryRepo(db, StockService(db));
      final product = await reloadProduct(db, milk);
      final line = [ReceiptLine(product: product, qty: 2, unitCost: 600)];
      final first = await repo.postReceiptDoc(lines: line, userId: ownerId, ctx: _ctx(ownerId));
      await expectNoChange(() => repo.postReceiptDoc(lines: line, userId: ownerId, ctx: _ctx(ownerId)));
      expect(first.id, _cmd);
    });

    test('a reversal repeated is refused and changes nothing', () async {
      final svc = ReceiptService(db);
      final r = await svc.post(lines: lines(), supplierId: supA, userId: ownerId);
      await svc.reverse(r.id, reason: 'wrong', userId: ownerId);
      await expectRefusedNoChange(() => svc.reverse(r.id, reason: 'wrong', userId: ownerId));
    });
  });

  group('supplier payment', () {
    test('the repeat returns the payment id and writes nothing', () async {
      final svc = SupplierLedgerService(db);
      final id = await svc.pay(
          supplierId: supB, amount: 5000, method: 'cash', shiftId: shiftOpen, userId: ownerId, ctx: _ctx(ownerId));
      expect(id, _cmd);
      late String again;
      await expectNoChange(() async => again = await svc.pay(
          supplierId: supB, amount: 5000, method: 'cash', shiftId: shiftOpen, userId: ownerId, ctx: _ctx(ownerId)));
      expect(again, id);
    });

    // Property seed 1909038643 (Э0 verification): the «cash needs an open
    // shift» check ran before the repeat probe, so a repeat after the shift
    // was closed (the screens then pass no shift) was refused.
    test('a cash payment repeated after its shift was closed returns the payment', () async {
      final svc = SupplierLedgerService(db);
      final id = await svc.pay(
          supplierId: supB, amount: 5000, method: 'cash', shiftId: shiftOpen, userId: ownerId, ctx: _ctx(ownerId));
      late String again;
      await expectNoChange(() async =>
          again = await svc.pay(supplierId: supB, amount: 5000, method: 'cash', userId: ownerId, ctx: _ctx(ownerId)));
      expect(again, id);
      // A first cash payment without a shift is still refused and writes nothing.
      await expectRefusedNoChange(
          () => svc.pay(
              supplierId: supB,
              amount: 1000,
              method: 'cash',
              userId: ownerId,
              ctx: _ctx(ownerId, '00000000-0000-4000-8000-0000000c1002')),
          code: LegacyErrorCodes.shift);
    });

    test('the id of another payment (amount or author) is already_posted', () async {
      final svc = SupplierLedgerService(db);
      await svc.pay(supplierId: supB, amount: 5000, method: 'card', userId: ownerId, ctx: _ctx(ownerId));
      await expectRefusedNoChange(
          () => svc.pay(supplierId: supB, amount: 4000, method: 'card', userId: ownerId, ctx: _ctx(ownerId)),
          code: ErrorCodes.alreadyPosted);
      await expectRefusedNoChange(
          () => svc.pay(supplierId: supB, amount: 5000, method: 'card', userId: managerId, ctx: _ctx(managerId)),
          code: ErrorCodes.alreadyPosted);
    });

    test('a cancel repeated is refused and changes nothing', () async {
      final svc = SupplierLedgerService(db);
      final id = await svc.pay(supplierId: supB, amount: 5000, method: 'card', userId: ownerId);
      await svc.cancelPayment(id, reason: 'typo', userId: ownerId);
      await expectRefusedNoChange(() => svc.cancelPayment(id, reason: 'typo', userId: ownerId));
    });

    test('the correction repeat returns the balance it left and writes nothing', () async {
      final svc = SupplierLedgerService(db);
      final after = await svc.adjust(supB, -1500, reason: 'agreed', userId: ownerId, ctx: _ctx(ownerId));
      expect(after, 48500);
      late int again;
      await expectNoChange(
          () async => again = await svc.adjust(supB, -1500, reason: 'agreed', userId: ownerId, ctx: _ctx(ownerId)));
      expect(again, after);
      final row = await (db.select(db.supplierLedger)..where((l) => l.id.equals(_cmd))).getSingle();
      expect(row.amount, -1500);
    });
  });

  group('write-off and adjustment', () {
    test('the write-off repeat writes nothing (document id = command id)', () async {
      final svc = StockService(db);
      await svc.writeOff(productId: milk, qty: 2, reason: 'damaged', userId: ownerId, ctx: _ctx(ownerId));
      // E5 G5 (v7-only assertion changed): the write-off is a `write_offs`
      // document of the command id; its movement has the document's key
      expect((await (db.select(db.writeOffs)..where((w) => w.id.equals(_cmd))).getSingle()).status, 'posted');
      expect((await (db.select(db.stockMovements)..where((m) => m.docId.equals(_cmd))).getSingle()).qty, -2);
      await expectNoChange(
          () => svc.writeOff(productId: milk, qty: 2, reason: 'damaged', userId: ownerId, ctx: _ctx(ownerId)));
    });

    test('a write-off without a user (unattributed) repeats as well', () async {
      final svc = StockService(db);
      await svc.writeOff(productId: milk, qty: 1, reason: 'x', ctx: _ctx(null));
      await expectNoChange(() => svc.writeOff(productId: milk, qty: 1, reason: 'x', ctx: _ctx(null)));
    });

    test('the id of another product\'s movement is already_posted', () async {
      final svc = StockService(db);
      await svc.writeOff(productId: milk, qty: 1, reason: 'x', userId: ownerId, ctx: _ctx(ownerId));
      await expectRefusedNoChange(
          () => svc.writeOff(productId: bread, qty: 1, reason: 'x', userId: ownerId, ctx: _ctx(ownerId)),
          code: ErrorCodes.alreadyPosted);
      await expectRefusedNoChange(
          () => svc.setStock(productId: milk, newQty: 3, reason: 'x', userId: ownerId, ctx: _ctx(ownerId)),
          code: ErrorCodes.alreadyPosted);
    });

    test('the adjustment repeat writes nothing', () async {
      final svc = StockService(db);
      await svc.setStock(productId: bread, newQty: 7, reason: 'recount', userId: ownerId, ctx: _ctx(ownerId));
      // E5 G5 (v7-only assertion changed): a spot count of the command id
      // (Р-16); its movement has the count's key
      expect((await (db.select(db.inventoryCounts)..where((c) => c.id.equals(_cmd))).getSingle()).kind, 'spot');
      expect((await (db.select(db.stockMovements)..where((m) => m.docId.equals(_cmd))).getSingle()).qty, 2);
      await expectNoChange(
          () => svc.setStock(productId: bread, newQty: 7, reason: 'recount', userId: ownerId, ctx: _ctx(ownerId)));
    });

    test('a refused write-off and its retry post once', () async {
      final svc = StockService(db);
      await expectLater(svc.writeOff(productId: bread, qty: 100, reason: 'x', userId: ownerId, ctx: _ctx(ownerId)),
          throwsA(isA<BusinessException>()));
      await svc.writeOff(productId: bread, qty: 1, reason: 'x', userId: ownerId, ctx: _ctx(ownerId));
      await expectNoChange(() => svc.writeOff(productId: bread, qty: 1, reason: 'x', userId: ownerId, ctx: _ctx(ownerId)));
    });
  });

  group('documents posted once by status', () {
    test('a count completed again is refused and changes nothing', () async {
      final svc = StockService(db);
      await svc.completeCount(count2, userId: ownerId);
      await expectRefusedNoChange(() => svc.completeCount(count2, userId: ownerId));
    });

    test('a warranty replacement repeated is refused and changes nothing', () async {
      final repo = WarrantyRepository(db);
      await repo.changeStatus(
          claimId: claim1, to: 'replaced', userId: ownerId, note: 'new unit', stock: StockService(db));
      await expectRefusedNoChange(() => repo.changeStatus(
          claimId: claim1, to: 'replaced', userId: ownerId, note: 'new unit', stock: StockService(db)));
    });
  });

  group('composite operations post in one scope (events after the outer commit)', () {
    late List<DomainEvent> delivered;
    setUp(() {
      delivered = [];
      PostingRegistry.of(db).bus.subscribe(delivered.add);
    });

    test('receiving an order: the receipt events go out once, after the order caches commit', () async {
      final repo = PurchasingRepo(db, StockService(db));
      await repo.receiveOrderDoc(po1, const [ReceiveLineInput(itemId: po1Bread, qty: 5)], userId: ownerId);
      expect(delivered.map((e) => e.name), [EventNames.receiptPosted, EventNames.stockMoved]);
      final item = await (db.select(db.purchaseOrderItems)..where((i) => i.id.equals(po1Bread))).getSingle();
      expect(item.receivedQty, 5);
    });

    test('a failed composite delivers nothing', () async {
      final repo = PurchasingRepo(db, StockService(db));
      await expectLater(repo.receiveOrderDoc(po1, const [ReceiveLineInput(itemId: po1Bread, qty: 50)], userId: ownerId),
          throwsA(isA<BusinessException>()));
      expect(delivered, isEmpty);
    });

    test('a count completed with pending values and a warranty replacement deliver their events', () async {
      await InventoryRepo(db, StockService(db)).completeCount(count2, userId: ownerId, pending: const {count2Sugar: 2.0});
      expect(delivered.map((e) => e.name), [EventNames.countPosted, EventNames.stockMoved]);
      delivered.clear();
      await WarrantyRepository(db).changeStatus(
          claimId: claim1, to: 'replaced', userId: ownerId, note: 'new', stock: StockService(db));
      expect(delivered.map((e) => e.name), [EventNames.writeoffPosted, EventNames.stockMoved]);
    });
  });
}
