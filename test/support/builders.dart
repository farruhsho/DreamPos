// Test builders of hot tables (E5 plan §2 п. 3): one place that writes a
// user the way the app does since schema v8 (E5 G2a) — the `users` row, the
// role assignment (`user_roles`, the 1.x role's template or migration role),
// the PIN verifier of the user's level and the personal discount limit
// (`user_permission_overrides`). Tests call [createUser] instead of
// inserting `UsersCompanion` rows, so the next schema change edits one helper.
import 'package:drift/drift.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/modules/m03_access/domain/access_records.dart';

/// Writes a user of the 1.x [role] (fixed [id] when given). [pin]: a real
/// PIN (sign-in tests); null writes the placeholder verifier `h`/`s` that no
/// PIN opens. [maxDiscount]: the user's manual discount limit (default:
/// 100 % for owner/admin, 0 % otherwise, as AuthService.createUser).
Future<User> createUser(
  AppDatabase db, {
  String? id,
  String? name,
  Role role = Role.cashier,
  String? pin,
  double? maxDiscount,
  int salesPlan = 0,
  double commissionPercent = 0,
  bool active = true,
  String? phone,
}) async {
  final records = AccessRecords(db);
  final uid = id ?? newId();
  await db.transaction(() async {
    final o = await records.org();
    await db.into(db.users).insert(UsersCompanion.insert(
          id: uid,
          name: name ?? role.name,
          phone: Value(phone),
          isActive: Value(active),
          homeBranchId: Value(o.branchId),
          salesPlan: Value(salesPlan),
          commissionPercent: Value(commissionPercent),
        ));
    await records.assign1xRole(uid, role);
    if (pin != null) {
      await records.writePin(uid, pin);
    } else {
      await records.writePinVerifier(uid, hash: 'h', salt: 's');
    }
    await records.setDiscountLimit(uid, maxDiscount ?? (role == Role.owner || role == Role.admin ? 100 : 0));
  });
  final a = await records.of(uid);
  UserProfiles.note(uid, a!.role, a.maxDiscountPercent);
  return (db.select(db.users)..where((u) => u.id.equals(uid))).getSingle();
}

/// The 1.x role of [userId] read from the access tables.
Future<Role> roleOf(AppDatabase db, String userId) async => (await AccessRecords(db).of(userId))!.role;

/// Effective manual discount limit of [userId] (100 = none).
Future<double> discountLimitOf(AppDatabase db, String userId) async =>
    (await AccessRecords(db).of(userId))!.maxDiscountPercent;

/// Sets the 1.x [role] of [userId] (the staff service's assignment).
Future<void> setRole(AppDatabase db, String userId, Role role) => AccessRecords(db).assign1xRole(userId, role);

/// The PIN verifier row of [userId] (either table).
Future<Map<String, Object?>?> pinRowOf(AppDatabase db, String userId) async {
  for (final t in [userPinTable, staffPinTable]) {
    final r = await db
        .customSelect('SELECT * FROM $t WHERE user_id = ? AND deleted_at IS NULL', variables: [Variable(userId)])
        .get();
    if (r.isNotEmpty) return {...r.first.data, 'table': t};
  }
  return null;
}

/// Sets lock fields of the verifier of [userId] (tests of locks).
Future<void> setPinLock(AppDatabase db, String userId,
    {DateTime? lockedUntil, int? failedAttempts, int? lockLevel, DateTime? approveLockedUntil}) async {
  final row = await pinRowOf(db, userId);
  if (row == null) throw StateError('no PIN verifier for $userId');
  final t = row['table']! as String;
  final sets = <String>[];
  final args = <Object?>[];
  if (lockedUntil != null) {
    sets.add('locked_until = ?');
    args.add(lockedUntil.millisecondsSinceEpoch ~/ 1000);
  }
  if (failedAttempts != null) {
    sets.add('failed_attempts = ?');
    args.add(failedAttempts);
  }
  if (lockLevel != null) {
    sets.add('lock_level = ?');
    args.add(lockLevel);
  }
  if (approveLockedUntil != null) {
    sets.add('approve_locked_until = ?');
    args.add(approveLockedUntil.millisecondsSinceEpoch ~/ 1000);
  }
  if (sets.isEmpty) return;
  await db.customUpdate('UPDATE $t SET ${sets.join(', ')} WHERE id = ?',
      variables: [for (final a in [...args, row['id']]) Variable(a)],
      updates: {t == userPinTable ? db.userPinCredentials : db.staffPinCredentials});
}
