import '../../core/doc_number.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../domain/posting/command_context.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import 'cash_operation_dialog.dart';
import 'close_shift_dialog.dart';
import '../../modules/m14_shifts/domain/shift_logic.dart';
import 'shift_providers.dart';
import 'shift_widgets.dart';
import 'z_report.dart';
import '../../modules/m14_shifts/application/providers.dart';

class CurrentShiftView extends ConsumerWidget {
  const CurrentShiftView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shift = ref.watch(currentShiftProvider);
    return AsyncView(
      value: shift,
      onRetry: () => ref.invalidate(currentShiftProvider),
      data: (s) => s == null ? const OpenShiftPanel() : OpenShiftDashboard(shift: s),
    );
  }
}

// ------------------------------------------------------------ open

class OpenShiftPanel extends ConsumerStatefulWidget {
  const OpenShiftPanel({super.key});

  @override
  ConsumerState<OpenShiftPanel> createState() => _OpenShiftPanelState();
}

class _OpenShiftPanelState extends ConsumerState<OpenShiftPanel> {
  final _form = GlobalKey<FormState>();
  final _ctl = TextEditingController();
  bool _prefilled = false;
  bool _busy = false;
  int? _value;

  /// The id of the shift this panel opens (plan_engine §7): a retry after an
  /// error finds the posted shift; a new id after each success, so the next
  /// shift of this panel is a new document.
  String _commandId = newId();

  @override
  void initState() {
    super.initState();
    ref.listenManual<AsyncValue<int>>(openingSuggestionProvider, (_, next) {
      final v = next.value;
      if (_prefilled || v == null) return;
      _prefilled = true;
      if (_ctl.text.isEmpty) {
        _ctl.text = Money.toInput(v);
        _value = v;
      }
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_busy || !_form.currentState!.validate()) return;
    final session = ref.read(sessionProvider);
    if (session == null || !session.can(Perm.openCloseShift)) return;
    setState(() => _busy = true);
    final amount = _value ?? Money.parse(_ctl.text) ?? 0;
    final ok = await runGuarded(
      context,
      // No register id: ShiftService scopes a null id to this register's
      // device code when sync is on (D-025).
      () => ref
          .read(shiftServiceProvider)
          .open(userId: session.user.id, openingCash: amount, ctx: CommandContext.of(session.user.id, commandId: _commandId)),
      success: context.l10n.shiftOpenedToast(Money.format(amount)),
    );
    if (ok) _commandId = newId();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final l = context.l10n;
    final suggestion = ref.watch(openingSuggestionProvider);
    final can = ref.watch(sessionProvider)?.can(Perm.openCloseShift) ?? false;
    final sug = suggestion.value;
    return SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: DdCard(
            padding: const EdgeInsets.all(DdSpace.s24),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const ShiftIconDisc(icon: DdIcons.banknote),
                      const SizedBox(width: DdSpace.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l.shiftClosed, style: t.heading2.copyWith(color: c.textPrimary)),
                            const SizedBox(height: DdSpace.s4),
                            Text(l.shiftOpenHint, style: t.body.copyWith(color: c.textSecondary)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: DdSpace.s20),
                  MoneyField(
                    key: const ValueKey('opening_cash'),
                    label: l.shiftOpeningCash,
                    controller: _ctl,
                    autofocus: true,
                    helper: sug != null && sug > 0 ? l.shiftOpeningSuggested : l.shiftOpeningCashNow,
                    onChanged: (v) => _value = v,
                    onSubmitted: (_) => _open(),
                  ),
                  const SizedBox(height: DdSpace.s20),
                  Tooltip(
                    message: can ? '' : l.shiftNoRightOpen,
                    child: ShiftButton(
                      key: const ValueKey('open_shift'),
                      variant: ShiftButtonVariant.primary,
                      size: DdButtonSize.lg,
                      block: true,
                      icon: DdIcons.unlock,
                      loading: _busy,
                      label: l.shiftOpenAction,
                      onPressed: can ? _open : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ open shift dashboard

class OpenShiftDashboard extends ConsumerWidget {
  const OpenShiftDashboard({super.key, required this.shift});
  final Shift shift;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final figs = ref.watch(shiftFiguresProvider(shift.id));
    final session = ref.watch(sessionProvider);
    final users = ref.watch(shiftUsersProvider).value ?? const <String, User>{};
    final settings = ref.watch(settingsProvider).value ?? const <String, String>{};
    final canCash = session?.can(Perm.cashInOut) ?? false;
    final canClose = session?.can(Perm.openCloseShift) ?? false;
    final profit = session?.can(Perm.viewCost) ?? false;

    return AsyncView(
      value: figs,
      onRetry: () => ref.invalidate(shiftFiguresProvider(shift.id)),
      data: (f) {
        final r = f.report;
        final header = _ShiftHeader(
          shift: shift,
          openedBy: users[shift.openedBy]?.name ?? '—',
          canClose: canClose,
          canCash: canCash,
          onClose: () => showCloseShiftDialog(context, shift.id),
          onCash: (k) => showCashOperationDialog(context, shiftId: shift.id, kind: k, cashInDrawer: f.expectedCash),
        );
        final stats = LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 1100
                ? 4
                : c.maxWidth >= 340
                ? 2
                : 1;
            final w = (c.maxWidth - DdSpace.s12 * (cols - 1)) / cols;
            final cards = [
              DdStatCard(
                label: l.shiftSales,
                value: Money.format(r.salesTotal, withSymbol: false),
                unit: Money.currency.symbol,
                comparison: l.shiftSalesHint(l.commonReceiptsCount(r.salesCount), Money.format(f.averageCheck)),
              ),
              DdStatCard(
                label: l.shiftReturns,
                value: Money.format(r.returnsTotal, withSymbol: false),
                unit: Money.currency.symbol,
                comparison: r.returnsCount == 0 ? l.shiftNoReturns : l.commonReturnsCount(r.returnsCount),
              ),
              DdStatCard(
                label: profit ? l.shiftGrossProfit : l.shiftNetRevenue,
                value: Money.format(profit ? f.grossProfit : f.netRevenue, withSymbol: false),
                unit: Money.currency.symbol,
                comparison: profit ? l.shiftRevenueValue(Money.format(f.netRevenue)) : null,
                // CANON §22 #6: shift expenses are not part of this profit.
                caption: profit ? l.shiftGrossProfitNoExpenses : null,
              ),
              DdStatCard(
                label: l.shiftExpectedInDrawer,
                value: Money.format(f.expectedCash, withSymbol: false),
                unit: Money.currency.symbol,
                comparison: l.shiftExpectedHint(Money.format(shift.openingCash)),
              ),
            ];
            // rows of equal-height cards (`ps-kpis` grid)
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < cards.length; i += cols) ...[
                  if (i > 0) const SizedBox(height: DdSpace.s12),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var j = i; j < i + cols && j < cards.length; j++) ...[
                          if (j > i) const SizedBox(width: DdSpace.s12),
                          SizedBox(width: w, child: cards[j]),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        );
        final report = DdCard(
          title: l.shiftXReport,
          trailing: PrintReportButton(shiftId: shift.id),
          child: ReportSectionsView(
            data: ZReportData(
              figures: f,
              settings: settings,
              openedByName: users[shift.openedBy]?.name ?? '—',
              showProfit: profit,
            ),
          ),
        );
        final cash = _CashPanel(shift: shift, users: users);
        return LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth >= 1000) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: DdSpace.s16),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          stats,
                          const SizedBox(height: DdSpace.s16),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 11, child: report),
                              const SizedBox(width: DdSpace.s16),
                              Expanded(flex: 10, child: cash),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }
            return ListView(
              children: [
                header,
                const SizedBox(height: DdSpace.s16),
                stats,
                const SizedBox(height: DdSpace.s16),
                cash,
                const SizedBox(height: DdSpace.s16),
                report,
              ],
            );
          },
        );
      },
    );
  }
}

/// Page-header row of the open shift (POS-68): «Смена №N» + «Открыта»,
/// since / by / running time, then the cash operations and «Закрыть смену».
class _ShiftHeader extends StatefulWidget {
  const _ShiftHeader({
    required this.shift,
    required this.openedBy,
    required this.canClose,
    required this.canCash,
    required this.onClose,
    required this.onCash,
  });
  final Shift shift;
  final String openedBy;
  final bool canClose;
  final bool canCash;
  final VoidCallback onClose;
  final ValueChanged<String> onCash;

  @override
  State<_ShiftHeader> createState() => _ShiftHeaderState();
}

class _ShiftHeaderState extends State<_ShiftHeader> {
  /// Refreshes the running duration once a minute.
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shift = widget.shift;
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final l = context.l10n;
    final dur = DateTime.now().difference(shift.openedAt);
    final h = dur.inHours, m = dur.inMinutes % 60;
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              l.shiftNumber(docNo(shift.number, shift.deviceCode)),
              style: t.heading2.copyWith(color: c.textPrimary),
            ),
            DdStatusPill(label: l.shiftStatusOpen, tone: DdTone.success),
          ],
        ),
        const SizedBox(height: DdSpace.s2),
        Text(
          '${l.shiftOpenedAt(formatDateTime(shift.openedAt))} · ${widget.openedBy} · '
          '${dur.inMinutes < 1 ? l.shiftJustNow : l.shiftRunning(h > 0 ? l.shiftHoursMinutes('$h', '$m') : l.shiftMinutes('$m'))}',
          style: t.body.copyWith(color: c.textTertiary),
        ),
      ],
    );
    Widget cashBtn(String k, {bool block = false}) => Tooltip(
      message: widget.canCash ? cashKindHint(k, l) : l.shiftNoRightCash,
      child: ShiftButton(
        key: ValueKey('cash_$k'),
        icon: cashKindIcon(k),
        block: block,
        label: cashKindLabel(k, l),
        onPressed: widget.canCash ? () => widget.onCash(k) : null,
      ),
    );
    Widget closeBtn({bool block = false}) => Tooltip(
      message: widget.canClose ? l.shiftCloseTooltip : l.shiftNoRightClose,
      child: ShiftButton(
        key: const ValueKey('close_shift'),
        variant: ShiftButtonVariant.primary,
        icon: DdIcons.clock,
        block: block,
        label: l.shiftCloseAction,
        onPressed: widget.canClose ? widget.onClose : null,
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 520) {
          // phone: cash operations as a 2×2 grid, then a full-width close
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              info,
              const SizedBox(height: DdSpace.s12),
              for (var i = 0; i < cashKinds.length; i += 2) ...[
                if (i > 0) const SizedBox(height: DdSpace.s8),
                Row(
                  children: [
                    Expanded(child: cashBtn(cashKinds[i], block: true)),
                    const SizedBox(width: DdSpace.s8),
                    Expanded(
                      child: i + 1 < cashKinds.length
                          ? cashBtn(cashKinds[i + 1], block: true)
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: DdSpace.s8),
              closeBtn(block: true),
            ],
          );
        }
        final actions = Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s8,
          alignment: WrapAlignment.end,
          children: [for (final k in cashKinds) cashBtn(k), closeBtn()],
        );
        if (box.maxWidth < 1000) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              info,
              const SizedBox(height: DdSpace.s12),
              Align(alignment: Alignment.centerLeft, child: actions),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 2, child: info),
            const SizedBox(width: DdSpace.s16),
            // the actions take what they need first (page-header actions)
            Flexible(flex: 5, child: actions),
          ],
        );
      },
    );
  }
}

/// «Операции с кассой» card (POS-68 right card): a timeline of the shift's
/// cash movements.
class _CashPanel extends ConsumerWidget {
  const _CashPanel({required this.shift, required this.users});
  final Shift shift;
  final Map<String, User> users;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final moves = ref.watch(shiftMovementsProvider(shift.id));
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final l = context.l10n;
    return DdCard(
      title: l.shiftCashOperations,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.shiftOperationsList, style: t.label.copyWith(color: c.textSecondary)),
          const SizedBox(height: DdSpace.s12),
          AsyncView(
            value: moves,
            data: (list) => list.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: DdSpace.s16),
                    child: Text(
                      l.shiftNoOperations,
                      textAlign: TextAlign.center,
                      style: t.body.copyWith(color: c.textTertiary),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, m) in list.indexed)
                        _TimelineItem(
                          tone: cashKindTone(m.kind),
                          last: i == list.length - 1,
                          title: [
                            cashKindLabel(m.kind, l),
                            if (m.expenseCategory != null) expenseCategoryLabel(m.expenseCategory!, l),
                          ].join(' · '),
                          amount: '${cashKindIsIn(m.kind) ? '+' : '−'}${Money.format(m.amount)}',
                          amountColor: cashKindIsIn(m.kind) ? c.moneyPositive : c.moneyNegative,
                          meta: [
                            formatTime(m.createdAt),
                            users[m.userId]?.name ?? '',
                            if ((m.reason ?? '').isNotEmpty && m.reason != m.expenseCategory) m.reason!,
                          ].where((s) => s.isNotEmpty).join(' · '),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// `dd-timeline` item: tone dot on a vertical rule, title + signed amount,
/// time line under it.
class _TimelineItem extends StatelessWidget {
  const _TimelineItem({
    required this.tone,
    required this.last,
    required this.title,
    required this.amount,
    required this.amountColor,
    required this.meta,
  });
  final DdTone tone;
  final bool last;
  final String title;
  final String amount;
  final Color amountColor;
  final String meta;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 16,
            child: Column(
              children: [
                const SizedBox(height: DdSpace.s6),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: tone.colors(c).text, shape: BoxShape.circle),
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.only(top: DdSpace.s4),
                      color: c.borderSubtle,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: DdSpace.s12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : DdSpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: t.body.copyWith(color: c.textPrimary, fontWeight: FontWeight.w500),
                        ),
                      ),
                      const SizedBox(width: DdSpace.s12),
                      Text(amount, style: t.numericStrong.copyWith(color: amountColor)),
                    ],
                  ),
                  if (meta.isNotEmpty)
                    Text(
                      meta,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.caption.copyWith(color: c.textTertiary),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
