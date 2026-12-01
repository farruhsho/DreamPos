// Database file checks before drift opens it (native build only: the web
// build has no file to read before opening, see bootstrap_db_web.dart).
// Moved unchanged from bootstrap.dart so the web build never compiles the
// FFI API of package:sqlite3.
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../core/app_version.g.dart';
import '../core/db/db_location.dart';
import '../modules/m22_data/application/backup_service.dart';
import 'bootstrap.dart' show DbFileCheck, DbFileState;

/// Reads `PRAGMA user_version` of the database at [dbPath] through a
/// READ-ONLY connection (package:sqlite3, before drift), so a newer file is
/// never written. An older file is copied first (ПР‑134,
/// `auto-before-migration-<version>-<ts>.sqlite` in [backupsDir]); a failed
/// copy is logged and the start continues (the migration steps are
/// transactional).
Future<DbFileCheck> checkDatabaseFile({
  required String dbPath,
  required Future<Directory> Function() backupsDir,
  int schemaVersion = kSchemaVersion,
  String version = kAppVersion,
  DateTime? now,
}) async {
  final f = File(dbPath);
  if (!await f.exists()) return (state: DbFileState.missing, userVersion: null, backup: null);
  final int uv;
  try {
    final c = sql.sqlite3.open(dbPath, mode: sql.OpenMode.readOnly);
    try {
      uv = c.userVersion;
    } finally {
      c.dispose();
    }
  } catch (e) {
    debugPrint('Bootstrap: user_version not readable: $e');
    return (state: DbFileState.unreadable, userVersion: null, backup: null);
  }
  if (uv == 0) return (state: DbFileState.missing, userVersion: 0, backup: null);
  if (uv > schemaVersion) return (state: DbFileState.newer, userVersion: uv, backup: null);
  if (uv == schemaVersion) return (state: DbFileState.current, userVersion: uv, backup: null);
  File? backup;
  try {
    backup = await BackupService.snapshotFileBeforeMigration(
      dbFile: f,
      backupsDir: await backupsDir(),
      version: 'v$uv-to-$version',
      vacuumInto: vacuumIntoReadOnly,
      now: now,
    );
  } catch (e) {
    debugPrint('Bootstrap: backup before migration failed: $e');
  }
  return (state: DbFileState.older, userVersion: uv, backup: backup);
}

/// `VACUUM INTO` [target] from a read-only connection to [source].
@visibleForTesting
File vacuumIntoReadOnly(String source, String target) {
  final c = sql.sqlite3.open(source, mode: sql.OpenMode.readOnly);
  try {
    c.execute('VACUUM INTO ?', [target]);
  } finally {
    c.dispose();
  }
  return File(target);
}

Future<Directory> _defaultBackupsDir() async =>
    Directory('${(await getApplicationDocumentsDirectory()).path}${Platform.pathSeparator}DreamPOS${Platform.pathSeparator}backups');

/// The check of the real database file (bootstrap's default).
Future<DbFileCheck> defaultCheckDatabase() async =>
    checkDatabaseFile(dbPath: await DbLocation.dbPath(), backupsDir: _defaultBackupsDir);

