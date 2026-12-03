// Product photo save path hardening (photo "froze and stopped working" while
// adding a product): the replace never loses the old photo, the editor's
// prepared photo is stored without a second decode, and a folder scan that
// finishes late never drops a photo saved meanwhile.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../support/png_fixture.dart';

/// A store whose folder scan waits for [gate].
class _GatedStore extends ProductPhotoStore {
  _GatedStore(super.dir, this.gate);
  final Completer<void> gate;
  int scans = 0;

  @override
  Future<Map<String, File>> scan() async {
    scans++;
    final seen = await super.scan();
    await gate.future;
    return seen;
  }
}

void main() {
  late Directory tmp;
  late Directory dir;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('dreampos_photo_flow');
    dir = Directory(p.join(tmp.path, 'product_photos'));
  });
  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  group('store replace', () {
    test('a rename that keeps failing keeps the old photo and leaves no tmp file', () async {
      final ok = ProductPhotoStore(() async => dir);
      final old = makeTestPng(20, 20, from: 0xFF0000);
      await ok.save('p1', old);
      var calls = 0;
      final locked = ProductPhotoStore(() async => dir, retryDelay: Duration.zero, rename: (tmp, target) async {
        calls++;
        throw const FileSystemException('locked by another process');
      });
      await expectLater(locked.save('p1', makeTestPng(30, 30)), throwsA(isA<FileSystemException>()));
      expect(calls, ProductPhotoStore.renameAttempts);
      expect(File(p.join(dir.path, 'p1.png')).readAsBytesSync(), old);
      expect(dir.listSync().map((e) => p.basename(e.path)).toList(), ['p1.png'], reason: 'no stray .tmp');
    });

    test('a failed replace with another extension keeps the old file too', () async {
      dir.createSync(recursive: true);
      final jpg = File(p.join(dir.path, 'p1.jpg'))..writeAsBytesSync([0xFF, 0xD8, 0xFF, 1]);
      final locked = ProductPhotoStore(() async => dir,
          retryDelay: Duration.zero, rename: (_, _) async => throw const FileSystemException('locked'));
      await expectLater(locked.save('p1', makeTestPng(10, 10)), throwsA(isA<FileSystemException>()));
      expect(jpg.existsSync(), isTrue);
      expect(File(p.join(dir.path, 'p1.png')).existsSync(), isFalse);
    });

    test('a briefly locked file is retried and then stored', () async {
      var calls = 0;
      final store = ProductPhotoStore(() async => dir, retryDelay: Duration.zero, rename: (tmp, target) async {
        if (++calls == 1) throw const FileSystemException('locked');
        return tmp.rename(target);
      });
      await ProductPhotoStore(() async => dir).save('p1', makeTestPng(20, 20, from: 0xFF0000));
      final next = makeTestPng(30, 30, from: 0x00FF00);
      final f = await store.save('p1', next);
      expect(calls, 2);
      expect(f.readAsBytesSync(), next);
      expect(dir.listSync().length, 1);
    });

    test('rename replaces an existing file with the same name (no delete first)', () async {
      final store = ProductPhotoStore(() async => dir);
      await store.save('p1', makeTestPng(20, 20, from: 0xFF0000));
      final next = makeTestPng(24, 24, from: 0x0000FF);
      await store.save('p1', next);
      expect(File(p.join(dir.path, 'p1.png')).readAsBytesSync(), next);
    });

    test('savePrepared stores the prepared bytes as they are (no second decode)', () async {
      // not a decodable image: a decode would throw, so none happens
      final prepared = PreparedPhoto(Uint8List.fromList('already prepared'.codeUnits), 'png', 1, 1);
      final f = await ProductPhotoStore(() async => dir).savePrepared('p1', prepared);
      expect(f.readAsStringSync(), 'already prepared');
    });
  });

  group('index', () {
    test('setPrepared does not decode again and updates the index', () async {
      final c = ProviderContainer(overrides: [productPhotoDirProvider.overrideWithValue(() async => dir)]);
      addTearDown(c.dispose);
      c.listen(productPhotosProvider, (_, _) {});
      await c.read(productPhotosProvider.notifier).reload();
      await c
          .read(productPhotosProvider.notifier)
          .setPrepared('p1', PreparedPhoto(Uint8List.fromList([1, 2, 3]), 'png', 1, 1));
      expect(c.read(productPhotosProvider).fileOf('p1')!.readAsBytesSync(), [1, 2, 3]);
    });

    test('a scan that finishes after setPrepared keeps the new photo', () async {
      final gate = Completer<void>();
      final store = _GatedStore(() async => dir, gate);
      final c = ProviderContainer(overrides: [productPhotoStoreProvider.overrideWithValue(store)]);
      addTearDown(c.dispose);
      // a new product: nothing watched the index yet, the first scan starts now
      final n = c.read(productPhotosProvider.notifier);
      c.listen(productPhotosProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await n.setPrepared('fresh', PreparedPhoto(makeTestPng(8, 8), 'png', 8, 8));
      expect(c.read(productPhotosProvider).imageOf('fresh'), isNotNull);
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final s = c.read(productPhotosProvider);
      expect(s.loaded, isTrue);
      expect(s.imageOf('fresh'), isNotNull, reason: 'the late scan must not drop it');
    });

    test('a scan that finishes after removePhoto does not bring the photo back', () async {
      dir.createSync(recursive: true);
      File(p.join(dir.path, 'gone.png')).writeAsBytesSync(makeTestPng(8, 8));
      final gate = Completer<void>();
      final store = _GatedStore(() async => dir, gate);
      final c = ProviderContainer(overrides: [productPhotoStoreProvider.overrideWithValue(store)]);
      addTearDown(c.dispose);
      c.listen(productPhotosProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 20)); // the scan saw gone.png
      await c.read(productPhotosProvider.notifier).removePhoto('gone');
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.read(productPhotosProvider).imageOf('gone'), isNull);
    });

    test('rebuilding the store keeps the known photos while the folder is read again', () async {
      dir.createSync(recursive: true);
      File(p.join(dir.path, 'a.png')).writeAsBytesSync(makeTestPng(8, 8));
      var gate = Completer<void>()..complete();
      final c = ProviderContainer(overrides: [
        productPhotoStoreProvider.overrideWith((ref) => _GatedStore(() async => dir, gate)),
      ]);
      addTearDown(c.dispose);
      c.listen(productPhotosProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.read(productPhotosProvider).imageOf('a'), isNotNull);
      gate = Completer<void>();
      c.invalidate(productPhotoStoreProvider);
      expect(c.read(productPhotosProvider).imageOf('a'), isNotNull, reason: 'not blanked while rescanning');
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.read(productPhotosProvider).imageOf('a'), isNotNull);
    });
  });
}
