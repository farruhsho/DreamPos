// DdBrandMark: paints the tile and the strokes, picks the 16 px art up to
// 24 device px (like the ICO 16/20/24 frames), and hides from semantics unless labelled.
import 'dart:ui' as ui;

import 'package:dreampos/core/design/brand/dd_brand_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The mark at [side] logical px, rasterised at [dpr] (image side x dpr).
Future<List<int>> _pixels(double side, {double dpr = 1}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(dpr);
  DdBrandMarkPainter(devicePixelRatio: dpr).paint(canvas, Size.square(side));
  final px = (side * dpr).toInt();
  final image = await recorder.endRecording().toImage(px, px);
  final data = await image.toByteData();
  return data!.buffer.asUint8List();
}

int _argb(List<int> rgba, int side, int x, int y) {
  final i = (y * side + x) * 4;
  return (rgba[i + 3] << 24) | (rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2];
}

void main() {
  test('16 px: pixel-tuned art (tile, white strokes at x 3..5 and 7..8, lilac at 10..12)', () async {
    final px = await _pixels(16);
    expect(_argb(px, 16, 0, 0) >>> 24, lessThan(0xFF), reason: 'rounded corner');
    expect(_argb(px, 16, 1, 8), DdBrandMark.tile.toARGB32());
    expect(_argb(px, 16, 4, 8), DdBrandMark.stroke.toARGB32());
    expect(_argb(px, 16, 6, 8), DdBrandMark.tile.toARGB32());
    expect(_argb(px, 16, 8, 8), DdBrandMark.stroke.toARGB32());
    expect(_argb(px, 16, 11, 8), DdBrandMark.accent.toARGB32());
    expect(_argb(px, 16, 14, 8), DdBrandMark.tile.toARGB32());
  });

  test('24 px at dpr 1 uses the 16 px art (three strokes, as in the ICO)', () async {
    final px = await _pixels(24);
    // 16 art x1.5: white 5..8 and 11..13, gap at 14, lilac 15..19. The 256
    // art would put its third (white) stroke at 14.
    expect(_argb(px, 24, 6, 12), DdBrandMark.stroke.toARGB32());
    expect(_argb(px, 24, 12, 12), DdBrandMark.stroke.toARGB32());
    expect(_argb(px, 24, 14, 12), DdBrandMark.tile.toARGB32());
    expect(_argb(px, 24, 17, 12), DdBrandMark.accent.toARGB32());
  });

  test('16 logical px at dpr 2 (32 device px) uses the 256 art', () async {
    final px = await _pixels(16, dpr: 2);
    // 256 art at 32 px: third white stroke at 18..20; the 16 art has a gap
    // there (white 14..17, lilac from 20).
    expect(_argb(px, 32, 19, 16), DdBrandMark.stroke.toARGB32());
    expect(_argb(px, 32, 23, 16), DdBrandMark.accent.toARGB32());
  });

  test('256 px: four strokes inside the D', () async {
    final px = await _pixels(256);
    expect(_argb(px, 256, 86, 128), DdBrandMark.stroke.toARGB32());
    expect(_argb(px, 256, 106, 128), DdBrandMark.tile.toARGB32());
    expect(_argb(px, 256, 123, 128), DdBrandMark.stroke.toARGB32());
    expect(_argb(px, 256, 155, 128), DdBrandMark.stroke.toARGB32());
    expect(_argb(px, 256, 186, 128), DdBrandMark.accent.toARGB32());
    // Outside the half disc the last stroke is cut off.
    expect(_argb(px, 256, 186, 60), DdBrandMark.tile.toARGB32());
  });

  testWidgets('semantics: hidden by default, labelled when asked', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: Row(children: [DdBrandMark(), DdBrandMark(size: 16, semanticLabel: 'DreamPOS')]),
    ));
    expect(find.bySemanticsLabel('DreamPOS'), findsOneWidget);
    expect(tester.getSize(find.byType(DdBrandMark).first), const Size.square(32));
    handle.dispose();
  });
}
