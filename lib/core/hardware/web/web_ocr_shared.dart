// Pure-Dart parts of the browser OCR (unit-tested on the VM).
import 'dart:convert';

/// Self-hosted OCR engine files (approved downloads, docs/WEB.md); paths
/// relative to the app's base URL. The language data is copied from the
/// Android assets into `tessdata/` by tool/build_web.dart.
abstract final class TesseractFiles {
  static const script = 'vendor/tesseract/6.0.1/tesseract.min.js';
  static const worker = 'vendor/tesseract/6.0.1/worker.min.js';

  /// Folder: tesseract.js picks `tesseract-core[-simd]-lstm.wasm.js` itself
  /// (LSTM only, OEM 1, matches tessdata_fast).
  static const core = 'vendor/tesseract-core/6.0.0/';
  static const langs = 'tessdata';
}

/// Invoice photos kept in the browser (IndexedDB) and when each was stored,
/// so copies older than the keep period are purged like on Android.
class InvoicePhotoIndex {
  InvoicePhotoIndex(this.storedAt);

  /// sha256 -> stored at (ms since epoch).
  final Map<String, int> storedAt;

  static InvoicePhotoIndex decode(String? raw) {
    if (raw == null || raw.isEmpty) return InvoicePhotoIndex({});
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return InvoicePhotoIndex({});
      return InvoicePhotoIndex({
        for (final e in j.entries)
          if (e.key is String && e.value is num) e.key as String: (e.value as num).toInt(),
      });
    } catch (_) {
      return InvoicePhotoIndex({});
    }
  }

  String encode() => jsonEncode(storedAt);

  /// Hashes stored before [now] - [keep]; they are removed from the index.
  List<String> takeExpired(DateTime now, Duration keep) {
    final limit = now.subtract(keep).millisecondsSinceEpoch;
    final old = [for (final e in storedAt.entries) if (e.value < limit) e.key];
    for (final h in old) {
      storedAt.remove(h);
    }
    return old;
  }
}

/// Target size of the image prepared for OCR: the long side at most
/// [maxSide] px (the Android preparation uses the same limit).
({int width, int height}) ocrTargetSize(int width, int height, {int maxSide = 3200}) {
  final long = width > height ? width : height;
  if (long <= maxSide || long == 0) return (width: width, height: height);
  final k = maxSide / long;
  return (width: (width * k).round().clamp(1, maxSide), height: (height * k).round().clamp(1, maxSide));
}
