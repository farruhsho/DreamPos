// What the caller hands to the v7 -> v8 migration (DB §4.3 P3, P5; E5 G1b):
// the values that do not live in the file (the register binding of
// SharedPreferences, the org id of the device's organization registry, the
// pre-v8 backup), the ONB-10 decisions and the test hooks.
import '../legacy_v7/legacy_sql.dart';
import 'report.dart';

/// ONB-10 decision for goods with `track_stock = 0` (РВ-18 (1), OQ-E5-01;
/// applied by M4/M5, E5 G3/G4).
enum TrackStockZeroDecision { keepUntracked, makeService, trackWithZero }

/// ONB-10 credit policy for customers with limit 0 (РВ-18 (2), OQ-E5-02/25;
/// applied by step 13, E5 G8).
enum CreditPolicyDecision { dbRule, allNone, allUnlimited }

/// The ONB-10 decisions (E5_SCHEMA_FREEZE §9). The defaults are the
/// documented ones: nothing changes for the shop.
final class V8Decisions {
  const V8Decisions({
    this.trackStockZero = TrackStockZeroDecision.keepUntracked,
    this.trackStockZeroByProduct = const {},
    this.creditPolicy = CreditPolicyDecision.dbRule,
    this.taxRegime,
  });

  final TrackStockZeroDecision trackStockZero;

  /// Per-product overrides of [trackStockZero] (product id -> decision).
  final Map<String, TrackStockZeroDecision> trackStockZeroByProduct;
  final CreditPolicyDecision creditPolicy;

  /// Tax regime chosen on ONB-10; null = from the v7 VAT rate (РВ-18 (3),
  /// OQ-E5-03), confirmed by the owner later (banner).
  final String? taxRegime;

  Map<String, Object?> toJson() => {
        'track_stock_zero': trackStockZero.name,
        'track_stock_zero_by_product': {for (final e in trackStockZeroByProduct.entries) e.key: e.value.name},
        'credit_policy': creditPolicy.name,
        'tax_regime': taxRegime,
      };
}

/// The pre-v8 copy made by P2 (`backups` row `pre_migration`, Р-31).
final class PreV8Backup {
  const PreV8Backup({required this.path, required this.createdAt, this.sha256, this.sizeBytes});

  final String path;
  final DateTime createdAt;
  final String? sha256;
  final int? sizeBytes;
}

/// A test hook run after a migration step (inside the transaction).
typedef MigrationHook = Future<void> Function(LegacySql db);

/// Inputs of the v8 step (`AppDatabase([executor], v8: …)`).
final class V8MigrationInputs {
  const V8MigrationInputs({
    this.orgId,
    this.registryOrgId,
    this.thisRegister,
    this.deviceName = 'DreamPOS',
    this.platform,
    this.appVersion,
    this.decisions = const V8Decisions(),
    this.rehearsal = false,
    this.preV8Backup,
    this.backupBeforeLevelRerun,
    this.onReport,
    this.now,
    this.failAt,
    this.afterStep = const {},
    this.afterCommit,
    this.onCreate,
    this.untilLevel,
  });

  /// Organization id for a file that was never connected (tests, the
  /// rehearsal of a file whose id is known). A connected file always takes
  /// `sync_state.store_id` (Р-24).
  final String? orgId;

  /// `org_id` of the device's organization registry entry for this file's
  /// path (bootstrap, SA ПР-103 F-1/F-2): a re-migration of a restored
  /// pre-v8 copy keeps the organization's id (OQ-E5-26).
  final String? registryOrgId;

  /// The register bound to this device (SharedPreferences `register_id`,
  /// P3); ignored when the file has no live register with that id.
  final String? thisRegister;

  /// Name and platform of this device (its own `devices` row).
  final String deviceName;
  final String? platform;
  final String? appVersion;

  final V8Decisions decisions;

  /// Rehearsal on a copy (DB §4.3, RM §6.3): no side effect outside the copy.
  final bool rehearsal;

  /// The P2 copy, recorded in `backups` (M2).
  final PreV8Backup? preV8Backup;

  /// Called with the reason `migration` before a lower migration level of a
  /// v8 file is upgraded again (beforeOpen). Null: no copy (tests,
  /// rehearsal).
  final Future<void> Function(String reason)? backupBeforeLevelRerun;

  /// Receives the report of a successful run (before the transaction ends).
  final void Function(MigrationReport report)? onReport;

  /// Clock of the device's own rows (devices, backups, report, conflicts).
  final DateTime Function()? now;

  /// Test hook: fail right after the step with this id (E5 G1b tests).
  final String? failAt;

  /// Test hooks: run after the step with the key id.
  final Map<String, MigrationHook> afterStep;

  /// Test hook: runs after the migration transaction committed and before
  /// drift writes the schema version (a crash in that window).
  final Future<void> Function()? afterCommit;

  /// Runs at the end of `onCreate` of a new file (test databases seed their
  /// organization here, OrgFactory).
  final Future<void> Function(LegacySql db)? onCreate;

  /// Test hook: run only the steps and checks of the levels up to this one
  /// and record this level (a file as an earlier build of E5 left it, for
  /// the level-upgrade tests of E5_SCHEMA_FREEZE §4 «Повторный запуск
  /// уровня»). Null: this build's level.
  final int? untilLevel;

  DateTime clock() => (now ?? DateTime.now)();

  V8MigrationInputs copyWith({
    String? orgId,
    bool? rehearsal,
    Future<void> Function(String reason)? backupBeforeLevelRerun,
    bool clearBackup = false,
    void Function(MigrationReport report)? onReport,
  }) =>
      V8MigrationInputs(
        orgId: orgId ?? this.orgId,
        registryOrgId: registryOrgId,
        thisRegister: thisRegister,
        deviceName: deviceName,
        platform: platform,
        appVersion: appVersion,
        decisions: decisions,
        rehearsal: rehearsal ?? this.rehearsal,
        preV8Backup: preV8Backup,
        backupBeforeLevelRerun: clearBackup ? null : (backupBeforeLevelRerun ?? this.backupBeforeLevelRerun),
        onReport: onReport ?? this.onReport,
        now: now,
        failAt: failAt,
        afterStep: afterStep,
        afterCommit: afterCommit,
        onCreate: onCreate,
        untilLevel: untilLevel,
      );
}
