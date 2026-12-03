// M13 finance data (DB §5.5; E5 G6): the money journal rows with the
// balance cache of their account, and the lookups of the seeded accounts
// (lib/core/db/finance_seed.dart) the posters of M07 / M14 need.
import 'package:drift/drift.dart';

import '../../../core/db/database.dart';
import '../../../core/db/finance_seed.dart';

/// GL codes of the cash operations without a counter account (DB §5.2.3):
/// owner contributions / drawings.
const glOwnerContribution = '3200';
const glOwnerDraw = '3300';

/// GL account of the supplier side of a payment (DB §5.6.1).
const glSuppliers = '2110';

/// Cash-flow articles of the money movements written by M07 / M14 (DB
/// §5.5.13).
const cfInternalTransfer = 'internal_transfer';
const cfOwnerContribution = 'owner_contribution';
const cfOtherExpense = 'other_expense';
const cfSupplierPayments = 'supplier_payments';

final class FinanceStore {
  FinanceStore(this.db);
  final AppDatabase db;

  /// True when the money journal has the row [id].
  Future<bool> movementExists(String id) async =>
      (await db.customSelect('SELECT 1 FROM money_movements WHERE id = ?', variables: [Variable.withString(id)]).get())
          .isNotEmpty;

  /// The money movement [id] as a column map (null when absent).
  Future<Map<String, Object?>?> movement(String id) async {
    final r = await db.customSelect('SELECT * FROM money_movements WHERE id = ?', variables: [Variable.withString(id)]).get();
    return r.isEmpty ? null : r.first.data;
  }

  /// Inserts one journal row and moves the balance cache of its account by
  /// [amount] (DB §5.5.3: `balance` = Σ `amount`).
  Future<void> insertMovement({
    required String id,
    required String docType,
    required String? docId,
    required int? lineNo,
    required String kind,
    required String accountId,
    required int amount,
    required String currency,
    required int rateE9,
    required int amountBase,
    required String cfArticle,
    required DateTime effectDate,
    required String businessDate,
    required String? branchId,
    required String? glAccountId,
    required String counterpartyType,
    required String? counterpartyId,
    required String? shiftId,
    required String? registerId,
    required String? userId,
    required String? note,
  }) async {
    final at = effectDate.millisecondsSinceEpoch ~/ 1000;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await db.customStatement(
        'INSERT INTO money_movements (id, created_at, updated_at, doc_type, doc_id, line_no, effect_date, business_date, '
        'account_id, branch_id, kind, amount, currency_code, rate_e9, amount_base, cf_article, gl_account_id, '
        'counterparty_type, counterparty_id, shift_id, register_id, user_id, note) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '
        '(SELECT id FROM users WHERE id = ?), ?)',
        [
          id, now, now, docType, docId, lineNo, at, businessDate, accountId, branchId, kind, amount, currency, rateE9, //
          amountBase, cfArticle, glAccountId, counterpartyType, counterpartyId, shiftId, registerId, userId, note,
        ]);
    await db.customStatement(
        'UPDATE finance_accounts SET balance = balance + ? WHERE id = ?', [amount, accountId]);
    db.notifyUpdates({
      TableUpdate.onTable(db.moneyMovements, kind: UpdateKind.insert),
      TableUpdate.onTable(db.financeAccounts, kind: UpdateKind.update),
    });
  }

  /// The primary cash account of a register (DB §5.5.3), created with its
  /// deterministic id when missing.
  Future<String> registerCashAccount(String registerId) =>
      ensureRegisterCashAccount(DriftLegacySql(db), registerId, ts: DateTime.now().millisecondsSinceEpoch ~/ 1000);

  /// The account a payment of [method] goes to (DB §8.3 steps 9, 12): cash
  /// → the cash account of [registerId]; card → the clearing of [branchId];
  /// transfer and anything else → the bank of the organization.
  Future<String> accountOfMethod(String method, {required String? registerId, required String? branchId}) async {
    if (method == 'cash' && registerId != null) return registerCashAccount(registerId);
    if (method == 'card' && branchId != null) {
      final pma = await db.customSelect(
          'SELECT account_id FROM payment_method_accounts WHERE payment_method_id = ? AND branch_id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(FinanceIds.paymentMethod('card')), Variable.withString(branchId)]).get();
      if (pma.isNotEmpty) return pma.first.data['account_id']! as String;
      return FinanceIds.clearing(branchId);
    }
    final bank = await db.customSelect(
        "SELECT id FROM finance_accounts WHERE type = 'bank' AND deleted_at IS NULL ORDER BY is_active DESC, sort_order, "
        'created_at, id LIMIT 1').get();
    if (bank.isNotEmpty) return bank.first.data['id']! as String;
    throw StateError('the organization has no bank account');
  }

  /// The safe of [branchId] (DB §8.3 step 3).
  String safeOf(String branchId) => FinanceIds.safe(branchId);

  /// The GL account id of [code].
  String gl(String code) => FinanceIds.glAccount(code);

  /// The cash-flow article of the GL account [code] (DB §5.6.1).
  Future<String?> cfOf(String code) async {
    final r = await db.customSelect('SELECT cf_article FROM gl_accounts WHERE id = ?',
        variables: [Variable.withString(FinanceIds.glAccount(code))]).get();
    return r.isEmpty ? null : r.first.data['cf_article'] as String?;
  }
}
