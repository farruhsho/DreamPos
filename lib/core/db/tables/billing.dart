// Subscription on the client side (DATABASE_SCHEMA part 2 §5.11; M19, M20).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
// v8 (E5 G2b, E5_SCHEMA_FREEZE §2.12, SUB-5): the license cache, usage and
// platform config are local; the holds «out of the limit» and the module
// switches are synced rows of the partition `org`. In E5 only the migration
// and OrgFactory write here (the local `comp` license of ПР-СУБ-14, Р-6, and
// the measured usage); LicenseService / EntitlementService come with E14.
import 'package:drift/drift.dart';

import 'access.dart' show Users;
import 'common.dart';

/// The license this device works under offline (DB §5.11.1). Local.
@DataClassName('LicenseCacheEntry')
class LicenseCache extends Table {
  TextColumn get key => text().withDefault(const Constant('current'))();
  TextColumn get orgId => text()();

  /// signed_token | unsigned_doc | local_trial
  TextColumn get source => text()();
  TextColumn get token => text().nullable()();
  TextColumn get kid => text().nullable()();
  BoolColumn get signatureValid => boolean().withDefault(const Constant(false))();
  TextColumn get claimsJson => text()();

  /// trialing | active | past_due | restricted | suspended | cancelled | archived
  TextColumn get status => text()();
  TextColumn get planCode => text().nullable()();
  IntColumn get planVersion => integer().nullable()();
  TextColumn get featuresJson => text()();
  TextColumn get limitsJson => text()();
  DateTimeColumn get issuedAt => dateTime()();
  DateTimeColumn get validUntil => dateTime()();
  DateTimeColumn get graceUntil => dateTime()();
  DateTimeColumn get fetchedAt => dateTime()();
  DateTimeColumn get serverTimeHighWater => dateTime()();
  IntColumn get rev => integer().withDefault(const Constant(0))();
  IntColumn get maxRevSeen => integer().withDefault(const Constant(0))();
  DateTimeColumn get statusSince => dateTime().nullable()();
  DateTimeColumn get statusUntil => dateTime().nullable()();
  DateTimeColumn get paidUntil => dateTime().nullable()();
  DateTimeColumn get pastDueSince => dateTime().nullable()();
  DateTimeColumn get archiveAfter => dateTime().nullable()();
  DateTimeColumn get graceExtensionUntil => dateTime().nullable()();
  DateTimeColumn get dunningPausedUntil => dateTime().nullable()();
  BoolColumn get cancelAtPeriodEnd => boolean().withDefault(const Constant(false))();
  TextColumn get chainJson => text().nullable()();
  TextColumn get pendingChangeJson => text().nullable()();
  DateTimeColumn get holdsGraceUntil => dateTime().nullable()();
  DateTimeColumn get noticePauseUntil => dateTime().nullable()();
  DateTimeColumn get lastOnlineAt => dateTime().nullable()();
  IntColumn get offlineBusinessDays => integer().withDefault(const Constant(0))();
  IntColumn get rollbackUptimeMs => integer().nullable()();
  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Usage of the plan limits (DB §5.11.2). Local.
/// metric: branches | registers | users_active | warehouses | skus |
/// devices_active | sms_month
@DataClassName('UsageCounter')
class UsageCounters extends Table {
  TextColumn get metric => text()();
  IntColumn get value => integer()();
  IntColumn get limitValue => integer().nullable()();
  BoolColumn get overLimit => boolean().withDefault(const Constant(false))();
  DateTimeColumn get measuredAt => dateTime().nullable()();

  /// local | cloud
  TextColumn get source => text().nullable()();
  @override
  Set<Column<Object>> get primaryKey => {metric};
}

/// Cache of the platform configuration (DB §5.11.3). Local.
@DataClassName('RemoteConfigEntry')
class RemoteConfigCache extends Table {
  TextColumn get key => text()();
  TextColumn get valueJson => text()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  DateTimeColumn get fetchedAt => dateTime().nullable()();
  IntColumn get ttlSeconds => integer().withDefault(const Constant(3600))();
  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Objects held «out of the limit» (DB §5.11.4, class M, partition `org`).
/// id = `UUIDv5('entitlement_holds:{change_id}:hold:{entity_type}:{entity_id}')`.
@DataClassName('EntitlementHold')
class EntitlementHolds extends Table with SyncColumns {
  /// branch | register | warehouse | user | legal_entity
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get changeId => text()();

  /// plan_limit | offline_race
  TextColumn get reason => text()();

  /// owner | auto
  TextColumn get selectedBy => text()();
  DateTimeColumn get heldFrom => dateTime()();
  DateTimeColumn get releasedAt => dateTime().nullable()();

  /// upgrade | owner_swap | limit_override
  TextColumn get releasedReason => text().nullable()();
  TextColumn get userId => text().nullable().references(Users, #id)();
}

/// Module switches of the organization (DB §5.11.4, class M, partition
/// `org`); id = `naturalId('org_feature', feature_key)`. `entitled` is a
/// per-device cache of the license (never taken from sync).
@DataClassName('OrgFeature')
class OrgFeatures extends Table with SyncColumns {
  TextColumn get featureKey => text()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  TextColumn get setBy => text().nullable().references(Users, #id)();
  BoolColumn get entitled => boolean().withDefault(const Constant(false))();
}
