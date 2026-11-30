// Sale void through the posting engine (plan_engine §12.3, §4.1
// «voidInShift»; doc_type `sales`). Part of sale_service.dart.
//
// The mirror effects come from the stored rows of the sale: each item goes
// back to stock (v7 keeps the current cost price, OQ-E4-03; v8 `void.stock`
// at the item's unit cost), debt and bonus payments go back to the customer
// (v7: one `debt_adjust` row, written even when it is 0, and a `bonus_adjust`
// row when the bonus changes), gift card payments go back to their cards.
// The writes keep today's order ([PlanOrder.asWritten]) and columns (no
// `updated_at` on items, ledger rows and customer caches). Repeating a void
// is refused by the status check (`errVoidOnlyWithoutReturns`, OQ-E4-10).
part of 'sale_service.dart';

/// A void command.
final class VoidCommand {
  const VoidCommand({required this.saleId, required this.userId, required this.reason, this.shiftId});
  final String saleId;
  final String userId;
  final String reason;
  final String? shiftId;
}

/// What [VoidPoster.load] read and checked.
final class VoidState {
  const VoidState(this.sale, this.items, this.payments, this.customer, this.at);
  final Sale sale;
  final List<SaleItem> items;
  final List<SalePayment> payments;
  final Customer? customer;

  /// Clock of the status write (`sales.updated_at`).
  final DateTime at;
}

final class VoidPoster extends DocumentPoster<VoidCommand, VoidState, void> {
  const VoidPoster();

  @override
  String get docType => DocTypes.sales;

  @override
  Future<GuardRequirement> requirement(VoidCommand cmd, PostingRun run) async {
    final sale = await (run.db.select(run.db.sales)..where((s) => s.id.equals(cmd.saleId))).getSingle();
    return GuardRequirement(
        docType: DocTypes.sales,
        docId: cmd.saleId,
        permissions: [
          PermissionNeed(PermKeys.posVoid, values: {'max_amount': sale.total}),
        ]);
  }

  @override
  Future<VoidState> load(VoidCommand cmd, PostingRun run) async {
    final db = run.db;
    final sale = await (db.select(db.sales)..where((s) => s.id.equals(cmd.saleId))).getSingle();
    if (sale.status != 'completed') {
      throw BusinessException(L.current.errVoidOnlyWithoutReturns);
    }
    if (sale.shiftId != null && sale.shiftId != cmd.shiftId) {
      throw BusinessException(L.current.errSaleOtherShift);
    }
    final items = await (db.select(db.saleItems)..where((i) => i.saleId.equals(cmd.saleId))).get();
    final payments = await (db.select(db.salePayments)..where((p) => p.saleId.equals(cmd.saleId))).get();
    final customer = sale.customerId == null
        ? null
        : await (db.select(db.customers)..where((t) => t.id.equals(sale.customerId!))).getSingle();
    return VoidState(sale, items, payments, customer, DateTime.now());
  }

  @override
  PostingPlan plan(VoidCommand cmd, VoidState s, Map<String, int> numbers, PostingRun run) {
    final sale = s.sale;
    final saleId = sale.id;
    final steps = <Object>[
      for (var i = 0; i < s.items.length; i++) ...[
        StockEffects.move(
          docType: DocTypes.sales,
          docId: saleId,
          kind: mirrorOf(StockEffectKinds.stock),
          lineRef: i + 1,
          productId: s.items[i].productId,
          delta: s.items[i].qty,
          type: 'return',
          refType: 'void',
          refId: saleId,
          userId: cmd.userId,
          reason: cmd.reason,
        ),
        RowWrite('sale_items', s.items[i].id,
            op: RowOp.update, phase: PlanPhase.lines, values: SaleItemsCompanion(returnedQty: Value(s.items[i].qty))),
      ],
      ..._customerSteps(cmd, s),
      for (var i = 0; i < s.payments.length; i++)
        if (s.payments[i].method == 'gift_card' && s.payments[i].reference != null)
          GiftCardEffects.restore(
            docType: DocTypes.sales,
            docId: saleId,
            lineRef: i + 1,
            giftCardId: s.payments[i].giftCardId,
            code: s.payments[i].reference!,
            amount: s.payments[i].amount,
          ),
      RowWrite('sales', saleId,
          op: RowOp.update,
          phase: PlanPhase.status,
          values: SalesCompanion(
              status: const Value('voided'),
              voidReason: Value(cmd.reason),
              refundedTotal: Value(sale.total),
              updatedAt: Value(s.at))),
      AuditRecord(AuditCodes.saleVoid, userId: cmd.userId, entity: 'sale', entityId: saleId, details: cmd.reason),
    ];
    return PostingPlan(order: PlanOrder.asWritten, steps: steps.map(planStep).toList(), events: [
      // The void step of the sale: its events carry the reversal step, so
      // `stock.moved` does not share the sale's event id (OQ-E4-42).
      DomainEvent(EventNames.saleVoided, docType: DocTypes.sales, docId: saleId, payload: {'total': sale.total},
          step: DomainEvent.reversalStep),
      DomainEvent(EventNames.stockMoved, docType: DocTypes.sales, docId: saleId, step: DomainEvent.reversalStep),
      if (s.payments.any((p) => p.method == 'gift_card' && p.reference != null))
        DomainEvent(EventNames.giftCardRestored,
            docType: DocTypes.sales, docId: saleId, step: DomainEvent.reversalStep),
    ]);
  }

  /// Debt and bonus back from the payments, the earned bonus taken back
  /// (never below 0), then the caches.
  List<Effect> _customerSteps(VoidCommand cmd, VoidState s) {
    final c = s.customer;
    if (c == null) return const [];
    final sale = s.sale;
    var debt = c.debtBalance;
    var bonus = c.bonusBalance;
    for (final p in s.payments) {
      if (p.method == 'debt') debt -= p.amount;
      if (p.method == 'bonus') bonus += p.amount;
    }
    bonus = max(0, bonus - sale.bonusEarned);
    final note = 'Аннулирование чека №${docNo(sale.number, sale.deviceCode)}';
    Effect ledger(String kind, int amount, int after) => CustomerEffects.ledger(
          docType: DocTypes.sales,
          docId: sale.id,
          kind: kind,
          row: CustomerLedgerCompanion(
            // id: given by the writer (RowIdPolicy)
            customerId: Value(c.id),
            kind: Value(kind),
            amount: Value(amount),
            balanceAfter: Value(after),
            refType: const Value('void'),
            refId: Value(sale.id),
            userId: Value(cmd.userId),
            note: Value(note),
          ),
        );
    return [
      ledger(CustomerLedgerKinds.debtAdjust, debt - c.debtBalance, debt),
      // Bonus change of the void is a ledger row too, so bonusBalance ==
      // Σ bonus ledger amounts (D-025; before v5 it was cache-only).
      if (bonus != c.bonusBalance) ledger(CustomerLedgerKinds.bonusAdjust, bonus - c.bonusBalance, bonus),
      CustomerEffects.caches(
        docType: DocTypes.sales,
        docId: sale.id,
        customerId: c.id,
        values: CustomersCompanion(
            debtBalance: Value(debt),
            bonusBalance: Value(bonus),
            totalSpent: Value(max(0, c.totalSpent - sale.total)),
            visits: Value(max(0, c.visits - 1))),
      ),
    ];
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) => _writeSaleRow(run.db, row);

  @override
  Future<void> result(VoidCommand cmd, VoidState state, PostingPlan plan, PostingRun run) async {}
}
