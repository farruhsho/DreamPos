import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../app_version.g.dart' show kSchemaVersion;
import 'store_profiles.dart';
import 'web_db.dart';
import 'web_db_ops.dart';

/// Where the database lives and how backups are restored.
///
/// The DB is stored in the application-support directory (not the user's
/// Documents) so users don't move/delete it by accident:
///   Windows: %APPDATA%\<company>\dreampos\dreampos.sqlite
///
/// Restore protocol (used by Settings → Резервное копирование):
///   1. The UI copies the chosen backup to `<db>.restore` (see [pendingRestoreFile]).
///   2. On next start, [applyPendingRestore] runs BEFORE the DB is opened:
///      the current DB (+ -wal/-shm) is renamed to `<db>.before-restore-<ts>`
///      (never deleted), then `<db>.restore` becomes the DB.
///   3. Product photos: a backup that has a photo folder stages it as
///      `product_photos.restore` next to the DB; when the DB restore is applied
///      the current `product_photos` is renamed to
///      `product_photos.before-restore-<ts>` and the staged folder takes its
///      place. Without a staged folder (old backups) the photos are kept.
///      If that swap fails (a file held by antivirus or the indexer), the
///      current folder is put back and a marker `<db>.photos-swap-pending`
///      makes the next start retry the swap; a staged folder without the
///      marker and without `<db>.restore` is a leftover and is dropped.
///   4. Parked receipts (CANON §22 #11): the till's parked carts live in
///      `parked_carts.json` next to the DB ([parkedFileFor]). A backup that
///      has them stages `parked_carts.json.restore`; when the DB restore is
///      applied the current file is renamed to
///      `parked_carts.json.before-restore-<ts>` (never deleted) and the staged
///      one takes its place. Without a staged file (old backups) the current
///      list is kept; a staged file without `<db>.restore` is a leftover.
///
/// Store profiles (platform-plus R5b, store_profiles.dart): every path above
/// is relative to the folder of the ACTIVE profile ([activeProfileId], set
/// once in main() before the database is opened). The default profile keeps
/// exactly the paths of a single-store install; restore, photos and parked
/// receipts therefore always act on the open store only.
///
/// Web build (docs/WEB.md): there are no files and no store profiles (one
/// store per browser: [activateProfile] keeps the default profile). [dbPath]
/// is the label [WebDb.pathLabel] and [applyPendingRestore] applies a restore
/// staged in the browser storage (web_db_ops_web.dart); photos and parked receipts
/// live in IndexedDB / localStorage.
class DbLocation {
  DbLocation._();

  static const fileName = 'dreampos.sqlite';

  static Future<Directory> dataDir() async {
    final d = await getApplicationSupportDirectory();
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Profile whose data is used by this process (never changes while the
  /// app runs: a switch restarts the app).
  static String activeProfileId = kDefaultProfileId;

  static bool get isDefaultProfile => activeProfileId == kDefaultProfileId;

  /// Data folder of the active profile: the app-support dir itself for the
  /// default profile, `<app-support>/profiles/<id>` otherwise.
  static Future<Directory> profileDir() async {
    final base = await dataDir();
    if (isDefaultProfile) return base;
    final d = Directory(StoreProfilesFs.profileDirPath(base.path, activeProfileId));
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<String> dbPath() async => kIsWeb ? WebDb.pathLabel : p.join((await profileDir()).path, fileName);

  /// Name of the active profile's database (one per profile; it named
  /// drift's shared isolate before the reader pool of connection_io.dart).
  static String get driftName => isDefaultProfile ? 'dreampos' : 'dreampos-$activeProfileId';

  /// Device-local preference [key] of the active profile (`register_id` for
  /// the default profile, `p.<id>.register_id` for the others).
  static String prefKey(String key) => isDefaultProfile ? key : 'p.$activeProfileId.$key';

  /// Backups folder below the Documents dir: `DreamPOS/backups` for the
  /// default profile, `DreamPOS/backups/profiles/<id>` for the others.
  static List<String> backupsSubPath() => [
    'DreamPOS',
    'backups',
    if (!isDefaultProfile) ...['profiles', activeProfileId],
  ];

  /// Reads the profile registry and selects the profile to open (fallbacks:
  /// see store_profiles.dart). Must run before the database is opened. Any
  /// error ⇒ the default profile. Web: always the default profile, null.
  static Future<StoreProfilesBoot?> activateProfile() async {
    // web: one store per browser, no profile registry (docs/WEB.md)
    if (kIsWeb) {
      activeProfileId = kDefaultProfileId;
      return null;
    }
    try {
      final fs = StoreProfilesFs(await dataDir());
      final load = await fs.load();
      activeProfileId = load.registry.active;
      return StoreProfilesBoot.current = StoreProfilesBoot(fs, load);
    } catch (_) {
      activeProfileId = kDefaultProfileId;
      return null;
    }
  }

  /// Folder of the product photos, next to the DB (M04 ProductPhotoStore).
  static const photosDirName = 'product_photos';

  /// Suffix of the photo folder staged by a restore.
  static const photosRestoreSuffix = '.restore';

  static Future<Directory> photosDir() async => photosDirFor(await dbPath());

  /// Photo folder that belongs to the DB at [dbPath].
  static Directory photosDirFor(String dbPath) => Directory(p.join(p.dirname(dbPath), photosDirName));

  /// File of the parked receipts, next to the DB (M08 ParkedCartsController).
  static const parkedFileName = 'parked_carts.json';

  /// Parked receipts file that belongs to the DB at [dbPath].
  static File parkedFileFor(String dbPath) => File(p.join(p.dirname(dbPath), parkedFileName));

  /// Parked receipts file staged by a restore (`parked_carts.json.restore`).
  static File pendingParkedFileFor(String dbPath) => File('${parkedFileFor(dbPath).path}$photosRestoreSuffix');

  /// Marker next to the DB: the restored DB is active but its staged photos
  /// still have to be swapped in (retried on the next start).
  static const photosSwapPendingSuffix = '.photos-swap-pending';

  static Future<File> pendingRestoreFile() async => File('${await dbPath()}.restore');

  static Future<Directory> backupsDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory(p.joinAll([docs.path, ...backupsSubPath()]));
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<bool> isSqliteFile(File f) async {
    if (await f.length() < 100) return false;
    final raf = await f.open();
    try {
      final head = await raf.read(16);
      return String.fromCharCodes(head) == 'SQLite format 3\u0000';
    } finally {
      await raf.close();
    }
  }

  /// The schema version (`PRAGMA user_version`, bytes 60..63 of the
  /// header) of the SQLite file [f]; null when it is not one.
  static Future<int?> sqliteUserVersion(File f) async {
    if (!await isSqliteFile(f)) return null;
    final raf = await f.open();
    try {
      await raf.setPosition(60);
      final b = await raf.read(4);
      if (b.length < 4) return null;
      return (b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3];
    } finally {
      await raf.close();
    }
  }

  /// Returns true if a restore was applied.
  /// [databasePath] is for tests (default [dbPath]).
  static Future<bool> applyPendingRestore({DateTime? now, String? databasePath}) async {
    if (kIsWeb && databasePath == null) return applyPendingWebRestore();
    final db = databasePath ?? await dbPath();
    final restore = File('$db.restore');
    final photos = photosDirFor(db);
    final stagedPhotos = Directory('${photos.path}$photosRestoreSuffix');
    final swapPending = File('$db$photosSwapPendingSuffix');
    final parked = parkedFileFor(db);
    final stagedParked = pendingParkedFileFor(db);
    if (!await restore.exists()) {
      // a staged parked list without a DB to restore is a leftover
      await _deleteQuietly(stagedParked);
      if (await swapPending.exists()) {
        // the DB was restored on an earlier start, its photos were not
        final ts = (now ?? DateTime.now()).toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
        if (!await stagedPhotos.exists() || await _swapPhotos(photos, stagedPhotos, ts)) {
          await _deleteQuietly(swapPending);
        }
      } else if (await stagedPhotos.exists()) {
        // a staged photo folder without a DB to restore is a leftover
        await _deleteQuietly(stagedPhotos);
      }
      return false;
    }
    await _deleteQuietly(swapPending);
    final ts = (now ?? DateTime.now()).toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
    // 1. refuse anything that is not a SQLite database, and a database of a
    // newer DreamPOS (this version would refuse to open it: the till would
    // stay locked) — the current data stays in place
    final version = await sqliteUserVersion(restore);
    if (version == null || version > kSchemaVersion) {
      await restore.rename('$db.${version == null ? 'invalid' : 'newer'}-restore-$ts');
      await _deleteQuietly(stagedPhotos);
      await _deleteQuietly(stagedParked);
      return false;
    }
    // 2. move the current DB aside (never deleted)
    final moved = <String, String>{};
    for (final suffix in ['', '-wal', '-shm']) {
      final f = File('$db$suffix');
      if (await f.exists()) {
        final to = '$db.before-restore-$ts$suffix';
        await f.rename(to);
        moved[to] = '$db$suffix';
      }
    }
    // 3. activate the backup; roll back the move on failure
    try {
      await restore.rename(db);
    } catch (_) {
      for (final e in moved.entries) {
        await File(e.key).rename(e.value);
      }
      await _deleteQuietly(stagedParked);
      rethrow;
    }
    // 4. parked receipts of the backup (if it had the file): the current
    // list is moved aside, never deleted. On failure the current list stays.
    if (await stagedParked.exists()) await _swapParked(parked, stagedParked, ts);
    // 5. photos of the backup (if it had any folder): the current ones are
    // moved aside, never deleted. A failure here keeps the restored DB and
    // the current photos, and the swap is retried on the next start.
    if (await stagedPhotos.exists() && !await _swapPhotos(photos, stagedPhotos, ts)) {
      try {
        await swapPending.writeAsString(ts, flush: true);
      } catch (_) {/* nothing more to do: the staged folder is dropped next start */}
    }
    return true;
  }

  /// Moves the current parked list aside and puts [staged] in its place. On
  /// failure the current list is put back and the staged file dropped.
  static Future<void> _swapParked(File parked, File staged, String ts) async {
    File? aside;
    try {
      if (await parked.exists()) aside = await parked.rename('${parked.path}.before-restore-$ts');
      await staged.rename(parked.path);
    } catch (_) {
      if (aside != null && !await parked.exists()) {
        try {
          await aside.rename(parked.path);
        } catch (_) {/* the list is in the .before-restore file */}
      }
      await _deleteQuietly(staged);
    }
  }

  /// Moves [photos] aside and puts [staged] in its place. On failure the
  /// moved folder is put back; returns false.
  static Future<bool> _swapPhotos(Directory photos, Directory staged, String ts) async {
    Directory? aside;
    try {
      if (await photos.exists()) aside = await photos.rename('${photos.path}.before-restore-$ts');
      await staged.rename(photos.path);
      return true;
    } catch (_) {
      if (aside != null && !await photos.exists()) {
        try {
          await aside.rename(photos.path);
        } catch (_) {/* the products show placeholders until the next start */}
      }
      return false;
    }
  }

  static Future<void> _deleteQuietly(FileSystemEntity e) async {
    try {
      if (await e.exists()) await e.delete(recursive: true);
    } catch (_) {/* best effort */}
  }
}
