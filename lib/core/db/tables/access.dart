// Users, roles, access (DATABASE_SCHEMA part 1 §3.2; M03, M16).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
import 'package:drift/drift.dart';

import 'common.dart';

/// Staff. Role: owner | admin | manager | cashier | storekeeper.
class Users extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 120)();
  TextColumn get phone => text().nullable()();
  TextColumn get role => text()();
  TextColumn get pinHash => text()();
  TextColumn get pinSalt => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  /// Max manual discount percent this user may grant without approval.
  RealColumn get maxDiscountPercent => real().withDefault(const Constant(0))();
  /// Monthly sales plan in minor units (0 = none).
  IntColumn get salesPlan => integer().withDefault(const Constant(0))();
  /// Commission percent from own sales (seller motivation).
  RealColumn get commissionPercent => real().withDefault(const Constant(0))();
  DateTimeColumn get lastLoginAt => dateTime().nullable()();
  IntColumn get failedPinAttempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get lockedUntil => dateTime().nullable()();
}

/// Clock-in / clock-out (time tracking).
class WorkSessions extends Table with SyncColumns {
  TextColumn get userId => text().references(Users, #id)();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  TextColumn get note => text().nullable()();
}
