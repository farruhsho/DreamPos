// Left side of the till: scanner/search field, category chips, product tiles
// (POS-01-main `sh-catalog`, POS-02/03, POS-04).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/design/design.dart';
import '../../../core/money.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m04_catalog/application/product_photo_store.dart';
import '../../../modules/m08_pos/application/cart_controller.dart';
import '../pos_providers.dart';
import 'pos_ui.dart';

/// Line height of the till body text (`pos-body`, 16/24).
double _posLine(DdType t) => (t.posBody.fontSize ?? 16) * (t.posBody.height ?? 1.5);

class PosSearchBar extends StatelessWidget {
  const PosSearchBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
    this.error,
    this.busy = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;
  final String? error;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final compact = context.isCompact;
    // `dd-input-group--pos`: 56 high (`control-pos`), radius lg; scan icon
    // `icon-lg` on desktop, search icon `icon-sm` on phones.
    final prefix = SizedBox(
      width: DdSizesTokens.touchPos,
      child: Center(
        child: busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : DdIcon(compact ? DdIcons.search : DdIcons.scan,
                size: compact ? DdSizesTokens.iconSm : DdSizesTokens.iconLg, color: c.textSecondary),
      ),
    );
    return TextField(
      key: const Key('pos-search'),
      controller: controller,
      focusNode: focusNode,
      autofocus: true,
      textInputAction: TextInputAction.done,
      style: dd.type.posBody.copyWith(color: c.textPrimary),
      decoration: posInputDecoration(
        context,
        hint: compact ? context.l10n.posSearchHintShort : context.l10n.posSearchHint,
        error: error,
        prefix: prefix,
        suffix: ListenableBuilder(
          listenable: controller,
          builder: (_, _) {
            if (controller.text.isNotEmpty) {
              return Padding(
                padding: const EdgeInsetsDirectional.only(end: DdSpace.s4),
                child: PosIconButton(
                  icon: DdIcons.x,
                  tooltip: context.l10n.posClearEsc,
                  onPressed: onClear,
                  size: DdSizesTokens.controlLg,
                ),
              );
            }
            if (posIsDesktop && !compact) {
              return const Padding(
                padding: EdgeInsetsDirectional.only(end: DdSpace.s16),
                child: Center(widthFactor: 1, child: PosKbd('F2')),
              );
            }
            return const SizedBox.shrink();
          },
        ),
      ).copyWith(
        prefixIconConstraints: const BoxConstraints(minWidth: DdSizesTokens.touchPos, minHeight: DdSizesTokens.controlLg),
        contentPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s4, vertical: DdSpace.s16),
      ),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    );
  }
}

class CategoryChips extends ConsumerWidget {
  const CategoryChips({super.key, required this.selected, required this.onSelected});
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final compact = context.isCompact;
    final cats = ref.watch(posCategoriesProvider).value ?? const <Category>[];
    final hasFav = ref.watch(posHasFavoritesProvider).value ?? false;

    // `dd-chip--pos`: radius full, inactive surface + border-default, active
    // primary-subtle + primary border + primary-text, no check mark.
    Widget chip({required String label, required bool sel, required VoidCallback onTap, Widget? avatar}) =>
        ChoiceChip(
          avatar: avatar,
          label: Text(label),
          selected: sel,
          showCheckmark: false,
          onSelected: (_) => onTap(),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          // `dd-chip--pos`: 56 tall (control-pos) with 20 px sides (16 + the
          // 4 px label padding); the vertical padding is what is left of 56
          // after the 24 px label line and the 1 px border.
          padding: EdgeInsets.symmetric(
            horizontal: compact ? DdSpace.s12 : DdSpace.s16,
            vertical: compact ? DdSpace.s8 : (DdSizesTokens.controlPos - _posLine(dd.type) - 2) / 2,
          ),
          labelPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s4),
          shape: const StadiumBorder(),
          side: BorderSide(color: sel ? c.primary : c.borderDefault),
          backgroundColor: c.surface,
          selectedColor: c.primarySubtle,
          surfaceTintColor: Colors.transparent,
          labelStyle: (sel ? dd.type.posBodyStrong : dd.type.posBody).copyWith(
            color: sel ? c.primaryText : c.textPrimary,
          ),
        );

    final chips = <Widget>[
      chip(label: context.l10n.commonAll, sel: selected == null, onTap: () => onSelected(null)),
      if (hasFav)
        chip(
          avatar: DdIcon(DdIcons.star, size: 18, color: c.warningText),
          label: context.l10n.posFavorites,
          sel: selected == kFavorites,
          onTap: () => onSelected(kFavorites),
        ),
      for (final cat in cats)
        chip(
          // the category colour is user data
          avatar: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: Color(cat.color), borderRadius: DdRadius.borderFull),
          ),
          label: cat.name,
          sel: selected == cat.id,
          onTap: () => onSelected(selected == cat.id ? null : cat.id),
        ),
    ];
    // The row scrolls sideways; a soft fade at the right edge tells the
    // cashier there are more categories (a hard cut looked like a bug). The
    // end padding lets the last chip scroll fully out of the fade.
    return SizedBox(
      height: compact ? DdSizesTokens.controlLg : DdSizesTokens.controlPos,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => LinearGradient(
          colors: [c.textPrimary, c.textPrimary, Colors.transparent],
          stops: [0, r.width <= 32 ? 0 : 1 - 32 / r.width, 1],
        ).createShader(r),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(right: 32),
          itemCount: chips.length,
          separatorBuilder: (_, _) => const SizedBox(width: DdSpace.s8),
          // 56 px chips on the till (`control-pos`), centred on phones.
          itemBuilder: (_, i) =>
              compact ? Center(child: chips[i]) : SizedBox(height: DdSizesTokens.controlPos, child: chips[i]),
        ),
      ),
    );
  }
}

class ProductGrid extends ConsumerWidget {
  const ProductGrid({super.key, required this.filter, required this.onTap, this.onClearSearch});
  final ProductFilter filter;
  final ValueChanged<Product> onTap;

  /// «Очистить поиск» in the no-results state (POS-02).
  final VoidCallback? onClearSearch;

  /// Height of the tile body under the photo: padding 8+12, name 48 (two
  /// lines), meta 20, price 28, gaps 2+4, border 2.
  static const double bodyExtent = 124;

  /// Tile height for a column [width]: photo 4:3 (`dd-tile__media`) + body.
  static double tileExtent(double width) => width * 3 / 4 + bodyExtent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final products = ref.watch(posProductsProvider(filter));
    // quantities already in the receipt, for the «В чеке: N» state
    final inCart = ref.watch(
      cartProvider.select((c) {
        final m = <String, double>{};
        for (final l in c.lines) {
          m[l.productId] = (m[l.productId] ?? 0) + l.qty;
        }
        return _QtyMap(m);
      }),
    );
    final l = context.l10n;
    return AsyncView(
      value: products,
      onRetry: () => ref.invalidate(posProductsProvider(filter)),
      data: (list) {
        if (list.isEmpty) {
          final Widget empty;
          if (filter.query.isNotEmpty) {
            empty = DdEmptyState(
              kind: DdEmptyKind.noResults,
              title: l.commonNothingFound,
              message: l.posNoResults(filter.query),
              actionLabel: onClearSearch == null ? null : l.posClearEsc,
              onAction: onClearSearch,
            );
          } else if (filter.categoryId != null) {
            empty = DdEmptyState(kind: DdEmptyKind.noResults, title: l.posCategoryEmpty);
          } else {
            empty = DdEmptyState(title: l.posCatalogEmpty, message: l.posCatalogEmptyHint);
          }
          // centred in the grid area, scrolls when the window is short
          return LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Center(child: empty),
              ),
            ),
          );
        }
        return LayoutBuilder(
          builder: (context, box) {
            final phone = context.isCompact;
            final cols = phone
                ? 2
                : ((box.maxWidth + DdSpace.s12) / (DdSizesTokens.tileMin + DdSpace.s12)).floor().clamp(1, 12);
            final gap = phone ? DdSpace.s8 : DdSpace.s12;
            final colWidth = (box.maxWidth - 2 * DdSpace.s16 - gap * (cols - 1)) / cols;
            return GridView.builder(
              padding: EdgeInsets.fromLTRB(
                phone ? DdSpace.s16 : DdSpace.s16,
                DdSpace.s8,
                phone ? DdSpace.s16 : DdSpace.s16,
                DdSpace.s16,
              ),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisExtent: tileExtent(colWidth < 0 ? 0 : colWidth),
                crossAxisSpacing: gap,
                mainAxisSpacing: gap,
              ),
              itemCount: list.length,
              itemBuilder: (_, i) => ProductTile(
                product: list[i],
                inCartQty: inCart.m[list[i].id] ?? 0,
                onTap: () => onTap(list[i]),
              ),
            );
          },
        );
      },
    );
  }
}

/// Value-equal map wrapper so the cart selector rebuilds only on changes.
class _QtyMap {
  const _QtyMap(this.m);
  final Map<String, double> m;

  @override
  bool operator ==(Object other) {
    if (other is! _QtyMap || other.m.length != m.length) return false;
    for (final e in m.entries) {
      if (other.m[e.key] != e.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(m.entries.map((e) => Object.hash(e.key, e.value)));
}

/// Stock state of a tile (`dd-tile--low` / `--out`).
enum PosStockState { untracked, normal, low, out }

PosStockState posStockState(Product p) {
  if (!p.trackStock) return PosStockState.untracked;
  if (p.stockQty <= 0) return PosStockState.out;
  if (p.minStock > 0 && p.stockQty <= p.minStock) return PosStockState.low;
  return PosStockState.normal;
}

/// Product tile (`dd-tile`, PICK-02/16): photo 4:3 or its placeholder
/// (`dd-tile__media`), then name, one meta line (in receipt / stock), price.
class ProductTile extends ConsumerStatefulWidget {
  const ProductTile({super.key, required this.product, required this.onTap, this.inCartQty = 0});
  final Product product;
  final VoidCallback onTap;
  final double inCartQty;

  @override
  ConsumerState<ProductTile> createState() => _ProductTileState();
}

class _ProductTileState extends ConsumerState<ProductTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final p = widget.product;
    final state = posStockState(p);
    final selected = widget.inCartQty > 0;
    final out = state == PosStockState.out;
    final photo = ref.watch(productPhotosProvider.select((s) => s.imageOf(p.id)));

    final String meta;
    Color metaColor = c.textTertiary;
    if (selected) {
      meta = l.posTileInCart(Qty.format(widget.inCartQty, p.unit, l));
    } else {
      switch (state) {
        case PosStockState.untracked:
          meta = l.posNoStockTracking;
        case PosStockState.out:
          meta = l.posTileOut;
        case PosStockState.low:
          meta = l.posTileLow(Qty.format(p.stockQty, p.unit, l));
          metaColor = c.warningText;
        case PosStockState.normal:
          meta = l.posTileStock(Qty.format(p.stockQty, p.unit, l));
      }
    }

    final border = selected
        ? c.primary
        : _hover && !out
        ? c.borderStrong
        : c.borderDefault;
    final shadows = <BoxShadow>[
      if (selected) BoxShadow(color: c.primary, spreadRadius: 1),
      if (!out) ...(_hover ? dd.shadows.md : dd.shadows.xs),
    ];

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: DdRadius.borderLg,
          border: Border.all(color: border),
          boxShadow: shadows,
        ),
        // the tap feedback is an overlay above the content: ink is painted on
        // its Material, and the opaque photo would otherwise hide it
        // (one merged button for screen readers, as before)
        child: ClipRRect(
          borderRadius: DdRadius.borderLg,
          child: MergeSemantics(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AspectRatio(
                      aspectRatio: 4 / 3,
                      child: DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
                        child: DdProductPhoto(
                          image: photo,
                          iconSize: DdSizesTokens.iconLg,
                          placeholderColor: c.surface2,
                          dimmed: out,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(DdSpace.s12, DdSpace.s8, DdSpace.s12, DdSpace.s12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      p.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: dd.type.posBodyStrong.copyWith(color: c.textPrimary),
                                    ),
                                  ),
                                  if (p.isFavorite)
                                    Padding(
                                      padding: const EdgeInsetsDirectional.only(start: DdSpace.s4, top: DdSpace.s4),
                                      child: DdIcon(DdIcons.star, size: DdSizesTokens.iconSm, color: c.warningText),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: DdSpace.s2),
                            Text(
                              meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: dd.type.posLabel.copyWith(color: selected ? c.primaryText : metaColor),
                            ),
                            const SizedBox(height: DdSpace.s4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                Money.format(p.price) + (p.unit == 'pcs' ? '' : ' / ${Qty.unitLabel(p.unit, l)}'),
                                maxLines: 1,
                                style: dd.type.posPrice.copyWith(color: out ? c.textTertiary : c.textPrimary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                Positioned.fill(
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: widget.onTap,
                      // keep keyboard focus on the scanner field
                      canRequestFocus: false,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
