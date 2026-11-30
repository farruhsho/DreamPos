// Lightweight charts drawn with plain widgets (no chart package): bar chart
// with tooltips, ranked share bars, a stacked split meter, and a weekday ×
// hour heatmap. Dream UI look (ANL-13 chart states, AN CSS): `chart-*`
// palette, `chart-grid` lines, `caption` axis labels in `chart-axis`.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/design/design.dart';
import '../../../l10n/l10n.dart';

class BarDatum {
  const BarDatum({required this.label, required this.value, this.tooltip, this.highlight = false});
  final String label;
  final int value;
  final String? tooltip;
  final bool highlight;
}

/// `dd-chart-tooltip`: `surface-raised`, `border-default`, `shadow-lg`,
/// radius md, `body-sm`.
Decoration ddChartTooltipDecoration(BuildContext context) {
  final dd = context.dd;
  return BoxDecoration(
    color: dd.colors.surfaceRaised,
    border: Border.all(color: dd.colors.borderDefault),
    borderRadius: DdRadius.borderMd,
    boxShadow: dd.shadows.lg,
  );
}

TextStyle ddChartTooltipText(BuildContext context) =>
    context.dd.type.bodySm.copyWith(color: context.dd.colors.textPrimary);

/// Vertical bar chart. Bars are proportional to the max value; negatives are
/// drawn as a small `danger` stub. Labels are thinned to avoid overlap. With a
/// highlighted bar (today, the peak hour) the others use a lighter tint of
/// the primary series so the highlight stands out.
class SimpleBarChart extends StatelessWidget {
  const SimpleBarChart({
    super.key,
    required this.data,
    this.height = 180,
    this.formatAxis,
    this.color,
    this.onTap,
  });

  final List<BarDatum> data;
  final double height;
  final String Function(int)? formatAxis;
  final Color? color;
  final ValueChanged<int>? onTap;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final hasHighlight = data.any((d) => d.highlight);
    final base = color ?? (hasHighlight ? c.chartSeq[2] : c.chart[0]);
    final maxV = data.fold<int>(0, (m, d) => math.max(m, d.value));
    final labelStyle = dd.type.caption.copyWith(color: c.textTertiary);
    final grid = BorderSide(color: c.chartGrid);
    return LayoutBuilder(builder: (context, box) {
      final n = math.max(1, data.length);
      final slot = box.maxWidth / n;
      final every = math.max(1, (44 / slot).ceil());
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (formatAxis != null)
          Text(maxV > 0 ? formatAxis!(maxV) : '',
              style: labelStyle.merge(dd.type.numeric).copyWith(color: c.textTertiary), maxLines: 1),
        const SizedBox(height: DdSpace.s4),
        SizedBox(
          height: height,
          child: Stack(children: [
            // gridlines: top, middle and the baseline
            Positioned.fill(
              child: Column(children: [
                DecoratedBox(decoration: BoxDecoration(border: Border(top: grid)), child: const SizedBox(width: double.infinity)),
                const Spacer(),
                DecoratedBox(decoration: BoxDecoration(border: Border(top: grid)), child: const SizedBox(width: double.infinity)),
                const Spacer(),
                DecoratedBox(decoration: BoxDecoration(border: Border(top: BorderSide(color: c.chartAxis))), child: const SizedBox(width: double.infinity)),
              ]),
            ),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < data.length; i++)
                Expanded(
                  child: Tooltip(
                    message: data[i].tooltip ?? '${data[i].label}: ${data[i].value}',
                    waitDuration: const Duration(milliseconds: 150),
                    decoration: ddChartTooltipDecoration(context),
                    textStyle: ddChartTooltipText(context),
                    child: InkWell(
                      onTap: onTap == null ? null : () => onTap!(i),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: slot > 14 ? 2 : 0.5),
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: AnimatedContainer(
                            constraints: const BoxConstraints(maxWidth: 56),
                            duration: dd.motion.base,
                            height: data[i].value < 0
                                ? 3
                                : maxV == 0
                                    ? 0
                                    : math.max(data[i].value > 0 ? 2.0 : 0.0,
                                        height * data[i].value / maxV),
                            decoration: BoxDecoration(
                              color: data[i].value < 0
                                  ? c.danger
                                  : data[i].highlight
                                      ? c.primary
                                      : base,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(DdRadius.xs)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
        const SizedBox(height: DdSpace.s4),
        Row(children: [
          for (var i = 0; i < data.length; i++)
            Expanded(
              child: Text(
                // thinned from the end so the latest bar (today) is always labelled
                (data.length - 1 - i) % every == 0 ? data[i].label : '',
                style: labelStyle.merge(dd.type.numeric).copyWith(color: c.textTertiary),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.clip,
                softWrap: false,
              ),
            ),
        ]),
      ]);
    });
  }
}

class ShareItem {
  const ShareItem(this.label, this.value, {this.trailing, this.color, this.onTap});
  final String label;
  final int value;
  final String? trailing;
  final Color? color;
  final VoidCallback? onTap;
}

/// Ranked rows (`an-rank`): name, value right, then an 8 px bar on a
/// `surface-3` track. A row with a [ShareItem.color] gets a 10 px swatch.
class ShareBars extends StatelessWidget {
  const ShareBars({super.key, required this.items, this.relativeToMax = false});
  final List<ShareItem> items;
  /// When true bars are relative to the largest value (rankings);
  /// otherwise relative to the total (splits).
  final bool relativeToMax;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final total = items.fold<int>(0, (s, i) => s + math.max(0, i.value));
    final maxV = items.fold<int>(0, (m, i) => math.max(m, i.value));
    final denom = relativeToMax ? maxV : total;
    return Column(children: [
      for (var n = 0; n < items.length; n++)
        InkWell(
          onTap: items[n].onTap,
          borderRadius: DdRadius.borderSm,
          child: Padding(
            padding: EdgeInsets.only(top: n == 0 ? 0 : DdSpace.s8, bottom: DdSpace.s8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                if (items[n].color != null) ...[
                  LegendSwatch(color: items[n].color!),
                  const SizedBox(width: DdSpace.s8),
                ],
                Expanded(
                  child: Text(items[n].label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
                ),
                const SizedBox(width: DdSpace.s8),
                Text(items[n].trailing ?? '${items[n].value}',
                    style: dd.type.numeric.copyWith(color: c.textPrimary)),
              ]),
              const SizedBox(height: DdSpace.s6),
              MeterBar(
                value: denom <= 0 ? 0 : (math.max(0, items[n].value) / denom).clamp(0.0, 1.0),
                color: items[n].color ?? c.chart[0],
                height: 8,
              ),
            ]),
          ),
        ),
    ]);
  }
}

/// Thin progress meter (`an-hbar` / `dd-progress`): `surface-3` track.
class MeterBar extends StatelessWidget {
  const MeterBar({super.key, required this.value, this.color, this.height = 6});
  final double value;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return ClipRRect(
      borderRadius: DdRadius.borderFull,
      child: LinearProgressIndicator(
        value: value,
        minHeight: height,
        backgroundColor: c.surface3,
        color: color ?? c.primary,
      ),
    );
  }
}

/// 10 px legend swatch (`dd-legend-item`).
class LegendSwatch extends StatelessWidget {
  const LegendSwatch({super.key, required this.color, this.width = 10, this.height = 10});
  final Color color;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(color: color, borderRadius: DdRadius.borderXs),
      );
}

/// Split of a whole (payments): one 8 px stacked bar with 2 px gaps, then a
/// legend row per item (swatch + label left, [ShareItem.trailing] right).
class ShareStack extends StatelessWidget {
  const ShareStack({super.key, required this.items});
  final List<ShareItem> items;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final parts = items.where((i) => i.value > 0).toList();
    final total = parts.fold<int>(0, (s, i) => s + i.value);
    Color colorOf(ShareItem i, int n) => i.color ?? c.chart[n % c.chart.length];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (total > 0)
        ClipRRect(
          borderRadius: DdRadius.borderFull,
          child: SizedBox(
            height: 8,
            // stretch: a childless ColoredBox takes the smallest height
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var n = 0; n < parts.length; n++) ...[
                if (n > 0) SizedBox(width: 2, child: ColoredBox(color: c.surface)),
                Expanded(
                  flex: math.max(1, (parts[n].value * 1000 / total).round()),
                  child: ColoredBox(color: colorOf(parts[n], items.indexOf(parts[n]))),
                ),
              ],
            ]),
          ),
        ),
      const SizedBox(height: DdSpace.s8),
      for (var n = 0; n < items.length; n++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: DdSpace.s6),
          child: Row(children: [
            LegendSwatch(color: colorOf(items[n], n)),
            const SizedBox(width: DdSpace.s8),
            Expanded(
              child: Text(items[n].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: dd.type.bodySm.copyWith(color: c.textSecondary)),
            ),
            const SizedBox(width: DdSpace.s8),
            Text(items[n].trailing ?? '${items[n].value}',
                style: dd.type.label.merge(dd.type.numeric).copyWith(color: c.textPrimary)),
          ]),
        ),
    ]);
  }
}

/// Short weekday names, Monday first.
List<String> weekdayShortIn(AppLocalizations l) =>
    [l.repWdMon, l.repWdTue, l.repWdWed, l.repWdThu, l.repWdFri, l.repWdSat, l.repWdSun];

/// [weekdayShortIn] in the UI language.
List<String> get weekdayShort => weekdayShortIn(L.current);

/// Weekday × hour heatmap. [values] is indexed [weekday-1][hour]. Cells use
/// the 5-step `chart-seq` scale; empty cells are `surface-2`.
class HourHeatmap extends StatelessWidget {
  const HourHeatmap({super.key, required this.values, required this.tooltip});
  final List<List<int>> values;
  final String Function(int weekday, int hour, int value) tooltip;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final maxV = values.expand((r) => r).fold<int>(0, math.max);
    // Only show hours that ever had sales (plus neighbours), to keep it compact.
    var first = 24, last = -1;
    for (final row in values) {
      for (var h = 0; h < 24; h++) {
        if (row[h] > 0) {
          first = math.min(first, h);
          last = math.max(last, h);
        }
      }
    }
    if (last < 0) {
      first = 8;
      last = 21;
    }
    final hours = [for (var h = first; h <= last; h++) h];
    final labelStyle = dd.type.caption.copyWith(color: c.textTertiary);
    Color cellColor(int v) {
      if (v == 0 || maxV == 0) return c.surface2;
      final step = ((v / maxV) * 5).ceil().clamp(1, 5) - 1;
      return c.chartSeq[step];
    }

    return LayoutBuilder(builder: (context, box) {
      const labelW = 28.0;
      // fills the card width on desktop instead of a small block at the left
      final cell = ((box.maxWidth - labelW) / hours.length).clamp(16.0, 160.0);
      final cellH = cell >= 60 ? 28.0 : 22.0;
      final grid = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const SizedBox(width: labelW),
          for (final h in hours)
            SizedBox(
                width: cell,
                child: Text('$h', style: labelStyle.merge(dd.type.numeric).copyWith(color: c.textTertiary), textAlign: TextAlign.center)),
        ]),
        for (var wd = 0; wd < 7; wd++)
          Row(children: [
            SizedBox(
                width: labelW,
                height: cellH + 2,
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(weekdayShortIn(context.l10n)[wd], style: labelStyle))),
            for (final h in hours)
              Tooltip(
                message: tooltip(wd + 1, h, values[wd][h]),
                waitDuration: const Duration(milliseconds: 150),
                decoration: ddChartTooltipDecoration(context),
                textStyle: ddChartTooltipText(context),
                child: Container(
                  width: cell - 2,
                  height: cellH,
                  margin: const EdgeInsets.all(1),
                  decoration: BoxDecoration(
                    borderRadius: DdRadius.borderXs,
                    color: cellColor(values[wd][h]),
                  ),
                ),
              ),
          ]),
      ]);
      return SingleChildScrollView(scrollDirection: Axis.horizontal, child: grid);
    });
  }
}

/// «Меньше [5 swatches] Больше» legend under [HourHeatmap].
class HeatLegend extends StatelessWidget {
  const HeatLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final style = dd.type.caption.copyWith(color: c.textTertiary);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(context.l10n.repHeatLess, style: style),
      const SizedBox(width: DdSpace.s6),
      for (final col in [c.surface2, ...c.chartSeq.skip(1)]) ...[
        LegendSwatch(color: col, width: 24),
        const SizedBox(width: DdSpace.s2),
      ],
      const SizedBox(width: DdSpace.s4),
      Text(context.l10n.repHeatMore, style: style),
    ]);
  }
}

/// Delta of [current] against [previous] in percent, or null when there is
/// no base to compare with.
({String text, DdDeltaDirection dir, bool good})? deltaOf(num current, num previous, {bool inverse = false}) {
  if (previous == 0) return null;
  final pct = (current - previous) * 100 / previous.abs();
  final up = pct >= 0;
  final s = pct.abs() >= 1000 ? '>999' : pct.abs().toStringAsFixed(pct.abs() >= 10 ? 0 : 1);
  return (
    text: '${s.replaceAll('.', ',')}%',
    dir: pct.abs() < 0.5 ? DdDeltaDirection.flat : (up ? DdDeltaDirection.up : DdDeltaDirection.down),
    good: inverse ? !up : up,
  );
}

/// Small "+12% / −5%" delta badge (`type.delta`, `money-positive` /
/// `money-negative`, `text-tertiary` when flat).
class DeltaBadge extends StatelessWidget {
  const DeltaBadge({super.key, required this.current, required this.previous, this.inverse = false});
  final num current;
  final num previous;
  /// For metrics where growth is bad (returns).
  final bool inverse;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final d = deltaOf(current, previous, inverse: inverse);
    if (d == null) {
      return Text(current == 0 ? '—' : context.l10n.repDeltaNew,
          style: dd.type.caption.copyWith(color: c.textTertiary));
    }
    final color = d.dir == DdDeltaDirection.flat
        ? c.textTertiary
        : d.good
            ? c.moneyPositive
            : c.moneyNegative;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      DdIcon(d.dir == DdDeltaDirection.down ? DdIcons.arrowDownRight : DdIcons.arrowUpRight,
          size: DdSizesTokens.iconXs, color: color),
      Text(d.text, style: dd.type.delta.copyWith(color: color)),
    ]);
  }
}

/// Payment method colours from the `chart-*` palette, shared by the
/// dashboard and the payments report: cash chart-4, card chart-5,
/// transfer chart-6, debt chart-7, others chart-8.
Color paymentMethodColor(DdColors c, String method) => switch (method) {
      'cash' => c.chart[3],
      'card' => c.chart[4],
      'transfer' => c.chart[5],
      'debt' => c.chart[6],
      _ => c.chart[7],
    };
