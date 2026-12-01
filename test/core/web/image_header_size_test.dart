// imageHeaderSize: the size limits of the web photo path (preparePhoto on
// web cannot use ui.ImageDescriptor) are checked on the file header.
import 'dart:typed_data';

import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/png_fixture.dart';

void main() {
  test('png: IHDR size', () {
    expect(imageHeaderSize(makeTestPng(37, 21), 'png'), (37, 21));
    expect(imageHeaderSize(makePngHeaderOnly(20000, 30000), 'png'), (20000, 30000));
  });

  test('jpg: frame header after APP0 and a DQT segment, fill bytes skipped', () {
    final b = Uint8List.fromList([
      0xFF, 0xD8, // SOI
      0xFF, 0xE0, 0x00, 0x10, ...List.filled(14, 0), // APP0, length 16
      0xFF, 0xDB, 0x00, 0x04, 0x00, 0x00, // DQT, length 4
      0xFF, 0xFF, // fill byte
      0xFF, 0xC2, 0x00, 0x11, 0x08, 0x02, 0x58, 0x04, 0x00, 0x03, ...List.filled(9, 0), // SOF2 600x1024 (h, w)
    ]);
    expect(sniffImageFormat(b), 'jpg');
    expect(imageHeaderSize(b, 'jpg'), (1024, 600));
  });

  test('jpg: scan before a frame header or garbage gives null', () {
    expect(imageHeaderSize(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xDA, 0, 4, 0, 0, 0, 0, 0, 0]), 'jpg'), isNull);
    expect(imageHeaderSize(Uint8List.fromList([0xFF, 0xD8, 0x12, 0x34, ...List.filled(12, 0)]), 'jpg'), isNull);
  });

  test('webp: VP8X, VP8L and VP8 headers', () {
    List<int> riff(String chunk) => [...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBP'.codeUnits, ...chunk.codeUnits];
    final vp8x = Uint8List.fromList([...riff('VP8X'), 10, 0, 0, 0, 0, 0, 0, 0, 0x1F, 0x03, 0x00, 0xDF, 0x01, 0x00, 0, 0]);
    expect(imageHeaderSize(vp8x, 'webp'), (800, 480));
    // VP8L: 0x2F signature at 20, then 14-bit width-1 and height-1
    const w = 300, h = 200;
    final bits = (w - 1) | ((h - 1) << 14);
    final vp8l = Uint8List.fromList(
        [...riff('VP8L'), 0, 0, 0, 0, 0x2F, bits & 0xFF, (bits >> 8) & 0xFF, (bits >> 16) & 0xFF, (bits >> 24) & 0xFF, 0, 0, 0, 0, 0]);
    expect(imageHeaderSize(vp8l, 'webp'), (300, 200));
    // VP8: frame tag (3 bytes) + start code 9D 01 2A at 23, then 14-bit sizes
    final vp8 = Uint8List.fromList([...riff('VP8 '), 0, 0, 0, 0, 0, 0, 0, 0x9D, 0x01, 0x2A, 0x40, 0x01, 0xF0, 0x00, 0, 0]);
    expect(imageHeaderSize(vp8, 'webp'), (320, 240));
  });
}
