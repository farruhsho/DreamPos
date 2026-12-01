// DreamPOS brand mark (logo variant C «Штрих-D», docs/brand/README.md).
// Painted from the same geometry as docs/brand/icon.svg (256 grid) and
// docs/brand/icon_16.svg (16 grid, used up to 24 device px, as in the ICO); stroke and D
// edges are snapped to device pixels so the small mark stays crisp. The
// brand colours are fixed: the mark looks the same in light and dark themes.
import 'package:flutter/widgets.dart';

/// The DreamPOS product mark: a rounded indigo tile with the stroked «D».
/// Use only where the product (not the store) is named.
class DdBrandMark extends StatelessWidget {
  const DdBrandMark({super.key, this.size = 32, this.semanticLabel});

  /// Side of the square tile, logical px.
  final double size;

  /// Read by screen readers; null hides the mark from semantics (when a
  /// «DreamPOS» text is next to it).
  final String? semanticLabel;

  /// Tile (= `primary`, light).
  static const Color tile = Color(0xFF4F46E5);

  /// The three strokes.
  static const Color stroke = Color(0xFFFFFFFF);

  /// The last stroke (= `primaryText`, dark).
  static const Color accent = Color(0xFFA5B1FE);

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final mark = SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: DdBrandMarkPainter(devicePixelRatio: dpr)),
    );
    final label = semanticLabel;
    return label == null ? ExcludeSemantics(child: mark) : Semantics(label: label, image: true, child: mark);
  }
}

/// One drawing of the mark on a [grid] x [grid] board.
class _Art {
  const _Art(this.grid, this.radius, this.left, this.top, this.bottom, this.cx, this.bars);
  final double grid;
  final double radius;

  /// D: straight from [left] to [cx] at [top]/[bottom], then a half disc
  /// centred on [cx].
  final double left;
  final double top;
  final double bottom;
  final double cx;

  /// (x0, x1, accent?).
  final List<(double, double, bool)> bars;
}

const _art256 = _Art(256, 56, 72, 56, 200, 124, [
  (72, 100, false),
  (112, 134, false),
  (146, 164, false),
  (176, 196, true),
]);

const _art16 = _Art(16, 3.5, 3, 3, 13, 8, [
  (3, 6, false),
  (7, 9, false),
  (10, 13, true),
]);

/// Paints [DdBrandMark] into the shortest side of the canvas.
class DdBrandMarkPainter extends CustomPainter {
  const DdBrandMarkPainter({this.devicePixelRatio = 1.0});

  final double devicePixelRatio;

  /// Up to this side in device px (logical side x DPR) the 16 px art is
  /// used, the same rule as the 16/20/24 frames of app_icon.ico.
  static const double smallUpTo = 24;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    if (s <= 0) return;
    final dpr = devicePixelRatio > 0 ? devicePixelRatio : 1.0;
    final art = s * dpr <= smallUpTo + 0.01 ? _art16 : _art256;
    final k = s / art.grid;
    double snap(double v) => (v * k * dpr).roundToDouble() / dpr;

    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & Size.square(s), Radius.circular(art.radius * k)),
      Paint()..color = DdBrandMark.tile,
    );

    final top = snap(art.top);
    final bottom = snap(art.bottom);
    final left = snap(art.left);
    final cx = snap(art.cx);
    final d = Path()
      ..moveTo(left, top)
      ..lineTo(cx, top)
      ..arcToPoint(Offset(cx, bottom), radius: Radius.circular((bottom - top) / 2))
      ..lineTo(left, bottom)
      ..close();

    canvas
      ..save()
      ..clipPath(d);
    final white = Paint()..color = DdBrandMark.stroke;
    final lilac = Paint()..color = DdBrandMark.accent;
    for (final (x0, x1, accent) in art.bars) {
      canvas.drawRect(Rect.fromLTRB(snap(x0), top, snap(x1), bottom), accent ? lilac : white);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(DdBrandMarkPainter oldDelegate) => oldDelegate.devicePixelRatio != devicePixelRatio;
}
