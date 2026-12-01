import 'package:flutter/material.dart';

import '../status/dd_tone.dart';
import '../theme/dd_layout.dart';
import '../tokens/dd_tokens.g.dart';
import 'dd_card.dart';
import 'dd_skeleton.dart';
import '../theme/dd_theme.dart';

/// Direction of a KPI delta arrow.
enum DdDeltaDirection { up, down, flat }

/// KPI card (UI §7.5 StatCard): label, value in `kpi` (phone `kpi-sm`) with
/// tabular figures, optional delta and comparison. No `FittedBox`: long
/// values wrap instead of shrinking.
class DdStatCard extends StatelessWidget {
  const DdStatCard({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.delta,
    this.deltaDirection = DdDeltaDirection.flat,
    this.deltaPositive,
    this.comparison,
    this.caption,
    this.icon,
    this.tone = DdTone.neutral,
    this.onTap,
    this.loading = false,
  });

  final String label;

  /// Already formatted value (e.g. «1 250 000»).
  final String value;

  /// Unit after the value (e.g. «сум»).
  final String? unit;

  /// Already formatted delta with sign (e.g. «+12,4 %»).
  final String? delta;
  final DdDeltaDirection deltaDirection;

  /// Whether the change is good (`money-positive`) or bad
  /// (`money-negative`). `null` derives it from [deltaDirection] (up is
  /// good); [DdDeltaDirection.flat] is always `text-tertiary`.
  final bool? deltaPositive;

  /// Comparison text, e.g. «к прошлой пятнице».
  final String? comparison;

  /// Fixed note under the figure that qualifies what it means (e.g. «без
  /// операционных расходов» under gross profit). Shown on its own line.
  final String? caption;
  final IconData? icon;

  /// Tone of [icon].
  final DdTone tone;

  /// Opens the report; the whole card becomes a button.
  final VoidCallback? onTap;

  /// Shows a skeleton of the same shape.
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final bool phone = MediaQuery.sizeOf(context).width < DdBreakpoints.tablet;
    final TextStyle valueStyle = (phone ? t.kpiSm : t.kpi).copyWith(
      color: c.textPrimary,
    );
    final Color iconColor = tone == DdTone.neutral
        ? c.textTertiary
        : tone.colors(c).text;

    final Widget header = Row(
      children: <Widget>[
        Expanded(
          child: Text(label, style: t.label.copyWith(color: c.textSecondary)),
        ),
        if (icon != null)
          Icon(icon, size: DdSizesTokens.iconSm, color: iconColor),
      ],
    );

    final List<Widget> rows;
    if (loading) {
      rows = <Widget>[
        header,
        const SizedBox(height: DdSpace.s8),
        const DdSkeleton.block(width: 140, height: 28),
        const SizedBox(height: DdSpace.s8),
        const DdSkeleton.text(width: 96),
      ];
    } else {
      rows = <Widget>[
        header,
        const SizedBox(height: DdSpace.s8),
        Text.rich(
          TextSpan(
            text: value,
            children: <InlineSpan>[
              if (unit != null)
                TextSpan(
                  text: ' $unit',
                  style: t.bodyStrong.copyWith(color: c.textSecondary),
                ),
            ],
          ),
          style: valueStyle,
          softWrap: true,
        ),
        if (delta != null || comparison != null) ...<Widget>[
          const SizedBox(height: DdSpace.s4),
          _delta(c, t),
        ],
        if (caption != null) ...<Widget>[
          const SizedBox(height: DdSpace.s2),
          Text(caption!, style: t.caption.copyWith(color: c.textTertiary)),
        ],
      ];
    }
    return DdCard(
      onTap: onTap,
      semanticLabel: onTap == null ? null : label,
      // Phone artboards (DASH-01 phone): 12 × 16; wider: 16.
      padding: phone
          ? const EdgeInsets.symmetric(
              vertical: DdSpace.s12,
              horizontal: DdSpace.s16,
            )
          : const EdgeInsets.all(DdSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: rows,
      ),
    );
  }

  Widget _delta(DdColors c, DdType t) {
    final bool good = deltaPositive ?? deltaDirection == DdDeltaDirection.up;
    final Color color = deltaDirection == DdDeltaDirection.flat
        ? c.textTertiary
        : (good ? c.moneyPositive : c.moneyNegative);
    final IconData arrow = switch (deltaDirection) {
      DdDeltaDirection.up => Icons.arrow_upward,
      DdDeltaDirection.down => Icons.arrow_downward,
      DdDeltaDirection.flat => Icons.arrow_forward,
    };
    return Wrap(
      spacing: DdSpace.s6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        if (delta != null)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(arrow, size: DdSizesTokens.iconXs, color: color),
              const SizedBox(width: DdSpace.s2),
              Text(delta!, style: t.delta.copyWith(color: color)),
            ],
          ),
        if (comparison != null)
          Text(comparison!, style: t.caption.copyWith(color: c.textTertiary)),
      ],
    );
  }
}
