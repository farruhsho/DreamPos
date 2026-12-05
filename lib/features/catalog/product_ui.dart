// Dream UI building blocks of the catalog screens (cat/* artboards): buttons
// with Lucide icons, dd-chips, thumbnails, icon tiles, key-value lists, mini
// stat grids and compact inner tables. Tokens only.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/widgets/product_photo.dart';
import '../../modules/m04_catalog/application/product_photo_store.dart';

// ------------------------------------------------------------------ buttons

/// `.dd-btn` with a Lucide icon. Built on the Material button of the variant
/// (primary/danger → [FilledButton], secondary → [OutlinedButton], ghost →
/// [TextButton]) so existing finders keep working.
class PBtn extends StatelessWidget {
  const PBtn({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = DdButtonVariant.primary,
    this.small = false,
    this.hotkey,
    this.loading = false,
    this.autofocus = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final DdIconData? icon;
  final DdButtonVariant variant;

  /// 32 px (`dd-btn--sm`) instead of the density default.
  final bool small;
  final String? hotkey;
  final bool loading;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final h = small ? DdSizesTokens.controlSm : dd.sizes.controlDefault;
    final m = DdButtonMetrics.of(h);
    final enabled = onPressed != null;
    final filled = variant == DdButtonVariant.primary || variant == DdButtonVariant.danger;
    final fg = !enabled
        ? c.textDisabled
        : switch (variant) {
            DdButtonVariant.primary => c.onPrimary,
            DdButtonVariant.danger => c.onDanger,
            DdButtonVariant.dangerSecondary => c.dangerText,
            DdButtonVariant.link => c.primaryText,
            _ => c.textPrimary,
          };
    final children = <Widget>[
      if (loading)
        SizedBox.square(dimension: m.icon - 2, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
      else if (icon != null)
        DdIcon(icon!, size: m.icon, color: fg),
      if (loading || icon != null) SizedBox(width: m.gap),
      Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
      if (hotkey != null) ...[
        SizedBox(width: m.gap + DdSpace.s4),
        Text(hotkey!, style: dd.type.caption.copyWith(color: filled && enabled ? fg : c.textTertiary)),
      ],
    ];
    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(h, h)),
      fixedSize: WidgetStatePropertyAll(Size.fromHeight(h)),
      padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: m.padding)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      textStyle: WidgetStatePropertyAll(m.textStyle(dd.type)),
      shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(m.radius)))),
      foregroundColor: WidgetStatePropertyAll(fg),
      backgroundColor: WidgetStateProperty.resolveWith((s) {
        if (s.contains(WidgetState.disabled)) return filled || _outlined ? c.surface2 : Colors.transparent;
        final hover = s.contains(WidgetState.hovered) || s.contains(WidgetState.pressed);
        return switch (variant) {
          DdButtonVariant.primary => hover ? c.primaryHover : c.primary,
          DdButtonVariant.danger => hover ? c.dangerHover : c.danger,
          DdButtonVariant.secondary => hover ? c.surface2 : c.surface,
          DdButtonVariant.dangerSecondary => hover ? c.dangerSubtle : c.surface,
          _ => hover ? c.surface3 : Colors.transparent,
        };
      }),
      side: _outlined
          ? WidgetStateProperty.resolveWith((s) => BorderSide(
              color: s.contains(WidgetState.disabled)
                  ? c.borderSubtle
                  : variant == DdButtonVariant.dangerSecondary && s.contains(WidgetState.hovered)
                      ? c.dangerBorder
                      : c.borderDefault))
          : null,
      elevation: const WidgetStatePropertyAll(0),
    );
    final row = Row(mainAxisSize: MainAxisSize.min, children: children);
    final press = onPressed == null ? null : (loading ? () {} : onPressed);
    return switch (variant) {
      DdButtonVariant.primary ||
      DdButtonVariant.danger =>
        FilledButton(onPressed: press, style: style, autofocus: autofocus, child: row),
      DdButtonVariant.secondary ||
      DdButtonVariant.dangerSecondary =>
        OutlinedButton(onPressed: press, style: style, autofocus: autofocus, child: row),
      _ => TextButton(onPressed: press, style: style, autofocus: autofocus, child: row),
    };
  }

  bool get _outlined => variant == DdButtonVariant.secondary || variant == DdButtonVariant.dangerSecondary;
}

/// Square icon-only button (`dd-icon-btn`) with a Lucide icon; keeps the
/// Material [IconButton] type and the tooltip.
class PIconBtn extends StatelessWidget {
  const PIconBtn({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.small = false,
    this.color,
  });

  final DdIconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool small;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final box = small ? DdSizesTokens.controlSm : DdSizesTokens.controlMd;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: BoxConstraints.tightFor(width: box, height: box),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderMd),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        hoverColor: c.surface3,
      ),
      icon: DdIcon(icon,
          size: small ? DdSizesTokens.iconSm : DdSizesTokens.iconMd,
          color: onPressed == null ? c.textDisabled : (color ?? c.textSecondary)),
    );
  }
}

// -------------------------------------------------------------------- chips

/// `dd-chip`: 28 px (44 on touch), full radius, 13/18 w500. Active:
/// `primary-subtle` / `primary-border` / `primary-text`.
class PChip extends StatelessWidget {
  const PChip({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.icon,
    this.leading,
    this.dropdown = false,
    this.tooltip,
    this.iconColor,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;
  final DdIconData? icon;
  final Widget? leading;
  final bool dropdown;
  final String? tooltip;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final touch = MediaQuery.sizeOf(context).width < DdBreakpoints.tablet;
    final fg = active ? c.primaryText : c.textSecondary;
    final chip = Material(
      color: active ? c.primarySubtle : c.surface,
      shape: StadiumBorder(side: BorderSide(color: active ? c.primaryBorder : c.borderDefault)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: touch ? DdSizesTokens.touchMin : DdSpace.s24 + DdSpace.s4),
          child: Padding(
            padding: EdgeInsets.only(left: DdSpace.s12 - (icon != null || leading != null ? 2 : 0), right: dropdown ? DdSpace.s8 : DdSpace.s12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (leading != null) ...[leading!, const SizedBox(width: DdSpace.s6)]
              else if (icon != null) ...[
                DdIcon(icon!, size: DdSizesTokens.iconXs, color: iconColor ?? fg),
                const SizedBox(width: DdSpace.s6),
              ],
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(label,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: dd.type.label.copyWith(color: active ? c.primaryText : c.textPrimary)),
              ),
              if (dropdown) ...[
                const SizedBox(width: DdSpace.s4),
                DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconXs, color: fg),
              ],
            ]),
          ),
        ),
      ),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip!, child: chip);
  }
}

class PMenuItem<T> {
  const PMenuItem(this.value, this.label, {this.leading, this.trailing, this.key});
  final T value;
  final String label;
  final Widget? leading;

  /// Text on the right of the item (a count).
  final String? trailing;
  final Key? key;
}

/// dd-chip that opens a menu of [items].
class PMenuChip<T> extends StatelessWidget {
  const PMenuChip({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.items,
    required this.onSelected,
    this.tooltip,
    this.leading,
    this.iconColor,
  });

  final DdIconData icon;
  final String label;
  final bool active;
  final List<PMenuItem<T>> items;
  final ValueChanged<T> onSelected;
  final String? tooltip;
  final Widget? leading;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return MenuAnchor(
      builder: (context, ctl, _) => PChip(
        icon: icon,
        leading: leading,
        label: label,
        active: active,
        dropdown: true,
        tooltip: tooltip,
        iconColor: iconColor,
        onTap: () => ctl.isOpen ? ctl.close() : ctl.open(),
      ),
      menuChildren: [
        for (final it in items)
          MenuItemButton(
            key: it.key,
            leadingIcon: it.leading == null ? null : SizedBox(width: 18, child: Center(child: it.leading)),
            trailingIcon: it.trailing == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(left: DdSpace.s16),
                    child: Text(it.trailing!,
                        style: dd.type.bodySm.copyWith(
                            color: dd.colors.textTertiary, fontFeatures: const [FontFeature.tabularFigures()])),
                  ),
            onPressed: () => onSelected(it.value),
            child: Text(it.label),
          ),
      ],
    );
  }
}

/// [ChoiceChip] drawn as a dd-chip (the type stays for the finders).
ChoiceChip pChoiceChip(
  BuildContext context, {
  required String label,
  required bool selected,
  required ValueChanged<bool>? onSelected,
  Key? key,
  FocusNode? focusNode,
}) {
  final dd = context.dd;
  final c = dd.colors;
  return ChoiceChip(
    key: key,
    focusNode: focusNode,
    label: Text(label),
    selected: selected,
    onSelected: onSelected,
    showCheckmark: false,
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    labelStyle: dd.type.label.copyWith(
        color: onSelected == null ? c.textDisabled : (selected ? c.primaryText : c.textPrimary)),
    labelPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s4),
    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s2),
    backgroundColor: c.surface,
    selectedColor: c.primarySubtle,
    disabledColor: c.surface2,
    shape: StadiumBorder(side: BorderSide(color: selected ? c.primaryBorder : c.borderDefault)),
    side: BorderSide(color: selected ? c.primaryBorder : c.borderDefault),
  );
}

// ------------------------------------------------------------ identity bits

/// `ct-thumb` / `pk-thumb`: the product photo or its placeholder (§3.1).
class ProdThumb extends ConsumerWidget {
  const ProdThumb({super.key, this.size = DdSizesTokens.avatarLg, this.productId, this.dimmed = false});
  final double size;

  /// Shows the product's photo when it has one (M04 photo store).
  final String? productId;

  /// `opacity-dimmed` (archived product).
  final bool dimmed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = productId;
    final image = id == null ? null : ref.watch(productPhotosProvider.select((s) => s.photoOf(id)));
    return DdProductThumb(image: image, size: size, dimmed: dimmed);
  }
}

/// Icon on a subtle tone tile (dialog headers, `ct-qf__icon`).
class PIconTile extends StatelessWidget {
  const PIconTile(this.icon, {super.key, this.tone = DdTone.primary, this.size = DdSizesTokens.avatarLg});
  final DdIconData icon;
  final DdTone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tc = tone.colors(context.dd.colors);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: tc.subtle, borderRadius: DdRadius.borderMd),
      child: DdIcon(icon, size: DdSizesTokens.iconMd, color: tc.text),
    );
  }
}

/// Dialog header: icon tile, `heading-2` title, optional subtitle, close.
class PDialogHead extends StatelessWidget {
  const PDialogHead({
    super.key,
    required this.title,
    this.icon,
    this.tone = DdTone.primary,
    this.subtitle,
    this.onClose,
    this.closeTooltip,
    this.padding = const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s20, DdSpace.s16, DdSpace.s16),
  });

  final String title;
  final DdIconData? icon;
  final DdTone tone;
  final String? subtitle;
  final VoidCallback? onClose;
  final String? closeTooltip;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Padding(
      padding: padding,
      child: Row(children: [
        if (icon != null) ...[PIconTile(icon!, tone: tone), const SizedBox(width: DdSpace.s12)],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: dd.type.heading2.copyWith(color: dd.colors.textPrimary)),
            if (subtitle != null)
              Text(subtitle!, style: dd.type.bodySm.copyWith(color: dd.colors.textSecondary)),
          ]),
        ),
        if (onClose != null)
          PIconBtn(icon: DdIcons.x, tooltip: closeTooltip ?? '', onPressed: onClose),
      ]),
    );
  }
}

// ------------------------------------------------------- key-value / stats

/// `ct-h`: section heading inside a card or drawer body.
class PSecHead extends StatelessWidget {
  const PSecHead(this.title, {super.key, this.meta});
  final String title;
  final String? meta;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s8),
      child: Row(children: [
        Expanded(child: Text(title, style: dd.type.heading3.copyWith(color: dd.colors.textPrimary))),
        if (meta != null) Text(meta!, style: dd.type.caption.copyWith(color: dd.colors.textTertiary)),
      ]),
    );
  }
}

/// One `ct-kv__row`.
class PKv {
  const PKv(this.label, this.value, {this.selectable = false, this.mono = false});
  final String label;
  final String value;
  final bool selectable;
  final bool mono;
}

/// `ct-kv`: label left (text-secondary), value right, subtle dividers.
class PKvList extends StatelessWidget {
  const PKvList(this.rows, {super.key});
  final List<PKv> rows;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < rows.length; i++)
        Container(
          padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
          decoration: i == rows.length - 1
              ? null
              : BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(rows[i].label, style: dd.type.body.copyWith(color: c.textSecondary))),
            const SizedBox(width: DdSpace.s12),
            Flexible(
              flex: 2,
              child: Align(
                alignment: Alignment.centerRight,
                child: rows[i].selectable
                    ? SelectableText(rows[i].value,
                        textAlign: TextAlign.right, style: _valueStyle(dd, rows[i]))
                    : Text(rows[i].value, textAlign: TextAlign.right, style: _valueStyle(dd, rows[i])),
              ),
            ),
          ]),
        ),
    ]);
  }

  TextStyle _valueStyle(DdTheme dd, PKv r) => (r.mono ? dd.type.mono : dd.type.numeric)
      .copyWith(color: r.value == '—' ? dd.colors.textTertiary : dd.colors.textPrimary);
}

/// One `ct-mstat` tile.
class PStat {
  const PStat(this.label, this.value, {this.hint, this.valueColor});
  final String label;
  final String value;
  final String? hint;
  final Color? valueColor;
}

/// `ct-mstats`: bordered grid of mini stat tiles.
class PStatGrid extends StatelessWidget {
  const PStatGrid(this.items, {super.key, this.columns = 2});
  final List<PStat> items;
  final int columns;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final rows = <Widget>[];
    for (var r = 0; r * columns < items.length; r++) {
      final cells = <Widget>[];
      for (var k = 0; k < columns; k++) {
        final i = r * columns + k;
        final last = k == columns - 1;
        final lastRow = (r + 1) * columns >= items.length;
        cells.add(Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
            decoration: BoxDecoration(
              border: Border(
                right: last ? BorderSide.none : BorderSide(color: c.borderSubtle),
                bottom: lastRow ? BorderSide.none : BorderSide(color: c.borderSubtle),
              ),
            ),
            child: i >= items.length
                ? const SizedBox.shrink()
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(items[i].label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: dd.type.caption.copyWith(color: c.textTertiary)),
                    const SizedBox(height: DdSpace.s2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(items[i].value,
                          maxLines: 1,
                          style: dd.type.heading2
                              .copyWith(
                                  color: items[i].valueColor ?? c.textPrimary,
                                  fontFeatures: const [FontFeature.tabularFigures()])),
                    ),
                    if (items[i].hint != null)
                      Text(items[i].hint!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400)),
                  ]),
          ),
        ));
      }
      rows.add(IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: cells)));
    }
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DdRadius.borderLg,
        border: Border.all(color: c.borderDefault),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
    );
  }
}

// --------------------------------------------------------------- mini table

/// Column of a `ct-mini` table.
class PCol {
  const PCol(this.label, {this.flex = 1, this.width, this.numeric = false});
  final String label;
  final int flex;
  final double? width;
  final bool numeric;
}

/// `ct-mini`: compact inner table without card chrome. Cells are widgets;
/// numeric columns are right-aligned.
class PMiniTable extends StatelessWidget {
  PMiniTable({
    super.key,
    required this.columns,
    required List<List<Widget>> rows,
    List<Color?>? rowColors,
    this.footer,
    this.rowHeight = DdSizesTokens.rowCompact,
    this.horizontalPadding = 0,
  })  : itemCount = rows.length,
        cellsBuilder = ((i) => rows[i]),
        rowColor = rowColors == null ? null : ((i) => rowColors[i]),
        maxBodyHeight = null;

  /// Lazy rows: only the visible rows are built; the body scrolls inside
  /// [maxBodyHeight] under a fixed header.
  const PMiniTable.builder({
    super.key,
    required this.columns,
    required this.itemCount,
    required this.cellsBuilder,
    this.rowColor,
    this.footer,
    this.rowHeight = DdSizesTokens.rowCompact,
    this.horizontalPadding = 0,
    required double this.maxBodyHeight,
  });

  final List<PCol> columns;
  final int itemCount;
  final List<Widget> Function(int i) cellsBuilder;
  final Color? Function(int i)? rowColor;
  final List<Widget>? footer;
  final double rowHeight;
  final double horizontalPadding;
  final double? maxBodyHeight;

  Widget _row(List<Widget> cells, {TextStyle? style}) {
    final out = <Widget>[];
    for (var i = 0; i < columns.length; i++) {
      final col = columns[i];
      Widget cell = Align(
        alignment: col.numeric ? Alignment.centerRight : Alignment.centerLeft,
        child: style == null ? cells[i] : DefaultTextStyle.merge(style: style, child: cells[i]),
      );
      cell = Padding(
        padding: EdgeInsets.only(left: i == 0 ? 0 : DdSpace.s8, right: i == columns.length - 1 ? 0 : DdSpace.s8),
        child: cell,
      );
      out.add(col.width != null ? SizedBox(width: col.width, child: cell) : Expanded(flex: col.flex, child: cell));
    }
    return Padding(padding: EdgeInsets.symmetric(horizontal: horizontalPadding), child: Row(children: out));
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final head = dd.type.tableHead.copyWith(color: c.textTertiary);
    final body = dd.type.bodySm.copyWith(color: c.textPrimary, fontFeatures: const [FontFeature.tabularFigures()]);
    Widget item(int r) => Container(
          constraints: BoxConstraints(minHeight: rowHeight),
          padding: const EdgeInsets.symmetric(vertical: DdSpace.s4),
          decoration: BoxDecoration(
            color: rowColor?.call(r),
            border: r == itemCount - 1 && (footer == null || maxBodyHeight != null)
                ? null
                : Border(bottom: BorderSide(color: c.borderSubtle)),
          ),
          child: _row(cellsBuilder(r)),
        );
    return DefaultTextStyle.merge(
      style: body,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Container(
          height: DdSizesTokens.controlSm,
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderDefault))),
          child: _row([
            for (final col in columns)
              Text(col.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: head),
          ]),
        ),
        if (maxBodyHeight != null)
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxBodyHeight!),
              child: ListView.builder(shrinkWrap: true, itemCount: itemCount, itemBuilder: (_, r) => item(r)),
            ),
          )
        else
          for (var r = 0; r < itemCount; r++) item(r),
        if (footer != null)
          Container(
            constraints: BoxConstraints(minHeight: rowHeight),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderDefault))),
            child: _row(footer!, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
      ]),
    );
  }
}

/// Bordered surface card (`dd-card`) without a header; [padding] inside.
class PCard extends StatelessWidget {
  const PCard({super.key, required this.child, this.padding = const EdgeInsets.all(DdSpace.s16)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DdRadius.borderLg,
        border: Border.all(color: c.borderDefault),
      ),
      child: child,
    );
  }
}
