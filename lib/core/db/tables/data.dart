// Audit and service data (DATABASE_SCHEMA part 2 §5.10; M22).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
import 'package:drift/drift.dart';

import 'access.dart' show Users;
import 'common.dart';

/// Journal of sensitive actions (DB §5.10.1; E5 G2b, SA ПР-126): append-only
/// and synced since v8 («first write wins», `firstWriteWinsTables`); BEFORE
/// UPDATE / DELETE triggers abort every change except the purge of an
/// unsubscribed partition under `sync_flags.purging_partition`. Every row is a
/// link of the hash chain of its (`device_id`, partition) — partition =
/// `branch_id` or `org` (§1.11): `chain_seq`, `prev_hash`, `hash` =
/// SHA-256(prev_hash ‖ canonical JSON of the row), lib/core/db/audit_chain.dart.
/// Rows of v7 keep their `seq` in `legacy_seq` (id
/// `UUIDv5('audit_legacy:{device_id}:{seq}')`) and are never uploaded (Р-15).
@DataClassName('AuditEntry')
class AuditLog extends Table with SyncColumns {
  /// Unix seconds UTC.
  DateTimeColumn get at => dateTime().withDefault(currentDateAndTime)();
  TextColumn get branchId => text().nullable()();
  TextColumn get registerId => text().nullable()();
  TextColumn get deviceId => text()();
  TextColumn get deviceCode => text().nullable()();
  TextColumn get sessionId => text().nullable()();
  TextColumn get appVersion => text()();
  TextColumn get userId => text().nullable()();

  /// user | system | device | platform_staff | integration | cloud
  TextColumn get actorType => text().withDefault(const Constant('user'))();
  TextColumn get onBehalfOf => text().nullable().references(Users, #id)();
  TextColumn get supportSessionId => text().nullable()();
  TextColumn get approvedBy => text().nullable()();
  TextColumn get approvalRequestId => text().nullable()();

  /// Audit code (docs/phase0/registries/audit_codes.json; the 1.x codes kept).
  TextColumn get action => text()();

  /// info | warning | critical
  TextColumn get severity => text().withDefault(const Constant('info'))();
  TextColumn get entity => text().nullable()();
  TextColumn get entityId => text().nullable()();
  TextColumn get docNumber => text().nullable()();
  TextColumn get reason => text().nullable()();
  IntColumn get amountBase => integer().nullable()();

  /// Free text as in v7.
  TextColumn get details => text().nullable()();

  /// Language-neutral `{"a": {…}, "m": action}`.
  TextColumn get dataJson => text().nullable()();

  /// `seq` of a v7 row (null for rows written by v8).
  IntColumn get legacySeq => integer().nullable()();
  IntColumn get chainSeq => integer()();
  TextColumn get prevHash => text().nullable()();
  TextColumn get hash => text()();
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

  /// The partition (`org`, `branch_<id>`) this device is purging after its
  /// subscription ended: only then may `audit_log` rows of it be deleted
  /// (DB §5.10.3, UR ПР-U09; E5 G2b).
  TextColumn get purgingPartition => text().nullable()();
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

/// Sync conflicts (DB §5.10.7, SA ПР-110; E5 G2b): synced rows of the
/// partition of their entity with the deterministic id
/// `UUIDv5('conflict:{kind}:{entity}:{entity_id}:{key}')` ({key} by the kind
/// registry, docs/phase0/registries/conflict_kinds.json), so two registers
/// that find one conflict write one row. Rows of v7 got
/// `UUIDv5('conflict_legacy:{device_id}:{id}')`. `details` is the
/// language-neutral payload rendered by `ConflictText`.
@DataClassName('SyncConflict')
class SyncConflicts extends Table with SyncColumns {
  DateTimeColumn get at => dateTime().withDefault(currentDateAndTime)();
  TextColumn get detectedByDevice => text().nullable()();
  TextColumn get kind => text()();
  TextColumn get entity => text().nullable()();
  TextColumn get entityId => text().nullable()();
  TextColumn get details => text().nullable()();

  /// open | acknowledged | resolved | dismissed
  TextColumn get status => text().withDefault(const Constant('open'))();
  TextColumn get acknowledgedBy => text().nullable()();
  DateTimeColumn get acknowledgedAt => dateTime().nullable()();
  TextColumn get resolvedBy => text().nullable()();
  DateTimeColumn get resolvedAt => dateTime().nullable()();
  TextColumn get resolutionDocType => text().nullable()();
  TextColumn get resolutionDocId => text().nullable()();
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
