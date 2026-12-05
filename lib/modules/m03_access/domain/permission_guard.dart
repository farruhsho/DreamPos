// UR §11.2 PermissionGuard: the M03 PostingGuard (MM §8.3). Every mutating
// command of a domain service calls [PermissionGuard.require] inside its
// transaction before it writes (test/architecture/services_require_guard_test.dart).
import 'dart:async';

import '../../../core/db/database.dart';
import '../../../core/platform/subscription.dart';
import '../../../core/registries/error_codes.g.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../../domain/posting/command_context.dart';
import '../../../domain/posting/posting_guard.dart';
import '../../../domain/posting/posting_registry.dart';
import '../../../domain/posting/session_snapshots.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/subscription_labels.dart';
import 'access_rules.dart';
import 'approval_service.dart';
import 'permission_resolver.dart';

/// UR §11.2 `AccessDecision`.
sealed class AccessDecision {
  const AccessDecision();
}

final class Allowed extends AccessDecision {
  const Allowed();
}

/// The key is missing in an approval mode «П+Л» ([violation] null), or a
/// value is over the actor's limit in mode «Л»/«П+Л».
final class NeedsApproval extends AccessDecision {
  const NeedsApproval(this.key, [this.violation]);
  final String key;
  final LimitViolation? violation;
}

final class Denied extends AccessDecision {
  const Denied(this.code, this.key, [this.violation]);

  /// Registry error key: no_permission, user_inactive, limit_exceeded,
  /// subscription_readonly, pos_blocked_subscription, module_not_in_plan (R3).
  final String code;
  final String key;
  final LimitViolation? violation;
}

/// Decides and enforces permissions for commands (UR §2.6 order: actor
/// active → key (after the subscription mask, see [EntitlementsPort]) →
/// limit → approval mode → grant).
final class PermissionGuard implements PostingGuard {
  PermissionGuard(this.db, {PermissionResolver? resolver, DateTime Function()? clock})
      : resolver = resolver ?? LegacyRolePermissionResolver(db),
        _clock = clock ?? DateTime.now {
    approvals = ApprovalService(db, this.resolver, clock: _clock);
  }

  final AppDatabase db;
  final PermissionResolver resolver;
  final DateTime Function() _clock;
  late final ApprovalService approvals;

  static final Expando<PermissionGuard> _byDb = Expando('PermissionGuard');

  /// The guard of [db] (one per database, so grants issued by its
  /// [approvals] are seen by every service of that database).
  static PermissionGuard forDb(AppDatabase db) => _byDb[db] ??= PermissionGuard(db);

  /// Tests: replace the guard of [db] (e.g. with limits or a fake clock).
  /// The posting registry of [db] is rebuilt on its next use, so the posting
  /// engine checks with the installed guard too.
  static PermissionGuard install(AppDatabase db, PermissionGuard guard) {
    PostingRegistry.reset(db);
    return _byDb[db] = guard;
  }

  /// Commands that ran without a user id (OQ-P1: allowed in E4, refused
  /// from E5). Diagnostic counter.
  static int unattributedCalls = 0;

  /// Pure decision for [p] (UR §11.2 `check`; for the UI later).
  AccessDecision check(EffectivePermissions p, String key, {Map<String, Object> values = const {}}) {
    if (!p.active) return Denied(ErrorCodes.userInactive, key);
    final spec = permissionSpec(key);
    if (!p.has(key)) {
      return spec?.approval == PermApproval.missingOrOverLimit
          ? NeedsApproval(key)
          : Denied(ErrorCodes.noPermission, key);
    }
    final over = firstOverLimit(p, key, values);
    if (over == null) return const Allowed();
    return spec == null || spec.approval == PermApproval.none
        ? Denied(ErrorCodes.limitExceeded, key, over)
        : NeedsApproval(key, over);
  }

  /// Decision for the actor of [ctx], reading the `users` row now.
  Future<AccessDecision> decide(CommandContext ctx, String key, {Map<String, Object> values = const {}}) async {
    final a = ctx.actor;
    switch (a.type) {
      case ActorType.system:
        // Replays and the UR §11.2 p.4(в) regulatory rules act without
        // limits or approvals; any other rule code is refused.
        final rule = a.ruleCode;
        return SystemRules.replay.contains(rule) || SystemRules.regulatory.contains(rule)
            ? const Allowed()
            : Denied(ErrorCodes.noPermission, key);
      case ActorType.unattributed:
        unattributedCalls++;
        return const Allowed();
      case ActorType.user:
        // Platform-plus R3: the store's subscription (expired = no new
        // back-office documents; selling switched off; a feature outside
        // the tariff) comes before the permission itself.
        final refused = SubscriptionGate.check(db, key);
        if (refused != null) return Denied(refused, key);
        final p = await resolver.resolve(a.userId!, branchId: ctx.branchId);
        final d = check(p, key, values: values);
        if (d is Allowed || (d is NeedsApproval && d.violation != null) ||
            (d is Denied && d.code == ErrorCodes.limitExceeded)) {
          return d;
        }
        // OQ-P2: the database refuses the key, but the session the UI
        // decided with (role at sign-in) grants it → the session wins.
        final role = SessionSnapshots.roleOf(p.userId);
        if (role == null || !resolver.keysOfRole(role).contains(key)) return d;
        SessionSnapshots.mismatches++;
        final snap = EffectivePermissions(
          userId: p.userId,
          name: p.name,
          exists: p.exists,
          active: true,
          role: role,
          keys: resolver.keysOfRole(role),
          limits: p.limits,
          lockedUntil: p.lockedUntil,
          rolesVersion: p.rolesVersion,
        );
        return check(snap, key, values: values);
    }
  }

  /// Whether the actor of [ctx] holds [key] with no approval needed.
  Future<bool> allows(CommandContext ctx, String key, {Map<String, Object> values = const {}}) async =>
      await decide(ctx, key, values: values) is Allowed;

  @override
  Future<void> require(
    CommandContext ctx,
    String key, {
    Map<String, Object> values = const {},
    required String docType,
    String? docId,
  }) async {
    final d = await decide(ctx, key, values: values);
    switch (d) {
      case Allowed():
        return;
      case Denied():
        throw _refusal(d);
      case NeedsApproval(:final violation):
        final grantId = _grantFor(ctx, key);
        if (grantId == null) {
          throw ApprovalRequiredException([ApprovalBasis(key, docType: docType, docId: docId, values: values)],
              [approvalRequired(key, violation).message]);
        }
        await approvals.consume(grantId, ctx: ctx, key: key, values: values, docType: docType, docId: docId);
    }
  }

  /// [require] for several keys of one command (UR §6.2, RET-08): a refusal
  /// without approval (no key, inactive, over a «Л» limit) is thrown first;
  /// then every key that needs an approval the command has no grant for is
  /// listed in ONE [ApprovalRequiredException], so the approver confirms all
  /// bases at once. Grants are consumed only when every key passes.
  /// [reasons] replaces the text of a basis (key → message), e.g. «Способом
  /// «Наличные» можно вернуть не больше …».
  Future<void> requireAll(
    CommandContext ctx,
    List<PermissionNeed> needs, {
    required String docType,
    String? docId,
    Map<String, String> reasons = const {},
  }) async {
    final grants = <(String, PermissionNeed)>[];
    final bases = <ApprovalBasis>[];
    final texts = <String>[];
    final decisions = [for (final n in needs) (n, await decide(ctx, n.key, values: n.values))];
    for (final (_, d) in decisions) {
      if (d is Denied) throw _refusal(d);
    }
    for (final (n, d) in decisions) {
      if (d is! NeedsApproval) continue;
      final grantId = _grantFor(ctx, n.key);
      if (grantId != null) {
        grants.add((grantId, n));
        continue;
      }
      bases.add(ApprovalBasis(n.key, docType: docType, docId: docId, values: n.values));
      texts.add(reasons[n.key] ?? approvalRequired(n.key, d.violation).message);
    }
    if (bases.isNotEmpty) throw ApprovalRequiredException(bases, texts);
    for (final (id, n) in grants) {
      await approvals.consume(id, ctx: ctx, key: n.key, values: n.values, docType: docType, docId: docId);
    }
  }

  /// Refuses early when the actor cannot get [key] at all (no key outside
  /// mode «П+Л», inactive); a limit or a missing «П+Л» key is left to the
  /// later [require] with the command's values, which consumes the grant.
  @override
  Future<void> requireKey(CommandContext ctx, String key) async {
    final d = await decide(ctx, key);
    if (d is Denied) throw _refusal(d);
  }

  AccessDeniedException _refusal(Denied d) {
    final v = d.violation;
    // Prod builds: a store the platform owner's control stops says why
    // (not «Подписка истекла»).
    final licence = d.code == ErrorCodes.subscriptionReadonly || d.code == ErrorCodes.posBlockedSubscription
        ? SubscriptionGate.of(db)?.state.licence
        : null;
    if (licence != null) {
      return AccessDeniedException(licenceStoppedText(L.current, licence), code: d.code, key: d.key);
    }
    return switch (d.code) {
      ErrorCodes.userInactive => userInactive(d.key),
      ErrorCodes.subscriptionReadonly =>
        AccessDeniedException(L.current.subscriptionErrReadOnly, code: d.code, key: d.key),
      ErrorCodes.posBlockedSubscription =>
        AccessDeniedException(L.current.subscriptionErrSelling, code: d.code, key: d.key),
      ErrorCodes.moduleNotInPlan => AccessDeniedException(
          subscriptionFeatureError(L.current, SubscriptionGate.featureOf(d.key) ?? d.key,
              state: SubscriptionGate.of(db)?.state),
          code: d.code,
          key: d.key),
      ErrorCodes.limitExceeded when v != null => AccessDeniedException(
          L.current.errLimitExceeded(
              permissionDisplayName(d.key), formatLimit(v.param, v.limit), formatLimit(v.param, v.requested)),
          code: d.code,
          key: d.key),
      _ => noPermission(d.key),
    };
  }

  String? _grantFor(CommandContext ctx, String key) {
    for (final id in ctx.approvalIds) {
      final g = approvals.grant(id);
      if (g != null && g.key == key && !g.consumed) return id;
    }
    // A consumed or unknown id for this command → validated (and refused)
    // by ApprovalService.consume with the precise code.
    for (final id in ctx.approvalIds) {
      final g = approvals.grant(id);
      if (g == null || g.key == key) return id;
    }
    return null;
  }

  /// `approval_required` for [key] ([violation] null = the key itself is
  /// missing in mode «П+Л»).
  AccessDeniedException approvalRequired(String key, LimitViolation? violation) => AccessDeniedException(
      violation == null
          ? L.current.errApprovalNeeded(permissionDisplayName(key))
          : L.current.errApprovalRequired(permissionDisplayName(key), formatLimit(violation.param, violation.limit),
              formatLimit(violation.param, violation.requested)),
      code: ErrorCodes.approvalRequired,
      key: key);

  /// Re-check of an approver identified only by id (the pre-Э0 manual-
  /// discount path, `discountApprovedBy`, UR §6.2 last paragraph / OQ-P4;
  /// since Э0 the checkout asks for a grant instead, §22 #1, and only the
  /// frozen legacy service of the shadow tests calls this): the
  /// approver must exist, be active, hold `approvals.approve` and [key], and
  /// cover [values]; it must not be the actor. The PIN was verified by the UI
  /// when the approval was given (v7 has no grant row to carry it).
  Future<void> requireApprover(
    CommandContext ctx, {
    required String approverId,
    required String key,
    Map<String, Object> values = const {},
    String Function(EffectivePermissions approver, LimitViolation v)? limitMessage,
  }) async {
    final approver = await resolver.resolve(approverId, branchId: ctx.branchId);
    approvals.checkApprover(approver,
        actorId: ctx.actor.userId ?? '',
        key: key,
        values: values,
        at: ctx.now ?? _clock(),
        // v7 legacy path: the wrong-PIN lock is checked when the PIN is
        // entered (AuthService.verifyApprover), not again at checkout.
        checkLock: false,
        limitMessage: limitMessage);
  }

  /// Runs [body] in a database transaction and undoes the consumption of
  /// grants consumed inside it when it fails (UR §6.2: consumption is part of
  /// the posting transaction). Nested calls share the outermost scope.
  Future<T> transaction<T>(Future<T> Function() body) {
    if (Zone.current[ApprovalService.consumedInZone] is List<ApprovalGrant>) {
      return db.transaction(body);
    }
    final consumed = <ApprovalGrant>[];
    return runZoned(() async {
      try {
        return await db.transaction(body);
      } catch (_) {
        for (final g in consumed) {
          g.consumed = false;
        }
        rethrow;
      }
    }, zoneValues: {ApprovalService.consumedInZone: consumed});
  }
}
