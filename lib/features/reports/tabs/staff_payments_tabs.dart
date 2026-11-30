import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../core/money.dart';
import '../../../core/widgets/widgets.dart';
import '../../../modules/m08_pos/domain/sale_service.dart' show paymentMethodLabel;
import '../../../l10n/l10n.dart';
import '../../../modules/m17_analytics/data/gift_sales_report.dart';
import '../../../modules/m17_analytics/data/period.dart';
import '../../../modules/m17_analytics/data/report_queries.dart';
import '../../../modules/m17_analytics/data/report_table.dart';
import '../report_providers.dart';
import '../widgets/charts.dart';
import '../widgets/kpi.dart';
import '../widgets/report_table_view.dart';

class StaffTab extends ConsumerStatefulWidget {
  const StaffTab({super.key});

  @override
  ConsumerState<StaffTab> createState() => _StaffTabState();
}

class _StaffTabState extends ConsumerState<StaffTab> {
  StaffGrouping _g = StaffGrouping.cashier;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final period = ref.watch(reportPeriodProvider);
    final rows = ref.watch(byStaffProvider((period, _g)));
    return AsyncView<List<StaffRow>>(
      value: rows,
      data: (list) {
        final total = list.fold<StaffRow>(
            StaffRow(userId: null, name: l.commonTotal),
            (a, r) => StaffRow(
                userId: null,
                name: l.commonTotal,
                receipts: a.receipts + r.receipts,
                revenue: a.revenue + r.revenue,
                discounts: a.discounts + r.discounts,
                returnsTotal: a.returnsTotal + r.returnsTotal,
                returnsCount: a.returnsCount + r.returnsCount,
                voids: a.voids + r.voids));
        List<RCell> cells(StaffRow r, {bool isTotal = false}) => [
              RCell(r.name),
              RCell.integer(r.receipts),
              RCell.money(r.revenue),
              RCell.money(r.avgCheck),
              RCell(
                '${Money.format(r.discounts)}'
                '${r.revenue + r.discounts > 0 ? ' (${(r.discounts * 100 / (r.revenue + r.discounts)).toStringAsFixed(1).replaceAll('.', ',')}%)' : ''}',
                sort: r.discounts,
                csv: Money.toInput(r.discounts).replaceAll('.', ','),
              ),
              RCell('${Money.format(r.returnsTotal)} (${r.returnsCount})',
                  sort: r.returnsTotal, csv: Money.toInput(r.returnsTotal).replaceAll('.', ',')),
              // voided receipts stand out (`an-dev`): warning text when any
              RCell('${r.voids}',
                  sort: r.voids, csv: '${r.voids}', textTone: !isTotal && r.voids > 0 ? DdTone.warning : null),
              RCell.money(r.net),
            ];
        final table = RTable(
          title: _g == StaffGrouping.cashier ? l.repSalesByCashier : l.repSalesBySeller,
          subtitle: period.labelIn(l),
          columns: [
            RCol(l.commonEmployee),
            RCol(l.repReceipts, numeric: true),
            RCol(l.repTabSales, numeric: true),
            RCol(l.repAvgCheck, numeric: true),
            RCol(l.repDiscounts, numeric: true, tooltip: l.repStaffDiscountsTooltip),
            RCol(l.repReturns, numeric: true, tooltip: l.repStaffReturnsTooltip),
            RCol(l.repColVoidedShort, numeric: true, tooltip: l.repVoidedReceipts),
            RCol(l.repNetRevenue, numeric: true),
          ],
          rows: [for (final r in list) cells(r)],
          totals: list.isEmpty ? null : cells(total, isTotal: true),
        );
        final netTotal = list.fold<int>(0, (s, r) => s + (r.net > 0 ? r.net : 0));
        return ReportTabList(children: [
          // `dd-segmented`, no icons
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: SegmentedButton<StaffGrouping>(
              showSelectedIcon: false,
              style: reportSegmentedStyle(context),
              segments: [
                ButtonSegment(value: StaffGrouping.cashier, label: Text(l.repCashiers)),
                ButtonSegment(value: StaffGrouping.seller, label: Text(l.repSellers)),
              ],
              selected: {_g},
              onSelectionChanged: (s) => setState(() => _g = s.first),
            ),
          ),
          if (list.isNotEmpty)
            DdCard(
              title: l.repNetRevenueByStaff,
              subtitle: period.labelIn(l),
              child: ShareBars(relativeToMax: true, items: [
                for (final r in list.take(10))
                  ShareItem(r.name, r.net,
                      trailing: '${Money.format(r.net)} · '
                          '${(netTotal == 0 || r.net <= 0 ? 0 : r.net * 100 / netTotal).toStringAsFixed(0)}%'),
              ]),
            ),
          ReportTableCard(table: table, initialSort: 2),
        ]);
      },
    );
  }
}

class PaymentsTab extends ConsumerWidget {
  const PaymentsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final period = ref.watch(reportPeriodProvider);
    final pays = ref.watch(paymentsProvider(period));
    final debts = ref.watch(debtsProvider(period));
    return AsyncView<List<PaymentRow>>(
      value: pays,
      data: (list) {
        final totalNet = list.fold<int>(0, (s, r) => s + r.net);
        final table = RTable(
          title: l.repPaymentsByMethod,
          subtitle: period.labelIn(l),
          columns: [
            RCol(l.commonPaymentMethod),
            RCol(l.repReceipts, numeric: true),
            RCol(l.repColReceived, numeric: true),
            RCol(l.repColRefunded, numeric: true),
            RCol(l.commonTotal, numeric: true),
            RCol(l.repColShare, numeric: true),
          ],
          rows: [
            for (final r in list)
              [
                RCell(paymentMethodLabel(r.method, l)),
                RCell.integer(r.receipts),
                RCell.money(r.paid),
                RCell.money(r.refunded),
                RCell.money(r.net),
                RCell.percent(totalNet == 0 ? 0 : r.net * 100 / totalNet),
              ],
          ],
          totals: list.isEmpty
              ? null
              : [
                  RCell(l.commonTotal),
                  RCell.integer(list.fold(0, (s, r) => s + r.receipts)),
                  RCell.money(list.fold(0, (s, r) => s + r.paid)),
                  RCell.money(list.fold(0, (s, r) => s + r.refunded)),
                  RCell.money(totalNet),
                  const RCell('100%'),
                ],
        );
        return ReportTabList(children: [
          TwoPane(
            breakpoint: 1024,
            left: DdCard(
              title: l.repPaymentsStructure,
              subtitle: period.labelIn(l),
              child: list.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: DdSpace.s16),
                      child: Center(
                        child: Text(l.repNoPayments,
                            style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
                      ),
                    )
                  : ShareStack(items: [
                      for (final r in list)
                        ShareItem(paymentMethodLabel(r.method, l), r.net,
                            trailing:
                                '${Money.format(r.net)} · ${(totalNet == 0 ? 0 : r.net * 100 / totalNet).toStringAsFixed(0)}%',
                            color: paymentMethodColor(dd.colors, r.method)),
                    ]),
            ),
            right: AsyncView<DebtSummary>(
              value: debts,
              data: (d) => DdCard(
                title: l.repCustomerDebts,
                subtitle: period.labelIn(l),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  ResponsiveGrid(minTile: moneyKpiMinTile(context), maxColumns: 2, children: [
                    KpiTile(
                      label: l.repDebtIssued,
                      value: Money.format(d.issued),
                      icon: Icons.call_made, // lucide: arrow-up-right
                    ),
                    KpiTile(
                      label: l.repDebtCollected,
                      value: Money.format(d.collected),
                      icon: Icons.call_received, // lucide: arrow-down-left
                    ),
                  ]),
                  const SizedBox(height: DdSpace.s12),
                  _line(context, l.repDebtAdjusted, Money.format(d.adjusted)),
                  _line(context, l.repDebtChange, Money.format(d.netChange)),
                  _line(context, l.repDebtOutstanding('${d.debtors}'), Money.format(d.outstanding),
                      bold: true, divider: true),
                ]),
              ),
            ),
          ),
          ReportTableCard(table: table, initialSort: 4),
          _GiftSalesBlock(period: period),
        ]);
      },
    );
  }

  /// `an-kv` row: label left, tabular value right.
  Widget _line(BuildContext context, String label, String value, {bool bold = false, bool divider = false}) {
    final dd = context.dd;
    final c = dd.colors;
    return Container(
      constraints: const BoxConstraints(minHeight: DdSizesTokens.controlMd),
      decoration: divider ? BoxDecoration(border: Border(top: BorderSide(color: c.borderDefault))) : null,
      padding: const EdgeInsets.symmetric(vertical: DdSpace.s6),
      child: Row(children: [
        Expanded(
          child: Text(label,
              style: (bold ? dd.type.bodyStrong : dd.type.body)
                  .copyWith(color: bold ? c.textPrimary : c.textSecondary)),
        ),
        const SizedBox(width: DdSpace.s8),
        Text(value,
            style: (bold ? dd.type.numericStrong : dd.type.numeric).copyWith(color: c.textPrimary)),
      ]),
    );
  }
}

/// «Продажа сертификатов (аванс, не выручка)»: separate from revenue and from
/// the payments table above; hidden when the period has no gift card sales.
class _GiftSalesBlock extends ConsumerWidget {
  const _GiftSalesBlock({required this.period});
  final ReportPeriod period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final gifts = ref.watch(giftSalesReportProvider(period));
    return gifts.when(
      loading: () => const SizedBox.shrink(),
      error: (e, _) => DdCard(
        title: l.repGiftSalesTitle,
        child: ErrorView(error: e, onRetry: () => ref.invalidate(giftSalesReportProvider(period))),
      ),
      data: (g) {
        if (g.isEmpty) return const SizedBox.shrink();
        return ReportTableCard(
          key: const ValueKey('gift-sales-report'),
          table: giftSalesTable(g, period, l),
          pageSize: 10,
          header: TableNote(l.repGiftSalesHint),
        );
      },
    );
  }
}
