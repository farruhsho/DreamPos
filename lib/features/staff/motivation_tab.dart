import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m16_staff/domain/staff_logic.dart';
import 'staff_providers.dart';
import 'staff_widgets.dart';
import 'user_form_dialog.dart';

String monthTitle(DateTime m, [AppLocalizations? loc]) {
  final l = loc ?? L.current;
  final names = [
    l.staffMonth1,
    l.staffMonth2,
    l.staffMonth3,
    l.staffMonth4,
    l.staffMonth5,
    l.staffMonth6,
    l.staffMonth7,
    l.staffMonth8,
    l.staffMonth9,
    l.staffMonth10,
    l.staffMonth11,
    l.staffMonth12,
  ];
  return '${names[m.month - 1]} ${m.year}';
}

/// Plan completion tone (`stf-bar`): done = success, >= 70 % = primary,
/// below = warning.
DdTone _completionTone(double c) => c >= 1 ? DdTone.success : (c >= 0.7 ? DdTone.primary : DdTone.warning);

String _pct(double c) => '${(c * 100).toStringAsFixed(0)}%';

/// Motivation (STF-13): month switcher, KPI cards and the plan / fact table
/// (list rows on phones).
class MotivationTab extends ConsumerStatefulWidget {
  const MotivationTab({super.key});

  @override
  ConsumerState<MotivationTab> createState() => _MotivationTabState();
}

class _MotivationTabState extends ConsumerState<MotivationTab> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  bool get _isCurrent {
    final n = DateTime.now();
    return _month.year == n.year && _month.month == n.month;
  }

  @override
  Widget build(BuildContext context) {
    final rows = ref.watch(motivationProvider(_month));
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final nav = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.outlined(
          style: IconButton.styleFrom(side: BorderSide(color: context.dd.colors.borderDefault)),
          tooltip: l.staffPrevMonth,
          onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
          icon: const DdIcon(DdIcons.chevronLeft, size: DdSizesTokens.iconSm),
        ),
        const SizedBox(width: DdSpace.s8),
        // Month as a `dd-chip` label.
        Container(
          height: DdSizesTokens.controlMd,
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: DdRadius.borderFull,
            border: Border.all(color: c.borderDefault),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DdIcon(DdIcons.calendar, size: DdSizesTokens.iconSm, color: c.textTertiary),
              const SizedBox(width: DdSpace.s8),
              Text(monthTitle(_month, l), style: dd.type.label.copyWith(color: c.textPrimary)),
            ],
          ),
        ),
        const SizedBox(width: DdSpace.s8),
        IconButton.outlined(
          style: IconButton.styleFrom(side: BorderSide(color: context.dd.colors.borderDefault)),
          tooltip: l.staffNextMonth,
          onPressed: _isCurrent ? null : () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
          icon: const DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconSm),
        ),
      ],
    );
    final header = Wrap(
      spacing: DdSpace.s16,
      runSpacing: DdSpace.s8,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Wrap(
          spacing: DdSpace.s4,
          runSpacing: DdSpace.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            nav,
            if (!_isCurrent)
              TextButton(
                onPressed: () => setState(() => _month = DateTime(DateTime.now().year, DateTime.now().month)),
                child: Text(l.staffCurrentMonth),
              ),
          ],
        ),
        Text(l.staffMotivationHint, style: dd.type.caption.copyWith(color: c.textTertiary)),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const SizedBox(height: DdSpace.s16),
        Expanded(
          child: AsyncView(
            value: rows,
            onRetry: () => ref.invalidate(motivationProvider(_month)),
            data: (list) {
              if (list.isEmpty) {
                return FillScroll(
                  child: Center(
                    child: DdEmptyState(
                      kind: DdEmptyKind.empty,
                      title: l.staffNoSellers,
                      message: l.staffNoSellersHint,
                    ),
                  ),
                );
              }
              final total = list.fold(0, (s, r) => s + r.netRevenue);
              final commission = list.fold(0, (s, r) => s + r.commission);
              final plan = list.fold(0, (s, r) => s + r.plan);
              final refunds = list.fold(0, (s, r) => s + r.refunds);
              final receipts = list.fold(0, (s, r) => s + r.receipts);
              return ListView(
                children: [
                  LayoutBuilder(
                    builder: (context, box) {
                      final cards = [
                        DdStatCard(
                          label: l.staffNetRevenue,
                          value: Money.format(total),
                          comparison: plan > 0 ? l.staffPlanValue(Money.format(plan)) : null,
                        ),
                        if (plan > 0)
                          DdStatCard(
                            label: l.staffColCompletion,
                            value: _pct(total / plan),
                            comparison: planText(plan, l),
                          ),
                        DdStatCard(label: l.staffCommissionDue, value: Money.format(commission)),
                      ];
                      // Full-width cards on phones, a row of equal cards above.
                      final cols = box.maxWidth < 600 ? 1 : cards.length;
                      final w = (box.maxWidth - DdSpace.s16 * (cols - 1)) / cols;
                      return Wrap(
                        spacing: DdSpace.s16,
                        runSpacing: DdSpace.s12,
                        children: [for (final card in cards) SizedBox(width: w, child: card)],
                      );
                    },
                  ),
                  const SizedBox(height: DdSpace.s16),
                  LayoutBuilder(
                    builder: (context, box) => box.maxWidth >= staffTableMinWidth
                        ? _PlanFactTable(
                            rows: list,
                            total: total,
                            plan: plan,
                            refunds: refunds,
                            receipts: receipts,
                            commission: commission,
                          )
                        : _PlanFactList(rows: list),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Columns of the plan / fact table.
const _cols = [
  StaffCol(flex: 5),
  StaffCol(flex: 3, numeric: true),
  StaffCol(flex: 3, numeric: true),
  StaffCol(width: 168),
  StaffCol(flex: 3, numeric: true),
  StaffCol(flex: 3, numeric: true),
  StaffCol(flex: 3, numeric: true),
];

/// Desktop plan / fact table (`stf` table with an «Итого» foot).
class _PlanFactTable extends StatelessWidget {
  const _PlanFactTable({
    required this.rows,
    required this.total,
    required this.plan,
    required this.refunds,
    required this.receipts,
    required this.commission,
  });

  final List<MotivationRow> rows;
  final int total;
  final int plan;
  final int refunds;
  final int receipts;
  final int commission;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final pct = NumberFormat('#0.#', 'ru');
    final numStyle = dd.type.numeric.copyWith(color: c.textPrimary);
    final strong = dd.type.numericStrong.copyWith(color: c.textPrimary);
    final sub = dd.type.caption.copyWith(color: c.textTertiary, fontFeatures: const [FontFeature.tabularFigures()]);
    Widget money(int v, {TextStyle? style}) => Text(Money.format(v), style: style ?? numStyle);
    Widget twoLine(Widget top, String bottom) => Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        top,
        Text(bottom, style: sub),
      ],
    );

    return StaffPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DdCardHeader(
            title: l.staffPlanFactTitle,
            padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s16, DdSpace.s20, DdSpace.s12),
          ),
          StaffTableRow(
            header: true,
            cols: _cols,
            cells: [
              StaffHeadText(l.staffColSeller),
              StaffHeadText(l.staffNetRevenue, align: TextAlign.end),
              StaffHeadText(l.staffColPlan, align: TextAlign.end),
              StaffHeadText(l.staffColCompletion),
              StaffHeadText(l.staffAvgCheck, align: TextAlign.end),
              StaffHeadText(l.staffRefunds, align: TextAlign.end),
              StaffHeadText(l.staffCommission, align: TextAlign.end),
            ],
          ),
          for (final (i, r) in rows.indexed) ...[
            const StaffDivider(),
            StaffTableRow(
              cols: _cols,
              minHeight: DdSizesTokens.rowPos,
              cells: [
                Row(
                  children: [
                    StaffRank(i + 1),
                    const SizedBox(width: DdSpace.s12),
                    Flexible(
                      child: Text(
                        r.user.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: dd.type.bodyStrong.copyWith(color: c.textPrimary),
                      ),
                    ),
                    const SizedBox(width: DdSpace.s8),
                    DdBadge(label: Role.parse(r.user.role).labelIn(l)),
                  ],
                ),
                twoLine(money(r.netRevenue), l.commonReceiptsCount(r.receipts)),
                r.plan > 0 ? money(r.plan) : Text(planText(r.plan, l), style: sub),
                r.completion == null
                    ? Text('—', style: dd.type.body.copyWith(color: c.textTertiary))
                    : StaffProgress(
                        value: r.completion!,
                        label: _pct(r.completion!),
                        tone: _completionTone(r.completion!),
                      ),
                r.receipts > 0 ? money(r.averageCheck) : Text('—', style: sub),
                r.refunds > 0
                    ? Text('−${Money.format(r.refunds)}', style: numStyle.copyWith(color: c.moneyNegative))
                    : Text('—', style: sub),
                twoLine(money(r.commission, style: strong), l.staffCommissionPct(pct.format(r.user.commissionPercent))),
              ],
            ),
          ],
          // tfoot «Итого».
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.borderDefault)),
            ),
            child: StaffTableRow(
              cols: _cols,
              background: c.surface2,
              minHeight: DdSizesTokens.rowComfortable,
              cells: [
                Text(l.commonTotal, style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
                twoLine(money(total, style: strong), l.commonReceiptsCount(receipts)),
                plan > 0 ? money(plan, style: strong) : Text('—', style: sub),
                plan > 0
                    ? StaffProgress(value: total / plan, label: _pct(total / plan), tone: _completionTone(total / plan))
                    : const SizedBox.shrink(),
                const SizedBox.shrink(),
                refunds > 0
                    ? Text('−${Money.format(refunds)}', style: strong.copyWith(color: c.moneyNegative))
                    : Text('—', style: sub),
                money(commission, style: strong),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Phone plan / fact list (STF-13-motivation-phone): rank, name, revenue,
/// completion bar and a meta line.
class _PlanFactList extends StatelessWidget {
  const _PlanFactList({required this.rows});
  final List<MotivationRow> rows;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final pct = NumberFormat('#0.#', 'ru');
    return StaffPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) const StaffDivider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StaffRank(i + 1),
                  const SizedBox(width: DdSpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                r.user.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: dd.type.bodyStrong.copyWith(color: c.textPrimary),
                              ),
                            ),
                            const SizedBox(width: DdSpace.s8),
                            Text(
                              Money.format(r.netRevenue),
                              style: dd.type.numericStrong.copyWith(color: c.textPrimary),
                            ),
                          ],
                        ),
                        if (r.completion != null) ...[
                          const SizedBox(height: DdSpace.s6),
                          StaffProgress(
                            value: r.completion!,
                            label: _pct(r.completion!),
                            tone: _completionTone(r.completion!),
                          ),
                        ],
                        const SizedBox(height: DdSpace.s6),
                        Text(
                          [
                            if (r.completion == null)
                              planText(r.plan, l)
                            else
                              '${l.staffColPlan} ${planText(r.plan, l)}',
                            l.commonReceiptsCount(r.receipts),
                            '${l.staffCommissionPct(pct.format(r.user.commissionPercent))}: ${Money.format(r.commission)}',
                            if (r.refunds > 0) '${l.staffRefunds}: −${Money.format(r.refunds)}',
                          ].join(' · '),
                          style: dd.type.caption.copyWith(color: c.textTertiary),
                        ),
                      ],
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
