// Image bytes without decoding them: the format by its signature and the
// size stored in the header. Pure Dart (no Flutter, no engine): used by the
// product photo store (M04, picked files) and by the sync engine (M22, photos
// received from other registers), which may only import core.
import 'dart:typed_data';

/// Format of [bytes] by its signature: `jpg`, `png`, `webp` or null.
String? sniffImageFormat(List<int> bytes) {
  if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return 'jpg';
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return 'png';
  }
  if (bytes.length >= 12 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
    return 'webp';
  }
  return null;
}

/// Width and height stored in the header of a jpg, png or webp file
/// ([format] from [sniffImageFormat]), without decoding it; null when the
/// header cannot be read. For a jpg this is the stored size, before any EXIF
/// rotation (same pixel count, so it serves the size limits).
(int, int)? imageHeaderSize(Uint8List b, String format) {
  int be16(int i) => (b[i] << 8) | b[i + 1];
  int le16(int i) => b[i] | (b[i + 1] << 8);
  int le24(int i) => b[i] | (b[i + 1] << 8) | (b[i + 2] << 16);
  switch (format) {
    case 'png':
      if (b.length < 24) return null;
      return ((be16(16) << 16) | be16(18), (be16(20) << 16) | be16(22));
    case 'webp':
      if (b.length < 30) return null;
      final chunk = String.fromCharCodes(b.sublist(12, 16));
      if (chunk == 'VP8 ') return (le16(26) & 0x3FFF, le16(28) & 0x3FFF);
      if (chunk == 'VP8L') {
        final bits = b[21] | (b[22] << 8) | (b[23] << 16) | (b[24] << 24);
        return ((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1);
      }
      if (chunk == 'VP8X') return (le24(24) + 1, le24(27) + 1);
      return null;
    case 'jpg':
      var i = 2;
      while (i + 9 < b.length) {
        if (b[i] != 0xFF) return null;
        final m = b[i + 1];
        if (m == 0xFF) {
          i++; // fill byte
          continue;
        }
        if (m == 0x01 || (m >= 0xD0 && m <= 0xD8)) {
          i += 2; // markers without a length
          continue;
        }
        // SOF0..SOF15 except DHT (C4), JPG (C8) and DAC (CC)
        if (m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC) {
          return (be16(i + 7), be16(i + 5));
        }
        if (m == 0xDA || m == 0xD9) return null; // scan data before any frame header
        i += 2 + be16(i + 2);
      }
      return null;
  }
  return null;
}
