import 'package:drift/drift.dart';

import '../../../l10n/l10n.dart';
import '../../../core/db/database.dart';
import '../../../domain/errors.dart';
import '../../../core/registries/audit_codes.g.dart';
import '../../../core/registries/effect_kinds.g.dart' show DocTypes;
import '../../../core/registries/permission_catalog.g.dart';
import '../../../domain/posting/command_context.dart';
import '../../m03_access/domain/permission_guard.dart';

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
