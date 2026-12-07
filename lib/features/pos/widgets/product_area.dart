// Left side of the till: scanner/search field and the picker body (cards,
// list or table) after the OptomStroy catalog (POS-01-main `sh-catalog`,
// POS-02/03, POS-04). Items: product_tile.dart; categories: category_nav.dart.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/design/design.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m08_pos/application/cart_controller.dart';
import '../pos_providers.dart';
import 'picker_toolbar.dart';
import 'pos_ui.dart';
import 'product_table.dart';
import 'product_tile.dart';

export 'category_nav.dart' show CategoryChips, SubcategoryChips;
export 'product_tile.dart';

/// What the scanner indicator in the till's search field shows
/// (PICKER_SPEC §7.5 пп. 7–8, PICK-20).
class PosScanIndicator {
  const PosScanIndicator({this.windowActive = true, this.last});

  /// The app window has the keyboard: a keyboard-wedge scanner types into
  /// the active window of the system, so scans reach the till only then.
  final bool windowActive;

  /// The last accepted scan (for 2 s): its code and the quantity added.
  final ({String code, String qty})? last;
}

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
    this.scanner,
    this.onCamera,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;
  final String? error;
  final bool busy;

  /// The scanner indicator at the right of the field; null: none.
  final PosScanIndicator? scanner;

  /// The phone camera button at the right of the field (where a camera
  /// scanner exists); null: none.
  final VoidCallback? onCamera;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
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
    return LayoutBuilder(builder: (context, box) => _field(context, box.maxWidth, prefix));
  }

  Widget _field(BuildContext context, double width, Widget prefix) {
    final dd = context.dd;
    final c = dd.colors;
    final compact = context.isCompact;
    final scanner = this.scanner;
    // the indicator takes at most ~40 % of the field; too little room for its
    // text: the dot alone (as on a phone)
    final indicatorWidth = width.isFinite ? width * 0.4 : 320.0;
    final dotOnly = compact || indicatorWidth < 150;
    return TextField(
      key: const Key('pos-search'),
      controller: controller,
      focusNode: focusNode,
      // a phone would pop its keyboard up on every visit: the camera and the
      // picker are its input; the desktop field takes the scanner and typing
      autofocus: posIsDesktop,
      textInputAction: TextInputAction.done,
      style: dd.type.posBody.copyWith(color: c.textPrimary),
      decoration: posInputDecoration(
        context,
        // the indicator takes the place of the long hint (PICK-20)
        hint: compact
            ? context.l10n.posSearchHintShort
            : scanner != null
                ? context.l10n.posSearchHintCode
                : context.l10n.posSearchHint,
        error: error,
        prefix: prefix,
        suffix: ListenableBuilder(
          listenable: controller,
          builder: (_, _) {
            Widget? trailing;
            final camera = onCamera == null
                ? null
                : PosIconButton(
                    key: const Key('pos-camera'),
                    icon: DdIcons.camera,
                    tooltip: context.l10n.coreScanWithCamera,
                    onPressed: onCamera,
                    size: DdSizesTokens.controlLg,
                  );
            if (controller.text.isNotEmpty) {
              trailing = Padding(
                padding: const EdgeInsetsDirectional.only(end: DdSpace.s4),
                child: PosIconButton(
                  icon: DdIcons.x,
                  tooltip: context.l10n.posClearEsc,
                  onPressed: onClear,
                  size: DdSizesTokens.controlLg,
                ),
              );
            } else if (posIsDesktop && !compact) {
              trailing = const Padding(
                padding: EdgeInsetsDirectional.only(end: DdSpace.s16),
                child: Center(widthFactor: 1, child: PosKbd('F2')),
              );
            }
            if (scanner == null && camera == null) return trailing ?? const SizedBox.shrink();
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (scanner != null) _ScanIndicatorView(scanner, compact: dotOnly, maxWidth: indicatorWidth),
                ?camera,
                trailing ?? SizedBox(width: camera == null ? DdSpace.s12 : DdSpace.s4),
              ],
            );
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

/// «● Сканер готов · клик не нужен» (or «Окно не активно — скан не
/// дойдёт») and, for 2 s after a scan, «✓ Скан … → +1» below it. On a phone
/// only the dot (a check after a scan), with the text as its tooltip.
class _ScanIndicatorView extends StatelessWidget {
  const _ScanIndicatorView(this.status, {required this.compact, required this.maxWidth});

  final PosScanIndicator status;
  final bool compact;

  /// Long texts (another language, large text) end in «…» within this.
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final ready = status.windowActive;
    final state = ready ? l.posScannerReady : l.posScannerInactive;
    final last = status.last;
    final lastText = last == null ? null : l.posScannerLast(last.code, last.qty);
    final dot = Container(
      width: DdSpace.s8,
      height: DdSpace.s8,
      decoration: BoxDecoration(color: ready ? c.success : c.warning, shape: BoxShape.circle),
    );
    final check = DdIcon(DdIcons.check, size: DdSizesTokens.iconXs, color: c.successText);
    if (compact) {
      return Tooltip(
        message: lastText ?? state,
        child: Semantics(
          liveRegion: true,
          label: state,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: DdSpace.s8, end: DdSpace.s4),
            child: SizedBox.square(
              dimension: DdSizesTokens.iconXs,
              child: Center(child: last != null && ready ? check : dot),
            ),
          ),
        ),
      );
    }
    final small = dd.type.caption;
    return Container(
      key: const Key('pos-scan-indicator'),
      constraints: BoxConstraints(maxWidth: maxWidth),
      margin: const EdgeInsets.symmetric(vertical: DdSpace.s8),
      padding: const EdgeInsetsDirectional.only(start: DdSpace.s12, end: DdSpace.s12),
      decoration: BoxDecoration(border: BorderDirectional(start: BorderSide(color: c.borderSubtle))),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Semantics(
            liveRegion: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                dot,
                const SizedBox(width: DdSpace.s6),
                Flexible(
                  child: Text(
                    state,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: small.copyWith(
                      fontWeight: FontWeight.w500,
                      color: ready ? c.textSecondary : c.warningText,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (lastText != null) ...[
            const SizedBox(height: DdSpace.s2),
            // the toast-free scan is spoken by the receipt; this line is visual
            ExcludeSemantics(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  check,
                  const SizedBox(width: DdSpace.s4),
                  Flexible(
                    child: Text(
                      lastText,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: small.copyWith(
                        fontWeight: FontWeight.w600,
                        color: c.successText,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The picker body: [headerSlivers] (title, ribbon or chips, the pinned
/// toolbar) above the products as a card grid, a list or a table, in one
/// scroll view (OptomStroy `catalog_product_view.dart`).
///
/// While a new filter loads, the previous products stay on screen, inert,
/// under a thin progress bar (they used to be replaced by a spinner on every
/// keystroke, recreating every photo). Products load a page at a time; the
/// next page is asked for two rows before the end. Each item watches only
/// its own quantity in the receipt, so an add rebuilds one item.
class ProductGrid extends ConsumerStatefulWidget {
  const ProductGrid({
    super.key,
    required this.filter,
    required this.onTap,
    this.onClearSearch,
    this.onQty,
    this.onResetFilters,
    this.headerSlivers = const [],
    this.layout,
    this.adding = const {},
    this.areaWidth,
  });
  final ProductFilter filter;
  final ValueChanged<Product> onTap;

  /// «Очистить поиск» in the no-results state (POS-02).
  final VoidCallback? onClearSearch;

  /// Right click / long press on an item: ask the quantity, then add.
  final ValueChanged<Product>? onQty;

  /// «Сбросить фильтры» in the empty state (a category or «В наличии» on).
  final VoidCallback? onResetFilters;
  final List<Widget> headerSlivers;

  /// Layout of the product area; null: measured from this widget.
  final PickerLayout? layout;

  /// Width of the whole product area (category column included): the
  /// column cap of the grid; null: this widget's width.
  final double? areaWidth;

  /// Products whose add is running (their buttons show a spinner).
  final Set<String> adding;

  /// Card height for a column [width] (see [productCardExtent]).
  static double tileExtent(double width, {TextScaler textScaler = TextScaler.noScaling, bool phone = false}) =>
      productCardExtent(width, textScaler: textScaler, phone: phone);

  @override
  ConsumerState<ProductGrid> createState() => _ProductGridState();
}

/// Whether [a] and [b] differ only in their page limit.
bool _samePaging(ProductFilter? a, ProductFilter b) =>
    a != null && a.query == b.query && a.categoryId == b.categoryId && a.inStock == b.inStock && a.sort == b.sort;

class _ProductGridState extends ConsumerState<ProductGrid> {
  int _pages = 1;
  List<Product>? _last;
  ProductFilter? _lastKey;
  bool _moreAsked = false;
  List<Product>? _indexed;
  Map<String, int> _index = const {};

  @override
  void didUpdateWidget(ProductGrid old) {
    super.didUpdateWidget(old);
    if (old.filter != widget.filter) {
      _pages = 1;
      _moreAsked = false;
    }
  }

  ProductFilter get _effective {
    final f = widget.filter;
    return (query: f.query, categoryId: f.categoryId, inStock: f.inStock, sort: f.sort, limit: f.limit * _pages);
  }

  int? _findIndex(Key key) {
    if (key is! ValueKey<String>) return null;
    final v = key.value;
    if (!v.startsWith('product-')) return null;
    return _index[v.substring(8)];
  }

  void _maybeLoadMore(int index, int length, int columns, int? total) {
    if (_moreAsked || total == null || length >= total) return;
    if (index < length - 2 * columns) return;
    _moreAsked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _pages++);
    });
  }

  Widget _item(Product p, PosPickerView view, bool phone) => _PickerItem(
        key: ValueKey('product-${p.id}'),
        product: p,
        view: view,
        phone: phone,
        busy: widget.adding.contains(p.id),
        onTap: () => widget.onTap(p),
        onQty: widget.onQty == null ? null : () => widget.onQty!(p),
      );

  @override
  Widget build(BuildContext context) {
    final eff = _effective;
    final products = ref.watch(posProductsProvider(eff));
    final total = ref.watch(posProductCountProvider(posCountKey(eff))).value;
    final fresh = products.value;
    if (fresh != null) {
      if (_lastKey != eff) _moreAsked = false;
      _last = fresh;
      _lastKey = eff;
    }
    final shown = fresh ?? _last;
    final loading = fresh == null && !products.hasError;
    final loadingMore = loading && _samePaging(_lastKey, eff) && _last != null;
    final inert = loading && !loadingMore && shown != null;
    if (!identical(_indexed, shown)) {
      _indexed = shown;
      _index = {for (var i = 0; i < (shown?.length ?? 0); i++) shown![i].id: i};
    }
    final l = context.l10n;
    final c = context.dd.colors;
    final scaler = MediaQuery.textScalerOf(context);

    return LayoutBuilder(builder: (context, box) {
      final layout = widget.layout ?? PickerLayout.of(box.maxWidth, box.maxHeight);
      final phone = layout.phone;
      final inner = box.maxWidth - 2 * DdSpace.s16;
      final chosen = ref.watch(posPickerViewProvider);
      // the table needs its fixed columns: a narrow grid shows the list
      final view = layout.forceList || (chosen == PosPickerView.table && inner < kPickerTableMinWidth)
          ? PosPickerView.list
          : chosen;
      final slivers = <Widget>[...widget.headerSlivers];

      if (products.hasError && shown == null) {
        slivers.add(SliverFillRemaining(
          hasScrollBody: false,
          child: ErrorView(error: products.error!, onRetry: () => ref.invalidate(posProductsProvider(eff))),
        ));
      } else if (products.hasError) {
        slivers.add(SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
            child: Row(children: [
              DdIcon(DdIcons.alertCircle, size: DdSizesTokens.iconSm, color: c.dangerText),
              const SizedBox(width: DdSpace.s8),
              Expanded(child: Text(l.commonError, style: context.dd.type.bodySm.copyWith(color: c.dangerText))),
              TextButton(onPressed: () => ref.invalidate(posProductsProvider(eff)), child: Text(l.commonRetry)),
            ]),
          ),
        ));
      }

      final list = shown;
      if (list != null && list.isEmpty && !loading) {
        final Widget empty;
        final f = widget.filter;
        if (f.query.isNotEmpty) {
          empty = DdEmptyState(
            kind: DdEmptyKind.noResults,
            title: l.commonNothingFound,
            message: l.posNoResults(f.query),
            actionLabel: widget.onClearSearch == null ? null : l.posClearEsc,
            onAction: widget.onClearSearch,
          );
        } else if (f.categoryId != null || f.inStock) {
          empty = DdEmptyState(
            kind: DdEmptyKind.noResults,
            title: l.posCategoryEmpty,
            actionLabel: widget.onResetFilters == null ? null : l.posResetFilters,
            onAction: widget.onResetFilters,
          );
        } else {
          empty = DdEmptyState(title: l.posCatalogEmpty, message: l.posCatalogEmptyHint);
        }
        slivers.add(SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(padding: const EdgeInsets.all(DdSpace.s16), child: Center(child: empty)),
        ));
      } else if (list != null && list.isNotEmpty) {
        final Widget content;
        switch (view) {
          case PosPickerView.grid:
            final gap = layout.gap;
            final cols = PickerLayout.columnsFor(inner, widget.areaWidth ?? box.maxWidth);
            var colWidth = (inner - gap * (cols - 1)) / cols;
            var side = DdSpace.s16;
            if (colWidth > PickerLayout.maxCardWidth) {
              colWidth = PickerLayout.maxCardWidth;
              side = (box.maxWidth - colWidth * cols - gap * (cols - 1)) / 2;
            }
            content = SliverPadding(
              padding: EdgeInsets.fromLTRB(side, DdSpace.s8, side, 0),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisExtent: ProductGrid.tileExtent(colWidth, textScaler: scaler, phone: phone),
                  crossAxisSpacing: gap,
                  mainAxisSpacing: gap,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, i) {
                    _maybeLoadMore(i, list.length, cols, total);
                    return _item(list[i], view, phone);
                  },
                  childCount: list.length,
                  findChildIndexCallback: _findIndex,
                  addAutomaticKeepAlives: false,
                ),
              ),
            );
          case PosPickerView.list:
            final gap = phone ? DdSpace.s8 : DdSpace.s8;
            content = SliverPadding(
              padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s8, DdSpace.s16, 0),
              sliver: SliverFixedExtentList(
                itemExtent: ProductListRow.extent(phone: phone, textScaler: scaler) + gap,
                delegate: SliverChildBuilderDelegate(
                  (context, i) {
                    _maybeLoadMore(i, list.length, 1, total);
                    return Padding(padding: EdgeInsets.only(bottom: gap), child: _item(list[i], view, phone));
                  },
                  childCount: list.length,
                  findChildIndexCallback: _findIndex,
                  addAutomaticKeepAlives: false,
                ),
              ),
            );
          case PosPickerView.table:
            content = SliverPadding(
              padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s8, DdSpace.s16, 0),
              sliver: PickerTable(
                count: list.length,
                findIndex: _findIndex,
                rowBuilder: (context, i) {
                  _maybeLoadMore(i, list.length, 1, total);
                  return _item(list[i], view, phone);
                },
              ),
            );
        }
        slivers.add(SliverIgnorePointer(ignoring: inert, sliver: content));
        if (total != null && list.length < total) {
          slivers.add(SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(DdSpace.s16),
              child: Center(
                child: loadingMore
                    ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(
                        l.posShownOf('${list.length}', '$total'),
                        key: const Key('pos-shown-of'),
                        style: context.dd.type.bodySm.copyWith(color: c.textTertiary),
                      ),
              ),
            ),
          ));
        }
      } else {
        // first load: an empty area under the progress bar (the till
        // catalogue never shows skeletons, UI §7.9)
        slivers.add(const SliverToBoxAdapter(child: SizedBox(height: DdSpace.s64)));
      }
      slivers.add(const SliverToBoxAdapter(child: SizedBox(height: DdSpace.s16)));

      return Stack(children: [
        CustomScrollView(
          key: const Key('pos-picker-scroll'),
          cacheExtent: 600,
          slivers: slivers,
        ),
        if (loading && !loadingMore)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(key: Key('pos-picker-progress'), minHeight: 2),
          ),
      ]);
    });
  }
}

/// One picker item with its own receipt quantity (rebuilds alone on adds).
class _PickerItem extends ConsumerWidget {
  const _PickerItem({
    super.key,
    required this.product,
    required this.view,
    required this.phone,
    required this.busy,
    required this.onTap,
    this.onQty,
  });
  final Product product;
  final PosPickerView view;
  final bool phone;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback? onQty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final qty = ref.watch(cartProvider.select((c) => c.qtyOf(product.id)));
    return switch (view) {
      PosPickerView.grid =>
        ProductTile(product: product, onTap: onTap, onQty: onQty, inCartQty: qty, busy: busy, phone: phone),
      PosPickerView.list =>
        ProductListRow(product: product, onTap: onTap, onQty: onQty, inCartQty: qty, busy: busy, phone: phone),
      PosPickerView.table => ProductTableRow(product: product, onTap: onTap, onQty: onQty, inCartQty: qty, busy: busy),
    };
  }
}
