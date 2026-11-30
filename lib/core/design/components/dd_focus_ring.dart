// Keyboard focus ring of the Dream UI (UI §7.1, §7.13): a 2 px outline with a
// 2 px offset that follows the control's radius. Material draws focus as an
// overlay fill; Dream UI themes switch that off and draw this ring instead.
import 'package:flutter/material.dart';

import '../theme/dd_theme.dart';
import '../tokens/dd_tokens.g.dart';

/// Draws the focus ring around [child] while [child] (or anything inside it)
/// has focus and the keyboard is in use
/// (`FocusHighlightMode.traditional`).
///
/// Components that track focus themselves (for example through
/// `FocusableActionDetector.onShowFocusHighlight`) pass [focused]; otherwise
/// the ring listens to the focus of its subtree.
class DdFocusRing extends StatefulWidget {
  const DdFocusRing({
    super.key,
    required this.child,
    this.radius = DdRadius.borderMd,
    this.focused,
    this.onInverse = false,
    this.enabled = true,
  });

  final Widget child;

  /// Radius of the control; the ring follows it, grown by the offset.
  final BorderRadius radius;

  /// Forces the ring on or off. When null the ring follows the subtree's
  /// focus combined with the keyboard highlight mode.
  final bool? focused;

  /// On `surface-inverse` the ring uses `text-on-inverse`.
  final bool onInverse;

  /// When false no ring is drawn.
  final bool enabled;

  /// Ring stroke width.
  static const double width = 2;

  /// Gap between the control and the ring.
  static const double offset = 2;

  @override
  State<DdFocusRing> createState() => _DdFocusRingState();
}

class _DdFocusRingState extends State<DdFocusRing> {
  bool _hasFocus = false;
  bool _keyboard =
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onMode);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onMode);
    super.dispose();
  }

  void _onMode(FocusHighlightMode mode) {
    final keyboard = mode == FocusHighlightMode.traditional;
    if (keyboard != _keyboard && mounted) setState(() => _keyboard = keyboard);
  }

  void _onFocus(bool value) {
    if (value != _hasFocus) setState(() => _hasFocus = value);
  }

  @override
  Widget build(BuildContext context) {
    final show = widget.enabled && (widget.focused ?? (_hasFocus && _keyboard));
    final colors = context.dd.colors;
    const grow = DdFocusRing.width + DdFocusRing.offset;
    final ring = Positioned(
      left: -grow,
      top: -grow,
      right: -grow,
      bottom: -grow,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius:
                widget.radius + const BorderRadius.all(Radius.circular(grow)),
            border: Border.all(
              color: widget.onInverse ? colors.textOnInverse : colors.focusRing,
              width: DdFocusRing.width,
            ),
          ),
        ),
      ),
    );
    final stack = Stack(
      clipBehavior: Clip.none,
      children: [widget.child, if (show) ring],
    );
    if (widget.focused != null) return stack;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: _onFocus,
      child: stack,
    );
  }
}
