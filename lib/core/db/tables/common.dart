// Common pieces of the drift schema (DATABASE_SCHEMA part 1 §1.2, set S).
import 'package:drift/drift.dart';

mixin SyncColumns on Table {
  TextColumn get id => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// SQL expression: wall-clock time in epoch milliseconds (used by the sync
/// triggers and as the default of `sync_outbox.at`).
const sqlNowMs = "CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)";
