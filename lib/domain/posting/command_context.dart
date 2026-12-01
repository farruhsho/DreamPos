/// Who runs a command and in which context (SA §2.3, UR §11.2, MM §8.4).
///
/// Shared by every module: services receive a [CommandContext] (or build one
/// from their existing `userId` argument) and hand it to the [PostingGuard]
/// (lib/domain/posting/posting_guard.dart) before writing anything.
library;

/// The single branch of a v7 database (schema v7 has no `branches` table).
/// Every legacy role assignment covers it; the v8 resolver replaces it (E5).
const String kSingleBranchId = 'main';

/// UR §11.2 `ActorType` (the v7 subset).
enum ActorType {
  /// A signed-in person (every UI command).
  user,

  /// A system rule (UR §11.2 p.4) or a replay of facts that were already
  /// checked where they happened (sync apply, restore, demo seed).
  system,

  /// A command called without a user id (legacy `String? userId` arguments).
  /// Allowed and counted in E4 (OQ-P1), refused from E5.
  unattributed,
}

/// System rule codes. Only these may act as [ActorType.system].
abstract final class SystemRules {
  // UR §11.2 p.4(в): regulatory effects (rule consequences, no limits or
  // approvals). None of them runs on v7.
  static const String bonusExpiry = 'bonus_expiry';
  static const String giftCardExpiry = 'gift_card_expiry';
  static const String installmentPenalty = 'installment_penalty';
  static const String costTrueup = 'cost_trueup';
  static const String glLateMove = 'gl_late_move';
  static const String parkedCartExpiry = 'parked_cart_expiry';

  /// UR §11.2 p.4(в) table.
  static const Set<String> regulatory = {
    bonusExpiry,
    giftCardExpiry,
    installmentPenalty,
    costTrueup,
    glLateMove,
    parkedCartExpiry,
  };

  // Replays of facts that were checked on the register where they happened
  // (MM §8.3: the guard is not consulted when synchronisation applies rows).
  // On v7 none of them calls a service (sync apply and restore write rows /
  // swap the file, the demo seed inserts rows), so these codes only make the
  // rule explicit for the E5 move onto services.
  static const String syncReplay = 'sync_replay';
  static const String backupRestore = 'backup_restore';
  static const String demoSeed = 'demo_seed';

  static const Set<String> replay = {syncReplay, backupRestore, demoSeed};
}

/// UR §11.2 `Actor` (v7 subset: no device, session or support fields yet).
final class Actor {
  const Actor.user(String this.userId)
      : type = ActorType.user,
        ruleCode = null;
  const Actor.system(String this.ruleCode)
      : type = ActorType.system,
        userId = null;
  const Actor.unattributed()
      : type = ActorType.unattributed,
        userId = null,
        ruleCode = null;

  /// The actor of a legacy `String? userId` argument.
  factory Actor.of(String? userId) =>
      userId == null ? const Actor.unattributed() : Actor.user(userId);

  final ActorType type;

  /// Set for [ActorType.user].
  final String? userId;

  /// Set for [ActorType.system].
  final String? ruleCode;

  @override
  String toString() => switch (type) {
        ActorType.user => 'user:$userId',
        ActorType.system => 'system:$ruleCode',
        ActorType.unattributed => 'unattributed',
      };
}

/// Context of one command (SA §2.3).
final class CommandContext {
  const CommandContext(
    this.actor, {
    this.branchId = kSingleBranchId,
    this.registerId,
    this.now,
    this.approvalIds = const [],
    this.commandId,
  });

  /// Context of a legacy call that only passes a user id.
  factory CommandContext.of(String? userId, {String? registerId, DateTime? now, String? commandId}) =>
      CommandContext(Actor.of(userId), registerId: registerId, now: now, commandId: commandId);

  /// Context of a system rule or replay.
  factory CommandContext.system(String ruleCode, {DateTime? now}) =>
      CommandContext(Actor.system(ruleCode), now: now);

  final Actor actor;
  final String branchId;
  final String? registerId;

  /// Test clock; null = now.
  final DateTime? now;

  /// Ids of approval grants issued for this command (UR §6.2; v7: in-memory
  /// grants of M03 `ApprovalService.verifyOnSite`). A command may consume
  /// several grants, one per basis (RET-08).
  final List<String> approvalIds;

  /// Id of the command (SA §2.3, ПР-104): created by the UI before the first
  /// press and kept across retries. For a create-and-post command it is the
  /// id of the document, so a repeat finds the posted document instead of
  /// posting it again (plan_engine §7). Null: the service makes a new id
  /// (every legacy call site).
  final String? commandId;

  /// The same context for another actor (e.g. the user who edited a price).
  CommandContext withActor(Actor a) => CommandContext(a,
      branchId: branchId, registerId: registerId, now: now, approvalIds: approvalIds, commandId: commandId);

  /// The same context with other approval grants (e.g. without the stale
  /// ones of a restored cart, or with those a retry got from POS-13).
  CommandContext withApprovalIds(List<String> ids) => CommandContext(actor,
      branchId: branchId, registerId: registerId, now: now, approvalIds: ids, commandId: commandId);

  /// The same context with [id] as the command id.
  CommandContext withCommandId(String id) => CommandContext(actor,
      branchId: branchId, registerId: registerId, now: now, approvalIds: approvalIds, commandId: id);
}

/// Context of a service command: [ctx] when the caller passes one (approval
/// grants, a system actor), else the user of the legacy id argument [userId].
/// A user actor in [ctx] must be [userId] (the id the rows are written with).
/// An actor-less [ctx] with a real [userId] is refused: the guard would pass
/// it unchecked while the rows name that user (OQ-P1 allows only
/// `userId == null`). A system actor keeps [userId] as the author of a
/// replayed command (OQ-E4-41).
CommandContext commandContext(CommandContext? ctx, String? userId, {String? registerId, DateTime? now}) {
  if (ctx == null) return CommandContext.of(userId, registerId: registerId, now: now);
  if (ctx.actor.type == ActorType.user && ctx.actor.userId != userId) {
    throw ArgumentError.value(ctx.actor.userId, 'ctx.actor', 'differs from the user id $userId of the command');
  }
  if (ctx.actor.type == ActorType.unattributed && userId != null) {
    throw ArgumentError.value(userId, 'userId', 'given with a context that has no actor');
  }
  return ctx;
}
