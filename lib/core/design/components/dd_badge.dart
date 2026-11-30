import 'package:flutter/material.dart';

import '../tokens/dd_tokens.g.dart';
import '../status/dd_tone.dart';
import '../theme/dd_theme.dart';

/// Small label of 1-3 words or a number (UI §7.5 Badge).
///
/// Subtle tones use `*-subtle` + `*-text`; [solid] is only for counters and
/// for badges on top of images (neutral solid = `surface-inverse`).
class DdBadge extends StatelessWidget {
  const DdBadge({
    super.key,
    required this.label,
    this.tone = DdTone.neutral,
    this.icon,
    this.solid = false,
  }) : _count = false;

  const DdBadge._count({
    super.key,
    required this.label,
    required this.tone,
  }) : icon = null,
       solid = true,
       _count = true;

  /// Counter badge: shows `max+` above [max] (e.g. «99+»), solid tone.
  factory DdBadge.count(
    int value, {
    Key? key,
    DdTone tone = DdTone.danger,
    int max = 99,
  }) => DdBadge._count(
    key: key,
    label: value > max ? '$max+' : '$value',
    tone: tone,
  );

  final String label;
  final DdTone tone;
  final IconData? icon;
  final bool solid;

  /// `.dd-badge--count`: full radius, w600, tabular figures.
  final bool _count;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdToneColors tc = tone.colors(c);
    // Badge neutral is `surface-3` (pill neutral is `surface-2`).
    final Color bg = solid
        ? tc.fill
        : (tone == DdTone.neutral ? c.surface3 : tc.subtle);
    final Color fg = solid ? tc.onFill : tc.text;
    return Container(
      constraints: const BoxConstraints(minHeight: 20, minWidth: 20),
      padding: const EdgeInsets.symmetric(
        horizontal: DdSpace.s6,
        vertical: DdSpace.s2,
      ),
      alignment: _count ? Alignment.center : null,
      // `.dd-badge` radius-sm; only the counter is a pill.
      decoration: BoxDecoration(
        color: bg,
        borderRadius: _count ? DdRadius.borderFull : DdRadius.borderSm,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: DdSizesTokens.iconXs, color: fg),
            const SizedBox(width: DdSpace.s4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _count
                  ? context.dd.type.caption.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    )
                  : context.dd.type.caption.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}
