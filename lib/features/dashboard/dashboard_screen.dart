import '../../core/doc_number.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../modules/m08_pos/domain/sale_service.dart' show paymentMethodLabel;
import '../../modules/m17_analytics/data/period.dart';
import '../../modules/m17_analytics/data/report_queries.dart';
import '../reports/report_providers.dart';
import '../reports/tabs/insights_tab.dart' show canOpenRoute;
import '../reports/widgets/charts.dart';
import '../reports/widgets/kpi.dart';
import '../../modules/m17_analytics/application/dashboard_providers.dart';
import '../../l10n/l10n.dart';
import '../../app/routes.dart' show AppRoutes, routeDeniedReason;

/// Обзор — home screen for the owner/manager: today's KPIs vs yesterday,
/// 14-day revenue, top products, payment split, alerts and recent receipts.
///
/// Dream UI (DASH-01): page header in the body, KPI grid of stat cards, then
/// cards with the `dash-card-head` / `dash-item` / `dash-kv` anatomy.
class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  DateTime _now = DateTime.now();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Keeps "today" / "yesterday at this time" correct while the screen is open.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final session = ref.watch(sessionProvider);
    final progress = ref.watch(storeProgressProvider);
    final name = session?.user.name;
    final phone = MediaQuery.sizeOf(context).width < DdBreakpoints.tablet;
    final actions = <Widget>[
        if (session?.can(Perm.viewReports) ?? false)
          DdIconButton(
            outline: true,
            tooltip: l.dashReports,
            icon: Icons.insights_outlined, // lucide: chart-line
            onPressed: () => context.go(AppRoutes.analytics),
          ),
        if (session?.can(Perm.sell) ?? false)
          DdButton(
            onPressed: () => context.go(AppRoutes.pos),
            icon: Icons.shopping_cart_outlined, // lucide: shopping-cart
            label: l.dashPos,
            // F1 opens the till (app/shell.dart)
            hotkey: phone ? null : 'F1',
          ),
    ];
    final header = DdPageHeader(
      title: l.dashTitle,
      subtitle: l.dashTodayDate(formatDate(_now)) + (name == null ? '' : ' · $name'),
      // `dd-page-header__actions` sit at the right edge of the page
      actions: phone || actions.isEmpty
          ? actions
          : [
              Align(
                alignment: AlignmentDirectional.topEnd,
                child: Wrap(
                  spacing: DdSpace.s8,
                  runSpacing: DdSpace.s8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ),
            ],
    );
    return Scaffold(
      backgroundColor: context.dd.colors.canvas,
      body: switch (progress) {
        AsyncData(:final value) => value.isNew
            ? _Page(header: header, children: [_Onboarding(progress: value)])
            : _DashboardBody(now: _now, header: header),
        AsyncError(:final error) => _Page(header: header, children: [
            DdCard(
              child: ErrorView(error: error, onRetry: () => ref.invalidate(storeProgressProvider)),
            ),
          ]),
        _ => _Page(header: header, children: const [_KpiSkeleton()]),
      },
    );
  }
}

/// Scrollable page: header, then the regions (`s24` after the header,
/// `s16` between regions), content capped at 1440 and centred.
class _Page extends StatelessWidget {
  const _Page({required this.header, required this.children});
  final Widget header;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final g = ddPageGutter(context);
    final layout = DdLayout.of(context);
    final top = switch (layout) {
      DdLayout.phone => DdSpace.s16,
      DdLayout.tablet => DdSpace.s24,
      _ => DdSpace.s32,
    };
    return LayoutBuilder(builder: (context, c) {
      final side = math.max(g, (c.maxWidth - DdSizesTokens.contentMax) / 2);
      return ListView(
        padding: EdgeInsets.fromLTRB(side, top, side, DdSpace.s32),
        children: [
          header,
          const SizedBox(height: DdSpace.s24),
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: DdSpace.s16),
            children[i],
          ],
        ],
      );
    });
  }
}

/// Navigates if the user may open [route]; returns null (disabled) otherwise.
VoidCallback? _nav(BuildContext context, Session? s, String route) =>
    canOpenRoute(s, route) ? () => context.go(route) : null;

/// Tooltip of a [_nav] action shown disabled: «Нужно право «…»» (ПР‑211).
String? _denied(BuildContext context, Session? s, String route) => routeDeniedReason(context.l10n, s, route);

// ------------------------------------------------------------------ shared bits

/// Card body for an async value: skeleton rows while loading, the shared
/// error state (with retry) on failure.
Widget _cardAsync<T>(
  AsyncValue<T> value,
  Widget Function(T data) data, {
  Widget? skeleton,
  VoidCallback? onRetry,
}) =>
    switch (value) {
      AsyncData(:final value) => data(value),
      AsyncError(:final error) => ErrorView(error: error, onRetry: onRetry),
      _ => skeleton ?? const _SkeletonRows(),
    };

/// `dash-skel-card` body: 4 text skeleton rows, gap `s12`.
class _SkeletonRows extends StatelessWidget {
  const _SkeletonRows({this.rows = 4});
  final int rows;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < rows; i++) ...[
            if (i > 0) const SizedBox(height: DdSpace.s12),
            DdSkeleton.text(width: i.isEven ? null : 160),
          ],
        ],
      );
}

/// Centred caption for an empty card («Продаж нет»).
class _Muted extends StatelessWidget {
  const _Muted(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: DdSpace.s24),
        child: Center(
          child: Text(text,
              textAlign: TextAlign.center,
              style: context.dd.type.bodySm.copyWith(color: context.dd.colors.textTertiary)),
        ),
      );
}

/// Ghost sm «… →» link for a card head.
/// [reason] is the tooltip while it is disabled (ПР‑211).
Widget _headLink(String label, VoidCallback? onPressed, {String? reason}) => DdButton(
      variant: DdButtonVariant.ghost,
      size: DdButtonSize.sm,
      onPressed: onPressed,
      tooltip: onPressed == null ? reason : null,
      trailingIcon: Icons.arrow_forward, // lucide: arrow-right
      label: label,
    );

/// `dash-disc`: 32 px circle with a 16 px icon in a tone.
class _Disc extends StatelessWidget {
  const _Disc(this.icon, {this.tone = DdTone.neutral});
  final DdIconData icon;
  final DdTone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final tc = tone.colors(c);
    final neutral = tone == DdTone.neutral;
    return Container(
      width: DdSizesTokens.avatarMd,
      height: DdSizesTokens.avatarMd,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: neutral ? c.surface3 : tc.subtle,
        shape: BoxShape.circle,
      ),
      child: DdIcon(icon, size: DdSizesTokens.iconSm, color: neutral ? c.textSecondary : tc.text),
    );
  }
}

// ------------------------------------------------------------------ onboarding

/// ONB-11 launch checklist: one card with a progress row and the steps.
class _Onboarding extends ConsumerWidget {
  const _Onboarding({required this.progress});
  final StoreProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final session = ref.watch(sessionProvider);
    final shift = ref.watch(currentShiftProvider).value;
    final steps = [
      (
        done: progress.products > 0,
        title: l.dashOnbProductsTitle,
        text: progress.products > 0
            ? l.dashOnbProductsDone('${progress.products}')
            : l.dashOnbProductsText,
        route: AppRoutes.catalogProducts,
        button: l.dashOnbProductsButton,
      ),
      (
        done: progress.shifts > 0,
        title: l.dashOnbShiftTitle,
        text: shift != null
            ? l.dashOnbShiftDone(docNo(shift.number, shift.deviceCode))
            : l.dashOnbShiftText,
        route: AppRoutes.salesShifts,
        button: l.dashOnbShiftButton,
      ),
      (
        done: progress.sales > 0,
        title: l.dashOnbSaleTitle,
        text: l.dashOnbSaleText,
        route: AppRoutes.pos,
        button: l.dashOnbSaleButton,
      ),
    ];
    final next = steps.indexWhere((s) => !s.done);

    Widget marker(int i) {
      final done = steps[i].done;
      final current = i == next;
      return Container(
        width: DdSizesTokens.avatarSm,
        height: DdSizesTokens.avatarSm,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: done
              ? c.primary
              : current
                  ? c.primarySubtle
                  : null,
          border: done
              ? null
              : Border.all(color: current ? c.primary : c.borderStrong, width: 1.5),
        ),
        child: done
            ? DdIcon(DdIcons.check, size: DdSizesTokens.iconXs, color: c.onPrimary)
            : current
                ? DdIcon(DdIcons.play, size: DdSizesTokens.iconXs - 2, color: c.primaryText)
                : Text('${i + 1}', style: dd.type.caption.merge(dd.type.numeric).copyWith(color: c.textTertiary)),
      );
    }

    final card = DdCard(
      title: l.dashWelcome,
      subtitle: l.dashWelcomeText,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: MeterBar(value: progress.stepsDone / 3)),
          const SizedBox(width: DdSpace.s12),
          Text(l.dashStepsDone('${progress.stepsDone}', '3'),
              style: dd.type.bodySm.merge(dd.type.numeric).copyWith(color: c.textSecondary)),
        ]),
        const SizedBox(height: DdSpace.s16),
        for (var i = 0; i < steps.length; i++) ...[
          if (i > 0) const SizedBox(height: DdSpace.s4),
          Container(
            key: ValueKey('onboarding-step-$i'),
            padding: const EdgeInsets.all(DdSpace.s12),
            decoration: BoxDecoration(
              color: i == next ? c.surface2 : null,
              borderRadius: DdRadius.borderMd,
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: DdSpace.s2), child: marker(i)),
              const SizedBox(width: DdSpace.s12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(steps[i].title,
                      style: dd.type.bodyStrong
                          .copyWith(color: steps[i].done ? c.textSecondary : c.textPrimary)),
                  const SizedBox(height: DdSpace.s2),
                  Text(steps[i].text,
                      style: (steps[i].done ? dd.type.caption : dd.type.bodySm)
                          .copyWith(color: steps[i].done ? c.textTertiary : c.textSecondary)),
                ]),
              ),
              const SizedBox(width: DdSpace.s12),
              _StepButton(
                label: steps[i].button,
                primary: i == next,
                onPressed: _nav(context, session, steps[i].route),
                reason: _denied(context, session, steps[i].route),
              ),
            ]),
          ),
        ],
      ]),
    );
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: card),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.label, required this.primary, required this.onPressed, this.reason});
  final String label;
  final bool primary;
  final VoidCallback? onPressed;

  /// Why it is disabled (shown as the tooltip).
  final String? reason;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 520;
    final Widget b = narrow
        ? DdIconButton(
            outline: !primary,
            selected: primary,
            onPressed: onPressed,
            icon: Icons.arrow_forward, // lucide: arrow-right
            tooltip: label,
          )
        : DdButton(
            variant: primary ? DdButtonVariant.primary : DdButtonVariant.secondary,
            size: DdButtonSize.sm,
            onPressed: onPressed,
            label: label,
          );
    return onPressed == null ? Tooltip(message: reason ?? context.l10n.dashNoAccess, child: b) : b;
  }
}

// ------------------------------------------------------------------ main body

class _DashboardBody extends ConsumerWidget {
  const _DashboardBody({required this.now, required this.header});
  final DateTime now;
  final Widget header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kpis = _Kpis(now: now);
    final chart = _RevenueChart(now: now);
    final side = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _ShiftCard(now: now),
      const SizedBox(height: DdSpace.s16),
      const _Alerts(),
    ]);
    final top = _TopProducts(now: now);
    final pays = _PaymentSplit(now: now);
    const recent = _RecentReceipts();
    const gapH = SizedBox(width: DdSpace.s16);

    return LayoutBuilder(builder: (context, c) {
      // content width (without the navigation rail), not the window width
      final w = math.min(c.maxWidth, DdSizesTokens.contentMax);
      final List<Widget> sections;
      if (w >= 1150) {
        sections = [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 2, child: chart),
            gapH,
            Expanded(child: side),
          ]),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: top),
            gapH,
            Expanded(child: pays),
            gapH,
            const Expanded(child: recent),
          ]),
        ];
      } else if (w >= 720) {
        // tablet: three narrow columns would truncate product names
        sections = [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 3, child: chart),
            gapH,
            Expanded(flex: 2, child: side),
          ]),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: top),
            gapH,
            Expanded(child: pays),
          ]),
          recent,
        ];
      } else {
        sections = [side, chart, top, pays, recent];
      }
      return _Page(header: header, children: [kpis, ...sections]);
    });
  }
}

ReportPeriod _today(DateTime now) => ReportPeriod.preset(PeriodPreset.today, now: now);

/// Yesterday from midnight until "now minus one day" (rounded to 5 minutes
/// so the stream key doesn't change every minute).
ReportPeriod _yesterdaySoFar(DateTime now) {
  final y = DateTime(now.year, now.month, now.day - 1);
  final cut = DateTime(now.year, now.month, now.day - 1, now.hour, now.minute - now.minute % 5);
  return ReportPeriod(y, cut.isAfter(y) ? cut : y.add(const Duration(minutes: 5)));
}

/// KPI grid while the store state is loading (DASH-01-loading).
class _KpiSkeleton extends StatelessWidget {
  const _KpiSkeleton();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ResponsiveGrid(minTile: moneyKpiMinTile(context), maxColumns: 4, children: [
      for (final label in [l.dashRevenueToday, l.dashReceipts, l.dashAvgCheck, l.dashReturns])
        KpiTile(label: label, value: '', loading: true),
    ]);
  }
}

class _Kpis extends ConsumerWidget {
  const _Kpis({required this.now});
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final withCost = ref.watch(sessionProvider)?.can(Perm.viewCost) ?? false;
    final today = ref.watch(summaryProvider(_today(now)));
    final yest = ref.watch(summaryProvider(_yesterdaySoFar(now))).value;
    if (today is AsyncError) {
      return DdCard(child: ErrorView(error: today.error!, onRetry: () => ref.invalidate(summaryProvider(_today(now)))));
    }
    final s = today.value;
    final loading = s == null;
    String? y(int? v) => v == null ? null : l.dashYesterdaySoFar(Money.format(v));
    return ResponsiveGrid(minTile: moneyKpiMinTile(context), maxColumns: 5, stretchLast: true, children: [
      KpiTile(
        key: const ValueKey('kpi-revenue'),
        label: l.dashRevenueToday,
        value: loading ? '' : Money.format(s.net),
        icon: Icons.account_balance_wallet_outlined, // lucide: wallet
        current: s?.net,
        previous: yest?.net,
        previousLabel: y(yest?.net),
        tooltip: l.dashRevenueTooltip,
        loading: loading,
      ),
      if (withCost)
        KpiTile(
          label: l.dashGrossProfit,
          value: loading ? '' : Money.format(s.profit),
          icon: Icons.trending_up, // lucide: trending-up
          current: s?.profit,
          previous: yest?.profit,
          previousLabel: loading
              ? null
              : s.net == 0
                  ? y(yest?.profit)
                  : l.dashMargin(s.marginPct.toStringAsFixed(1).replaceAll('.', ',')),
          // CANON §22 #6: operating expenses are not part of this profit.
          caption: l.dashGrossProfitNoExpenses,
          loading: loading,
        ),
      KpiTile(
        label: l.dashReceipts,
        value: loading ? '' : '${s.receipts}',
        icon: Icons.receipt_long_outlined, // lucide: receipt-text
        current: s?.receipts,
        previous: yest?.receipts,
        previousLabel: yest == null ? null : l.dashYesterdaySoFar('${yest.receipts}'),
        loading: loading,
      ),
      KpiTile(
        label: l.dashAvgCheck,
        value: loading ? '' : Money.format(s.avgCheck),
        icon: Icons.shopping_cart_outlined, // lucide: shopping-cart
        current: s?.avgCheck,
        previous: yest?.avgCheck,
        previousLabel: y(yest?.avgCheck),
        loading: loading,
      ),
      KpiTile(
        label: l.dashReturns,
        value: loading ? '' : Money.format(s.returnsTotal),
        icon: Icons.assignment_return_outlined, // lucide: undo-2
        current: s?.returnsTotal,
        previous: yest?.returnsTotal,
        inverse: true,
        previousLabel: loading
            ? null
            : l.dashPcs('${s.returnsCount}') + (s.voids > 0 ? l.dashVoidedSuffix('${s.voids}') : ''),
        loading: loading,
      ),
    ]);
  }
}

class _RevenueChart extends ConsumerWidget {
  const _RevenueChart({required this.now});
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ReportPeriod(DateTime(now.year, now.month, now.day - 13),
        DateTime(now.year, now.month, now.day + 1));
    final l = context.l10n;
    final days = ref.watch(byDayProvider(p));
    final session = ref.watch(sessionProvider);
    final list = days.value;
    String? summary;
    if (list != null) {
      final total = list.fold<int>(0, (s, d) => s + d.net);
      final active = list.where((d) => d.receipts > 0).length;
      summary = l.dashRevenueSummary(Money.format(total), Money.format(active == 0 ? 0 : total ~/ active));
    }
    return DdCard(
      title: l.dashRevenue14,
      subtitle: summary,
      trailing: _headLink(
        l.commonDetails,
        _nav(context, session, AppRoutes.analytics),
        reason: _denied(context, session, AppRoutes.analytics),
      ),
      padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s12, DdSpace.s20, DdSpace.s16),
      child: _cardAsync<List<DayPoint>>(
        days,
        onRetry: () => ref.invalidate(byDayProvider(p)),
        skeleton: const DdSkeleton.block(height: 200),
        (list) => SimpleBarChart(
          height: 200,
          formatAxis: (v) => Money.format(v),
          data: [
            for (final d in list)
              BarDatum(
                label: '${d.day.day}',
                value: d.net,
                highlight: dayKey(d.day) == dayKey(now),
                tooltip: '${weekdayShortIn(l)[d.day.weekday - 1]}, ${formatDate(d.day)}\n'
                    '${l.dashBarTooltip(Money.format(d.net), '${d.receipts}')}',
              ),
          ],
        ),
      ),
    );
  }
}

class _ShiftCard extends ConsumerWidget {
  const _ShiftCard({required this.now});
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final session = ref.watch(sessionProvider);
    final shift = ref.watch(currentShiftProvider);
    const bodyPad = EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s12, DdSpace.s20, DdSpace.s16);
    return switch (shift) {
      AsyncError(:final error) => DdCard(child: ErrorView(error: error)),
      AsyncData(value: final s?) => _open(context, ref, s, session),
      AsyncData() => DdCard(
          title: l.dashShiftClosed,
          padding: bodyPad,
          child: Row(children: [
            const _Disc(DdIcons.lock, tone: DdTone.warning),
            const SizedBox(width: DdSpace.s12),
            Expanded(
              child: Text(l.dashShiftClosedText,
                  style: dd.type.bodySm.copyWith(color: c.textSecondary)),
            ),
            const SizedBox(width: DdSpace.s12),
            DdButton(
              variant: DdButtonVariant.secondary,
              size: DdButtonSize.sm,
              onPressed: _nav(context, session, AppRoutes.salesShifts),
              tooltip: _denied(context, session, AppRoutes.salesShifts),
              label: l.commonOpen,
            ),
          ]),
        ),
      _ => const DdCard(child: _SkeletonRows(rows: 3)),
    };
  }

  Widget _open(BuildContext context, WidgetRef ref, Shift s, Session? session) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final dur = now.difference(s.openedAt);
    final long = dur.inHours >= 16;
    final totals = ref.watch(shiftTotalsProvider(s.id)).value;
    final meta = '${l.dashShiftSince(formatTime(s.openedAt))}'
        '${dayKey(s.openedAt) != dayKey(now) ? ' (${formatDate(s.openedAt)})' : ''}'
        ' · ${l.dashDuration('${dur.inHours}', '${dur.inMinutes % 60}')}';
    final onTap = _nav(context, session, AppRoutes.salesShifts);
    return DdCard(
      title: l.dashShiftOpen(docNo(s.number, s.deviceCode)),
      trailing: onTap == null
          ? null
          : DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconSm, color: c.textTertiary),
      onTap: onTap,
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s12, DdSpace.s20, DdSpace.s16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Disc(DdIcons.clock, tone: long ? DdTone.warning : DdTone.success),
            const SizedBox(width: DdSpace.s12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (totals?.cashier != null)
                  Text(totals!.cashier!, style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
                Text(meta, style: dd.type.caption.merge(dd.type.numeric).copyWith(color: c.textTertiary)),
                if (totals != null) ...[
                  const SizedBox(height: DdSpace.s2),
                  Text(l.dashShiftTotals('${totals.receipts}', Money.format(totals.revenue)),
                      style: dd.type.bodySm.merge(dd.type.numeric).copyWith(color: c.textSecondary)),
                ],
                const SizedBox(height: DdSpace.s6),
                long
                    ? DdStatusPill(
                        label: l.dashShiftLong,
                        tone: DdTone.warning,
                        icon: Icons.schedule, // lucide: clock
                      )
                    : DdStatusPill(label: l.dashShiftRunning, tone: DdTone.success),
              ]),
            ),
          ]),
        ),
        if (long)
          // `dash-foot` with a `dash-note`
          Container(
            decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              DdIcon(DdIcons.alertTriangle, size: DdSizesTokens.iconSm, color: c.warningText),
              const SizedBox(width: DdSpace.s8),
              Expanded(
                child: Text(l.dashShiftLongText, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
              ),
            ]),
          ),
      ]),
    );
  }
}

/// «Требует внимания»: `dash-kv` rows with a tone dot.
class _Alerts extends ConsumerWidget {
  const _Alerts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final session = ref.watch(sessionProvider);
    final stock = ref.watch(stockAlertsProvider).value;
    final debt = ref.watch(debtTotalProvider).value;
    return DdCard(
      title: l.dashAttentionTitle,
      padding: const EdgeInsets.fromLTRB(DdSpace.s12, DdSpace.s8, DdSpace.s12, DdSpace.s12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _AlertTile(
          key: const ValueKey('alert-stock'),
          tone: stock == null
              ? DdTone.neutral
              : stock.total > 0
                  ? DdTone.danger
                  : DdTone.success,
          title: stock == null
              ? l.dashStockLoading
              : stock.total == 0
                  ? l.dashStockOk
                  : l.dashStockLow('${stock.low}', '${stock.out}'),
          subtitle: l.dashStockSubtitle,
          onTap: _nav(context, session, AppRoutes.stockBalances),
          reason: _denied(context, session, AppRoutes.stockBalances),
        ),
        _AlertTile(
          key: const ValueKey('alert-debt'),
          last: true,
          tone: debt == null
              ? DdTone.neutral
              : debt.total > 0
                  ? DdTone.warning
                  : DdTone.success,
          title: debt == null
              ? l.dashDebtLoading
              : debt.total == 0
                  ? l.dashDebtNone
                  : l.dashDebtTotal(Money.format(debt.total)),
          subtitle: debt == null || debt.total == 0 ? l.dashDebtAllPaid : l.dashDebtors('${debt.customers}'),
          onTap: _nav(context, session, AppRoutes.customers),
          reason: _denied(context, session, AppRoutes.customers),
        ),
      ]),
    );
  }
}

class _AlertTile extends StatelessWidget {
  const _AlertTile({
    super.key,
    required this.tone,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.reason,
    this.last = false,
  });
  final DdTone tone;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  /// Why it is not clickable (shown as the tooltip).
  final String? reason;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final dot = tone == DdTone.neutral ? c.textTertiary : tone.colors(c).fill;
    final row = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: DdRadius.borderSm,
        child: Container(
          constraints: const BoxConstraints(minHeight: DdSizesTokens.controlMd),
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s8),
          decoration: last
              ? null
              : BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: DdSpace.s6),
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: DdSpace.s8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: dd.type.body.copyWith(color: c.textPrimary)),
                Text(subtitle, style: dd.type.caption.copyWith(color: c.textTertiary)),
              ]),
            ),
            if (onTap != null) ...[
              const SizedBox(width: DdSpace.s8),
              Padding(
                padding: const EdgeInsets.only(top: DdSpace.s2),
                child: DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconSm, color: c.textTertiary),
              ),
            ],
          ]),
        ),
      ),
    );
    return onTap == null ? Tooltip(message: reason ?? context.l10n.dashNoAccess, child: row) : row;
  }
}

class _TopProducts extends ConsumerStatefulWidget {
  const _TopProducts({required this.now});
  final DateTime now;

  @override
  ConsumerState<_TopProducts> createState() => _TopProductsState();
}

class _TopProductsState extends ConsumerState<_TopProducts> {
  bool _week = false;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final n = widget.now;
    final p = _week
        ? ReportPeriod(DateTime(n.year, n.month, n.day - 6), DateTime(n.year, n.month, n.day + 1))
        : _today(n);
    final l = context.l10n;
    final rows = ref.watch(byProductProvider(p));
    return DdCard(
      title: l.dashTop5,
      trailing: SegmentedButton<bool>(
        showSelectedIcon: false,
        style: reportSegmentedStyle(context, small: true),
        segments: [
          ButtonSegment(value: false, label: Text(l.commonToday)),
          ButtonSegment(value: true, label: Text(l.dash7Days)),
        ],
        selected: {_week},
        onSelectionChanged: (s) => setState(() => _week = s.first),
      ),
      padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s8, DdSpace.s20, DdSpace.s16),
      child: _cardAsync<List<ProductRow>>(
        rows,
        onRetry: () => ref.invalidate(byProductProvider(p)),
        (list) {
          final top = list.where((r) => r.revenue > 0).take(5).toList();
          if (top.isEmpty) return _Muted(l.dashNoSales);
          final maxV = top.fold<int>(0, (m, r) => math.max(m, r.revenue));
          return Column(children: [
            for (var i = 0; i < top.length; i++)
              Container(
                padding: const EdgeInsets.symmetric(vertical: DdSpace.s6),
                decoration: i == top.length - 1
                    ? null
                    : BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
                child: Row(children: [
                  // `dash-rank`
                  Container(
                    width: 20,
                    height: 20,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: c.surface2, borderRadius: DdRadius.borderSm),
                    child: Text('${i + 1}',
                        style: dd.type.caption.merge(dd.type.numeric).copyWith(color: c.textSecondary)),
                  ),
                  const SizedBox(width: DdSpace.s12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Expanded(
                          child: Text(top[i].name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
                        ),
                        const SizedBox(width: DdSpace.s8),
                        Text(Money.format(top[i].revenue),
                            style: dd.type.label.merge(dd.type.numeric).copyWith(color: c.textPrimary)),
                      ]),
                      const SizedBox(height: DdSpace.s4),
                      Row(children: [
                        Expanded(
                          child: MeterBar(
                            value: maxV == 0 ? 0 : top[i].revenue / maxV,
                            height: 4,
                          ),
                        ),
                        const SizedBox(width: DdSpace.s8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 40),
                          child: Text(Qty.format(top[i].qty, top[i].unit),
                              textAlign: TextAlign.end,
                              style: dd.type.caption.merge(dd.type.numeric).copyWith(color: c.textTertiary)),
                        ),
                      ]),
                    ]),
                  ),
                ]),
              ),
          ]);
        },
      ),
    );
  }
}

class _PaymentSplit extends ConsumerWidget {
  const _PaymentSplit({required this.now});
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final colors = context.dd.colors;
    final rows = ref.watch(paymentsProvider(_today(now)));
    return DdCard(
      title: l.dashPaymentsToday,
      padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s12, DdSpace.s20, DdSpace.s16),
      child: _cardAsync<List<PaymentRow>>(
        rows,
        onRetry: () => ref.invalidate(paymentsProvider(_today(now))),
        (list) {
          final items = list.where((r) => r.net != 0).toList();
          final total = items.fold<int>(0, (s, r) => s + r.net);
          if (items.isEmpty) return _Muted(l.dashNoPaymentsToday);
          return ShareStack(items: [
            for (final r in items)
              ShareItem(paymentMethodLabel(r.method, l), r.net,
                  trailing:
                      '${Money.format(r.net)} · ${total == 0 ? 0 : (r.net * 100 / total).round()}%',
                  color: paymentMethodColor(colors, r.method)),
          ]);
        },
      ),
    );
  }
}

class _RecentReceipts extends ConsumerWidget {
  const _RecentReceipts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final session = ref.watch(sessionProvider);
    final rows = ref.watch(recentSalesProvider);
    final l = context.l10n;
    final open = _nav(context, session, AppRoutes.salesReceipts);
    return DdCard(
      title: l.dashRecentReceipts,
      trailing: _headLink(l.dashAllReceipts, open, reason: _denied(context, session, AppRoutes.salesReceipts)),
      padding: const EdgeInsets.fromLTRB(DdSpace.s12, DdSpace.s8, DdSpace.s12, DdSpace.s12),
      child: _cardAsync<List<RecentSale>>(
        rows,
        (list) {
          if (list.isEmpty) return _Muted(l.dashNoReceipts);
          return Column(children: [
            for (final r in list)
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: open,
                  borderRadius: DdRadius.borderSm,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s8),
                    child: Row(children: [
                      const _Disc(DdIcons.receiptText),
                      const SizedBox(width: DdSpace.s12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(
                            l.dashReceiptNumber(docNo(r.sale.number, r.sale.deviceCode)),
                            style: dd.type.bodyStrong.copyWith(
                              color: r.sale.status == 'voided' ? c.textTertiary : c.textPrimary,
                              decoration: r.sale.status == 'voided' ? TextDecoration.lineThrough : null,
                            ),
                          ),
                          Text(
                            [
                              dayKey(r.sale.createdAt) == dayKey(DateTime.now())
                                  ? formatTime(r.sale.createdAt)
                                  : formatDateTime(r.sale.createdAt),
                              ?r.customer,
                              ?r.cashier,
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: dd.type.caption.copyWith(color: c.textTertiary),
                          ),
                        ]),
                      ),
                      const SizedBox(width: DdSpace.s8),
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(Money.format(r.sale.total),
                              style: dd.type.label.merge(dd.type.numeric).copyWith(color: c.textPrimary)),
                          if (_statusLabel(l, r.sale.status) case final st?) ...[
                            const SizedBox(height: DdSpace.s2),
                            DdBadge(label: st.$1, tone: st.$2),
                          ],
                        ],
                      ),
                    ]),
                  ),
                ),
              ),
          ]);
        },
      ),
    );
  }

  (String, DdTone)? _statusLabel(AppLocalizations l, String s) => switch (s) {
        'voided' => (l.dashStatusVoided, DdTone.danger),
        'returned' => (l.dashStatusReturned, DdTone.warning),
        'partially_returned' => (l.dashStatusPartReturned, DdTone.warning),
        _ => null,
      };
}
