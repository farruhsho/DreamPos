// Writer of the gift card journal (MM §5.1 step 4, journal `loyalty`; v7:
// the `gift_cards` row and its balance/status cache — v7 has no
// gift_card_ledger, TODO(E5) GiftCardLedger in lib/domain/posting/v8_ports.dart).
// The one place where documents of M08 and M11 write gift cards.
import 'package:drift/drift.dart';

import '../../../core/db/database.dart';
import '../../../core/registries/effect_kinds.g.dart';
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/effects.dart';
import '../../../domain/posting/posting_registry.dart';

/// Builds gift card effects for posters (data contract of [GiftCardWriter]).
abstract final class GiftCardEffects {
  /// A new card ([row] carries its id): the certificate a gift card sale
  /// issues.
  static Effect issue({required String docType, required String docId, required GiftCardsCompanion row}) => Effect(
        journal: EffectJournal.loyalty,
        docType: docType,
        docId: docId,
        kind: GiftCardLedgerKinds.issue,
        lineRef: 0,
        data: {'row': row},
      );

  /// A payment of a sale by the card [giftCardId]: [values] is the balance
  /// and status the sale computed.
  static Effect redeem({
    required String docType,
    required String docId,
    required Object lineRef,
    required String giftCardId,
    required GiftCardsCompanion values,
  }) =>
      Effect(
        journal: EffectJournal.loyalty,
        docType: docType,
        docId: docId,
        kind: GiftCardLedgerKinds.redeem,
        lineRef: lineRef,
        data: {'giftCardId': giftCardId, 'values': values},
      );

  /// The mirror of a redemption when its sale is voided: [amount] goes back
  /// to the card found by [giftCardId] (or by [code] for payments stored
  /// before v6), under the rule of `SyncAggregates` (D-025) — evaluated at
  /// apply time from the card row.
  static Effect restore({
    required String docType,
    required String docId,
    required Object lineRef,
    required String? giftCardId,
    required String code,
    required int amount,
  }) =>
      Effect(
        journal: EffectJournal.loyalty,
        docType: docType,
        docId: docId,
        kind: mirrorOfRedeem,
        lineRef: lineRef,
        data: {'giftCardId': giftCardId, 'code': code, 'amount': amount},
      );

  /// The mirror of [issue] when the gift card sale is voided: [values]
  /// blocks the card with balance 0.
  static Effect revoke({
    required String docType,
    required String docId,
    required String giftCardId,
    required GiftCardsCompanion values,
  }) =>
      Effect(
        journal: EffectJournal.loyalty,
        docType: docType,
        docId: docId,
        kind: mirrorOfIssue,
        lineRef: 0,
        data: {'giftCardId': giftCardId, 'values': values},
      );

  static const String mirrorOfRedeem = '${EffectKeyFormat.mirrorPrefix}${GiftCardLedgerKinds.redeem}';
  static const String mirrorOfIssue = '${EffectKeyFormat.mirrorPrefix}${GiftCardLedgerKinds.issue}';
}

final class GiftCardWriter implements EffectWriter {
  const GiftCardWriter();

  @override
  EffectJournal get journal => EffectJournal.loyalty;

  @override
  Future<void> apply(Effect e, PostingRun run) async {
    final db = run.db;
    switch (e.kind) {
      case GiftCardLedgerKinds.issue:
        final row = e.data['row']! as GiftCardsCompanion;
        await db.into(db.giftCards).insert(row);
        await db.markDirty('gift_cards', row.id.value);
      case GiftCardLedgerKinds.redeem:
        await _write(db, e.data['giftCardId']! as String, e.data['values']! as GiftCardsCompanion);
      case GiftCardEffects.mirrorOfIssue:
        final id = e.data['giftCardId']! as String;
        await _write(db, id, e.data['values']! as GiftCardsCompanion);
        await db.markDirty('gift_cards', id);
      case GiftCardEffects.mirrorOfRedeem:
        await _restore(db, e.data['giftCardId'] as String?, e.data['code']! as String, e.data['amount']! as int);
      default:
        throw StateError('$e: not a gift card effect');
    }
  }

  Future<void> _write(AppDatabase db, String id, GiftCardsCompanion values) =>
      (db.update(db.giftCards)..where((g) => g.id.equals(id))).write(values);

  Future<void> _restore(AppDatabase db, String? giftCardId, String code, int amount) async {
    // By id: the code can change after a sync collision (D-025).
    final g = await (db.select(db.giftCards)
          ..where((t) => giftCardId != null ? t.id.equals(giftCardId) : t.code.equals(code)))
        .getSingleOrNull();
    if (g == null) return;
    // Same rule as SyncAggregates (D-025): a card whose own sale was voided
    // (possibly on another register) has balance 0 and stays blocked; a
    // blocked or expired card keeps its status (the owner's block is not
    // undone); otherwise the status follows the balance, which after offline
    // double spending can still be ≤ 0 («used»).
    final giftSaleVoided = await (db.select(db.giftCardSales)
          ..where((s) => s.giftCardId.equals(g.id) & s.status.equals('voided') & s.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull();
    final refunded = giftSaleVoided != null ? 0 : g.balance + amount;
    final status = giftSaleVoided != null
        ? 'blocked'
        : (g.status == 'active' || g.status == 'used')
            ? (refunded <= 0 ? 'used' : 'active')
            : g.status;
    await _write(db, g.id, GiftCardsCompanion(balance: Value(refunded), status: Value(status)));
  }
}
