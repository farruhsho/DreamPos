import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../../l10n/l10n.dart';
import '../../../core/db/database.dart';
import '../../../core/db/doc_context.dart';
import '../../../core/doc_number.dart';
import '../../../core/money.dart';
import '../../../domain/errors.dart';
import '../../../core/registries/audit_codes.g.dart';
import '../../../core/registries/effect_kinds.g.dart';
import '../../../core/registries/error_codes.g.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../../core/events/event_names.dart';
import '../../../domain/posting/audit_writer.dart';
import '../../../domain/posting/command_context.dart';
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/effects.dart';
import '../../../domain/posting/event_outbox.dart';
import '../../../domain/posting/posting_guard.dart';
import '../../../domain/posting/posting_plan.dart';
import '../../../domain/posting/reversal.dart';
import '../../m03_access/domain/permission_guard.dart';
import 'supplier_ledger_writer.dart';
import '../../m13_finance/data/finance_store.dart';
import '../../m13_finance/domain/money_ledger_writer.dart';

part 'supplier_posters.dart';

/// Supplier payment methods accepted by [SupplierLedgerService.pay].
const supplierPaymentMethods = <String>{'cash', 'card', 'transfer'};

/// Statuses of a supplier payment (DB §3.5.9; `cancelled` is sticky).
abstract final class SupplierPaymentStatus {
  static const posted = 'posted';
  static const cancelled = 'cancelled';
}

/// Supplier ledger kinds.
abstract final class SupplierLedgerKind {
  static const opening = 'opening';
  static const receipt = 'receipt';
  static const receiptReversal = 'receipt_reversal';
  static const payment = 'payment';
  static const paymentCancel = 'payment_cancel';
  static const adjustment = 'adjustment';
}

/// The only writer of `suppliers.balance` (D-021). Every change is appended
/// to `supplier_ledger` with the running balance; the cached balance always
/// equals Σ ledger amounts (D-025: with several registers `balanceAfter` is the
/// writing register's view, so "balance == last balanceAfter" is not kept).
class SupplierLedgerService {
  SupplierLedgerService(this.db, {PermissionGuard? guard}) : guard = guard ?? PermissionGuard.forDb(db);
  final AppDatabase db;
  final PermissionGuard guard;

  /// Applies a signed [amount] (positive = store owes the supplier more) and
  /// writes a ledger row in its v8 shape (DB §3.5.8: the document of the
  /// effect [docType]/[docId]/[lineNo], the supplier's currency, the base
  /// amount at the rate 10⁹ of 2.0, the effect and business dates). Runs in
  /// its own transaction which nests into the caller's. A port of the
  /// supplier journal writer of the posting engine
  /// (supplier_ledger_writer.dart), used by the commands below and by the
  /// goods receipt (no guard of its own: the calling command checked its key).
  /// Returns the new balance. [id] is the ledger row id (default: a new one;
  /// a one-time effect passes its key or `effectId`, D-025).
  Future<int> post({
    String? id,
    required String supplierId,
    required String kind,
    required int amount,
    required String docType,
    String? docId,
    int? lineNo,
    String? docLineId,
    String? dueDate,
    String? userId,
    String? note,
  }) {
    return db.transaction(() async {
      final s = await (db.select(db.suppliers)..where((t) => t.id.equals(supplierId))).getSingleOrNull();
      if (s == null) throw BusinessException(L.current.errSupplierNotFound);
      // A deleted supplier must keep balance 0 (deleteSupplier's invariant):
      // nothing can settle a balance hidden on it. Only the migration
      // `opening` back-fill may touch it.
      if (s.deletedAt != null && kind != SupplierLedgerKind.opening) {
        throw BusinessException(L.current.errSupplierDeleted(s.name));
      }
      if (id != null &&
          await (db.select(db.supplierLedger)..where((l) => l.id.equals(id))).getSingleOrNull() != null) {
        // A one-time effect pulled from another register before its
        // document header (see StockService.move).
        throw BusinessException(L.current.errEffectDoneElsewhere, code: ErrorCodes.effectDone);
      }
      final ctx = await docContextOf(DriftLegacySql(db));
      final after = s.balance + amount;
      final rowId = id ?? newId();
      // whole seconds, as every row of the file stores them
      final now = DateTime.fromMillisecondsSinceEpoch(DateTime.now().millisecondsSinceEpoch ~/ 1000 * 1000);
      await db.into(db.supplierLedger).insert(SupplierLedgerCompanion.insert(
            id: rowId,
            supplierId: supplierId,
            kind: kind,
            amount: amount,
            // 2.0: every document is in the base currency (rate 10⁹)
            currencyCode: s.currencyCode ?? ctx.currency,
            amountBase: amount,
            balanceAfter: after,
            dueDate: Value(dueDate),
            branchId: Value(ctx.branchId),
            docType: docType,
            docId: Value(docId),
            docLineId: Value(docLineId),
            lineNo: Value(lineNo),
            effectDate: now,
            businessDate: ctx.businessDate(now),
            userId: Value(userId),
            note: Value(note),
            createdAt: Value(now),
            updatedAt: Value(now),
          ));
      await (db.update(db.suppliers)..where((t) => t.id.equals(supplierId))).write(SuppliersCompanion(
          balance: Value(after), balanceBase: Value(s.balanceBase + amount), updatedAt: Value(DateTime.now())));
      await db.markDirty('suppliers', supplierId);
      await db.markDirty('supplier_ledger', rowId);
      return after;
    });
  }

  /// Records a payment to a supplier and decreases the balance
  /// ([SupplierPaymentPoster]). Cash payments require an open shift
  /// ([shiftId]); paying more than the balance requires [allowOverpay]
  /// (creates a prepayment / credit). Returns the payment id ([ctx] may carry
  /// the command id of the dialog: a repeat returns the posted payment).
  Future<String> pay({
    required String supplierId,
    required int amount,
    required String method,
    String? shiftId,
    String? userId,
    String? orderId,
    String? note,
    bool allowOverpay = false,
    CommandContext? ctx,
  }) async {
    if (amount <= 0) throw BusinessException(L.current.errPaymentMustBePositive);
    if (!supplierPaymentMethods.contains(method)) throw BusinessException(L.current.errUnknownPaymentMethod);
    // «Cash needs an open shift» is checked by the poster after its
    // «already posted?» probe: a repeat of a posted payment returns it even
    // when the shift has been closed since (CANON §22 #3, I-3).
    return PostingEngine(db).post(
        const SupplierPaymentPoster(),
        SupplierPaymentCommand(
            supplierId: supplierId,
            amount: amount,
            method: method,
            shiftId: shiftId,
            userId: userId,
            orderId: orderId,
            note: note,
            allowOverpay: allowOverpay),
        commandContext(ctx, userId));
  }

  /// Cancels a payment ([SupplierPaymentCancelPoster]): the payment row is
  /// kept (marked cancelled) and a `payment_cancel` entry restores the
  /// balance. A cash payment can only be cancelled while its shift is still
  /// open and belongs to this register (with sync other registers' open
  /// shifts are here too, D-025: the cash would go back into THAT drawer).
  /// The `payment_cancel` row has the same id on every register, so a
  /// payment cancelled on two registers offline restores the balance once.
  Future<void> cancelPayment(String paymentId, {required String reason, String? userId, CommandContext? ctx}) async {
    final why = reason.trim();
    if (why.isEmpty) throw BusinessException(L.current.errCancelReasonRequired);
    final c = commandContext(ctx, userId);
    await PostingEngine(db).post(SupplierPaymentCancelPoster(this),
        SupplierPaymentCancelCommand(paymentId: paymentId, reason: why, userId: userId), c);
  }

  /// Manual balance correction ([SupplierAdjustPoster]; owner/admin, UI
  /// gates it with `Perm.manageSettings`). Returns the new balance.
  Future<int> adjust(String supplierId, int amount,
      {required String reason, String? userId, CommandContext? ctx}) async {
    if (amount == 0) throw BusinessException(L.current.errAdjustmentZero);
    final why = reason.trim();
    if (why.isEmpty) throw BusinessException(L.current.errAdjustmentReasonRequired);
    final c = commandContext(ctx, userId);
    return PostingEngine(db).post(const SupplierAdjustPoster(),
        SupplierAdjustCommand(supplierId: supplierId, amount: amount, reason: why, userId: userId), c);
  }
}

String? _clean(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
