// Photo sync fixtures: real JPEGs of a chosen size (no engine), an
// in-memory [SyncPhotoPort] for engine tests and an in-memory browser photo
// store (web build).
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dreampos/core/db/photo_sync.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:image/image.dart' as img;

/// A valid, decodable JPEG of [width] x [height] whose file is [size] bytes:
/// a tiny encoded picture padded with comment (COM) segments right after
/// the start marker. [seed] changes the colour and the padding, so two
/// photos differ byte for byte.
Uint8List paddedJpeg(int size, {int seed = 0, int width = 16, int height = 12}) {
  final picture = img.Image(width: width, height: height)..clear(img.ColorRgb8((seed * 37) % 256, 120, 60));
  final base = img.encodeJpg(picture, quality: 90);
  final out = BytesBuilder()..add(base.sublist(0, 2));
  var remaining = size - base.length;
  while (remaining > 4) {
    final n = math.min(remaining - 4, 65533);
    out
      ..add([0xFF, 0xFE, (n + 2) >> 8, (n + 2) & 0xFF])
      ..add(List<int>.filled(n, 0x41 + seed % 26));
    remaining -= n + 4;
  }
  out.add(base.sublist(2));
  return out.takeBytes();
}

/// [SyncPhoto] of [paddedJpeg].
SyncPhoto syncJpeg(int size, {int seed = 0}) =>
    SyncPhoto(paddedJpeg(size, seed: seed), ext: 'jpg', width: 16, height: 12);

/// Photos of one register in memory. The test records the outbox entry
/// itself (`db.recordPhotoChange`) when it changes a photo "on the till".
class MemoryPhotoPort implements SyncPhotoPort {
  final photos = <String, SyncPhoto>{};

  /// Photos that can never be sent / that cannot be read right now.
  final unusable = <String>{};
  final failing = <String>{};

  /// Photos that cannot be written here (a locked or read-only file).
  final storeFails = <String>{};
  int encodes = 0;

  @override
  Future<Set<String>> ids() async => photos.keys.toSet();

  @override
  Future<SyncPhoto?> encode(String productId) async {
    encodes++;
    if (unusable.contains(productId)) throw const SyncPhotoUnusable('broken file');
    if (failing.contains(productId)) throw StateError('file locked');
    return photos[productId];
  }

  @override
  Future<bool> store(String productId, SyncPhoto photo) async {
    if (storeFails.contains(productId)) throw StateError('file is read-only');
    photos[productId] = photo;
    return true;
  }

  @override
  Future<bool> remove(String productId) async {
    if (storeFails.contains(productId)) throw StateError('file is read-only');
    photos.remove(productId);
    return true;
  }
}

/// The browser photo store (IndexedDB) in memory.
class MemoryPhotoBlobs implements PhotoBlobStore {
  final data = <String, Uint8List>{};

  @override
  Future<Map<String, Uint8List>> scan() async => Map.of(data);

  @override
  Future<Set<String>> keys() async => data.keys.toSet();

  @override
  Future<Uint8List?> get(String productId) async => data[productId];

  @override
  Future<void> put(String productId, Uint8List bytes) async => data[productId] = bytes;

  @override
  Future<bool> delete(String productId) async => data.remove(productId) != null;
}
