import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/design/design.dart';
import '../../../core/money.dart';
import 'charts.dart';

/// KPI tile: a thin adapter over [DdStatCard] (label, value with the currency
/// as a `<small>` unit, delta against [previous], comparison line).
class KpiTile extends StatelessWidget {
  const KpiTile({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.color,
    this.current,
    this.previous,
    this.previousLabel,
    this.inverse = false,
    this.hint,
    this.caption,
    this.onTap,
    this.tooltip,
    this.loading = false,
  });

  final String label;
  final String value;
  final IconData? icon;

  /// Kept for source compatibility; the Dream UI card is tone-neutral.
  final Color? color;
  final num? current;
  final num? previous;
  /// E.g. "вчера: 1 200 000 сум".
  final String? previousLabel;
  final bool inverse;
  final String? hint;

  /// Fixed qualifier under the value ([DdStatCard.caption]).
  final String? caption;
  final VoidCallback? onTap;
  final String? tooltip;

  /// Skeleton of the same shape (label and icon stay visible).
  final bool loading;

  /// Splits «1 250 000 сум» into the number and the currency unit, so the
  /// unit is drawn small after the value (`DdStatCard.unit`).
  static (String, String?) splitUnit(String v) {
    final cfg = Money.currency;
    // Money.format joins the number and the symbol with a no-break space.
    if (!cfg.symbolBefore &&
        cfg.symbol.isNotEmpty &&
        (v.endsWith(' ${cfg.symbol}') || v.endsWith(' ${cfg.symbol}'))) {
      return (v.substring(0, v.length - cfg.symbol.length - 1), cfg.symbol);
    }
    return (v, null);
  }

  @override
  Widget build(BuildContext context) {
    final (v, unit) = splitUnit(value);
    // no base to compare with (e.g. no returns yesterday): no delta
    final d = current != null && previous != null ? deltaOf(current!, previous!, inverse: inverse) : null;
    final Widget card = DdStatCard(
      label: label,
      value: v,
      unit: unit,
      icon: icon,
      delta: d?.text,
      deltaDirection: d?.dir ?? DdDeltaDirection.flat,
      deltaPositive: d?.good,
      comparison: previousLabel ?? hint,
      caption: caption,
      onTap: onTap,
      loading: loading,
    );
    return tooltip == null ? card : Tooltip(message: tooltip!, child: card);
  }
}

/// Minimum tile width for a grid of money KPIs: a 28 px «1 234 567 сум»
/// (no-break space before the unit) needs ~200 px, narrower tiles would
/// break the value mid-word on tablets. Phones use `kpi-sm` (20 px), so the
/// regular tile minimum keeps two tiles per row there.
double moneyKpiMinTile(BuildContext context) =>
    MediaQuery.sizeOf(context).width < DdBreakpoints.tablet ? DdSizesTokens.tileMin : 200;

/// Lays children out in an even responsive grid (min tile width [minTile]).
/// Tiles in one row share the height of the tallest one; with [stretchLast]
/// an incomplete last row is widened to fill the line instead of leaving a gap.
class ResponsiveGrid extends StatelessWidget {
  const ResponsiveGrid({
    super.key,
    required this.children,
    this.minTile = DdSizesTokens.tileMin,
    this.spacing = DdSpace.s16,
    this.maxColumns = 6,
    this.stretchLast = false,
  });
  final List<Widget> children;
  final double minTile;
  final double spacing;
  final int maxColumns;
  final bool stretchLast;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final cols = math.max(
            1, math.min(maxColumns, ((c.maxWidth + spacing) / (minTile + spacing)).floor()));
        final rows = <List<Widget>>[
          for (var i = 0; i < children.length; i += cols)
            children.sublist(i, math.min(i + cols, children.length)),
        ];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var r = 0; r < rows.length; r++) ...[
            if (r > 0) SizedBox(height: spacing),
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < (stretchLast ? rows[r].length : cols); i++) ...[
                  if (i > 0) SizedBox(width: spacing),
                  Expanded(child: i < rows[r].length ? rows[r][i] : const SizedBox()),
                ],
              ]),
            ),
          ],
        ]);
      });
}

/// Two widgets side by side on wide content (`an-cols-1-1`), stacked on
/// narrow content.
class TwoPane extends StatelessWidget {
  const TwoPane({
    super.key,
    required this.left,
    required this.right,
    this.flexLeft = 1,
    this.flexRight = 1,
    this.breakpoint = 900,
    this.stretch = false,
  });
  final Widget left;
  final Widget right;
  final int flexLeft;
  final int flexRight;
  final double breakpoint;

  /// Both panes take the height of the taller one.
  final bool stretch;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < breakpoint) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            left,
            const SizedBox(height: DdSpace.s16),
            right,
          ]);
        }
        final row = Row(
            crossAxisAlignment: stretch ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
            children: [
              Expanded(flex: flexLeft, child: left),
              const SizedBox(width: DdSpace.s16),
              Expanded(flex: flexRight, child: right),
            ]);
        return stretch ? IntrinsicHeight(child: row) : row;
      });
}

/// Scrollable body of a report tab: page gutter on the sides, `s16` on top,
/// `s24` at the bottom, `s16` between blocks, content capped at 1440.
class ReportTabList extends StatelessWidget {
  const ReportTabList({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final g = ddPageGutter(context);
    return LayoutBuilder(builder: (context, c) {
      final side = math.max(g, (c.maxWidth - DdSizesTokens.contentMax) / 2);
      final items = <Widget>[
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: DdSpace.s16),
          children[i],
        ],
      ];
      return ListView(
        padding: EdgeInsets.fromLTRB(side, DdSpace.s16, side, DdSpace.s24),
        children: items,
      );
    });
  }
}

/// `dd-filterbar`: a wrap of filter controls under a table card head.
class ReportFilterBar extends StatelessWidget {
  const ReportFilterBar({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s12),
        child: Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: children,
        ),
      );
}

/// `dd-segmented` look for a Material [SegmentedButton]: grey track
/// (`surface-2`), the pressed segment raised (`surface-raised`, primary text
/// colour), others in `text-secondary`. With [small] the `sm` size used in
/// card heads (32 high, `label` type).
ButtonStyle reportSegmentedStyle(BuildContext context, {bool small = false}) {
  final dd = context.dd;
  final c = dd.colors;
  return ButtonStyle(
    visualDensity: small ? VisualDensity.compact : null,
    tapTargetSize: small ? MaterialTapTargetSize.shrinkWrap : null,
    textStyle: WidgetStatePropertyAll(small ? dd.type.label : dd.type.bodyStrong),
    backgroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.surfaceRaised : c.surface2),
    foregroundColor: WidgetStateProperty.resolveWith((s) {
      if (s.contains(WidgetState.disabled)) return c.textDisabled;
      return s.contains(WidgetState.selected) ? c.textPrimary : c.textSecondary;
    }),
    side: WidgetStatePropertyAll(BorderSide(color: c.borderDefault)),
  );
}
