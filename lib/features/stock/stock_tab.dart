import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/product_hooks.dart';
import '../../core/widgets/widgets.dart';
import '../catalog/product_ui.dart' show PMenuChip, PMenuItem;
import '../catalog/product_widgets.dart' show CategoryDot;
import '../../modules/m06_stock/application/imei_providers.dart' show imeiTrackedProductsProvider;
import '../../modules/m06_stock/application/inventory_logic.dart';
import '../../modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;
import 'imei_add.dart';
import 'stock_dialogs.dart';
import 'stock_ui.dart';
import '../../l10n/l10n.dart';

/// Filter chips: a wrapping group on wide screens, a single horizontally
/// scrolling row (`dd-chip-rail`) on phones so filters don't eat the list's
/// vertical space.
class InvChipBar extends StatelessWidget {
  const InvChipBar({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (!context.isCompact) return Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: children);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: DdSpace.s8), children[i]],
        ],
      ),
    );
  }
}

// Column widths of the wide table (STK-01).
const double _wCost = 120;
const double _wPrice = 120;
const double _wValue = 140;
const double _wStock = 110;
const double _wState = 150;
const double _wMenu = 40;
const double _wideTable = 820;

/// «Остатки» ↔ STK-01: KPI strip, then one list card with the filter bar,
/// table header, rows and a totals footer.
class StockTab extends ConsumerStatefulWidget {
  const StockTab({super.key});
  @override
  ConsumerState<StockTab> createState() => _StockTabState();
}

class _StockTabState extends ConsumerState<StockTab> {
  String _q = '';
  StockFilter _filter = StockFilter.all;
  String? _categoryId;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final session = ref.watch(sessionProvider);
    final canCost = session?.can(Perm.viewCost) ?? false;
    final cats = ref.watch(invCategoriesProvider).value ?? const <Category>[];
    final catNames = {for (final c in cats) c.id: c.name};
    final gap = context.isCompact ? DdSpace.s16 : DdSpace.s24;
    return AsyncView(
      value: ref.watch(invProductsProvider),
      onRetry: () => ref.invalidate(invProductsProvider),
      data: (all) {
        final tracked = all.where((p) => p.trackStock).toList();
        final inCat = _categoryId == null ? tracked : tracked.where((p) => p.categoryId == _categoryId).toList();
        final val = StockValuation.of(inCat);
        final shown = inCat.where((p) => matchesStockFilter(p, _filter) && matchesQuery(p, _q)).toList();
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _summary(val, canCost)),
            SliverToBoxAdapter(child: SizedBox(height: gap)),
            if (tracked.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: DdListCard(
                  child: DdEmptyState(
                    title: l.invNoProductsTitle,
                    message: l.invNoProductsMessage,
                  ),
                ),
              )
            else
              DecoratedSliver(
                decoration: ddListCardDecoration(context),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(child: _filters(cats, val, shown.length, inCat.length)),
                    if (shown.isEmpty)
                      SliverToBoxAdapter(
                        child: DdEmptyState(
                          kind: DdEmptyKind.noResults,
                          title: l.commonNothingFound,
                          message: l.invChangeFiltersOrQuery,
                        ),
                      )
                    else ...[
                      SliverToBoxAdapter(child: _header(canCost)),
                      SliverList.builder(
                        itemCount: shown.length,
                        itemBuilder: (_, i) => _StockRow(
                          p: shown[i],
                          category: catNames[shown[i].categoryId],
                          canCost: canCost,
                          last: i == shown.length - 1,
                        ),
                      ),
                      SliverToBoxAdapter(child: _footer(shown, canCost)),
                    ],
                  ],
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: DdSpace.s24)),
          ],
        );
      },
    );
  }

  Widget _header(bool canCost) {
    final l = context.l10n;
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < _wideTable) return const SizedBox.shrink();
        return DdTableHeadRow(
          trailingWidth: _wMenu,
          cells: [
            DdHeadCell(l.commonProduct),
            if (canCost) DdHeadCell(l.commonCost, width: _wCost, numeric: true),
            DdHeadCell(l.commonPrice, width: _wPrice, numeric: true),
            if (canCost) DdHeadCell(l.invStockValue, width: _wValue, numeric: true),
            DdHeadCell(l.commonStock, width: _wStock, numeric: true),
            DdHeadCell(l.commonStatus, width: _wState),
          ],
        );
      },
    );
  }

  /// `tfoot`: totals of the filtered rows (presentational).
  Widget _footer(List<Product> shown, bool canCost) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    var qty = 0.0;
    var value = 0;
    for (final p in shown) {
      qty += p.stockQty;
      if (p.stockQty > 0) value += lineValue(p.stockQty, p.costPrice);
    }
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= _wideTable;
      return Container(
        constraints: const BoxConstraints(minHeight: DdSizesTokens.rowComfortable),
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
        foregroundDecoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.borderDefault)),
        ),
        decoration: BoxDecoration(
          color: c.surface2,
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(DdRadius.lg)),
        ),
        child: Row(children: [
          Expanded(
            child: Text(
              l.invTotalsLine('${shown.length}', Qty.format(qty)),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: t.bodyStrong.copyWith(color: c.textSecondary),
            ),
          ),
          if (wide && canCost) ...[
            const SizedBox(width: _wCost + DdSpace.s12),
            const SizedBox(width: _wPrice + DdSpace.s12),
            DdNumCell(Money.format(value), width: _wValue, strong: true),
            const SizedBox(width: _wStock + _wState + 2 * DdSpace.s12 + _wMenu),
          ] else if (canCost)
            Text(Money.format(value), style: t.numericStrong.copyWith(color: c.textPrimary)),
        ]),
      );
    });
  }

  Widget _summary(StockValuation v, bool canCost) {
    final l = context.l10n;
    return LayoutBuilder(
      builder: (context, c) {
        final compact = c.maxWidth < 560;
        final margin = canCost ? l.invPotentialMargin(Money.format(v.potentialMargin)) : null;
        final costCard = DdKpiCard(
          label: l.invStockAtCost,
          icon: DdIcons.wallet,
          value: Money.format(v.costValue),
          foot: compact ? null : '${l.invStockAtRetail}: ${Money.format(v.retailValue)}',
          compact: compact,
        );
        final retailCard = DdKpiCard(
          label: l.invStockAtRetail,
          icon: DdIcons.tag,
          value: Money.format(v.retailValue),
          foot: compact ? null : margin,
          compact: compact,
        );
        final positions = DdKpiCard(
          label: l.invPositionsTracked,
          icon: DdIcons.package,
          value: '${v.positions}',
          compact: compact,
        );
        final attention = DdKpiCard(
          label: l.invNeedAttention,
          icon: DdIcons.alertTriangle,
          compact: compact,
          child: _Buckets(
            v: v,
            compact: compact,
            onPick: (f) => setState(() => _filter = f),
          ),
        );
        final cards = <Widget>[
          canCost ? costCard : retailCard,
          positions,
          attention,
          if (canCost) retailCard,
        ];
        final flexes = canCost ? const [14, 10, 14, 10] : const [12, 10, 14];
        if (compact) return DdKpiStrip(cards: cards, columns: 2, gap: DdSpace.s8);
        final cols = c.maxWidth >= 1100 ? cards.length : 2;
        return DdKpiStrip(cards: cards, columns: cols, flexes: flexes);
      },
    );
  }

  Widget _filters(List<Category> cats, StockValuation v, int shown, int total) {
    int count(StockFilter f) => switch (f) {
      StockFilter.all => v.positions,
      StockFilter.low => v.lowCount,
      StockFilter.out => v.outCount,
      StockFilter.negative => v.negativeCount,
    };
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    // `dd-chip` «Категория ▾» like the products filter bar.
    final selectedCat = cats.where((c) => c.id == _categoryId).firstOrNull;
    final catField = PMenuChip<String?>(
      icon: DdIcons.folder,
      leading: selectedCat == null ? null : CategoryDot(color: selectedCat.color, size: 8),
      label: selectedCat?.name ?? l.invAllCategories,
      tooltip: l.commonCategory,
      active: selectedCat != null,
      items: [
        PMenuItem(null, l.invAllCategories),
        for (final c in cats) PMenuItem(c.id, c.name, leading: CategoryDot(color: c.color)),
      ],
      onSelected: (v) => setState(() => _categoryId = v),
    );
    final search = SearchField(dense: true, hint: l.invSearchHint, onChanged: (v) => setState(() => _q = v));
    final chips = InvChipBar(
      children: [
        for (final f in StockFilter.values)
          ddFilterChip(
            context,
            label: Text('${f.labelIn(l)} (${count(f)})'),
            selected: _filter == f,
            onSelected: (_) => setState(() => _filter = f),
          ),
      ],
    );
    final summary = Text(
      '$shown / $total',
      style: t.bodySm.merge(t.numeric).copyWith(color: c.textTertiary),
    );
    return DdFilterBar(
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth < 600) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                search,
                const SizedBox(height: DdSpace.s8),
                Align(alignment: AlignmentDirectional.centerStart, child: catField),
                const SizedBox(height: DdSpace.s8),
                chips,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: search),
                  const SizedBox(width: DdSpace.s12),
                  catField,
                ],
              ),
              const SizedBox(height: DdSpace.s12),
              Row(children: [Expanded(child: chips), const SizedBox(width: DdSpace.s12), summary]),
            ],
          );
        },
      ),
    );
  }
}

/// «Требуют внимания»: three tappable buckets (`stk-bucket`): low, out,
/// negative. A tap sets the matching state filter.
class _Buckets extends StatelessWidget {
  const _Buckets({required this.v, required this.onPick, required this.compact});
  final StockValuation v;
  final ValueChanged<StockFilter> onPick;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    Widget bucket(StockFilter f, int n, Color color, String label, DdTone tone) => InkWell(
      onTap: () => onPick(f),
      borderRadius: DdRadius.borderMd,
      splashFactory: NoSplash.splashFactory,
      child: Padding(
        padding: const EdgeInsets.only(right: DdSpace.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$n', style: (compact ? t.kpiSm : t.kpi).copyWith(color: n == 0 ? c.textTertiary : color)),
            DdStateDot(label, tone: tone),
          ],
        ),
      ),
    );
    final buckets = [
      bucket(StockFilter.low, v.lowCount, c.warningText, l.invFilterLow, DdTone.warning),
      bucket(StockFilter.out, v.outCount, c.textPrimary, l.invStatusOut, DdTone.neutral),
      bucket(StockFilter.negative, v.negativeCount, c.moneyNegative, l.invFilterNegative, DdTone.danger),
    ];
    // Phones (half-width card): the three buckets share one line.
    if (compact) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final (i, b) in buckets.indexed) ...[if (i > 0) const SizedBox(width: DdSpace.s12), b],
          ],
        ),
      );
    }
    return Wrap(
      spacing: DdSpace.s20,
      runSpacing: DdSpace.s4,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: buckets,
    );
  }
}

class _StockRow extends ConsumerWidget {
  const _StockRow({required this.p, required this.category, required this.canCost, required this.last});
  final Product p;
  final String? category;
  final bool canCost;
  final bool last;

  Color _qtyColor(DdColors c) {
    if (isNegative(p)) return c.moneyNegative;
    if (isOut(p)) return c.textTertiary;
    if (isLow(p)) return c.warningText;
    return c.textPrimary;
  }

  /// Pill / dot of the stock state (`Состояние` column).
  Widget _state(AppLocalizations l) {
    if (isNegative(p)) return DdStatusPill(label: l.invFilterNegative, tone: DdTone.danger);
    if (isOut(p)) return DdStatusPill(label: l.invFilterOut, tone: DdTone.neutral);
    if (isLow(p)) {
      return DdStatusPill(
        label: '${l.invFilterLow} · ${l.invMinShort(Qty.format(p.minStock))}',
        tone: DdTone.warning,
      );
    }
    return DdStateDot(l.prodStockIn);
  }

  /// One-word state under the stock number on narrow rows (`ct-stock`).
  (String, Color)? _word(AppLocalizations l, DdColors c) {
    if (isNegative(p)) return (l.invFilterNegative, c.dangerText);
    if (isOut(p)) return (l.invStatusOut, c.textTertiary);
    if (isLow(p)) return (l.invFilterLow, c.warningText);
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    // «Добавить IMEI»: a phone of a phone shop (tracked, or named by the
    // phone chips), for those who may receive goods.
    final imei = ref.watch(phoneShopProvider) &&
        canAddImei(ref) &&
        ((ref.watch(imeiTrackedProductsProvider).value?.contains(p.id) ?? false) ||
            ref.watch(phoneNameReaderProvider)?.call(p.name) != null);
    final menu = PopupMenuButton<String>(
      tooltip: l.commonActions,
      icon: DdIcon(DdIcons.moreHorizontal, size: DdSizesTokens.iconSm, color: c.textSecondary),
      style: IconButton.styleFrom(
        minimumSize: const Size.square(32),
        fixedSize: const Size.square(32),
        padding: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderMd),
      ),
      onSelected: (a) {
        switch (a) {
          case 'in':
            showQuickReceiptDialog(context, p);
          case 'off':
            showWriteOffDialog(context, p);
          case 'adj':
            showAdjustDialog(context, ref, p);
          case 'hist':
            showProductHistoryDialog(context, p);
          case 'imei':
            showAddImeiDialog(context, ref, p);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'in',
          child: ListTile(leading: const DdIcon(DdIcons.truck), title: Text(l.invReceipt)),
        ),
        PopupMenuItem(
          value: 'off',
          child: ListTile(leading: const DdIcon(DdIcons.packageMinus), title: Text(l.invWriteoff)),
        ),
        PopupMenuItem(
          value: 'adj',
          child: ListTile(leading: const DdIcon(DdIcons.sliders), title: Text(l.invAdjustment)),
        ),
        PopupMenuItem(
          value: 'hist',
          child: ListTile(leading: const DdIcon(DdIcons.history), title: Text(l.invMovements)),
        ),
        // Phones already in stock without IMEIs (phone shops).
        if (imei)
          PopupMenuItem(
            key: ValueKey('stock-add-imei-${p.id}'),
            value: 'imei',
            child: ListTile(leading: const DdIcon(DdIcons.scan), title: Text(l.imeiAddTitle)),
          ),
      ],
    );
    final sub = [
      if (p.sku != null) l.invSkuShort(p.sku!),
      if (p.barcode != null) p.barcode!,
      ?category,
      if (p.minStock > 0) l.invMinShort(Qty.format(p.minStock)),
      if (!p.isActive) l.invInactive,
    ].join(' · ');
    final qtyColor = _qtyColor(c);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= _wideTable;
        if (wide) {
          return DdTableRow(
            minHeight: DdSizesTokens.rowPos,
            divider: !last,
            onTap: () => showProductHistoryDialog(context, p),
            children: [
              Expanded(child: DdTitleCell(p.name, sub: sub)),
              if (canCost)
                DdNumCell(Money.format(p.costPrice), width: _wCost, color: c.textSecondary),
              DdNumCell(Money.format(p.price), width: _wPrice),
              if (canCost)
                DdNumCell(
                  Money.format(p.stockQty > 0 ? lineValue(p.stockQty, p.costPrice) : 0),
                  width: _wValue,
                ),
              DdNumCell(Qty.format(p.stockQty, p.unit), width: _wStock, strong: true, color: qtyColor),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: DdSpace.s12),
                child: SizedBox(
                  width: _wState,
                  child: Align(alignment: AlignmentDirectional.centerStart, child: _state(l)),
                ),
              ),
              SizedBox(width: _wMenu, child: Center(child: menu)),
            ],
          );
        }
        final word = _word(l, c);
        return DdTableRow(
          minHeight: DdSizesTokens.rowPos,
          divider: !last,
          horizontalPadding: DdSpace.s16,
          onTap: () => showProductHistoryDialog(context, p),
          children: [
            Expanded(child: DdTitleCell(p.name, sub: sub, maxLines: 2)),
            const SizedBox(width: DdSpace.s12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(Qty.format(p.stockQty, p.unit), style: t.numericStrong.copyWith(color: qtyColor)),
                if (word != null) Text(word.$1, style: t.caption.copyWith(color: word.$2)),
              ],
            ),
            const SizedBox(width: DdSpace.s4),
            menu,
          ],
        );
      },
    );
  }
}
