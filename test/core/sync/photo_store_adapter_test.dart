// The photo store side of photo sync: the M04 adapter of the engine
// (web build: IndexedDB through PhotoBlobStore; native: the folder), the
// outbox entries the photo store records, the JPEG normalisation of a sent
// photo and the checks of a received payload.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/photo_sync.dart';
import 'package:dreampos/core/db/sync_tables.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../../helpers.dart';
import '../../support/photo_fixture.dart';
import '../../support/png_fixture.dart';

Future<List<(String, String)>> _outbox(AppDatabase db) async => [
      for (final r in await db
          .customSelect('SELECT entity_id, op FROM sync_outbox WHERE entity = ? AND synced_at IS NULL ORDER BY seq',
              variables: [Variable.withString(productPhotoEntity)])
          .get())
        (r.read<String>('entity_id'), r.read<String>('op')),
    ];

Future<String> _product(AppDatabase db, String name) async {
  final id = newId();
  await db.into(db.products).insert(ProductsCompanion.insert(id: id, name: name, price: 100));
  return id;
}

SyncPhoto _inline(Uint8List b) => normalizePhotoForSync(b);

void main() {
  group('web build (IndexedDB) adapter', () {
    late AppDatabase db;
    late MemoryPhotoBlobs blobs;
    late ProviderContainer c;
    late ProductPhotoSyncPort port;
    setUp(() {
      db = memoryDb();
      blobs = MemoryPhotoBlobs();
      c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        productPhotoBlobStoreProvider.overrideWithValue(blobs),
      ]);
      c.read(productPhotosProvider);
      port = ProductPhotoSyncPort(c.read, normalize: (b) async => _inline(b));
    });
    tearDown(() async {
      c.dispose();
      await db.close();
    });

    test('a received photo is stored in the browser store, shown, and never recorded for sync', () async {
      final pid = await _product(db, 'Чай');
      final photo = syncJpeg(5000, seed: 1);
      await port.store(pid, photo);
      expect(blobs.data[pid], photo.bytes);
      final shown = c.read(productPhotosProvider).photoOf(pid);
      expect(shown, isA<ProductPhotoBytesImage>().having((i) => i.bytes, 'bytes', photo.bytes));
      expect(await port.ids(), {pid});
      expect(await _outbox(db), isEmpty);

      // replaced: a new image key (tiles reload)
      await port.store(pid, syncJpeg(5000, seed: 2));
      expect(c.read(productPhotosProvider).photoOf(pid), isNot(shown));

      await port.remove(pid);
      expect(blobs.data.containsKey(pid), isFalse);
      expect(c.read(productPhotosProvider).photoOf(pid), isNull);
      expect(await _outbox(db), isEmpty);
    });

    test('encode reads the browser store: a small JPEG as it is, a PNG re-encoded, none = null', () async {
      final jpg = await _product(db, 'Jpeg'), png = await _product(db, 'Png');
      final small = paddedJpeg(3000, seed: 3);
      blobs.data[jpg] = small;
      blobs.data[png] = makeTestPng(900, 450);
      expect((await port.encode(jpg))!.bytes, small);
      final re = (await port.encode(png))!;
      expect(re.ext, 'jpg');
      expect((re.width, re.height), (400, 200));
      expect(sniffImageFormat(re.bytes), 'jpg');
      expect(await port.encode('nothing'), isNull);
      blobs.data['broken'] = Uint8List.fromList(utf8.encode('not an image'));
      await expectLater(port.encode('broken'), throwsA(isA<SyncPhotoUnusable>()));
    });

    test('the photo store records saves and removals of synced products (not while applying)', () async {
      final pid = await _product(db, 'Кофе');
      final n = c.read(productPhotosProvider.notifier);
      await n.setPrepared(pid, PreparedPhoto(paddedJpeg(2000), 'jpg', 16, 12));
      await n.removePhoto(pid);
      expect(await _outbox(db), [(pid, 'upsert'), (pid, 'delete')]);

      await n.setPrepared('no-such-product', PreparedPhoto(paddedJpeg(2000), 'jpg', 16, 12));
      expect(await _outbox(db), hasLength(2), reason: 'only products of the synced table');

      await db.withSyncSuppressed(() => n.setPrepared(pid, PreparedPhoto(paddedJpeg(2000), 'jpg', 16, 12)));
      expect(await _outbox(db), hasLength(2), reason: 'nothing while the engine applies remote changes');
    });
  });

  group('native adapter', () {
    late Directory tmp;
    setUp(() async => tmp = await Directory.systemTemp.createTemp('dreampos_photo_port'));
    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('files: store as <id>.jpg replacing another format, encode in a background isolate, remove', () async {
      final db = memoryDb();
      final dir = Directory(p.join(tmp.path, 'product_photos'));
      final c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        productPhotoDirProvider.overrideWithValue(() async => dir),
      ]);
      addTearDown(() async {
        c.dispose();
        await db.close();
      });
      final port = ProductPhotoSyncPort(c.read); // default: compute()
      final pid = await _product(db, 'Мёд');
      await c.read(productPhotosProvider.notifier).setPhoto(pid, makeTestPng(800, 800));
      expect(p.basename((await c.read(productPhotoStoreProvider).fileFor(pid))!.path), '$pid.png');
      final sent = (await port.encode(pid))!;
      expect((sent.ext, sent.width, sent.height), ('jpg', 400, 400));

      final other = await _product(db, 'Соль');
      await port.store(other, sent);
      final files = (await dir.list().toList()).map((e) => p.basename(e.path)).toSet();
      expect(files, containsAll(['$pid.png', '$other.jpg']));
      await port.store(pid, sent);
      expect(await File(p.join(dir.path, '$pid.png')).exists(), isFalse, reason: 'the old format is removed');
      expect(await File(p.join(dir.path, '$pid.jpg')).readAsBytes(), sent.bytes);
      expect(await port.ids(), {pid, other});
      await port.remove(other);
      expect(await port.ids(), {pid});
      expect(await _outbox(db), [(pid, 'upsert')], reason: 'only the save made here');

      await File(p.join(dir.path, 'empty.jpg')).writeAsBytes(const []);
      await expectLater(port.encode('empty'), throwsA(isA<SyncPhotoUnusable>()));
    });
  });

  group('normalizePhotoForSync', () {
    test('a big PNG becomes a JPEG of at most 400 px and 80 KB', () {
      final s = normalizePhotoForSync(makeTestPng(1200, 900));
      expect(sniffImageFormat(s.bytes), 'jpg');
      expect((s.width, s.height), (400, 300));
      expect(imageHeaderSize(s.bytes, 'jpg'), (400, 300));
      expect(s.bytes.length, lessThanOrEqualTo(SyncPhoto.targetBytes));
    });

    test('a small JPEG travels byte for byte; a big JPEG is re-encoded', () {
      final small = paddedJpeg(10 * 1024, width: 300, height: 200);
      expect(normalizePhotoForSync(small).bytes, small);
      final heavy = paddedJpeg(120 * 1024, width: 300, height: 200);
      final s = normalizePhotoForSync(heavy);
      expect(s.bytes.length, lessThan(heavy.length));
      expect((s.width, s.height), (300, 200));
    });

    test('noise that does not compress: quality and then size step down until it fits', () {
      final r = math.Random(7);
      final noise = img.Image(width: 400, height: 400);
      for (final px in noise) {
        px
          ..r = r.nextInt(256)
          ..g = r.nextInt(256)
          ..b = r.nextInt(256);
      }
      final s = normalizePhotoForSync(img.encodePng(noise));
      expect(s.bytes.length, lessThanOrEqualTo(SyncPhoto.targetBytes));
      expect(sniffImageFormat(s.bytes), 'jpg');
    });

    test('transparent pixels become white (JPEG has no alpha)', () {
      final clear = img.Image(width: 20, height: 20, numChannels: 4)..clear(img.ColorRgba8(0, 0, 0, 0));
      final s = normalizePhotoForSync(img.encodePng(clear));
      final px = img.decodeJpg(s.bytes)!.getPixel(10, 10);
      expect([px.r, px.g, px.b].every((v) => v > 240), isTrue, reason: '$px');
    });

    test('not an image / a decompression bomb / truncated: unusable', () {
      expect(() => normalizePhotoForSync(Uint8List.fromList(utf8.encode('hello world!'))),
          throwsA(isA<SyncPhotoUnusable>()));
      expect(() => normalizePhotoForSync(makePngHeaderOnly(20000, 30000)), throwsA(isA<SyncPhotoUnusable>()));
      final png = makeTestPng(500, 500);
      expect(() => normalizePhotoForSync(Uint8List.sublistView(png, 0, png.length ~/ 3)),
          throwsA(isA<SyncPhotoUnusable>()));
    });
  });

  group('SyncPhoto payload', () {
    test('round trip and the checks of a received photo', () {
      final good = syncJpeg(4000, seed: 5);
      final back = SyncPhoto.fromPayload(jsonDecode(jsonEncode(good.toPayload())) as Map<String, Object?>);
      expect(back.bytes, good.bytes);
      expect((back.ext, back.width, back.height), ('jpg', 16, 12));
      expect(good.payloadBytes, greaterThanOrEqualTo(base64Encode(good.bytes).length));

      Map<String, Object?> with_(Map<String, Object?> m) => {...good.toPayload(), ...m};
      final bad = <String, Map<String, Object?>?>{
        'no payload': null,
        'no data': {'ext': 'jpg', 'w': 1, 'h': 1},
        'data not a string': with_({'data': 42}),
        'not base64': with_({'data': '***'}),
        'empty': with_({'data': ''}),
        'too big': with_({'data': base64Encode(Uint8List(SyncPhoto.maxBytes + 1))}),
        'not an image': with_({'data': base64Encode(utf8.encode('plain text, not a picture'))}),
        'ext lies': with_({'ext': 'png'}),
        'unknown ext': with_({'ext': 'gif'}),
        'w missing': {'data': good.toPayload()['data'], 'ext': 'jpg', 'h': 1},
        'w zero': with_({'w': 0}),
        'w huge': with_({'w': SyncPhoto.maxRemoteSide + 1}),
        'h text': with_({'h': '10'}),
        'header too big': {'data': base64Encode(makePngHeaderOnly(5000, 10)), 'ext': 'png', 'w': 10, 'h': 10},
        'no header': {'data': base64Encode([0xFF, 0xD8, 0xFF, 0xD9]), 'ext': 'jpg', 'w': 1, 'h': 1},
      };
      for (final e in bad.entries) {
        expect(() => SyncPhoto.fromPayload(e.value), throwsFormatException, reason: e.key);
      }
      expect(SyncPhoto.fromPayload(with_({'w': 16.0})).width, 16, reason: 'a whole double is an int');
      expect(SyncPhoto.safeId.hasMatch(newId()), isTrue);
      expect(SyncPhoto.safeId.hasMatch('../x'), isFalse);
    });
  });
}
