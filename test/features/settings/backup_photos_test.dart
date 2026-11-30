// Backups carry the product photos (sibling folder `<backup>.photos/`) and a
// restore brings them back on the next start (DbLocation.applyPendingRestore);
// an old backup without the folder restores the DB and keeps the photos.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/db/db_location.dart';
import 'package:dreampos/modules/m01_tenancy/domain/settings_logic.dart';
import 'package:dreampos/modules/m22_data/application/backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers.dart';
import '../../support/png_fixture.dart';

Set<String> _names(Directory d) =>
    d.existsSync() ? d.listSync().whereType<File>().map((f) => p.basename(f.path)).toSet() : <String>{};

void main() {
  late Fixture f;
  late Directory tmp;
  late BackupService svc;
  late String dbPath;
  late Directory photos;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    f = await Fixture.create();
    tmp = await Directory.systemTemp.createTemp('dreampos_backup_photos');
    dbPath = p.join(tmp.path, 'appdata', DbLocation.fileName);
    svc = BackupService(f.db, () async => tmp, dbPath: () async => dbPath);
    photos = DbLocation.photosDirFor(dbPath)..createSync(recursive: true);
  });
  tearDown(() async {
    await f.db.close();
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  void photo(String id, int colour) =>
      File(p.join(photos.path, '$id.png')).writeAsBytesSync(makeTestPng(8, 8, from: colour));

  test('photo folder is next to the DB and matches the restore slot', () async {
    expect(p.basename((await svc.photosDir()).path), 'product_photos');
    expect(p.dirname((await svc.photosDir()).path), p.dirname(dbPath));
    expect((await svc.pendingPhotosDir()).path, '${photos.path}.restore');
  });

  test('backup copies photos, restore stages and applies them', () async {
    photo('a', 0xFF0000);
    photo('b', 0x00FF00);
    final a = File(p.join(photos.path, 'a.png')).readAsBytesSync();
    await f.product('Хлеб');
    final b1 = await svc.create(now: DateTime(2026, 11, 24, 10, 30));
    final copy = svc.backupPhotosDir(b1);
    expect(p.basename(copy.path), 'dreampos-20261124-1030.photos');
    expect(_names(copy), {'a.png', 'b.png'});
    expect((await svc.list()).map((b) => b.name), ['dreampos-20261124-1030.sqlite'],
        reason: 'the photo folder is not listed as a backup');

    // photos change after the backup
    File(p.join(photos.path, 'a.png')).deleteSync();
    photo('c', 0x0000FF);

    await svc.stageRestore(b1);
    expect(_names(await svc.pendingPhotosDir()), {'a.png', 'b.png'});

    final applied = await DbLocation.applyPendingRestore(now: DateTime(2026, 11, 25), databasePath: dbPath);
    expect(applied, isTrue);
    expect(File(dbPath).existsSync(), isTrue);
    expect(_names(photos), {'a.png', 'b.png'});
    expect(File(p.join(photos.path, 'a.png')).readAsBytesSync(), a);
    expect((await svc.pendingPhotosDir()).existsSync(), isFalse);
    final aside = Directory(p.dirname(dbPath))
        .listSync()
        .whereType<Directory>()
        .where((d) => p.basename(d.path).startsWith('product_photos.before-restore-'))
        .toList();
    expect(aside, hasLength(1), reason: 'current photos are moved aside, never deleted');
    expect(_names(aside.single), {'b.png', 'c.png'});
  });

  test('backup without photos restores the DB and keeps the current photos', () async {
    final old = await svc.create(now: DateTime(2026, 1, 2, 3, 4));
    // a backup made before photos existed has no folder
    await svc.backupPhotosDir(old).delete(recursive: true);
    photo('x', 0x123456);
    // a leftover staged folder from an earlier, cancelled attempt is dropped
    (await svc.pendingPhotosDir()).createSync();
    await svc.stageRestore(old);
    expect((await svc.pendingPhotosDir()).existsSync(), isFalse);
    expect(await DbLocation.applyPendingRestore(databasePath: dbPath), isTrue);
    expect(_names(photos), {'x.png'});
  });

  test('empty photo folder in a backup restores "no photos"', () async {
    final b = await svc.create(now: DateTime(2026, 1, 2, 3, 4));
    expect(svc.backupPhotosDir(b).existsSync(), isTrue);
    expect(_names(svc.backupPhotosDir(b)), isEmpty);
    photo('later', 0xABCDEF);
    await svc.stageRestore(b);
    await DbLocation.applyPendingRestore(databasePath: dbPath);
    expect(_names(photos), isEmpty);
  });

  test('cancel and delete clean up the photo folders', () async {
    photo('a', 0xFF0000);
    final b = await svc.create(now: DateTime(2026, 1, 2, 3, 4));
    await svc.stageRestore(b);
    expect((await svc.pendingPhotosDir()).existsSync(), isTrue);
    await svc.cancelPendingRestore();
    expect((await svc.pendingPhotosDir()).existsSync(), isFalse);
    expect(await svc.hasPendingRestore(), isFalse);
    await svc.delete(b);
    expect(svc.backupPhotosDir(b).existsSync(), isFalse);
    expect(_names(photos), {'a.png'});
  });

  test('an invalid staged DB drops the staged photos too', () async {
    final staged = await svc.pendingPhotosDir()
      ..createSync();
    File('$dbPath.restore').writeAsStringSync('garbage, not sqlite' * 10);
    expect(await DbLocation.applyPendingRestore(databasePath: dbPath), isFalse);
    expect(staged.existsSync(), isFalse);
  });

  /// A service whose photo copy fails for files named in [failing].
  BackupService failingCopy(Set<String> failing) => BackupService(f.db, () async => tmp,
      dbPath: () async => dbPath,
      copyFile: (from, to) async {
        if (failing.contains(p.basename(from.path))) {
          throw FileSystemException('locked', from.path);
        }
        await from.copy(to);
      });

  test('a photo that cannot be copied never fails the backup', () async {
    photo('a', 0xFF0000);
    photo('locked', 0x00FF00);
    final t = DateTime(2026, 11, 24, 10, 30);
    final b = await failingCopy({'locked.png'}).create(now: t);
    expect(b.file.existsSync(), isTrue);
    expect(await f.db.getSetting(SettingKeys.lastBackupAt), t.toUtc().toIso8601String(),
        reason: 'the backup is recorded, so the hourly auto-backup does not retry');
    expect(_names(svc.backupPhotosDir(b)), {'a.png'}, reason: 'the other photos are kept');
    expect((await svc.list()).map((x) => x.name), ['dreampos-20261124-1030.sqlite'], reason: 'one file, no orphans');
  });

  test('a photo folder that cannot be written: backup without photos, still recorded', () async {
    photo('a', 0xFF0000);
    // the backup's photo folder name is taken by a file: creating it fails
    final dir = Directory(p.join(tmp.path, 'DreamPOS', 'backups'))..createSync(recursive: true);
    File(p.join(dir.path, 'dreampos-20261124-1030.photos')).writeAsStringSync('in the way');
    final b = await svc.create(now: DateTime(2026, 11, 24, 10, 30));
    expect(b.file.existsSync(), isTrue);
    expect(await f.db.getSetting(SettingKeys.lastBackupAt), isNotNull);
    expect(svc.backupPhotosDir(b).existsSync(), isFalse,
        reason: 'no photo folder: restores like an old backup and keeps the current photos');
  });

  test('a failed photo staging keeps the earlier staged restore as it was', () async {
    photo('a', 0xFF0000);
    final first = await svc.create(now: DateTime(2026, 1, 1, 10, 0));
    await svc.stageRestore(first);
    final stagedDb = File('$dbPath.restore').readAsBytesSync();

    File(p.join(photos.path, 'a.png')).deleteSync();
    photo('b', 0x00FF00);
    await f.product('Хлеб');
    final second = await svc.create(now: DateTime(2026, 1, 2, 10, 0));
    await expectLater(failingCopy({'b.png'}).stageRestore(second), throwsA(isA<FileSystemException>()));

    expect(File('$dbPath.restore').readAsBytesSync(), stagedDb, reason: 'DB of the first backup still staged');
    expect(_names(await svc.pendingPhotosDir()), {'a.png'}, reason: 'with its own photos');
    expect(File('$dbPath.restore.tmp').existsSync(), isFalse);
    expect(Directory('${(await svc.pendingPhotosDir()).path}.tmp').existsSync(), isFalse);
  });

  test('a failed photo staging with nothing staged before leaves no restore', () async {
    photo('a', 0xFF0000);
    final b = await svc.create(now: DateTime(2026, 1, 1, 10, 0));
    await expectLater(failingCopy({'a.png'}).stageRestore(b), throwsA(isA<FileSystemException>()));
    expect(await svc.hasPendingRestore(), isFalse);
    expect((await svc.pendingPhotosDir()).existsSync(), isFalse);
  });

  test('a staged photo folder without a DB restore and without the marker is dropped', () async {
    photo('x', 0x123456);
    final staged = (await svc.pendingPhotosDir())..createSync();
    File(p.join(staged.path, 'y.png')).writeAsBytesSync(makeTestPng(4, 4));
    expect(await DbLocation.applyPendingRestore(databasePath: dbPath), isFalse);
    expect(staged.existsSync(), isFalse);
    expect(_names(photos), {'x.png'});
  });

  test('a failed photo swap keeps the current photos and is retried on the next start', () async {
    photo('a', 0xFF0000);
    final b = await svc.create(now: DateTime(2026, 1, 1, 10, 0));
    File(p.join(photos.path, 'a.png')).deleteSync();
    photo('now', 0x00FF00);
    await svc.stageRestore(b);
    final staged = await svc.pendingPhotosDir();
    // Windows: an open file inside the staged folder blocks renaming it
    final handle = File(p.join(staged.path, 'a.png')).openSync();
    try {
      expect(await DbLocation.applyPendingRestore(now: DateTime(2026, 1, 2), databasePath: dbPath), isTrue);
      expect(_names(photos), {'now.png'}, reason: 'the live folder is put back, not left missing');
      expect(staged.existsSync(), isTrue);
      expect(File('$dbPath${DbLocation.photosSwapPendingSuffix}').existsSync(), isTrue);
    } finally {
      handle.closeSync();
    }
    // next start: no DB restore any more, the marker retries the swap
    expect(await DbLocation.applyPendingRestore(now: DateTime(2026, 1, 3), databasePath: dbPath), isFalse);
    expect(_names(photos), {'a.png'});
    expect(staged.existsSync(), isFalse);
    expect(File('$dbPath${DbLocation.photosSwapPendingSuffix}').existsSync(), isFalse);
  }, skip: Platform.isWindows ? false : 'needs Windows sharing rules to block the rename');
}
