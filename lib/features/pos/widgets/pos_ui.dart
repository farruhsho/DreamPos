// Small Dream UI building blocks shared by the till screens and dialogs:
// key hints (dd-kbd), Lucide icon buttons, icon discs and the `ps-dlg`
// dialog frame (header / body / footer) used by the POS artboards.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/design/design.dart';

/// True on desktop platforms, where a hardware keyboard (and key hints) is
/// likely.
bool get posIsDesktop => switch (defaultTargetPlatform) {
  TargetPlatform.windows || TargetPlatform.linux || TargetPlatform.macOS => true,
  _ => false,
};

/// A page or sheet pushed above the till that is still the till (the phone
/// receipt page, the «all categories» sheet): a barcode scan adds to the
/// receipt while it is on top (PICKER_SPEC §7.5 п. 1). Wrap its content.
class PosTillPart extends StatefulWidget {
  const PosTillPart({super.key, required this.child});
  final Widget child;

  static final _routes = <ModalRoute<dynamic>>{};

  /// The routes of the till parts open now.
  static Iterable<ModalRoute<dynamic>> get routes => _routes;

  @override
  State<PosTillPart> createState() => _PosTillPartState();
}

class _PosTillPartState extends State<PosTillPart> {
  ModalRoute<dynamic>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route == _route) return;
    if (_route != null) PosTillPart._routes.remove(_route);
    _route = route;
    if (route != null) PosTillPart._routes.add(route);
  }

  @override
  void dispose() {
    if (_route != null) PosTillPart._routes.remove(_route);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Key hint chip (`dd-kbd`). [inverse] draws it on a filled button
/// (transparent, border in the current text colour).
class PosKbd extends StatelessWidget {
  const PosKbd(this.label, {super.key, this.inverse = false, this.color});
  final String label;
  final bool inverse;

  /// Text / border colour for [inverse] (defaults to the ambient icon colour).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final fg = inverse ? (color ?? IconTheme.of(context).color ?? c.onPrimary) : c.textSecondary;
    return ExcludeSemantics(
      child: Container(
        constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s6),
        decoration: BoxDecoration(
          color: inverse ? Colors.transparent : c.surface2,
          borderRadius: DdRadius.borderXs,
          border: Border(
            left: BorderSide(color: inverse ? fg : c.borderDefault),
            top: BorderSide(color: inverse ? fg : c.borderDefault),
            right: BorderSide(color: inverse ? fg : c.borderDefault),
            bottom: BorderSide(color: inverse ? fg : c.borderDefault, width: 2),
          ),
        ),
        // Center with factors 1: the key stays label-wide even under loose
        // full-width constraints (a suffix slot).
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            label,
            maxLines: 1,
            style: dd.type.caption.copyWith(color: fg, fontWeight: FontWeight.w600, height: 1.2),
          ),
        ),
      ),
    );
  }
}

/// A row of key hints with words: «[F2] поиск  [F4] клиент …».
class PosKeyHint extends StatelessWidget {
  const PosKeyHint({super.key, required this.keys, required this.label});
  final List<String> keys;
  final String label;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final k in keys) ...[PosKbd(k), const SizedBox(width: DdSpace.s4)],
        const SizedBox(width: DdSpace.s2),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: dd.type.bodySm.copyWith(color: dd.colors.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// Square icon-only button with a Lucide icon (`dd-icon-btn`, `--pos` 56 by
/// default). Built on [IconButton] so tooltips and semantics keep working.
class PosIconButton extends StatelessWidget {
  const PosIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.outline = false,
    this.size = DdSizesTokens.touchPos,
    this.iconSize,
    this.color,
    this.badge,
    this.round = false,
  });

  final DdIconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool outline;
  final double size;
  final double? iconSize;

  /// Icon colour when enabled (e.g. `dangerText` for delete).
  final Color? color;

  /// Count badge in the top-right corner (hidden when null or 0).
  final int? badge;

  /// Fully round button (customer chip «×»).
  final bool round;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final radius = round
        ? DdRadius.full
        : size >= DdSizesTokens.controlPos
        ? DdRadius.lg
        : DdRadius.md;
    final iconPx = iconSize ?? (size >= DdSizesTokens.controlPos ? DdSizesTokens.iconLg : DdSizesTokens.iconMd);
    Widget button = IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: iconPx,
      icon: DdIcon(icon, size: iconPx),
      style: ButtonStyle(
        fixedSize: WidgetStatePropertyAll(Size.square(size)),
        minimumSize: WidgetStatePropertyAll(Size.square(size)),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(radius)))),
        side: WidgetStateProperty.resolveWith((states) {
          if (!outline) return BorderSide.none;
          final hot = !states.contains(WidgetState.disabled) &&
              (states.contains(WidgetState.hovered) || states.contains(WidgetState.pressed));
          return BorderSide(color: hot ? c.borderStrong : c.borderDefault);
        }),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return outline ? c.surface2 : Colors.transparent;
          if (states.contains(WidgetState.pressed)) return outline ? c.surface3 : c.borderSubtle;
          if (states.contains(WidgetState.hovered)) return outline ? c.surface2 : c.surface3;
          return outline ? c.surface : Colors.transparent;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return c.textDisabled;
          if (color != null) return color;
          if (states.contains(WidgetState.hovered) || states.contains(WidgetState.pressed)) return c.textPrimary;
          return c.textSecondary;
        }),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    );
    final n = badge ?? 0;
    if (n > 0) {
      button = Stack(
        clipBehavior: Clip.none,
        children: [
          button,
          PositionedDirectional(
            top: -DdSpace.s2,
            end: -DdSpace.s2,
            child: IgnorePointer(child: PosCountBadge(n)),
          ),
        ],
      );
    }
    return button;
  }
}

/// Solid primary count badge with a `surface` ring (`dd-badge--count`).
class PosCountBadge extends StatelessWidget {
  const PosCountBadge(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Container(
      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: dd.colors.primary,
        borderRadius: DdRadius.borderFull,
        border: Border.all(color: dd.colors.surface, width: 2),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: dd.type.caption.copyWith(color: dd.colors.onPrimary, fontWeight: FontWeight.w600, height: 1.2),
      ),
    );
  }
}

/// 40 px round icon disc in a tone (`dd-dialog__icon`).
class PosIconDisc extends StatelessWidget {
  const PosIconDisc(this.icon, {super.key, this.tone = DdTone.primary, this.size = DdSizesTokens.avatarLg});
  final DdIconData icon;
  final DdTone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tc = tone.colors(context.dd.colors);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: tc.subtle, shape: BoxShape.circle),
      child: DdIcon(icon, size: DdSizesTokens.iconMd, color: tc.text),
    );
  }
}

/// Avatar with initials (`dd-avatar`, primary subtle).
class PosAvatar extends StatelessWidget {
  const PosAvatar({super.key, required this.name, this.size = DdSizesTokens.avatarLg, this.icon});
  final String name;
  final double size;
  final DdIconData? icon;

  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    final a = parts.first.characters.first.toUpperCase();
    if (parts.length == 1) return a;
    return a + parts[1].characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: dd.colors.primarySubtle, shape: BoxShape.circle),
      child: icon != null
          ? DdIcon(icon!, size: DdSizesTokens.iconMd, color: dd.colors.primaryText)
          : Text(
              initials(name),
              style: dd.type.bodyStrong.copyWith(color: dd.colors.primaryText),
            ),
    );
  }
}

/// `ps-dlg` header: optional icon disc, title, subtitle and a close button.
class PosDialogHeader extends StatelessWidget {
  const PosDialogHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.tone = DdTone.primary,
    this.closeTooltip,
    this.onClose,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final DdIconData? icon;
  final DdTone tone;

  /// Shows the close button when not null (tooltip text is kept as is).
  final String? closeTooltip;
  final VoidCallback? onClose;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Container(
      padding: EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s16, closeTooltip == null ? DdSpace.s24 : DdSpace.s16, DdSpace.s16),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: dd.colors.borderSubtle))),
      child: Row(
        children: [
          if (icon != null) ...[PosIconDisc(icon!, tone: tone), const SizedBox(width: DdSpace.s16)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: dd.type.heading2.copyWith(color: dd.colors.textPrimary)),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: DdSpace.s2),
                    child: Text(subtitle!, style: dd.type.body.copyWith(color: dd.colors.textTertiary)),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: DdSpace.s12), trailing!],
          if (closeTooltip != null) ...[
            const SizedBox(width: DdSpace.s8),
            PosIconButton(icon: DdIcons.x, tooltip: closeTooltip!, onPressed: onClose),
          ],
        ],
      ),
    );
  }
}

/// `ps-dlg` footer: hints at the start, buttons at the end, top rule.
class PosDialogFooter extends StatelessWidget {
  const PosDialogFooter({super.key, this.hints = const [], required this.actions, this.leading});
  final List<Widget> hints;
  final List<Widget> actions;

  /// Replaces [hints] (e.g. an error text).
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final start = leading ??
        (hints.isEmpty
            ? const SizedBox.shrink()
            : Wrap(spacing: DdSpace.s16, runSpacing: DdSpace.s4, children: hints));
    // wraps instead of overflowing on narrow (phone) dialogs
    return Container(
      padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s16, DdSpace.s24, DdSpace.s16),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: dd.colors.borderSubtle))),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: DdSpace.s12,
        runSpacing: DdSpace.s12,
        children: [
          start,
          Wrap(
            alignment: WrapAlignment.end,
            spacing: DdSpace.s8,
            runSpacing: DdSpace.s8,
            children: actions,
          ),
        ],
      ),
    );
  }
}

/// Dialog width clamped to the screen (minus the s16 inset on each side).
double posDialogWidth(BuildContext context, double width) {
  final w = MediaQuery.sizeOf(context).width - 2 * DdSpace.s16 - 2 * DdSpace.s24;
  return w < width ? (w < 240 ? 240 : w) : width;
}

/// The `ps-dlg` frame as an [AlertDialog] (tests and callers rely on the
/// type): header, scrolling body, footer.
class PosAlertDialog extends StatelessWidget {
  const PosAlertDialog({
    super.key,
    required this.header,
    required this.body,
    required this.footer,
    this.width = DdSizesTokens.dialogMd,
  });

  final Widget header;
  final Widget body;
  final Widget footer;
  final double width;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return AlertDialog(
      backgroundColor: dd.colors.surfaceOverlay,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderXl),
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(DdSpace.s16),
      titlePadding: EdgeInsets.zero,
      contentPadding: EdgeInsets.zero,
      content: SizedBox(
        width: posDialogWidth(context, width),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s20, DdSpace.s24, DdSpace.s20),
                child: body,
              ),
            ),
            footer,
          ],
        ),
      ),
    );
  }
}

/// 64 px till input group decoration (`dd-input-group--pos`: the scanner
/// field, the cash field): radius lg, strong border, focus ring. Labelled
/// till fields use [DdTextField] (label above the field) instead.
InputDecoration posInputDecoration(
  BuildContext context, {
  String? hint,
  String? helper,
  String? error,
  Widget? prefix,
  Widget? suffix,
  String? suffixText,
}) {
  final c = context.dd.colors;
  OutlineInputBorder b(Color color, [double w = 1]) => OutlineInputBorder(
    borderRadius: DdRadius.borderLg,
    borderSide: BorderSide(color: color, width: w),
  );
  return InputDecoration(
    hintText: hint,
    helperText: helper,
    helperMaxLines: 2,
    errorText: error,
    errorMaxLines: 2,
    filled: true,
    fillColor: c.surface,
    prefixIcon: prefix,
    suffixIcon: suffix,
    suffixText: suffixText,
    contentPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s20),
    border: b(c.borderStrong),
    enabledBorder: b(c.borderStrong),
    focusedBorder: b(c.focusRing, 2),
    errorBorder: b(c.dangerText),
    focusedErrorBorder: b(c.dangerText, 2),
    disabledBorder: b(c.borderSubtle),
  );
}

/// Section label above a field (`dd-field__label`).
class PosFieldLabel extends StatelessWidget {
  const PosFieldLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s6),
      child: Text(text, style: dd.type.label.copyWith(color: dd.colors.textSecondary)),
    );
  }
}
