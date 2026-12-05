import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/commands.dart';
import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/hardware/camera/camera_scan.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/product_hooks.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m06_stock/application/imei_providers.dart' show ImeiNumber, imeiLookupProvider;
import 'bulk_dialogs.dart';
import 'categories_dialog.dart';
import 'import_export.dart';
import 'price_labels.dart';
import 'product_detail.dart';
import 'product_editor.dart';
import '../../modules/m04_catalog/domain/product_logic.dart';
import 'product_ui.dart';
import 'product_widgets.dart';
import 'spec_card_dialog.dart';
import '../../modules/m04_catalog/application/product_photo_store.dart';
import '../../modules/m04_catalog/data/products_repo.dart';
import '../../app/subscription_ui.dart' show ensureNewDocumentsAllowed;
import '../../modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;

const _pageSize = 100;

/// Products catalog (CAT-01): search/filter/sort a live list (paged in SQL),
/// product detail (master-detail on wide screens), editor, categories, bulk
/// actions, CSV import/export, price labels and spec cards. `?missing=<gap>`
/// (a notification's link) opens it filtered by «Не заполнено».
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

  /// The `?missing=` link already applied (the same link is not re-applied
  /// over the user's own filters).
  String? _handledMissing;

  @override
  void initState() {
    super.initState();
    // «Новый товар» from the command palette (SCR-SYS-04): same as Ctrl+N.
    listenShellCommand(ref, ShellCommand.newProduct, mounted: () => mounted, run: () {
      if (ref.read(sessionProvider)?.can(Perm.editProducts) ?? false) _create();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    String? missing;
    try {
      missing = GoRouterState.of(context).uri.queryParameters['missing'];
    } catch (_) {
      missing = null; // not under go_router (tests)
    }
    if (missing == null) {
      _handledMissing = null; // allow the same link to be opened again later
    } else if (missing != _handledMissing) {
      _handledMissing = missing;
      final gap = ProductGap.byName(missing);
      if (gap != null) {
        // A notification's «N товаров без себестоимости»: exactly those.
        _searchCtl.clear();
        _q = ProductQuery(limit: _pageSize, gap: gap);
        _requestedLimit = _pageSize;
        _openId = null;
      }
    }
  }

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
    // R3: an expired subscription allows no new products (existing ones
    // stay editable for the till's sake: barcodes, prices are guarded).
    if (!ensureNewDocumentsAllowed(context, ref)) return;
    final cat = _q.categoryId == noCategoryId ? null : _q.categoryId;
    final id = await openProductEditor(context, categoryId: cat, barcode: barcode);
    if (id != null && mounted && context.isWide) setState(() => _openId = id);
  }

  void _open(Product p) {
    if (_selectionMode) {
      _toggle(p.id, !_checked.contains(p.id));
      return;
    }
    _showCard(p);
  }

  /// The product card: the pane beside the list on wide screens, a page on
  /// phones and narrow tablets.
  void _showCard(Product p) {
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

  /// A phone's IMEI typed or scanned into the search (phone shops): the
  /// phone's card («Узнать по IMEI») instead of «Товара нет в каталоге»; an
  /// IMEI no phone has opens the IMEI search with what to do. False when
  /// [code] is not an IMEI here.
  Future<bool> _openImei(String code) async {
    final hooks = ref.read(imeiHooksProvider);
    if (hooks == null || !ref.read(phoneShopProvider) || !ImeiNumber.isValid(code)) return false;
    final digits = ImeiNumber.strip(code);
    final hits = await ref.read(imeiLookupProvider).find(digits);
    if (!mounted) return true;
    if (hits.length == 1) {
      await hooks.openCard(context, hits.first.unit.id);
    } else {
      await hooks.openLookup(context, query: digits);
    }
    return true;
  }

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
    if (await _openImei(code)) return;
    if (!mounted) return;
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

  /// A code from the camera button of the search (phones and tablets; a
  /// desktop's USB scanner keeps Enter above): the same exact barcode / SKU
  /// lookup opens the product's card; an unknown code offers «Создать товар»
  /// with the code as its barcode. Only looks up: nothing goes to a sale.
  Future<void> _onCameraCode(String raw) async {
    final code = raw.trim();
    if (code.isEmpty) return;
    final p = await ref.read(productsRepoProvider).findByCode(code);
    if (!mounted) return;
    if (p != null) {
      _showCard(p);
      return;
    }
    if (await _openImei(code)) return;
    if (!mounted) return;
    final l = context.l10n;
    if (!(ref.read(sessionProvider)?.can(Perm.editProducts) ?? false)) {
      showError(context, l.invLookupNotFound(code));
      return;
    }
    final ok = await confirm(context,
        title: l.prodScanNotFoundTitle,
        message: l.prodScanNotFoundMessage(code),
        ok: l.coreScanCreateProduct,
        cancel: l.commonClose);
    if (ok && mounted) await _create(barcode: code);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session == null) return const SizedBox.shrink();
    ref.watch(settingsProvider); // keeps Money.currency in sync
    final canEdit = session.can(Perm.editProducts);
    final canPrices = session.can(Perm.editPrices);
    final canCost = session.can(Perm.viewCost);
    // «Магазин телефонов»: rows get a «⋯» menu with «Добавить вариант».
    final phoneShop = ref.watch(phoneShopProvider);
    final imeiHooks = ref.watch(imeiHooksProvider);
    final wide = context.isWide;
    final compact = context.isCompact;
    final dd = context.dd;
    final c = dd.colors;

    // Photos are files on this device: «Без фото» filters by their ids.
    final photos = ref.watch(productPhotosProvider.select((s) => (ids: s.ids.toSet(), loaded: s.loaded)));
    final q = _q.copyWith(withPhoto: photos.ids);
    final listAsync = ref.watch(productListProvider(q));
    if (listAsync.hasValue) _last = listAsync.value;
    final count = ref.watch(productCountProvider(q.unlimited)).value;
    final gapCounts = ref.watch(productGapCountsProvider(GapCountsQuery(_q, photos.ids))).value;
    final cats = ref.watch(productCategoriesProvider).value ?? const <Category>[];
    final catById = {for (final c in cats) c.id: c};
    final l = context.l10n;

    Widget menuRow(DdIconData icon, String title, {String? subtitle}) => ListTile(
          leading: DdIcon(icon, size: DdSizesTokens.iconMd, color: c.textSecondary),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
        );

    final menu = PopupMenuButton<String>(
      key: const ValueKey('products-more'),
      tooltip: l.commonMore,
      icon: DdIcon(DdIcons.moreHorizontal, size: DdSizesTokens.iconMd, color: c.textSecondary),
      onSelected: (v) {
        switch (v) {
          case 'categories':
            showCategoriesManager(context);
          case 'import':
            showImportDialog(context);
          case 'export':
            exportProductsCsv(context, ref, q);
          case 'barcodes':
            generateBarcodesAction(context, ref);
          case 'phoneNames':
            convertPhoneNamesAction(context, ref);
          case 'imei':
            ref.read(imeiHooksProvider)?.openLookup(context);
        }
      },
      itemBuilder: (_) => [
        if (compact) PopupMenuItem(value: 'categories', child: menuRow(DdIcons.folder, l.prodCategories)),
        if (canEdit) PopupMenuItem(value: 'import', child: menuRow(DdIcons.upload, l.prodImportFromCsv)),
        if (canEdit)
          PopupMenuItem(
              key: const ValueKey('products-gen-barcodes-all'),
              value: 'barcodes',
              child: menuRow(DdIcons.scan, l.prodGenBarcodesAll, subtitle: l.prodGenBarcodesAllSub)),
        // «Магазин телефонов»: names typed by hand → the chips' format.
        if (canEdit && phoneShop)
          PopupMenuItem(
              key: const ValueKey('products-phone-names'),
              value: 'phoneNames',
              child: menuRow(DdIcons.smartphone, l.prodPhoneNamesAction, subtitle: l.prodPhoneNamesActionSub)),
        // «Узнать по IMEI»: was a phone sold, when, to whom.
        if (phoneShop && imeiHooks != null)
          PopupMenuItem(
              key: const ValueKey('products-imei-lookup'),
              value: 'imei',
              child: menuRow(DdIcons.smartphone, l.imeiLookupTitle, subtitle: l.imeiLookupHubHint)),
        PopupMenuItem(
            value: 'export',
            child: menuRow(DdIcons.download, l.prodExportToCsv,
                subtitle: _q.isFiltered ? l.prodByCurrentFilter : l.prodWholeCatalog)),
      ],
    );

    final actions = <Widget>[
      if (!compact)
        PBtn(
          variant: DdButtonVariant.secondary,
          icon: DdIcons.folder,
          label: l.prodCategories,
          onPressed: () => showCategoriesManager(context),
        ),
      const SizedBox(width: DdSpace.s4),
      menu,
      if (canEdit && !compact) ...[
        const SizedBox(width: DdSpace.s8),
        Tooltip(
          // Browsers keep Ctrl+N (new window): Alt+N in the web build.
          message: kIsWeb ? 'Alt+N' : 'Ctrl+N',
          child: PBtn(icon: DdIcons.plus, label: l.prodNewProduct, hotkey: kIsWeb ? 'Alt N' : 'Ctrl N', onPressed: _create),
        ),
      ],
    ];

    final listPane = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _filterBar(cats, compact, count, gapCounts: gapCounts, photosLoaded: photos.loaded, canCost: canCost),
      if (_selectionMode) _bulkBar(canEdit, canPrices, q),
      ProductTableHeader(
        showCost: canCost,
        menu: phoneShop,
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
      Expanded(child: _list(listAsync, catById, canCost, canEdit, q, photos, rowMenu: phoneShop)),
    ]);

    Widget card(Widget child) => Container(
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: DdRadius.borderLg,
            border: Border.all(color: c.borderDefault),
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        );

    // Phones: edge-to-edge list (cp-item rows). Wider: one list card in the
    // page gutter, the product drawer as a second card on the right.
    Widget body;
    if (compact) {
      body = DecoratedBox(
        decoration: BoxDecoration(
          color: c.surface,
          border: Border(top: BorderSide(color: c.borderSubtle)),
        ),
        child: listPane,
      );
    } else {
      final g = ddPageGutter(context);
      Widget inner = card(listPane);
      if (wide && _openId != null) {
        final detailW = DdSizesTokens.drawerWidth.clamp(380.0, (context.width * 0.4).clamp(380.0, 560.0));
        inner = Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: inner),
          const SizedBox(width: DdSpace.s16),
          SizedBox(
            width: detailW,
            child: card(ProductDetailView(
              key: ValueKey(_openId),
              productId: _openId!,
              onClose: () => setState(() => _openId = null),
              onDeleted: () => setState(() => _openId = null),
            )),
          ),
        ]);
      }
      body = Padding(padding: EdgeInsets.fromLTRB(g, DdSpace.s8, g, g), child: inner);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () {
          if (canEdit) _create();
        },
        // Browsers keep Ctrl+N (new window): Alt+N in the web build.
        if (kIsWeb)
          const SingleActivator(LogicalKeyboardKey.keyN, alt: true): () {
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
                  onPressed: _create,
                  tooltip: l.prodNewProduct,
                  backgroundColor: c.primary,
                  foregroundColor: c.onPrimary,
                  elevation: 0,
                  child: DdIcon(DdIcons.plus, color: c.onPrimary),
                )
              : null,
          body: body,
        ),
      ),
    );
  }

  // ------------------------------------------------------------- filter bar

  Widget _filterBar(List<Category> cats, bool compact, int? count,
      {Map<ProductGap, int>? gapCounts, required bool photosLoaded, required bool canCost}) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final selected = _q.categoryId == null
        ? null
        : _q.categoryId == noCategoryId
            ? null
            : cats.where((c) => c.id == _q.categoryId).firstOrNull;
    final cat = _q.categoryId == null
        ? null
        : _q.categoryId == noCategoryId
            ? l.prodNoCategory
            : selected?.name;
    final search = SearchField(
      dense: true,
      controller: _searchCtl,
      focusNode: _searchFocus,
      // Phones have no Ctrl+F; a shorter hint fits 360–390px without an ellipsis.
      hint: compact ? l.prodSearchHintShort : l.prodSearchHint,
      onChanged: (v) => _setQuery(_q.copyWith(search: v)),
      onSubmitted: _onSearchSubmitted,
    );
    // Phones and tablets: a camera button beside the search finds a product
    // by its code (hidden where there is no camera scanner, e.g. a desktop
    // till with a USB scanner: Enter in the field does the same).
    final searchRow = ref.watch(cameraScanSupportProvider)
        ? Row(children: [
            Expanded(child: search),
            const SizedBox(width: DdSpace.s4),
            CameraScanButton(onCode: _onCameraCode, outlined: false, title: l.prodScanTitle),
          ])
        : search;
    final chips = <Widget>[
      // «Новые» first (visible on a phone without scrolling the chips):
      // products added today / in 3, 7, 30 days, newest first — pick them,
      // «Выбрать все», then «Ценники» (owner, 2026-12-05).
      PMenuChip<int>(
        key: const ValueKey('products-added'),
        icon: DdIcons.sparkles,
        label: _q.addedDays == null ? l.prodAddedChip : _addedLabel(l, _q.addedDays!),
        active: _q.addedDays != null,
        items: [
          PMenuItem(0, l.prodAddedAny),
          for (final d in addedPeriods) PMenuItem(d, _addedLabel(l, d)),
        ],
        onSelected: (v) => _setQuery(v == 0
            ? _q.copyWith(addedDays: () => null)
            : _q.copyWith(addedDays: () => v, sort: ProductSort.created, descending: true)),
      ),
      PMenuChip<String?>(
        icon: DdIcons.folder,
        leading: selected == null ? null : CategoryDot(color: selected.color, size: 8),
        label: cat ?? l.prodAllCategories,
        active: _q.categoryId != null,
        items: [
          PMenuItem(null, l.prodAllCategories),
          PMenuItem(noCategoryId, l.prodNoCategory, leading: const CategoryDot()),
          for (final c in cats) PMenuItem(c.id, c.name, leading: CategoryDot(color: c.color)),
        ],
        onSelected: (v) => _setQuery(_q.copyWith(categoryId: () => v)),
      ),
      PMenuChip<StockFilter>(
        icon: DdIcons.warehouse,
        label: _q.stock.labelIn(l),
        active: _q.stock != StockFilter.all,
        items: [for (final s in StockFilter.values) PMenuItem(s, s.labelIn(l))],
        onSelected: (v) => _setQuery(_q.copyWith(stock: v)),
      ),
      PMenuChip<ActiveFilter>(
        icon: DdIcons.archive,
        label: _q.active.labelIn(l),
        active: _q.active != ActiveFilter.active,
        items: [for (final a in ActiveFilter.values) PMenuItem(a, a.labelIn(l))],
        onSelected: (v) => _setQuery(_q.copyWith(active: v)),
      ),
      PChip(
        icon: DdIcons.star,
        iconColor: _q.favoritesOnly ? c.warningText : null,
        label: l.prodFavorites,
        active: _q.favoritesOnly,
        onTap: () => _setQuery(_q.copyWith(favoritesOnly: !_q.favoritesOnly)),
      ),
      _gapChip(gapCounts, photosLoaded: photosLoaded, canCost: canCost),
      PMenuChip<ProductSort>(
        icon: _q.descending ? DdIcons.arrowDown : DdIcons.arrowUpDown,
        label: _q.sort.labelIn(l),
        active: _q.sort != ProductSort.name || _q.descending,
        items: [for (final s in ProductSort.values) PMenuItem(s, s.labelIn(l))],
        // The date added starts newest first; the others A→Z / low→high.
        onSelected: (v) => _setQuery(v == _q.sort
            ? _q.copyWith(descending: !_q.descending)
            : _q.copyWith(sort: v, descending: v == ProductSort.created)),
        tooltip: l.prodSortTooltip,
      ),
      if (_q.isFiltered)
        PBtn(
          variant: DdButtonVariant.ghost,
          small: true,
          icon: DdIcons.x,
          label: l.commonReset,
          onPressed: _resetFilters,
        ),
    ];
    final summary = Row(mainAxisSize: MainAxisSize.min, children: [
      Text(count == null ? l.commonLoading : l.prodCountLabel('$count'),
          style: dd.type.bodySm.copyWith(color: c.textSecondary)),
      if (!_selectionMode) ...[
        const SizedBox(width: DdSpace.s8),
        PBtn(
          variant: DdButtonVariant.ghost,
          small: true,
          icon: DdIcons.checkCheck,
          label: l.prodSelect,
          onPressed: () => setState(() => _selectionMode = true),
        ),
      ],
    ]);
    return Container(
      padding: EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s12, compact ? DdSpace.s8 : DdSpace.s16, DdSpace.s8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
      child: LayoutBuilder(builder: (context, box) {
        final chipWrap = Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: chips,
        );
        // Wider list panes (desktop and the tablet master-detail list):
        // dd-filterbar — search with the count and «Выбрать» on the right,
        // the filter chips on the line below (they wrap, none hides off-edge).
        // A narrow list pane (a tablet with the card open beside it): the
        // search gets its own line, the count and «Выбрать» go under it —
        // side by side they squeezed the field to a few pixels.
        if (!compact && box.maxWidth < 440) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            searchRow,
            const SizedBox(height: DdSpace.s4),
            Align(alignment: Alignment.centerRight, child: summary),
            const SizedBox(height: DdSpace.s4),
            chipWrap,
          ]);
        }
        if (!compact) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: searchRow),
                ),
              ),
              const SizedBox(width: DdSpace.s12),
              summary,
            ]),
            const SizedBox(height: DdSpace.s8),
            chipWrap,
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.only(right: DdSpace.s8), child: searchRow),
          const SizedBox(height: DdSpace.s8),
          // Phones: one swipeable row (vertical space is scarce).
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final c in chips) ...[c, const SizedBox(width: DdSpace.s8)],
            ]),
          ),
          const SizedBox(height: DdSpace.s4),
          Align(alignment: Alignment.centerRight, child: summary),
        ]);
      }),
    );
  }

  /// «Не заполнено» with a count per gap. The cost gaps are only for those
  /// who see the cost; the icon turns amber while a money gap (cost, price)
  /// is there.
  Widget _gapChip(Map<ProductGap, int>? counts, {required bool photosLoaded, required bool canCost}) {
    final l = context.l10n;
    final c = context.dd.colors;
    final gaps = [for (final g in ProductGap.values) if (canCost || !g.needsCost) g];
    String? countOf(ProductGap g) {
      if (counts == null || (g == ProductGap.noPhoto && !photosLoaded)) return null;
      return '${counts[g] ?? 0}';
    }

    final money = counts != null && gaps.any((g) => g.notifies && (counts[g] ?? 0) > 0);
    return PMenuChip<ProductGap?>(
      key: const ValueKey('products-gap-filter'),
      icon: DdIcons.clipboardList,
      iconColor: _q.gap == null && money ? c.warningText : null,
      label: _q.gap?.labelIn(l) ?? l.prodGapFilter,
      active: _q.gap != null,
      tooltip: l.prodGapTooltip,
      items: [
        PMenuItem(null, l.prodGapAll),
        for (final g in gaps)
          PMenuItem(g, g.labelIn(l), key: ValueKey('products-gap-${g.name}'), trailing: countOf(g)),
      ],
      onSelected: (v) => _setQuery(_q.copyWith(gap: () => v)),
    );
  }

  static String _addedLabel(AppLocalizations l, int days) => switch (days) {
        1 => l.prodAddedToday,
        3 => l.prodAdded3,
        7 => l.prodAdded7,
        _ => l.prodAdded30,
      };

  /// «Выбрать все»: exactly the products of the current filter (not only
  /// the loaded page). [q] is the query the list shows — with the photo
  /// index, so «Без фото» selects only the products without a photo — and
  /// the selection becomes that set (products checked under another filter
  /// are not carried along).
  Future<void> _selectAll(ProductQuery q) async {
    final all = await ref.read(productsRepoProvider).listProducts(q.unlimited);
    if (!mounted) return;
    setState(() {
      _checked
        ..clear()
        ..addAll(all.map((p) => p.id));
      _selectionMode = true;
    });
  }

  // --------------------------------------------------------------- bulk bar

  Widget _bulkBar(bool canEdit, bool canPrices, ProductQuery q) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final ids = Set<String>.of(_checked);
    final none = ids.isEmpty;
    final buttons = <(DdIconData, String, VoidCallback?, String?)>[
      (DdIcons.folder, l.commonCategory, !canEdit || none ? null : () => _afterBulk(showBulkCategoryDialog(context, ref, ids)),
          canEdit ? null : l.prodNoEditPerm),
      (DdIcons.percent, l.prodPricesPercent, !canPrices || none ? null : () => _afterBulk(showBulkPriceDialog(context, ids)),
          canPrices ? null : l.prodNoPricePerm),
      (DdIcons.tag, l.prodPriceLabels, none ? null : () => showPriceLabelsDialog(context, ids), null),
      (DdIcons.fileText, l.prodSpecCardPrint, none ? null : () => _printSpecs(ids), null),
      (DdIcons.scan, l.prodGenBarcodes, !canEdit || none ? null : () => _afterBulk(generateBarcodesAction(context, ref, ids: ids)),
          canEdit ? null : l.prodNoEditPerm),
      (DdIcons.archive, l.prodToArchive, !canEdit || none ? null : () => _bulkActive(ids, false),
          canEdit ? null : l.prodNoEditPerm),
      (DdIcons.undo2, l.prodRestore, !canEdit || none ? null : () => _bulkActive(ids, true),
          canEdit ? null : l.prodNoEditPerm),
      (DdIcons.download, l.commonExport, none ? null : () => exportProductsCsv(context, ref, q, ids: ids), null),
    ];
    return Container(
      constraints: const BoxConstraints(minHeight: DdSizesTokens.rowHeader + DdSpace.s8),
      color: c.primarySubtle,
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s4),
      // By the bar's own width, not the window's: at 1024 with the product
      // card open the list pane is a phone's width.
      child: LayoutBuilder(builder: (context, bar) => Row(children: [
        PIconBtn(icon: DdIcons.x, tooltip: l.prodCancelSelection, onPressed: _exitSelection, color: c.primaryText),
        const SizedBox(width: DdSpace.s4),
        Text(l.prodSelectedCount('${ids.length}'), maxLines: 1, style: dd.type.label.copyWith(color: c.primaryText)),
        // A narrow bar: an icon (room for three more icons only).
        if (bar.maxWidth < 600)
          PIconBtn(
            key: const ValueKey('products-select-all'),
            icon: DdIcons.checkCheck,
            tooltip: l.prodSelectAll,
            onPressed: () => _selectAll(q),
            color: c.primaryText,
          )
        else ...[
          const SizedBox(width: DdSpace.s4),
          TextButton(
            key: const ValueKey('products-select-all'),
            onPressed: () => _selectAll(q),
            child: Text(l.prodSelectAll),
          ),
        ],
        const SizedBox(width: DdSpace.s8),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            if (box.maxWidth < 560) {
              // Phones: the two most frequent actions stay one tap away as
              // icon buttons (when there is room for them); the rest go to
              // the overflow menu.
              // Ценники, Категория
              final primary = box.maxWidth < 3 * kMinInteractiveDimension ? const <int>[] : const [2, 0];
              return Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                for (final i in primary)
                  IconButton(
                    tooltip: buttons[i].$4 ?? buttons[i].$2,
                    onPressed: buttons[i].$3,
                    icon: DdIcon(buttons[i].$1,
                        size: DdSizesTokens.iconMd, color: buttons[i].$3 == null ? c.textDisabled : c.primaryText),
                  ),
                PopupMenuButton<int>(
                  tooltip: l.commonActions,
                  icon: DdIcon(DdIcons.moreHorizontal, size: DdSizesTokens.iconMd, color: c.primaryText),
                  onSelected: (i) => buttons[i].$3?.call(),
                  itemBuilder: (_) => [
                    for (var i = 0; i < buttons.length; i++)
                      if (!primary.contains(i))
                        PopupMenuItem(
                          value: i,
                          enabled: buttons[i].$3 != null,
                          child: ListTile(
                            leading: DdIcon(buttons[i].$1, size: DdSizesTokens.iconMd),
                            title: Text(buttons[i].$2),
                          ),
                        ),
                  ],
                ),
              ]);
            }
            // Wider panes: every action stays visible; a second line when
            // they do not fit (a sideways scroll hid the first ones).
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: DdSpace.s4),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: DdSpace.s8,
                runSpacing: DdSpace.s8,
                children: [
                  for (final b in buttons)
                    Tooltip(
                      message: b.$4 ?? '',
                      child: PBtn(
                        variant: DdButtonVariant.secondary,
                        small: true,
                        icon: b.$1,
                        label: b.$2,
                        onPressed: b.$3,
                      ),
                    ),
                ],
              ),
            );
          }),
        ),
      ])),
    );
  }

  /// «Добавить вариант» from a row: on a wide screen the new product opens
  /// in the card pane, as after «Новый товар».
  Future<void> _addVariant(Product p) async {
    final id = await addVariantAction(context, ref, p);
    if (id != null && mounted && context.isWide) setState(() => _openId = id);
  }

  /// The row's «⋯» (phone shops): «Добавить вариант» for those who may edit
  /// products, «Печать характеристик» for everyone.
  Widget _rowMenu(Product p, bool canEdit) {
    final l = context.l10n;
    final c = context.dd.colors;
    Widget icon(DdIconData i) => DdIcon(i, size: DdSizesTokens.iconMd, color: c.textSecondary);
    return MenuAnchor(
      builder: (context, ctl, _) => PIconBtn(
        key: ValueKey('product-row-menu-${p.id}'),
        icon: DdIcons.moreHorizontal,
        tooltip: l.commonMore,
        onPressed: () => ctl.isOpen ? ctl.close() : ctl.open(),
      ),
      menuChildren: [
        if (canEdit)
          MenuItemButton(
            key: ValueKey('product-row-variant-${p.id}'),
            leadingIcon: icon(DdIcons.copyPlus),
            onPressed: () => _addVariant(p),
            child: Text(l.prodAddVariant),
          ),
        MenuItemButton(
          key: ValueKey('product-row-spec-card-${p.id}'),
          leadingIcon: icon(DdIcons.fileText),
          onPressed: () => showSpecCardDialog(context, [p]),
          child: Text(l.prodSpecCardPrint),
        ),
      ],
    );
  }

  /// «Печать характеристик» of the selected products (one PDF).
  Future<void> _printSpecs(Set<String> ids) async {
    final products = await ref.read(productsRepoProvider).byIds(ids);
    if (!mounted || products.isEmpty) return;
    await showSpecCardDialog(context, products);
  }

  Future<void> _afterBulk(Future<bool> f) async {
    if (await f && mounted) _exitSelection();
  }

  Future<void> _bulkActive(Set<String> ids, bool active) =>
      _afterBulk(archiveProductsAction(context, ref, ids, active));

  // ------------------------------------------------------------------- list

  Widget _list(AsyncValue<List<Product>> async, Map<String, Category> catById, bool canCost, bool canEdit,
      ProductQuery q, ({Set<String> ids, bool loaded}) photos, {bool rowMenu = false}) {
    final list = _last;
    final l = context.l10n;
    final c = context.dd.colors;
    if (async.hasError && !async.isLoading) {
      return ErrorView(error: async.error!, onRetry: () => ref.invalidate(productListProvider(q)));
    }
    if (list == null) return const LoadingView();
    if (list.isEmpty) {
      // Rows of the previous filter were empty: don't claim "nothing found"
      // for the new filter before its first result arrives.
      if (!async.hasValue) return const LoadingView();
      if (_q.isFiltered) {
        return SingleChildScrollView(
          child: DdEmptyState(
            kind: DdEmptyKind.noResults,
            title: l.commonNothingFound,
            message: _q.search.isEmpty ? l.prodTryOtherFilters : l.prodNoResultsFor(_q.search),
            actionLabel: l.prodResetFilters,
            onAction: _resetFilters,
          ),
        );
      }
      return SingleChildScrollView(
        child: DdEmptyState(
          title: l.prodCatalogEmpty,
          message: canEdit ? l.prodEmptyHintEditor : l.prodEmptyHintViewer,
          actionLabel: canEdit ? l.prodNewProduct : null,
          onAction: canEdit ? _create : null,
          secondaryActionLabel: canEdit ? l.prodImportCsv : null,
          onSecondaryAction: canEdit ? () => showImportDialog(context) : null,
        ),
      );
    }
    final hasMore = list.length >= _q.limit && _q.limit > 0;
    // While «Не заполнено» is on, each row tells what it is missing.
    List<ProductGap> gapsOf(Product p) => _q.gap == null
        ? const []
        : [
            for (final g in productGapsOf(
                price: p.price,
                cost: p.costPrice,
                barcode: p.barcode,
                categoryId: p.categoryId,
                hasPhoto: photos.ids.contains(p.id)))
              if ((canCost || !g.needsCost) && (g != ProductGap.noPhoto || photos.loaded)) g,
          ];
    return Stack(children: [
      ListView.builder(
        padding: const EdgeInsets.only(bottom: 88),
        itemCount: list.length + (hasMore ? 1 : 0),
        itemBuilder: (context, i) {
          if (i >= list.length) {
            _loadMore();
            return const Padding(
              padding: EdgeInsets.all(DdSpace.s16),
              child: Center(
                child: SizedBox.square(
                    dimension: DdSizesTokens.iconLg, child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            );
          }
          final p = list[i];
          return DecoratedBox(
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
            child: ProductRow(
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
              gaps: gapsOf(p),
              menu: rowMenu ? _rowMenu(p, canEdit) : null,
            ),
          );
        },
      ),
      if (async.isLoading)
        const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 2)),
    ]);
  }
}
