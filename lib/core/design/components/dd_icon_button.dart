import 'package:flutter/material.dart';

import '../tokens/dd_tokens.g.dart';
import 'dd_focus_ring.dart';
import '../theme/dd_theme.dart';

/// [DdIconButton] sizes (UI §7.3): box and glyph.
enum DdIconButtonSize {
  sm(DdSizesTokens.controlSm, DdSizesTokens.iconSm),
  md(DdSizesTokens.controlMd, DdSizesTokens.iconMd),
  lg(DdSizesTokens.controlLg, DdSizesTokens.iconMd),
  pos(DdSizesTokens.controlPos, DdSizesTokens.iconLg);

  const DdIconButtonSize(this.box, this.icon);

  final double box;
  final double icon;

  /// Size matching a density control height (36 / 44 / 56).
  static DdIconButtonSize forHeight(double h) {
    if (h >= DdSizesTokens.controlPos) return pos;
    if (h >= DdSizesTokens.controlLg) return lg;
    return md;
  }
}

/// Square icon-only button built on [IconButton]. [tooltip] is required and
/// should include the hotkey («… · F8»).
class DdIconButton extends StatelessWidget {
  const DdIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size,
    this.outline = false,
    this.dot = false,
    this.selected = false,
    this.focusNode,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// `null` follows the density default.
  final DdIconButtonSize? size;

  /// `--outline`: `border-default` on `surface`.
  final bool outline;

  /// Unread dot (`danger` with a `surface` ring). Not for counts.
  final bool dot;
  final bool selected;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdIconButtonSize s =
        size ?? DdIconButtonSize.forHeight(context.dd.sizes.controlDefault);
    // `.dd-icon-btn`: radius-md; `--sm` radius-sm; `--pos` radius-lg.
    final double radius = switch (s) {
      DdIconButtonSize.sm => DdRadius.sm,
      DdIconButtonSize.pos => DdRadius.lg,
      _ => DdRadius.md,
    };
    final Widget button = IconButton(
      icon: Icon(icon),
      tooltip: tooltip,
      onPressed: onPressed,
      focusNode: focusNode,
      isSelected: selected,
      iconSize: s.icon,
      style: ButtonStyle(
        fixedSize: WidgetStatePropertyAll<Size>(Size.square(s.box)),
        minimumSize: WidgetStatePropertyAll<Size>(Size.square(s.box)),
        padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
          EdgeInsets.zero,
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: WidgetStatePropertyAll<OutlinedBorder>(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
        ),
        side: WidgetStateProperty.resolveWith<BorderSide>((states) {
          if (!outline) return BorderSide.none;
          final bool hot =
              !states.contains(WidgetState.disabled) &&
              (states.contains(WidgetState.hovered) ||
                  states.contains(WidgetState.pressed));
          return BorderSide(color: hot ? c.borderStrong : c.borderDefault);
        }),
        backgroundColor: WidgetStateProperty.resolveWith<Color>((states) {
          if (states.contains(WidgetState.disabled)) {
            return outline ? c.surface2 : Colors.transparent;
          }
          if (states.contains(WidgetState.selected)) return c.primarySubtle;
          if (states.contains(WidgetState.pressed)) {
            return outline ? c.surface3 : c.borderSubtle;
          }
          if (states.contains(WidgetState.hovered)) {
            return outline ? c.surface2 : c.surface3;
          }
          return outline ? c.surface : Colors.transparent;
        }),
        foregroundColor: WidgetStateProperty.resolveWith<Color>((states) {
          if (states.contains(WidgetState.disabled)) return c.textDisabled;
          if (states.contains(WidgetState.selected)) return c.primaryText;
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.pressed)) {
            return c.textPrimary;
          }
          return c.textSecondary;
        }),
        overlayColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
      ),
    );
    return DdFocusRing(
      radius: BorderRadius.circular(radius),
      enabled: onPressed != null,
      child: dot
          ? Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                button,
                PositionedDirectional(
                  top: s.box * 0.18,
                  end: s.box * 0.18,
                  child: IgnorePointer(
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: c.danger,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.surface, width: 1.5),
                      ),
                    ),
                  ),
                ),
              ],
            )
          : button,
    );
  }
}
