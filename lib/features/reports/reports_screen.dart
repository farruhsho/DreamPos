import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../l10n/l10n.dart';
import 'report_providers.dart';
import '../../app/subscription_ui.dart' show FeatureGate;
import '../../core/platform/subscription.dart' show SubFeature;
import 'tabs/forecast_tab.dart';
import 'tabs/insights_tab.dart';
import 'tabs/products_tab.dart';
import 'tabs/sales_tab.dart';
import 'tabs/staff_payments_tabs.dart';
import 'tabs/stock_tab.dart';
import 'widgets/period_picker.dart';

/// Отчёты: продажи, товары (ABC), сотрудники, оплаты, склад,
/// прогноз спроса и правило-ориентированная «AI-аналитика».
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportTab {
  const _ReportTab(this.label, this.usesPeriod, this.builder, {this.advanced = false});
  final String Function(AppLocalizations l) label;
  final bool usesPeriod;
  final Widget Function() builder;

  /// Platform-plus R3: part of «Расширенные отчёты» (staff, forecast,
  /// insights); outside the tariff the tab explains why instead.
  final bool advanced;
}

final _forecastTab = _ReportTab((l) => l.repTabForecast, false, () => const ForecastTab(), advanced: true);

final _tabs = <_ReportTab>[
  _ReportTab((l) => l.repTabSales, true, () => const SalesTab()),
  _ReportTab((l) => l.commonProducts, true, () => const ProductsTab()),
  _ReportTab((l) => l.repTabStaff, true, () => const StaffTab(), advanced: true),
  _ReportTab((l) => l.repTabPayments, true, () => const PaymentsTab()),
  _ReportTab((l) => l.repTabStock, true, () => const StockTab()),
  _forecastTab,
  _ReportTab((l) => l.repTabInsights, false, () => const InsightsTab(), advanced: true),
];

class _ReportsScreenState extends ConsumerState<ReportsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tc = TabController(length: _tabs.length, vsync: this)
    ..addListener(() {
      if (!_tc.indexIsChanging && mounted) setState(() {});
    });

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final period = ref.watch(reportPeriodProvider);
    final tab = _tabs[_tc.index];
    final g = ddPageGutter(context);
    // keep the subtitle on one line on phones
    final compact = MediaQuery.sizeOf(context).width < DdBreakpoints.tablet;
    final subtitle = tab.usesPeriod
        ? (compact ? period.rangeLabel : period.labelIn(l))
        : identical(tab, _forecastTab)
            ? l.repForecastSubtitle
            : l.repLast30Days;
    // Phone: the period icon button stays next to the title instead of
    // wrapping onto its own line.
    final header = compact
        ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: DdPageHeader(title: l.repTitle, subtitle: subtitle)),
            if (tab.usesPeriod) ...[const SizedBox(width: DdSpace.s8), const PeriodButton()],
          ])
        : DdPageHeader(
            title: l.repTitle,
            subtitle: subtitle,
            // `dd-page-header__actions` sit at the right edge of the page
            actions: [
              if (tab.usesPeriod)
                const Align(alignment: AlignmentDirectional.topEnd, child: PeriodButton()),
            ],
          );
    return Scaffold(
      backgroundColor: c.canvas,
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(g, compact ? DdSpace.s16 : DdSpace.s24, g, DdSpace.s16),
          child: header,
        ),
        // `dd-tabs`: 40 high, 14/500, 2 px primary underline on a 1 px line
        Padding(
          padding: EdgeInsets.symmetric(horizontal: g),
          child: TabBar(
            controller: _tc,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            padding: EdgeInsets.zero,
            labelPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
            labelStyle: dd.type.body.copyWith(fontWeight: FontWeight.w500),
            unselectedLabelStyle: dd.type.body.copyWith(fontWeight: FontWeight.w500),
            labelColor: c.textPrimary,
            unselectedLabelColor: c.textSecondary,
            indicatorSize: TabBarIndicatorSize.label,
            dividerColor: c.borderDefault,
            tabs: [for (final t in _tabs) Tab(height: DdSizesTokens.rowHeader, text: t.label(l))],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tc,
            children: [
              for (final t in _tabs)
                t.advanced ? FeatureGate(feature: SubFeature.reportsAdvanced, lock: true, child: t.builder()) : t.builder(),
            ],
          ),
        ),
      ]),
    );
  }
}
