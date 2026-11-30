// Backups carry the product photos (sibling folder `<backup>.photos/`) and a
// restore brings them back on the next start (DbLocation.applyPendingRestore);
// an old backup without the folder restores the DB and keeps the photos.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/db/db_location.dart';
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
}
