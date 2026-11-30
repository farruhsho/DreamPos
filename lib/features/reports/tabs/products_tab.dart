import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../core/money.dart';
import '../../../core/permissions.dart';
import '../../../core/providers.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m17_analytics/data/analytics.dart';
import '../../../modules/m17_analytics/data/report_queries.dart';
import '../../../modules/m17_analytics/data/report_table.dart';
import '../report_providers.dart';
import '../widgets/charts.dart';
import '../widgets/kpi.dart';
import '../widgets/report_table_view.dart';

/// ABC class tone: A is primary, B and C neutral (`an-cls`).
DdTone abcTone(AbcClass c) => c == AbcClass.a ? DdTone.primary : DdTone.neutral;

/// `an-cls`: a 24×20 class badge «A» / «B» / «C».
class AbcMark extends StatelessWidget {
  const AbcMark(this.c, {super.key});
  final AbcClass c;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final col = dd.colors;
    final a = c == AbcClass.a;
    return Container(
      width: 24,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: a ? col.primarySubtle : col.surface2,
        borderRadius: DdRadius.borderXs,
        border: Border.all(color: a ? col.primaryBorder : col.borderDefault),
      ),
      child: Text(
        c.label,
        style: dd.type.caption.copyWith(
          fontWeight: FontWeight.w600,
          color: a ? col.primaryText : col.textSecondary,
        ),
      ),
    );
  }
}

class ProductsTab extends ConsumerStatefulWidget {
  const ProductsTab({super.key});

  @override
  ConsumerState<ProductsTab> createState() => _ProductsTabState();
}

class _ProductsTabState extends ConsumerState<ProductsTab> {
  bool _byCategory = false;
  AbcClass? _abc;
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final period = ref.watch(reportPeriodProvider);
    final withCost = ref.watch(sessionProvider)?.can(Perm.viewCost) ?? false;
    // `dd-segmented`, no icons (the artboard tabs have none)
    final switcher = Align(
      alignment: AlignmentDirectional.centerStart,
      child: SegmentedButton<bool>(
        showSelectedIcon: false,
        style: reportSegmentedStyle(context),
        segments: [
          ButtonSegment(value: false, label: Text(l.repByProducts)),
          ButtonSegment(value: true, label: Text(l.repByCategories)),
        ],
        selected: {_byCategory},
        onSelectionChanged: (s) => setState(() => _byCategory = s.first),
      ),
    );

    if (_byCategory) {
      final cats = ref.watch(byCategoryProvider(period));
      return AsyncView<List<CategoryRow>>(
        value: cats,
        data: (list) {
          final total = list.fold<int>(0, (s, c) => s + c.revenue);
          final table = RTable(
            title: l.repSalesByCategory,
            subtitle: period.labelIn(l),
            columns: [
              RCol(l.commonCategory),
              RCol(l.repColProducts, numeric: true),
              RCol(l.repColQty, numeric: true),
              RCol(l.repColRevenue, numeric: true),
              if (withCost) ...[
                RCol(l.commonCost, numeric: true),
                RCol(l.repProfit, numeric: true),
                RCol(l.repMargin, numeric: true),
              ],
              RCol(l.repColRevenueShare, numeric: true),
            ],
            rows: [
              for (final c in list)
                [
                  RCell(c.name),
                  RCell.integer(c.products),
                  RCell.qty(c.qty),
                  RCell.money(c.revenue),
                  if (withCost) ...[
                    RCell.money(c.cost),
                    RCell(Money.format(c.profit),
                        sort: c.profit,
                        csv: Money.toInput(c.profit).replaceAll('.', ','),
                        textTone: c.profit < 0 ? DdTone.danger : null),
                    RCell.percent(c.marginPct),
                  ],
                  RCell.percent(total == 0 ? 0 : c.revenue * 100 / total),
                ],
            ],
          );
          int metric(CategoryRow c) => withCost ? c.profit : c.revenue;
          final shareBase = list.fold<int>(0, (s, c) => s + (metric(c) > 0 ? metric(c) : 0));
          String share(int v) =>
              '${(shareBase == 0 || v <= 0 ? 0 : v * 100 / shareBase).toStringAsFixed(0)}%';
          return ReportTabList(children: [
            switcher,
            if (list.isNotEmpty)
              DdCard(
                title: withCost ? l.repProfitByCategory : l.repRevenueByCategory,
                subtitle: period.labelIn(l),
                child: ShareBars(relativeToMax: true, items: [
                  for (final c in list.take(10))
                    ShareItem(c.name, metric(c),
                        trailing: '${Money.format(metric(c))} · ${share(metric(c))}'),
                ]),
              ),
            ReportTableCard(key: const ValueKey('categories-table'), table: table, initialSort: 3),
          ]);
        },
      );
    }

    final products = ref.watch(byProductProvider(period));
    return AsyncView<List<ProductRow>>(
      value: products,
      data: (list) {
        final abc = abcClassify(list.map((p) => MapEntry(p.id, p.revenue)));
        final total = list.fold<int>(0, (s, p) => s + p.revenue);
        final counts = {for (final c in AbcClass.values) c: 0};
        final revenueBy = {for (final c in AbcClass.values) c: 0};
        for (final p in list) {
          final c = abc[p.id]!;
          counts[c] = counts[c]! + 1;
          revenueBy[c] = revenueBy[c]! + p.revenue;
        }
        final q = _q.toLowerCase();
        final filtered = list
            .where((p) => (_abc == null || abc[p.id] == _abc) &&
                (q.isEmpty || p.name.toLowerCase().contains(q)))
            .toList();
        final table = RTable(
          title: l.repSalesByProduct,
          subtitle: period.labelIn(l),
          columns: [
            RCol(l.commonProduct),
            RCol(l.commonCategory),
            RCol(l.repColQty, numeric: true),
            RCol(l.repColRevenue, numeric: true),
            if (withCost) ...[
              RCol(l.commonCost, numeric: true),
              RCol(l.repProfit, numeric: true),
              RCol(l.repMargin, numeric: true),
            ],
            RCol(l.repColShare, numeric: true),
            RCol('ABC', tooltip: l.repAbcTooltip),
          ],
          rows: [
            for (final p in filtered)
              [
                RCell(p.name),
                RCell(p.categoryName ?? '—'),
                RCell.qty(p.qty, p.unit, l),
                RCell.money(p.revenue),
                if (withCost) ...[
                  RCell.money(p.cost),
                  RCell(Money.format(p.profit),
                      sort: p.profit,
                      csv: Money.toInput(p.profit).replaceAll('.', ','),
                      textTone: p.profit < 0 ? DdTone.danger : null),
                  RCell('${p.marginPct.toStringAsFixed(1).replaceAll('.', ',')}%',
                      sort: p.marginPct,
                      csv: p.marginPct.toStringAsFixed(1).replaceAll('.', ','),
                      textTone: p.revenue > 0 && p.marginPct < 5 ? DdTone.danger : null),
                ],
                RCell.percent(total == 0 ? 0 : p.revenue * 100 / total),
                RCell(abc[p.id]!.label, sort: abc[p.id]!.index, tone: abcTone(abc[p.id]!)),
              ],
          ],
        );
        return ReportTabList(children: [
          switcher,
          ResponsiveGrid(minTile: 220, maxColumns: 3, children: [
            for (final c in AbcClass.values)
              _AbcCard(
                c: c,
                label: l.repAbcClass(c.label, c.hintIn(l)),
                value: l.repProductsShort('${counts[c]}'),
                hint: '${Money.format(revenueBy[c]!)} · '
                    '${l.repRevenueSharePct((total == 0 ? 0 : revenueBy[c]! * 100 / total).toStringAsFixed(0))}',
                selected: _abc == c,
                onTap: () => setState(() => _abc = _abc == c ? null : c),
              ),
          ]),
          ReportTableCard(
            key: const ValueKey('products-table'),
            table: table,
            initialSort: 3,
            emptyText: list.isEmpty ? l.repNoSales : l.commonNothingFound,
            header: ReportFilterBar(children: [
              SizedBox(
                // full width on phones, a compact field next to the chips otherwise
                width: context.isCompact ? double.infinity : 280,
                child: SearchField(hint: l.repSearchProduct, onChanged: (v) => setState(() => _q = v)),
              ),
              ChoiceChip(
                label: Text(l.commonAll),
                showCheckmark: false,
                selected: _abc == null,
                onSelected: (_) => setState(() => _abc = null),
              ),
              for (final c in AbcClass.values)
                ChoiceChip(
                  label: Text('${c.label} (${counts[c]})'),
                  showCheckmark: false,
                  tooltip: c.hintIn(l),
                  selected: _abc == c,
                  onSelected: (_) => setState(() => _abc = _abc == c ? null : c),
                ),
            ]),
          ),
        ]);
      },
    );
  }
}

/// ABC class KPI card: label row with the `an-cls` badge on the right, count
/// in `kpi`, revenue and share as the comparison line; tapping filters the
/// table by the class.
class _AbcCard extends StatelessWidget {
  const _AbcCard({
    required this.c,
    required this.label,
    required this.value,
    required this.hint,
    required this.selected,
    required this.onTap,
  });
  final AbcClass c;
  final String label;
  final String value;
  final String hint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final col = dd.colors;
    final phone = MediaQuery.sizeOf(context).width < DdBreakpoints.tablet;
    return Semantics(
      selected: selected,
      child: DdCard(
        onTap: onTap,
        semanticLabel: label,
        padding: const EdgeInsets.all(DdSpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: dd.type.label.copyWith(color: selected ? col.primaryText : col.textSecondary),
                ),
              ),
              const SizedBox(width: DdSpace.s8),
              AbcMark(c),
            ]),
            const SizedBox(height: DdSpace.s8),
            Text(value, style: (phone ? dd.type.kpiSm : dd.type.kpi).copyWith(color: col.textPrimary)),
            const SizedBox(height: DdSpace.s4),
            Text(hint, style: dd.type.caption.merge(dd.type.numeric).copyWith(color: col.textTertiary)),
          ],
        ),
      ),
    );
  }
}
