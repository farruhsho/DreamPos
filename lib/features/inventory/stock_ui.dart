// Dream UI building blocks shared by the stock (stk/*) and purchasing
// (pur/*) screens: list card, table header, metric strip, key/value list,
// progress bar, icon tile, avatar, product box, dd-chips and tab header row.
// Purely presentational; no data or behaviour lives here.
import 'package:flutter/material.dart';

import '../../core/design/design.dart';

/// `dd-card dd-fill`: one bordered `surface` card with clipped content
/// (filter bar, table header, rows, footer).
class DdListCard extends StatelessWidget {
  const DdListCard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border.all(color: c.borderDefault),
        borderRadius: DdRadius.borderLg,
      ),
      child: child,
    );
  }
}

/// Decoration of the list card, for slivers (`DecoratedSliver`).
BoxDecoration ddListCardDecoration(BuildContext context) {
  final DdColors c = context.dd.colors;
  return BoxDecoration(
    color: c.surface,
    border: Border.all(color: c.borderDefault),
    borderRadius: DdRadius.borderLg,
  );
}

/// `dd-filterbar`: padding 12/16 and a `borderSubtle` bottom border.
class DdFilterBar extends StatelessWidget {
  const DdFilterBar({super.key, required this.child, this.border = true});
  final Widget child;
  final bool border;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
      decoration: BoxDecoration(
        border: border ? Border(bottom: BorderSide(color: c.borderSubtle)) : null,
      ),
      child: child,
    );
  }
}

/// One header cell: a fixed [width] (numbers) or a [flex] share (text).
class DdHeadCell {
  const DdHeadCell(this.label, {this.width, this.flex = 1, this.numeric = false});
  final String label;
  final double? width;
  final int flex;
  final bool numeric;
}

/// `dd-table` header row: 40 high, `surface2`, 12/16 w600 `textSecondary`.
class DdTableHeadRow extends StatelessWidget {
  const DdTableHeadRow({
    super.key,
    required this.cells,
    this.trailingWidth = 0,
    this.leadingWidth = 0,
    this.horizontalPadding = DdSpace.s16,
  });
  final List<DdHeadCell> cells;
  final double trailingWidth;
  final double leadingWidth;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final TextStyle st = context.dd.type.tableHead.copyWith(color: c.textSecondary);
    Widget text(DdHeadCell h) => Text(
          h.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: h.numeric ? TextAlign.end : TextAlign.start,
          style: st,
        );
    return Container(
      height: DdSizesTokens.rowHeader,
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border(bottom: BorderSide(color: c.borderSubtle)),
      ),
      child: Row(children: [
        if (leadingWidth > 0) SizedBox(width: leadingWidth),
        for (final h in cells)
          if (h.width != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: DdSpace.s12),
              child: SizedBox(width: h.width, child: text(h)),
            )
          else
            Expanded(flex: h.flex, child: text(h)),
        if (trailingWidth > 0) SizedBox(width: trailingWidth),
      ]),
    );
  }
}

/// A numeric table cell of a fixed width (right-aligned, tabular).
class DdNumCell extends StatelessWidget {
  const DdNumCell(this.text, {super.key, required this.width, this.color, this.strong = false, this.sub, this.strike = false});
  final String? text;
  final double width;
  final Color? color;
  final bool strong;
  final String? sub;
  final bool strike;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final bool empty = text == null || text!.isEmpty;
    final TextStyle base = (strong ? t.numericStrong : t.numeric).copyWith(
      color: empty ? c.textTertiary : (color ?? c.textPrimary),
      decoration: strike ? TextDecoration.lineThrough : null,
    );
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: DdSpace.s12),
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(empty ? '—' : text!, textAlign: TextAlign.end, maxLines: 1, overflow: TextOverflow.ellipsis, style: base),
            if (sub != null)
              Text(sub!,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.caption.copyWith(color: c.textTertiary)),
          ],
        ),
      ),
    );
  }
}

/// Primary cell text with an optional `dd-table__sub` line.
class DdTitleCell extends StatelessWidget {
  const DdTitleCell(this.title, {super.key, this.sub, this.trailing, this.maxLines = 1, this.titleColor, this.strike = false});
  final String title;
  final String? sub;
  final Widget? trailing;
  final int maxLines;
  final Color? titleColor;
  final bool strike;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final Widget name = Text(
      title,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: t.bodyStrong.copyWith(
        color: titleColor ?? c.textPrimary,
        decoration: strike ? TextDecoration.lineThrough : null,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (trailing == null)
          name
        else
          Row(children: [
            Flexible(child: name),
            const SizedBox(width: DdSpace.s8),
            trailing!,
          ]),
        if (sub != null && sub!.isNotEmpty)
          Text(sub!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.bodySm.copyWith(color: c.textTertiary)),
      ],
    );
  }
}

/// A table body row: min height, padding 6/16, `borderSubtle` divider,
/// optional tap and selected `primarySubtle` ground.
class DdTableRow extends StatelessWidget {
  const DdTableRow({
    super.key,
    required this.children,
    this.onTap,
    this.selected = false,
    this.minHeight = DdSizesTokens.rowComfortable,
    this.background,
    this.divider = true,
    this.horizontalPadding = DdSpace.s16,
  });
  final List<Widget> children;
  final VoidCallback? onTap;
  final bool selected;
  final double minHeight;
  final Color? background;
  final bool divider;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    Widget row = Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: DdSpace.s6),
      decoration: BoxDecoration(
        color: selected ? c.primarySubtle : background,
        border: divider ? Border(bottom: BorderSide(color: c.borderSubtle)) : null,
      ),
      child: Row(children: children),
    );
    if (onTap != null) {
      row = Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          hoverColor: selected ? c.primarySubtleHover : c.surface3,
          splashFactory: NoSplash.splashFactory,
          child: row,
        ),
      );
    }
    return row;
  }
}

/// One cell of a [DdMetricStrip].
class DdMetric {
  const DdMetric({
    required this.label,
    required this.value,
    this.foot,
    this.valueColor,
    this.progress,
    this.flex = 10,
    this.onTap,
    this.child,
  });
  final String label;
  final String value;
  final String? foot;
  final Color? valueColor;

  /// 0..1: a 4 px progress bar under the value.
  final double? progress;
  final int flex;
  final VoidCallback? onTap;

  /// Replaces the value line (e.g. buckets).
  final Widget? child;
}

/// `stk-split` / `pu-metrics`: one bordered card split into cells by 1 px
/// `borderSubtle` verticals; on narrow widths a 2-column grid.
class DdMetricStrip extends StatelessWidget {
  const DdMetricStrip({super.key, required this.metrics, this.dense = false, this.labelMaxLines = 1});
  final List<DdMetric> metrics;
  final bool dense;

  /// 2 when labels carry an amount («Сумма заказа 808 800 сум»).
  final int labelMaxLines;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final EdgeInsets pad = dense
        ? const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12)
        : const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s16);
    Widget cell(DdMetric m) {
      Widget body = Padding(
        padding: pad,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(m.label,
                maxLines: labelMaxLines,
                overflow: TextOverflow.ellipsis,
                style: t.label.copyWith(color: c.textSecondary)),
            const SizedBox(height: DdSpace.s4),
            m.child ??
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(m.value,
                      maxLines: 1,
                      style: t.kpiSm.copyWith(color: m.valueColor ?? c.textPrimary)),
                ),
            if (m.progress != null) ...[
              const SizedBox(height: DdSpace.s6),
              DdProgressBar(value: m.progress!, height: 4),
            ],
            if (m.foot != null) ...[
              const SizedBox(height: DdSpace.s4),
              Text(m.foot!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.caption.copyWith(color: c.textTertiary)),
            ],
          ],
        ),
      );
      if (m.onTap != null) {
        body = InkWell(onTap: m.onTap, splashFactory: NoSplash.splashFactory, child: body);
      }
      return body;
    }

    return LayoutBuilder(builder: (context, box) {
      final int cols = box.maxWidth < 560 && metrics.length > 2 ? 2 : metrics.length;
      final rows = <List<DdMetric>>[
        for (var i = 0; i < metrics.length; i += cols)
          metrics.sublist(i, (i + cols).clamp(0, metrics.length)),
      ];
      return DdListCard(
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (ri, row) in rows.indexed)
                Container(
                  decoration: BoxDecoration(
                    border: ri == 0 ? null : Border(top: BorderSide(color: c.borderSubtle)),
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, m) in row.indexed) ...[
                          if (i > 0) VerticalDivider(width: 1, thickness: 1, color: c.borderSubtle),
                          Expanded(flex: cols == metrics.length ? m.flex : 10, child: cell(m)),
                        ],
                        for (var k = row.length; k < cols; k++) ...[
                          VerticalDivider(width: 1, thickness: 1, color: c.borderSubtle),
                          const Expanded(flex: 10, child: SizedBox()),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    });
  }
}

/// `dd-progress`: `surface3` track, `primary` fill (or [color]).
class DdProgressBar extends StatelessWidget {
  const DdProgressBar({super.key, required this.value, this.height = 6, this.color});
  final double value;
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    return ClipRRect(
      borderRadius: DdRadius.borderFull,
      child: SizedBox(
        height: height,
        child: LinearProgressIndicator(
          value: value.isNaN ? 0 : value.clamp(0.0, 1.0),
          minHeight: height,
          backgroundColor: c.surface3,
          color: color ?? c.primary,
        ),
      ),
    );
  }
}

/// `ct-kv` / `dd-dl`: key on the left in `textSecondary`, value on the
/// right, rows separated by `borderSubtle`.
class DdKvList extends StatelessWidget {
  const DdKvList({super.key, required this.rows, this.strongLast = false});
  final List<(String, String)> rows;
  final bool strongLast;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, (k, v)) in rows.indexed)
          Container(
            padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
            decoration: BoxDecoration(
              border: i == 0 ? null : Border(top: BorderSide(color: c.borderSubtle)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(k, style: t.body.copyWith(color: c.textSecondary))),
                const SizedBox(width: DdSpace.s12),
                Flexible(
                  flex: 2,
                  child: Text(
                    v.isEmpty ? '—' : v,
                    textAlign: TextAlign.end,
                    style: (strongLast && i == rows.length - 1 ? t.numericStrong : t.numeric)
                        .copyWith(color: v.isEmpty ? c.textTertiary : c.textPrimary),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// `stk-sum` / `pu-sum`: a `surface2` box (radius lg, padding 12/16).
class DdSummaryBox extends StatelessWidget {
  const DdSummaryBox({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s4),
      decoration: BoxDecoration(color: c.surface2, borderRadius: DdRadius.borderLg),
      child: child,
    );
  }
}

/// Square icon tile (`pu-ico`, dialog header tiles): `*Subtle` ground and
/// `*Text` icon of [tone].
class DdIconTile extends StatelessWidget {
  const DdIconTile(this.icon, {super.key, this.tone = DdTone.neutral, this.size = 32});
  final DdIconData icon;
  final DdTone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdToneColors tc = tone.colors(c);
    final bool neutral = tone == DdTone.neutral;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: neutral ? c.surface2 : tc.subtle,
        borderRadius: size >= 40 ? DdRadius.borderLg : DdRadius.borderMd,
      ),
      child: DdIcon(icon,
          size: size >= 40 ? DdSizesTokens.iconMd : DdSizesTokens.iconSm,
          color: neutral ? c.textSecondary : tc.text),
    );
  }
}

/// Initials of [name]: first letters of the first two words.
String ddInitials(String name) {
  final words = name
      .replaceAll(RegExp(r'[«»"“”]'), ' ')
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return '?';
  // Skip legal-form abbreviations (short all-caps words such as LLC).
  bool legalForm(String w) => w.length <= 4 && w == w.toUpperCase() && w != w.toLowerCase();
  final meaningful = words.where((w) => !legalForm(w)).toList();
  final src = meaningful.isEmpty ? words : meaningful;
  final first = src.first.characters.first;
  final second = src.length > 1 ? src[1].characters.first : '';
  return (first + second).toUpperCase();
}

/// Square avatar with initials (`dd-avatar--square`): `surface2`, radius md.
class DdInitialsAvatar extends StatelessWidget {
  const DdInitialsAvatar(this.name, {super.key, this.size = 32});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border.all(color: c.borderSubtle),
        borderRadius: size >= 48 ? DdRadius.borderLg : DdRadius.borderMd,
      ),
      child: Text(
        ddInitials(name),
        style: (size >= 48 ? t.heading3 : t.label).copyWith(color: c.textSecondary),
      ),
    );
  }
}

/// Product summary box (STK-07/16/17): avatar 40 `package`, name, sub line
/// and an optional trailing widget; tappable when [onTap] is set.
class DdProductBox extends StatelessWidget {
  const DdProductBox({super.key, required this.title, this.sub, this.trailing, this.onTap, this.placeholder = false});
  final String title;
  final String? sub;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Nothing picked yet: the title is a muted prompt.
  final bool placeholder;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final Widget body = Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border.all(color: c.borderDefault),
        borderRadius: DdRadius.borderLg,
      ),
      child: Row(children: [
        const DdIconTile(DdIcons.package, size: 40),
        const SizedBox(width: DdSpace.s12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: (placeholder ? t.body : t.bodyStrong)
                      .copyWith(color: placeholder ? c.textTertiary : c.textPrimary)),
              if (sub != null && sub!.isNotEmpty)
                Text(sub!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodySm.copyWith(color: c.textTertiary)),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: DdSpace.s12), trailing!],
      ]),
    );
    if (onTap == null) return body;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: DdRadius.borderLg,
        splashFactory: NoSplash.splashFactory,
        child: body,
      ),
    );
  }
}

/// Tab header row: optional `heading-3` title on the left, actions right.
class DdTabHeader extends StatelessWidget {
  const DdTabHeader({super.key, this.title, this.subtitle, this.actions = const []});
  final String? title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    return Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s16),
      child: Row(children: [
        Expanded(
          child: title == null
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title!, style: t.heading3.copyWith(color: c.textPrimary)),
                    if (subtitle != null)
                      Text(subtitle!, style: t.bodySm.copyWith(color: c.textSecondary)),
                  ],
                ),
        ),
        for (final (i, a) in actions.indexed) ...[
          if (i > 0) const SizedBox(width: DdSpace.s8),
          a,
        ],
      ]),
    );
  }
}

/// Section heading inside a card or a pane (`heading-3`).
class DdSectionTitle extends StatelessWidget {
  const DdSectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    return Row(children: [
      Expanded(child: Text(text, style: context.dd.type.heading3.copyWith(color: c.textPrimary))),
      ?trailing,
    ]);
  }
}

/// dd-chip look for a [ChoiceChip] (28 high, radius full, 13/18 w500, no
/// check mark; active `primarySubtle` / `primaryBorder` / `primaryText`).
/// [count] is a separate `Text` after the label so exact-label finders
/// still match the label.
ChoiceChip ddChoiceChip(
  BuildContext context, {
  Key? key,
  required String label,
  required bool selected,
  required ValueChanged<bool>? onSelected,
  String? count,
  DdIconData? icon,
}) {
  final DdColors c = context.dd.colors;
  final DdType t = context.dd.type;
  final Color fg = selected ? c.primaryText : c.textSecondary;
  return ChoiceChip(
    key: key,
    showCheckmark: false,
    selected: selected,
    onSelected: onSelected,
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s4),
    labelPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s6),
    backgroundColor: c.surface,
    selectedColor: c.primarySubtle,
    side: BorderSide(color: selected ? c.primaryBorder : c.borderDefault),
    shape: const StadiumBorder(),
    avatar: icon == null ? null : DdIcon(icon, size: DdSizesTokens.iconXs, color: fg),
    label: count == null
        ? Text(label, style: t.label.copyWith(color: fg))
        : Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: t.label.copyWith(color: fg)),
            const SizedBox(width: DdSpace.s6),
            Text(count, style: t.label.merge(t.numeric).copyWith(color: selected ? c.primaryText : c.textTertiary)),
          ]),
  );
}

/// dd-chip look for a [FilterChip] (same metrics as [ddChoiceChip]).
FilterChip ddFilterChip(
  BuildContext context, {
  Key? key,
  required Widget label,
  required bool selected,
  required ValueChanged<bool>? onSelected,
  DdIconData? icon,
}) {
  final DdColors c = context.dd.colors;
  final DdType t = context.dd.type;
  final Color fg = selected ? c.primaryText : c.textSecondary;
  return FilterChip(
    key: key,
    showCheckmark: false,
    selected: selected,
    onSelected: onSelected,
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s4),
    labelPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s6),
    backgroundColor: c.surface,
    selectedColor: c.primarySubtle,
    side: BorderSide(color: selected ? c.primaryBorder : c.borderDefault),
    shape: const StadiumBorder(),
    labelStyle: t.label.copyWith(color: fg),
    avatar: icon == null ? null : DdIcon(icon, size: DdSizesTokens.iconXs, color: fg),
    label: label,
  );
}

/// [FilledButton] style in `DdButtonVariant.danger` colours (keeps the
/// Material type for tests that find `FilledButton`).
ButtonStyle ddDangerFilledStyle(BuildContext context) {
  final DdColors c = context.dd.colors;
  return FilledButton.styleFrom(
    backgroundColor: c.danger,
    foregroundColor: c.onDanger,
    disabledBackgroundColor: c.surface3,
    disabledForegroundColor: c.textDisabled,
  );
}

/// [OutlinedButton] style in `DdButtonVariant.dangerSecondary` colours.
ButtonStyle ddDangerOutlinedStyle(BuildContext context) {
  final DdColors c = context.dd.colors;
  return OutlinedButton.styleFrom(
    foregroundColor: c.dangerText,
    side: BorderSide(color: c.dangerBorder),
  );
}

/// `dd-delta` percentage: rising cost is bad (`dangerText`, arrow up-right),
/// falling is good (`successText`, arrow down-right).
class DdCostDelta extends StatelessWidget {
  const DdCostDelta(this.text, {super.key, required this.up, this.flat = false});
  final String text;
  final bool up;
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final Color color = flat ? c.textTertiary : (up ? c.dangerText : c.successText);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (!flat) ...[
        DdIcon(up ? DdIcons.arrowUpRight : DdIcons.arrowDownRight, size: DdSizesTokens.iconXs, color: color),
        const SizedBox(width: DdSpace.s2),
      ],
      Text(text, style: context.dd.type.delta.copyWith(color: color)),
    ]);
  }
}

/// `stk-state`: a 6 px dot and a `body-sm` word.
class DdStateDot extends StatelessWidget {
  const DdStateDot(this.label, {super.key, this.tone = DdTone.success});
  final String label;
  final DdTone tone;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(color: tone.colors(c).text, shape: BoxShape.circle),
      ),
      const SizedBox(width: DdSpace.s6),
      Flexible(
        child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.dd.type.bodySm.copyWith(color: c.textSecondary)),
      ),
    ]);
  }
}

/// Dialog heading with an icon tile (STK-06/07/17, PUR-04/10/11 dialogs).
class DdDialogHeading extends StatelessWidget {
  const DdDialogHeading({super.key, required this.icon, required this.title, this.subtitle, this.tone = DdTone.primary});
  final DdIconData icon;
  final String title;
  final String? subtitle;
  final DdTone tone;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    return Row(children: [
      DdIconTile(icon, tone: tone, size: 40),
      const SizedBox(width: DdSpace.s12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: t.heading3.copyWith(color: c.textPrimary)),
            if (subtitle != null && subtitle!.isNotEmpty)
              Text(subtitle!, style: t.bodySm.copyWith(color: c.textTertiary)),
          ],
        ),
      ),
    ]);
  }
}

/// `dd-stat` KPI card with a Lucide icon: label + icon 16, value in `kpi`
/// (`kpiSm` when [compact]), a foot line, or a custom [child] for the value.
class DdKpiCard extends StatelessWidget {
  const DdKpiCard({
    super.key,
    required this.label,
    this.value,
    this.unit,
    this.icon,
    this.foot,
    this.child,
    this.onTap,
    this.compact = false,
  });
  final String label;
  final String? value;
  final String? unit;
  final DdIconData? icon;
  final String? foot;
  final Widget? child;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final TextStyle valueStyle = (compact ? t.kpiSm : t.kpi).copyWith(color: c.textPrimary);
    return DdCard(
      onTap: onTap,
      semanticLabel: onTap == null ? null : label,
      padding: compact
          ? const EdgeInsets.all(DdSpace.s12)
          : const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Text(label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: (compact ? t.caption : t.label).copyWith(
                      color: compact ? c.textTertiary : c.textSecondary)),
            ),
            if (icon != null && !compact) ...[
              const SizedBox(width: DdSpace.s8),
              DdIcon(icon!, size: DdSizesTokens.iconSm, color: c.textTertiary),
            ],
          ]),
          SizedBox(height: compact ? DdSpace.s4 : DdSpace.s8),
          child ??
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text.rich(
                  TextSpan(text: value ?? '', children: [
                    if (unit != null)
                      TextSpan(text: ' $unit', style: t.bodyStrong.copyWith(color: c.textSecondary)),
                  ]),
                  maxLines: 1,
                  style: valueStyle,
                ),
              ),
          if (foot != null) ...[
            const SizedBox(height: DdSpace.s4),
            Text(foot!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.caption.copyWith(color: c.textTertiary)),
          ],
        ],
      ),
    );
  }
}

/// KPI strip: equal-height cards in [columns] per row (by [flexes] when one
/// row), gap 16 (8 when compact).
class DdKpiStrip extends StatelessWidget {
  const DdKpiStrip({super.key, required this.cards, this.flexes, this.columns, this.gap = DdSpace.s16});
  final List<Widget> cards;
  final List<int>? flexes;
  final int? columns;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final int cols = columns ?? cards.length;
    final rows = <List<Widget>>[
      for (var i = 0; i < cards.length; i += cols) cards.sublist(i, (i + cols).clamp(0, cards.length)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (ri, row) in rows.indexed) ...[
          if (ri > 0) SizedBox(height: gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (j, card) in row.indexed) ...[
                  if (j > 0) SizedBox(width: gap),
                  Expanded(
                    flex: cols == cards.length && flexes != null ? flexes![j] : 10,
                    child: card,
                  ),
                ],
                for (var k = row.length; k < cols; k++) ...[
                  SizedBox(width: gap),
                  const Expanded(flex: 10, child: SizedBox()),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}
