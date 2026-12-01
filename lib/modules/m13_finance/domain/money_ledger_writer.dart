// M13 MoneyLedger: the writer of the money journal (DB §5.5.6; FINANCIAL_LOGIC
// ПР-ФЛ-01, ПР-ФЛ-02; MM §5.1 step 4; E5 G6).
//
// One `money_movements` row per effect, its id the effect key (DB §1.9), and
// the `finance_accounts.balance` cache in the same posting transaction. A
// key that already exists is `effect_done` (two registers posting one
// effect write one row; a repeat never doubles the money). A mirror
// (`void.<kind>`) writes the exact negation of its original row.
//
// Until E5 G9b the cash account of a register has neither its opening
// balance nor the money of sales (E5_SCHEMA_FREEZE Р-37): the writer does not
// refuse a negative balance yet (`insufficient_funds`); the drawer check of
// 1.x stays in the posters (X/Z formula of v7).
import '../../../core/registries/error_codes.g.dart';
import '../../../domain/errors.dart';
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/effects.dart';
import '../../../domain/posting/v8_ports.dart';
import '../../../l10n/l10n.dart';
import '../data/finance_store.dart';

/// Builds money effects for posters (data contract of [MoneyLedgerWriter]).
abstract final class MoneyEffects {
  /// One movement of [amount] (signed, in the account's currency) on
  /// [accountId] (DB §5.5.6). [effectDate] / [businessDate]: the moment and
  /// the business day of the source document step.
  static Effect move({
    required String docType,
    required String docId,
    required String kind,
    required Object lineRef,
    required String accountId,
    required int amount,
    required String currency,
    required String cfArticle,
    required DateTime effectDate,
    required String businessDate,
    String? branchId,
    String? glAccountId,
    String counterpartyType = 'none',
    String? counterpartyId,
    String? shiftId,
    String? registerId,
    String? userId,
    String? note,
    int rateE9 = 1000000000,
    int? amountBase,
  }) =>
      Effect(
        journal: EffectJournal.money,
        docType: docType,
        docId: docId,
        kind: kind,
        lineRef: lineRef,
        idPolicy: const EffectKeyRowId(),
        data: {
          'accountId': accountId,
          'amount': amount,
          'currency': currency,
          'cfArticle': cfArticle,
          'effectDate': effectDate,
          'businessDate': businessDate,
          'branchId': branchId,
          'glAccountId': glAccountId,
          'counterpartyType': counterpartyType,
          'counterpartyId': counterpartyId,
          'shiftId': shiftId,
          'registerId': registerId,
          'userId': userId,
          'note': note,
          'rateE9': rateE9,
          'amountBase': amountBase ?? amount,
        },
      );

  /// The mirror (`void.<kind>`) of [original] at [effectDate]: the writer
  /// negates the stored row.
  static Effect mirror(Effect original, {required DateTime effectDate, required String businessDate, String? userId}) =>
      original.mirror(data: {
        'effectDate': effectDate,
        'businessDate': businessDate,
        'userId': userId,
      });
}

/// The writer of [EffectJournal.money] (registered by lib/app/posting_setup.dart).
final class MoneyLedgerWriter implements MoneyLedger {
  const MoneyLedgerWriter();

  @override
  EffectJournal get journal => EffectJournal.money;

  @override
  Future<void> apply(Effect e, PostingRun run) async {
    final store = FinanceStore(run.db);
    final id = run.rowIdOf(e);
    if (await store.movementExists(id)) {
      throw BusinessException(L.current.errEffectDoneElsewhere, code: ErrorCodes.effectDone);
    }
    final d = e.data;
    if (e.isMirror) {
      final original = await store.movement(Effect(
        journal: e.journal,
        docType: e.docType,
        docId: e.docId,
        kind: mirrorBase(e.kind),
        lineRef: e.lineRef,
        sub: e.sub,
      ).key);
      if (original == null) throw StateError('$e: no original money movement to mirror');
      await store.insertMovement(
        id: id,
        docType: e.docType,
        docId: e.docId,
        lineNo: e.lineRef is int ? e.lineRef as int : null,
        kind: e.kind,
        accountId: original['account_id']! as String,
        amount: -(original['amount']! as int),
        currency: original['currency_code']! as String,
        rateE9: original['rate_e9']! as int,
        amountBase: -(original['amount_base']! as int),
        cfArticle: original['cf_article']! as String,
        effectDate: d['effectDate']! as DateTime,
        businessDate: d['businessDate']! as String,
        branchId: original['branch_id'] as String?,
        glAccountId: original['gl_account_id'] as String?,
        counterpartyType: original['counterparty_type']! as String,
        counterpartyId: original['counterparty_id'] as String?,
        shiftId: original['shift_id'] as String?,
        registerId: original['register_id'] as String?,
        userId: d['userId'] as String?,
        note: null,
      );
      return;
    }
    await store.insertMovement(
      id: id,
      docType: e.docType,
      docId: e.docId,
      lineNo: e.lineRef is int ? e.lineRef as int : null,
      kind: e.kind,
      accountId: d['accountId']! as String,
      amount: d['amount']! as int,
      currency: d['currency']! as String,
      rateE9: d['rateE9']! as int,
      amountBase: d['amountBase']! as int,
      cfArticle: d['cfArticle']! as String,
      effectDate: d['effectDate']! as DateTime,
      businessDate: d['businessDate']! as String,
      branchId: d['branchId'] as String?,
      glAccountId: d['glAccountId'] as String?,
      counterpartyType: d['counterpartyType']! as String,
      counterpartyId: d['counterpartyId'] as String?,
      shiftId: d['shiftId'] as String?,
      registerId: d['registerId'] as String?,
      userId: d['userId'] as String?,
      note: d['note'] as String?,
    );
  }
}

/// The base kind of a mirror `void.<kind>`.
String mirrorBase(String kind) => kind.startsWith('void.') ? kind.substring(5) : kind;
