// Dream UI page patterns shared by the CRM screens (customers, marketing,
// warranty): KPI strip, filter bar, tabs, list rows, hand-built table rows,
// kv / dl rows, inset boxes, timeline and in-card empty blocks. They mirror
// the `crm-*` / `srv-*` artboard classes (docs/phase0/canvas_src/.../crm,
// srv) and bundle.css (`dd-filterbar`, `dd-tabs`, `dd-list-item`, `dd-table`,
// `dd-dl`, `dd-timeline`). Presentation only: no data, no behaviour.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

import '../../core/design/design.dart';

const List<FontFeature> crmTabular = <FontFeature>[FontFeature.tabularFigures()];

bool crmIsPhone(BuildContext context) => MediaQuery.sizeOf(context).width < DdBreakpoints.tablet;

/// Prefix/suffix icon of an input field. InputDecorator forces a 48 px
/// minimum box on the icon slot; centring keeps the glyph at icon size
/// instead of stretching it to the slot.
class CrmFieldIcon extends StatelessWidget {
  const CrmFieldIcon(this.icon, {super.key});
  final DdIconData icon;

  @override
  Widget build(BuildContext context) =>
      Center(widthFactor: 1, heightFactor: 1, child: DdIcon(icon, size: DdSizesTokens.iconMd));
}

// ------------------------------------------------------------------ header

/// Page header (`dd-page-header`). On phones with [compactActions] the
/// (icon) actions stay on the title row instead of wrapping below it.
class CrmPageHeader extends StatelessWidget {
  const CrmPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const <Widget>[],
    this.compactActions = false,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final bool compactActions;

  @override
  Widget build(BuildContext context) {
    if (!(compactActions && crmIsPhone(context))) {
      // DdPageHeader gives the action Wrap a Flexible half of the row and
      // start-aligns it; pin the actions to the end edge like the artboards.
      return DdPageHeader(
        title: title,
        subtitle: subtitle,
        actions: crmIsPhone(context) || actions.isEmpty
            ? actions
            : [
                Align(
                  alignment: AlignmentDirectional.topEnd,
                  child: Wrap(
                    spacing: DdSpace.s8,
                    runSpacing: DdSpace.s8,
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: actions,
                  ),
                ),
              ],
      );
    }
    final dd = context.dd;
    final c = dd.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: dd.type.heading2.copyWith(color: c.textPrimary),
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: dd.type.bodySm.copyWith(color: c.textSecondary),
                ),
            ],
          ),
        ),
        for (final a in actions) ...[const SizedBox(width: DdSpace.s4), a],
      ],
    );
  }
}

// ------------------------------------------------------------------ avatar

/// `dd-avatar--neutral`: initials on `surface-3` (32 / 40 lg / 56 xl).
class CrmAvatar extends StatelessWidget {
  const CrmAvatar({super.key, required this.initials, this.size = 32, this.selected = false});
  final String initials;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final style = size >= 56
        ? dd.type.heading2
        : size >= 40
        ? dd.type.bodyStrong
        : dd.type.label;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: selected ? c.primarySubtle : c.surface3, shape: BoxShape.circle),
      child: Text(
        initials,
        maxLines: 1,
        style: style.copyWith(color: selected ? c.primaryText : c.textSecondary, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Square icon tile (`srv-thing__icon`, `dd-dialog__icon`): tone-tinted.
class CrmIconTile extends StatelessWidget {
  const CrmIconTile({super.key, required this.icon, this.tone = DdTone.neutral, this.size = 40, this.round = false});
  final DdIconData icon;
  final DdTone tone;
  final double size;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final tc = tone.colors(c);
    final neutral = tone == DdTone.neutral;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: neutral ? c.surface3 : tc.subtle,
        borderRadius: round ? null : DdRadius.borderMd,
        shape: round ? BoxShape.circle : BoxShape.rectangle,
      ),
      child: DdIcon(
        icon,
        size: size >= 48 ? DdSizesTokens.iconLg : DdSizesTokens.iconMd,
        color: neutral ? c.textSecondary : tc.text,
      ),
    );
  }
}

// ------------------------------------------------------------------ KPI strip

/// One cell of [CrmKpiStrip].
class CrmKpi {
  const CrmKpi({
    required this.label,
    required this.value,
    this.hint,
    this.hint2,
    this.valueColor,
    this.hintColor,
    this.onTap,
  });
  final String label;
  final String value;
  final String? hint;

  /// Second hint line (e.g. the credit limit under an overdue amount).
  final String? hint2;
  final Color? valueColor;
  final Color? hintColor;
  final VoidCallback? onTap;
}

/// `crm-kpistrip`: one framed container, equal cells split by `border-subtle`
/// rules. Columns follow the width unless [columns] is given.
class CrmKpiStrip extends StatelessWidget {
  const CrmKpiStrip({super.key, required this.cells, this.columns, this.dense, this.footnote});
  final List<CrmKpi> cells;
  final int? columns;

  /// Phone metrics (12/16 label, 16/24 value); null = by width (< 560).
  final bool? dense;

  /// A `danger-subtle` line under the cells (e.g. the overdue total).
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final t = dd.type;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final cols = columns ?? (w >= 960 ? cells.length : (w >= 560 ? (cells.length > 4 ? 3 : cells.length) : 2));
        final isDense = dense ?? w < 560;
        Widget cell(CrmKpi k) {
          final body = Padding(
            padding: isDense
                ? const EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s12)
                : const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  k.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (isDense
                      ? t.caption.copyWith(color: c.textTertiary)
                      : t.label.copyWith(color: c.textSecondary)),
                ),
                const SizedBox(height: DdSpace.s2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    k.value,
                    maxLines: 1,
                    style: (isDense ? t.posBodyStrong.copyWith(fontFeatures: crmTabular) : t.kpiSm).copyWith(
                      color: k.valueColor ?? c.textPrimary,
                    ),
                  ),
                ),
                if (k.hint != null)
                  Text(
                    k.hint!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.caption.copyWith(color: k.hintColor ?? c.textTertiary, fontWeight: FontWeight.w400),
                  ),
                if (k.hint2 != null)
                  Text(
                    k.hint2!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400),
                  ),
              ],
            ),
          );
          if (k.onTap == null) return body;
          return InkWell(onTap: k.onTap, child: body);
        }

        final rows = <Widget>[];
        for (var r = 0; r < cells.length; r += cols) {
          if (r > 0) rows.add(Divider(height: 1, thickness: 1, color: c.borderSubtle));
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = r; i < r + cols; i++) ...[
                    if (i > r) VerticalDivider(width: 1, thickness: 1, color: c.borderSubtle),
                    Expanded(child: i < cells.length ? cell(cells[i]) : const SizedBox()),
                  ],
                ],
              ),
            ),
          );
        }
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: DdRadius.borderLg,
            border: Border.all(color: c.borderDefault),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...rows,
                if (footnote != null)
                  Container(
                    color: c.dangerSubtle,
                    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s4),
                    child: Text(footnote!, style: t.caption.copyWith(color: c.dangerText)),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------------ list card

/// The list card of a `dd-content--fill` page: `surface`, `border-default`,
/// radius lg, no padding; [child] is clipped to the frame.
class CrmListCard extends StatelessWidget {
  const CrmListCard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DdRadius.borderLg,
        border: Border.all(color: c.borderDefault),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

/// `dd-filterbar`: search, chips, summary and actions above a list.
class CrmFilterBar extends StatelessWidget {
  const CrmFilterBar({super.key, required this.children, this.summary, this.trailing = const <Widget>[]});
  final List<Widget> children;
  final String? summary;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.borderSubtle)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: DdSpace.s8,
              runSpacing: DdSpace.s8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ...children,
                if (summary != null) Text(summary!, style: dd.type.bodySm.copyWith(color: c.textTertiary)),
              ],
            ),
          ),
          for (final w in trailing) ...[const SizedBox(width: DdSpace.s4), w],
        ],
      ),
    );
  }
}

/// Fixed-width search slot of a filter bar (`dd-filterbar__search`).
class CrmSearchSlot extends StatelessWidget {
  const CrmSearchSlot({super.key, required this.child, this.width = 280});
  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) =>
        SizedBox(width: box.maxWidth.isFinite && box.maxWidth < width + 120 ? box.maxWidth : width, child: child),
  );
}

// ------------------------------------------------------------------ tabs

class CrmTab<T> {
  const CrmTab(this.value, this.label, {this.count, this.tooltip});
  final T value;
  final String label;
  final int? count;
  final String? tooltip;
}

/// `dd-tabs`: start-aligned 40px tabs, 2px primary underline on the active
/// one, counts as a `text-tertiary` span of the same Text (finders match
/// «Должники 1»). Scrolls horizontally when it does not fit.
class CrmTabs<T> extends StatelessWidget {
  const CrmTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    this.padding = const EdgeInsets.symmetric(horizontal: DdSpace.s8),
    this.border = true,
    this.wrap = false,
  });

  final List<CrmTab<T>> tabs;
  final T selected;
  final ValueChanged<T> onSelected;
  final EdgeInsetsGeometry padding;
  final bool border;

  /// Wrap onto a second row instead of scrolling (narrow panes used with a
  /// mouse, which cannot scroll a horizontal strip).
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    Widget tab(CrmTab<T> tb) {
      final active = tb.value == selected;
      Widget w = InkWell(
        onTap: () => onSelected(tb.value),
        child: Container(
          height: DdSizesTokens.rowHeader,
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: active ? c.primary : Colors.transparent, width: 2)),
          ),
          // widthFactor keeps the tab label-wide inside a Wrap
          child: Align(
            widthFactor: 1,
            child: Text.rich(
              TextSpan(
                text: tb.label,
                children: [
                  if (tb.count != null)
                    TextSpan(
                      text: ' ${tb.count}',
                      style: dd.type.caption.copyWith(
                        color: active ? c.primaryText : c.textTertiary,
                        fontFeatures: crmTabular,
                      ),
                    ),
                ],
              ),
              maxLines: 1,
              style: dd.type.label.copyWith(color: active ? c.textPrimary : c.textSecondary),
            ),
          ),
        ),
      );
      if (tb.tooltip != null) w = Tooltip(message: tb.tooltip, child: w);
      return Semantics(selected: active, button: true, child: w);
    }

    return Container(
      decoration: border
          ? BoxDecoration(
              border: Border(bottom: BorderSide(color: c.borderSubtle)),
            )
          : null,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: wrap
            ? Padding(
                padding: padding,
                child: Wrap(spacing: DdSpace.s4, children: [for (final tb in tabs) tab(tb)]),
              )
            // `dd-tabs` scrolls sideways (overflow-x:auto); a mouse can drag it.
            : ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: padding,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < tabs.length; i++) ...[
                        if (i > 0) const SizedBox(width: DdSpace.s4),
                        tab(tabs[i]),
                      ],
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

/// `dd-chip-rail`: horizontally scrolling chips (phones).
class CrmChipRail extends StatelessWidget {
  const CrmChipRail({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: DdSpace.s16),
  });
  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: DdSizesTokens.controlLg,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: padding,
      itemCount: children.length,
      separatorBuilder: (_, _) => const SizedBox(width: DdSpace.s8),
      itemBuilder: (_, i) => Center(child: children[i]),
    ),
  );
}

// ------------------------------------------------------------------ rows

/// `dd-list-item`: leading, title + meta lines, trailing; `primary-subtle`
/// when selected; `border-subtle` divider below unless [last].
class CrmRow extends StatelessWidget {
  const CrmRow({
    super.key,
    this.leading,
    required this.title,
    this.meta = const <String>[],
    this.metaWidget,
    this.trailing,
    this.selected = false,
    this.onTap,
    this.divider = true,
    this.minHeight = DdSizesTokens.rowPos,
    this.padding = const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
    this.crossAxisAlignment = CrossAxisAlignment.center,
  });

  final Widget? leading;
  final Widget title;
  final List<String> meta;
  final Widget? metaWidget;
  final Widget? trailing;
  final bool selected;
  final VoidCallback? onTap;
  final bool divider;
  final double minHeight;
  final EdgeInsetsGeometry padding;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final metaStyle = dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400);
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Padding(
        padding: padding,
        child: Row(
          crossAxisAlignment: crossAxisAlignment,
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: DdSpace.s12)],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DefaultTextStyle.merge(
                    style: dd.type.bodyStrong.copyWith(color: c.textPrimary),
                    child: title,
                  ),
                  for (final m in meta)
                    if (m.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: DdSpace.s2),
                        child: Text(m, maxLines: 1, overflow: TextOverflow.ellipsis, style: metaStyle),
                      ),
                  if (metaWidget != null)
                    Padding(
                      padding: const EdgeInsets.only(top: DdSpace.s4),
                      child: metaWidget!,
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: DdSpace.s12), trailing!],
          ],
        ),
      ),
    );
    return Material(
      color: selected ? c.primarySubtle : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: divider
              ? BoxDecoration(
                  border: Border(bottom: BorderSide(color: c.borderSubtle)),
                )
              : null,
          child: content,
        ),
      ),
    );
  }
}

/// A column of a hand-built table ([CrmTableHead] / [CrmTableRow]).
class CrmCol {
  const CrmCol(this.label, {this.flex = 1, this.width, this.numeric = false});
  final String label;
  final int flex;
  final double? width;
  final bool numeric;
}

Widget _cellBox(CrmCol col, int i, int n, Widget child) {
  final box = Padding(
    padding: EdgeInsetsDirectional.only(
      start: i == 0 ? DdSpace.s16 : DdSpace.s12,
      end: i == n - 1 ? DdSpace.s16 : DdSpace.s12,
    ),
    child: Align(
      alignment: col.numeric ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: child,
    ),
  );
  return col.width != null ? SizedBox(width: col.width, child: box) : Expanded(flex: col.flex, child: box);
}

/// `dd-table` header: 40px, `surface-2`, 12/16 w600 `text-secondary`.
class CrmTableHead extends StatelessWidget {
  const CrmTableHead({super.key, required this.cols});
  final List<CrmCol> cols;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Container(
      height: DdSizesTokens.rowHeader,
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border(bottom: BorderSide(color: c.borderSubtle)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < cols.length; i++)
            _cellBox(
              cols[i],
              i,
              cols.length,
              Text(
                cols[i].label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: dd.type.tableHead.copyWith(color: c.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}

/// `dd-table` body row: 44px min (desktop), cells aligned with [CrmTableHead].
class CrmTableRow extends StatelessWidget {
  const CrmTableRow({
    super.key,
    required this.cols,
    required this.cells,
    this.onTap,
    this.selected = false,
    this.divider = true,
    this.minHeight,
    this.muted = false,
  });
  final List<CrmCol> cols;
  final List<Widget> cells;
  final VoidCallback? onTap;
  final bool selected;
  final bool divider;
  final double? minHeight;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Material(
      color: selected ? c.primarySubtle : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: minHeight ?? dd.sizes.row),
          padding: const EdgeInsets.symmetric(vertical: DdSpace.s6),
          decoration: divider
              ? BoxDecoration(
                  border: Border(bottom: BorderSide(color: c.borderSubtle)),
                )
              : null,
          child: DefaultTextStyle.merge(
            style: dd.type.body.copyWith(color: muted ? c.textTertiary : c.textPrimary),
            child: Row(children: [for (var i = 0; i < cols.length; i++) _cellBox(cols[i], i, cols.length, cells[i])]),
          ),
        ),
      ),
    );
  }
}

/// Primary cell text with an optional `dd-table__sub` line.
class CrmCellText extends StatelessWidget {
  const CrmCellText(
    this.text, {
    super.key,
    this.sub,
    this.strong = false,
    this.numeric = false,
    this.style,
    this.subColor,
  });
  final String text;
  final String? sub;
  final bool strong;
  final bool numeric;
  final TextStyle? style;
  final Color? subColor;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final base = numeric
        ? (strong ? dd.type.numericStrong : dd.type.numeric)
        : (strong ? dd.type.bodyStrong : dd.type.body);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: numeric ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: base.copyWith(color: c.textPrimary).merge(style),
        ),
        if (sub != null && sub!.isNotEmpty)
          Text(
            sub!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: dd.type.caption.copyWith(color: subColor ?? c.textTertiary, fontWeight: FontWeight.w400),
          ),
      ],
    );
  }
}

/// «—» for an absent value (`text-tertiary`).
class CrmDash extends StatelessWidget {
  const CrmDash({super.key});
  @override
  Widget build(BuildContext context) =>
      Text('—', style: context.dd.type.body.copyWith(color: context.dd.colors.textTertiary));
}

// ------------------------------------------------------------------ kv / dl

/// `crm-kv`: label left (`text-secondary`), value right (tabular).
class CrmKv extends StatelessWidget {
  const CrmKv({
    super.key,
    required this.label,
    required this.value,
    this.total = false,
    this.valueColor,
    this.valueKey,
  });
  final String label;
  final String value;
  final bool total;
  final Color? valueColor;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final row = Padding(
      padding: EdgeInsets.only(top: total ? DdSpace.s8 : DdSpace.s2, bottom: DdSpace.s2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: (total ? dd.type.bodyStrong : dd.type.body).copyWith(
                color: total ? c.textPrimary : c.textSecondary,
                fontWeight: total ? FontWeight.w600 : null,
              ),
            ),
          ),
          const SizedBox(width: DdSpace.s12),
          Text(
            value,
            key: valueKey,
            textAlign: TextAlign.end,
            style: (total ? dd.type.numericStrong : dd.type.numeric).copyWith(color: valueColor ?? c.textPrimary),
          ),
        ],
      ),
    );
    if (!total) return row;
    return Container(
      margin: const EdgeInsets.only(top: DdSpace.s4),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.borderSubtle)),
      ),
      child: row,
    );
  }
}

/// `dd-dl`: term column 140 (13/18 `text-tertiary`), description 14/20.
/// Stacks the term above the description below 360px.
class CrmDl extends StatelessWidget {
  const CrmDl({super.key, required this.rows, this.termWidth = 140});
  final List<(String, Widget)> rows;
  final double termWidth;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final termStyle = dd.type.bodySm.copyWith(color: c.textTertiary);
    return LayoutBuilder(
      builder: (context, box) {
        final stack = box.maxWidth < 360;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (term, desc) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: DdSpace.s4),
                child: DefaultTextStyle.merge(
                  style: dd.type.body.copyWith(color: c.textPrimary),
                  child: stack
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(term, style: termStyle),
                            desc,
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: termWidth,
                              child: Padding(
                                padding: const EdgeInsets.only(top: 1),
                                child: Text(term, style: termStyle),
                              ),
                            ),
                            const SizedBox(width: DdSpace.s12),
                            Expanded(child: desc),
                          ],
                        ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// `crm-after-balance` / `srv-inset`: `surface-2` (or a tone's subtle fill),
/// `border-subtle`, radius md, padding 12/16.
class CrmInset extends StatelessWidget {
  const CrmInset({
    super.key,
    required this.child,
    this.tone,
    this.padding,
    this.radius = DdRadius.borderMd,
    this.dashed = false,
  });
  final Widget child;
  final DdTone? tone;
  final EdgeInsetsGeometry? padding;
  final BorderRadius radius;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final tc = tone?.colors(c);
    return Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
      decoration: BoxDecoration(
        color: tc?.subtle ?? c.surface2,
        borderRadius: radius,
        border: Border.all(color: tc?.border ?? c.borderSubtle),
      ),
      child: child,
    );
  }
}

/// `dd-section-title` (15/22 w600) with an optional trailing widget.
class CrmSectionTitle extends StatelessWidget {
  const CrmSectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(text, style: dd.type.heading3.copyWith(color: dd.colors.textPrimary)),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// `crm-form-section`: top rule, then a `heading-3` head.
class CrmFormSection extends StatelessWidget {
  const CrmFormSection({super.key, required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Container(
      padding: const EdgeInsets.only(top: DdSpace.s16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.borderSubtle)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CrmSectionTitle(title),
          const SizedBox(height: DdSpace.s12),
          child,
        ],
      ),
    );
  }
}

/// Field label above a control (`dd-field__label`: 13/18 w500).
class CrmFieldLabel extends StatelessWidget {
  const CrmFieldLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: DdSpace.s6),
    child: Text(text, style: context.dd.type.label.copyWith(color: context.dd.colors.textPrimary)),
  );
}

// ------------------------------------------------------------------ empty

/// `crm-empty`: icon disc, title, message, actions. [left] = the
/// `crm-empty--left` variant used for «no results» inside list cards.
class CrmEmpty extends StatelessWidget {
  const CrmEmpty({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actions = const <Widget>[],
    this.left = false,
  });

  final DdIconData icon;
  final String title;
  final String? message;
  final List<Widget> actions;
  final bool left;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final align = left ? CrossAxisAlignment.start : CrossAxisAlignment.center;
    final textAlign = left ? TextAlign.start : TextAlign.center;
    return Padding(
      padding: left
          ? const EdgeInsets.all(DdSpace.s32)
          : const EdgeInsets.symmetric(horizontal: DdSpace.s24, vertical: DdSpace.s48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: align,
        children: [
          Container(
            width: DdSizesTokens.avatarXl,
            height: DdSizesTokens.avatarXl,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.surface2, shape: BoxShape.circle),
            child: DdIcon(icon, size: DdSizesTokens.iconLg, color: c.textTertiary),
          ),
          const SizedBox(height: DdSpace.s12),
          Text(
            title,
            textAlign: textAlign,
            style: dd.type.heading2.copyWith(color: c.textPrimary),
          ),
          if (message != null && message!.isNotEmpty) ...[
            const SizedBox(height: DdSpace.s4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 432),
              child: Text(
                message!,
                textAlign: textAlign,
                style: dd.type.body.copyWith(color: c.textSecondary),
              ),
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: DdSpace.s16),
            Wrap(
              spacing: DdSpace.s8,
              runSpacing: DdSpace.s8,
              alignment: left ? WrapAlignment.start : WrapAlignment.center,
              children: actions,
            ),
          ],
        ],
      ),
    );
  }
}

/// Skeleton rows for a loading list (`dd-skeleton`).
class CrmSkeletonList extends StatelessWidget {
  const CrmSkeletonList({super.key, this.rows = 6});
  final int rows;

  @override
  Widget build(BuildContext context) => ListView.builder(
    physics: const NeverScrollableScrollPhysics(),
    itemCount: rows,
    itemBuilder: (_, _) => const Padding(
      padding: EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
      child: Row(
        children: [
          DdSkeleton.circle(),
          SizedBox(width: DdSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DdSkeleton.text(width: 180),
                SizedBox(height: DdSpace.s6),
                DdSkeleton.text(width: 120),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

// ------------------------------------------------------------------ menu

/// «⋯» row / header menu (`more-horizontal`, `DdIconButton` look).
class CrmMoreMenu<T> extends StatelessWidget {
  const CrmMoreMenu({
    super.key,
    required this.tooltip,
    required this.itemBuilder,
    required this.onSelected,
    this.small = true,
  });
  final String tooltip;
  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T> onSelected;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final box = small ? DdSizesTokens.controlSm : DdSizesTokens.controlMd;
    return PopupMenuButton<T>(
      tooltip: tooltip,
      onSelected: onSelected,
      itemBuilder: itemBuilder,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 180),
      style: IconButton.styleFrom(
        minimumSize: Size.square(box),
        fixedSize: Size.square(box),
        shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderSm),
      ),
      icon: DdIcon(
        DdIcons.moreHorizontal,
        size: small ? DdSizesTokens.iconSm : DdSizesTokens.iconMd,
        color: c.textSecondary,
      ),
    );
  }
}

/// Menu entry with a leading icon (`dd-menu__item`, `--danger`).
class CrmMenuEntry extends StatelessWidget {
  const CrmMenuEntry({super.key, required this.icon, required this.label, this.danger = false});
  final DdIconData icon;
  final String label;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final color = danger ? c.dangerText : c.textPrimary;
    return Row(
      children: [
        DdIcon(icon, size: DdSizesTokens.iconSm, color: danger ? c.dangerText : c.textSecondary),
        const SizedBox(width: DdSpace.s8),
        Flexible(
          child: Text(label, style: dd.type.body.copyWith(color: color)),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ timeline

class CrmTimelineItem {
  const CrmTimelineItem({required this.title, required this.time, this.body, this.tone = DdTone.info});
  final String title;
  final String time;
  final String? body;
  final DdTone tone;
}

/// `dd-timeline`: 8px tone dot + 1px rule, title, time, optional body.
class CrmTimeline extends StatelessWidget {
  const CrmTimeline({super.key, required this.items});
  final List<CrmTimelineItem> items;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 16,
                  child: Column(
                    children: [
                      const SizedBox(height: 6),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: items[i].tone == DdTone.neutral ? c.textTertiary : items[i].tone.colors(c).fill,
                          shape: BoxShape.circle,
                        ),
                      ),
                      if (i < items.length - 1) Expanded(child: Container(width: 1, color: c.borderSubtle)),
                    ],
                  ),
                ),
                const SizedBox(width: DdSpace.s8),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: i < items.length - 1 ? DdSpace.s16 : 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(items[i].title, style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
                        Text(
                          items[i].time,
                          style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400),
                        ),
                        if (items[i].body != null)
                          Padding(
                            padding: const EdgeInsets.only(top: DdSpace.s2),
                            child: Text(items[i].body!, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ------------------------------------------------------------------ misc

/// Thin progress bar (`crm-mini`, radius full).
class CrmBar extends StatelessWidget {
  const CrmBar({super.key, required this.value, this.height = 4, this.color, this.width});
  final double value;
  final double height;
  final Color? color;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final bar = ClipRRect(
      borderRadius: DdRadius.borderFull,
      child: LinearProgressIndicator(
        value: value.clamp(0, 1),
        minHeight: height,
        backgroundColor: c.surface3,
        color: color ?? c.primary,
      ),
    );
    return width == null ? bar : SizedBox(width: width, child: bar);
  }
}

/// Inline icon + text (facts, meta lines).
class CrmIconText extends StatelessWidget {
  const CrmIconText({super.key, required this.icon, required this.text, this.color, this.style, this.iconSize});
  final DdIconData icon;
  final String text;
  final Color? color;
  final TextStyle? style;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final s = (style ?? dd.type.bodySm).copyWith(color: color ?? c.textSecondary);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DdIcon(icon, size: iconSize ?? DdSizesTokens.iconXs, color: color ?? c.textTertiary),
        const SizedBox(width: DdSpace.s4),
        Flexible(
          child: Text(text, style: s, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ dialogs

/// Body of a form dialog opened with `showFormDialog` (which draws the title
/// and the close button): scrolling `dd-dialog__body` (gap [gap]) and a
/// `dd-dialog__footer` with the buttons right-aligned, secondary first.
class CrmDialogBody extends StatelessWidget {
  const CrmDialogBody({super.key, required this.children, this.footer = const <Widget>[], this.gap = DdSpace.s16});
  final List<Widget> children;
  final List<Widget> footer;
  final double gap;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Flexible(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s24, footer.isEmpty ? DdSpace.s24 : DdSpace.s8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: gap), children[i]],
            ],
          ),
        ),
      ),
      if (footer.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s12, DdSpace.s24, DdSpace.s20),
          // OverflowBar stacks the buttons instead of overflowing at 360px.
          child: OverflowBar(
            alignment: MainAxisAlignment.end,
            spacing: DdSpace.s8,
            overflowSpacing: DdSpace.s8,
            overflowAlignment: OverflowBarAlignment.end,
            children: footer,
          ),
        ),
    ],
  );
}

/// Busy spinner sized for a button icon slot.
class CrmSpinner extends StatelessWidget {
  const CrmSpinner({super.key});
  @override
  Widget build(BuildContext context) =>
      const SizedBox.square(dimension: DdSizesTokens.iconSm, child: CircularProgressIndicator(strokeWidth: 2));
}

/// Checkbox with a tappable label (replaces CheckboxListTile in dialogs).
class CrmCheckRow extends StatelessWidget {
  const CrmCheckRow({super.key, required this.value, required this.onChanged, required this.label, this.hint});
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String label;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final enabled = onChanged != null;
    return InkWell(
      borderRadius: DdRadius.borderSm,
      onTap: enabled ? () => onChanged!(!value) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: DdSpace.s4),
        child: Row(
          crossAxisAlignment: hint == null ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            Checkbox(value: value, onChanged: enabled ? (v) => onChanged!(v ?? false) : null),
            const SizedBox(width: DdSpace.s4),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(top: hint == null ? 0 : DdSpace.s8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: dd.type.bodyStrong.copyWith(color: enabled ? c.textPrimary : c.textDisabled)),
                    if (hint != null) Text(hint!, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
