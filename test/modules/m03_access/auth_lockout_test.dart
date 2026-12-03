// Э0, DEVELOPMENT_ROADMAP §7.1 row 4 (CANON §22 #4): per-user PIN lockout
// 5/15/60 min (INV-12) when the employee is chosen first (AUTH-12 tiles,
// POS-13 approver list); PIN-only mode keeps the device throttle (INV-13).
// E5 G2a (DB §3.2.5): the counters live on the PIN verifier of the user's
// level — `failed_attempts` counts since the last lock and `lock_level`
// holds the step (v7 kept one growing counter in `users`); an approver's
// wrong PINs count on `approve_failed_attempts` (5 -> 15 min approver lock)
// and no longer lock the approver's sign-in.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart' show DocTypes;
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m03_access/domain/access_rules.dart';
import 'package:dreampos/modules/m03_access/domain/approval_service.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';
import 'package:dreampos/modules/m18_notify/application/notification_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/builders.dart';

const cashierPin = '4826', managerPin = '7391', wrong = '1111';

void main() {
  late AppDatabase db;
  late User owner, cashier, manager;
  late DateTime now;
  late AuthService auth;

  setUp(() async {
    db = memoryDb();
    now = DateTime(2026, 12, 1, 10);
    auth = AuthService(db, clock: () => now);
    owner = await auth.createUser(name: 'Владелец', role: Role.owner, pin: '2580');
    cashier = await auth.createUser(name: 'Кассир', role: Role.cashier, pin: cashierPin);
    manager = await auth.createUser(name: 'Менеджер', role: Role.manager, pin: managerPin, maxDiscountPercent: 10);
  });
  tearDown(() => db.close());

  Future<User> reload(String id) => (db.select(db.users)..where((u) => u.id.equals(id))).getSingle();

  /// The PIN verifier of [id]: counters and locks.
  Future<({int failed, int level, DateTime? lockedUntil, int approveFailed, DateTime? approveLockedUntil})> pin(
      String id) async {
    final r = (await pinRowOf(db, id))!;
    DateTime? ts(Object? v) => v is int ? DateTime.fromMillisecondsSinceEpoch(v * 1000) : null;
    return (
      failed: r['failed_attempts']! as int,
      level: r['lock_level']! as int,
      lockedUntil: ts(r['locked_until']),
      approveFailed: (r['approve_failed_attempts'] as int?) ?? 0,
      approveLockedUntil: ts(r['approve_locked_until']),
    );
  }
  Future<List<AuditEntry>> audit(String action) =>
      (db.select(db.auditLog)..where((a) => a.action.equals(action))).get();

  /// [n] wrong PINs of [userId]; returns the last refusal.
  Future<BusinessException> wrongPins(String userId, int n) async {
    BusinessException? last;
    for (var i = 0; i < n; i++) {
      try {
        await auth.loginAs(userId, wrong);
        fail('wrong PIN accepted');
      } on BusinessException catch (e) {
        last = e;
      }
    }
    return last!;
  }

  test('lockFor: steps 5 → 5 min, 10 → 15 min, 15 → 60 min, 20 → 60 min; no lock between', () {
    expect(AuthService.lockFor(0), isNull);
    expect(AuthService.lockFor(4), isNull);
    expect(AuthService.lockFor(5), const Duration(minutes: 5));
    expect(AuthService.lockFor(7), isNull);
    expect(AuthService.lockFor(10), const Duration(minutes: 15));
    expect(AuthService.lockFor(15), const Duration(minutes: 60));
    expect(AuthService.lockFor(20), const Duration(minutes: 60));
    expect(AuthService.lockFor(35), const Duration(minutes: 60));
  });

  test('wrong PINs count per user and lock at 5/10/15/20 with 5/15/60/60 min', () async {
    final e1 = await wrongPins(cashier.id, 4);
    expect(e1.code, ErrorCodes.badPin);
    expect((await pin(cashier.id)).failed, 4);
    expect((await pin(cashier.id)).lockedUntil, isNull);

    final steps = {5: 5, 10: 15, 15: 60, 20: 60};
    var done = 4;
    for (final MapEntry(key: n, value: minutes) in steps.entries) {
      final e = await wrongPins(cashier.id, n - done);
      done = n;
      expect(e.code, ErrorCodes.accountLocked, reason: 'attempt $n');
      final p = await pin(cashier.id);
      expect(p.failed, 0, reason: 'counted again from zero after a lock');
      expect(p.level, n ~/ 5 > 3 ? 3 : n ~/ 5);
      expect(p.lockedUntil, now.add(Duration(minutes: minutes)), reason: 'attempt $n');
      // the lock is over: the next attempts count again
      now = p.lockedUntil!.add(const Duration(seconds: 1));
    }
    // other users are untouched
    expect((await pin(manager.id)).failed, 0);
  });

  test('a correct PIN during the lock is refused with the minutes left', () async {
    await wrongPins(cashier.id, 5);
    now = now.add(const Duration(minutes: 2));
    try {
      await auth.loginAs(cashier.id, cashierPin);
      fail('locked user signed in');
    } on BusinessException catch (e) {
      expect(e.code, ErrorCodes.accountLocked);
      expect(e.message, contains('3'));
    }
    expect((await audit(AuditCodes.authLogin)), isEmpty);
    // after the lock the correct PIN works
    now = now.add(const Duration(minutes: 4));
    final u = await auth.loginAs(cashier.id, cashierPin);
    expect(u.id, cashier.id);
  });

  test('a success resets the counter (the next lock is the first level again)', () async {
    await wrongPins(cashier.id, 3);
    await auth.loginAs(cashier.id, cashierPin);
    final u = await reload(cashier.id);
    expect((await pin(cashier.id)).failed, 0);
    expect((await pin(cashier.id)).lockedUntil, isNull);
    expect(u.lastLoginAt, isNotNull);
    await wrongPins(cashier.id, 5);
    expect((await pin(cashier.id)).lockedUntil, now.add(const Duration(minutes: 5)));
  });

  test('changePin and unlock reset the counter and the lock', () async {
    await wrongPins(cashier.id, 5);
    await auth.changePin(cashier.id, '9173', actorId: owner.id);
    var p = await pin(cashier.id);
    expect(p.failed, 0);
    expect(p.lockedUntil, isNull);

    await wrongPins(cashier.id, 5);
    await auth.unlock(cashier.id, actorId: owner.id);
    p = await pin(cashier.id);
    expect(p.failed, 0);
    expect(p.lockedUntil, isNull);
    expect(p.level, 0);
    expect((await auth.loginAs(cashier.id, '9173')).id, cashier.id);
  });

  test('unlock needs staff.manage', () async {
    await wrongPins(manager.id, 5);
    await expectLater(auth.unlock(manager.id, actorId: cashier.id),
        throwsA(isA<AccessDeniedException>().having((e) => e.key, 'key', PermKeys.staffManage)));
    expect((await pin(manager.id)).lockedUntil, isNotNull);
    expect(await audit(AuditCodes.authUnlock), isEmpty);
  });

  test('audit: auth.fail with the user on every wrong PIN, auth.lock with level and minutes, auth.unlock', () async {
    await wrongPins(cashier.id, 10);
    final fails = await audit(AuditCodes.authFail);
    expect(fails, hasLength(5), reason: 'attempts 6–10 fall in the 5-min lock and are refused before the PIN');
    expect(fails.every((a) => a.userId == cashier.id && a.entityId == cashier.id), isTrue);
    final locks = await audit(AuditCodes.authLock);
    expect(locks.single.details, 'level=1 minutes=5');

    now = now.add(const Duration(minutes: 6));
    await wrongPins(cashier.id, 5);
    expect((await audit(AuditCodes.authLock)).map((a) => a.details), ['level=1 minutes=5', 'level=2 minutes=15']);

    await auth.unlock(cashier.id, actorId: owner.id);
    final unlock = (await audit(AuditCodes.authUnlock)).single;
    expect(unlock.userId, owner.id);
    expect(unlock.entityId, cashier.id);
  });

  test('the 3rd lock creates a system notification for the managers (OQ-E0-06); earlier ones do not', () async {
    Future<List<AppNotification>> notes() =>
        (db.select(db.notifications)..where((n) => n.kind.equals(NotificationKind.system))).get();
    await wrongPins(cashier.id, 5);
    now = now.add(const Duration(minutes: 6));
    await wrongPins(cashier.id, 5);
    await runNotificationChecks(db, now: now);
    expect(await notes(), isEmpty);

    now = now.add(const Duration(minutes: 16));
    await wrongPins(cashier.id, 5);
    await runNotificationChecks(db, now: now);
    final n = (await notes()).single;
    expect(n.refType, 'user');
    expect(n.refId, cashier.id);
    expect(n.title, contains('Кассир'));
    // idempotent
    await runNotificationChecks(db, now: now);
    expect(await notes(), hasLength(1));
  });

  test('locked or inactive users are refused before the PIN is checked', () async {
    await (db.update(db.users)..where((u) => u.id.equals(cashier.id))).write(const UsersCompanion(isActive: Value(false)));
    await expectLater(auth.loginAs(cashier.id, cashierPin),
        throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.userInactive)));
    expect((await pin(cashier.id)).failed, 0);
  });

  group('approver chosen from a list (POS-13)', () {
    test('verifyApproverAs counts on the approver counter and locks approvals only, does not log in', () async {
      for (var i = 0; i < 4; i++) {
        await expectLater(auth.verifyApproverAs(manager.id, wrong),
            throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.badPin)));
      }
      await expectLater(auth.verifyApproverAs(manager.id, wrong),
          throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.approverLocked)));
      final u = await reload(manager.id);
      final p = await pin(manager.id);
      expect(p.approveFailed, 0, reason: 'reset at the lock');
      expect(p.approveLockedUntil, now.add(AuthService.approveLockDuration));
      // the sign-in of the approver is not locked (DB §3.2.5, UR §6.3)
      expect(p.failed, 0);
      expect(p.lockedUntil, isNull);
      expect((await auth.loginAs(manager.id, managerPin)).id, manager.id);
      expect(u.lastLoginAt, isNull);
      expect(await audit(AuditCodes.authApproveFail), hasLength(5));
      expect(await audit(AuditCodes.authFail), isEmpty);
      expect(await audit(AuditCodes.authLock), isEmpty);
      // the correct PIN is refused while locked
      await expectLater(auth.verifyApproverAs(manager.id, managerPin),
          throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.approverLocked)));
      expect(await audit(AuditCodes.authApproverLocked), hasLength(1));
      expect(await audit(AuditCodes.authLogin), hasLength(1), reason: 'the sign-in above');
    });

    test('verifyOnSite with approverId uses the approver lock and refuses with approver_locked', () async {
      final guard = PermissionGuard.install(db, PermissionGuard(db, clock: () => now));
      Future<List<ApprovalGrant>> approve(String pin) => guard.approvals.verifyOnSite(
            pin: pin,
            approverId: manager.id,
            actorId: cashier.id,
            bases: [
              ApprovalBasis(PermKeys.posDiscountManual, docType: DocTypes.sales, values: {'max_pct': 5}),
            ],
          );
      for (var i = 0; i < 5; i++) {
        await expectLater(approve(wrong), throwsA(isA<BusinessException>()));
      }
      await expectLater(approve(managerPin),
          throwsA(isA<AccessDeniedException>().having((e) => e.code, 'code', ErrorCodes.approverLocked)));
      now = now.add(const Duration(minutes: 16));
      final grants = await approve(managerPin);
      expect(grants.single.approverId, manager.id);
      expect((await pin(manager.id)).approveFailed, 0);
    });
  });

  group('PIN-only mode (loginWithPin)', () {
    test('never locks a user; the device throttle still works after 10 failures', () async {
      for (var i = 0; i < 9; i++) {
        await expectLater(auth.loginWithPin(wrong),
            throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.badPin)));
      }
      await expectLater(auth.loginWithPin(wrong),
          throwsA(isA<BusinessException>().having((e) => e.code, 'code', LegacyErrorCodes.throttle)));
      expect(await auth.isThrottled(), isTrue);
      await expectLater(auth.loginWithPin(cashierPin),
          throwsA(isA<BusinessException>().having((e) => e.code, 'code', LegacyErrorCodes.throttle)));
      for (final u in await db.select(db.users).get()) {
        final p = await pin(u.id);
        expect(p.failed, 0, reason: u.name);
        expect(p.lockedUntil, isNull, reason: u.name);
      }
      expect(await audit(AuditCodes.authLock), isEmpty);
    });
  });
}
