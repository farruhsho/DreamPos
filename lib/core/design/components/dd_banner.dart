import 'package:flutter/material.dart';

import '../status/dd_tone.dart';
import '../tokens/dd_tokens.g.dart';
import 'dd_button.dart';
import 'dd_icon_button.dart';
import '../theme/dd_theme.dart';

/// Banner variants (UI §7.9, §8.11.8, §9.9).
enum DdBannerVariant { info, success, warning, danger, subscription, offline }

/// One banner action.
@immutable
class DdBannerAction {
  const DdBannerAction({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;
}

/// Standing condition on a page (UI §7.9 Banner); not a [MaterialBanner].
///
/// [strip] is the 32 px full-width one-line variant under the TopBar / POS
/// header (no radius). Only informational banners are [onDismiss]-able; the
/// caller decides (restricted / day-7 banners pass no [onDismiss]).
class DdBanner extends StatelessWidget {
  const DdBanner({
    super.key,
    required this.message,
    this.variant = DdBannerVariant.info,
    this.title,
    this.icon,
    this.actions = const <DdBannerAction>[],
    this.onDismiss,
    this.dismissTooltip,
    this.strip = false,
  }) : assert(
         onDismiss == null || dismissTooltip != null,
         'A dismissible banner needs a dismissTooltip',
       );

  final String message;
  final DdBannerVariant variant;
  final String? title;

  /// Overrides the variant icon (e.g. `lock` for restricted).
  final IconData? icon;
  final List<DdBannerAction> actions;
  final VoidCallback? onDismiss;
  final String? dismissTooltip;
  final bool strip;

  static const double stripHeight = 32;

  IconData get _defaultIcon => switch (variant) {
    DdBannerVariant.info => Icons.info_outline,
    DdBannerVariant.success => Icons.check_circle_outline,
    DdBannerVariant.warning => Icons.warning_amber_outlined,
    DdBannerVariant.danger => Icons.error_outline,
    DdBannerVariant.subscription => Icons.workspace_premium_outlined,
    DdBannerVariant.offline => Icons.cloud_off_outlined,
  };

  @override
  Widget build(BuildContext context) {
    assert(actions.length <= 2, 'A banner has at most 2 actions');
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final (
      Color bg,
      Color border,
      Color iconColor,
      Color fg,
    ) = switch (variant) {
      DdBannerVariant.offline => (
        c.surfaceInverse,
        c.surfaceInverse,
        c.textOnInverse,
        c.textOnInverse,
      ),
      DdBannerVariant.subscription => (
        c.primarySubtle,
        c.primaryBorder,
        c.primaryText,
        c.textPrimary,
      ),
      _ => () {
        final DdToneColors tc = _tone.colors(c);
        return (tc.subtle, tc.border, tc.text, c.textPrimary);
      }(),
    };
    final bool urgent =
        variant == DdBannerVariant.danger || variant == DdBannerVariant.warning;

    final Widget content = strip
        ? _stripContent(t, iconColor, fg)
        : _blockContent(context, t, iconColor, fg);
    return Semantics(
      container: true,
      liveRegion: urgent,
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          width: strip ? double.infinity : null,
          constraints: strip
              ? const BoxConstraints(minHeight: stripHeight)
              : null,
          decoration: BoxDecoration(
            color: bg,
            border: strip
                ? Border(bottom: BorderSide(color: border))
                : Border.all(color: border),
            borderRadius: strip ? null : DdRadius.borderLg,
          ),
          // `.dd-banner` 12×16; `--strip` 24 horizontal (its 32 px min
          // height centres the one line).
          padding: strip
              ? const EdgeInsets.symmetric(horizontal: DdSpace.s24)
              : const EdgeInsets.symmetric(
                  horizontal: DdSpace.s16,
                  vertical: DdSpace.s12,
                ),
          child: content,
        ),
      ),
    );
  }

  DdTone get _tone => switch (variant) {
    DdBannerVariant.success => DdTone.success,
    DdBannerVariant.warning => DdTone.warning,
    DdBannerVariant.danger => DdTone.danger,
    _ => DdTone.info,
  };

  Widget _stripContent(DdType t, Color iconColor, Color fg) {
    return Row(
      children: <Widget>[
        Icon(
          icon ?? _defaultIcon,
          size: DdSizesTokens.iconSm,
          color: iconColor,
        ),
        const SizedBox(width: DdSpace.s8),
        Expanded(
          child: Text(
            title == null ? message : '$title · $message',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.bodySm.copyWith(color: fg),
          ),
        ),
        for (final DdBannerAction a in actions)
          TextButton(
            onPressed: a.onPressed,
            style: TextButton.styleFrom(
              foregroundColor: fg,
              minimumSize: const Size(0, stripHeight - 4),
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: t.label.copyWith(decoration: TextDecoration.underline),
            ),
            child: Text(a.label),
          ),
        if (onDismiss != null)
          IconButton(
            onPressed: onDismiss,
            tooltip: dismissTooltip,
            iconSize: DdSizesTokens.iconSm,
            color: fg,
            constraints: const BoxConstraints.tightFor(
              width: stripHeight - 4,
              height: stripHeight - 4,
            ),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.close),
          ),
      ],
    );
  }

  Widget _blockContent(
    BuildContext context,
    DdType t,
    Color iconColor,
    Color fg,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: DdSpace.s2),
          child: Icon(
            icon ?? _defaultIcon,
            size: DdSizesTokens.iconMd,
            color: iconColor,
          ),
        ),
        const SizedBox(width: DdSpace.s12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (title != null)
                Text(
                  title!,
                  style: t.bodyStrong.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              Text(message, style: t.body.copyWith(color: fg)),
              if (actions.isNotEmpty) ...<Widget>[
                const SizedBox(height: DdSpace.s8),
                Wrap(
                  spacing: DdSpace.s8,
                  runSpacing: DdSpace.s8,
                  children: <Widget>[
                    for (int i = 0; i < actions.length; i++)
                      DdButton(
                        label: actions[i].label,
                        onPressed: actions[i].onPressed,
                        size: DdButtonSize.md,
                        variant:
                            i == 0 && variant == DdBannerVariant.subscription
                            ? DdButtonVariant.primary
                            : DdButtonVariant.secondary,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (onDismiss != null) ...<Widget>[
          const SizedBox(width: DdSpace.s8),
          DdIconButton(
            icon: Icons.close,
            tooltip: dismissTooltip!,
            onPressed: onDismiss,
            size: DdIconButtonSize.sm,
          ),
        ],
      ],
    );
  }
}
