// Product photos (CSI SCR-CAT-01/03, PICK-02/09/11/16): local files, no
// schema change. One file per product in `<app support>/product_photos/`
// (`DbLocation.photosDir`), named `<productId>.<ext>`, downscaled to
// [ProductPhotoStore.maxSide] px on the long side when saved.
//
// Backups copy the folder next to the backup file and restore it (M22
// BackupService / `DbLocation.applyPendingRestore`).
//
// Sync («добавил фото — у всех вышло»): every save, replacement and removal
// made here through [ProductPhotosNotifier] is recorded in the sync outbox
// (`AppDatabase.recordPhotoChange`); the engine sends the photo re-encoded
// as a small JPEG in the change log and writes photos of other registers
// back through [ProductPhotosNotifier.applySynced] /
// [ProductPhotosNotifier.removeSynced] (`product_photo_sync.dart`).
//
// Web build (docs/WEB.md): no folder; the photos are bytes in the browser's
// IndexedDB ([PhotoBlobStore], key = product id) and are shown through
// [ProductPhotoBytesImage]. Web backups do not carry them.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/db/database.dart';
import '../../../core/db/db_location.dart';
import '../../../core/image_format.dart';
import '../../../core/platform/browser_storage.dart';
import '../../../core/providers.dart' show databaseProvider;

export '../../../core/image_format.dart' show imageHeaderSize, sniffImageFormat;

/// The chosen file is not an image this app can read (wrong format or
/// corrupt), or is [tooLarge] to decode safely. The UI shows its own
/// message; [message] is for logs.
class ProductPhotoException implements Exception {
  const ProductPhotoException(this.message, {this.tooLarge = false});
  final String message;

  /// Over the file size or pixel limits (a different message for the user).
  final bool tooLarge;
  @override
  String toString() => 'ProductPhotoException: $message';
}

/// Image bytes ready to be stored.
class PreparedPhoto {
  const PreparedPhoto(this.bytes, this.ext, this.width, this.height);
  final Uint8List bytes;

  /// File extension without the dot: jpg, png or webp.
  final String ext;
  final int width;
  final int height;
}

/// Checks and downscales [bytes]: an image whose long side is at most
/// [maxSide] and that is not larger than [keepBytes] is kept as is (jpg,
/// png or webp); anything else is decoded at the target size and stored as
/// PNG. Throws [ProductPhotoException] for anything that is not a readable
/// image, and for an image too large to decode safely (more than
/// [ProductPhotoStore.maxPixels] pixels, a long side over
/// [ProductPhotoStore.maxDecodeSide] or a file over
/// [ProductPhotoStore.maxFileBytes]): PNG is decoded at full size before it
/// is scaled, so a small "bomb" file could otherwise take gigabytes of RAM.
Future<PreparedPhoto> preparePhoto(
  Uint8List bytes, {
  int maxSide = ProductPhotoStore.maxSide,
  int keepBytes = ProductPhotoStore.keepBytes,
}) async {
  if (bytes.length > ProductPhotoStore.maxFileBytes) {
    throw ProductPhotoException('file too large: ${bytes.length} bytes', tooLarge: true);
  }
  final format = sniffImageFormat(bytes);
  if (format == null) throw const ProductPhotoException('not a jpg, png or webp image');
  if (kIsWeb) return _preparePhotoWeb(bytes, format, maxSide: maxSide, keepBytes: keepBytes);
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final w = descriptor.width;
    final h = descriptor.height;
    if (w <= 0 || h <= 0) throw const ProductPhotoException('empty image');
    if (math.max(w, h) > ProductPhotoStore.maxDecodeSide || w * h > ProductPhotoStore.maxPixels) {
      throw ProductPhotoException('image too large: ${w}x$h', tooLarge: true);
    }
    final long = math.max(w, h);
    if (long <= maxSide && bytes.length <= keepBytes) {
      // decode once so a truncated file is refused now, not on the till
      codec = await descriptor.instantiateCodec();
      image = (await codec.getNextFrame()).image;
      return PreparedPhoto(bytes, format, w, h);
    }
    final scale = math.min(1.0, maxSide / long);
    final tw = math.max(1, (w * scale).round());
    final th = math.max(1, (h * scale).round());
    codec = await descriptor.instantiateCodec(targetWidth: tw, targetHeight: th);
    image = (await codec.getNextFrame()).image;
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw const ProductPhotoException('could not encode');
    return PreparedPhoto(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), 'png', tw, th);
  } on ProductPhotoException {
    rethrow;
  } catch (e) {
    throw ProductPhotoException('could not decode: $e');
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}

void _checkPixelLimits(int w, int h) {
  if (w <= 0 || h <= 0) throw const ProductPhotoException('empty image');
  if (math.max(w, h) > ProductPhotoStore.maxDecodeSide || w * h > ProductPhotoStore.maxPixels) {
    throw ProductPhotoException('image too large: ${w}x$h', tooLarge: true);
  }
}

/// [preparePhoto] in the browser: `ui.ImageDescriptor` is not implemented on
/// web, so the size limits are checked on the file header
/// ([imageHeaderSize]) before decoding, the browser decodes the whole image
/// (EXIF orientation applied), and a large one is scaled on a canvas.
Future<PreparedPhoto> _preparePhotoWeb(Uint8List bytes, String format,
    {required int maxSide, required int keepBytes}) async {
  final header = imageHeaderSize(bytes, format);
  if (header != null) _checkPixelLimits(header.$1, header.$2);
  ui.Codec? codec;
  ui.Image? image;
  ui.Image? scaled;
  try {
    codec = await ui.instantiateImageCodec(bytes);
    image = (await codec.getNextFrame()).image;
    final w = image.width;
    final h = image.height;
    _checkPixelLimits(w, h);
    final long = math.max(w, h);
    if (long <= maxSide && bytes.length <= keepBytes) return PreparedPhoto(bytes, format, w, h);
    final scale = math.min(1.0, maxSide / long);
    final tw = math.max(1, (w * scale).round());
    final th = math.max(1, (h * scale).round());
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Rect.fromLTWH(0, 0, tw.toDouble(), th.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );
    final picture = recorder.endRecording();
    try {
      scaled = await picture.toImage(tw, th);
    } finally {
      picture.dispose();
    }
    final data = await scaled.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw const ProductPhotoException('could not encode');
    return PreparedPhoto(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), 'png', tw, th);
  } on ProductPhotoException {
    rethrow;
  } catch (e) {
    throw ProductPhotoException('could not decode: $e');
  } finally {
    scaled?.dispose();
    image?.dispose();
    codec?.dispose();
  }
}

/// Moves [tmp] over [target], replacing it. Injected in tests to simulate a
/// locked file (antivirus, indexer).
typedef PhotoRename = Future<File> Function(File tmp, String target);

Future<File> _defaultRename(File tmp, String target) => tmp.rename(target);

/// Files of product photos in one folder ([dir]).
class ProductPhotoStore {
  ProductPhotoStore(this.dir, {PhotoRename? rename, this.retryDelay = const Duration(milliseconds: 50)})
      : _rename = rename ?? _defaultRename;

  /// The photo folder (created on first save). Injected for tests.
  final Future<Directory> Function() dir;
  final PhotoRename _rename;

  /// Pause between rename attempts (a locked file is usually released soon).
  final Duration retryDelay;

  /// Rename attempts before a save gives up (the old photo is then kept).
  static const renameAttempts = 3;

  /// Accepted extensions (file picker filter and folder scan).
  static const extensions = ['jpg', 'jpeg', 'png', 'webp'];

  /// Long side of a stored photo, px.
  static const maxSide = 400;

  /// A small enough image is stored without re-encoding.
  static const keepBytes = 256 * 1024;

  /// Largest picked file, bytes (checked before it is read into memory).
  static const maxFileBytes = 30 * 1024 * 1024;

  /// Largest image that is decoded: 50 MP and 12000 px on the long side.
  static const maxPixels = 50 * 1000 * 1000;
  static const maxDecodeSide = 12000;

  static final _safeId = RegExp(r'^[A-Za-z0-9_-]+$');

  static String _checkId(String productId) {
    if (!_safeId.hasMatch(productId)) throw ArgumentError.value(productId, 'productId');
    return productId;
  }

  static String? _extOf(String path) {
    final e = p.extension(path).toLowerCase();
    if (e.isEmpty) return null;
    final x = e.substring(1);
    return extensions.contains(x) ? x : null;
  }

  /// Product id -> photo file, for every photo in the folder. A missing
  /// folder is an empty map.
  Future<Map<String, File>> scan() async {
    final d = await dir();
    if (!await d.exists()) return {};
    final out = <String, File>{};
    await for (final e in d.list(followLinks: false)) {
      if (e is! File || _extOf(e.path) == null) continue;
      final id = p.basenameWithoutExtension(e.path);
      if (_safeId.hasMatch(id)) out[id] = e;
    }
    return out;
  }

  /// The photo of [productId] or null.
  Future<File?> fileFor(String productId) async {
    final d = await dir();
    for (final x in extensions) {
      final f = File(p.join(d.path, '${_checkId(productId)}.$x'));
      if (await f.exists()) return f;
    }
    return null;
  }

  /// Stores [bytes] as the photo of [productId] (downscaled, see
  /// [preparePhoto]) and removes the previous one. Returns the new file.
  Future<File> save(String productId, Uint8List bytes) async {
    _checkId(productId);
    return savePrepared(productId, await preparePhoto(bytes));
  }

  /// Stores an image that already went through [preparePhoto] as the photo
  /// of [productId], without decoding it again. The new file is written next
  /// to the target and renamed over it (up to [renameAttempts] tries); only
  /// then are photos with other extensions removed. When the rename keeps
  /// failing, the temporary file is removed, the previous photo stays as it
  /// was and the error is rethrown.
  Future<File> savePrepared(String productId, PreparedPhoto prepared) async {
    _checkId(productId);
    final d = await dir();
    if (!await d.exists()) await d.create(recursive: true);
    final target = File(p.join(d.path, '$productId.${prepared.ext}'));
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(prepared.bytes, flush: true);
    for (var attempt = 1;; attempt++) {
      try {
        await _rename(tmp, target.path);
        break;
      } catch (_) {
        if (attempt >= renameAttempts) {
          try {
            if (await tmp.exists()) await tmp.delete();
          } catch (_) {/* best effort */}
          rethrow;
        }
        await Future<void>.delayed(retryDelay);
      }
    }
    for (final x in extensions) {
      final old = File(p.join(d.path, '$productId.$x'));
      if (old.path == target.path) continue;
      try {
        if (await old.exists()) await old.delete();
      } catch (_) {
        // a stale photo with another extension; removed on the next save
      }
    }
    return target;
  }

  /// Removes the photo of [productId]; false when there was none.
  Future<bool> delete(String productId) async {
    _checkId(productId);
    final d = await dir();
    var any = false;
    for (final x in extensions) {
      final f = File(p.join(d.path, '$productId.$x'));
      if (await f.exists()) {
        await f.delete();
        any = true;
      }
    }
    return any;
  }
}

/// A [FileImage] that also carries the revision of the photo, so a replaced
/// file (same path) is not served from the image cache.
@immutable
class ProductPhotoImage extends FileImage {
  const ProductPhotoImage(super.file, {required this.revision});
  final int revision;

  @override
  Future<ProductPhotoImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<ProductPhotoImage>(this);

  @override
  bool operator ==(Object other) =>
      other is ProductPhotoImage &&
      other.runtimeType == runtimeType &&
      other.file.path == file.path &&
      other.scale == scale &&
      other.revision == revision;

  @override
  int get hashCode => Object.hash(file.path, scale, revision);
}

/// A photo kept as bytes (web build), equal for the same product and
/// revision so a replaced photo is not served from the image cache.
@immutable
class ProductPhotoBytesImage extends MemoryImage {
  const ProductPhotoBytesImage(this.productId, super.bytes, {required this.revision});
  final String productId;
  final int revision;

  @override
  Future<ProductPhotoBytesImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<ProductPhotoBytesImage>(this);

  @override
  bool operator ==(Object other) =>
      other is ProductPhotoBytesImage &&
      other.productId == productId &&
      other.scale == scale &&
      other.revision == revision;

  @override
  int get hashCode => Object.hash(productId, scale, revision);
}

/// Known photos: product id -> file (or bytes in the web build, [blobs]),
/// with a revision per photo and a [revision] counter that grows on every
/// change.
@immutable
class ProductPhotos {
  const ProductPhotos(
      {this.files = const {}, this.blobs = const {}, this.revisions = const {}, this.revision = 0, this.loaded = false});
  final Map<String, File> files;

  /// Photos of the web build (no files).
  final Map<String, Uint8List> blobs;
  final Map<String, int> revisions;
  final int revision;

  /// False until the folder was read once.
  final bool loaded;

  File? fileOf(String productId) => files[productId];

  /// Image of the photo FILE of [productId], or null when the product has
  /// no photo file. Equal for the same file and revision.
  ProductPhotoImage? imageOf(String productId) {
    final f = files[productId];
    return f == null ? null : ProductPhotoImage(f, revision: revisions[productId] ?? 0);
  }

  /// Image of [productId] for `Image`/`DdProductPhoto` (the file natively,
  /// the bytes in the web build), or null when the product has no photo.
  ImageProvider? photoOf(String productId) {
    final f = imageOf(productId);
    if (f != null) return f;
    final b = blobs[productId];
    return b == null ? null : ProductPhotoBytesImage(productId, b, revision: revisions[productId] ?? 0);
  }

  /// Product ids that have a photo.
  Iterable<String> get ids => {...files.keys, ...blobs.keys};
}

/// Photos as bytes by product id (web build: IndexedDB).
abstract class PhotoBlobStore {
  Future<Map<String, Uint8List>> scan();

  /// The product ids that have a photo (without loading the photos).
  Future<Set<String>> keys();

  /// The photo of [productId] or null.
  Future<Uint8List?> get(String productId);
  Future<void> put(String productId, Uint8List bytes);
  Future<bool> delete(String productId);
}

/// [PhotoBlobStore] in the browser's IndexedDB ([BlobStore.photos]).
class BrowserPhotoBlobStore implements PhotoBlobStore {
  final _store = BlobStore(BlobStore.photos);

  @override
  Future<Map<String, Uint8List>> scan() async {
    final out = <String, Uint8List>{};
    for (final id in await _store.keys()) {
      final b = await _store.get(id);
      if (b != null) out[id] = b;
    }
    return out;
  }

  @override
  Future<Set<String>> keys() async => (await _store.keys()).toSet();

  @override
  Future<Uint8List?> get(String productId) => _store.get(productId);

  @override
  Future<void> put(String productId, Uint8List bytes) => _store.put(productId, bytes);

  @override
  Future<bool> delete(String productId) async {
    final had = await _store.get(productId) != null;
    await _store.delete(productId);
    return had;
  }
}

/// The photo store of the web build; null natively (files in a folder).
final productPhotoBlobStoreProvider = Provider<PhotoBlobStore?>((ref) => kIsWeb ? BrowserPhotoBlobStore() : null);

/// Photo folder (overridden in tests with a temp dir).
final productPhotoDirProvider = Provider<Future<Directory> Function()>((ref) => DbLocation.photosDir);

final productPhotoStoreProvider =
    Provider<ProductPhotoStore>((ref) => ProductPhotoStore(ref.watch(productPhotoDirProvider)));

/// Index of the product photos; widgets watch
/// `productPhotosProvider.select((s) => s.photoOf(id))`.
final productPhotosProvider = NotifierProvider<ProductPhotosNotifier, ProductPhotos>(ProductPhotosNotifier.new);

class ProductPhotosNotifier extends Notifier<ProductPhotos> {
  /// Sequence number of the last [setPhoto]/[removePhoto] change, and the
  /// number at which each product's photo last changed. A folder scan that
  /// started before a change must not undo it (a new product's photo saved
  /// while the first scan was still running vanished until a restart).
  int _changeSeq = 0;
  final _changedAt = <String, int>{};

  /// Saves and removals made here that are in progress, per product (from
  /// the start of the write until the change is recorded for sync): a photo
  /// from another register arriving meanwhile is not written over the
  /// user's ([applySynced] answers false; the local one is newer and is
  /// sent next). Without it the user's photo was overwritten and the
  /// other register's bytes were sent under the user's change.
  final _localBusy = <String, int>{};

  /// The file write of each product in progress: writes of one product run
  /// one after another (the same temporary file).
  final _writing = <String, Future<void>>{};

  Future<T> _local<T>(String productId, Future<T> Function() change) async {
    _localBusy[productId] = (_localBusy[productId] ?? 0) + 1;
    try {
      return await change();
    } finally {
      final n = _localBusy[productId]! - 1;
      if (n == 0) {
        _localBusy.remove(productId);
      } else {
        _localBusy[productId] = n;
      }
    }
  }

  Future<T> _serial<T>(String productId, Future<T> Function() write) {
    final prev = _writing[productId] ?? Future<void>.value();
    final next = prev.then((_) => write());
    final done = next.then<void>((_) {}, onError: (Object _) {});
    _writing[productId] = done;
    unawaited(done.whenComplete(() {
      if (identical(_writing[productId], done)) _writing.remove(productId);
    }));
    return next;
  }

  @override
  ProductPhotos build() {
    final blobs = ref.watch(productPhotoBlobStoreProvider);
    if (blobs != null) {
      unawaited(_loadBlobs(blobs));
    } else {
      final store = ref.watch(productPhotoStoreProvider);
      unawaited(_load(store));
    }
    // a rebuild (new store) keeps showing the known photos while the folder
    // is read again, instead of blanking every tile
    final prev = stateOrNull;
    return prev == null ? const ProductPhotos() : ProductPhotos(
        files: prev.files, blobs: prev.blobs, revisions: prev.revisions, revision: prev.revision, loaded: prev.loaded);
  }

  /// Web build: reads the browser photo store (same merge rules as [_load]).
  Future<void> _loadBlobs(PhotoBlobStore store) async {
    final startedAt = _changeSeq;
    Map<String, Uint8List> blobs;
    try {
      blobs = await store.scan();
    } catch (e) {
      debugPrint('Product photos: browser storage not readable ($e)');
      blobs = const {};
    }
    if (!ref.mounted) return;
    final cur = state;
    final rev = cur.revision + 1;
    final merged = <String, Uint8List>{...blobs};
    final revisions = <String, int>{for (final id in blobs.keys) id: rev};
    for (final e in _changedAt.entries) {
      if (e.value <= startedAt) continue;
      final b = cur.blobs[e.key];
      if (b == null) {
        merged.remove(e.key);
        revisions.remove(e.key);
      } else {
        merged[e.key] = b;
        revisions[e.key] = cur.revisions[e.key] ?? rev;
      }
    }
    state = ProductPhotos(
      blobs: Map.unmodifiable(merged),
      revisions: Map.unmodifiable(revisions),
      revision: rev,
      loaded: true,
    );
  }

  Future<void> _load(ProductPhotoStore store) async {
    final startedAt = _changeSeq;
    Map<String, File> files;
    try {
      files = await store.scan();
    } catch (_) {
      // no app-support dir (tests, odd platforms): no photos, never an error
      files = const {};
    }
    if (!ref.mounted) return;
    final cur = state;
    final rev = cur.revision + 1;
    final merged = <String, File>{...files};
    final revisions = <String, int>{for (final id in files.keys) id: rev};
    // changes made while the scan ran win over what the scan saw
    for (final e in _changedAt.entries) {
      if (e.value <= startedAt) continue;
      final f = cur.files[e.key];
      if (f == null) {
        merged.remove(e.key);
        revisions.remove(e.key);
      } else {
        merged[e.key] = f;
        revisions[e.key] = cur.revisions[e.key] ?? rev;
      }
    }
    state = ProductPhotos(
      files: Map.unmodifiable(merged),
      revisions: Map.unmodifiable(revisions),
      revision: rev,
      loaded: true,
    );
  }

  /// Reads the folder again (after a restore, in tests).
  Future<void> reload() async {
    _evictAll();
    final blobs = ref.read(productPhotoBlobStoreProvider);
    if (blobs != null) {
      await _loadBlobs(blobs);
    } else {
      await _load(ref.read(productPhotoStoreProvider));
    }
  }

  /// Stores [bytes] as the photo of [productId] and records it for sync.
  /// Throws [ProductPhotoException] when the bytes are not a readable image.
  Future<void> setPhoto(String productId, Uint8List bytes) => _local(productId, () async {
        if (ref.read(productPhotoBlobStoreProvider) != null) {
          ProductPhotoStore._checkId(productId);
          await _put(productId, await preparePhoto(bytes));
        } else {
          final store = ref.read(productPhotoStoreProvider);
          _stored(productId, await _serial(productId, () => store.save(productId, bytes)));
        }
        await _recordSync(productId, removed: false);
      });

  /// Stores a photo already prepared by [preparePhoto] (the editor did it
  /// when the file was picked): no second decode. Recorded for sync.
  Future<void> setPrepared(String productId, PreparedPhoto prepared) => _local(productId, () async {
        await _put(productId, prepared);
        await _recordSync(productId, removed: false);
      });

  /// A photo received from another register (sync engine): stored and
  /// shown like [setPrepared] (the image cache entry of the old photo is
  /// evicted, tiles get a new image key) but NOT recorded for sync. False
  /// (nothing written) while the photo of [productId] is being changed here.
  Future<bool> applySynced(String productId, PreparedPhoto prepared) async {
    if (_localBusy.containsKey(productId)) return false;
    await _put(productId, prepared);
    return true;
  }

  /// Another register removed the photo: like [removePhoto], not recorded.
  /// False like [applySynced].
  Future<bool> removeSynced(String productId) async {
    if (_localBusy.containsKey(productId)) return false;
    await _remove(productId);
    return true;
  }

  Future<void> _put(String productId, PreparedPhoto prepared) async {
    final blobs = ref.read(productPhotoBlobStoreProvider);
    if (blobs != null) {
      final id = ProductPhotoStore._checkId(productId);
      await _serial(productId, () => blobs.put(id, prepared.bytes));
      _storedBytes(productId, prepared.bytes);
      return;
    }
    final store = ref.read(productPhotoStoreProvider);
    _stored(productId, await _serial(productId, () => store.savePrepared(productId, prepared)));
  }

  /// Records a change made here in the sync outbox (after the photo was
  /// written: a failed save sends nothing). Without a database (tests of
  /// the photo widgets that never sync) there is nothing to record. The
  /// photo is saved either way: a database that cannot be written right now
  /// (closed by a store switch) only costs the sync of this change.
  Future<void> _recordSync(String productId, {required bool removed}) async {
    final AppDatabase db;
    try {
      db = ref.read(databaseProvider);
    } catch (_) {
      return;
    }
    try {
      await db.recordPhotoChange(productId, removed: removed);
    } catch (e) {
      debugPrint('Product photo change not recorded for sync: $e');
    }
  }

  void _storedBytes(String productId, Uint8List bytes) {
    if (!ref.mounted) return;
    _changedAt[productId] = ++_changeSeq;
    _evict(productId);
    final rev = state.revision + 1;
    state = ProductPhotos(
      blobs: Map.unmodifiable({...state.blobs, productId: bytes}),
      revisions: Map.unmodifiable({...state.revisions, productId: rev}),
      revision: rev,
      loaded: state.loaded,
    );
  }

  void _stored(String productId, File file) {
    if (!ref.mounted) return;
    _changedAt[productId] = ++_changeSeq;
    _evict(productId);
    final rev = state.revision + 1;
    state = ProductPhotos(
      files: Map.unmodifiable({...state.files, productId: file}),
      revisions: Map.unmodifiable({...state.revisions, productId: rev}),
      revision: rev,
      loaded: state.loaded,
    );
  }

  /// Removes the photo of [productId] (file and index) and records it for
  /// sync.
  Future<void> removePhoto(String productId) => _local(productId, () async {
        await _remove(productId);
        await _recordSync(productId, removed: true);
      });

  Future<void> _remove(String productId) async {
    final blobs = ref.read(productPhotoBlobStoreProvider);
    if (blobs != null) {
      final id = ProductPhotoStore._checkId(productId);
      await _serial(productId, () => blobs.delete(id));
    } else {
      final store = ref.read(productPhotoStoreProvider);
      await _serial(productId, () => store.delete(productId));
    }
    if (!ref.mounted) return;
    _changedAt[productId] = ++_changeSeq;
    _evict(productId);
    final rev = state.revision + 1;
    state = ProductPhotos(
      files: Map.unmodifiable({...state.files}..remove(productId)),
      blobs: Map.unmodifiable({...state.blobs}..remove(productId)),
      revisions: Map.unmodifiable({...state.revisions}..remove(productId)),
      revision: rev,
      loaded: state.loaded,
    );
  }

  void _evict(String productId) {
    final old = state.photoOf(productId);
    if (old == null) return;
    try {
      PaintingBinding.instance.imageCache.evict(old);
    } catch (_) {/* no binding (pure Dart tests) */}
  }

  void _evictAll() {
    for (final id in state.ids) {
      _evict(id);
    }
  }
}
