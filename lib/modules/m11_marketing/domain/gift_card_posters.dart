// Gift card sale and its void through the posting engine (plan_engine
// §12.6, §12.7; doc_type `gift_card_sales`). Part of gift_card_service.dart:
// the service keeps the checks that run before the transaction (code,
// nominal, expiry, shift id, payments, change); the posters keep the checks
// inside it in today's order and the writes in today's order
// ([PlanOrder.asWritten]).
part of 'gift_card_service.dart';

/// A gift card sale command (validated by [GiftCardService.sell]).
final class GiftSaleCommand {
  const GiftSaleCommand(
      {required this.request, required this.code, required this.now, required this.change, required this.note});
  final GiftCardSaleRequest request;

  /// Normalised certificate code.
  final String code;
  final DateTime now;
  final int change;
  final String? note;
}

/// What [GiftSalePoster.load] read and checked.
final class GiftSaleState {
  const GiftSaleState(this.shift, this.cardId, this.saleId, this.paymentIds, this.deviceCode);
  final Shift shift;
  final String cardId;
  final String saleId;
  final List<String> paymentIds;
  final String? deviceCode;
}

final class GiftSalePoster extends DocumentPoster<GiftSaleCommand, GiftSaleState, GiftSaleResult> {
  GiftSalePoster(this.svc);
  final GiftCardService svc;

  @override
  String get docType => DocTypes.giftCardSales;

  /// A repeat (same command id = gift card sale id) returns the posted sale;
  /// the id of another cashier's sale is `already_posted`.
  @override
  Future<GiftSaleResult?> findExisting(GiftSaleCommand cmd, PostingRun run) async {
    final id = run.ctx.commandId;
    if (id == null) return null;
    final db = run.db;
    final sale = await (db.select(db.giftCardSales)..where((s) => s.id.equals(id))).getSingleOrNull();
    if (sale == null) return null;
    if (sale.cashierId != cmd.request.cashierId) throw alreadyPostedByOther();
    final card = await (db.select(db.giftCards)..where((g) => g.id.equals(sale.giftCardId))).getSingle();
    return GiftSaleResult(saleId: sale.id, number: sale.number, giftCard: card, changeDue: sale.changeDue);
  }

  @override
  Future<GuardRequirement> requirement(GiftSaleCommand cmd, PostingRun run) async => GuardRequirement(
      docType: DocTypes.giftCardSales,
      permissions: [
        PermissionNeed(PermKeys.giftCardsSell, values: {'max_nominal': cmd.request.amount}),
      ]);

  @override
  Future<GiftSaleState> load(GiftSaleCommand cmd, PostingRun run) async {
    final db = run.db;
    final r = cmd.request;
    final shift = await (db.select(db.shifts)..where((s) => s.id.equals(r.shiftId!))).getSingleOrNull();
    if (shift == null || shift.status != 'open') {
      throw BusinessException(L.current.errOpenShiftToSellGift);
    }
    final taken = await (db.select(db.giftCards)..where((g) => g.code.equals(cmd.code))).get();
    if (taken.isNotEmpty) throw BusinessException(L.current.errGiftCodeExists(cmd.code));
    if (r.customerId != null) {
      final c = await (db.select(db.customers)..where((c) => c.id.equals(r.customerId!))).getSingleOrNull();
      if (c == null || c.deletedAt != null) throw BusinessException(L.current.commonCustomerNotFound);
    }
    return GiftSaleState(shift, newId(), run.ctx.commandId ?? newId(), [for (final _ in r.payments) newId()],
        await db.deviceCode());
  }

  @override
  Future<Map<String, int>> allocateNumbers(GiftSaleCommand cmd, GiftSaleState state, PostingRun run) async =>
      {'gift_sale': await run.db.nextNumber('gift_sale')};

  @override
  PostingPlan plan(GiftSaleCommand cmd, GiftSaleState s, Map<String, int> numbers, PostingRun run) {
    final r = cmd.request;
    final now = cmd.now;
    final number = numbers['gift_sale']!;
    final steps = <Object>[
      GiftCardEffects.issue(
        docType: DocTypes.giftCardSales,
        docId: s.saleId,
        row: GiftCardsCompanion.insert(
          id: s.cardId,
          code: cmd.code,
          initialAmount: r.amount,
          balance: r.amount,
          expiresAt: Value(r.expiresAt),
          customerId: Value(r.customerId),
          soldSaleId: Value(s.saleId),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      ),
      RowWrite('gift_card_sales', s.saleId,
          values: GiftCardSalesCompanion.insert(
            id: s.saleId,
            number: number,
            deviceCode: Value(s.deviceCode),
            giftCardId: s.cardId,
            amount: r.amount,
            shiftId: Value(s.shift.id),
            registerId: Value(r.registerId ?? s.shift.registerId),
            cashierId: Value(r.cashierId),
            customerId: Value(r.customerId),
            changeDue: Value(cmd.change),
            note: Value(cmd.note),
            createdAt: Value(now),
            updatedAt: Value(now),
          )),
      for (var i = 0; i < r.payments.length; i++)
        RowWrite('gift_card_sale_payments', s.paymentIds[i],
            phase: PlanPhase.lines,
            values: GiftCardSalePaymentsCompanion.insert(
              id: s.paymentIds[i],
              saleId: s.saleId,
              method: r.payments[i].method,
              amount: r.payments[i].amount,
              reference: Value((r.payments[i].reference ?? '').trim().isEmpty ? null : r.payments[i].reference!.trim()),
              createdAt: Value(now),
              updatedAt: Value(now),
            )),
      AuditRecord(AuditCodes.giftCardSell,
          userId: r.cashierId,
          entity: 'gift_card_sale',
          entityId: s.saleId,
          details: '№$number; ${cmd.code}; ${r.amount}; '
              '${r.payments.map((p) => '${p.method}=${p.amount}').join(',')}'
              '${cmd.change > 0 ? '; change=${cmd.change}' : ''}'),
    ];
    return PostingPlan(order: PlanOrder.asWritten, steps: steps.map(planStep).toList(), events: [
      DomainEvent(EventNames.giftCardSold,
          docType: DocTypes.giftCardSales, docId: s.saleId, payload: {'amount': r.amount}),
    ]);
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) => _writeGiftSaleRow(run.db, row);

  @override
  Future<GiftSaleResult> result(GiftSaleCommand cmd, GiftSaleState s, PostingPlan plan, PostingRun run) async {
    final db = run.db;
    final sale = await (db.select(db.giftCardSales)..where((g) => g.id.equals(s.saleId))).getSingle();
    final card = await (db.select(db.giftCards)..where((g) => g.id.equals(s.cardId))).getSingle();
    return GiftSaleResult(saleId: s.saleId, number: sale.number, giftCard: card, changeDue: cmd.change);
  }
}

/// A gift card sale void command (validated by [GiftCardService.voidSale]).
final class GiftVoidCommand {
  const GiftVoidCommand(
      {required this.giftSaleId, required this.reason, required this.userId, required this.shiftId, required this.at});
  final String giftSaleId;

  /// Trimmed, non-empty.
  final String reason;
  final String userId;
  final String shiftId;
  final DateTime at;
}

/// What [GiftVoidPoster.load] read and checked.
final class GiftVoidState {
  const GiftVoidState(this.sale, this.card, this.refunds);
  final GiftCardSale sale;
  final GiftCard card;

  /// The payments of the sale by method: what goes back.
  final Map<String, int> refunds;
}

/// The void mirrors the issue: the card is blocked with balance 0 (kept, not
/// deleted); the money goes back by the original methods in the void's
/// shift (reports derive it from the payments, v8 `void.gift_sale.pay` with
/// `sub` = void shift). Repeating it is refused by the status check
/// (`errGiftSaleNumberVoided`, OQ-E4-10).
final class GiftVoidPoster extends DocumentPoster<GiftVoidCommand, GiftVoidState, void> {
  GiftVoidPoster(this.svc);
  final GiftCardService svc;

  @override
  String get docType => DocTypes.giftCardSales;

  @override
  Future<GuardRequirement> requirement(GiftVoidCommand cmd, PostingRun run) async => GuardRequirement(
      docType: DocTypes.giftCardSales,
      docId: cmd.giftSaleId,
      permissions: const [PermissionNeed(PermKeys.giftCardsVoidSale)]);

  @override
  Future<GiftVoidState> load(GiftVoidCommand cmd, PostingRun run) async {
    final db = run.db;
    final shift = await (db.select(db.shifts)..where((s) => s.id.equals(cmd.shiftId))).getSingleOrNull();
    if (shift == null || shift.status != 'open') {
      throw BusinessException(L.current.errOpenShiftToVoid);
    }
    final sale = await (db.select(db.giftCardSales)..where((s) => s.id.equals(cmd.giftSaleId))).getSingleOrNull();
    if (sale == null || sale.deletedAt != null) throw BusinessException(L.current.errDocumentNotFound);
    if (sale.status != GiftSaleStatus.completed) {
      throw BusinessException(L.current.errGiftSaleNumberVoided(docNo(sale.number, sale.deviceCode)));
    }
    final card = await (db.select(db.giftCards)..where((g) => g.id.equals(sale.giftCardId))).getSingle();
    if (await svc._isUsed(card)) {
      throw BusinessException(L.current.errGiftUsedCannotVoid);
    }
    return GiftVoidState(sale, card, await _byMethod(db, [sale.id]));
  }

  @override
  PostingPlan plan(GiftVoidCommand cmd, GiftVoidState s, Map<String, int> numbers, PostingRun run) {
    final sale = s.sale;
    final at = cmd.at;
    final steps = <Object>[
      RowWrite('gift_card_sales', sale.id,
          op: RowOp.update,
          phase: PlanPhase.status,
          values: GiftCardSalesCompanion(
            status: const Value(GiftSaleStatus.voided),
            voidedAt: Value(at),
            voidedBy: Value(cmd.userId),
            voidShiftId: Value(cmd.shiftId),
            voidReason: Value(cmd.reason),
            updatedAt: Value(at),
          )),
      GiftCardEffects.revoke(
        docType: DocTypes.giftCardSales,
        docId: sale.id,
        giftCardId: s.card.id,
        values: GiftCardsCompanion(status: const Value('blocked'), balance: const Value(0), updatedAt: Value(at)),
      ),
      AuditRecord(AuditCodes.giftCardVoidSale,
          userId: cmd.userId,
          entity: 'gift_card_sale',
          entityId: sale.id,
          details: '№${sale.number}; ${s.card.code}; ${sale.amount}; '
              '${s.refunds.entries.map((e) => '${e.key}=${e.value}').join(',')}; ${cmd.reason}'),
    ];
    return PostingPlan(order: PlanOrder.asWritten, steps: steps.map(planStep).toList(), events: [
      DomainEvent(EventNames.giftCardVoided,
          docType: DocTypes.giftCardSales, docId: sale.id, payload: {'amount': sale.amount}),
    ]);
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) => _writeGiftSaleRow(run.db, row);

  @override
  Future<void> result(GiftVoidCommand cmd, GiftVoidState state, PostingPlan plan, PostingRun run) async {}
}

/// Writes a row of a gift card sale document (M11 tables).
Future<void> _writeGiftSaleRow(AppDatabase db, RowWrite row) async {
  final v = row.values;
  switch ((row.table, row.op)) {
    case ('gift_card_sales', RowOp.insert):
      await db.into(db.giftCardSales).insert(v! as GiftCardSalesCompanion);
      await db.markDirty('gift_card_sales', row.id);
    case ('gift_card_sales', RowOp.update):
      await (db.update(db.giftCardSales)..where((s) => s.id.equals(row.id))).write(v! as GiftCardSalesCompanion);
      await db.markDirty('gift_card_sales', row.id);
    case ('gift_card_sale_payments', RowOp.insert):
      await db.into(db.giftCardSalePayments).insert(v! as GiftCardSalePaymentsCompanion);
      await db.markDirty('gift_card_sale_payments', row.id);
    default:
      throw StateError('$row: not a row of a gift card sale');
  }
}
