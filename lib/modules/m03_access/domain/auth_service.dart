import 'package:drift/drift.dart';

import '../../../l10n/l10n.dart';
import '../../../core/db/database.dart';
import '../../../core/permissions.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../../domain/posting/command_context.dart';
import 'access_rules.dart';
import 'permission_guard.dart';
import 'pin.dart';
import '../../../domain/errors.dart';
import '../../../core/registries/audit_codes.g.dart';
import '../../../core/registries/error_codes.g.dart';

class AuthService {
  AuthService(this.db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final AppDatabase db;
  final DateTime Function() _clock;

  static const maxAttempts = 5;
  static const lockMinutes = 5;

  /// Every [lockStep]-th consecutive wrong PIN of a chosen user locks the
  /// user (INV-12, UR §7.1, CANON §22 #4).
  static const lockStep = 5;

  /// Lock level (1, 2, 3+) from which managers are notified (INV-12, OQ-E0-06).
  static const notifyLockLevel = 3;

  /// INV-12 steps: the lock after [failedAttempts] consecutive wrong PINs of
  /// one user, or null when this failure does not lock. 5 → 5 min, 10 →
  /// 15 min, 15 and every later fifth → 60 min. The level is attempts ~/ 5
  /// (schema v7 has no separate lock counter); the attempts reset on a
  /// successful PIN, a PIN change or an unlock.
  static Duration? lockFor(int failedAttempts) {
    if (failedAttempts <= 0 || failedAttempts % lockStep != 0) return null;
    final level = failedAttempts ~/ lockStep;
    return Duration(minutes: level == 1 ? 5 : level == 2 ? 15 : 60);
  }

  /// Whole minutes (rounded up) from [now] until [lockedUntil].
  static int minutesLeft(DateTime lockedUntil, DateTime now) {
    final s = lockedUntil.difference(now).inSeconds;
    return s <= 0 ? 0 : (s + 59) ~/ 60;
  }

  Future<bool> hasUsers() async {
    final c = await (db.selectOnly(db.users)..addColumns([db.users.id.count()])).getSingle();
    return (c.read(db.users.id.count()) ?? 0) > 0;
  }

  Future<User> createUser({
    required String name,
    required Role role,
    required String pin,
    String? phone,
    double maxDiscountPercent = 0,
    int salesPlan = 0,
    double commissionPercent = 0,
    String? actorId,
  }) async {
    final err = PinHasher.validate(pin);
    if (err != null) throw BusinessException(err);
    if (name.trim().isEmpty) throw BusinessException(L.current.commonEnterName);
    return db.transaction(() async {
      if (await isPinInUse(pin)) throw BusinessException(L.current.errPinInUse);
      final salt = PinHasher.newSalt();
      final id = newId();
      await db.into(db.users).insert(UsersCompanion.insert(
            id: id,
            name: name.trim(),
            phone: Value(phone),
            role: role.name,
            pinHash: PinHasher.hash(pin, salt),
            pinSalt: salt,
            maxDiscountPercent: Value(
                role == Role.owner || role == Role.admin ? 100 : maxDiscountPercent),
            salesPlan: Value(salesPlan),
            commissionPercent: Value(commissionPercent),
          ));
      await db.markDirty('users', id);
      await db.audit(AuditCodes.userCreate, userId: actorId, entity: 'user', entityId: id,
          details: '${role.name} $name');
      return (db.select(db.users)..where((u) => u.id.equals(id))).getSingle();
    });
  }

  /// Whether an active employee signs in with [pin].
  Future<bool> isPinInUse(String pin) async {
    final all = await (db.select(db.users)..where((u) => u.deletedAt.isNull() & u.isActive.equals(true))).get();
    return all.any((u) => PinHasher.verify(pin, u.pinSalt, u.pinHash));
  }

  Future<void> changePin(String userId, String newPin, {String? actorId}) async {
    final err = PinHasher.validate(newPin);
    if (err != null) throw BusinessException(err);
    final others = await (db.select(db.users)
          ..where((u) => u.id.isNotValue(userId) & u.deletedAt.isNull() & u.isActive.equals(true)))
        .get();
    for (final u in others) {
      if (PinHasher.verify(newPin, u.pinSalt, u.pinHash)) {
        throw BusinessException(L.current.errPinInUse);
      }
    }
    final salt = PinHasher.newSalt();
    await (db.update(db.users)..where((u) => u.id.equals(userId))).write(UsersCompanion(
        pinSalt: Value(salt),
        pinHash: Value(PinHasher.hash(newPin, salt)),
        failedPinAttempts: const Value(0),
        lockedUntil: const Value(null),
        updatedAt: Value(DateTime.now())));
    await db.audit(AuditCodes.userPinChange, userId: actorId ?? userId, entity: 'user', entityId: userId);
  }

  /// PIN-only login (fast cashier switching). PINs are unique per active
  /// user, so the PIN identifies the user. With several registers (D-025)
  /// two users can end up with one PIN (created / changed on two registers
  /// before they synced; salted hashes cannot be compared). Such a PIN is
  /// refused on every register instead of logging in whichever user comes
  /// first in this database (sales would be credited to different people
  /// depending on the till): someone else changes one of the PINs.
  Future<User> loginWithPin(String pin) async {
    final now = DateTime.now();
    if (await isThrottled()) {
      throw BusinessException(L.current.errTooManyAttempts('$lockMinutes'),
          code: LegacyErrorCodes.throttle);
    }
    final users = await (db.select(db.users)
          ..where((u) => u.deletedAt.isNull() & u.isActive.equals(true)))
        .get();
    final matches = [
      for (final u in users)
        if (PinHasher.verify(pin, u.pinSalt, u.pinHash)) u,
    ];
    if (matches.length > 1) {
      await db.audit(AuditCodes.authPinConflict, details: matches.map((u) => u.name).join(', '));
      throw BusinessException(L.current.errPinAmbiguous, code: ErrorCodes.pinConflict);
    }
    if (matches.isNotEmpty) {
      final u = matches.single;
      if (u.lockedUntil != null && u.lockedUntil!.isAfter(now)) {
        throw BusinessException(L.current.errAccountLockedTryLater);
      }
      // Bookkeeping only: a stat part for sync (`statColumns`, schema v7).
      await (db.update(db.users)..where((t) => t.id.equals(u.id))).write(UsersCompanion(
          lastLoginAt: Value(now),
          failedPinAttempts: const Value(0),
          lockedUntil: const Value(null)));
      await db.audit(AuditCodes.authLogin, userId: u.id);
      return u;
    }
    // global throttle: count recent failures in audit
    await db.audit(AuditCodes.authFail);
    final recent = await (db.select(db.auditLog)
          ..where((a) => a.action.equals(AuditCodes.authFail) &
              a.at.isBiggerThanValue(now.subtract(const Duration(minutes: lockMinutes)))))
        .get();
    if (recent.length >= maxAttempts * 2) {
      throw BusinessException(L.current.errTooManyAttempts('$lockMinutes'),
          code: LegacyErrorCodes.throttle);
    }
    throw BusinessException(L.current.errWrongPin, code: ErrorCodes.badPin);
  }

  /// Verifies a supervisor PIN for an approval (discount over limit, etc.)
  /// WITHOUT logging in: no lastLoginAt update, no 'auth.login'. Failures are
  /// audited as 'auth.approve_fail' and throttled separately from logins.
  Future<User> verifyApprover(String pin) async {
    final now = DateTime.now();
    final since = now.subtract(const Duration(minutes: lockMinutes));
    final fails = await (db.select(db.auditLog)
          ..where((a) => a.action.equals(AuditCodes.authApproveFail) & a.at.isBiggerThanValue(since)))
        .get();
    if (fails.length >= maxAttempts) {
      throw BusinessException(L.current.errTooManyAttempts('$lockMinutes'),
          code: LegacyErrorCodes.throttle);
    }
    final users = await (db.select(db.users)
          ..where((u) => u.deletedAt.isNull() & u.isActive.equals(true)))
        .get();
    final matches = [
      for (final u in users)
        if (PinHasher.verify(pin, u.pinSalt, u.pinHash)) u,
    ];
    // Two users with one PIN (D-025, see [loginWithPin]): the PIN does not
    // identify the approver, so it is refused instead of approving in the
    // name of whichever user comes first (a cashier could otherwise approve
    // their own operation as a manager who shares the PIN).
    if (matches.length > 1) {
      await db.audit(AuditCodes.authPinConflict, details: matches.map((u) => u.name).join(', '));
      throw BusinessException(L.current.errPinAmbiguous, code: ErrorCodes.pinConflict);
    }
    if (matches.isNotEmpty) {
      final u = matches.single;
      if (u.lockedUntil != null && u.lockedUntil!.isAfter(now)) {
        throw BusinessException(L.current.errAccountLocked);
      }
      return u;
    }
    await db.audit(AuditCodes.authApproveFail);
    throw BusinessException(L.current.errWrongPin, code: ErrorCodes.badPin);
  }

  /// Sign-in with the user chosen on a tile (AUTH-12, UR §7.1 ПР-U07): only
  /// this user's PIN is checked, with the per-user lock of INV-12 (CANON §22
  /// #4). A wrong PIN increments `users.failed_pin_attempts`; every fifth
  /// one locks the user for [lockFor]. The device throttle of [loginWithPin]
  /// does not apply here (the lock is per user).
  Future<User> loginAs(String userId, String pin) async {
    final u = await _checkPinOf(userId, pin, approve: false);
    // Bookkeeping only: a stat part for sync (`statColumns`, schema v7).
    await (db.update(db.users)..where((t) => t.id.equals(u.id))).write(UsersCompanion(
        lastLoginAt: Value(_clock()), failedPinAttempts: const Value(0), lockedUntil: const Value(null)));
    await db.audit(AuditCodes.authLogin, userId: u.id);
    return u;
  }

  /// Verifies the PIN of the approver chosen from a list (POS-13, UR §7.1
  /// ПР-U07) WITHOUT logging in, with the same per-user counter and lock as
  /// [loginAs]. Failures are audited as `auth.approve_fail`; a locked
  /// approver is refused with `approver_locked`.
  Future<User> verifyApproverAs(String userId, String pin) async {
    final u = await _checkPinOf(userId, pin, approve: true);
    if (u.failedPinAttempts != 0) {
      await (db.update(db.users)..where((t) => t.id.equals(u.id)))
          .write(const UsersCompanion(failedPinAttempts: Value(0), lockedUntil: Value(null)));
    }
    return u;
  }

  /// Lifts the PIN lock of [userId] (staff list, `staff.manage`).
  Future<void> unlock(String userId, {required String actorId}) async {
    await db.transaction(() async {
      await PermissionGuard.forDb(db).require(CommandContext.of(actorId), PermKeys.staffManage,
          docType: db.users.actualTableName, docId: userId);
      await (db.update(db.users)..where((t) => t.id.equals(userId)))
          .write(const UsersCompanion(failedPinAttempts: Value(0), lockedUntil: Value(null)));
      await db.audit(AuditCodes.authUnlock, userId: actorId, entity: 'user', entityId: userId);
    });
  }

  /// The chosen user [userId] when [pin] is theirs. Refuses a missing,
  /// inactive or locked user; counts a wrong PIN and locks on every fifth.
  Future<User> _checkPinOf(String userId, String pin, {required bool approve}) async {
    final now = _clock();
    final u = await (db.select(db.users)..where((t) => t.id.equals(userId))).getSingleOrNull();
    if (u == null || u.deletedAt != null || !u.isActive) {
      throw approve
          ? AccessDeniedException(L.current.errApproverInactive(u?.name ?? ''),
              code: ErrorCodes.userInactive, key: PermKeys.approvalsApprove)
          : BusinessException(L.current.errUserInactiveLogin, code: ErrorCodes.userInactive);
    }
    final until = u.lockedUntil;
    if (until != null && until.isAfter(now)) {
      if (approve) {
        await db.audit(AuditCodes.authApproverLocked, userId: u.id, entity: 'user', entityId: u.id);
        throw AccessDeniedException(L.current.errApproverLocked(u.name),
            code: ErrorCodes.approverLocked, key: PermKeys.approvalsApprove);
      }
      throw BusinessException(L.current.errAccountLockedFor('${minutesLeft(until, now)}'),
          code: ErrorCodes.accountLocked);
    }
    if (PinHasher.verify(pin, u.pinSalt, u.pinHash)) return u;

    final (:n, :lock) = await db.transaction(() async {
      // One UPDATE, so two failures at the same time are both counted.
      await db.customUpdate(
        'UPDATE users SET failed_pin_attempts = failed_pin_attempts + 1 WHERE id = ?1',
        variables: [Variable.withString(u.id)],
        updates: {db.users},
      );
      final n = (await (db.select(db.users)..where((t) => t.id.equals(u.id))).getSingle()).failedPinAttempts;
      await db.audit(approve ? AuditCodes.authApproveFail : AuditCodes.authFail,
          userId: u.id, entity: 'user', entityId: u.id);
      final lock = lockFor(n);
      if (lock != null) {
        await (db.update(db.users)..where((t) => t.id.equals(u.id)))
            .write(UsersCompanion(lockedUntil: Value(now.add(lock))));
        await db.audit(AuditCodes.authLock,
            userId: u.id, entity: 'user', entityId: u.id, details: 'level=${n ~/ lockStep} minutes=${lock.inMinutes}');
      }
      return (n: n, lock: lock);
    });
    if (lock != null) {
      if (approve) {
        throw AccessDeniedException(L.current.errApproverLocked(u.name),
            code: ErrorCodes.approverLocked, key: PermKeys.approvalsApprove);
      }
      throw BusinessException(L.current.errAccountLockedFor('${lock.inMinutes}'), code: ErrorCodes.accountLocked);
    }
    throw BusinessException(L.current.errWrongPinAttemptsLeft('${lockStep - n % lockStep}'),
        code: ErrorCodes.badPin);
  }

  Future<bool> isThrottled() async {
    final now = DateTime.now();
    final recent = await (db.select(db.auditLog)
          ..where((a) => a.action.equals(AuditCodes.authFail) &
              a.at.isBiggerThanValue(now.subtract(const Duration(minutes: lockMinutes)))))
        .get();
    return recent.length >= maxAttempts * 2;
  }
}
