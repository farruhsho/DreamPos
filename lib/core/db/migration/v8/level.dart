// Level of the v7 -> v8 migration (E5_SCHEMA_FREEZE §4 «Защиты открытия»,
// «Повторный запуск уровня», Р-25; OQ-E5-24).
//
// Every E5 group raises [kV8MigrationLevel]. A v8 file remembers the level of
// the build that migrated (or created) it in `sync_state.schema_v8_level`:
//  * lower than this build's level -> a `migration` backup, then the same
//    idempotent v8 step again (AppDatabase.beforeOpen);
//  * higher -> the file is refused like a file of a newer schema
//    (NewerSchemaException, lib/app/newer_db_screen.dart).
import '../legacy_v7/legacy_sql.dart';

/// Migration level of this build (G1b = 1 … G10 = 14, plan Э5 §2 п. 6).
const kV8MigrationLevel = 7;

/// The schema version of the v8 files.
const kSchemaV8 = 8;

/// `sync_state` keys written by the migration (DB §5.10.4).
abstract final class V8StateKeys {
  /// Level of the build that last migrated (or created) the file.
  static const level = 'schema_v8_level';

  /// `pending` on a connected file after the local migration: the exchange
  /// with the cloud waits for the move of the store to the v8 cloud (E6;
  /// DB §4.7 п. 5, E5_SCHEMA_FREEZE Р-4).
  static const epoch = 'v8_epoch';
  static const epochPending = 'pending';
}

/// `:seed_ts` of an empty file (E5_SCHEMA_FREEZE Р-28): 2025-01-01T00:00:00Z.
/// Rows the migration creates without a source row take the latest
/// `updated_at` of the file's data instead of the device clock, so two
/// registers of one shop create identical rows.
const kV8SeedTs = 1735689600;

/// The migration level stored in [db] (null: no `sync_state` table or no
/// level key, i.e. a v7 file or a v8 file of a build before levels).
Future<int?> readV8Level(LegacySql db) async {
  final t = await db.select("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'sync_state'");
  if (t.isEmpty) return null;
  final r = await db.select('SELECT value FROM sync_state WHERE key = ?', [V8StateKeys.level]);
  return r.isEmpty ? null : int.tryParse('${r.first['value']}');
}

/// Writes the level of this build (onCreate and M12).
Future<void> writeV8Level(LegacySql db, {int level = kV8MigrationLevel}) =>
    db.exec('INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)', [V8StateKeys.level, '$level']);
