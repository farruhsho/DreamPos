import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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
class DbLocation {
  DbLocation._();

  static const fileName = 'dreampos.sqlite';

  static Future<Directory> dataDir() async {
    final d = await getApplicationSupportDirectory();
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<String> dbPath() async => p.join((await dataDir()).path, fileName);

  /// Folder of the product photos, next to the DB (M04 ProductPhotoStore).
  static const photosDirName = 'product_photos';

  /// Suffix of the photo folder staged by a restore.
  static const photosRestoreSuffix = '.restore';

  static Future<Directory> photosDir() async => photosDirFor(await dbPath());

  /// Photo folder that belongs to the DB at [dbPath].
  static Directory photosDirFor(String dbPath) => Directory(p.join(p.dirname(dbPath), photosDirName));

  static Future<File> pendingRestoreFile() async => File('${await dbPath()}.restore');

  static Future<Directory> backupsDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory(p.join(docs.path, 'DreamPOS', 'backups'));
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

  /// Returns true if a restore was applied.
  /// [databasePath] is for tests (default [dbPath]).
  static Future<bool> applyPendingRestore({DateTime? now, String? databasePath}) async {
    final db = databasePath ?? await dbPath();
    final restore = File('$db.restore');
    final photos = photosDirFor(db);
    final stagedPhotos = Directory('${photos.path}$photosRestoreSuffix');
    if (!await restore.exists()) {
      // a staged photo folder without a DB to restore is a leftover
      if (await stagedPhotos.exists()) await stagedPhotos.delete(recursive: true);
      return false;
    }
    final ts = (now ?? DateTime.now()).toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
    // 1. refuse anything that is not a SQLite database
    if (!await isSqliteFile(restore)) {
      await restore.rename('$db.invalid-restore-$ts');
      if (await stagedPhotos.exists()) await stagedPhotos.delete(recursive: true);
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
      rethrow;
    }
    // 4. photos of the backup (if it had any folder): the current ones are
    // moved aside, never deleted. A failure here keeps the restored DB.
    if (await stagedPhotos.exists()) {
      try {
        if (await photos.exists()) await photos.rename('${photos.path}.before-restore-$ts');
        await stagedPhotos.rename(photos.path);
      } catch (_) {/* the products keep their placeholders */}
    }
    return true;
  }
}
