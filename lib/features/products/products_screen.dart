import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import 'bulk_dialogs.dart';
import 'categories_dialog.dart';
import 'import_export.dart';
import 'price_labels.dart';
import 'product_detail.dart';
import 'product_editor.dart';
import 'product_logic.dart';
import 'product_widgets.dart';
import 'products_repo.dart';

const _pageSize = 100;

/// Products catalog: search/filter/sort a live list (paged in SQL), product
/// detail (master-detail on wide screens), editor, categories, bulk actions,
/// CSV import/export and price labels.
class ProductsScreen extends ConsumerStatefulWidget {
  const ProductsScreen({super.key});

  @override
  ConsumerState<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends ConsumerState<ProductsScreen> {
  ProductQuery _q = const ProductQuery(limit: _pageSize);
  final _searchCtl = TextEditingController();
  final _searchFocus = FocusNode();
  final Set<String> _checked = {};
  bool _selectionMode = false;
  String? _openId;
  List<Product>? _last;
  int _requestedLimit = _pageSize;

  @override
  void dispose() {
    _searchCtl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _setQuery(ProductQuery q) => setState(() {
        _q = q.copyWith(limit: _pageSize);
        _requestedLimit = _pageSize;
      });

  void _loadMore() {
    if (_requestedLimit > _q.limit) return;
    _requestedLimit = _q.limit + _pageSize;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _q = _q.copyWith(limit: _requestedLimit));
    });
  }

  void _resetFilters() {
    _searchCtl.clear();
    _setQuery(const ProductQuery());
  }

  Future<void> _create({String? barcode}) async {
    final cat = _q.categoryId == noCategoryId ? null : _q.categoryId;
    final id = await openProductEditor(context, categoryId: cat, barcode: barcode);
    if (id != null && mounted && context.isWide) setState(() => _openId = id);
  }

  void _open(Product p) {
    if (_selectionMode) {
      _toggle(p.id, !_checked.contains(p.id));
      return;
    }
    if (context.isWide) {
      setState(() => _openId = p.id);
    } else {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProductDetailPage(productId: p.id)));
    }
  }

  void _toggle(String id, bool on) => setState(() {
        on ? _checked.add(id) : _checked.remove(id);
        if (_checked.isEmpty) _selectionMode = false;
      });

  void _exitSelection() => setState(() {
        _checked.clear();
        _selectionMode = false;
      });

  /// Scanner-friendly: Enter in the search box with an exact barcode/SKU
  /// opens the product, or offers to create one with that barcode.
  Future<void> _onSearchSubmitted(String v) async {
    final code = v.trim();
    if (code.isEmpty) return;
    final repo = ref.read(productsRepoProvider);
    final p = await repo.findByCode(code);
    if (!mounted) return;
    if (p != null) {
      _open(p);
      return;
    }
    final canEdit = ref.read(sessionProvider)?.can(Perm.editProducts) ?? false;
    final looksLikeBarcode = RegExp(r'^\d{8,14}$').hasMatch(code);
    if (canEdit && looksLikeBarcode) {
      final l = context.l10n;
      final ok = await confirm(context,
          title: l.prodNotFoundTitle,
          message: l.prodBarcodeNotInCatalog(code),
          ok: l.commonCreate);
      if (ok && mounted) await _create(barcode: code);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session == null) return const SizedBox.shrink();
    ref.watch(settingsProvider); // keeps Money.currency in sync
    final canEdit = session.can(Perm.editProducts);
    final canPrices = session.can(Perm.editPrices);
    final canCost = session.can(Perm.viewCost);
    final wide = context.isWide;
    final compact = context.isCompact;

    final listAsync = ref.watch(productListProvider(_q));
    if (listAsync.hasValue) _last = listAsync.value;
    final count = ref.watch(productCountProvider(_q.unlimited)).value;
    final cats = ref.watch(productCategoriesProvider).value ?? const <Category>[];
    final catById = {for (final c in cats) c.id: c};
    final l = context.l10n;

    final menu = PopupMenuButton<String>(
      tooltip: l.commonMore,
      icon: const Icon(Icons.more_vert),
      onSelected: (v) {
        switch (v) {
          case 'categories':
            showCategoriesManager(context);
          case 'import':
            showImportDialog(context);
          case 'export':
            exportProductsCsv(context, ref, _q);
        }
      },
      itemBuilder: (_) => [
        if (compact)
          PopupMenuItem(
              value: 'categories',
              child: ListTile(leading: const Icon(Icons.category_outlined), title: Text(l.prodCategories))),
        if (canEdit)
          PopupMenuItem(
              value: 'import',
              child: ListTile(leading: const Icon(Icons.upload_file_outlined), title: Text(l.prodImportFromCsv))),
        PopupMenuItem(
            value: 'export',
            child: ListTile(
                leading: const Icon(Icons.download_outlined),
                title: Text(l.prodExportToCsv),
                subtitle: Text(_q.isFiltered ? l.prodByCurrentFilter : l.prodWholeCatalog))),
      ],
    );

    final actions = <Widget>[
      if (!compact)
        TextButton.icon(
          onPressed: () => showCategoriesManager(context),
          icon: const Icon(Icons.category_outlined),
          label: Text(l.prodCategories),
        ),
      menu,
      if (canEdit && !compact) ...[
        const SizedBox(width: DdSpace.s8),
        Tooltip(
          message: 'Ctrl+N',
          child: FilledButton.icon(
            onPressed: _create,
            icon: const Icon(Icons.add),
            label: Text(l.prodNewProduct),
          ),
        ),
      ],
    ];

    final listPane = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _filterBar(cats, compact),
      _summaryBar(count, canEdit, canPrices),
      const Divider(),
      ProductTableHeader(
        showCost: canCost,
        leading: _selectionMode
            ? Checkbox(
                tristate: true,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                value: _checked.isEmpty
                    ? false
                    : (_last != null && _last!.every((p) => _checked.contains(p.id)) ? true : null),
                onChanged: (_) => setState(() {
                  final all = _last ?? const <Product>[];
                  if (all.every((p) => _checked.contains(p.id))) {
                    _checked.clear();
                    _selectionMode = false;
                  } else {
                    _checked.addAll(all.map((p) => p.id));
                  }
                }),
              )
            : null,
      ),
      Expanded(child: _list(listAsync, catById, canCost, canEdit)),
    ]);

    Widget body = listPane;
    if (wide && _openId != null) {
      final detailW = (context.width * 0.36).clamp(380.0, 560.0);
      body = Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: listPane),
        const VerticalDivider(width: 1),
        SizedBox(
          width: detailW,
          child: ProductDetailView(
            key: ValueKey(_openId),
            productId: _openId!,
            onClose: () => setState(() => _openId = null),
            onDeleted: () => setState(() => _openId = null),
          ),
        ),
      ]);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () {
          if (canEdit) _create();
        },
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () => _searchFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_selectionMode) {
            _exitSelection();
          } else if (_openId != null) {
            setState(() => _openId = null);
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: PageScaffold(
          title: l.commonProducts,
          padding: EdgeInsets.zero,
          actions: actions,
          fab: canEdit && compact && !_selectionMode
              ? FloatingActionButton(
                  onPressed: _create, tooltip: l.prodNewProduct, child: const Icon(Icons.add))
              : null,
          body: body,
        ),
      ),
    );
  }

  // ------------------------------------------------------------- filter bar

  Widget _filterBar(List<Category> cats, bool compact) {
    final l = context.l10n;
    final cat = _q.categoryId == null
        ? null
        : _q.categoryId == noCategoryId
            ? l.prodNoCategory
            : cats.where((c) => c.id == _q.categoryId).firstOrNull?.name;
    final search = SearchField(
      controller: _searchCtl,
      focusNode: _searchFocus,
      // Phones have no Ctrl+F; a shorter hint fits 360–390px without an ellipsis.
      hint: compact ? l.prodSearchHintShort : l.prodSearchHint,
      onChanged: (v) => _setQuery(_q.copyWith(search: v)),
      onSubmitted: _onSearchSubmitted,
    );
    final chips = <Widget>[
      _MenuChip<String?>(
        icon: Icons.category_outlined,
        label: cat ?? l.prodAllCategories,
        active: _q.categoryId != null,
        items: [
          _MenuItem(null, l.prodAllCategories),
          _MenuItem(noCategoryId, l.prodNoCategory, leading: const CategoryDot()),
          for (final c in cats) _MenuItem(c.id, c.name, leading: CategoryDot(color: c.color)),
        ],
        onSelected: (v) => _setQuery(_q.copyWith(categoryId: () => v)),
      ),
      _MenuChip<StockFilter>(
        icon: Icons.warehouse_outlined,
        label: _q.stock.labelIn(l),
        active: _q.stock != StockFilter.all,
        items: [for (final s in StockFilter.values) _MenuItem(s, s.labelIn(l))],
        onSelected: (v) => _setQuery(_q.copyWith(stock: v)),
      ),
      _MenuChip<ActiveFilter>(
        icon: Icons.inventory_outlined,
        label: _q.active.labelIn(l),
        active: _q.active != ActiveFilter.active,
        items: [for (final a in ActiveFilter.values) _MenuItem(a, a.labelIn(l))],
        onSelected: (v) => _setQuery(_q.copyWith(active: v)),
      ),
      _ChipShell(
        icon: _q.favoritesOnly ? Icons.star : Icons.star_outline,
        label: l.prodFavorites,
        active: _q.favoritesOnly,
        onTap: () => _setQuery(_q.copyWith(favoritesOnly: !_q.favoritesOnly)),
      ),
      _MenuChip<ProductSort>(
        icon: _q.descending ? Icons.arrow_downward : Icons.arrow_upward,
        label: _q.sort.labelIn(l),
        active: _q.sort != ProductSort.name || _q.descending,
        items: [for (final s in ProductSort.values) _MenuItem(s, s.labelIn(l))],
        onSelected: (v) => _setQuery(
            v == _q.sort ? _q.copyWith(descending: !_q.descending) : _q.copyWith(sort: v, descending: false)),
        tooltip: l.prodSortTooltip,
      ),
      if (_q.isFiltered)
        TextButton.icon(
          onPressed: _resetFilters,
          icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
          label: Text(l.commonReset),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s12, DdSpace.s16, DdSpace.s8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        search,
        const SizedBox(height: DdSpace.s8),
        // Phones: one swipeable row (vertical space is scarce). Wider panes
        // (incl. the tablet master-detail list) wrap, so no chip hides off-edge.
        if (compact)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final c in chips) ...[c, const SizedBox(width: DdSpace.s8)],
            ]),
          )
        else
          Wrap(
            spacing: DdSpace.s8,
            runSpacing: DdSpace.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: chips,
          ),
      ]),
    );
  }

  // ------------------------------------------------------------ summary bar

  Widget _summaryBar(int? count, bool canEdit, bool canPrices) {
    final t = Theme.of(context);
    final l = context.l10n;
    if (!_selectionMode) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(DdSpace.s16, 0, DdSpace.s8, DdSpace.s4),
        child: Row(children: [
          Expanded(
            child: Text(count == null ? l.commonLoading : l.prodCountLabel('$count'),
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ),
          TextButton.icon(
            onPressed: () => setState(() => _selectionMode = true),
            icon: const Icon(Icons.checklist, size: 18),
            label: Text(l.prodSelect),
          ),
        ]),
      );
    }
    final ids = Set<String>.of(_checked);
    final none = ids.isEmpty;
    final buttons = <(IconData, String, VoidCallback?, String?)>[
      (Icons.category_outlined, l.commonCategory, !canEdit || none ? null : () => _afterBulk(showBulkCategoryDialog(context, ref, ids)),
          canEdit ? null : l.prodNoEditPerm),
      (Icons.price_change_outlined, l.prodPricesPercent, !canPrices || none ? null : () => _afterBulk(showBulkPriceDialog(context, ids)),
          canPrices ? null : l.prodNoPricePerm),
      (Icons.local_offer_outlined, l.prodPriceLabels, none ? null : () => showPriceLabelsDialog(context, ids), null),
      (Icons.archive_outlined, l.prodToArchive, !canEdit || none ? null : () => _bulkActive(ids, false),
          canEdit ? null : l.prodNoEditPerm),
      (Icons.unarchive_outlined, l.prodRestore, !canEdit || none ? null : () => _bulkActive(ids, true),
          canEdit ? null : l.prodNoEditPerm),
      (Icons.download_outlined, l.commonExport, none ? null : () => exportProductsCsv(context, ref, _q, ids: ids), null),
    ];
    return Container(
      color: t.colorScheme.primaryContainer.withValues(alpha: 0.5),
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s4),
      child: Row(children: [
        IconButton(tooltip: l.prodCancelSelection, onPressed: _exitSelection, icon: const Icon(Icons.close)),
        Text(l.prodSelectedCount('${ids.length}'), style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(width: DdSpace.s8),
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            if (c.maxWidth < 560) {
              // Phones: the two most frequent actions stay one tap away as
              // 48px icon buttons; the rest go to the overflow menu.
              const primary = [2, 0]; // Ценники, Категория
              return Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                for (final i in primary)
                  IconButton(
                    tooltip: buttons[i].$4 ?? buttons[i].$2,
                    onPressed: buttons[i].$3,
                    icon: Icon(buttons[i].$1),
                  ),
                PopupMenuButton<int>(
                  tooltip: l.commonActions,
                  icon: const Icon(Icons.more_vert),
                  onSelected: (i) => buttons[i].$3?.call(),
                  itemBuilder: (_) => [
                    for (var i = 0; i < buttons.length; i++)
                      if (!primary.contains(i))
                        PopupMenuItem(
                          value: i,
                          enabled: buttons[i].$3 != null,
                          child: ListTile(leading: Icon(buttons[i].$1), title: Text(buttons[i].$2)),
                        ),
                  ],
                ),
              ]);
            }
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(children: [
                for (final b in buttons)
                  Tooltip(
                    message: b.$4 ?? '',
                    child: TextButton.icon(onPressed: b.$3, icon: Icon(b.$1, size: 18), label: Text(b.$2)),
                  ),
              ]),
            );
          }),
        ),
      ]),
    );
  }

  Future<void> _afterBulk(Future<bool> f) async {
    if (await f && mounted) _exitSelection();
  }

  Future<void> _bulkActive(Set<String> ids, bool active) =>
      _afterBulk(archiveProductsAction(context, ref, ids, active));

  // ------------------------------------------------------------------- list

  Widget _list(AsyncValue<List<Product>> async, Map<String, Category> catById, bool canCost, bool canEdit) {
    final list = _last;
    final l = context.l10n;
    if (async.hasError && !async.isLoading) {
      return ErrorView(error: async.error!, onRetry: () => ref.invalidate(productListProvider(_q)));
    }
    if (list == null) return const LoadingView();
    if (list.isEmpty) {
      // Rows of the previous filter were empty: don't claim "nothing found"
      // for the new filter before its first result arrives.
      if (!async.hasValue) return const LoadingView();
      if (_q.isFiltered) {
        return EmptyState(
          icon: Icons.search_off,
          title: l.commonNothingFound,
          message: _q.search.isEmpty ? l.prodTryOtherFilters : l.prodNoResultsFor(_q.search),
          action: OutlinedButton.icon(
            onPressed: _resetFilters,
            icon: const Icon(Icons.filter_alt_off_outlined),
            label: Text(l.prodResetFilters),
          ),
        );
      }
      return EmptyState(
        icon: Icons.inventory_2_outlined,
        title: l.prodCatalogEmpty,
        message: canEdit ? l.prodEmptyHintEditor : l.prodEmptyHintViewer,
        action: !canEdit
            ? null
            : Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, alignment: WrapAlignment.center, children: [
                FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add), label: Text(l.prodNewProduct)),
                OutlinedButton.icon(
                  onPressed: () => showImportDialog(context),
                  icon: const Icon(Icons.upload_file_outlined),
                  label: Text(l.prodImportCsv),
                ),
              ]),
      );
    }
    final hasMore = list.length >= _q.limit && _q.limit > 0;
    return Stack(children: [
      ListView.builder(
        padding: const EdgeInsets.only(bottom: 88),
        itemCount: list.length + (hasMore ? 1 : 0),
        itemBuilder: (context, i) {
          if (i >= list.length) {
            _loadMore();
            return const Padding(
              padding: EdgeInsets.all(DdSpace.s16),
              child: Center(child: CircularProgressIndicator.adaptive()),
            );
          }
          final p = list[i];
          return Column(mainAxisSize: MainAxisSize.min, children: [
            ProductRow(
              key: ValueKey(p.id),
              product: p,
              category: p.categoryId == null ? null : catById[p.categoryId],
              showCost: canCost,
              selected: p.id == _openId,
              selectionMode: _selectionMode,
              checked: _checked.contains(p.id),
              onTap: () => _open(p),
              onLongPress: () => setState(() {
                _selectionMode = true;
                _checked.add(p.id);
              }),
              onCheck: (v) => _toggle(p.id, v),
            ),
            const Divider(indent: DdSpace.s16, endIndent: DdSpace.s16),
          ]);
        },
      ),
      if (async.isLoading)
        const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 2)),
    ]);
  }
}

// ------------------------------------------------------------- menu chip

class _MenuItem<T> {
  const _MenuItem(this.value, this.label, {this.leading});
  final T value;
  final String label;
  final Widget? leading;
}

class _MenuChip<T> extends StatelessWidget {
  const _MenuChip({
    required this.icon,
    required this.label,
    required this.active,
    required this.items,
    required this.onSelected,
    this.tooltip,
  });

  final IconData icon;
  final String label;
  final bool active;
  final List<_MenuItem<T>> items;
  final ValueChanged<T> onSelected;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      builder: (context, ctl, _) => _ChipShell(
        icon: icon,
        label: label,
        active: active,
        dropdown: true,
        tooltip: tooltip,
        onTap: () => ctl.isOpen ? ctl.close() : ctl.open(),
      ),
      menuChildren: [
        for (final it in items)
          MenuItemButton(
            leadingIcon: it.leading == null ? null : SizedBox(width: 18, child: Center(child: it.leading)),
            onPressed: () => onSelected(it.value),
            child: Text(it.label),
          ),
      ],
    );
  }
}

/// Shared look for the filter-bar chips (menu chips and the favourites
/// toggle), so they all have the same height. On phones the chip is at least
/// 44px tall for comfortable thumb taps.
class _ChipShell extends StatelessWidget {
  const _ChipShell({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.dropdown = false,
    this.tooltip,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final bool dropdown;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final fg = active ? t.colorScheme.onSecondaryContainer : t.colorScheme.onSurface;
    final chip = Material(
      color: active ? t.colorScheme.secondaryContainer : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: active ? Colors.transparent : t.colorScheme.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: context.isCompact ? 44 : 36),
          child: Padding(
            padding: EdgeInsets.only(left: 10, right: dropdown ? 6 : 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 18, color: active && !dropdown ? AppColors.warning : fg),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg)),
              ),
              if (dropdown) Icon(Icons.arrow_drop_down, size: 20, color: fg),
            ]),
          ),
        ),
      ),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip!, child: chip);
  }
}
