import '../errors.dart';
import 'command_context.dart';
import 'posting_diagnostics.dart';

/// A check that runs inside a command's transaction before it writes
/// anything (MM §8.3: M03 `PermissionGuard` is the E4 implementation; the
/// period lock and other guards join in E5).
///
/// Throws a `BusinessException` whose `code` is a registry error key
/// (lib/core/registries/error_codes.g.dart): `no_permission`,
/// `approval_required`, `approval_invalid`, `approval_expired`,
/// `approval_changed`, `approver_self`, `approver_no_perm`, `approver_limit`,
/// `limit_exceeded`, `user_inactive`, `subscription_readonly`.
abstract interface class PostingGuard {
  /// [values] maps a limit parameter of [key] (UR §2.5, e.g. `max_amount`,
  /// `max_pct`, `max_payout_per_shift`) to the value this command asks for;
  /// cumulative parameters get the accumulated value. [docType]/[docId] form
  /// the approval fingerprint (UR §6.2 p.6).
  Future<void> require(
    CommandContext ctx,
    String key, {
    Map<String, Object> values = const {},
    required String docType,
    String? docId,
  });

  /// Refuses early when the actor cannot get [key] at all; a limit or an
  /// approvable missing key is left to a later [require] with the command's
  /// values (M03 `PermissionGuard.requireKey`).
  Future<void> requireKey(CommandContext ctx, String key);
}

/// Subscription status mask and plan modules (SUB §3.3, MM §8.3 M19
/// `Entitlements`). M03 reaches it through this port, so M03 does not import
/// M19.
abstract interface class EntitlementsPort {
  /// Whether [key] survives the subscription/plan mask.
  bool allows(String key);
}

/// v7 has no subscription: status is always `active` and the plan holds every
/// module, so the mask lets every key through (SUB-4, CMP-15).
// TODO(E14): M19 Entitlements with the SUB §3.3 status table and plan modules.
final class PassThroughEntitlements implements EntitlementsPort {
  const PassThroughEntitlements();
  @override
  bool allows(String key) => true;
}

// ---------------------------------------------------------------------------
// The guard chain of the posting engine (MM §5.1 step 3, SA §2.3 p.3):
// permission → tariff → period → register binding, inside the transaction,
// before the poster loads state. Shift rules stay with each poster, at the
// point where today's service checks them (plan_engine §5.4), so no message
// and no precedence changes.

/// One permission a command needs, with the values of its limit parameters.
final class PermissionNeed {
  const PermissionNeed(this.key, {this.values = const {}}) : keyOnly = false;

  /// Only the key, checked with [PostingGuard.requireKey]: a command whose
  /// limit values are known only after its state is loaded (a return: the
  /// refund total) checks them later, at the point its service did.
  const PermissionNeed.keyOnly(this.key)
      : values = const {},
        keyOnly = true;

  final String key;
  final Map<String, Object> values;
  final bool keyOnly;

  @override
  String toString() => keyOnly ? '$key(key only)' : values.isEmpty ? key : '$key$values';
}

/// What a command asks of the guards.
final class GuardRequirement {
  const GuardRequirement({required this.docType, this.docId, this.permissions = const [], this.docDate});

  /// Registry document type (table name).
  final String docType;
  final String? docId;
  final List<PermissionNeed> permissions;

  /// Document date for the period guard (null = the step moment).
  final DateTime? docDate;
}

/// A guard of the chain other than permissions (MM §8.3 registrations).
abstract interface class StageGuard {
  /// 'tariff', 'period', 'register'.
  String get id;

  /// Throws a `BusinessException` with a registry error code to refuse.
  Future<void> check(GuardRequirement r, CommandContext ctx);
}

/// Tariff/plan guard (M19 Entitlements: module in plan, status mask for
/// commands). v7 has no subscription: everything is allowed. The permission
/// mask itself is applied by M03 through [EntitlementsPort].
// TODO(E14): M19 Entitlements — `license_suspended`/`license_restricted`.
final class TariffGuardStub implements StageGuard {
  const TariffGuardStub();
  @override
  String get id => 'tariff';
  @override
  Future<void> check(GuardRequirement r, CommandContext ctx) async {}
}

/// Closed-period guard (M15 `assertOpen(doc_date)`). v7 has no
/// `period_locks`: every period is open.
// TODO(E5): M15 PeriodGuard over period_locks (`period_locked`), E12 UI.
final class PeriodGuardStub implements StageGuard {
  const PeriodGuardStub();
  @override
  String get id => 'period';
  @override
  Future<void> check(GuardRequirement r, CommandContext ctx) async {}
}

/// Register binding guard (the device acts for its own register/branch,
/// PRM-22). v7: one branch, registers are not bound to devices.
// TODO(E7): M01 RegisterBindingGuard (`register_branch_locked`, `shift_register`).
final class RegisterBindingGuardStub implements StageGuard {
  const RegisterBindingGuardStub();
  @override
  String get id => 'register';
  @override
  Future<void> check(GuardRequirement r, CommandContext ctx) async {}
}

/// Report: compute and record a refusal, let the command proceed. Enforce:
/// refuse (plan_engine §5.2 rollout).
enum GuardMode { report, enforce }

/// The guards of one database in chain order.
final class GuardChain {
  GuardChain({
    required this.permission,
    this.tariff = const TariffGuardStub(),
    this.period = const PeriodGuardStub(),
    this.register = const RegisterBindingGuardStub(),
    GuardMode defaultMode = GuardMode.enforce,
    Map<String, GuardMode> modes = const {},
  })  : _defaultMode = defaultMode,
        _modes = Map.of(modes);

  final PostingGuard permission;
  final StageGuard tariff;
  final StageGuard period;
  final StageGuard register;
  final GuardMode _defaultMode;
  final Map<String, GuardMode> _modes;

  /// Mode of the guards for [docType].
  GuardMode modeOf(String docType) => _modes[docType] ?? _defaultMode;
  void setMode(String docType, GuardMode mode) => _modes[docType] = mode;

  /// Runs every guard in order. In [GuardMode.report] a refusal is recorded
  /// in [PostingDiagnostics.guardReports] and the next guard runs.
  Future<void> requireAll(GuardRequirement r, CommandContext ctx) async {
    final report = modeOf(r.docType) == GuardMode.report;
    Future<void> run(String id, Future<void> Function() body) async {
      if (!report) return body();
      try {
        await body();
      } on BusinessException catch (e) {
        PostingDiagnostics.guardReports
            .add(GuardReport(guard: id, docType: r.docType, docId: r.docId, code: e.code, message: e.message));
      }
    }

    for (final p in r.permissions) {
      await run(
          'permission',
          () => p.keyOnly
              ? permission.requireKey(ctx, p.key)
              : permission.require(ctx, p.key, values: p.values, docType: r.docType, docId: r.docId));
    }
    for (final g in [tariff, period, register]) {
      await run(g.id, () => g.check(r, ctx));
    }
  }
}
