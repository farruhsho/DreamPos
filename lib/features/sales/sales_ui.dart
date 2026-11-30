// Small Dream UI building blocks shared by the receipts / returns screens:
// buttons with Lucide icons on the Material button types (so finders keep
// working), key/value rows, icon discs and table cells.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

import '../../core/design/design.dart';

/// Visual role of a [SalesButton] (mirrors [DdButtonVariant]).
enum SalesButtonVariant { primary, secondary, ghost, dangerSecondary }

/// Dream UI button that takes a Lucide [DdIconData]. Built on the plain
/// [FilledButton] / [OutlinedButton] / [TextButton] constructors, so
/// `find.widgetWithText(OutlinedButton, …)` style finders match.
class SalesButton extends StatelessWidget {
  const SalesButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = SalesButtonVariant.secondary,
    this.size,
    this.loading = false,
    this.block = false,
    this.autofocus = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final DdIconData? icon;
  final SalesButtonVariant variant;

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
      SalesButtonVariant.primary => FilledButton(
        onPressed: press,
        autofocus: autofocus,
        style: FilledButton.styleFrom(minimumSize: min, padding: pad, shape: shape, textStyle: ts, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        child: child,
      ),
      SalesButtonVariant.secondary => OutlinedButton(
        onPressed: press,
        autofocus: autofocus,
        style: OutlinedButton.styleFrom(minimumSize: min, padding: pad, shape: shape, textStyle: ts, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        child: child,
      ),
      SalesButtonVariant.ghost => TextButton(
        onPressed: press,
        autofocus: autofocus,
        style: TextButton.styleFrom(minimumSize: min, padding: pad, shape: shape, textStyle: ts, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        child: child,
      ),
      SalesButtonVariant.dangerSecondary => OutlinedButton(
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
class SalesIconDisc extends StatelessWidget {
  const SalesIconDisc({super.key, required this.icon, this.tone = DdTone.primary, this.size = DdSizesTokens.avatarLg});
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

/// Key/value line (`ps-kv`): label in text-secondary, value right-aligned
/// with tabular figures. [total] draws the bold total row with a top rule.
class SalesKv extends StatelessWidget {
  const SalesKv(this.label, this.value, {super.key, this.color, this.strong = false, this.total = false});
  final String label;
  final String value;
  final Color? color;
  final bool strong;
  final bool total;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final bool bold = strong || total;
    final Widget row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: (bold ? t.bodyStrong : t.body).copyWith(color: bold ? c.textPrimary : c.textSecondary)),
        ),
        const SizedBox(width: DdSpace.s12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: (bold ? t.numericStrong : t.numeric).copyWith(color: color ?? c.textPrimary),
          ),
        ),
      ],
    );
    if (!total) {
      return Padding(padding: const EdgeInsets.symmetric(vertical: DdSpace.s2), child: row);
    }
    return Container(
      margin: const EdgeInsets.only(top: DdSpace.s6),
      padding: const EdgeInsets.only(top: DdSpace.s8),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderDefault))),
      child: row,
    );
  }
}

/// Section label above a block («Позиции · 3»).
class SalesSectionLabel extends StatelessWidget {
  const SalesSectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final Widget label = Text(text, style: context.dd.type.label.copyWith(color: c.textSecondary));
    if (trailing == null) return label;
    return Row(children: [Expanded(child: label), trailing!]);
  }
}

/// One table column: width (or flex) and alignment.
class SalesCol {
  const SalesCol({this.width, this.flex = 1, this.numeric = false});
  final double? width;
  final int flex;
  final bool numeric;
}

/// Lays out [cells] in [cols] (fixed widths or flex), with the outer
/// padding of a `dd-table` row.
class SalesTableLine extends StatelessWidget {
  const SalesTableLine({super.key, required this.cols, required this.cells});
  final List<SalesCol> cols;
  final List<Widget> cells;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (var i = 0; i < cols.length; i++) ...[
          if (i > 0) const SizedBox(width: DdSpace.s12),
          if (cols[i].width != null)
            SizedBox(
              width: cols[i].width,
              child: Align(alignment: cols[i].numeric ? Alignment.centerRight : Alignment.centerLeft, child: cells[i]),
            )
          else
            Expanded(
              flex: cols[i].flex,
              child: Align(alignment: cols[i].numeric ? Alignment.centerRight : Alignment.centerLeft, child: cells[i]),
            ),
        ],
      ],
    ),
  );
}

/// Table header row (`dd-table thead`): 40 high, `surface-2`, bottom rule.
class SalesTableHeader extends StatelessWidget {
  const SalesTableHeader({super.key, required this.cols, required this.labels});
  final List<SalesCol> cols;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final TextStyle st = context.dd.type.tableHead.copyWith(color: c.textSecondary);
    return Container(
      height: DdSizesTokens.rowHeader,
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border(bottom: BorderSide(color: c.borderDefault)),
      ),
      child: SalesTableLine(
        cols: cols,
        cells: [
          for (var i = 0; i < labels.length; i++)
            Text(
              labels[i],
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: cols[i].numeric ? TextAlign.right : TextAlign.left,
              style: st,
            ),
        ],
      ),
    );
  }
}

/// Clickable table / list row: hover `surface-3`, selected `primary-subtle`,
/// bottom `border-subtle`.
class SalesRow extends StatefulWidget {
  const SalesRow({super.key, required this.child, required this.onTap, this.selected = false, this.minHeight = 56});
  final Widget child;
  final VoidCallback onTap;
  final bool selected;
  final double minHeight;

  @override
  State<SalesRow> createState() => _SalesRowState();
}

class _SalesRowState extends State<SalesRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final Color bg = widget.selected
        ? c.primarySubtle
        : _hover
        ? c.surface3
        : c.surface;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        color: bg,
        child: InkWell(
          onTap: widget.onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: widget.minHeight),
            padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Primary + secondary line of a table cell (`dd-table__sub`).
class SalesCellText extends StatelessWidget {
  const SalesCellText(this.main, {super.key, this.sub, this.mainStyle, this.numeric = false, this.maxSubLines = 1});
  final String main;
  final String? sub;
  final TextStyle? mainStyle;
  final bool numeric;
  final int maxSubLines;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final align = numeric ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    return Column(
      crossAxisAlignment: align,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          main,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: numeric ? TextAlign.right : TextAlign.left,
          style: mainStyle ?? t.body.copyWith(color: c.textPrimary),
        ),
        if (sub != null && sub!.isNotEmpty)
          Text(
            sub!,
            maxLines: maxSubLines,
            overflow: TextOverflow.ellipsis,
            textAlign: numeric ? TextAlign.right : TextAlign.left,
            style: t.caption.copyWith(color: c.textTertiary),
          ),
      ],
    );
  }
}

/// Filter bar container (`dd-filterbar`): padding s12 s16, bottom rule.
class SalesFilterBar extends StatelessWidget {
  const SalesFilterBar({super.key, required this.search, required this.chips, this.note});
  final Widget search;
  final List<Widget> chips;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final bool phone = DdLayout.of(context) == DdLayout.phone;
    final Widget chipWrap = Wrap(
      spacing: DdSpace.s8,
      runSpacing: DdSpace.s8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: chips,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, box) => phone || box.maxWidth < 760
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [search, const SizedBox(height: DdSpace.s8), chipWrap],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      SizedBox(width: 280, child: search),
                      const SizedBox(width: DdSpace.s12),
                      // one line of chips that scrolls (a mouse can drag it)
                      Expanded(
                        child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(context)
                              .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (var i = 0; i < chips.length; i++) ...[
                                  if (i > 0) const SizedBox(width: DdSpace.s8),
                                  chips[i],
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          if (note != null) ...[
            const SizedBox(height: DdSpace.s8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: DdSpace.s2),
                  child: DdIcon(DdIcons.info, size: DdSizesTokens.iconXs, color: c.textTertiary),
                ),
                const SizedBox(width: DdSpace.s6),
                Expanded(child: Text(note!, style: context.dd.type.bodySm.copyWith(color: c.textTertiary))),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Wraps a list in the table card frame (`surface`, border, radius lg).
class SalesTableCard extends StatelessWidget {
  const SalesTableCard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DdRadius.borderLg,
        border: Border.all(color: c.borderDefault),
      ),
      child: ClipRRect(borderRadius: DdRadius.borderLg, child: Material(color: c.surface, child: child)),
    );
  }
}
