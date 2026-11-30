// Uniqueness of effect keys and event ids (DB §1.9, MM §7.1 ПР-157): inside
// one plan (the engine asserts it in debug/test builds) and between a
// document and its in-place void / reversal, whose `stock.moved` would
// otherwise share the posting's event id and be dropped by the v8 outbox.
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/events/event_names.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart';
import 'package:dreampos/domain/posting/effects.dart';
import 'package:dreampos/domain/posting/event_outbox.dart';
import 'package:dreampos/domain/posting/posting_plan.dart';
import 'package:dreampos/domain/posting/posting_registry.dart';
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';
import 'stock_shadow_fixtures.dart';

const _doc = '00000000-0000-4000-8000-0000000ee001';

Effect _ledger(String kind, {Object? sub}) => Effect(
    journal: EffectJournal.customer, docType: DocTypes.returns, docId: _doc, kind: kind, lineRef: 0, sub: sub);

void main() {
  group('PostingPlan.duplicateKeys', () {
    test('two effects with one key and two events with one id are reported; caches are not', () {
      final plan = PostingPlan(steps: [
        EffectStep(_ledger(CustomerLedgerKinds.bonusAdjust)),
        EffectStep(_ledger(CustomerLedgerKinds.bonusAdjust)),
        EffectStep(_ledger(cacheKind)),
        EffectStep(_ledger(cacheKind)),
      ], events: [
        DomainEvent(EventNames.stockMoved, docType: DocTypes.returns, docId: _doc),
        DomainEvent(EventNames.stockMoved, docType: DocTypes.returns, docId: _doc),
      ]);
      expect(plan.duplicateKeys(), hasLength(2));
    });

    test('a bonus refund and its claw-back of one return have distinct keys', () {
      final plan = PostingPlan(steps: [
        EffectStep(_ledger(CustomerLedgerKinds.bonusRefund)),
        EffectStep(_ledger(CustomerLedgerKinds.bonusClawback)),
      ]);
      expect(plan.duplicateKeys(), isEmpty);
    });
  });

  group('event ids of a document and of its void / reversal are disjoint', () {
    late AppDatabase db;
    late List<DomainEvent> delivered;
    setUp(() async {
      db = memoryDb();
      await seedStock(db);
      delivered = [];
      PostingRegistry.of(db).bus.subscribe(delivered.add);
    });
    tearDown(() => db.close());

    void expectDisjoint(List<DomainEvent> a, List<DomainEvent> b) {
      expect(a.map((e) => e.name), contains(EventNames.stockMoved));
      expect(b.map((e) => e.name), contains(EventNames.stockMoved));
      expect(a.map((e) => e.id).toSet().intersection(b.map((e) => e.id).toSet()), isEmpty);
      // The posting keeps the MM §7.1 formula (no step).
      expect(a.every((e) => e.step == null), isTrue);
      expect(b.every((e) => e.step == DomainEvent.reversalStep), isTrue);
    }

    test('sale and its void', () async {
      final res = await SaleService(db).checkout(sale([line(milk, 1, 1000)], [PaymentInput('cash', 1000)]));
      final posted = List.of(delivered);
      delivered.clear();
      await SaleService(db).voidSale(res.sale.id, userId: ownerId, reason: 'ошибка', shiftId: shiftOpen);
      expectDisjoint(posted, delivered);
    });

    test('goods receipt and its reversal', () async {
      final r = await ReceiptService(db)
          .post(lines: const [ReceiptLineInput(productId: bread, qty: 3, unitCost: 260)], supplierId: supA, userId: ownerId);
      final posted = List.of(delivered);
      delivered.clear();
      await ReceiptService(db).reverse(r.id, reason: 'ошибка', userId: ownerId);
      expectDisjoint(posted, delivered);
    });
  });
}
