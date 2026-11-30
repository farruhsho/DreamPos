// Tiny PNG encoder for tests and the screenshot harness (no packages, no
// engine): an RGB image with a diagonal gradient between two colours, so a
// demo product photo looks like a picture and not a flat block.
import 'dart:io';
import 'dart:typed_data';

final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}

List<int> _u32(int v) => [(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF];

List<int> _chunk(String type, List<int> data) {
  final td = [...type.codeUnits, ...data];
  return [..._u32(data.length), ...td, ..._u32(_crc32(td))];
}

/// PNG of [width] x [height] with a gradient from [from] to [to] (0xRRGGBB)
/// and a lighter disc in the middle.
Uint8List makeTestPng(int width, int height, {int from = 0x3B82F6, int to = 0x1E3A8A}) {
  final raw = BytesBuilder();
  int ch(int c, int shift) => (c >> shift) & 0xFF;
  final cx = width / 2, cy = height / 2, rad = (width < height ? width : height) * 0.28;
  for (var y = 0; y < height; y++) {
    raw.addByte(0); // filter: none
    for (var x = 0; x < width; x++) {
      final t = (x + y) / (width + height);
      var r = (ch(from, 16) + (ch(to, 16) - ch(from, 16)) * t).round();
      var g = (ch(from, 8) + (ch(to, 8) - ch(from, 8)) * t).round();
      var b = (ch(from, 0) + (ch(to, 0) - ch(from, 0)) * t).round();
      final dx = x - cx, dy = y - cy;
      if (dx * dx + dy * dy < rad * rad) {
        r = (r + 255) ~/ 2;
        g = (g + 255) ~/ 2;
        b = (b + 255) ~/ 2;
      }
      raw
        ..addByte(r)
        ..addByte(g)
        ..addByte(b);
    }
  }
  final ihdr = [..._u32(width), ..._u32(height), 8, 2, 0, 0, 0];
  return Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    ..._chunk('IHDR', ihdr),
    ..._chunk('IDAT', ZLibEncoder().convert(raw.takeBytes())),
    ..._chunk('IEND', const []),
  ]);
}

/// A tiny PNG whose header claims [width] x [height] (a decompression-bomb
/// shape: a few bytes on disk, gigabytes when decoded). Almost no pixel data
/// is present, so decoding it fully would fail as well.
Uint8List makePngHeaderOnly(int width, int height) {
  final ihdr = [..._u32(width), ..._u32(height), 8, 2, 0, 0, 0];
  return Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    ..._chunk('IHDR', ihdr),
    ..._chunk('IDAT', ZLibEncoder().convert(List<int>.filled(16, 0))),
    ..._chunk('IEND', const []),
  ]);
}

/// Width and height from a PNG header.
(int, int) pngSize(List<int> png) {
  int u32(int o) => (png[o] << 24) | (png[o + 1] << 16) | (png[o + 2] << 8) | png[o + 3];
  return (u32(16), u32(20));
}
