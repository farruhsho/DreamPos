// Product photos for the sync engine (M22, `SyncPhotoPort` in
// lib/core/db/photo_sync.dart): what a register sends is a JPEG of at most
// [SyncPhoto.maxSide] px on the long side, re-encoded with falling quality
// (then smaller sides) until it is at most [SyncPhoto.targetBytes]; a small
// enough JPEG is sent as it is. Received photos are written through
// [ProductPhotosNotifier] (native: `<productId>.jpg` in the photo folder;
// web: IndexedDB), which evicts the old image and refreshes the tiles
// without a restart, and are never recorded for sync again.
//
// The encoding runs in a background isolate ([compute]; inline on the web),
// so a push of many photos does not freeze the till.
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:image/image.dart' as img;

import '../../../core/db/photo_sync.dart';
import 'product_photo_store.dart';

/// Re-encodes a stored photo for the change log (see the file header).
/// Throws [SyncPhotoUnusable] when [bytes] is not a readable jpg / png /
/// webp, is over the decode limits, or cannot be made small enough.
/// Transparent pixels are laid on white (JPEG has no alpha); an EXIF
/// rotation is applied to the pixels.
SyncPhoto normalizePhotoForSync(Uint8List bytes,
    {int maxSide = SyncPhoto.maxSide, int targetBytes = SyncPhoto.targetBytes}) {
  final format = sniffImageFormat(bytes);
  if (format == null) throw const SyncPhotoUnusable('not a jpg, png or webp image');
  final header = imageHeaderSize(bytes, format);
  if (header != null) {
    final (w, h) = header;
    if (w <= 0 || h <= 0) throw const SyncPhotoUnusable('empty image');
    if (math.max(w, h) > ProductPhotoStore.maxDecodeSide || w * h > ProductPhotoStore.maxPixels) {
      throw SyncPhotoUnusable('image too large: ${w}x$h');
    }
    // A small JPEG travels as it is (byte for byte the same photo).
    if (format == 'jpg' && bytes.length <= targetBytes && math.max(w, h) <= maxSide) {
      return SyncPhoto(bytes, ext: 'jpg', width: w, height: h);
    }
  }
  img.Image? decoded;
  try {
    decoded = switch (format) {
      'jpg' => img.decodeJpg(bytes),
      'png' => img.decodePng(bytes),
      _ => img.decodeWebP(bytes),
    };
  } catch (e) {
    throw SyncPhotoUnusable('could not decode: $e');
  }
  if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
    throw const SyncPhotoUnusable('could not decode');
  }
  var image = img.bakeOrientation(decoded);
  if (image.hasAlpha || image.hasPalette) {
    final flat = img.Image(width: image.width, height: image.height)..clear(img.ColorRgb8(255, 255, 255));
    image = img.compositeImage(flat, image.hasPalette ? image.convert(numChannels: 4) : image);
  }
  for (var side = maxSide; side >= 64; side = side * 3 ~/ 4) {
    final long = math.max(image.width, image.height);
    final scaled = long <= side
        ? image
        : img.copyResize(image,
            width: image.width >= image.height ? side : null,
            height: image.width >= image.height ? null : side,
            interpolation: img.Interpolation.average);
    for (final quality in const [85, 75, 65, 55, 45, 35]) {
      final out = img.encodeJpg(scaled, quality: quality);
      if (out.length <= targetBytes) return SyncPhoto(out, ext: 'jpg', width: scaled.width, height: scaled.height);
    }
  }
  throw const SyncPhotoUnusable('not small enough');
}

/// Runs [normalizePhotoForSync] off the UI isolate.
Future<SyncPhoto> _normalizeInBackground(Uint8List bytes) => compute(normalizePhotoForSync, bytes);

/// [SyncPhotoPort] over the product photo providers: the folder natively,
/// IndexedDB in the web build ([productPhotoBlobStoreProvider]). [read] is
/// `ref.read` of the provider that owns the sync engine (or a container's
/// `read` in tests).
class ProductPhotoSyncPort implements SyncPhotoPort {
  ProductPhotoSyncPort(this._read, {Future<SyncPhoto> Function(Uint8List bytes)? normalize})
      : _normalize = normalize ?? _normalizeInBackground;

  final T Function<T>(ProviderListenable<T> provider) _read;
  final Future<SyncPhoto> Function(Uint8List bytes) _normalize;

  PhotoBlobStore? get _blobs => _read(productPhotoBlobStoreProvider);

  @override
  Future<Set<String>> ids() async {
    final blobs = _blobs;
    // the keys only: the bytes of every photo are not loaded to list them
    if (blobs != null) return blobs.keys();
    return (await _read(productPhotoStoreProvider).scan()).keys.toSet();
  }

  @override
  Future<SyncPhoto?> encode(String productId) async {
    final Uint8List? bytes;
    final blobs = _blobs;
    if (blobs != null) {
      bytes = await blobs.get(productId);
    } else {
      final f = await _read(productPhotoStoreProvider).fileFor(productId);
      bytes = f == null ? null : await f.readAsBytes();
    }
    if (bytes == null) return null;
    if (bytes.isEmpty) throw const SyncPhotoUnusable('empty file');
    return _normalize(bytes);
  }

  @override
  Future<bool> store(String productId, SyncPhoto photo) => _read(productPhotosProvider.notifier)
      .applySynced(productId, PreparedPhoto(photo.bytes, photo.ext, photo.width, photo.height));

  @override
  Future<bool> remove(String productId) => _read(productPhotosProvider.notifier).removeSynced(productId);
}
