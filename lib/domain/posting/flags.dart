// Build flag `build.posting_ek` (DEVELOPMENT_ROADMAP §5.3): effect-key row
// ids and the writers of the v8 journals (money_movements, GL, gift card
// ledger, approval consumptions, outbox_events). Off in 1.x; on for good with
// schema v8 (E5). The flag never runs on a v7 database: the composition root
// calls [assertPostingEkSupported] and the engine checks it again.
library;

/// `flutter run|test --dart-define=build.posting_ek=true`.
const bool kPostingEk = bool.fromEnvironment('build.posting_ek');

/// First schema version that has the tables the flag writes.
const int kPostingEkMinSchema = 8;

/// Throws when [enabled] (default [kPostingEk]) is set on a database whose
/// [schemaVersion] predates [kPostingEkMinSchema].
void assertPostingEkSupported(int schemaVersion, {bool enabled = kPostingEk}) {
  if (enabled && schemaVersion < kPostingEkMinSchema) {
    throw StateError('build.posting_ek requires schema v$kPostingEkMinSchema (database is v$schemaVersion)');
  }
}
