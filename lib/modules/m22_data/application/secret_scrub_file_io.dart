import 'package:sqlite3/sqlite3.dart' as sql;

/// Deletes the `sync_state` rows with [keys] from the database FILE at
/// [path] (secure delete; a copied `-wal` is checkpointed into the file and
/// removed when the connection closes).
void scrubSyncKeysInFile(String path, List<String> keys) {
  final c = sql.sqlite3.open(path);
  try {
    final has = c.select("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'sync_state'");
    if (has.isEmpty) return;
    c.execute('PRAGMA secure_delete = ON');
    c.execute('DELETE FROM sync_state WHERE key IN (${List.filled(keys.length, '?').join(', ')})', keys);
  } finally {
    c.dispose();
  }
}
