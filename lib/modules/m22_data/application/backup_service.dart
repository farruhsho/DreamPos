import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;

import '../../../core/app_version.g.dart' show kSchemaVersion;
import '../../../core/db/database.dart';
import '../../../core/db/db_location.dart';
import '../../../core/db/web_db.dart';
import '../../../core/db/web_db_ops.dart';
import '../../../core/platform/downloads.dart';
import '../../../core/money.dart';
import '../../../l10n/l10n.dart';
import '../../m01_tenancy/domain/settings_logic.dart';
import '../../../core/registries/audit_codes.g.dart';
import 'secret_scrub_file.dart';

/// File name of the live database (see core `DbLocation`).
const databaseFileName = DbLocation.fileName;

/// Suffix of the staged restore file placed next to the database. It must
/// match `DbLocation.pendingRestoreFile()`, which main.dart applies before the
/// database is opened (`DbLocation.applyPendingRestore`).
const pendingRestoreSuffix = '.restore';

/// Reasons of the automatic backups (SA ПР‑134).
abstract final class AutoBackupReasons {
  static const update = 'update';
  static const migration = 'migration';
}

String _two(int v) => v.toString().padLeft(2, '0');

/// `auto-before-<reason>-<version>-<YYYYMMDD-HHMMSS>.sqlite`.
String autoBackupFileName(String reason, String version, DateTime t) {
  assert(RegExp(r'^[a-z]+$').hasMatch(reason));
  final v = version.replaceAll(RegExp(r'[^0-9A-Za-z.+-]'), '_');
  return 'auto-before-$reason-$v-${t.year}${_two(t.month)}${_two(t.day)}-${_two(t.hour)}${_two(t.minute)}${_two(t.second)}.sqlite';
}

/// `auto-daily-<YYYYMMDD-HHMMSS>.sqlite`: the daily automatic backup
/// (setting `auto_backup_daily`); only the newest
/// [BackupService.dailyBackupKeep] are kept.
String dailyBackupFileName(DateTime t) =>
    'auto-daily-${t.year}${_two(t.month)}${_two(t.day)}-${_two(t.hour)}${_two(t.minute)}${_two(t.second)}.sqlite';

final _dailyRe = RegExp(r'^auto-daily-(\d{8}-\d{6})(?:-(\d+))?\.sqlite$');

/// True for a daily automatic backup's file name.
bool isDailyBackupName(String name) => _dailyRe.hasMatch(name);

final _autoRe = RegExp(r'^auto-before-([a-z]+)-.+-(\d{8}-\d{6})(?:-(\d+))?\.sqlite$');

/// Reason of an automatic backup file name; null for other files.
String? autoBackupReasonOf(String name) => _autoRe.firstMatch(name)?.group(1);

/// Chronological sort key of an automatic backup file name (time stamp,
/// then the `-N` suffix of a second backup in the same second).
String _autoSortKey(String name) {
  final m = _autoRe.firstMatch(name);
  if (m == null) return '';
  return '${m.group(2)}-${(m.group(3) ?? '1').padLeft(4, '0')}';
}

class BackupInfo {
  BackupInfo(this.file, this.size, this.modified);
  final File file;
  final int size;
  final DateTime modified;
  String get name => p.basename(file.path);
  DateTime get date => backupDateFromName(name) ?? modified;
}

/// Backups, restore staging and CSV exports. [documentsDir] (backups and
/// exports live in `<Documents>/DreamPOS/...`) and [dbPath] (the live DB in
/// the app-support dir, see `DbLocation`) are injected so tests can use a
/// temp directory instead of path_provider.
///
/// Product photos (M04, files in `DbLocation.photosDirFor(db)`) go into a
/// sibling folder of the backup file, `<backup name>.photos/`, and are staged
/// for restore as `product_photos.restore` next to the DB. A backup without
/// that folder (made before photos existed) restores the DB only and keeps
/// the current photos.
///
/// Photos are not essential: a photo that cannot be copied into a backup is
/// skipped (and logged), it never fails the DB backup. Staging a restore is
/// all or nothing: if the photos cannot be staged, nothing new is staged.
///
/// Parked receipts (CANON §22 #11, `DbLocation.parkedFileFor(db)`) are copied
/// the same way to `<backup name>.parked.json` (best effort) and staged as
/// `parked_carts.json.restore` together with the DB. A backup without that
/// file restores the DB and keeps the current parked list.
class BackupService {
  BackupService(this.db, this.documentsDir,
      {Future<String> Function()? dbPath, Future<void> Function(File from, String to)? copyFile})
      : dbPath = dbPath ?? DbLocation.dbPath,
        _copyFile = copyFile ?? _defaultCopy;
  final AppDatabase db;
  final Future<Directory> Function() documentsDir;
  final Future<String> Function() dbPath;

  /// File copy used for photos (injected in tests to simulate IO errors).
  final Future<void> Function(File from, String to) _copyFile;
  static Future<void> _defaultCopy(File from, String to) => from.copy(to);

  /// Live photo folder (next to the DB).
  Future<Directory> photosDir() async => DbLocation.photosDirFor(await dbPath());

  /// Photo folder of [backup] (may not exist: old backups, no photos).
  Directory backupPhotosDir(BackupInfo backup) =>
      Directory(p.join(p.dirname(backup.file.path), '${p.basenameWithoutExtension(backup.file.path)}.photos'));

  /// Live parked receipts file (next to the DB).
  Future<File> parkedFile() async => DbLocation.parkedFileFor(await dbPath());

  /// Parked receipts of [backup] (may not exist: old backups).
  File backupParkedFile(BackupInfo backup) =>
      File(p.join(p.dirname(backup.file.path), '${p.basenameWithoutExtension(backup.file.path)}.parked.json'));

  /// Parked receipts staged for restore (`DbLocation.applyPendingRestore`).
  Future<File> pendingParkedFile() async => DbLocation.pendingParkedFileFor(await dbPath());

  /// Photo folder staged for restore (`DbLocation.applyPendingRestore`).
  Future<Directory> pendingPhotosDir() async =>
      Directory('${(await photosDir()).path}${DbLocation.photosRestoreSuffix}');

  /// Copies the files of [from] (flat folder) into a fresh [to]; returns the
  /// number of files. With [bestEffort] a file that cannot be copied (locked,
  /// deleted meanwhile) is skipped and logged; otherwise the error escapes.
  Future<int> _copyFlat(Directory from, Directory to, {bool bestEffort = false}) async {
    if (await to.exists()) await to.delete(recursive: true);
    await to.create(recursive: true);
    var n = 0;
    if (!await from.exists()) return 0;
    await for (final e in from.list(followLinks: false)) {
      if (e is File && !e.path.endsWith('.tmp')) {
        try {
          await _copyFile(e, p.join(to.path, p.basename(e.path)));
          n++;
        } catch (err) {
          if (!bestEffort) rethrow;
          debugPrint('Backup: photo ${p.basename(e.path)} skipped: $err');
        }
      }
    }
    return n;
  }

  static Future<void> _deleteQuietly(FileSystemEntity e) async {
    try {
      if (await e.exists()) await e.delete(recursive: true);
    } catch (_) {/* best effort cleanup */}
  }

  Future<Directory> _sub(List<String> parts) async {
    final d = Directory(p.joinAll([(await documentsDir()).path, ...parts]));
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Backups of the open store (per store profile, `DbLocation`).
  Future<Directory> backupsDir() => _sub(DbLocation.backupsSubPath());
  Future<Directory> exportsDir() => _sub(['DreamPOS', 'exports']);

  Future<File> databaseFile() async => File(await dbPath());

  /// Same location as `DbLocation.pendingRestoreFile()` (`<db>.restore`).
  Future<File> pendingRestoreFile() async => File('${await dbPath()}$pendingRestoreSuffix');

  /// Consistent snapshot via `VACUUM INTO` (safe while the app is running).
  /// [daily]: the daily automatic backup — named `auto-daily-…` and only
  /// the newest [dailyBackupKeep] of them are kept (each holds the database
  /// and all photos: a till running for months would fill its disk).
  Future<BackupInfo> create({DateTime? now, String? userId, bool daily = false}) async {
    final t = now ?? DateTime.now();
    final dir = await backupsDir();
    String nameOf(DateTime t) => daily ? dailyBackupFileName(t) : backupFileName(t);
    var name = nameOf(t);
    var n = 2;
    while (await File(p.join(dir.path, name)).exists()) {
      name = nameOf(t).replaceFirst('.sqlite', '-${n++}.sqlite');
    }
    // The photo folder is written even when empty: it marks a backup that
    // knows about photos, so restoring it also restores "no photos". Photos
    // and parked receipts are best effort (see [_snapshot]).
    final info = await _snapshot(p.join(dir.path, name), t);
    await db.setSetting(SettingKeys.lastBackupAt, t.toUtc().toIso8601String());
    await db.audit(AuditCodes.backupCreate, userId: userId, entity: 'backup', details: name);
    if (daily) await pruneDailyBackups(dir);
    return info;
  }

  /// Daily automatic backups kept.
  static const dailyBackupKeep = 14;

  /// Deletes the daily automatic backups in [dir] except the newest [keep]
  /// (with their photo folder and parked receipts). Ordinary backups, the
  /// ones made by hand, are never touched. Best effort.
  static Future<void> pruneDailyBackups(Directory dir, {int keep = dailyBackupKeep}) async {
    final mine = <File>[];
    await for (final e in dir.list()) {
      if (e is File && isDailyBackupName(p.basename(e.path))) mine.add(e);
    }
    String key(File f) {
      final m = _dailyRe.firstMatch(p.basename(f.path))!;
      return '${m.group(1)}-${(m.group(2) ?? '1').padLeft(4, '0')}';
    }

    mine.sort((a, b) => key(b).compareTo(key(a)));
    for (final f in mine.skip(keep)) {
      final stem = p.basenameWithoutExtension(f.path);
      await _deleteQuietly(f);
      await _deleteQuietly(Directory(p.join(dir.path, '$stem.photos')));
      await _deleteQuietly(File(p.join(dir.path, '$stem.parked.json')));
    }
  }

  /// Browser build: the database as a `.sqlite` download (same format as a
  /// Windows backup: a Windows till can restore it), checked and with the
  /// secrets scrubbed in memory ([backupExcludedSyncKeys]). A copy torn by a
  /// concurrent write fails the integrity check and is taken again. Returns
  /// the file name and size.
  Future<({String name, int size})> downloadBrowserBackup({DateTime? now, String? userId}) async {
    final t = now ?? DateTime.now();
    Uint8List? bytes;
    Object? lastError;
    for (var attempt = 0; attempt < 3 && bytes == null; attempt++) {
      final raw = await exportWebDatabase();
      if (raw == null || raw.isEmpty) throw Exception(L.current.settingsErrBackupFailed);
      try {
        bytes = await scrubDatabaseBytes(raw, backupExcludedSyncKeys);
      } catch (e) {
        lastError = e;
        debugPrint('Browser backup: attempt ${attempt + 1} failed: $e');
      }
    }
    if (bytes == null) throw Exception('${L.current.settingsErrBackupFailed} ($lastError)');
    final name = backupFileName(t);
    downloadBytes(name, bytes, mime: 'application/vnd.sqlite3');
    await db.setSetting(SettingKeys.lastBackupAt, t.toUtc().toIso8601String());
    await db.audit(AuditCodes.backupCreate, userId: userId, entity: 'backup', details: name);
    return (name: name, size: bytes.length);
  }

  /// Browser build: stages [bytes] of a backup file to replace the data on
  /// the next start (the page is reloaded after this). Throws with the
  /// reason when the file cannot be restored here.
  Future<void> stageBrowserRestore(String name, Uint8List bytes, {String? userId}) async {
    await stageWebRestore(bytes);
    await db.audit(AuditCodes.backupRestoreScheduled, userId: userId, entity: 'backup', details: name);
  }

  /// Browser build: the copy taken before a restore ([copy]) as a `.sqlite`
  /// download, with the secrets removed like every other backup
  /// ([backupExcludedSyncKeys]; a copy of a damaged database is cleaned
  /// without the integrity check, and refused when even that fails).
  /// Audited as a backup. Returns the file name.
  Future<String> downloadBeforeRestoreCopy(BeforeRestoreCopy copy, {String? userId}) async {
    final raw = await readBeforeRestoreCopy(copy.key);
    if (raw == null || raw.isEmpty) throw Exception(L.current.settingsErrBackupFailed);
    Uint8List bytes;
    try {
      bytes = await scrubDatabaseBytes(raw, backupExcludedSyncKeys);
    } catch (_) {
      try {
        bytes = await scrubDatabaseBytes(raw, backupExcludedSyncKeys, checkIntegrity: false);
      } catch (e) {
        debugPrint('Before-restore copy not cleaned: $e');
        throw Exception(L.current.webBeforeRestoreUnsafe);
      }
    }
    final name = backupFileName((copy.at ?? DateTime.now()).toLocal()).replaceFirst('dreampos-', 'dreampos-before-restore-');
    downloadBytes(name, bytes, mime: 'application/vnd.sqlite3');
    await db.audit(AuditCodes.backupCreate, userId: userId, entity: 'backup', details: name);
    return name;
  }

  /// Browser build: deletes the copy taken before a restore (the owner
  /// asked). Audited.
  Future<void> deleteBeforeRestore(BeforeRestoreCopy copy, {String? userId}) async {
    await deleteBeforeRestoreCopy(copy.key);
    await db.audit(AuditCodes.backupDelete, userId: userId, entity: 'backup', details: copy.key);
  }

  /// Automatic backup before an update or a schema migration (SA ПР‑134):
  /// `auto-before-<reason>-<version>-<YYYYMMDD-HHMMSS>.sqlite`, made like
  /// [create] (secrets scrubbed, photos and parked receipts copied). These
  /// files are kept apart from the ordinary backups: only the newest
  /// [autoBackupKeep] of each [reason] are kept, older ones of that reason
  /// are deleted (ordinary backups are never deleted automatically).
  Future<BackupInfo> createBefore({
    required String reason,
    required String version,
    DateTime? now,
    String? userId,
  }) async {
    final t = now ?? DateTime.now();
    final dir = await backupsDir();
    var name = autoBackupFileName(reason, version, t);
    var n = 2;
    while (await File(p.join(dir.path, name)).exists()) {
      name = autoBackupFileName(reason, version, t).replaceFirst('.sqlite', '-${n++}.sqlite');
    }
    final info = await _snapshot(p.join(dir.path, name), t);
    await db.audit(AuditCodes.backupAuto, userId: userId, entity: 'backup', details: name);
    await pruneAutoBackups(dir, reason);
    return info;
  }

  /// Newest automatic backups kept per reason.
  static const autoBackupKeep = 3;

  /// Deletes the automatic backups of [reason] in [dir] except the newest
  /// [keep] (with their photo folder and parked receipts). Best effort.
  static Future<void> pruneAutoBackups(Directory dir, String reason, {int keep = autoBackupKeep}) async {
    final mine = <File>[];
    await for (final e in dir.list()) {
      if (e is File && autoBackupReasonOf(p.basename(e.path)) == reason) mine.add(e);
    }
    // newest first, by the time stamp in the name (not by the version)
    mine.sort((a, b) => _autoSortKey(p.basename(b.path)).compareTo(_autoSortKey(p.basename(a.path))));
    for (final f in mine.skip(keep)) {
      final stem = p.basenameWithoutExtension(f.path);
      await _deleteQuietly(f);
      await _deleteQuietly(Directory(p.join(dir.path, '$stem.photos')));
      await _deleteQuietly(File(p.join(dir.path, '$stem.parked.json')));
    }
  }

  /// Copy of the database FILE at [dbFile] taken before drift opens it for a
  /// schema upgrade (ПР‑134, `lib/app/bootstrap.dart`). The copy is a
  /// consistent `VACUUM INTO` of a read-only connection (committed WAL pages
  /// included), so the live file is never written; it falls back to copying
  /// the file and its `-wal` when that fails. The copy sits in the backups
  /// folder and is listed (and can be copied away) like any backup, so the
  /// cloud secrets are scrubbed from it too ([scrubSecretsInFile], through
  /// its own connection: the live file stays untouched); restoring it after
  /// a failed migration asks to sign in to the cloud again, like any
  /// restore. Returns null when [dbFile] does not exist.
  static Future<File?> snapshotFileBeforeMigration({
    required File dbFile,
    required Directory backupsDir,
    required String version,
    required File Function(String source, String target) vacuumInto,
    DateTime? now,
  }) async {
    if (!await dbFile.exists()) return null;
    await backupsDir.create(recursive: true);
    final t = now ?? DateTime.now();
    var name = autoBackupFileName(AutoBackupReasons.migration, version, t);
    var n = 2;
    while (await File(p.join(backupsDir.path, name)).exists()) {
      name = autoBackupFileName(AutoBackupReasons.migration, version, t).replaceFirst('.sqlite', '-${n++}.sqlite');
    }
    final target = p.join(backupsDir.path, name);
    File out;
    try {
      out = vacuumInto(dbFile.path, target);
    } catch (err) {
      debugPrint('Backup before migration: VACUUM INTO failed, copying the file: $err');
      await _deleteQuietly(File(target));
      out = await dbFile.copy(target);
      final wal = File('${dbFile.path}-wal');
      if (await wal.exists()) await wal.copy('$target-wal');
    }
    try {
      scrubSecretsInFile(out.path);
    } catch (err) {
      // not a readable database (the copy fallback of a damaged file): kept
      // as it is, it is the only way back
      debugPrint('Backup before migration: secrets not scrubbed: $err');
    }
    await pruneAutoBackups(backupsDir, AutoBackupReasons.migration);
    return out;
  }

  /// [backupExcludedSyncKeys] removed from the database FILE at [path]
  /// through a connection of its own (secure delete; a copied `-wal` is
  /// checkpointed into the file and removed when the connection closes).
  static void scrubSecretsInFile(String path) => scrubSyncKeysInFile(path, backupExcludedSyncKeys);

  /// `VACUUM INTO` + secret scrub + photos + parked receipts (see [create]).
  Future<BackupInfo> _snapshot(String path, DateTime t) async {
    await db.customStatement('VACUUM INTO ?', [path]);
    final f = File(path);
    if (!await f.exists() || await f.length() == 0) {
      throw Exception(L.current.settingsErrBackupFailed);
    }
    await _scrubSecrets(path);
    final photoCopy = backupPhotosDir(BackupInfo(f, 0, t));
    try {
      await _copyFlat(await photosDir(), photoCopy, bestEffort: true);
    } catch (err) {
      debugPrint('Backup: photos not copied: $err');
      await _deleteQuietly(photoCopy);
    }
    final parkedCopy = backupParkedFile(BackupInfo(f, 0, t));
    try {
      final live = await parkedFile();
      if (await live.exists()) {
        await _copyFile(live, parkedCopy.path);
      } else {
        await parkedCopy.writeAsString('[]', flush: true);
      }
    } catch (err) {
      debugPrint('Backup: parked receipts not copied: $err');
      await _deleteQuietly(parkedCopy);
    }
    final st = await f.stat();
    return BackupInfo(f, st.size, st.modified);
  }

  /// Keys of `sync_state` that never go into a backup: the cloud refresh
  /// token (a session with full access to the store's cloud data) and the
  /// unconfirmed push of this moment. A restored backup asks to sign in to
  /// the cloud again; everything else (store, device id, cursor) is kept, so
  /// the restore is still recognised as a copy (D-025).
  static const backupExcludedSyncKeys = WebDb.secretSyncKeys;

  /// Removes [backupExcludedSyncKeys] from the backup file (secure delete:
  /// the freed pages are zeroed, the token is not left in the file). One
  /// connection from ATTACH to DETACH ([AppDatabase.exclusively]): the app
  /// database has reader connections (connection_io.dart), and an attached
  /// file exists only on the connection that attached it.
  Future<void> _scrubSecrets(String path) => db.exclusively(() async {
    await db.customStatement('ATTACH DATABASE ? AS backup_copy', [path]);
    try {
      final has = await db
          .customSelect("SELECT 1 FROM backup_copy.sqlite_master WHERE type = 'table' AND name = 'sync_state'")
          .get();
      if (has.isEmpty) return;
      await db.customStatement('PRAGMA backup_copy.secure_delete = ON');
      await db.customStatement(
          'DELETE FROM backup_copy.sync_state WHERE key IN (${List.filled(backupExcludedSyncKeys.length, '?').join(', ')})',
          backupExcludedSyncKeys);
    } finally {
      await db.customStatement('DETACH DATABASE backup_copy');
    }
  });

  /// Existing backups, newest first.
  Future<List<BackupInfo>> list() async {
    final dir = await backupsDir();
    final out = <BackupInfo>[];
    await for (final e in dir.list()) {
      if (e is File && p.extension(e.path) == '.sqlite') {
        final st = await e.stat();
        out.add(BackupInfo(e, st.size, st.modified));
      }
    }
    out.sort((a, b) => b.date.compareTo(a.date) != 0 ? b.date.compareTo(a.date) : b.name.compareTo(a.name));
    return out;
  }

  Future<void> delete(BackupInfo b, {String? userId}) async {
    if (await b.file.exists()) await b.file.delete();
    final photos = backupPhotosDir(b);
    if (await photos.exists()) await photos.delete(recursive: true);
    final parked = backupParkedFile(b);
    if (await parked.exists()) await parked.delete();
    await db.audit(AuditCodes.backupDelete, userId: userId, entity: 'backup', details: b.name);
  }

  Future<bool> isValidBackup(File f) async {
    if (!await f.exists()) return false;
    final raf = await f.open();
    try {
      final header = await raf.read(16);
      return looksLikeSqlite(header);
    } finally {
      await raf.close();
    }
  }

  /// Copies [backup] to the pending-restore slot next to the DB. The data is
  /// replaced on next app start (by main.dart).
  ///
  /// The DB and its photos are staged together: both are copied to temporary
  /// names first, and only then swapped in. If any copy fails, an earlier
  /// staged restore (DB and photos) is left as it was; if the final swap
  /// fails, nothing is left staged, so a DB is never applied with the photos
  /// of another backup.
  Future<File> stageRestore(BackupInfo backup, {String? userId}) async {
    if (!await isValidBackup(backup.file)) {
      throw Exception(L.current.settingsErrNotBackup(backup.name));
    }
    // a copy made by a newer DreamPOS: this version would not open it after
    // the restart and the till would stay locked — refused now
    final version = await DbLocation.sqliteUserVersion(backup.file);
    if (version != null && version > kSchemaVersion) {
      throw Exception(L.current.settingsErrBackupNewer(backup.name, '$version', '$kSchemaVersion'));
    }
    final target = await pendingRestoreFile();
    await target.parent.create(recursive: true);
    final tmp = File('${target.path}.tmp');
    final staged = await pendingPhotosDir();
    final tmpDir = Directory('${staged.path}.tmp');
    final photos = backupPhotosDir(backup);
    final hasPhotos = await photos.exists();
    final stagedParked = await pendingParkedFile();
    final tmpParked = File('${stagedParked.path}.tmp');
    final parked = backupParkedFile(backup);
    final hasParked = await parked.exists();
    // 1. copy everything to temporary names (earlier staging untouched)
    try {
      if (hasPhotos) await _copyFlat(photos, tmpDir);
      if (hasParked) await _copyFile(parked, tmpParked.path);
      await backup.file.copy(tmp.path);
    } catch (_) {
      await _deleteQuietly(tmp);
      await _deleteQuietly(tmpDir);
      await _deleteQuietly(tmpParked);
      rethrow;
    }
    // 2. swap: drop the earlier staging, then put the new one in place
    try {
      if (await staged.exists()) await staged.delete(recursive: true);
      if (await stagedParked.exists()) await stagedParked.delete();
      if (await target.exists()) await target.delete();
      if (hasPhotos) await tmpDir.rename(staged.path);
      if (hasParked) await tmpParked.rename(stagedParked.path);
      await tmp.rename(target.path);
    } catch (_) {
      await _deleteQuietly(target);
      await _deleteQuietly(staged);
      await _deleteQuietly(stagedParked);
      await _deleteQuietly(tmp);
      await _deleteQuietly(tmpDir);
      await _deleteQuietly(tmpParked);
      rethrow;
    }
    await db.audit(AuditCodes.backupRestoreScheduled, userId: userId, entity: 'backup', details: backup.name);
    return target;
  }

  Future<bool> hasPendingRestore() async => (await pendingRestoreFile()).exists();

  Future<void> cancelPendingRestore({String? userId}) async {
    final f = await pendingRestoreFile();
    final staged = await pendingPhotosDir();
    if (await staged.exists()) await staged.delete(recursive: true);
    final stagedParked = await pendingParkedFile();
    if (await stagedParked.exists()) await stagedParked.delete();
    if (await f.exists()) {
      await f.delete();
      await db.audit(AuditCodes.backupRestoreCancelled, userId: userId, entity: 'backup');
    }
  }

  // ---------------------------------------------------------------- exports

  String _stamp(DateTime t) => backupFileName(t).replaceFirst('dreampos-', '').replaceFirst('.sqlite', '');

  /// File name of a CSV export.
  String exportFileName(String prefix, DateTime t) => '$prefix-${_stamp(t)}.csv';

  /// Text of a CSV export: UTF-8 BOM (so Excel opens Cyrillic correctly),
  /// CRLF lines.
  static String csvText(List<String> rows) => '\uFEFF${rows.join('\r\n')}\r\n';

  Future<File> _writeCsv(String prefix, List<String> rows, DateTime t) async {
    final dir = await exportsDir();
    final f = File(p.join(dir.path, exportFileName(prefix, t)));
    await f.writeAsString(csvText(rows), flush: true);
    return f;
  }

  /// Browser build: the products (`products`) or customers (`customers`)
  /// CSV as a download; returns the file name.
  Future<String> downloadExport(String what, {DateTime? now, String? userId}) async {
    final t = now ?? DateTime.now();
    final (lines, count) = what == 'products' ? await _productLines() : await _customerLines();
    final name = exportFileName(what, t);
    downloadBytes(name, Uint8List.fromList(utf8.encode(csvText(lines))), mime: 'text/csv');
    await db.audit(AuditCodes.dataExport, userId: userId, entity: what, details: '$count строк'); // l10n-ignore
    return name;
  }

  Future<File> exportProducts({DateTime? now, String? userId}) async {
    final (lines, count) = await _productLines();
    final f = await _writeCsv('products', lines, now ?? DateTime.now());
    await db.audit(AuditCodes.dataExport, userId: userId, entity: 'products', details: '$count строк'); // l10n-ignore
    return f;
  }

  Future<File> exportCustomers({DateTime? now, String? userId}) async {
    final (lines, count) = await _customerLines();
    final f = await _writeCsv('customers', lines, now ?? DateTime.now());
    await db.audit(AuditCodes.dataExport, userId: userId, entity: 'customers', details: '$count строк'); // l10n-ignore
    return f;
  }

  Future<(List<String>, int)> _productLines() async {
    final c = Money.currency;
    final l = L.current;
    final cats = {for (final x in await db.select(db.categories).get()) x.id: x.name};
    final rows = await (db.select(db.products)..where((t) => t.deletedAt.isNull())).get();
    rows.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final lines = [
      csvRow([
        l.settingsCsvName,
        l.commonSku,
        l.commonBarcode,
        l.commonCategory,
        l.commonUnit,
        l.commonPrice,
        l.commonCost,
        l.commonStock,
        l.settingsCsvMinStock,
        l.settingsCsvVatPercent,
        l.settingsCsvActive,
      ]),
      for (final r in rows)
        csvRow([
          r.name,
          r.sku,
          r.barcode,
          cats[r.categoryId],
          Qty.unitLabel(r.unit, l),
          csvMoney(r.price, c),
          csvMoney(r.costPrice, c),
          csvQty(r.stockQty),
          csvQty(r.minStock),
          formatPercentValue(r.vatPercent),
          r.isActive ? l.settingsYesLower : l.settingsNoLower,
        ]),
    ];
    return (lines, rows.length);
  }

  Future<(List<String>, int)> _customerLines() async {
    final c = Money.currency;
    final l = L.current;
    final rows = await (db.select(db.customers)..where((t) => t.deletedAt.isNull())).get();
    rows.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final lines = [
      csvRow([
        l.commonPersonName,
        l.commonPhone,
        'Email',
        l.settingsCsvCard,
        l.settingsCsvDiscountPercent,
        l.commonBonuses,
        l.commonDebt,
        l.settingsCsvDebtLimit,
        l.settingsCsvTotalSpent,
        l.settingsCsvVisits,
      ]),
      for (final r in rows)
        csvRow([
          r.name,
          r.phone,
          r.email,
          r.cardNumber,
          formatPercentValue(r.discountPercent),
          csvMoney(r.bonusBalance, c),
          csvMoney(r.debtBalance, c),
          csvMoney(r.debtLimit, c),
          csvMoney(r.totalSpent, c),
          r.visits,
        ]),
    ];
    return (lines, rows.length);
  }
}
