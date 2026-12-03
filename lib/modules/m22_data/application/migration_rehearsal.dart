// Rehearsal of the v7 -> v8 migration (DB §4.3, RM §6.3; E5_SCHEMA_FREEZE §4
// «Репетиция», E5 G1b): the migration runs on a copy in a temporary folder
// and returns its report (incl. the P6 refusal list), with NO side effect
// outside that folder:
//  * the live file, its `-wal` / `-shm`, `parked_carts.json`, the backups
//    folder and SharedPreferences are only read (the live files are copied
//    byte for byte; nothing opens them with SQLite);
//  * no backup callback, no pruning, no organization registry entry, no
//    network, no step 25 (parked carts, E5 G7b);
//  * only its own temporary folder is deleted.
// The ONB-10 screen (E5 G10) shows the report before the real migration.
import 'dart:io';

import 'package:drift/native.dart';
import 'package:drift/remote.dart' show DriftRemoteException;
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sql;

import '../../../core/db/database.dart';
import '../../../core/db/sql_functions.dart';

/// Result of [rehearseMigration]: the report (with `failureCode` when the
/// real migration would fail or not start) and the diagnostics of a failure.
final class RehearsalResult {
  const RehearsalResult(this.report, {this.failure});

  final MigrationReport? report;
  final MigrationFailure? failure;

  bool get ok => failure == null && report != null;
}

/// Runs the migration of the database at [dbPath] on a copy. [inputs] are
/// the inputs the real run would get (register binding, organization of the
/// registry, decisions); the rehearsal flag is set and the backup callback
/// removed. [tempRoot] (default: the system temp folder) holds the copy.
Future<RehearsalResult> rehearseMigration({
  required String dbPath,
  V8MigrationInputs inputs = const V8MigrationInputs(),
  Directory? tempRoot,
}) async {
  final dir = await (tempRoot ?? Directory.systemTemp).createTemp('dreampos_rehearsal_');
  try {
    // Byte copy of the file and its WAL (never opened in place: a reader
    // would touch the shared-memory index of a live file).
    final src = p.join(dir.path, 'source.sqlite');
    await File(dbPath).copy(src);
    final wal = File('$dbPath-wal');
    if (await wal.exists()) await wal.copy('$src-wal');
    // A compact copy through a read-only connection (the WAL of the source
    // copy is read, nothing is written to it).
    final copy = p.join(dir.path, 'rehearsal.sqlite');
    final ro = sql.sqlite3.open(src, mode: sql.OpenMode.readOnly);
    try {
      ro.execute('VACUUM INTO ?', [copy]);
    } finally {
      ro.dispose();
    }
    MigrationReport? report;
    final db = AppDatabase(
      NativeDatabase(File(copy), setup: registerSqlFunctions),
      inputs.copyWith(rehearsal: true, clearBackup: true, onReport: (r) => report = r),
    );
    try {
      await db.customSelect('SELECT 1').get();
    } catch (e) {
      final cause = e is DriftRemoteException ? e.remoteCause : e;
      if (cause is MigrationFailure) return RehearsalResult(report, failure: cause);
      rethrow;
    } finally {
      await db.close();
    }
    return RehearsalResult(report ?? db.lastMigrationReport);
  } finally {
    try {
      await dir.delete(recursive: true);
    } catch (_) {
      // a file still held on Windows: the system temp folder is cleaned later
    }
  }
}
