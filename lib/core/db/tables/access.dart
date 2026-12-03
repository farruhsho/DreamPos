// Users, roles, access (DATABASE_SCHEMA part 1 §3.2; M03, M16).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
// v8 (E5 G2a, E5_SCHEMA_FREEZE §2.2): `users` in its final shape (the role,
// PIN and discount columns of v7 moved to `user_roles`,
// `user_pin_credentials` / `staff_pin_credentials` and
// `user_permission_overrides`, migration step M3), the role tables, the
// approval journal and the access requests; `work_sessions` + branch,
// register, source and editor.
import 'package:drift/drift.dart';

import 'common.dart';
import 'tenancy.dart';

/// Staff (DB §3.2.1). The role, the PIN verifier and the personal limits
/// live in the tables below (one rebuild in M3 dropped the v7 columns).
class Users extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 120)();
  TextColumn get phone => text().nullable()();

  /// E-mail of the cloud account (owner, manager, accountant).
  TextColumn get email => text().nullable()();

  /// Firebase Auth uid; null: a PIN-only employee.
  TextColumn get cloudUid => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  /// manual | over_limit | dismissed
  TextColumn get inactiveReason => text().nullable()();

  /// When the user was switched off (UR §11.4 dating, INV-14).
  DateTimeColumn get deactivatedAt => dateTime().nullable()();

  /// none | pending | accepted (cloud account invitation, DB §1.18 C-12).
  TextColumn get inviteStatus => text().withDefault(const Constant('none'))();
  TextColumn get homeBranchId => text().nullable().references(Branches, #id)();

  /// Minimum PIN length by the user's roles (4..8; INV-11).
  IntColumn get pinMinLength => integer().withDefault(const Constant(4))();

  /// Monthly sales plan in minor units (0 = none); M16 (part 2 step 16).
  IntColumn get salesPlan => integer().withDefault(const Constant(0))();

  /// Commission percent from own sales (seller motivation); M16.
  RealColumn get commissionPercent => real().withDefault(const Constant(0))();
  DateTimeColumn get lastLoginAt => dateTime().nullable()();
}

/// Roles: the 8 templates, the migration roles «… (как в DreamPOS 1.x)» and
/// custom roles (DB §3.2.2).
@DataClassName('RoleRow')
class Roles extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 60)();

  /// `norm(name)`; unique among the active roles.
  TextColumn get nameKey => text()();
  TextColumn get description => text().nullable()();
  BoolColumn get isTemplate => boolean().withDefault(const Constant(false))();

  /// Templates only: owner, admin, branch_manager, senior_cashier, cashier,
  /// sales_consultant, storekeeper, accountant.
  TextColumn get templateCode => text().nullable()();

  /// Copies and legacy roles: the template they are based on.
  TextColumn get basedOnTemplate => text().nullable()();
  BoolColumn get isLegacy => boolean().withDefault(const Constant(false))();
  IntColumn get catalogVersion => integer().withDefault(const Constant(1))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

/// Permissions of a role and their limit parameters (DB §3.2.3).
class RolePermissions extends Table with SyncColumns {
  TextColumn get roleId => text().references(Roles, #id)();
  TextColumn get permissionKey => text()();

  /// Limit parameters (UR §2.5), e.g. `{"max_pct": 10}`; null: no limit.
  TextColumn get paramsJson => text().nullable()();
}

/// Role assignments, one row per role x branch (DB §3.2.4).
class UserRoles extends Table with SyncColumns {
  TextColumn get userId => text().references(Users, #id)();
  TextColumn get roleId => text().references(Roles, #id)();

  /// Null: every branch (also the ones created later).
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  DateTimeColumn get validFrom => dateTime().nullable()();
  DateTimeColumn get validTo => dateTime().nullable()();
  TextColumn get grantedBy => text().nullable().references(Users, #id)();
  DateTimeColumn get revokedAt => dateTime().nullable()();
  TextColumn get revokedBy => text().nullable().references(Users, #id)();
  TextColumn get note => text().nullable()();
}

/// PIN verifiers of privileged employees per branch (DB §3.2.5): owners,
/// administrators, approvers and holders of risk-K rights.
class UserPinCredentials extends Table with SyncColumns {
  TextColumn get userId => text().references(Users, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get pinHash => text()();
  TextColumn get pinSalt => text()();

  /// sha256_i20000 (v7 and E5, Р-8) | pbkdf2_sha256_pepper_v1 (E6).
  TextColumn get pinAlgo => text().withDefault(const Constant('pbkdf2_sha256_pepper_v1'))();
  IntColumn get pinIterations => integer()();
  IntColumn get pinKeyEpoch => integer().withDefault(const Constant(1))();
  BoolColumn get mustChange => boolean().withDefault(const Constant(false))();
  DateTimeColumn get pinSetAt => dateTime().withDefault(currentDateAndTime)();
  IntColumn get failedAttempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get lockedUntil => dateTime().nullable()();

  /// Consecutive lock step (INV-12): 1 = 5 min, 2 = 15 min, 3 = 60 min.
  IntColumn get lockLevel => integer().withDefault(const Constant(0))();

  /// Wrong PINs of this approver (separate from the login counter).
  IntColumn get approveFailedAttempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get approveLockedUntil => dateTime().nullable()();
}

/// PIN verifiers of the other employees (DB §3.2.5 `staff_pin_credentials`).
class StaffPinCredentials extends Table with SyncColumns {
  TextColumn get userId => text().references(Users, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get pinHash => text()();
  TextColumn get pinSalt => text()();
  TextColumn get pinAlgo => text().withDefault(const Constant('pbkdf2_sha256_pepper_v1'))();
  IntColumn get pinIterations => integer()();
  IntColumn get pinKeyEpoch => integer().withDefault(const Constant(1))();
  BoolColumn get mustChange => boolean().withDefault(const Constant(false))();
  DateTimeColumn get pinSetAt => dateTime().withDefault(currentDateAndTime)();
  IntColumn get failedAttempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get lockedUntil => dateTime().nullable()();
  IntColumn get lockLevel => integer().withDefault(const Constant(0))();
}

/// Personal `limit` / `deny` exceptions of a user's rights (DB §3.2.6).
class UserPermissionOverrides extends Table with SyncColumns {
  TextColumn get userId => text().references(Users, #id)();
  TextColumn get permissionKey => text()();

  /// Null: every branch of the user.
  TextColumn get branchId => text().nullable().references(Branches, #id)();

  /// limit | deny
  TextColumn get effect => text().withDefault(const Constant('limit'))();
  TextColumn get paramsJson => text().nullable()();
  TextColumn get setBy => text().nullable().references(Users, #id)();
}

/// Approvals of over-limit operations (DB §3.2.7, UR §6.6).
class ApprovalRequests extends Table with SyncColumns {
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get registerId => text().nullable().references(Registers, #id)();
  TextColumn get deviceId => text().references(Devices, #id)();
  TextColumn get requestedBy => text().references(Users, #id)();
  DateTimeColumn get requestedAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get permissionKey => text()();

  /// missing_permission | over_limit | over_limit_cumulative | policy
  TextColumn get reasonCode => text()();
  IntColumn get requestedValue => integer().nullable()();
  RealColumn get requestedPct => real().nullable()();
  TextColumn get actorLimitJson => text().nullable()();
  TextColumn get docType => text()();
  TextColumn get docId => text().nullable()();
  TextColumn get fingerprint => text()();
  TextColumn get summaryJson => text()();

  /// pin | remote | post_factum
  TextColumn get channel => text()();
  DateTimeColumn get expiresAt => dateTime().nullable()();

  /// pending | approved | rejected | cancelled | expired | consumed
  TextColumn get status => text().withDefault(const Constant('pending'))();
  TextColumn get decidedBy => text().nullable().references(Users, #id)();
  DateTimeColumn get decidedAt => dateTime().nullable()();
  TextColumn get decisionNote => text().nullable()();
  TextColumn get decidedByCloudUid => text().nullable()();
  DateTimeColumn get grantExpiresAt => dateTime().nullable()();
  DateTimeColumn get consumedAt => dateTime().nullable()();
  TextColumn get consumedDocType => text().nullable()();
  TextColumn get consumedDocId => text().nullable()();
}

/// The consumption of an approval by a document (append-only journal).
class ApprovalConsumptions extends Table with SyncColumns {
  TextColumn get approvalRequestId => text().references(ApprovalRequests, #id)();
  TextColumn get docType => text()();
  TextColumn get docId => text()();
  DateTimeColumn get consumedAt => dateTime()();
  TextColumn get deviceId => text()();
}

/// Decisions of remote approvals (`id = approval_request_id`).
class ApprovalDecisions extends Table with SyncColumns {
  TextColumn get approvalRequestId => text().references(ApprovalRequests, #id)();

  /// approved | rejected
  TextColumn get decision => text()();
  TextColumn get decidedBy => text().references(Users, #id)();
  DateTimeColumn get decidedAt => dateTime()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get grantExpiresAt => dateTime().nullable()();
}

/// Requests of an employee for a right, branch or device (DB App. Б.1,
/// UR §6.10).
class AccessRequests extends Table with SyncColumns {
  TextColumn get requestedBy => text().references(Users, #id)();

  /// permission | branch | device
  TextColumn get kind => text()();
  TextColumn get permissionKey => text().nullable()();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get deviceId => text().nullable().references(Devices, #id)();
  TextColumn get comment => text().nullable().withLength(max: 500)();
  TextColumn get route => text().nullable()();

  /// open | granted | declined | expired
  TextColumn get status => text().withDefault(const Constant('open'))();
  TextColumn get resolvedBy => text().nullable().references(Users, #id)();
  DateTimeColumn get resolvedAt => dateTime().nullable()();
  TextColumn get declineReason => text().nullable()();
  DateTimeColumn get expiresAt => dateTime().nullable()();
}

/// Clock-in / clock-out (time tracking; DB §3.2.8). The v8 columns are
/// added by ALTER TABLE (M1), so they are physically nullable.
class WorkSessions extends Table with SyncColumns {
  TextColumn get userId => text().references(Users, #id)();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  TextColumn get note => text().nullable()();

  /// The branch of the session (the main branch for v7 rows).
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get registerId => text().nullable().references(Registers, #id)();

  /// clock_button | pin_login | manual | auto_close
  TextColumn get source => text().withDefault(const Constant('manual'))();
  TextColumn get editedBy => text().nullable().references(Users, #id)();
}
