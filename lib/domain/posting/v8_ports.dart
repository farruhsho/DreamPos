// Writers and stores of schema v8 (build.posting_ek, DEVELOPMENT_ROADMAP
// §5.3). Schema v7 has none of their tables, so on v7 they are interfaces
// only — no fake tables (plan_engine §6.1, §10); E5 implements them module
// by module. PostingRegistry refuses to
// register a writer of a v8 journal without the flag, and the flag refuses
// to run on a database below v8 (flags.dart).
import 'effects.dart';
import 'event_outbox.dart';
import 'posting_registry.dart';

/// M13 MoneyService (FIN §1.3): `money_movements` (sale.pay, refund.pay,
/// gift_sale.pay, cash.pay_in 1/2, shift.close_diff …) and the balance cache
/// of the account. Implemented by `MoneyLedgerWriter`
/// (lib/modules/m13_finance/domain/money_ledger_writer.dart, E5 G6).
abstract interface class MoneyLedger implements EffectWriter {}

/// M11 gift card ledger (`gift_card_ledger`: issue, redeem, void.issue).
// TODO(E5): implement over gift_card_ledger; v7 keeps the balance cache.
abstract interface class GiftCardLedger implements EffectWriter {}

/// M15 GlPostingService (FIN §3.3): replaces the GL rows of a document from
/// its effects when the device has `gl_enabled = 1`.
// TODO(E5): implement with the GL rule registry (lib/core/registries/gl_rules.g.dart).
abstract interface class GlPostingService {
  Future<void> repost(String docType, String docId, List<Effect> effects);
}

/// M03 `approval_consumptions`: the grant consumption row in the posting
/// transaction (UR §6.2). Implemented by `DbApprovalConsumptionStore`
/// (lib/modules/m03_access/domain/approval_service.dart, E5 G2a).
abstract interface class ApprovalConsumptionStore {
  Future<void> consume(String approvalRequestId, {required String docType, required String docId});
}

/// M22 persistent outbox (`outbox_events`, MM §7.1): the event row in the
/// posting transaction and a dispatcher with retries.
// TODO(E5): implement over outbox_events; v7 dispatches in memory.
abstract interface class OutboxStore {
  Future<void> append(List<DomainEvent> events);
}
