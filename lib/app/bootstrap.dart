import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../core/app_version.g.dart';
import '../core/db/database.dart';
import '../core/db/db_location.dart';
import '../core/money.dart';
import '../core/providers.dart';
import '../core/registries/audit_codes.g.dart';
import '../domain/posting/flags.dart';
import '../modules/m22_data/application/backup_service.dart';
import 'posting_setup.dart';

/// What [bootstrap] prepared before the first frame: the open database and
/// the UI language, handed to the root `ProviderScope` as [overrides].
///
/// When the database file was written by a NEWER DreamPOS ([newerSchema],
/// bridge 1.9 item 1) nothing was opened: [db] is null and main() shows the
/// blocking screen «База создана более новой версией DreamPOS».
class Bootstrap {
  const Bootstrap({
    required this.db,
    required this.uiLocale,
    required this.restored,
    this.newerSchema,
    this.migrationBackup,
  });

  final AppDatabase? db;

  /// UI language (device preference, default `ru`).
  final String uiLocale;

  /// A pending backup restore was applied on this start.
  final bool restored;

  /// `PRAGMA user_version` of a database file newer than this build's
  /// schema; the file was not opened (and not written).
  final int? newerSchema;

  /// Copy of the database taken before drift upgrades its schema (ПР‑134).
  final File? migrationBackup;

  /// The database belongs to a newer DreamPOS: only the blocking screen.
  bool get blocked => newerSchema != null;

  List<Override> get overrides => [
        databaseProvider.overrideWithValue(db!),
        uiLocaleProvider.overrideWith(() => UiLocaleNotifier(uiLocale)),
      ];
}

/// State of the database file before drift opens it.
enum DbFileState {
  /// No file (or a file without a schema yet): drift creates it.
  missing,

  /// Same schema as this build.
  current,

  /// An older schema: drift migrates it (a copy was taken first).
  older,

  /// A newer schema: this build must not open it (bridge 1.9 item 1).
  newer,

  /// The version could not be read; drift opens it as before.
  unreadable,
}

/// Result of [checkDatabaseFile].
typedef DbFileCheck = ({DbFileState state, int? userVersion, File? backup});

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

Future<DbFileCheck> _defaultCheck() async =>
    checkDatabaseFile(dbPath: await DbLocation.dbPath(), backupsDir: _defaultBackupsDir);

/// Composition root (SA §2.4 RP‑4, §2.6): everything that must happen before
/// the first frame, in this order:
/// 1. apply a pending backup restore (before the database is opened);
/// 2. check the schema version of the file (read-only): a newer file stops
///    here (bridge 1.9), an older one is copied (ПР‑134);
/// 3. register the posting kernel, open the database (build.posting_ek
///    refuses a database below v8) and audit the applied restore;
/// 4. load the currency, so amounts never flash in the wrong format;
/// 5. read the UI language.
///
/// The parameters replace the platform pieces in tests. [checkDb] failing
/// (no platform paths in a test) is the same as an unreadable file.
// TODO(E5): org registry — one database file per organization and a
// ProviderContainer per active organization (RP‑3).
// TODO(E14): load the licence state for guard G4.
Future<Bootstrap> bootstrap({
  Future<bool> Function()? applyRestore,
  Future<DbFileCheck> Function()? checkDb,
  AppDatabase Function()? openDb,
  Future<SharedPreferences> Function()? prefs,
}) async {
  // Must run before the DB is opened (see DbLocation docs).
  final restored = await (applyRestore ?? DbLocation.applyPendingRestore)();
  DbFileCheck? check;
  try {
    check = await (checkDb ?? _defaultCheck)();
  } catch (e) {
    debugPrint('Bootstrap: database file not checked: $e');
  }
  String? uiLocale;
  try {
    uiLocale = (await (prefs ?? SharedPreferences.getInstance)()).getString(UiLocaleNotifier.prefsKey);
  } catch (_) {}
  if (check?.state == DbFileState.newer) {
    return Bootstrap(db: null, uiLocale: uiLocale ?? 'ru', restored: restored, newerSchema: check!.userVersion);
  }
  installPosting();
  final db = (openDb ?? AppDatabase.new)();
  assertPostingEkSupported(db.schemaVersion);
  if (restored) await db.audit(AuditCodes.backupRestoreApplied);
  final backup = check?.backup;
  if (backup != null) {
    await db.audit(AuditCodes.backupAuto, entity: 'backup', details: backup.uri.pathSegments.last);
  }
  final settings = await db.select(db.settings).get();
  Money.currency = CurrencyConfig.fromSettings({for (final s in settings) s.key: s.value});
  return Bootstrap(db: db, uiLocale: uiLocale ?? 'ru', restored: restored, migrationBackup: backup);
}
