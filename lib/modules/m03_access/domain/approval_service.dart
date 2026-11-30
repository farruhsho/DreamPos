// UR §6.2 approval grants on v7 (no `approval_requests` table yet).
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../core/db/database.dart';
import '../../../core/registries/error_codes.g.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../../domain/posting/command_context.dart';
import '../../../l10n/l10n.dart';
import 'access_rules.dart';
import 'auth_service.dart';
import 'permission_resolver.dart';

/// One basis of an approval: the key the actor lacks or is over the limit of,
/// for one operation (RET-08: a document may need several).
final class ApprovalBasis {
  const ApprovalBasis(this.key, {required this.docType, this.docId, this.values = const {}});
  final String key;
  final String docType;

  /// Null for a document that does not exist yet (a sale being checked out).
  final String? docId;

  /// Limit parameter → value that is approved (the grant covers up to it).
  final Map<String, Object> values;
}

/// An in-memory grant (one basis), UR §6.2.
final class ApprovalGrant {
  ApprovalGrant._({
    required this.id,
    required this.key,
    required this.approverId,
    required this.actorId,
    required this.fingerprint,
    required this.values,
    required this.issuedAt,
    required this.expiresAt,
  });

  final String id;
  final String key;
  final String approverId;
  final String actorId;

  /// sha256(key ‖ doc_type ‖ doc_id ‖ branch_id ‖ register_id), without the
  /// value (UR §6.2 p.6).
  final String fingerprint;
  final Map<String, Object> values;
  final DateTime issuedAt;
  final DateTime expiresAt;
  bool consumed = false;
}

/// Grants of one database, kept in this process (OQ-P4: v7 has no table, so
/// a grant does not survive a restart, cannot be decided remotely and is not
/// seen by other registers; TODO(E5): `approval_requests`,
/// `approval_consumptions`).
final class ApprovalService {
  ApprovalService(this.db, this.resolver, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final PermissionResolver resolver;
  final DateTime Function() _clock;
  final Map<String, ApprovalGrant> _grants = {};

  /// `approval_pin_grant_ttl_sec` (UR §6.7, ПР‑U10).
  static const pinGrantTtl = Duration(seconds: 120);

  /// `approval_discount_grant_ttl_sec` (UR §6.7).
  static const discountGrantTtl = Duration(seconds: 1800);

  ApprovalGrant? grant(String id) => _grants[id];

  /// Grants issued in this process (diagnostics, tests).
  Iterable<ApprovalGrant> get grants => _grants.values;

  static String fingerprintOf(String key, String docType, String? docId, String branchId, String? registerId) =>
      sha256.convert(utf8.encode([key, docType, docId ?? '', branchId, registerId ?? ''].join('\u0000'))).toString();

  /// PIN channel (UR §6.2 p.2, RET-08): one PIN entry of the approver creates
  /// one grant per basis, or none when the approver fails any basis.
  /// [approverId] = the approver picked in the dialog (ПР‑U07); null = the
  /// v7 "PIN only" mode, the PIN identifies the approver.
  Future<List<ApprovalGrant>> verifyOnSite({
    required String pin,
    String? approverId,
    required String actorId,
    required List<ApprovalBasis> bases,
    String branchId = kSingleBranchId,
    String? registerId,
  }) async {
    // An approver chosen from a list: that user's PIN only, with the per-user
    // lock (UR §7.1 ПР-U07, CANON §22 #4). PIN alone: the same throttle and
    // audit as today's discount dialog.
    final auth = AuthService(db, clock: _clock);
    final u = approverId != null ? await auth.verifyApproverAs(approverId, pin) : await auth.verifyApprover(pin);
    if (approverId != null && u.id != approverId) {
      throw AccessDeniedException(L.current.errWrongPin, code: ErrorCodes.badPin, key: PermKeys.approvalsApprove);
    }
    // TODO(E5): pin_min_length of the approver (INV-11) once PIN policies exist.
    final now = _clock();
    final approver = await resolver.resolve(u.id, branchId: branchId);
    for (final b in bases) {
      checkApprover(approver, actorId: actorId, key: b.key, values: b.values, at: now);
    }
    final out = <ApprovalGrant>[];
    for (final b in bases) {
      final g = ApprovalGrant._(
        id: newId(),
        key: b.key,
        approverId: u.id,
        actorId: actorId,
        fingerprint: fingerprintOf(b.key, b.docType, b.docId, branchId, registerId),
        values: Map.unmodifiable(b.values),
        issuedAt: now,
        expiresAt: now.add(b.key == PermKeys.posDiscountManual ? discountGrantTtl : pinGrantTtl),
      );
      _grants[g.id] = g;
      out.add(g);
    }
    return out;
  }

  /// UR §6.2 p.1–4 for one basis: not the actor, active, not locked, holds
  /// `approvals.approve` and [key], [values] within the approver's limits.
  void checkApprover(EffectivePermissions approver,
      {required String actorId,
      required String key,
      Map<String, Object> values = const {},
      required DateTime at,
      bool checkLock = true,
      String Function(EffectivePermissions approver, LimitViolation v)? limitMessage}) {
    if (approver.userId == actorId) {
      throw AccessDeniedException(L.current.errApproverSelf, code: ErrorCodes.approverSelf, key: key);
    }
    if (!approver.active) {
      throw AccessDeniedException(L.current.errApproverInactive(approver.name),
          code: ErrorCodes.userInactive, key: key);
    }
    if (checkLock && approver.lockedAt(at)) {
      throw AccessDeniedException(L.current.errApproverLocked(approver.name),
          code: ErrorCodes.approverLocked, key: key);
    }
    for (final k in [PermKeys.approvalsApprove, key]) {
      if (!approver.has(k)) {
        throw AccessDeniedException(L.current.errApproverNoPerm(approver.name, permissionDisplayName(k)),
            code: ErrorCodes.approverNoPerm, key: k);
      }
    }
    final over = firstOverLimit(approver, key, values);
    if (over != null) {
      throw AccessDeniedException(
          limitMessage?.call(approver, over) ??
              L.current.errApproverLimit(approver.name, permissionDisplayName(key),
                  formatLimit(over.param, over.limit), formatLimit(over.param, over.requested)),
          code: ErrorCodes.approverLimit,
          key: key);
    }
  }

  /// Validates and consumes the grant [id] for [key] inside the command's
  /// transaction (UR §6.2 p.5–7). The consumption is undone when the
  /// enclosing `PermissionGuard.transaction` fails.
  Future<void> consume(
    String id, {
    required CommandContext ctx,
    required String key,
    required Map<String, Object> values,
    required String docType,
    String? docId,
  }) async {
    final g = _grants[id];
    final actorId = ctx.actor.userId;
    if (g == null || g.key != key || g.consumed || g.actorId != actorId) {
      throw AccessDeniedException(L.current.errApprovalInvalid, code: ErrorCodes.approvalInvalid, key: key);
    }
    final now = ctx.now ?? _clock();
    if (now.isAfter(g.expiresAt)) {
      throw AccessDeniedException(L.current.errApprovalExpired, code: ErrorCodes.approvalExpired, key: key);
    }
    if (g.fingerprint != fingerprintOf(key, docType, docId, ctx.branchId, ctx.registerId)) {
      throw AccessDeniedException(L.current.errApprovalChanged, code: ErrorCodes.approvalChanged, key: key);
    }
    for (final e in values.entries) {
      final approved = g.values[e.key];
      if (approved == null || exceeds(e.key, approved, e.value)) {
        throw AccessDeniedException(L.current.errApprovalChanged, code: ErrorCodes.approvalChanged, key: key);
      }
    }
    // p.5: rights may have changed between the decision and the posting.
    final approver = await resolver.resolve(g.approverId, branchId: ctx.branchId);
    checkApprover(approver, actorId: actorId!, key: key, values: values, at: now);
    g.consumed = true;
    final pending = Zone.current[consumedInZone];
    if (pending is List<ApprovalGrant>) pending.add(g);
  }

  /// Zone key of the grants consumed inside a `PermissionGuard.transaction`.
  static final Object consumedInZone = Object();
}
