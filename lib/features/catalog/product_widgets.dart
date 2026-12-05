import 'package:flutter/material.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/domain/product_logic.dart';
import 'product_ui.dart';

/// Colored dot of a category (outlined when there is none).
class CategoryDot extends StatelessWidget {
  const CategoryDot({super.key, this.color, this.size = 10});
  final int? color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color == null ? Colors.transparent : Color(color!),
          shape: BoxShape.circle,
          border: color == null ? Border.all(color: context.dd.colors.borderStrong, width: 1.2) : null,
        ),
      );
}

enum StockLevel { untracked, ok, low, out, negative }

StockLevel stockLevel(Product p) {
  if (!p.trackStock) return StockLevel.untracked;
  if (p.stockQty < 0) return StockLevel.negative;
  if (p.stockQty == 0) return StockLevel.out;
  if (p.minStock > 0 && p.stockQty <= p.minStock) return StockLevel.low;
  return StockLevel.ok;
}

/// `ct-stock`: the quantity plus a word for the state («Мало» warning,
/// «Нет в наличии» tertiary, «Минус» danger, «—» when not tracked).
/// [dense] puts number and word on one line (phone rows).
class StockBadge extends StatelessWidget {
  const StockBadge(this.product, {super.key, this.dense = false});
  final Product product;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final lvl = stockLevel(p);
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final (Color? color, String tip, String? word) = switch (lvl) {
      StockLevel.untracked => (c.textTertiary, l.prodStockUntracked, null),
      StockLevel.ok => (null, l.prodStockIn, null),
      StockLevel.low => (c.warningText, l.prodStockLowTip(Qty.format(p.minStock, p.unit, l)), l.prodStockLow),
      StockLevel.out => (c.textTertiary, l.prodStockOut, l.prodStockOut),
      StockLevel.negative => (c.moneyNegative, l.prodStockNegativeTip, l.prodStockNegative),
    };
    final text = lvl == StockLevel.untracked ? '—' : Qty.format(p.stockQty, p.unit, l);
    final num = Text(text,
        maxLines: 1,
        style: (dense ? dd.type.caption : dd.type.numeric).copyWith(
            color: color ?? c.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
            fontWeight: lvl == StockLevel.negative || lvl == StockLevel.low ? FontWeight.w600 : null));
    final note = word == null
        ? null
        : Text(word,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: dd.type.caption.copyWith(color: color));
    final Widget child = note == null
        ? num
        : dense
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                if (lvl == StockLevel.negative) ...[
                  DdIcon(DdIcons.alertTriangle, size: DdSizesTokens.iconXs, color: color),
                  const SizedBox(width: DdSpace.s2),
                ],
                num,
                Text(' · ', style: dd.type.caption.copyWith(color: c.textTertiary)),
                Flexible(child: note),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [num, note]);
    return Tooltip(message: tip, child: child);
  }
}

/// One catalog row (`dd-table` row on wide panes, `cp-item` on phones).
class ProductRow extends StatelessWidget {
  const ProductRow({
    super.key,
    required this.product,
    required this.category,
    required this.showCost,
    required this.selected,
    required this.selectionMode,
    required this.checked,
    required this.onTap,
    required this.onLongPress,
    required this.onCheck,
    this.gaps = const [],
    this.menu,
  });

  final Product product;
  final Category? category;
  final bool showCost;
  final bool selected;
  final bool selectionMode;
  final bool checked;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final ValueChanged<bool> onCheck;

  /// «Не заполнено»: what the card is missing, shown as a warning line
  /// under the name (the catalog passes it while that filter is on).
  final List<ProductGap> gaps;

  /// The row's «⋯» menu at its end (phone shops: «Добавить вариант»,
  /// «Печать характеристик»); the table header leaves [rowMenuWidth] for it.
  final Widget? menu;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final p = product;
    final l = context.l10n;
    final sub = dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400);
    final margin = marginPercent(p.price, p.costPrice);
    final marginColor = margin == null
        ? c.textTertiary
        : margin < 0
            ? c.moneyNegative
            : margin < 10
                ? c.warningText
                : c.textPrimary;

    // Sub-line: barcode (mono) · SKU · category, with the category dot.
    final subLine = Row(children: [
      CategoryDot(color: category?.color, size: 8),
      const SizedBox(width: DdSpace.s6),
      Flexible(
        child: Text.rich(
          TextSpan(children: [
            if (p.barcode != null) ...[
              TextSpan(text: p.barcode!, style: dd.type.monoSm.copyWith(color: c.textSecondary)),
              const TextSpan(text: ' · '),
            ],
            if (p.sku != null) TextSpan(text: '${l.prodSkuShort(p.sku!)} · '),
            TextSpan(text: category?.name ?? l.prodNoCategory),
          ]),
          style: sub,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ]);

    // ⚠ Без себестоимости · Без фото
    final gapText = gaps.map((g) => g.labelIn(l)).join(' · ');
    final gapLine = gaps.isEmpty
        ? null
        : Tooltip(
            message: l.prodGapMissing(gapText),
            child: Row(key: ValueKey('product-gaps-${p.id}'), children: [
              DdIcon(DdIcons.alertTriangle, size: DdSizesTokens.iconXs, color: c.warningText),
              const SizedBox(width: DdSpace.s4),
              Flexible(
                child: Text(gapText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: dd.type.caption.copyWith(color: c.warningText)),
              ),
            ]),
          );

    Widget title({int maxLines = 1}) => Row(children: [
          Flexible(
            child: Text(p.name,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
                style: dd.type.bodyStrong.copyWith(
                    color: p.isActive ? c.textPrimary : c.textTertiary,
                    decoration: p.isActive ? null : TextDecoration.lineThrough)),
          ),
          if (p.isFavorite) ...[
            const SizedBox(width: DdSpace.s4),
            DdIcon(DdIcons.star, size: DdSizesTokens.iconXs, color: c.warningText),
          ],
          if (!p.isActive) ...[
            const SizedBox(width: DdSpace.s6),
            // DdBadge flexes its label: give it a bounded width inside the row.
            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 120), child: DdBadge(label: l.prodArchive)),
          ],
        ]);

    // Photo 48 in the phone list (PICK-11 `pkp-thumb`), 40 in the table
    // (PICK-01 `pk-thumb`); the checkbox takes the same width so the row does
    // not shift when selection mode toggles.
    Widget leading(double size) => selectionMode
        ? SizedBox(
            width: size,
            child: Center(
              child: Checkbox(
                value: checked,
                onChanged: (v) => onCheck(v ?? false),
                // Keep the row height unchanged when selection mode toggles.
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
            ),
          )
        : ProdThumb(size: size, productId: p.id, dimmed: !p.isActive);

    return Material(
      color: selected || (selectionMode && checked) ? c.primarySubtle : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        hoverColor: c.surface2,
        child: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 680;
          if (!wide) {
            return ConstrainedBox(
              constraints: const BoxConstraints(minHeight: DdSizesTokens.rowPos),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
                child: Row(children: [
                  leading(DdSizesTokens.avatarLg + DdSpace.s8),
                  const SizedBox(width: DdSpace.s12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      title(maxLines: 2),
                      const SizedBox(height: DdSpace.s2),
                      subLine,
                      if (gapLine != null) ...[const SizedBox(height: DdSpace.s2), gapLine],
                    ]),
                  ),
                  const SizedBox(width: DdSpace.s12),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * 0.4),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(Money.format(p.price), style: dd.type.numericStrong.copyWith(color: c.textPrimary)),
                      const SizedBox(height: DdSpace.s2),
                      StockBadge(p, dense: true),
                    ]),
                  ),
                  // A narrow list pane (tablet master-detail) leaves the name
                  // no room: the card next to it has the same menu.
                  if (menu != null && box.maxWidth >= rowMenuMinWidth) ...[const SizedBox(width: DdSpace.s4), menu!],
                ]),
              ),
            );
          }
          final cols = _TableCols.of(box.maxWidth);
          final num = dd.type.numeric.copyWith(color: c.textPrimary);
          // `dd-table` row (`--row-comfortable` 44, two-line cell) with the
          // photo 40 (`avatar-lg`, PICK-01 §3.1) in the media column.
          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: DdSizesTokens.rowComfortable),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s4),
              child: Row(children: [
                leading(DdSizesTokens.avatarLg),
                const SizedBox(width: DdSpace.s12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    title(),
                    const SizedBox(height: DdSpace.s2),
                    subLine,
                    if (gapLine != null) ...[const SizedBox(height: DdSpace.s2), gapLine],
                  ]),
                ),
                SizedBox(
                  width: cols.price,
                  child: Text(Money.format(p.price), textAlign: TextAlign.right, style: num),
                ),
                if (showCost) ...[
                  SizedBox(
                      width: cols.cost,
                      child: Text(Money.format(p.costPrice),
                          textAlign: TextAlign.right, style: num.copyWith(color: c.textSecondary))),
                  SizedBox(
                    width: cols.margin,
                    child: Text(formatPercent(margin),
                        textAlign: TextAlign.right, style: num.copyWith(color: marginColor)),
                  ),
                ],
                SizedBox(width: cols.stock, child: Align(alignment: Alignment.centerRight, child: StockBadge(p))),
                if (menu != null) ...[const SizedBox(width: DdSpace.s4), menu!],
              ]),
            ),
          );
        }),
      ),
    );
  }
}

/// Numeric column widths of the wide table. On very wide panes (full-width
/// list on a desktop) the columns grow, so the numbers are not crammed to the
/// right edge with a large empty gap after the product name.
class _TableCols {
  const _TableCols(this.price, this.cost, this.margin, this.stock);
  final double price, cost, margin, stock;

  static _TableCols of(double width) =>
      width >= 1200 ? const _TableCols(170, 160, 110, 140) : const _TableCols(120, 110, 70, 110);
}

/// Width a row's «⋯» menu ([ProductRow.menu]) takes with its gap.
const double rowMenuWidth = DdSpace.s4 + DdSizesTokens.controlMd;

/// A narrower phone-style row shows no «⋯» (the tablet's list pane: the
/// product card beside it has the same actions); a phone is wider.
const double rowMenuMinWidth = 360;

/// Header of the wide table layout (`dd-table` thead: 40 high, `surface-2`).
class ProductTableHeader extends StatelessWidget {
  const ProductTableHeader({super.key, required this.showCost, this.leading, this.menu = false});
  final bool showCost;
  final Widget? leading;

  /// The rows have a «⋯» menu: room is left for it at the end.
  final bool menu;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final s = dd.type.tableHead.copyWith(color: c.textSecondary);
    final l = context.l10n;
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth < 680) return const SizedBox.shrink();
      final cols = _TableCols.of(box.maxWidth);
      Widget h(String text, double w) => SizedBox(
          width: w, child: Text(text, textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: s));
      return Container(
        height: DdSizesTokens.rowHeader,
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16),
        decoration: BoxDecoration(
          color: c.surface2,
          border: Border(bottom: BorderSide(color: c.borderDefault)),
        ),
        child: Row(children: [
          SizedBox(width: DdSizesTokens.avatarLg, child: Center(child: leading)),
          const SizedBox(width: DdSpace.s12),
          Expanded(child: Text(l.commonProduct, style: s)),
          h(l.commonPrice, cols.price),
          if (showCost) ...[h(l.prodCostShort, cols.cost), h(l.prodMargin, cols.margin)],
          h(l.commonStock, cols.stock),
          if (menu) const SizedBox(width: rowMenuWidth),
        ]),
      );
    });
  }
}

/// Lays children in a row on wide forms (2-column grid), stacked on narrow.
class FieldRow extends StatelessWidget {
  const FieldRow({super.key, required this.children, this.breakpoint = 520});
  final List<Widget> children;
  final double breakpoint;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < breakpoint) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: DdSpace.s16),
              children[i],
            ],
          ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: DdSpace.s16),
            Expanded(child: children[i]),
          ],
        ]);
      });
}

/// Form section (CAT-03): 15/22 w600 title over a bottom border, no icon.
/// [icon] is kept for callers and ignored.
class FormSection extends StatelessWidget {
  const FormSection({super.key, required this.title, required this.children, this.icon, this.trailing});
  final String title;
  final IconData? icon;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.only(bottom: DdSpace.s8),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: dd.colors.borderSubtle))),
          child: Row(children: [
            Expanded(child: Text(title, style: dd.type.heading3.copyWith(color: dd.colors.textPrimary))),
            ?trailing,
          ]),
        ),
        const SizedBox(height: DdSpace.s16),
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: DdSpace.s16),
          children[i],
        ],
      ]),
    );
  }
}

/// Read-only field that looks like a disabled input (used when the user has
/// no permission to change a value).
class ReadOnlyField extends StatelessWidget {
  const ReadOnlyField({super.key, required this.label, required this.value, this.helper});
  final String label;
  final String value;
  final String? helper;

  @override
  Widget build(BuildContext context) => DdField(
        label: label,
        helper: helper,
        helperMaxLines: 2,
        enabled: false,
        child: InputDecorator(
          decoration: InputDecoration(
            enabled: false,
            suffixIcon: Padding(
              padding: const EdgeInsets.all(DdSpace.s12),
              child: DdIcon(DdIcons.lock, size: DdSizesTokens.iconSm, color: context.dd.colors.textTertiary),
            ),
          ),
          child: Text(value, style: context.dd.type.numeric.copyWith(color: context.dd.colors.textSecondary)),
        ),
      );
}
