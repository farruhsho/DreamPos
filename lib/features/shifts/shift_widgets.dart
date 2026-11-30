import 'package:flutter/material.dart';

import '../../core/design/design.dart';

/// Lets an empty/error state scroll instead of overflowing on short screens
/// (phones in landscape, tall filter bars).
class FillScroll extends StatelessWidget {
  const FillScroll({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: c.maxHeight.isFinite ? c.maxHeight : 0),
        child: child,
      ),
    ),
  );
}

/// Visual role of a [ShiftButton] (mirrors [DdButtonVariant]).
enum ShiftButtonVariant { primary, secondary, ghost, dangerSecondary }

/// Dream UI button that takes a Lucide [DdIconData]. Built on the plain
/// [FilledButton] / [OutlinedButton] / [TextButton] constructors, so
/// `find.widgetWithText(OutlinedButton, …)` style finders match.
class ShiftButton extends StatelessWidget {
  const ShiftButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = ShiftButtonVariant.secondary,
    this.size,
    this.loading = false,
    this.block = false,
    this.autofocus = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final DdIconData? icon;
  final ShiftButtonVariant variant;

  /// `null` follows the density default.
  final DdButtonSize? size;
  final bool loading;
  final bool block;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    final double h = size?.height ?? dd.sizes.controlDefault;
    final DdButtonMetrics m = DdButtonMetrics.of(h);
    final Widget child = Row(
      mainAxisSize: block ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          SizedBox.square(dimension: m.icon - 2, child: const CircularProgressIndicator(strokeWidth: 2))
        else if (icon != null)
          DdIcon(icon!, size: m.icon),
        if (loading || icon != null) SizedBox(width: m.gap),
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center)),
      ],
    );
    final Size min = Size(block ? double.infinity : 0, h);
    final EdgeInsets pad = EdgeInsets.symmetric(horizontal: m.padding);
    final OutlinedBorder shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(m.radius)));
    final TextStyle ts = m.textStyle(dd.type);
    final VoidCallback? press = loading ? null : onPressed;
    return switch (variant) {
      ShiftButtonVariant.primary => FilledButton(
        onPressed: press,
        autofocus: autofocus,
        style: FilledButton.styleFrom(minimumSize: min, padding: pad, shape: shape, textStyle: ts, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        child: child,
      ),
      ShiftButtonVariant.secondary => OutlinedButton(
        onPressed: press,
        autofocus: autofocus,
        style: OutlinedButton.styleFrom(minimumSize: min, padding: pad, shape: shape, textStyle: ts, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        child: child,
      ),
      ShiftButtonVariant.ghost => TextButton(
        onPressed: press,
        autofocus: autofocus,
        style: TextButton.styleFrom(minimumSize: min, padding: pad, shape: shape, textStyle: ts, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        child: child,
      ),
      ShiftButtonVariant.dangerSecondary => OutlinedButton(
        onPressed: press,
        autofocus: autofocus,
        style: OutlinedButton.styleFrom(
          minimumSize: min,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: pad,
          shape: shape,
          textStyle: ts,
          foregroundColor: c.dangerText,
          side: BorderSide(color: press == null ? c.borderSubtle : c.dangerBorder),
        ),
        child: child,
      ),
    };
  }
}

/// 40 px round icon disc in a tone (`dd-dialog__icon`).
class ShiftIconDisc extends StatelessWidget {
  const ShiftIconDisc({super.key, required this.icon, this.tone = DdTone.primary, this.size = DdSizesTokens.avatarLg});
  final DdIconData icon;
  final DdTone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final DdToneColors tc = tone.colors(context.dd.colors);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: tc.subtle, shape: BoxShape.circle),
      child: DdIcon(icon, size: DdSizesTokens.iconMd, color: tc.text),
    );
  }
}

/// Key/value line of a report or summary (`pm-kv`): label in
/// text-secondary, value right-aligned with tabular figures, bottom rule.
class ShiftKv extends StatelessWidget {
  const ShiftKv(
    this.label,
    this.value, {
    super.key,
    this.color,
    this.strong = false,
    this.sub = false,
    this.total = false,
    this.leading,
  });
  final String label;
  final String value;
  final Color? color;
  final bool strong;

  /// Indented sub-line (`pm-kv--sub`).
  final bool sub;

  /// Total line (`pm-kv--total`): top rule, w600.
  final bool total;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final bool bold = strong || total;
    final TextStyle labelStyle = sub
        ? t.bodySm.copyWith(color: c.textTertiary)
        : (bold ? t.bodyStrong : t.body).copyWith(color: bold ? c.textPrimary : c.textSecondary);
    return Container(
      padding: EdgeInsets.only(
        left: sub ? DdSpace.s16 : 0,
        top: total ? DdSpace.s8 : DdSpace.s6,
        bottom: DdSpace.s6,
      ),
      decoration: BoxDecoration(
        border: total
            ? Border(top: BorderSide(color: c.borderDefault))
            : Border(bottom: BorderSide(color: c.borderSubtle)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: DdSpace.s6)],
          Expanded(flex: 5, child: Text(label, style: labelStyle)),
          const SizedBox(width: DdSpace.s12),
          Expanded(
            flex: 4,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: (bold ? t.numericStrong : t.numeric).copyWith(color: color ?? c.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
