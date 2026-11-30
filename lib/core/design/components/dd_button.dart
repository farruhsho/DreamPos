import 'package:flutter/material.dart';

import '../icons/dd_icon.dart';
import '../tokens/dd_tokens.g.dart';
import 'dd_focus_ring.dart';
import '../theme/dd_theme.dart';

/// Visual role of a [DdButton] (UI §7.3). At most one [primary] per screen.
enum DdButtonVariant {
  /// Main action: `primary` / `on-primary`. Built on [FilledButton].
  primary,

  /// `surface` + `border-default` + `shadow-xs`. Built on [OutlinedButton].
  secondary,

  /// Transparent, hover `surface-3`; used for «Cancel». Built on [TextButton].
  ghost,

  /// Irreversible actions only: `danger` / `on-danger`. Built on [FilledButton].
  danger,

  /// Void / reversal: `danger-text` on `surface`, `danger-border` on hover.
  /// Built on [OutlinedButton].
  dangerSecondary,

  /// Inline text action in `primary-text`, no box or padding (`dd-btn--link`).
  /// Built on [TextButton].
  link,
}

/// Explicit button sizes (UI §7.3, `dd-btn--sm/--lg/--pos/--pos-xl`).
/// `null` on [DdButton.size] means "density default" (36 desktop, 44 touch,
/// 56 pos).
enum DdButtonSize {
  /// 32 (`control-sm`): filter bars, table toolbars, 13/18 text.
  sm(DdSizesTokens.controlSm),

  /// 36 (`control-md`): desktop default.
  md(DdSizesTokens.controlMd),

  /// 44 (`control-lg`): touch back-office default.
  lg(DdSizesTokens.controlLg),

  /// 56 (`control-pos`): till default; no till button is lower.
  pos(DdSizesTokens.controlPos),

  /// 72 (`control-pos-xl`): payment and NumPad.
  posXl(DdSizesTokens.controlPosXl);

  const DdButtonSize(this.height);

  final double height;
}

/// Metrics of a button of a given height (bundle.css `.dd-btn--*`): radius,
/// horizontal padding, icon size and icon-to-label gap.
@immutable
class DdButtonMetrics {
  const DdButtonMetrics._(
    this.height,
    this.radius,
    this.padding,
    this.icon,
    this.gap,
  );

  factory DdButtonMetrics.of(double height) {
    if (height >= DdSizesTokens.controlPosXl) {
      return DdButtonMetrics._(height, DdRadius.xl, DdSpace.s24, 24, DdSpace.s12);
    }
    if (height >= DdSizesTokens.controlPos) {
      return DdButtonMetrics._(height, DdRadius.lg, DdSpace.s20, 24, DdSpace.s8);
    }
    if (height >= DdSizesTokens.controlLg) {
      return DdButtonMetrics._(height, DdRadius.md, DdSpace.s16, 20, DdSpace.s6);
    }
    if (height >= DdSizesTokens.controlMd) {
      return DdButtonMetrics._(height, DdRadius.md, DdSpace.s12, 16, DdSpace.s6);
    }
    return DdButtonMetrics._(height, DdRadius.sm, DdSpace.s8, 16, DdSpace.s4);
  }

  final double height;
  final double radius;
  final double padding;
  final double icon;

  /// Gap between icon, label and hint.
  final double gap;

  TextStyle textStyle(DdType t) {
    if (height >= DdSizesTokens.controlPosXl) return t.posButton;
    if (height >= DdSizesTokens.controlPos) return t.posBodyStrong;
    if (height >= DdSizesTokens.controlLg) {
      return t.posBody.copyWith(fontWeight: FontWeight.w500);
    }
    if (height >= DdSizesTokens.controlMd) return t.bodyStrong;
    return t.label;
  }
}

/// Dream UI button (UI §7.3).
///
/// Built on the Material [FilledButton] / [OutlinedButton] / [TextButton] so
/// existing finders keep working. Every visible string is a parameter.
class DdButton extends StatelessWidget {
  const DdButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = DdButtonVariant.primary,
    this.size,
    this.icon,
    this.ddIcon,
    this.trailingIcon,
    this.loading = false,
    this.block = false,
    this.hotkey,
    this.tooltip,
    this.focusNode,
    this.autofocus = false,
  });

  /// Verb with only the first letter capitalised.
  final String label;

  /// `null` disables the button.
  final VoidCallback? onPressed;
  final DdButtonVariant variant;

  /// `null` follows the density default.
  final DdButtonSize? size;
  final IconData? icon;

  /// Leading Lucide icon (`DdIcons`); takes the place of [icon].
  final DdIconData? ddIcon;
  final IconData? trailingIcon;

  /// Shows a spinner left of the unchanged label and ignores presses.
  final bool loading;

  /// Full width.
  final bool block;

  /// Hotkey hint shown after the label (e.g. «F12») and announced as a hint.
  final String? hotkey;

  /// Tooltip; should include the hotkey when there is one.
  final String? tooltip;
  final FocusNode? focusNode;
  final bool autofocus;

  bool get _filled =>
      variant == DdButtonVariant.primary || variant == DdButtonVariant.danger;

  bool get _link => variant == DdButtonVariant.link;

  bool get _outlined =>
      variant == DdButtonVariant.secondary ||
      variant == DdButtonVariant.dangerSecondary;

  @override
  Widget build(BuildContext context) {
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    final DdType t = dd.type;
    final double height = size?.height ?? dd.sizes.controlDefault;
    final DdButtonMetrics m = DdButtonMetrics.of(height);
    final bool enabled = onPressed != null;
    final ButtonStyle style = _style(c, t, m);
    final Color fg = enabled ? _foreground(c) : c.textDisabled;

    final List<Widget> children = <Widget>[
      if (loading)
        SizedBox.square(
          dimension: m.icon - 2,
          child: CircularProgressIndicator(strokeWidth: 2, color: fg),
        )
      else if (ddIcon != null)
        DdIcon(ddIcon!, size: m.icon)
      else if (icon != null)
        Icon(icon, size: m.icon),
      if (loading || icon != null || ddIcon != null) SizedBox(width: m.gap),
      Flexible(child: Text(label, textAlign: TextAlign.center, softWrap: true)),
      if (hotkey != null) ...<Widget>[
        SizedBox(width: m.gap + DdSpace.s4),
        Text(
          hotkey!,
          style: t.caption.copyWith(
            color: enabled ? (_filled ? fg : c.textTertiary) : c.textDisabled,
          ),
        ),
      ],
      if (trailingIcon != null) ...<Widget>[
        SizedBox(width: m.gap),
        Icon(trailingIcon, size: m.icon),
      ],
    ];
    final Widget content = Row(
      mainAxisSize: block ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: children,
    );
    final VoidCallback? press = onPressed == null
        ? null
        : (loading ? () {} : onPressed);

    Widget button = switch (variant) {
      DdButtonVariant.primary || DdButtonVariant.danger => FilledButton(
        onPressed: press,
        style: style,
        focusNode: focusNode,
        autofocus: autofocus,
        child: content,
      ),
      DdButtonVariant.secondary ||
      DdButtonVariant.dangerSecondary => OutlinedButton(
        onPressed: press,
        style: style,
        focusNode: focusNode,
        autofocus: autofocus,
        child: content,
      ),
      DdButtonVariant.ghost || DdButtonVariant.link => TextButton(
        onPressed: press,
        style: style,
        focusNode: focusNode,
        autofocus: autofocus,
        child: content,
      ),
    };
    final BorderRadius radius = BorderRadius.circular(
      _link ? DdRadius.xs : m.radius,
    );
    if (_outlined && enabled) {
      // `shadow-xs` under secondary buttons (none when disabled).
      button = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: dd.shadows.xs,
        ),
        child: button,
      );
    }
    if (block) button = SizedBox(width: double.infinity, child: button);
    button = DdFocusRing(radius: radius, enabled: enabled, child: button);
    if (hotkey != null || loading) {
      button = Semantics(hint: hotkey, child: button);
    }
    if (tooltip != null) button = Tooltip(message: tooltip, child: button);
    return button;
  }

  Color _foreground(DdColors c) => switch (variant) {
    DdButtonVariant.primary => c.onPrimary,
    DdButtonVariant.danger => c.onDanger,
    DdButtonVariant.secondary || DdButtonVariant.ghost => c.textPrimary,
    DdButtonVariant.dangerSecondary => c.dangerText,
    DdButtonVariant.link => c.primaryText,
  };

  ButtonStyle _style(DdColors c, DdType t, DdButtonMetrics m) {
    final Color fg = _foreground(c);
    // bundle.css `.dd-btn--*` rest / :hover / :active.
    final (Color base, Color hover, Color pressed) = switch (variant) {
      DdButtonVariant.primary => (c.primary, c.primaryHover, c.primaryPressed),
      DdButtonVariant.danger => (c.danger, c.dangerHover, c.dangerHover),
      DdButtonVariant.secondary => (c.surface, c.surface2, c.surface3),
      DdButtonVariant.ghost => (
        Colors.transparent,
        c.surface3,
        c.borderSubtle,
      ),
      DdButtonVariant.dangerSecondary => (
        c.surface,
        c.dangerSubtle,
        c.dangerSubtle,
      ),
      DdButtonVariant.link => (
        Colors.transparent,
        Colors.transparent,
        Colors.transparent,
      ),
    };
    final (Color border, Color borderHover) = switch (variant) {
      DdButtonVariant.secondary => (c.borderDefault, c.borderStrong),
      DdButtonVariant.dangerSecondary => (c.borderDefault, c.dangerBorder),
      _ => (Colors.transparent, Colors.transparent),
    };
    final TextStyle text = m.textStyle(t);
    return ButtonStyle(
      minimumSize: WidgetStatePropertyAll<Size>(
        _link ? Size.zero : Size(m.height, m.height),
      ),
      padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(
        _link ? EdgeInsets.zero : EdgeInsets.symmetric(horizontal: m.padding),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      elevation: const WidgetStatePropertyAll<double>(0),
      textStyle: _link
          ? WidgetStateProperty.resolveWith<TextStyle>(
              (states) =>
                  states.contains(WidgetState.hovered) &&
                      !states.contains(WidgetState.disabled)
                  ? text.copyWith(decoration: TextDecoration.underline)
                  : text,
            )
          : WidgetStatePropertyAll<TextStyle>(text),
      iconSize: WidgetStatePropertyAll<double>(m.icon),
      shape: WidgetStatePropertyAll<OutlinedBorder>(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_link ? DdRadius.xs : m.radius),
        ),
      ),
      side: WidgetStateProperty.resolveWith<BorderSide>((states) {
        if (border == Colors.transparent) return BorderSide.none;
        if (states.contains(WidgetState.disabled)) {
          return BorderSide(color: c.borderSubtle);
        }
        if (states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.pressed)) {
          return BorderSide(color: borderHover);
        }
        return BorderSide(color: border);
      }),
      backgroundColor: WidgetStateProperty.resolveWith<Color>((states) {
        if (states.contains(WidgetState.disabled)) {
          // `.dd-btn:disabled`: surface-2 for every variant but link.
          return _link ? Colors.transparent : c.surface2;
        }
        if (states.contains(WidgetState.pressed)) return pressed;
        if (states.contains(WidgetState.hovered)) return hover;
        return base;
      }),
      foregroundColor: WidgetStateProperty.resolveWith<Color>(
        (states) => states.contains(WidgetState.disabled) ? c.textDisabled : fg,
      ),
      iconColor: WidgetStateProperty.resolveWith<Color>(
        (states) => states.contains(WidgetState.disabled) ? c.textDisabled : fg,
      ),
      overlayColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
      splashFactory: NoSplash.splashFactory,
    );
  }
}
