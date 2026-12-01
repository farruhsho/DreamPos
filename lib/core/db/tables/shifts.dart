// Shifts and cash (DATABASE_SCHEMA part 2 §5.2; M14).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
import 'package:drift/drift.dart';

import 'common.dart';
import 'access.dart';

/// Cash register shift. status: open | closed
class Shifts extends Table with SyncColumns {
  IntColumn get number => integer()();
  /// Register code (`A`, `B`…) when sync is on, else null (D-025). Display: `docNo`.
  TextColumn get deviceCode => text().nullable()();
  TextColumn get registerId => text().nullable()();
  TextColumn get openedBy => text().references(Users, #id)();
  TextColumn get closedBy => text().nullable()();
  DateTimeColumn get openedAt => dateTime()();
  DateTimeColumn get closedAt => dateTime().nullable()();
  IntColumn get openingCash => integer().withDefault(const Constant(0))();
  IntColumn get expectedCash => integer().nullable()();
  IntColumn get countedCash => integer().nullable()();
  TextColumn get status => text().withDefault(const Constant('open'))();
  TextColumn get note => text().nullable()();
}

/// Cash in/out not tied to a sale. kind: pay_in | pay_out | expense | collection
class CashMovements extends Table with SyncColumns {
  TextColumn get shiftId => text().references(Shifts, #id)();
  TextColumn get kind => text()();
  IntColumn get amount => integer()(); // positive; sign derived from kind
  TextColumn get reason => text().nullable()();
  TextColumn get expenseCategory => text().nullable()();
  TextColumn get userId => text().nullable()();
}
