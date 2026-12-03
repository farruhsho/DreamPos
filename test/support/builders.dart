// Test builders of hot tables (E5 plan §2 п. 3): one place that writes a
// user the way the app does since schema v8 (E5 G2a) — the `users` row, the
// role assignment (`user_roles`, the 1.x role's template or migration role),
// the PIN verifier of the user's level and the personal discount limit
// (`user_permission_overrides`). Tests call [createUser] instead of
// inserting `UsersCompanion` rows, so the next schema change edits one helper.
import 'package:drift/drift.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/doc_context.dart';
import 'package:dreampos/core/db/finance_seed.dart';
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

/// Writes a shift row of the v8 shape (DB §5.2.1, E5 G6) the way
/// `ShiftService.open` does: on [registerId] (created as a register of the
/// main branch when the file has no such row, e.g. `r2`), else the register
/// of the shift rule (bound, by code, R0, the default register), with the
/// register's cash account, the set H of the document.
Future<void> insertShift(
  AppDatabase db, {
  required String id,
  required int number,
  required String openedBy,
  required DateTime openedAt,
  String? registerId,
  String? deviceCode,
  DateTime? closedAt,
  String status = 'open',
  int openingCash = 0,
  int? expectedCash,
  int? countedCash,
}) async {
  final sql = DriftLegacySql(db);
  final doc = await docContextOf(sql);
  if (registerId != null && (await sql.select('SELECT 1 FROM registers WHERE id = ?', [registerId])).isEmpty) {
    await sql.exec(
        'INSERT INTO registers (id, name, is_active, branch_id, warehouse_id) VALUES (?, ?, 1, ?, ?)',
        [registerId, registerId, doc.branchId, doc.warehouseId]);
  }
  final reg = registerId ?? await shiftRegisterFor(sql, preferred: doc.registerId, deviceCode: deviceCode);
  final cash = await ensureShiftRegister(sql, reg, ts: openedAt.millisecondsSinceEpoch ~/ 1000);
  await db.into(db.shifts).insert(ShiftsCompanion.insert(
        id: id,
        number: number,
        deviceCode: Value(deviceCode),
        registerId: reg,
        branchId: Value(doc.branchId),
        docDate: openedAt,
        businessDate: doc.businessDate(openedAt),
        currencyCode: doc.currency,
        cashAccountId: cash,
        openedBy: openedBy,
        openedAt: openedAt,
        closedAt: Value(closedAt),
        status: Value(status),
        openingCash: Value(openingCash),
        expectedCash: Value(expectedCash),
        countedCash: Value(countedCash),
        postedAt: Value(status == 'closed' ? closedAt : null),
      ));
}

/// A register row [id] of the main branch (E5 G6: `shifts.register_id` is a
/// required FK; tests that opened shifts on made-up register ids create
/// them first). Nothing when the row exists.
Future<void> ensureRegister(AppDatabase db, String id, {String? name}) async {
  final sql = DriftLegacySql(db);
  if ((await sql.select('SELECT 1 FROM registers WHERE id = ?', [id])).isNotEmpty) return;
  final doc = await docContextOf(sql);
  await sql.exec('INSERT INTO registers (id, name, is_active, branch_id, warehouse_id) VALUES (?, ?, 1, ?, ?)',
      [id, name ?? id, doc.branchId, doc.warehouseId]);
}
