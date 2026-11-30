import 'command_context.dart';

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
