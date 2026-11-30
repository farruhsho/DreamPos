import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../theme/dd_theme.dart';
import '../tokens/dd_tokens.g.dart';

/// One column of a [DdDataTable].
@immutable
class DdColumn<T> {
  const DdColumn({
    required this.label,
    this.text,
    this.cell,
    this.numeric = false,
    this.flex = 1,
    this.width,
    this.color,
  }) : assert(text != null || cell != null, 'Give text or cell');

  /// Header text; units go here («Цена, сум»).
  final String label;

  /// Plain text of a cell; `null` or empty shows the empty mark («—»).
  final String? Function(T row)? text;

  /// Custom cell widget (takes precedence over [text]).
  final Widget Function(BuildContext context, T row)? cell;

  /// Right-aligned, tabular figures.
  final bool numeric;
  final int flex;

  /// Fixed width instead of [flex].
  final double? width;

  /// Text colour of a [text] cell by meaning, chosen by the caller (UI §4.3:
  /// colour follows meaning, not sign; a receipt discount «−250 000» stays
  /// `text-primary`). E.g. `(c, row) => row.isRefund ? c.moneyNegative : null`.
  /// `null` (or a `null` result) is `text-primary`.
  final Color? Function(DdColors colors, T row)? color;
}

/// Simple data table (UI §7.6, SYS-40): header 40 on `surface-2`
/// (`table-head`, `text-secondary`), rows 44 desktop / 56 pos with
/// `border-subtle` dividers, no zebra. Numbers right-aligned with tabular
/// figures; empty cells show [emptyMark] in `text-tertiary`.
///
/// Not scrollable itself: put it in a scroll view. Sorting, selection
/// checkboxes and paging are later steps.
class DdDataTable<T> extends StatelessWidget {
  const DdDataTable({
    super.key,
    required this.columns,
    required this.rows,
    this.onRowTap,
    this.isSelected,
    this.empty,
    this.emptyMark = '—',
    this.rowHeight,
    this.inCard = false,
    this.semanticLabel,
  });

  final List<DdColumn<T>> columns;
  final List<T> rows;
  final ValueChanged<T>? onRowTap;

  /// Selected rows get `primary-subtle`.
  final bool Function(T row)? isSelected;

  /// Shown inside the frame when [rows] is empty (a `DdEmptyState`).
  final Widget? empty;

  /// Empty-cell mark, «—» by default.
  final String emptyMark;

  /// `null` follows the density (44 / 56).
  final double? rowHeight;

  /// Inside a card: no own border or radius.
  final bool inCard;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    final DdType t = dd.type;
    final double rowH = rowHeight ?? dd.sizes.row;
    final TextStyle bodyStyle = rowH >= DdSizesTokens.rowPos
        ? t.posBody
        : t.body;

    Widget cellBox(DdColumn<T> col, int index, Widget child) {
      final EdgeInsetsDirectional pad = EdgeInsetsDirectional.only(
        start: index == 0 ? DdSpace.s16 : DdSpace.s12,
        end: index == columns.length - 1 ? DdSpace.s16 : DdSpace.s12,
      );
      final Widget box = Padding(
        padding: pad,
        child: Align(
          alignment: col.numeric
              ? AlignmentDirectional.centerEnd
              : AlignmentDirectional.centerStart,
          child: child,
        ),
      );
      return col.width != null
          ? SizedBox(width: col.width, child: box)
          : Expanded(flex: col.flex, child: box);
    }

    final Widget header = Semantics(
      role: SemanticsRole.row,
      container: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: DdSizesTokens.rowHeader),
        color: c.surface2,
        child: Row(
          children: <Widget>[
            for (int i = 0; i < columns.length; i++)
              cellBox(
                columns[i],
                i,
                Semantics(
                  role: SemanticsRole.columnHeader,
                  container: true,
                  child: Text(
                    columns[i].label,
                    textAlign: columns[i].numeric
                        ? TextAlign.end
                        : TextAlign.start,
                    style: t.tableHead.copyWith(color: c.textSecondary),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    Widget dataRow(BuildContext context, T row) {
      final bool selected = isSelected?.call(row) ?? false;
      Widget content = Container(
        constraints: BoxConstraints(minHeight: rowH),
        decoration: BoxDecoration(
          color: selected ? c.primarySubtle : null,
          border: Border(top: BorderSide(color: c.borderSubtle)),
        ),
        child: Row(
          children: <Widget>[
            for (int i = 0; i < columns.length; i++)
              cellBox(
                columns[i],
                i,
                Semantics(
                  role: SemanticsRole.cell,
                  container: true,
                  child: _cell(context, columns[i], row, bodyStyle, c, t),
                ),
              ),
          ],
        ),
      );
      if (onRowTap != null) {
        content = InkWell(
          onTap: () => onRowTap!(row),
          hoverColor: selected ? c.primarySubtleHover : c.surface3,
          splashFactory: NoSplash.splashFactory,
          child: content,
        );
      }
      return Semantics(
        role: SemanticsRole.row,
        container: true,
        selected: isSelected == null ? null : selected,
        child: content,
      );
    }

    final Widget body = rows.isEmpty && empty != null
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              ExcludeSemantics(child: header),
              empty!,
            ],
          )
        : Semantics(
            role: SemanticsRole.table,
            container: true,
            explicitChildNodes: true,
            label: semanticLabel,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                header,
                for (final T row in rows)
                  Builder(builder: (ctx) => dataRow(ctx, row)),
              ],
            ),
          );

    return Material(
      color: c.surface,
      shape: inCard
          ? null
          : RoundedRectangleBorder(
              borderRadius: DdRadius.borderLg,
              side: BorderSide(color: c.borderDefault),
            ),
      clipBehavior: inCard ? Clip.none : Clip.antiAlias,
      child: body,
    );
  }

  Widget _cell(
    BuildContext context,
    DdColumn<T> col,
    T row,
    TextStyle bodyStyle,
    DdColors c,
    DdType t,
  ) {
    if (col.cell != null) return col.cell!(context, row);
    final String? v = col.text!(row);
    if (v == null || v.isEmpty) {
      return Text(emptyMark, style: bodyStyle.copyWith(color: c.textTertiary));
    }
    final TextStyle s = col.numeric
        ? bodyStyle
              .merge(t.numeric)
              .copyWith(fontSize: bodyStyle.fontSize, height: bodyStyle.height)
        : bodyStyle;
    return Text(
      v,
      textAlign: col.numeric ? TextAlign.end : TextAlign.start,
      style: s.copyWith(color: col.color?.call(c, row) ?? c.textPrimary),
    );
  }
}
