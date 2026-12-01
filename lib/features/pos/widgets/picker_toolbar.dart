// Till picker layout and toolbar after the OptomStroy catalog
// (`catalog_header.dart`, `catalog_toolbar.dart`): the layout mode of the
// product area, the title, and the pinned toolbar with the quick filters
// («Избранное», «В наличии»), «Найдено: N», the view switch and the sort.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../l10n/l10n.dart';
import '../pos_providers.dart';
import 'product_table.dart';

/// How the product area is laid out (from its width A and height H).
enum PickerMode {
  /// A >= 760: category column + subcategory ribbon.
  column,

  /// 600 <= A < 760: root chips + subcategory chips + «Все категории».
  strip,

  /// A < 600: as strip, the cart is the bottom bar.
  phone,
}

@immutable
class PickerLayout {
  const PickerLayout({required this.mode, required this.gap, required this.short, required this.forceList});

  /// Layout of a product area [width] x [height] (its whole height: scanner
  /// field, picker and key hints).
  factory PickerLayout.of(double width, double height) {
    final mode = width >= 760
        ? PickerMode.column
        : width >= 600
            ? PickerMode.strip
            : PickerMode.phone;
    return PickerLayout(
      mode: mode,
      gap: mode == PickerMode.column ? _gapWide : _gapNarrow,
      short: height < shortHeight && mode != PickerMode.phone,
      forceList: width < 360,
    );
  }

  /// Below this product area height the window is short (1366x768 and
  /// 1280x800 with the shift banner: about 620 px left for the picker).
  static const double shortHeight = 760;

  static const double _gapWide = 14;
  static const double _gapNarrow = DdSpace.s12;

  /// Widest card; a wider grid is centred.
  static const double maxCardWidth = 280;

  final PickerMode mode;
  final double gap;

  /// Short window ([shortHeight]): the title moves into the toolbar row and the
  /// ribbon uses its compact cards.
  final bool short;

  /// Very narrow phone: the list view only.
  final bool forceList;

  bool get phone => mode == PickerMode.phone;

  /// Columns of the card grid [gridWidth] wide in a product area
  /// [areaWidth] wide: as many 176 px cards as fit, 2..cap (cap 2 on phones,
  /// 4 below 1000, 5 below 1400, else 6).
  static int columnsFor(double gridWidth, double areaWidth) {
    final gap = areaWidth >= 760 ? _gapWide : _gapNarrow;
    final cap = areaWidth < 600
        ? 2
        : areaWidth < 1000
            ? 4
            : areaWidth < 1400
                ? 5
                : 6;
    final fit = ((gridWidth + gap) / (DdSizesTokens.pickTileMin + gap)).floor();
    return math.max(2, math.min(fit, cap));
  }

  @override
  bool operator ==(Object other) =>
      other is PickerLayout && other.mode == mode && other.gap == gap && other.short == short && other.forceList == forceList;

  @override
  int get hashCode => Object.hash(mode, gap, short, forceList);
}

/// Title of the shown products: the category, «Избранное», «Все товары» or
/// «Результаты: «q»» while searching.
class PickerHeader extends ConsumerWidget {
  const PickerHeader({super.key, required this.filter, this.small = false, this.stacked = false});
  final ProductFilter filter;

  /// Toolbar title (short windows, narrow modes).
  final bool small;

  /// Above the count in a narrow toolbar (one size smaller).
  final bool stacked;

  static String titleOf(BuildContext context, WidgetRef ref, ProductFilter f) {
    final l = context.l10n;
    final q = f.query.trim();
    if (q.isNotEmpty) return l.posSearchResults(q);
    final id = f.categoryId;
    if (id == null) return l.posAllProducts;
    if (id == kFavorites) return l.posFavorites;
    return ref.watch(posCategoryTreeProvider).value?.byId[id]?.name ?? l.posAllProducts;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final style = stacked ? dd.type.heading3 : (small ? dd.type.heading2 : dd.type.heading1);
    return Text(
      titleOf(context, ref, filter),
      key: const Key('pos-picker-title'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style.copyWith(color: dd.colors.textPrimary),
    );
  }
}

/// «Найдено: N товаров» (exact count).
class PickerFoundCount extends ConsumerWidget {
  const PickerFoundCount({super.key, required this.filter, this.small = false});

  /// Under the title of a narrow toolbar.
  final bool small;
  final ProductFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final n = ref.watch(posProductCountProvider(posCountKey(filter))).value;
    return Text(
      n == null ? '' : context.l10n.posFoundCount(n),
      key: const Key('pos-found-count'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: (small ? dd.type.caption : dd.type.bodySm).copyWith(color: dd.colors.textTertiary),
    );
  }
}

/// Toggle chip of the toolbar (40 high, tinted when on).
class PickerToggleChip extends StatelessWidget {
  const PickerToggleChip({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
    this.icon,
    this.iconOnly = false,
  });

  /// Narrow toolbar: the icon with the label as a tooltip.
  final bool iconOnly;
  final String label;
  final bool on;
  final VoidCallback onTap;
  final DdIconData? icon;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final iconOnly = this.iconOnly && icon != null;
    return Tooltip(
      message: iconOnly ? label : '',
      child: Semantics(
        selected: on,
        button: true,
        label: iconOnly ? label : null,
        child: Material(
          color: on ? c.primarySubtle : c.surface,
          shape: StadiumBorder(side: BorderSide(color: on ? c.primaryBorder : c.borderDefault)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            canRequestFocus: false,
            child: SizedBox(
              height: DdSizesTokens.avatarLg,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: iconOnly ? DdSpace.s12 - 2 : DdSpace.s12),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (icon != null)
                    DdIcon(icon!, size: DdSizesTokens.iconSm, color: on ? c.primaryText : c.textSecondary),
                  if (!iconOnly) ...[
                    if (icon != null) const SizedBox(width: DdSpace.s6),
                    Text(label, style: dd.type.label.copyWith(color: on ? c.primaryText : c.textPrimary)),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Grid / list / table switch (icons; labels when [labels]).
class PickerViewToggle extends ConsumerWidget {
  const PickerViewToggle(
      {super.key, this.labels = false, this.forceList = false, this.tableFits = true, this.onChanged});
  final bool labels;

  /// Very narrow phone: only the list (the switch is disabled).
  final bool forceList;

  /// The table's columns fit ([kPickerTableMinWidth]); otherwise its segment
  /// is disabled and a chosen table shows as the list.
  final bool tableFits;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final chosen = ref.watch(posPickerViewProvider);
    final view = forceList || (!tableFits && chosen == PosPickerView.table) ? PosPickerView.list : chosen;
    final items = [
      (PosPickerView.grid, DdIcons.grid, l.posViewGrid, 'pos-view-grid'),
      (PosPickerView.list, DdIcons.list, l.posViewList, 'pos-view-list'),
      (PosPickerView.table, DdIcons.table, l.posViewTable, 'pos-view-table'),
    ];
    return Container(
      padding: const EdgeInsets.all(DdSpace.s2),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: DdRadius.borderMd,
        border: Border.all(color: c.borderDefault),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (v, icon, label, key) in items)
          Tooltip(
            message: label,
            child: Material(
              color: v == view ? c.surface : Colors.transparent,
              borderRadius: DdRadius.borderSm,
              child: InkWell(
                key: Key(key),
                canRequestFocus: false,
                borderRadius: DdRadius.borderSm,
                onTap: forceList || (v == PosPickerView.table && !tableFits)
                    ? null
                    : () {
                        ref.read(posPickerViewProvider.notifier).set(v);
                        onChanged?.call();
                      },
                child: Opacity(
                  // the table segment where its columns do not fit
                  opacity: !forceList && v == PosPickerView.table && !tableFits ? 0.4 : 1,
                  child: SizedBox(
                    height: DdSizesTokens.controlMd,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        DdIcon(icon, size: DdSizesTokens.iconSm, color: v == view ? c.primaryText : c.textSecondary),
                        if (labels) ...[
                          const SizedBox(width: DdSpace.s6),
                          Text(label, style: dd.type.label.copyWith(color: v == view ? c.primaryText : c.textSecondary)),
                        ],
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Sort menu (4 orders); the scanner field gets the focus back after it.
class PickerSortButton extends ConsumerWidget {
  const PickerSortButton({super.key, this.labels = false, this.onClosed});
  final bool labels;
  final VoidCallback? onClosed;

  static String labelOf(AppLocalizations l, PosSort s) => switch (s) {
        PosSort.nameAsc => l.posSortNameAsc,
        PosSort.nameDesc => l.posSortNameDesc,
        PosSort.priceAsc => l.posSortPriceAsc,
        PosSort.priceDesc => l.posSortPriceDesc,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final sort = ref.watch(posPickerSortProvider);
    return PopupMenuButton<PosSort>(
      key: const Key('pos-sort'),
      tooltip: l.posSortTooltip,
      initialValue: sort,
      onSelected: (s) {
        ref.read(posPickerSortProvider.notifier).set(s);
        onClosed?.call();
      },
      onCanceled: onClosed,
      itemBuilder: (_) => [
        for (final s in PosSort.values)
          PopupMenuItem(key: Key('pos-sort-${s.name}'), value: s, child: Text(labelOf(l, s))),
      ],
      child: Container(
        height: DdSizesTokens.avatarLg,
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: DdRadius.borderMd,
          border: Border.all(color: c.borderDefault),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          DdIcon(DdIcons.arrowUpDown, size: DdSizesTokens.iconSm, color: c.textSecondary),
          if (labels) ...[
            const SizedBox(width: DdSpace.s6),
            Text(labelOf(l, sort), style: dd.type.label.copyWith(color: c.textPrimary)),
          ],
        ]),
      ),
    );
  }
}

/// The pinned toolbar row: [title] (short windows and narrow modes), the
/// quick filters, «Найдено: N», the view switch and the sort.
class PickerToolbar extends ConsumerWidget {
  const PickerToolbar({
    super.key,
    required this.filter,
    required this.inStock,
    required this.onInStock,
    required this.onCategory,
    required this.refocus,
    this.showTitle = false,
    this.forceList = false,
    this.quickFavorites = true,
  });
  final ProductFilter filter;
  final bool inStock;
  final ValueChanged<bool> onInStock;
  final ValueChanged<String?> onCategory;
  final VoidCallback refocus;
  final bool showTitle;
  final bool forceList;

  /// «Избранное» chip (off where the category chips already have it).
  final bool quickFavorites;

  /// Toolbar height.
  static const double height = DdSizesTokens.controlPos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dd.colors;
    final l = context.l10n;
    final hasFav = ref.watch(posHasFavoritesProvider).value ?? false;
    return LayoutBuilder(builder: (context, box) {
      // label levels by the width the labels need at this text scale
      final s = MediaQuery.textScalerOf(context).scale(13) / 13;
      final wide = box.maxWidth >= 960 * s;
      final roomy = box.maxWidth >= 560 * s;
      // the title (short windows, narrow modes) with the count under it
      final stacked = showTitle && !wide;
      // the current sort order stays readable from 720 px (1366x768 till);
      // the view switch keeps its labels where the title leaves room
      final sortLabels = box.maxWidth >= 720 * s;
      final viewLabels = showTitle ? box.maxWidth >= 1200 * s : wide;
      final tableFits = box.maxWidth >= kPickerTableMinWidth;
      return Container(
        color: c.canvas,
        height: height,
        child: Row(children: [
          if (stacked)
            Expanded(
              flex: 3,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                // heading2 where the 56 px row holds it, one size down at large text
                PickerHeader(filter: filter, small: true, stacked: s > 1.15),
                PickerFoundCount(filter: filter, small: true),
              ]),
            )
          else if (showTitle)
            Flexible(flex: 3, child: PickerHeader(filter: filter, small: true)),
          if (showTitle) const SizedBox(width: DdSpace.s12),
          if (hasFav && roomy && quickFavorites) ...[
            PickerToggleChip(
              key: const Key('pos-quick-fav'),
              icon: DdIcons.star,
              label: l.posFavorites,
              on: filter.categoryId == kFavorites,
              onTap: () => onCategory(filter.categoryId == kFavorites ? null : kFavorites),
            ),
            const SizedBox(width: DdSpace.s8),
          ],
          PickerToggleChip(
            key: const Key('pos-in-stock'),
            icon: DdIcons.checkCircle,
            label: l.posInStockOnly,
            iconOnly: !roomy,
            on: inStock,
            onTap: () {
              onInStock(!inStock);
              refocus();
            },
          ),
          const SizedBox(width: DdSpace.s12),
          if (!stacked) Expanded(flex: 2, child: PickerFoundCount(filter: filter)) else const SizedBox(width: 0),
          if (!stacked) const SizedBox(width: DdSpace.s8),
          if (!forceList) ...[
            PickerViewToggle(labels: viewLabels, tableFits: tableFits, onChanged: refocus),
            const SizedBox(width: DdSpace.s8),
          ],
          PickerSortButton(labels: sortLabels, onClosed: refocus),
        ]),
      );
    });
  }
}

/// Pins [child] ([PickerToolbar]) at the top of the scroll view.
class PickerToolbarDelegate extends SliverPersistentHeaderDelegate {
  PickerToolbarDelegate({required this.child, this.extent = PickerToolbar.height});
  final Widget child;
  final double extent;

  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
      SizedBox.expand(child: child);

  @override
  bool shouldRebuild(PickerToolbarDelegate old) => old.child != child || old.extent != extent;
}
