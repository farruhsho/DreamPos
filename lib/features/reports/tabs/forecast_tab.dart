import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/money.dart';
import '../../../core/permissions.dart';
import '../../../core/providers.dart';
import '../../../core/design/design.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m17_analytics/data/analytics.dart';
import '../../../modules/m17_analytics/data/report_table.dart';
import '../report_providers.dart';
import '../widgets/kpi.dart';
import '../widgets/report_table_view.dart';
import '../../../app/routes.dart' show AppRoutes;

String _num(double v, [int digits = 1]) => v.toStringAsFixed(digits).replaceAll('.', ',');

class ForecastTab extends ConsumerStatefulWidget {
  const ForecastTab({super.key});

  @override
  ConsumerState<ForecastTab> createState() => _ForecastTabState();
}

class _ForecastTabState extends ConsumerState<ForecastTab> {
  /// T chosen here; null = the «Автозаказ» setting [forecastTargetDaysProvider].
  int? _picked;
  bool _onlyAction = true;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final saved = ref.watch(forecastTargetDaysProvider);
    final horizon = _picked ?? saved;
    final lead = ref.watch(forecastLeadDaysProvider);
    final session = ref.watch(sessionProvider);
    final withCost = session?.can(Perm.viewCost) ?? false;
    final canBuy = session?.can(Perm.purchasing) ?? false;
    final data = ref.watch(forecastProvider(horizon));
    final dd = context.dd;

    return AsyncView<List<Forecast>>(
      value: data,
      onRetry: () => ref.invalidate(forecastProvider(horizon)),
      data: (all) {
        final withDemand = all.where((f) => f.hasDemand).toList();
        final risk = withDemand.where((f) => f.atRisk).toList();
        final out = withDemand.where((f) => f.outOfStock).length;
        final toOrder = all.where((f) => f.reorderQty > 0).toList();
        final orderCost = toOrder.fold<int>(0, (s, f) => s + f.reorderCost);
        final shown = _onlyAction ? all.where((f) => f.atRisk || f.reorderQty > 0).toList() : all;

        final table = RTable(
          title: l.repForecastTitle('$horizon'),
          subtitle: l.repAsOf(formatDateTime(DateTime.now())),
          columns: [
            RCol(l.commonProduct),
            RCol(l.commonStock, numeric: true),
            RCol(l.repColSalesPerDay, numeric: true, tooltip: l.repColSalesPerDayTooltip),
            RCol(l.repColTrend7, numeric: true, tooltip: l.repColTrend7Tooltip),
            RCol(l.repColCover, numeric: true),
            RCol(l.repColRunsOut),
            RCol(l.repColToOrder, numeric: true),
            if (withCost) RCol(l.repColOrderSum, numeric: true),
            RCol(l.commonStatus),
          ],
          rows: [
            for (final f in shown)
              [
                RCell(f.row.name),
                RCell.qty(f.row.stock, f.row.unit, l),
                RCell(f.hasDemand ? '${_num(f.avgDaily, f.avgDaily < 1 ? 2 : 1)} ${Qty.unitLabel(f.row.unit, l)}' : '—',
                    sort: f.avgDaily, csv: _num(f.avgDaily, 3)),
                RCell(
                  f.hasDemand ? '${f.trendPct >= 0 ? '+' : '−'}${_num(f.trendPct.abs(), 0)}%' : '—',
                  sort: f.trendPct,
                  textTone: !f.hasDemand || f.trendPct.abs() < 10
                      ? null
                      : f.trendPct > 0
                          ? DdTone.success
                          : DdTone.danger,
                ),
                RCell(f.daysOfCover == null ? '∞' : l.repDaysShort(_num(f.daysOfCover!, f.daysOfCover! < 10 ? 1 : 0)),
                    sort: f.daysOfCover ?? 1e9, csv: f.daysOfCover == null ? '' : _num(f.daysOfCover!)),
                RCell(f.stockoutDate == null ? '—' : f.outOfStock ? l.repAlreadyOut : formatDate(f.stockoutDate!),
                    sort: f.stockoutDate?.millisecondsSinceEpoch ?? 1 << 52,
                    textTone: f.hasDemand && (f.outOfStock || f.atRisk) ? DdTone.danger : null),
                RCell.qty(f.reorderQty, f.row.unit, l),
                if (withCost) RCell.money(f.reorderCost),
                f.outOfStock && f.hasDemand
                    ? RCell(l.repOutOfStock, sort: 0, tone: DdTone.danger)
                    : f.atRisk
                        ? RCell(l.repRisk, sort: 1, tone: DdTone.warning)
                        : f.hasDemand
                            ? RCell(l.repNormal, sort: 2, tone: DdTone.success)
                            : RCell(l.repNoSalesShort, sort: 3, tone: DdTone.neutral),
              ],
          ],
        );

        return ReportTabList(children: [
          ResponsiveGrid(minTile: 160, maxColumns: 4, children: [
            KpiTile(
              label: l.repRunOutIn7,
              value: '${risk.length - out}',
              icon: Icons.warning_amber_rounded, // lucide: alert-triangle
            ),
            KpiTile(
              label: l.repOutButWanted,
              value: '$out',
              icon: Icons.remove_shopping_cart_outlined, // lucide: package-x
            ),
            KpiTile(
              label: l.repItemsToOrder,
              value: '${toOrder.length}',
              icon: Icons.add_shopping_cart, // lucide: cart
            ),
            if (withCost)
              KpiTile(
                label: l.repOrderSumAtCost,
                value: Money.format(orderCost),
                icon: Icons.account_balance_wallet_outlined, // lucide: wallet
              ),
          ]),
          // Formula help: open on wide screens, collapsed on phones where it
          // would push the table a whole screen down.
          DdCard(
            padding: EdgeInsets.zero,
            child: Theme(
              data: Theme.of(context).copyWith(
                dividerColor: Colors.transparent,
                // icon then title 12 apart, as in the artboard card head
                listTileTheme: Theme.of(context).listTileTheme.copyWith(
                      minLeadingWidth: 0,
                      horizontalTitleGap: DdSpace.s12,
                    ),
              ),
              child: ExpansionTile(
                key: ValueKey('forecast-help-${context.isCompact}'),
                initiallyExpanded: !context.isCompact,
                shape: const Border(),
                collapsedShape: const Border(),
                tilePadding: const EdgeInsets.symmetric(horizontal: DdSpace.s20),
                minTileHeight: DdSizesTokens.rowPos,
                iconColor: dd.colors.textSecondary,
                collapsedIconColor: dd.colors.textSecondary,
                leading: DdIcon(DdIcons.lightbulb, size: DdSizesTokens.iconSm, color: dd.colors.primaryText),
                title: Text(l.repForecastHow, style: dd.type.heading3.copyWith(color: dd.colors.textPrimary)),
                childrenPadding: const EdgeInsets.fromLTRB(DdSpace.s20, 0, DdSpace.s20, DdSpace.s16),
                expandedAlignment: Alignment.centerLeft,
                children: [
                  Text(
                    l.repForecastHelp('$horizon', '$forecastRiskDays', '$lead'),
                    style: dd.type.bodySm.copyWith(color: dd.colors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          ReportTableCard(
            table: table,
            initialSort: 4,
            initialAscending: true,
            emptyText: _onlyAction
                ? l.repNothingToOrder('$horizon')
                : l.repNoTrackedProducts,
            header: ReportFilterBar(children: [
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  style: reportSegmentedStyle(context),
                  segments: [
                    for (final d in ({7, 14, 30, saved}.toList()..sort()))
                      ButtonSegment(value: d, label: Text(l.repDaysShort('$d'))),
                  ],
                  selected: {horizon},
                  onSelectionChanged: (s) => setState(() => _picked = s.first),
                ),
                FilterChip(
                  showCheckmark: false,
                  label: Text(l.repOnlyToOrder),
                  selected: _onlyAction,
                  onSelected: (v) => setState(() => _onlyAction = v),
                ),
                if (canBuy && toOrder.isNotEmpty)
                  DdButton(
                    variant: DdButtonVariant.secondary,
                    size: DdButtonSize.sm,
                    onPressed: () => context.go(AppRoutes.purchasing),
                    icon: Icons.local_shipping_outlined, // lucide: truck
                    label: l.repGoToPurchasing,
                  ),
              ]),
          ),
        ]);
      },
    );
  }
}
