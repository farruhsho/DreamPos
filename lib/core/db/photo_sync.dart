// Product photos in the change log (entity `product_photo`,
// `productPhotoEntity` in sync_tables.dart): the payload codec
// and what the sync engine (M22) needs from the photo store (M04), which it
// may not import. «Добавил фото — у всех вышло»: no Cloud Storage (the
// Spark plan has none), the photo travels in the same change log as the
// rows, inside the change's payload string.
//
// Payload of an upsert, one JSON object of scalars like a row:
//
//   {"data": "<base64 of the image>", "ext": "jpg", "w": 400, "h": 300}
//
// The sending register re-encodes its photo as a JPEG of at most
// [SyncPhoto.maxSide] px on the long side and about [SyncPhoto.targetBytes]
// (≈ 110 KB of base64; Firestore allows 1 MiB per change document). A
// receiver accepts a jpg, png or webp of at most [SyncPhoto.maxBytes]
// decoded and [SyncPhoto.maxRemoteSide] px; anything else is rejected
// alone ([SyncPhoto.fromPayload] throws [FormatException], recorded as a
// `rejected` conflict). A delete (photo removed) has no payload.
import 'dart:convert';
import 'dart:typed_data';

import '../image_format.dart';

/// A product photo as it travels between registers.
class SyncPhoto {
  const SyncPhoto(this.bytes, {required this.ext, required this.width, required this.height});

  /// The image file (jpg, png or webp).
  final Uint8List bytes;

  /// `jpg`, `png` or `webp` (the format of [bytes]).
  final String ext;
  final int width;
  final int height;

  /// Long side of a photo the app sends, px (the size of a stored photo,
  /// `ProductPhotoStore.maxSide`).
  static const maxSide = 400;

  /// What a sent photo is re-encoded down to (JPEG quality steps, then
  /// smaller sides).
  static const targetBytes = 80 * 1024;

  /// Largest photo accepted from another register, decoded bytes.
  static const maxBytes = 1024 * 1024;

  /// Largest side accepted from another register, px (a later version may
  /// send larger photos than [maxSide]; a bigger one is a broken payload).
  static const maxRemoteSide = 2048;

  /// Product ids are uuids; anything that could leave the photo folder is
  /// refused.
  static final safeId = RegExp(r'^[A-Za-z0-9_-]{1,200}$');

  /// The change payload.
  Map<String, Object?> toPayload() => {'data': base64Encode(bytes), 'ext': ext, 'w': width, 'h': height};

  /// Checks a received payload: base64, a jpg / png / webp signature that
  /// matches `ext`, at most [maxBytes] decoded, a readable header of at most
  /// [maxRemoteSide] px, and positive `w` / `h` within the same limit.
  /// Throws [FormatException] for anything else.
  factory SyncPhoto.fromPayload(Map<String, Object?>? p) {
    if (p == null) throw const FormatException('photo: no payload');
    final data = p['data'];
    final ext = p['ext'];
    int side(Object? v) {
      final n = v is int ? v : (v is double && v == v.truncateToDouble() ? v.toInt() : null);
      if (n == null || n < 1 || n > maxRemoteSide) throw const FormatException('photo: size');
      return n;
    }

    if (data is! String || ext is! String) throw const FormatException('photo: fields');
    // base64 of maxBytes, before decoding anything
    if (data.isEmpty || data.length > (maxBytes + 2) ~/ 3 * 4) throw const FormatException('photo: length');
    final w = side(p['w']), h = side(p['h']);
    final bytes = base64Decode(data);
    if (bytes.isEmpty || bytes.length > maxBytes) throw const FormatException('photo: bytes');
    final format = sniffImageFormat(bytes);
    if (format == null || format != ext) throw const FormatException('photo: format');
    final header = imageHeaderSize(bytes, format);
    if (header == null) throw const FormatException('photo: header');
    final (hw, hh) = header;
    if (hw < 1 || hh < 1 || hw > maxRemoteSide || hh > maxRemoteSide) throw const FormatException('photo: dimensions');
    return SyncPhoto(bytes, ext: format, width: w, height: h);
  }

  /// Bytes the payload of this photo takes in a change (base64 + fields).
  int get payloadBytes => (bytes.length + 2) ~/ 3 * 4 + 48;
}

/// The photo exists but can never be sent: not a readable image, or not
/// small enough even after re-encoding. The engine records a conflict and
/// does not retry it (a new photo of the product is sent as usual).
class SyncPhotoUnusable implements Exception {
  const SyncPhotoUnusable(this.message);
  final String message;
  @override
  String toString() => 'SyncPhotoUnusable: $message';
}

/// What the sync engine needs from the product photo store (implemented by
/// M04 `ProductPhotoSyncPort`; tests use an in-memory one).
abstract interface class SyncPhotoPort {
  /// Product ids that have a photo on this register.
  Future<Set<String>> ids();

  /// The photo of [productId] encoded for the change log, or null when the
  /// product has no photo. Throws [SyncPhotoUnusable] when it cannot be
  /// sent at all; any other error is temporary (retried on the next sync).
  Future<SyncPhoto?> encode(String productId);

  /// Stores a photo received from another register (already checked by
  /// [SyncPhoto.fromPayload]) as the photo of [productId], replacing the
  /// current one, and refreshes the photos on screen. Never recorded in the
  /// outbox. False (nothing written) while a photo of [productId] is being
  /// saved or removed on this register: that one is newer and is sent next.
  /// Throws when the photo cannot be written here (the engine skips it).
  Future<bool> store(String productId, SyncPhoto photo);

  /// Removes the photo of [productId] (another register removed it) and
  /// refreshes the photos on screen. Never recorded in the outbox. False
  /// like [store].
  Future<bool> remove(String productId);
}
