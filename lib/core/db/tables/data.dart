// Audit and service data (DATABASE_SCHEMA part 2 §5.10; M22).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
import 'package:drift/drift.dart';

import 'common.dart';

/// Immutable audit trail of sensitive actions.
@DataClassName('AuditEntry')
class AuditLog extends Table {
  IntColumn get seq => integer().autoIncrement()();
  DateTimeColumn get at => dateTime().withDefault(currentDateAndTime)();
  TextColumn get userId => text().nullable()();
  TextColumn get action => text()();
  TextColumn get entity => text().nullable()();
  TextColumn get entityId => text().nullable()();
  TextColumn get details => text().nullable()();
}

/// Sync outbox (D-025). Written only by the SQLite triggers created from
/// `lib/core/sync/sync_tables.dart` (one row per insert/update/delete of a
/// synced row). Local-only table.
///
/// `at` is epoch **milliseconds** since schema v5. Up to v4 it was a drift
/// DateTime (INTEGER epoch seconds); both are SQLite INTEGER columns, so the
/// column was kept and the v5 upgrade multiplies the old values by 1000. On a
/// database created before v5 the column DEFAULT still yields seconds, but
/// nothing inserts without `at` any more (the triggers always pass it).
class SyncOutbox extends Table {
  IntColumn get seq => integer().autoIncrement()();
  TextColumn get entity => text()();
  TextColumn get entityId => text()();
  TextColumn get op => text()(); // upsert | stat | delete (see sync_tables.dart statColumns)
  IntColumn get at => integer().withDefault(const CustomExpression<int>(sqlNowMs))();
  DateTimeColumn get syncedAt => dateTime().nullable()();
}

/// One-row flag table read by the sync triggers: `applying = 1` suppresses
/// outbox writes while the sync engine applies remote changes or recomputes
/// caches (a normal table because triggers cannot read TEMP objects).
/// Local-only. Use `AppDatabase.withSyncSuppressed`.
@DataClassName('SyncFlag')
class SyncFlags extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  IntColumn get applying => integer().withDefault(const Constant(0))();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Device-local sync bookkeeping (key/value): device_id, hlc, pull_cursor,
/// store_id, last_push_at, last_pull_at, last_error, tokens… Local-only.
@DataClassName('SyncStateEntry')
class SyncState extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Version (hybrid logical clock) and device that produced the current local
/// row of a synced entity. Local-only.
@DataClassName('SyncRowVersion')
class SyncRowVersions extends Table {
  TextColumn get entity => text()();
  TextColumn get entityId => text()();
  IntColumn get version => integer()();
  TextColumn get deviceId => text()();
  @override
  Set<Column<Object>> get primaryKey => {entity, entityId};
}

/// Local log of sync conflicts / normalisation findings shown on the sync
/// screen. kind: unique_barcode | unique_card | unique_gift_code |
/// negative_stock | negative_gift_balance | negative_bonus | normalize …
/// Local-only.
@DataClassName('SyncConflict')
class SyncConflicts extends Table {
  IntColumn get id => integer().autoIncrement()();
  DateTimeColumn get at => dateTime().withDefault(currentDateAndTime)();
  TextColumn get kind => text()();
  TextColumn get entity => text().nullable()();
  TextColumn get entityId => text().nullable()();
  TextColumn get details => text().nullable()();
  BoolColumn get resolved => boolean().withDefault(const Constant(false))();
}

/// Monotonic document counters (receipt numbers etc.).
class Counters extends Table {
  TextColumn get name => text()();
  IntColumn get value => integer()();
  @override
  Set<Column<Object>> get primaryKey => {name};
}

/// Import / export jobs and internal jobs of the app (DB §5.10.9). Local.
/// `kind = migration_report`: the report of the v7 -> v8 migration (DB §8.6);
/// `options_json` holds the migration decisions, `errors_json` the report.
@DataClassName('ImportJob')
class ImportJobs extends Table {
  TextColumn get id => text()();

  /// import | export | internal
  TextColumn get direction => text()();
  TextColumn get kind => text()();

  /// csv | xlsx | moysklad | onec | app | other
  TextColumn get source => text()();
  TextColumn get fileName => text().nullable()();
  TextColumn get fileSha256 => text().nullable()();
  TextColumn get optionsJson => text().nullable()();

  /// pending | validating | ready | running | completed | failed | cancelled
  TextColumn get status => text()();
  IntColumn get rowsTotal => integer().withDefault(const Constant(0))();
  IntColumn get rowsOk => integer().withDefault(const Constant(0))();
  IntColumn get rowsFailed => integer().withDefault(const Constant(0))();
  TextColumn get errorsJson => text().nullable()();
  TextColumn get resultDocIdsJson => text().nullable()();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get startedAt => dateTime().nullable()();
  DateTimeColumn get finishedAt => dateTime().nullable()();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Registry of the backups of this file (DB §5.10.10). Local.
/// kind: manual | auto_daily | pre_migration | pre_restore
@DataClassName('BackupRecord')
class Backups extends Table {
  TextColumn get id => text()();
  TextColumn get kind => text()();
  TextColumn get path => text()();
  IntColumn get sizeBytes => integer().nullable()();
  TextColumn get sha256 => text().nullable()();
  IntColumn get schemaVersion => integer()();
  TextColumn get appVersion => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get verifiedAt => dateTime().nullable()();
  DateTimeColumn get cloudUploadedAt => dateTime().nullable()();
  DateTimeColumn get restoredAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// «This row came from v7» (E5_SCHEMA_FREEZE §2.12, Р-27): rows of shifts,
/// sales, gift cards and their sales, returns that the v7 -> v8 migration
/// carried over. The aggregate steps of the migration (and a re-run of a
/// migration level) act only on these rows. Local; never dropped.
@DataClassName('V8LegacyRow')
class V8LegacyRows extends Table {
  /// `table_name` (the drift getter `tableName` is taken by [Table]).
  TextColumn get sourceTable => text().named('table_name')();
  TextColumn get rowId => text()();
  @override
  Set<Column<Object>> get primaryKey => {sourceTable, rowId};
  @override
  bool get withoutRowId => true;
}
