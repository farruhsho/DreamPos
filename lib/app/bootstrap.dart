import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/remote.dart' show DriftRemoteException;
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../core/app_version.g.dart';
import '../core/db/database.dart';
import '../core/db/db_location.dart';
import '../core/db/org_registry.dart';
import '../core/money.dart';
import '../core/platform/disk_space.dart';
import '../core/providers.dart';
import '../core/registries/audit_codes.g.dart';
import '../core/registries/error_codes.g.dart';
import '../domain/posting/flags.dart';
import '../modules/m01_tenancy/domain/settings_logic.dart' show deviceRegisterPrefKey;
import '../modules/m22_data/application/backup_service.dart';
import 'posting_setup.dart';

/// Why [bootstrap] did not open the database (main() shows the blocking
/// screen of lib/app/newer_db_screen.dart / migration_blocked_screen.dart).
enum DbBlock {
  /// The file was written by a newer DreamPOS (schema or migration level;
  /// bridge 1.9 item 1, E5_SCHEMA_FREEZE Р-10, Р-25).
  newer,

  /// A v7 file and a build without `build.e5_migration` (Р-26): the file is
  /// neither opened nor copied.
  migrationDisabled,

  /// P1: not enough free disk space for the migration (DB §4.3).
  diskSpace,

  /// P2: the pre-v8 copy could not be made (DB §4.3); nothing started.
  backupFailed,

  /// P6: required references to missing rows (Р-29); nothing was written.
  dangling,

  /// The migration failed and rolled back: the file is still the v7 file.
  migrationFailed,

  /// F-1 (SA ПР-103): the file holds another organization than the device's
  /// registry entry for its path.
  orgMismatch,
}

/// What [bootstrap] prepared before the first frame: the open database and
/// the UI language, handed to the root `ProviderScope` as [overrides].
///
/// When the database cannot be opened ([block]) nothing was opened or
/// written: [db] is null and main() shows the blocking screen.
class Bootstrap {
  const Bootstrap({
    required this.db,
    required this.uiLocale,
    required this.restored,
    this.newerSchema,
    this.migrationBackup,
    this.block,
    this.fileSchema,
    this.diagnostics,
    this.needBytes,
    this.count,
  });

  final AppDatabase? db;

  /// UI language (device preference, default `ru`).
  final String uiLocale;

  /// A pending backup restore was applied on this start.
  final bool restored;

  /// `PRAGMA user_version` of a database file newer than this build's
  /// schema; the file was not opened (and not written).
  final int? newerSchema;

  /// Copy of the database taken before drift upgrades its schema (ПР‑134;
  /// the pre-v8 copy for a v7 file, P2).
  final File? migrationBackup;

  /// Why the database was not opened (null: opened).
  final DbBlock? block;

  /// Schema label of the file for the blocking screens (`7`, `8.3`).
  final String? fileSchema;

  /// «Скопировать диагностику» text of a failed migration (no personal data).
  final String? diagnostics;

  /// P1: free space the migration needs, bytes.
  final int? needBytes;

  /// P6: number of rows with a required reference to a missing row.
  final int? count;

  /// The database is not opened: only the blocking screen.
  bool get blocked => block != null;

  List<Override> get overrides => [
        databaseProvider.overrideWithValue(db!),
        uiLocaleProvider.overrideWith(() => UiLocaleNotifier(uiLocale)),
      ];
}

/// State of the database file before drift opens it.
enum DbFileState {
  /// No file (or a file without a schema yet): drift creates it.
  missing,

  /// Same schema as this build (a lower migration level of a v8 file is
  /// upgraded on open, after a copy).
  current,

  /// An older schema: the v8 migration runs (the pre-v8 copy was taken).
  older,

  /// A newer schema or migration level: this build must not open it.
  newer,

  /// An older schema and a build without `build.e5_migration` (Р-26).
  migrationDisabled,

  /// An older schema and too little free disk space (P1).
  diskSpace,

  /// An older schema and the pre-v8 copy failed (P2).
  backupFailed,

  /// The version could not be read; drift opens it as before.
  unreadable,
}

/// Result of [checkDatabaseFile].
typedef DbFileCheck = ({DbFileState state, int? userVersion, File? backup, int? level, int? needBytes});

/// Free space factor of P1 (DB §4.3): 2.5 x (file + `-wal`).
const migrationSpaceFactor = 2.5;

/// Reads `PRAGMA user_version` and the v8 migration level of the database at
/// [dbPath] through a READ-ONLY connection (package:sqlite3, before drift), so
/// a newer file is never written. An older (v7) file: with [migrationEnabled]
/// P1 checks the free space and P2 copies it to `pre-v8-<ts>.sqlite` in
/// [backupsDir] (DB §4.3, E5_SCHEMA_FREEZE Р-23); without it nothing is
/// copied and the file is not opened (Р-26).
Future<DbFileCheck> checkDatabaseFile({
  required String dbPath,
  required Future<Directory> Function() backupsDir,
  int schemaVersion = kSchemaVersion,
  int migrationLevel = kV8MigrationLevel,
  String version = kAppVersion,
  bool migrationEnabled = kE5MigrationEnabled,
  int? Function(String dir) freeSpace = freeDiskSpace,
  DateTime? now,
}) async {
  DbFileCheck result(DbFileState s, {int? uv, File? backup, int? level, int? need}) =>
      (state: s, userVersion: uv, backup: backup, level: level, needBytes: need);
  final f = File(dbPath);
  if (!await f.exists()) return result(DbFileState.missing);
  final int uv;
  int? level;
  try {
    final c = sql.sqlite3.open(dbPath, mode: sql.OpenMode.readOnly);
    try {
      uv = c.userVersion;
      final st = c.select("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'sync_state'");
      if (st.isNotEmpty) {
        final r = c.select('SELECT value FROM sync_state WHERE key = ?', [V8StateKeys.level]);
        if (r.isNotEmpty) level = int.tryParse('${r.first['value']}');
      }
    } finally {
      c.dispose();
    }
  } catch (e) {
    debugPrint('Bootstrap: user_version not readable: $e');
    return result(DbFileState.unreadable);
  }
  if (uv == 0) return result(DbFileState.missing, uv: 0);
  if (uv > schemaVersion) return result(DbFileState.newer, uv: uv);
  if (uv == schemaVersion) {
    if (level != null && level > migrationLevel) return result(DbFileState.newer, uv: uv, level: level);
    return result(DbFileState.current, uv: uv, level: level);
  }
  if (!migrationEnabled) return result(DbFileState.migrationDisabled, uv: uv);
  // P1: free space for the copy, the migration and its journal.
  final wal = File('$dbPath-wal');
  final size = await f.length() + (await wal.exists() ? await wal.length() : 0);
  final need = (size * migrationSpaceFactor).ceil();
  final free = freeSpace(p.dirname(dbPath));
  if (free != null && free < need) return result(DbFileState.diskSpace, uv: uv, need: need);
  // P2: the pre-v8 copy, never pruned.
  File? backup;
  try {
    backup = await BackupService.snapshotFileBeforeMigration(
      dbFile: f,
      backupsDir: await backupsDir(),
      version: 'v$uv-to-$version',
      vacuumInto: vacuumIntoReadOnly,
      now: now,
      reason: AutoBackupReasons.preV8,
    );
  } catch (e) {
    debugPrint('Bootstrap: backup before migration failed: $e');
  }
  if (backup == null) return result(DbFileState.backupFailed, uv: uv);
  return result(DbFileState.older, uv: uv, backup: backup);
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

Future<OrgRegistry?> _defaultRegistry() async => OrgRegistry.inDir(await DbLocation.dataDir());

/// The error a migration threw, through drift's isolate wrapper.
Object _rootCause(Object e) => e is DriftRemoteException ? _rootCause(e.remoteCause) : e;

/// Composition root (SA §2.4 RP‑4, §2.6): everything that must happen before
/// the first frame, in this order:
/// 1. apply a pending backup restore (before the database is opened);
/// 2. check the schema version and migration level of the file (read-only):
///    a newer file stops here (bridge 1.9); a v7 file stops here unless the
///    build migrates (Р-26), otherwise P1 (free space) and P2 (pre-v8 copy);
/// 3. register the posting kernel, open the database — the v7 -> v8
///    migration runs with the register binding of SharedPreferences (P3) and
///    the organization of the device registry (Р-24); a failure rolls back
///    and stops here (the file stays v7);
/// 4. record the migrated organization in the registry (F-2), or check a
///    v8 file against it (F-1); audit the applied restore / copy;
/// 5. load the currency, so amounts never flash in the wrong format;
/// 6. read the UI language.
///
/// The parameters replace the platform pieces in tests. [checkDb] failing
/// (no platform paths in a test) is the same as an unreadable file.
// TODO(E5 G10): demo organization, switching organizations and a
// ProviderContainer per active organization (RP‑3).
// TODO(E14): load the licence state for guard G4.
Future<Bootstrap> bootstrap({
  Future<bool> Function()? applyRestore,
  Future<DbFileCheck> Function()? checkDb,
  AppDatabase Function()? openDb,
  AppDatabase Function(V8MigrationInputs inputs)? openDbWith,
  Future<SharedPreferences> Function()? prefs,
  Future<OrgRegistry?> Function()? orgRegistry,
  Future<String> Function()? dbPath,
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
  String? boundRegister;
  try {
    final sp = await (prefs ?? SharedPreferences.getInstance)();
    uiLocale = sp.getString(UiLocaleNotifier.prefsKey);
    boundRegister = sp.getString(deviceRegisterPrefKey);
  } catch (_) {}
  final locale = uiLocale ?? 'ru';
  Bootstrap blockedBy(DbBlock b,
          {String? schema, int? newer, String? diagnostics, int? needBytes, int? count, File? backup}) =>
      Bootstrap(
        db: null,
        uiLocale: locale,
        restored: restored,
        block: b,
        newerSchema: newer,
        fileSchema: schema,
        diagnostics: diagnostics,
        needBytes: needBytes,
        count: count,
        migrationBackup: backup,
      );
  final uv = check?.userVersion;
  switch (check?.state) {
    case DbFileState.newer:
      return blockedBy(DbBlock.newer, newer: uv, schema: check!.level == null ? '$uv' : '$uv.${check.level}');
    case DbFileState.migrationDisabled:
      return blockedBy(DbBlock.migrationDisabled, schema: '$uv');
    case DbFileState.diskSpace:
      return blockedBy(DbBlock.diskSpace, schema: '$uv', needBytes: check!.needBytes);
    case DbFileState.backupFailed:
      return blockedBy(DbBlock.backupFailed, schema: '$uv',
          diagnostics: 'DreamPOS v8 migration failure: ${ErrorCodes.migrationBackupFailed}');
    default:
      break;
  }

  String? path;
  try {
    path = await (dbPath ?? DbLocation.dbPath)();
  } catch (_) {}
  OrgRegistry? registry;
  try {
    registry = await (orgRegistry ?? _defaultRegistry)();
  } catch (_) {}
  OrgRegistryEntry? entry;
  if (registry != null && path != null) {
    try {
      entry = await registry.entryFor(path);
    } catch (e) {
      debugPrint('Bootstrap: organization registry not read: $e');
    }
  }
  final backup = check?.backup;
  final inputs = V8MigrationInputs(
    registryOrgId: entry?.orgId,
    thisRegister: boundRegister,
    deviceName: _deviceName(),
    platform: Platform.operatingSystem,
    appVersion: kAppVersion,
    preV8Backup: backup == null
        ? null
        : PreV8Backup(
            path: backup.path,
            createdAt: (await backup.stat()).modified,
            sizeBytes: await backup.length(),
            sha256: sha256.convert(await backup.readAsBytes()).toString(),
          ),
    backupBeforeLevelRerun: path == null
        ? null
        : (reason) async {
            await BackupService.snapshotFileBeforeMigration(
              dbFile: File(path!),
              backupsDir: await _defaultBackupsDir(),
              version: 'level-$kV8MigrationLevel-$kAppVersion',
              vacuumInto: vacuumIntoReadOnly,
              reason: AutoBackupReasons.migration,
            );
          },
  );

  installPosting();
  final db = openDb != null ? openDb() : (openDbWith ?? (i) => AppDatabase(null, i))(inputs);
  try {
    // Opening runs the migration (onUpgrade / a level re-run in beforeOpen).
    await db.customSelect('SELECT 1').get();
  } catch (e) {
    final cause = _rootCause(e);
    await db.close().catchError((_) {});
    if (cause is NewerSchemaException) {
      return blockedBy(DbBlock.newer, newer: cause.userVersion, schema: cause.label);
    }
    if (cause is MigrationFailure) {
      debugPrint('Bootstrap: migration failed: ${cause.diagnostics}; cause: ${cause.cause}');
      return blockedBy(
        cause.code == ErrorCodes.migrationDanglingRequired ? DbBlock.dangling : DbBlock.migrationFailed,
        schema: '$uv',
        diagnostics: cause.diagnostics,
        count: cause.details['rows'] as int?,
        backup: backup,
      );
    }
    rethrow;
  }
  assertPostingEkSupported(db.schemaVersion);

  // F-2: a migrated organization is recorded (the file stays where it is);
  // F-1: a v8 file listed in the registry must hold the same organization.
  final report = db.lastMigrationReport;
  if (registry != null && path != null) {
    final org = await db
        .customSelect('SELECT id, environment FROM organizations WHERE deleted_at IS NULL ORDER BY created_at, id LIMIT 1')
        .getSingleOrNull();
    final orgId = org?.read<String>('id');
    if (report != null && !report.rehearsal && orgId != null) {
      try {
        await registry.record(OrgRegistryEntry(
            orgId: orgId, dbPath: path, environment: org!.read<String>('environment'), lastOpenedAt: DateTime.now()));
      } catch (e) {
        debugPrint('Bootstrap: organization registry not written: $e');
      }
    } else if (entry != null && orgId != null && orgId != entry.orgId) {
      await db.close();
      return blockedBy(DbBlock.orgMismatch,
          diagnostics: 'DreamPOS: ${ErrorCodes.orgFileMismatch} (file ${orgId.substring(0, 8)}, '
              'registry ${entry.orgId.substring(0, 8)})');
    }
  }

  if (restored) await db.audit(AuditCodes.backupRestoreApplied);
  if (backup != null) {
    await db.audit(AuditCodes.backupAuto, entity: 'backup', details: backup.uri.pathSegments.last);
  }
  Money.currency = CurrencyConfig.fromSettings(await db.allSettings());
  return Bootstrap(db: db, uiLocale: locale, restored: restored, migrationBackup: backup);
}

String _deviceName() {
  try {
    final h = Platform.localHostname.trim();
    return h.isEmpty ? 'DreamPOS' : h;
  } catch (_) {
    return 'DreamPOS';
  }
}
