import 'package:drift/drift.dart';

import '../../../l10n/l10n.dart';
import '../../../core/db/database.dart';
import '../../../domain/errors.dart';
import '../../../core/registries/audit_codes.g.dart';
import '../../../core/registries/effect_kinds.g.dart' show DocTypes;
import '../../../core/registries/permission_catalog.g.dart';
import '../../../domain/posting/command_context.dart';
import '../../../core/events/event_names.dart';
import '../../../domain/posting/audit_writer.dart';
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/effects.dart';
import '../../../domain/posting/event_outbox.dart';
import '../../../domain/posting/posting_guard.dart';
import '../../../domain/posting/posting_plan.dart';
import '../../../domain/posting/reversal.dart';
import '../../../core/registries/effect_kinds.g.dart' show CustomerLedgerKinds;
import '../../m03_access/domain/permission_guard.dart';
import 'customer_ledger_writer.dart';

class CustomerService {
  CustomerService(this.db, {PermissionGuard? guard}) : guard = guard ?? PermissionGuard.forDb(db);
  final AppDatabase db;
  final PermissionGuard guard;

  /// Customer pays off debt. Cash payments are counted in the shift's cash.
  Future<void> payDebt({
    required String customerId,
    required int amount,
    required String method,
    required String userId,
    String? shiftId,
    String? note,
    CommandContext? ctx,
  }) async {
    if (amount <= 0) throw BusinessException(L.current.errAmountMustBePositive);
    await PostingEngine(db).post(
        const DebtPaymentPoster(),
        DebtPaymentCommand(
            customerId: customerId, amount: amount, method: method, userId: userId, shiftId: shiftId, note: note),
        commandContext(ctx, userId));
  }

  /// Manual bonus correction (`loyalty.bonus.adjust`; UI: `Perm.managePromotions`).
  Future<void> adjustBonus({
    required String customerId,
    required int delta,
    required String userId,
    required String reason,
    CommandContext? ctx,
  }) async {
    if (delta == 0) return;
    await PostingEngine(db).post(
        const BonusAdjustPoster(),
        BonusAdjustCommand(customerId: customerId, delta: delta, userId: userId, reason: reason),
        commandContext(ctx, userId));
  }
}

/// A manual bonus correction (`delta` ≠ 0 checked by
/// [CustomerService.adjustBonus]).
final class BonusAdjustCommand {
  const BonusAdjustCommand({required this.customerId, required this.delta, required this.userId, required this.reason});
  final String customerId;
  final int delta;
  final String userId;
  final String reason;
}

/// What [BonusAdjustPoster.load] read: the customer and the id of the
/// correction (its ledger row).
final class BonusAdjustState {
  const BonusAdjustState(this.customer, this.adjustmentId);
  final Customer customer;
  final String adjustmentId;
}

/// A manual bonus correction (plan_engine §12.5; v8 doc type
/// `customer_adjustments`). v7 has no header: the document is its single
/// `bonus_adjust` ledger row, whose id is the command id when the UI passes
/// one (a repeat finds it), then the bonus cache and the `bonus.adjust`
/// audit row — today's writes in today's order.
final class BonusAdjustPoster extends DocumentPoster<BonusAdjustCommand, BonusAdjustState, bool> {
  const BonusAdjustPoster();

  @override
  String get docType => DocTypes.customerAdjustments;

  @override
  Future<bool?> findExisting(BonusAdjustCommand cmd, PostingRun run) async {
    final id = run.ctx.commandId;
    if (id == null) return null;
    final db = run.db;
    final row = await (db.select(db.customerLedger)..where((l) => l.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    if (row.kind != CustomerLedgerKinds.bonusAdjust ||
        row.customerId != cmd.customerId ||
        row.amount != cmd.delta ||
        row.userId != cmd.userId) {
      throw alreadyPostedByOther();
    }
    return true;
  }

  @override
  Future<GuardRequirement> requirement(BonusAdjustCommand cmd, PostingRun run) async => GuardRequirement(
      docType: DocTypes.customerAdjustments,
      docId: cmd.customerId,
      permissions: [
        PermissionNeed(PermKeys.loyaltyBonusAdjust, values: {'max_amount': cmd.delta.abs()})
      ]);

  @override
  Future<BonusAdjustState> load(BonusAdjustCommand cmd, PostingRun run) async {
    final db = run.db;
    final c = await (db.select(db.customers)..where((t) => t.id.equals(cmd.customerId))).getSingle();
    if (c.bonusBalance + cmd.delta < 0) throw BusinessException(L.current.errBonusNegative);
    return BonusAdjustState(c, run.ctx.commandId ?? newId());
  }

  @override
  PostingPlan plan(BonusAdjustCommand cmd, BonusAdjustState s, Map<String, int> numbers, PostingRun run) {
    final after = s.customer.bonusBalance + cmd.delta;
    final docId = s.adjustmentId;
    return PostingPlan(order: PlanOrder.asWritten, steps: [
      CustomerEffects.ledger(
        docType: DocTypes.customerAdjustments,
        docId: docId,
        kind: CustomerLedgerKinds.bonusAdjust,
        idPolicy: run.ctx.commandId == null ? const RandomRowId() : const CommandRowId(),
        row: CustomerLedgerCompanion.insert(
          id: docId,
          customerId: cmd.customerId,
          kind: CustomerLedgerKinds.bonusAdjust,
          amount: cmd.delta,
          balanceAfter: after,
          userId: Value(cmd.userId),
          note: Value(cmd.reason),
        ),
      ),
      CustomerEffects.caches(
        docType: DocTypes.customerAdjustments,
        docId: docId,
        customerId: cmd.customerId,
        markDirty: true,
        values: CustomersCompanion(bonusBalance: Value(after), updatedAt: Value(DateTime.now())),
      ),
      AuditRecord(AuditCodes.bonusAdjust,
          userId: cmd.userId, entity: 'customer', entityId: cmd.customerId, details: '${cmd.delta}; ${cmd.reason}'),
    ].map(planStep).toList());
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) async =>
      throw StateError('$row: a v7 bonus correction has no document rows');

  @override
  Future<bool> result(BonusAdjustCommand cmd, BonusAdjustState state, PostingPlan plan, PostingRun run) async => true;
}

/// A debt payment command (`amount` > 0 checked by [CustomerService.payDebt]).
final class DebtPaymentCommand {
  const DebtPaymentCommand(
      {required this.customerId, required this.amount, required this.method, required this.userId, this.shiftId, this.note});
  final String customerId;
  final int amount;
  final String method;
  final String userId;
  final String? shiftId;
  final String? note;
}

/// What [DebtPaymentPoster.load] read: the customer and the id of the
/// payment (its ledger row).
final class DebtPaymentState {
  const DebtPaymentState(this.customer, this.paymentId);
  final Customer customer;
  final String paymentId;
}

/// A customer pays off debt (plan_engine §12.4). v7 has no
/// `customer_payments` header: the document is its single `debt_payment`
/// ledger row, whose id is the command id when the UI passes one (a repeat
/// finds it, plan_engine §7), then the debt cache and the `debt.payment`
/// audit row — today's writes in today's order.
final class DebtPaymentPoster extends DocumentPoster<DebtPaymentCommand, DebtPaymentState, bool> {
  const DebtPaymentPoster();

  @override
  String get docType => DocTypes.customerPayments;

  @override
  Future<bool?> findExisting(DebtPaymentCommand cmd, PostingRun run) async {
    final id = run.ctx.commandId;
    if (id == null) return null;
    final db = run.db;
    final row = await (db.select(db.customerLedger)..where((l) => l.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    if (row.kind != CustomerLedgerKinds.debtPayment || row.customerId != cmd.customerId || row.userId != cmd.userId) {
      throw alreadyPostedByOther();
    }
    return true;
  }

  @override
  Future<GuardRequirement> requirement(DebtPaymentCommand cmd, PostingRun run) async => GuardRequirement(
      docType: DocTypes.customerPayments,
      docId: cmd.customerId,
      permissions: const [PermissionNeed(PermKeys.debtsPaymentAccept)]);

  @override
  Future<DebtPaymentState> load(DebtPaymentCommand cmd, PostingRun run) async {
    final db = run.db;
    final c = await (db.select(db.customers)..where((t) => t.id.equals(cmd.customerId))).getSingle();
    if (c.debtBalance <= 0) throw BusinessException(L.current.errNoDebt);
    if (cmd.amount > c.debtBalance) {
      throw BusinessException(L.current.errAmountExceedsDebt);
    }
    if (cmd.method == 'cash') {
      if (cmd.shiftId == null) throw BusinessException(L.current.errOpenShiftForCash);
    }
    return DebtPaymentState(c, run.ctx.commandId ?? newId());
  }

  @override
  PostingPlan plan(DebtPaymentCommand cmd, DebtPaymentState s, Map<String, int> numbers, PostingRun run) {
    final after = s.customer.debtBalance - cmd.amount;
    final docId = s.paymentId;
    return PostingPlan(order: PlanOrder.asWritten, steps: [
      CustomerEffects.ledger(
        docType: DocTypes.customerPayments,
        docId: docId,
        kind: CustomerLedgerKinds.debtPayment,
        // The command id when the UI passes one (a repeat finds the row).
        idPolicy: run.ctx.commandId == null ? const RandomRowId() : const CommandRowId(),
        row: CustomerLedgerCompanion.insert(
          id: docId,
          customerId: cmd.customerId,
          kind: CustomerLedgerKinds.debtPayment,
          amount: -cmd.amount,
          balanceAfter: after,
          userId: Value(cmd.userId),
          shiftId: Value(cmd.shiftId),
          paymentMethod: Value(cmd.method),
          note: Value(cmd.note),
        ),
      ),
      CustomerEffects.caches(
        docType: DocTypes.customerPayments,
        docId: docId,
        customerId: cmd.customerId,
        markDirty: true,
        values: CustomersCompanion(debtBalance: Value(after), updatedAt: Value(DateTime.now())),
      ),
      AuditRecord(AuditCodes.debtPayment,
          userId: cmd.userId, entity: 'customer', entityId: cmd.customerId, details: '${cmd.amount} ${cmd.method}'),
    ].map(planStep).toList(), events: [
      DomainEvent(EventNames.debtPaid,
          docType: DocTypes.customerPayments, docId: docId, payload: {'amount': cmd.amount}),
    ]);
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) async =>
      throw StateError('$row: a v7 debt payment has no document rows');

  @override
  Future<bool> result(DebtPaymentCommand cmd, DebtPaymentState state, PostingPlan plan, PostingRun run) async => true;
}
