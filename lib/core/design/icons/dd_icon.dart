// Lucide icons drawn as stroked paths, without an icon font or package
// (UI §6). Geometry comes from tool/gen_icons.py (dd_icons.g.dart).
//
//   IconButton(icon: const DdIcon(DdIcons.search), tooltip: ..., onPressed: ...)
//   DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconSm)
//
// DdIcon reads size, colour and opacity from the ambient IconTheme like a
// Material Icon, so it works inside IconButton, ListTile, NavigationRail,
// buttons, chips and app bars (they all set IconTheme).
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../tokens/dd_tokens.g.dart';

/// One Lucide icon: its name and its outline as compact path commands in a
/// 24x24 viewBox (see the encoding in dd_icons.g.dart). The [ui.Path] is
/// built once per icon and cached.
@immutable
class DdIconData {
  const DdIconData(this.name, this.commands);

  /// Lucide name, e.g. `chevron-right`.
  final String name;

  /// Opcode-prefixed coordinates: 0 moveTo x y, 1 lineTo x y,
  /// 2 cubicTo x1 y1 x2 y2 x y, 3 quadTo x1 y1 x y, 4 close.
  final List<double> commands;

  /// Side of the viewBox the commands live in.
  static const double viewBox = 24;

  static final Expando<ui.Path> _cache = Expando<ui.Path>('DdIconData.path');

  /// The outline in viewBox coordinates (cached; do not mutate).
  ui.Path get path => _cache[this] ??= _build(commands);

  static ui.Path _build(List<double> c) {
    final p = ui.Path();
    var i = 0;
    while (i < c.length) {
      switch (c[i].toInt()) {
        case 0:
          p.moveTo(c[i + 1], c[i + 2]);
          i += 3;
        case 1:
          p.lineTo(c[i + 1], c[i + 2]);
          i += 3;
        case 2:
          p.cubicTo(c[i + 1], c[i + 2], c[i + 3], c[i + 4], c[i + 5], c[i + 6]);
          i += 7;
        case 3:
          p.quadraticBezierTo(c[i + 1], c[i + 2], c[i + 3], c[i + 4]);
          i += 5;
        case 4:
          p.close();
          i += 1;
        default:
          throw StateError('DdIconData: bad opcode ${c[i]} at $i');
      }
    }
    return p;
  }

  @override
  String toString() => 'DdIconData($name)';
}

/// Draws a [DdIconData] as a Lucide outline: round caps and joins, stroke
/// [DdSizesTokens.iconStroke] (1.75) in the 24 viewBox scaled with the size,
/// exactly as `.dd-icon` in the artboards.
///
/// Size defaults to the ambient [IconTheme] size (theme: 20 desktop/touch,
/// 24 pos), colour to the [IconTheme] colour, then the [DefaultTextStyle]
/// colour. Without [semanticLabel] the icon is excluded from semantics
/// (decorative; an IconButton's `tooltip:` gives the label).
class DdIcon extends StatelessWidget {
  const DdIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.semanticLabel,
    this.strokeWidth,
  });

  final DdIconData icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  /// Stroke in viewBox units; default [DdSizesTokens.iconStroke]. The
  /// checkbox / done-step tick uses 2.5 (UI §6.1).
  final double? strokeWidth;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final s = size ?? theme.size ?? DdSizesTokens.iconMd;
    var c = color ?? theme.color ?? DefaultTextStyle.of(context).style.color ?? const Color(0xFF000000);
    final opacity = theme.opacity;
    if (opacity != null && opacity < 1) {
      c = c.withValues(alpha: c.a * opacity);
    }
    Widget result = SizedBox.square(
      dimension: s,
      child: CustomPaint(
        size: Size.square(s),
        painter: _DdIconPainter(icon, c, strokeWidth ?? DdSizesTokens.iconStroke, s),
      ),
    );
    if (semanticLabel != null) {
      result = Semantics(label: semanticLabel, child: ExcludeSemantics(child: result));
    } else {
      result = ExcludeSemantics(child: result);
    }
    return result;
  }
}

/// Shorthand for `DdIcon(icon, size: size, color: color)`.
Widget ddIcon(DdIconData icon, {double? size, Color? color, String? semanticLabel}) =>
    DdIcon(icon, size: size, color: color, semanticLabel: semanticLabel);

class _DdIconPainter extends CustomPainter {
  const _DdIconPainter(this.icon, this.color, this.stroke, this.dimension);

  final DdIconData icon;
  final Color color;
  final double stroke;

  /// Requested icon side. Like a Material [Icon], the glyph keeps this size
  /// and is centred when a parent forces a larger box (e.g. a text field's
  /// prefixIconConstraints), instead of being stretched to fill it.
  final double dimension;

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a == 0 || size.isEmpty) return;
    final side = dimension < size.shortestSide ? dimension : size.shortestSide;
    final scale = side / DdIconData.viewBox;
    canvas.save();
    canvas.translate(
      (size.width - DdIconData.viewBox * scale) / 2,
      (size.height - DdIconData.viewBox * scale) / 2,
    );
    canvas.scale(scale);
    canvas.drawPath(
      icon.path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true
        ..color = color,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DdIconPainter old) =>
      old.icon != icon || old.color != color || old.stroke != stroke || old.dimension != dimension;
}
