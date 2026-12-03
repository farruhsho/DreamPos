// Sign-in, PIN changes and approver PINs (UR §7.1, §6.3; DB §3.2.5; E5 G2a):
// the PIN verifier of a user lives in the table of the user's level
// (`user_pin_credentials` for privileged employees, `staff_pin_credentials`
// for the others) of the main branch; a row in the other table is ignored.
// Locks (INV-12) are kept on the verifier row: every fifth wrong PIN of a
// chosen user raises `lock_level` (5 / 15 / 60 min); an approver's wrong
// PINs count separately (`approve_failed_attempts`, 15 min after five, UR
// §6.3) and do not lock the approver's sign-in. New and changed PINs use the
// 1.x algorithm `sha256_i20000` (Р-8: the pepper is E6).
import 'package:drift/drift.dart';

import '../../../l10n/l10n.dart';
import '../../../core/db/database.dart';
import '../../../core/permissions.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../../domain/posting/command_context.dart';
import 'access_records.dart';
import 'access_rules.dart';
import 'permission_guard.dart';
import 'pin.dart';
import '../../../domain/errors.dart';
import '../../../core/registries/audit_codes.g.dart';
import '../../../core/registries/error_codes.g.dart';

class AuthService {
  AuthService(this.db, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now,
        records = AccessRecords(db, clock: clock);
  final AppDatabase db;
  final DateTime Function() _clock;
  final AccessRecords records;

  static const maxAttempts = 5;
  static const lockMinutes = 5;

  /// Every [lockStep]-th consecutive wrong PIN of a chosen user locks the
  /// user (INV-12, UR §7.1, CANON §22 #4).
  static const lockStep = 5;

  /// Lock level (1, 2, 3) from which managers are notified (INV-12, OQ-E0-06).
  static const notifyLockLevel = 3;

  /// Wrong approver PINs before the approver lock (UR §6.3, OP-M03-16).
  static const approveLockStep = 5;

  /// Approver lock (`approve_locked_until`, UR §6.3).
  static const approveLockDuration = Duration(minutes: 15);

  /// INV-12 steps by lock level: 1 → 5 min, 2 → 15 min, 3 → 60 min.
  static Duration lockOfLevel(int level) => Duration(minutes: level <= 1 ? 5 : level == 2 ? 15 : 60);

  /// The lock after [failedAttempts] consecutive wrong PINs counted from
  /// zero without a reset (null when this failure does not lock): every
  /// fifth one, level = attempts ~/ 5 (the v7 rule; v8 keeps the attempts
  /// since the last lock and the level on the verifier, the same steps).
  static Duration? lockFor(int failedAttempts) {
    if (failedAttempts <= 0 || failedAttempts % lockStep != 0) return null;
    return lockOfLevel(failedAttempts ~/ lockStep);
  }

  /// Whole minutes (rounded up) from [now] until [lockedUntil].
  static int minutesLeft(DateTime lockedUntil, DateTime now) {
    final s = lockedUntil.difference(now).inSeconds;
    return s <= 0 ? 0 : (s + 59) ~/ 60;
  }

  static int _sec(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

  Future<bool> hasUsers() async {
    final c = await (db.selectOnly(db.users)..addColumns([db.users.id.count()])).getSingle();
    return (c.read(db.users.id.count()) ?? 0) > 0;
  }

  /// Notes the session values of [u] (role, discount limit) and returns it.
  Future<User> _noted(User u) async {
    final a = await records.of(u.id);
    UserProfiles.note(u.id, a?.role ?? Role.cashier, a?.maxDiscountPercent ?? 0);
    return u;
  }

  /// Refuses [pin] when an active user of the main branch already has it
  /// (salted verifiers: the candidate is hashed with each salt).
  Future<void> _requireUniquePin(String pin, {String? exceptUserId}) async {
    final o = await records.org();
    for (final (_, c) in await records.activeCredentials(o.branchId, exceptUserId: exceptUserId)) {
      if (c.verifies(pin)) throw BusinessException(L.current.errPinInUse, code: ErrorCodes.pinNotAllowed);
    }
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
      final o = await records.org();
      await _requireUniquePin(pin);
      final id = newId();
      await db.into(db.users).insert(UsersCompanion.insert(
            id: id,
            name: name.trim(),
            phone: Value(phone),
            homeBranchId: Value(o.branchId),
            salesPlan: Value(salesPlan),
            commissionPercent: Value(commissionPercent),
          ));
      await records.assign1xRole(id, role, actorId: actorId);
      await records.writePin(id, pin);
      await records.setDiscountLimit(id, role == Role.owner || role == Role.admin ? 100 : maxDiscountPercent,
          actorId: actorId);
      await db.markDirty('users', id);
      await db.audit(AuditCodes.userCreate, userId: actorId, entity: 'user', entityId: id,
          details: '${role.name} $name');
      return _noted(await (db.select(db.users)..where((u) => u.id.equals(id))).getSingle());
    });
  }

  Future<void> changePin(String userId, String newPin, {String? actorId}) async {
    final err = PinHasher.validate(newPin);
    if (err != null) throw BusinessException(err);
    await db.transaction(() async {
      await _requireUniquePin(newPin, exceptUserId: userId);
      await records.writePin(userId, newPin);
      await db.audit(AuditCodes.userPinChange, userId: actorId ?? userId, entity: 'user', entityId: userId);
    });
  }

  /// The users of the active verifiers in the main branch that [pin] opens.
  Future<List<(User, PinCredential)>> _matches(String pin) async {
    final o = await records.org();
    return [
      for (final m in await records.activeCredentials(o.branchId))
        if (m.$2.verifies(pin)) m,
    ];
  }

  /// The active employees of the main branch who sign in with [pin]
  /// (salted verifiers: the candidate is hashed with each salt).
  Future<List<User>> usersWithPin(String pin) async => [for (final m in await _matches(pin)) m.$1];

  /// Whether an active employee of the main branch signs in with [pin].
  Future<bool> isPinInUse(String pin) async => (await _matches(pin)).isNotEmpty;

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
    final matches = await _matches(pin);
    if (matches.length > 1) {
      await db.audit(AuditCodes.authPinConflict, details: matches.map((m) => m.$1.name).join(', '));
      throw BusinessException(L.current.errPinAmbiguous, code: ErrorCodes.pinConflict);
    }
    if (matches.isNotEmpty) {
      final (u, c) = matches.single;
      if (c.lockedUntil != null && c.lockedUntil!.isAfter(now)) {
        throw BusinessException(L.current.errAccountLockedTryLater);
      }
      await _signedIn(u, c, now);
      return _noted(u);
    }
    // global throttle: count recent failures in audit
    await db.audit(AuditCodes.authFail);
    // this device's failures only: the journal is synced since v8 (E5 G2b)
    final device = await db.auditDeviceId();
    final recent = await (db.select(db.auditLog)
          ..where((a) => a.action.equals(AuditCodes.authFail) &
              a.deviceId.equals(device) &
              a.at.isBiggerThanValue(now.subtract(const Duration(minutes: lockMinutes)))))
        .get();
    if (recent.length >= maxAttempts * 2) {
      throw BusinessException(L.current.errTooManyAttempts('$lockMinutes'),
          code: LegacyErrorCodes.throttle);
    }
    throw BusinessException(L.current.errWrongPin, code: ErrorCodes.badPin);
  }

  /// Bookkeeping of a sign-in (stat parts for sync: `users.last_login_at`,
  /// the verifier's counters).
  Future<void> _signedIn(User u, PinCredential c, DateTime now) async {
    await (db.update(db.users)..where((t) => t.id.equals(u.id))).write(UsersCompanion(lastLoginAt: Value(now)));
    if (c.failedAttempts != 0 || c.lockLevel != 0 || c.lockedUntil != null) {
      await db.customUpdate(
          'UPDATE ${c.table} SET failed_attempts = 0, lock_level = 0, locked_until = NULL WHERE id = ?',
          variables: [Variable.withString(c.id)],
          updates: {c.privileged ? db.userPinCredentials : db.staffPinCredentials});
    }
    await db.audit(AuditCodes.authLogin, userId: u.id);
  }

  /// Verifies a supervisor PIN for an approval (discount over limit, etc.)
  /// WITHOUT logging in: no lastLoginAt update, no 'auth.login'. Failures are
  /// audited as 'auth.approve_fail' and throttled separately from logins.
  Future<User> verifyApprover(String pin) async {
    final now = DateTime.now();
    final since = now.subtract(const Duration(minutes: lockMinutes));
    final device = await db.auditDeviceId();
    final fails = await (db.select(db.auditLog)
          ..where((a) => a.action.equals(AuditCodes.authApproveFail) & a.deviceId.equals(device) &
              a.at.isBiggerThanValue(since)))
        .get();
    if (fails.length >= maxAttempts) {
      throw BusinessException(L.current.errTooManyAttempts('$lockMinutes'),
          code: LegacyErrorCodes.throttle);
    }
    final matches = await _matches(pin);
    // Two users with one PIN (D-025, see [loginWithPin]): the PIN does not
    // identify the approver, so it is refused instead of approving in the
    // name of whichever user comes first (a cashier could otherwise approve
    // their own operation as a manager who shares the PIN).
    if (matches.length > 1) {
      await db.audit(AuditCodes.authPinConflict, details: matches.map((m) => m.$1.name).join(', '));
      throw BusinessException(L.current.errPinAmbiguous, code: ErrorCodes.pinConflict);
    }
    if (matches.isNotEmpty) {
      final (u, c) = matches.single;
      final lockedAt = c.lockedUntil != null && c.lockedUntil!.isAfter(now);
      final approveLocked = c.approveLockedUntil != null && c.approveLockedUntil!.isAfter(now);
      if (lockedAt || approveLocked) throw BusinessException(L.current.errAccountLocked);
      return _noted(u);
    }
    await db.audit(AuditCodes.authApproveFail);
    throw BusinessException(L.current.errWrongPin, code: ErrorCodes.badPin);
  }

  /// Sign-in with the user chosen on a tile (AUTH-12, UR §7.1 ПР-U07): only
  /// this user's PIN is checked, with the per-user lock of INV-12 (CANON §22
  /// #4). A wrong PIN increments the verifier's `failed_attempts`; every
  /// fifth one raises `lock_level` and locks the user for [lockOfLevel].
  /// The device throttle of [loginWithPin] does not apply here (the lock is
  /// per user).
  Future<User> loginAs(String userId, String pin) async {
    final (u, c) = await _checkPinOf(userId, pin, approve: false);
    await _signedIn(u, c, _clock());
    return _noted(u);
  }

  /// Verifies the PIN of the approver chosen from a list (POS-13, UR §7.1
  /// ПР-U07, §6.3) WITHOUT logging in: wrong PINs count on the approver
  /// counter (five → [approveLockDuration]); the approver's sign-in is not
  /// affected. A locked approver is refused with `approver_locked`.
  Future<User> verifyApproverAs(String userId, String pin) async {
    final (u, c) = await _checkPinOf(userId, pin, approve: true);
    if (c.privileged && c.approveFailedAttempts != 0) {
      await db.customUpdate('UPDATE user_pin_credentials SET approve_failed_attempts = 0 WHERE id = ?',
          variables: [Variable.withString(c.id)], updates: {db.userPinCredentials});
    }
    return _noted(u);
  }

  /// Lifts the PIN lock of [userId] (staff list, `staff.manage`).
  Future<void> unlock(String userId, {required String actorId}) async {
    await db.transaction(() async {
      await PermissionGuard.forDb(db).require(CommandContext.of(actorId), PermKeys.staffManage,
          docType: db.users.actualTableName, docId: userId);
      final o = await records.org();
      await db.customUpdate(
          'UPDATE user_pin_credentials SET failed_attempts = 0, locked_until = NULL, lock_level = 0, '
          'approve_failed_attempts = 0, approve_locked_until = NULL WHERE user_id = ? AND branch_id = ?',
          variables: [Variable.withString(userId), Variable.withString(o.branchId)],
          updates: {db.userPinCredentials});
      await db.customUpdate(
          'UPDATE staff_pin_credentials SET failed_attempts = 0, locked_until = NULL, lock_level = 0 '
          'WHERE user_id = ? AND branch_id = ?',
          variables: [Variable.withString(userId), Variable.withString(o.branchId)],
          updates: {db.staffPinCredentials});
      await db.audit(AuditCodes.authUnlock, userId: actorId, entity: 'user', entityId: userId);
    });
  }

  /// The chosen user [userId] and their verifier when [pin] is theirs.
  /// Refuses a missing, inactive or locked user; counts a wrong PIN (sign-in
  /// or approver counter) and locks on every fifth.
  Future<(User, PinCredential)> _checkPinOf(String userId, String pin, {required bool approve}) async {
    final now = _clock();
    final u = await (db.select(db.users)..where((t) => t.id.equals(userId))).getSingleOrNull();
    if (u == null || u.deletedAt != null || !u.isActive) {
      throw approve
          ? AccessDeniedException(L.current.errApproverInactive(u?.name ?? ''),
              code: ErrorCodes.userInactive, key: PermKeys.approvalsApprove)
          : BusinessException(L.current.errUserInactiveLogin, code: ErrorCodes.userInactive);
    }
    final o = await records.org();
    final access = await records.of(u.id);
    final c = await records.credential(u.id, o.branchId, privileged: access?.privileged ?? false);
    if (c == null) {
      throw BusinessException(L.current.errWrongPin, code: ErrorCodes.badPin);
    }
    final until = c.lockedUntil;
    final approveUntil = c.approveLockedUntil;
    if (approve &&
        ((until != null && until.isAfter(now)) || (approveUntil != null && approveUntil.isAfter(now)))) {
      await db.audit(AuditCodes.authApproverLocked, userId: u.id, entity: 'user', entityId: u.id);
      throw AccessDeniedException(L.current.errApproverLocked(u.name),
          code: ErrorCodes.approverLocked, key: PermKeys.approvalsApprove);
    }
    if (!approve && until != null && until.isAfter(now)) {
      throw BusinessException(L.current.errAccountLockedFor('${minutesLeft(until, now)}'),
          code: ErrorCodes.accountLocked);
    }
    if (c.verifies(pin)) return (u, c);

    if (approve && c.privileged) {
      final locked = await db.transaction(() async {
        // One UPDATE, so two failures at the same time are both counted.
        await db.customUpdate(
            'UPDATE user_pin_credentials SET approve_failed_attempts = approve_failed_attempts + 1 WHERE id = ?',
            variables: [Variable.withString(c.id)],
            updates: {db.userPinCredentials});
        final n = await _int('SELECT approve_failed_attempts AS n FROM user_pin_credentials WHERE id = ?', c.id);
        await db.audit(AuditCodes.authApproveFail, userId: u.id, entity: 'user', entityId: u.id);
        if (n < approveLockStep) return n;
        await db.customUpdate(
            'UPDATE user_pin_credentials SET approve_failed_attempts = 0, approve_locked_until = ? WHERE id = ?',
            variables: [Variable.withInt(_sec(now.add(approveLockDuration))), Variable.withString(c.id)],
            updates: {db.userPinCredentials});
        return null;
      });
      if (locked == null) {
        throw AccessDeniedException(L.current.errApproverLocked(u.name),
            code: ErrorCodes.approverLocked, key: PermKeys.approvalsApprove);
      }
      throw BusinessException(L.current.errWrongPinAttemptsLeft('${approveLockStep - locked}'),
          code: ErrorCodes.badPin);
    }

    final (:n, :lock) = await db.transaction(() async {
      await db.customUpdate('UPDATE ${c.table} SET failed_attempts = failed_attempts + 1 WHERE id = ?',
          variables: [Variable.withString(c.id)],
          updates: {c.privileged ? db.userPinCredentials : db.staffPinCredentials});
      final n = await _int('SELECT failed_attempts AS n FROM ${c.table} WHERE id = ?', c.id);
      await db.audit(approve ? AuditCodes.authApproveFail : AuditCodes.authFail,
          userId: u.id, entity: 'user', entityId: u.id);
      if (n < lockStep) return (n: n, lock: null);
      final level = c.lockLevel >= 3 ? 3 : c.lockLevel + 1;
      final lock = lockOfLevel(level);
      await db.customUpdate(
          'UPDATE ${c.table} SET failed_attempts = 0, lock_level = ?, locked_until = ? WHERE id = ?',
          variables: [Variable.withInt(level), Variable.withInt(_sec(now.add(lock))), Variable.withString(c.id)],
          updates: {c.privileged ? db.userPinCredentials : db.staffPinCredentials});
      await db.audit(AuditCodes.authLock,
          userId: u.id, entity: 'user', entityId: u.id, details: 'level=$level minutes=${lock.inMinutes}');
      return (n: n, lock: lock);
    });
    if (lock != null) {
      if (approve) {
        throw AccessDeniedException(L.current.errApproverLocked(u.name),
            code: ErrorCodes.approverLocked, key: PermKeys.approvalsApprove);
      }
      throw BusinessException(L.current.errAccountLockedFor('${lock.inMinutes}'), code: ErrorCodes.accountLocked);
    }
    throw BusinessException(L.current.errWrongPinAttemptsLeft('${lockStep - n}'), code: ErrorCodes.badPin);
  }

  Future<int> _int(String sql, String id) async =>
      (await db.customSelect(sql, variables: [Variable.withString(id)]).getSingle()).read<int>('n');

  Future<bool> isThrottled() async {
    final now = DateTime.now();
    // this device's failures only: the journal is synced since v8 (E5 G2b)
    final device = await db.auditDeviceId();
    final recent = await (db.select(db.auditLog)
          ..where((a) => a.action.equals(AuditCodes.authFail) &
              a.deviceId.equals(device) &
              a.at.isBiggerThanValue(now.subtract(const Duration(minutes: lockMinutes)))))
        .get();
    return recent.length >= maxAttempts * 2;
  }
}
