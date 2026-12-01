// Build flags.
//
// `build.posting_ek` (DEVELOPMENT_ROADMAP §5.3): effect-key row ids and the
// writers of the v8 journals (money_movements, GL, gift card ledger,
// approval consumptions, outbox_events). Off in 1.x; on for good with schema
// v8 (E5 G1b; removed in E5 G9c). It never runs on a v7 database: the
// composition root calls [assertPostingEkSupported] and the engine checks it
// again. Each journal switches its new rows to effect-key ids with the E5
// group that gives the journal its v8 columns (`doc_type`, `line_no`).
library;

/// On by default since schema v8 (`--dart-define=build.posting_ek=false`
/// turns it off in a test run).
const bool kPostingEk = bool.fromEnvironment('build.posting_ek', defaultValue: true);

/// First schema version that has the tables the flag writes.
const int kPostingEkMinSchema = 8;

/// Throws when [enabled] (default [kPostingEk]) is set on a database whose
/// [schemaVersion] predates [kPostingEkMinSchema].
void assertPostingEkSupported(int schemaVersion, {bool enabled = kPostingEk}) {
  if (enabled && schemaVersion < kPostingEkMinSchema) {
    throw StateError('build.posting_ek requires schema v$kPostingEkMinSchema (database is v$schemaVersion)');
  }
}

/// Build flag `build.e5_migration` (E5_SCHEMA_FREEZE §4, Р-26; OQ-E5-27):
/// the app migrates a v7 database file to v8 on start. Off until E5 G10
/// (ONB-10 and the migration report): a build without it neither opens nor
/// changes a v7 file and asks to install the released DreamPOS. Tests and
/// the rehearsal pass `V8MigrationInputs` directly.
/// `flutter run|build --dart-define=DREAMPOS_E5_MIGRATION=true`.
const bool kE5MigrationEnabled = bool.fromEnvironment('DREAMPOS_E5_MIGRATION', defaultValue: false);

/// Build flag `build.cloud_v8`: creating or joining a cloud store from a v8
/// file (the v8 cloud model, E6; E5_SCHEMA_FREEZE Р-20). Off in E5: the
/// Firebase transport refuses both and the UI says «Перенос в новую версию
/// облака — в следующем обновлении».
const bool kCloudV8Ready = bool.fromEnvironment('build.cloud_v8', defaultValue: false);
