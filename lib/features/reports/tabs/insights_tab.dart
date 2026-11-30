import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/nav.dart';
import '../../../core/permissions.dart';
import '../../../core/providers.dart';
import '../../../core/design/design.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../data/insights.dart';
import '../report_providers.dart';
import '../widgets/kpi.dart';

/// True when the current user may open [route] (respects nav permissions).
bool canOpenRoute(Session? s, String route) {
  if (s == null) return false;
  final item = navItems.firstWhereOrNull((n) => route.startsWith(n.path));
  return item == null || s.can(item.perm);
}

/// Severity as a status pill: critical = danger, warning = warning, info =
/// info, positive = success.
({DdTone tone, String label}) severityStyle(InsightSeverity s, [AppLocalizations? l]) {
  final t = l ?? L.current;
  return switch (s) {
    InsightSeverity.critical => (tone: DdTone.danger, label: t.repSevCritical),
    InsightSeverity.warning => (tone: DdTone.warning, label: t.repSevWarning),
    InsightSeverity.info => (tone: DdTone.info, label: t.repSevInfo),
    InsightSeverity.positive => (tone: DdTone.success, label: t.repSevPositive),
  };
}

class InsightsTab extends ConsumerWidget {
  const InsightsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final data = ref.watch(insightsDataProvider);
    final session = ref.watch(sessionProvider);
    final withCost = session?.can(Perm.viewCost) ?? false;
    final dd = context.dd;
    return AsyncView<InsightData>(
      value: data,
      onRetry: () => ref.invalidate(insightsDataProvider),
      data: (d) {
        final list = buildInsights(d, withCost: withCost, l: l);
        return ReportTabList(children: [
          LayoutBuilder(builder: (context, c) {
            final intro = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: DdSpace.s2),
                child: DdIcon(DdIcons.sparkles, size: DdSizesTokens.iconSm, color: dd.colors.primaryText),
              ),
              const SizedBox(width: DdSpace.s8),
              Expanded(
                child: Text(
                  l.repInsightsIntro,
                  style: dd.type.bodySm.copyWith(color: dd.colors.textSecondary),
                ),
              ),
            ]);
            final refresh = DdButton(
              variant: DdButtonVariant.secondary,
              onPressed: () => ref.invalidate(insightsDataProvider),
              icon: Icons.refresh, // lucide: refresh-cw
              label: l.repRefresh,
            );
            // wide: refresh button at the right edge; phone: under the text
            if (c.maxWidth >= 600) {
              return Row(children: [Expanded(child: intro), const SizedBox(width: DdSpace.s12), refresh]);
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              intro,
              const SizedBox(height: DdSpace.s8),
              refresh,
            ]);
          }),
          if (list.isEmpty)
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: DdCard(
                  padding: const EdgeInsets.symmetric(vertical: DdSpace.s48, horizontal: DdSpace.s24),
                  child: DdEmptyState(
                    icon: Icons.lightbulb_outline, // lucide: lightbulb
                    title: l.repInsightsEmptyTitle,
                    message: l.repInsightsEmptyMessage,
                    actionLabel: l.repRefresh,
                    onAction: () => ref.invalidate(insightsDataProvider),
                  ),
                ),
              ),
            )
          else
            ResponsiveGrid(minTile: 420, maxColumns: 2, children: [
              for (final i in list)
                InsightCard(insight: i, canOpen: i.route != null && canOpenRoute(session, i.route!)),
            ]),
        ]);
      },
    );
  }
}

/// `an-rec` card: severity pill, title (`heading-3`), explanation, and a
/// secondary action button that opens the related screen.
class InsightCard extends StatelessWidget {
  const InsightCard({super.key, required this.insight, required this.canOpen});
  final Insight insight;
  final bool canOpen;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final st = severityStyle(insight.severity, context.l10n);
    return KeyedSubtree(
      key: ValueKey('insight-${insight.id}'),
      child: DdCard(
        padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s16, DdSpace.s20, DdSpace.s20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: DdSizesTokens.controlSm),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: DdStatusPill(label: st.label, tone: st.tone),
            ),
          ),
          const SizedBox(height: DdSpace.s12),
          Text(insight.title, style: dd.type.heading3.copyWith(color: dd.colors.textPrimary)),
          const SizedBox(height: DdSpace.s6),
          Text(insight.explanation, style: dd.type.body.copyWith(color: dd.colors.textSecondary)),
          if (insight.action != null && canOpen) ...[
            const SizedBox(height: DdSpace.s16),
            DdButton(
              variant: DdButtonVariant.secondary,
              size: DdButtonSize.sm,
              onPressed: () => context.go(insight.route!),
              trailingIcon: Icons.arrow_forward, // lucide: arrow-right
              label: insight.action!,
            ),
          ],
        ]),
      ),
    );
  }
}
