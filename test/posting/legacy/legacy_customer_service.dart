// Frozen copy of the pre-engine CustomerService (payDebt, adjustBonus) (plan_engine §13.1): the legacy side
// of the Э4 shadow comparison. Source: lib/modules/m12_credit/domain/customer_service.dart at commit 39bd065,
// sha256 bd2f6325dfadb6a5e560a0612f275ce68d8571ce8c336571c53e8ba3a533cfff. Only the class is copied (renamed LegacyCustomerService); the shared
// request/result types come from lib. Bodies are byte-identical.
// TODO(E5): delete with the shadow mode (last Э4 commit records golden dumps).
import 'package:drift/drift.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart' show DocTypes;
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';

class LegacyCustomerService {
  LegacyCustomerService(this.db, {PermissionGuard? guard}) : guard = guard ?? PermissionGuard.forDb(db);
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
    final cx = commandContext(ctx, userId);
    await guard.transaction(() async {
      await guard.require(cx, PermKeys.debtsPaymentAccept, docType: DocTypes.customerPayments, docId: customerId);
      final c = await (db.select(db.customers)..where((t) => t.id.equals(customerId))).getSingle();
      if (c.debtBalance <= 0) throw BusinessException(L.current.errNoDebt);
      if (amount > c.debtBalance) {
        throw BusinessException(L.current.errAmountExceedsDebt);
      }
      if (method == 'cash') {
        if (shiftId == null) throw BusinessException(L.current.errOpenShiftForCash);
      }
      final after = c.debtBalance - amount;
      final ledgerId = newId();
      await db.into(db.customerLedger).insert(CustomerLedgerCompanion.insert(
            id: ledgerId,
            customerId: customerId,
            kind: 'debt_payment',
            amount: -amount,
            balanceAfter: after,
            userId: Value(userId),
            shiftId: Value(shiftId),
            paymentMethod: Value(method),
            note: Value(note),
          ));
      await (db.update(db.customers)..where((t) => t.id.equals(customerId))).write(
          CustomersCompanion(debtBalance: Value(after), updatedAt: Value(DateTime.now())));
      await db.markDirty('customers', customerId);
      await db.markDirty('customer_ledger', ledgerId);
      await db.audit(AuditCodes.debtPayment, userId: userId, entity: 'customer', entityId: customerId,
          details: '$amount $method');
    });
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
    final cx = commandContext(ctx, userId);
    await guard.transaction(() async {
      await guard.require(cx, PermKeys.loyaltyBonusAdjust,
          values: {'max_amount': delta.abs()}, docType: DocTypes.customerAdjustments, docId: customerId);
      final c = await (db.select(db.customers)..where((t) => t.id.equals(customerId))).getSingle();
      final after = c.bonusBalance + delta;
      if (after < 0) throw BusinessException(L.current.errBonusNegative);
      final ledgerId = newId();
      await db.into(db.customerLedger).insert(CustomerLedgerCompanion.insert(
            id: ledgerId,
            customerId: customerId,
            kind: 'bonus_adjust',
            amount: delta,
            balanceAfter: after,
            userId: Value(userId),
            note: Value(reason),
          ));
      await (db.update(db.customers)..where((t) => t.id.equals(customerId)))
          .write(CustomersCompanion(bonusBalance: Value(after), updatedAt: Value(DateTime.now())));
      await db.markDirty('customers', customerId);
      await db.markDirty('customer_ledger', ledgerId);
      await db.audit(AuditCodes.bonusAdjust, userId: userId, entity: 'customer', entityId: customerId,
          details: '$delta; $reason');
    });
  }
}
