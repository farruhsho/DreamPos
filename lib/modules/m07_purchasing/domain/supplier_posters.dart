// Supplier payment, its cancel and the manual balance correction through the
// posting engine (plan_engine §12.10; doc types `supplier_payments`,
// `supplier_adjustments`). Part of supplier_service.dart: the
// service keeps the checks that run before the transaction (amount, method,
// reason, the cash shift id); the posters keep the checks inside it in
// today's order and the writes in today's order ([PlanOrder.asWritten]).
//
// The payment id is the command id when the caller passes one (a repeat
// returns the posted payment, plan_engine §7).
//
// E5 G6 (DB §5.5.6, §8.3 step 12): the payment writes its money effect
// `supplier.pay` (−) on its account (cash: the cash account of the shift's
// register; card, transfer: the bank of the organization) with the shift of
// a cash payment; the cancel writes `supplier.pay_cancel` (+) with the SAME
// shift and account, so the pair cancels out inside the shift of the
// payment (X/Z of v7 leaves a cancelled payment out of that shift). The cancel keeps its status
// refusal on a repeat (OQ-E4-10) and the legacy `payment_cancel` effect id of
// its ledger row (DB §1.8 p.4: v3–v7 reversals stay in place).
part of 'supplier_service.dart';

/// A supplier payment command (validated by [SupplierLedgerService.pay]).
final class SupplierPaymentCommand {
  const SupplierPaymentCommand({
    required this.supplierId,
    required this.amount,
    required this.method,
    this.shiftId,
    this.userId,
    this.orderId,
    this.note,
    this.allowOverpay = false,
  });
  final String supplierId;
  final int amount;
  final String method;
  final String? shiftId;
  final String? userId;
  final String? orderId;
  final String? note;
  final bool allowOverpay;
}

/// What [SupplierPaymentPoster.load] read and checked.
final class SupplierPaymentState {
  const SupplierPaymentState(this.paymentId, this.supplier, this.order, this.at, this.doc, this.deviceCode,
      {required this.accountId, required this.shift});
  final String paymentId;
  final Supplier supplier;
  final PurchaseOrder? order;

  /// Branch, register and currency of the document (set H, E5 G5).
  final DocContext doc;
  final String? deviceCode;

  /// Clock of the order update (`purchase_orders.updated_at`).
  final DateTime at;

  /// The money account of the payment and the shift of a cash payment.
  final String accountId;
  final Shift? shift;
}

final class SupplierPaymentPoster extends DocumentPoster<SupplierPaymentCommand, SupplierPaymentState, String> {
  const SupplierPaymentPoster();

  @override
  String get docType => DocTypes.supplierPayments;

  /// A repeat (same command id = payment id) returns the payment id; the id
  /// of another payment (supplier, amount or author) is `already_posted`.
  @override
  Future<String?> findExisting(SupplierPaymentCommand cmd, PostingRun run) async {
    final id = run.ctx.commandId;
    if (id == null) return null;
    final db = run.db;
    final p = await (db.select(db.supplierPayments)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (p == null) return null;
    if (p.supplierId != cmd.supplierId || p.amount != cmd.amount || p.userId != cmd.userId) {
      throw alreadyPostedByOther();
    }
    return p.id;
  }

  /// `purchasing.payment`, and for cash `cash.in_out` (UR §3.26: cash
  /// leaves the drawer) — both first in the transaction, as before. A cash
  /// payment without an open shift is refused first, as before, but only
  /// after [findExisting]: a repeat of a posted payment is not refused once
  /// its shift is closed (CANON §22 #3, I-3).
  @override
  Future<GuardRequirement> requirement(SupplierPaymentCommand cmd, PostingRun run) async {
    if (cmd.method == 'cash' && cmd.shiftId == null) {
      throw BusinessException(L.current.errOpenShiftForCashPayout, code: LegacyErrorCodes.shift);
    }
    return GuardRequirement(docType: DocTypes.supplierPayments, docId: cmd.supplierId, permissions: [
      PermissionNeed(PermKeys.purchasingPayment, values: {'max_amount': cmd.amount}),
      if (cmd.method == 'cash') PermissionNeed(PermKeys.cashInOut, values: {'max_payout': cmd.amount}),
    ]);
  }

  @override
  Future<SupplierPaymentState> load(SupplierPaymentCommand cmd, PostingRun run) async {
    final db = run.db;
    final s = await (db.select(db.suppliers)..where((t) => t.id.equals(cmd.supplierId))).getSingleOrNull();
    if (s == null || s.deletedAt != null) throw BusinessException(L.current.errSupplierNotFound);
    if (cmd.amount > s.balance && !cmd.allowOverpay) {
      throw BusinessException(
        L.current.errOverpaySupplier(Money.format(math.max(0, s.balance))),
        code: ErrorCodes.overpay,
      );
    }
    PurchaseOrder? order;
    if (cmd.orderId != null) {
      order = await (db.select(db.purchaseOrders)..where((t) => t.id.equals(cmd.orderId!))).getSingleOrNull();
      if (order == null || order.supplierId != cmd.supplierId) {
        throw BusinessException(L.current.errOrderOtherSupplier);
      }
      if (order.status == 'cancelled') {
        throw BusinessException(L.current.errOrderCancelled(docNo(order.number, order.deviceCode)));
      }
    }
    Shift? shift;
    if (cmd.shiftId != null && cmd.method == 'cash') {
      shift = await (db.select(db.shifts)..where((t) => t.id.equals(cmd.shiftId!))).getSingleOrNull();
      if (shift == null || shift.status != 'open') throw BusinessException(L.current.errShiftClosedOpenShift);
    }
    final doc = await docContextOf(DriftLegacySql(db), userId: cmd.userId);
    final accountId = shift != null
        ? shift.cashAccountId
        : await FinanceStore(db).accountOfMethod('transfer', registerId: null, branchId: doc.branchId);
    return SupplierPaymentState(run.ctx.commandId ?? newId(), s, order, _wholeSeconds(DateTime.now()), doc,
        await db.deviceCode(),
        accountId: accountId, shift: shift);
  }

  /// The number of the payment (DB §3.5.9: counter `supplier_payment`, E5 G5).
  @override
  Future<Map<String, int>> allocateNumbers(
          SupplierPaymentCommand cmd, SupplierPaymentState state, PostingRun run) async =>
      {'supplier_payment': await run.db.nextNumber('supplier_payment')};

  /// Payment row → supplier ledger `payment` (−amount) → order `paid` →
  /// audit, as before.
  @override
  PostingPlan plan(SupplierPaymentCommand cmd, SupplierPaymentState s, Map<String, int> numbers, PostingRun run) {
    final id = s.paymentId;
    final cleanNote = _clean(cmd.note);
    final after = s.supplier.balance - cmd.amount;
    final order = s.order;
    return PostingPlan(order: PlanOrder.asWritten, steps: [
      RowWrite('supplier_payments', id,
          values: SupplierPaymentsCompanion.insert(
            id: id,
            supplierId: cmd.supplierId,
            amount: cmd.amount,
            method: Value(cmd.method),
            orderId: Value(cmd.orderId),
            shiftId: Value(cmd.method == 'cash' ? cmd.shiftId : null),
            userId: Value(cmd.userId),
            note: Value(cleanNote),
            number: Value(numbers['supplier_payment']),
            deviceCode: Value(s.deviceCode),
            registerId: Value(s.doc.registerId),
            branchId: Value(s.doc.branchId),
            docDate: Value(s.at),
            businessDate: Value(s.doc.businessDate(s.at)),
            postedBy: Value(s.doc.user),
            status: const Value(SupplierPaymentStatus.posted),
            currencyCode: Value(s.supplier.currencyCode ?? s.doc.currency),
            rateE9: const Value(kBaseRateE9),
            amountBase: Value(cmd.amount),
            accountId: Value(s.accountId),
            createdAt: Value(s.at),
            updatedAt: Value(s.at),
          )),
      if (run.registry.hasWriter(EffectJournal.money))
        MoneyEffects.move(
          docType: DocTypes.supplierPayments,
          docId: id,
          kind: MoneyEffectKinds.supplierPay,
          lineRef: 1,
          accountId: s.accountId,
          amount: -cmd.amount,
          currency: s.supplier.currencyCode ?? s.doc.currency,
          cfArticle: cfSupplierPayments,
          effectDate: s.at,
          businessDate: s.doc.businessDate(s.at),
          branchId: s.doc.branchId,
          glAccountId: FinanceStore(run.db).gl(glSuppliers),
          counterpartyType: 'supplier',
          counterpartyId: cmd.supplierId,
          shiftId: s.shift?.id,
          registerId: s.shift?.registerId,
          userId: cmd.userId,
        ),
      SupplierEffects.post(
        docType: DocTypes.supplierPayments,
        docId: id,
        supplierId: cmd.supplierId,
        v7Kind: SupplierLedgerKind.payment,
        amount: -cmd.amount,
        userId: cmd.userId,
        note: cleanNote,
      ),
      if (order != null)
        RowWrite('purchase_orders', order.id,
            op: RowOp.update,
            phase: PlanPhase.status,
            values: PurchaseOrdersCompanion(paid: Value(order.paid + cmd.amount), updatedAt: Value(s.at))),
      AuditRecord(
        AuditCodes.supplierPayment,
        userId: cmd.userId,
        entity: 'supplier',
        entityId: cmd.supplierId,
        details: '${cmd.amount}; ${cmd.method}; баланс ${s.supplier.balance} → $after',
      ),
    ].map(planStep).toList(), events: [
      DomainEvent(EventNames.supplierPaymentPosted,
          docType: DocTypes.supplierPayments, docId: id, payload: {'amount': cmd.amount}),
    ]);
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) => _writePaymentRow(run.db, row);

  @override
  Future<String> result(SupplierPaymentCommand cmd, SupplierPaymentState s, PostingPlan plan, PostingRun run) async =>
      s.paymentId;
}

/// A payment cancel command (reason trimmed and non-empty).
final class SupplierPaymentCancelCommand {
  const SupplierPaymentCancelCommand({required this.paymentId, required this.reason, this.userId});
  final String paymentId;
  final String reason;
  final String? userId;
}

/// What [SupplierPaymentCancelPoster.load] read and checked.
final class SupplierPaymentCancelState {
  const SupplierPaymentCancelState(this.payment, this.supplier, this.order, this.at,
      {required this.accountId, required this.shift, required this.doc});
  final SupplierPayment payment;

  /// The supplier as the ledger row will find it (null: the ledger refuses).
  final Supplier? supplier;
  final PurchaseOrder? order;
  final DateTime at;

  /// The account and the (existing) shift of the payment: the cancel moves
  /// the money back there (DB §8.3 step 12).
  final String accountId;
  final Shift? shift;
  final DocContext doc;
}

final class SupplierPaymentCancelPoster
    extends DocumentPoster<SupplierPaymentCancelCommand, SupplierPaymentCancelState, bool> {
  SupplierPaymentCancelPoster(this.svc);
  final SupplierLedgerService svc;

  PermissionGuard get guard => svc.guard;

  @override
  String get docType => DocTypes.supplierPayments;

  @override
  Future<GuardRequirement> requirement(SupplierPaymentCancelCommand cmd, PostingRun run) async => GuardRequirement(
      docType: DocTypes.supplierPayments,
      docId: cmd.paymentId,
      permissions: const [PermissionNeed(PermKeys.purchasingPaymentCancel)]);

  /// The payment, then (for cash, UR §3.26: the cash goes back into the
  /// drawer) `cash.in_out`, the status and the shift of this register — in
  /// today's order.
  @override
  Future<SupplierPaymentCancelState> load(SupplierPaymentCancelCommand cmd, PostingRun run) async {
    final db = run.db;
    final p = await (db.select(db.supplierPayments)..where((t) => t.id.equals(cmd.paymentId))).getSingleOrNull();
    if (p == null || p.deletedAt != null) throw BusinessException(L.current.errPaymentNotFound);
    if (p.method == 'cash') {
      await guard.require(run.ctx, PermKeys.cashInOut, docType: DocTypes.supplierPayments, docId: cmd.paymentId);
    }
    if (p.cancelledAt != null) throw BusinessException(L.current.errPaymentAlreadyCancelled);
    if (p.method == 'cash') {
      final sh = p.shiftId == null
          ? null
          : await (db.select(db.shifts)..where((t) => t.id.equals(p.shiftId!))).getSingleOrNull();
      if (sh == null || sh.status != 'open') {
        throw BusinessException(L.current.errPaymentShiftClosed);
      }
      // Same rule as ShiftService.currentShift: with a device code only
      // shifts with this code (or kept as own after a code change) are
      // this register's; without sync every shift is.
      final code = await db.deviceCode();
      if (code != null &&
          sh.deviceCode != code &&
          !AppDatabase.parseOwnShifts(await db.getSetting(AppDatabase.ownShiftsSettingKey)).contains(sh.id)) {
        throw BusinessException(L.current.errPaymentOtherRegisterShift);
      }
    }
    final supplier = await (db.select(db.suppliers)..where((t) => t.id.equals(p.supplierId))).getSingleOrNull();
    final order = p.orderId == null
        ? null
        : await (db.select(db.purchaseOrders)..where((t) => t.id.equals(p.orderId!))).getSingleOrNull();
    final shift = p.shiftId == null
        ? null
        : await (db.select(db.shifts)..where((t) => t.id.equals(p.shiftId!))).getSingleOrNull();
    final doc = await docContextOf(DriftLegacySql(db), userId: cmd.userId);
    final accountId = p.accountId ??
        (p.method == 'cash' && shift != null
            ? shift.cashAccountId
            : await FinanceStore(db).accountOfMethod('transfer', registerId: null, branchId: doc.branchId));
    return SupplierPaymentCancelState(p, supplier, order, _wholeSeconds(DateTime.now()),
        accountId: accountId, shift: shift, doc: doc);
  }

  /// Payment marked cancelled → ledger `payment_cancel` (+amount, legacy id)
  /// → order `paid` (never below 0) → audit, as before.
  @override
  PostingPlan plan(
      SupplierPaymentCancelCommand cmd, SupplierPaymentCancelState s, Map<String, int> numbers, PostingRun run) {
    final p = s.payment;
    final why = cmd.reason;
    final after = (s.supplier?.balance ?? 0) + p.amount;
    final order = s.order;
    return PostingPlan(order: PlanOrder.asWritten, steps: [
      RowWrite('supplier_payments', p.id,
          op: RowOp.update,
          phase: PlanPhase.status,
          values: SupplierPaymentsCompanion(
              cancelledAt: Value(s.at),
              cancelReason: Value(why),
              cancelledBy: Value(cmd.userId),
              status: const Value(SupplierPaymentStatus.cancelled),
              updatedAt: Value(s.at))),
      SupplierEffects.post(
        docType: DocTypes.supplierPayments,
        docId: p.id,
        supplierId: p.supplierId,
        v7Kind: SupplierLedgerKind.paymentCancel,
        amount: p.amount,
        userId: cmd.userId,
        note: why,
        mirror: true,
        // The same id on every register: a payment cancelled on two
        // registers offline restores the balance once.
        idPolicy: LegacyRowId(LegacyEffectKinds.paymentCancel, p.id),
      ),
      if (run.registry.hasWriter(EffectJournal.money))
        MoneyEffects.move(
          docType: DocTypes.supplierPayments,
          docId: p.id,
          kind: MoneyEffectKinds.supplierPayCancel,
          lineRef: 1,
          accountId: s.accountId,
          amount: p.amount,
          currency: p.currencyCode ?? s.doc.currency,
          cfArticle: cfSupplierPayments,
          effectDate: s.at,
          businessDate: s.doc.businessDate(s.at),
          branchId: p.branchId ?? s.doc.branchId,
          glAccountId: FinanceStore(run.db).gl(glSuppliers),
          counterpartyType: 'supplier',
          counterpartyId: p.supplierId,
          shiftId: s.shift?.id,
          registerId: s.shift?.registerId,
          userId: cmd.userId,
        ),
      if (order != null)
        RowWrite('purchase_orders', order.id,
            op: RowOp.update,
            phase: PlanPhase.status,
            values: PurchaseOrdersCompanion(paid: Value(math.max(0, order.paid - p.amount)), updatedAt: Value(s.at))),
      AuditRecord(
        AuditCodes.supplierPaymentCancel,
        userId: cmd.userId,
        entity: 'supplier',
        entityId: p.supplierId,
        details: 'оплата ${p.id}; ${p.amount}; ${p.method}; баланс → $after; $why',
      ),
    ].map(planStep).toList(), events: [
      DomainEvent(EventNames.supplierPaymentCancelled,
          docType: DocTypes.supplierPayments, docId: p.id, payload: {'amount': p.amount}),
    ]);
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) => _writePaymentRow(run.db, row);

  @override
  Future<bool> result(
          SupplierPaymentCancelCommand cmd, SupplierPaymentCancelState state, PostingPlan plan, PostingRun run) async =>
      true;
}

/// A manual supplier balance correction (amount ≠ 0, reason trimmed and
/// non-empty).
final class SupplierAdjustCommand {
  const SupplierAdjustCommand({required this.supplierId, required this.amount, required this.reason, this.userId});
  final String supplierId;
  final int amount;
  final String reason;
  final String? userId;
}

/// The correction: one ledger `adjustment` row and its audit row; the
/// result is the new balance. v7 has no `supplier_adjustments` header: the
/// document is its ledger row, whose id is the command id when the caller
/// passes one (a repeat returns the balance it left).
final class SupplierAdjustPoster extends DocumentPoster<SupplierAdjustCommand, Supplier, int> {
  const SupplierAdjustPoster();

  @override
  String get docType => DocTypes.supplierAdjustments;

  @override
  Future<int?> findExisting(SupplierAdjustCommand cmd, PostingRun run) async {
    final id = run.ctx.commandId;
    if (id == null) return null;
    final db = run.db;
    final row = await (db.select(db.supplierLedger)..where((l) => l.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    if (row.kind != SupplierLedgerKind.adjustment ||
        row.supplierId != cmd.supplierId ||
        row.amount != cmd.amount ||
        row.userId != cmd.userId) {
      throw alreadyPostedByOther();
    }
    return row.balanceAfter;
  }

  @override
  Future<GuardRequirement> requirement(SupplierAdjustCommand cmd, PostingRun run) async => GuardRequirement(
      docType: DocTypes.supplierAdjustments,
      docId: cmd.supplierId,
      permissions: const [PermissionNeed(PermKeys.purchasingLedgerAdjust)]);

  @override
  Future<Supplier> load(SupplierAdjustCommand cmd, PostingRun run) async {
    final db = run.db;
    final s = await (db.select(db.suppliers)..where((t) => t.id.equals(cmd.supplierId))).getSingleOrNull();
    if (s == null || s.deletedAt != null) throw BusinessException(L.current.errSupplierNotFound);
    return s;
  }

  @override
  PostingPlan plan(SupplierAdjustCommand cmd, Supplier s, Map<String, int> numbers, PostingRun run) {
    final after = s.balance + cmd.amount;
    // v7 has no correction header (`supplier_adjustments` stays empty in
    // E5): the ledger row is the document; its id is the command id when
    // the caller passes one (a repeat finds it), else the key of a new one.
    final docId = run.ctx.commandId ?? newId();
    return PostingPlan(order: PlanOrder.asWritten, steps: [
      SupplierEffects.post(
        docType: DocTypes.supplierAdjustments,
        docId: docId,
        supplierId: cmd.supplierId,
        v7Kind: SupplierLedgerKind.adjustment,
        amount: cmd.amount,
        userId: cmd.userId,
        note: cmd.reason,
        idPolicy: run.ctx.commandId == null ? const EffectKeyRowId() : const CommandRowId(),
      ),
      AuditRecord(
        AuditCodes.supplierAdjust,
        userId: cmd.userId,
        entity: 'supplier',
        entityId: cmd.supplierId,
        details: '${cmd.amount}; баланс ${s.balance} → $after; ${cmd.reason}',
      ),
    ].map(planStep).toList());
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) async =>
      throw StateError('$row: a v7 supplier correction has no document rows');

  @override
  Future<int> result(SupplierAdjustCommand cmd, Supplier s, PostingPlan plan, PostingRun run) async =>
      s.balance + cmd.amount;
}

DateTime _wholeSeconds(DateTime t) => DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch ~/ 1000 * 1000);

/// The rows of a supplier payment document: the payment itself and the
/// `paid` cache of its purchase order.
Future<void> _writePaymentRow(AppDatabase db, RowWrite row) async {
  switch ((row.table, row.op)) {
    case ('supplier_payments', RowOp.insert):
      await db.into(db.supplierPayments).insert(row.values! as SupplierPaymentsCompanion);
      await db.markDirty('supplier_payments', row.id);
    case ('supplier_payments', RowOp.update):
      await (db.update(db.supplierPayments)..where((t) => t.id.equals(row.id)))
          .write(row.values! as SupplierPaymentsCompanion);
      await db.markDirty('supplier_payments', row.id);
    case ('purchase_orders', RowOp.update):
      await (db.update(db.purchaseOrders)..where((t) => t.id.equals(row.id)))
          .write(row.values! as PurchaseOrdersCompanion);
      await db.markDirty('purchase_orders', row.id);
    default:
      throw StateError('$row: not a row of a supplier payment');
  }
}
