import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../customers/crm_ui.dart';
import '../../modules/m11_marketing/data/marketing_repo.dart';
import 'marketing_screen.dart' show MktTabToolbar;
import '../../app/routes.dart' show AppRoutes;

/// Read-only overview of the bonus program (LOY-05 adapted); editing lives
/// in Settings.
class LoyaltyTab extends ConsumerWidget {
  const LoyaltyTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(loyaltyStatsProvider);
    final canSettings = ref.watch(sessionProvider)!.can(Perm.manageSettings);
    final g = ddPageGutter(context);

    return AsyncView<Map<String, String>>(
      value: settings,
      data: (s) {
        final enabled = s['loyalty_enabled'] == '1';
        final earn = double.tryParse(s['loyalty_earn_percent'] ?? '') ?? 0;
        final redeem = double.tryParse(s['loyalty_max_redeem_percent'] ?? '') ?? 100;
        String pct(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
        final rate = l.mktLoyaltyRateValue(Money.format(Money.currency.factor));
        return LayoutBuilder(
          builder: (context, outer) {
            final narrowKv = outer.maxWidth < 520;
            final program = DdCard(
              title: l.mktLoyaltyProgram,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _kv(context, narrowKv, l.mktLoyaltyEarn, l.mktLoyaltyEarnValue(pct(earn))),
                  _kv(context, narrowKv, l.mktLoyaltyRedeem, l.mktLoyaltyRedeemValue(pct(redeem))),
                  _kv(context, narrowKv, l.mktLoyaltyRate, rate, last: true),
                  const SizedBox(height: DdSpace.s12),
                  Text(
                    l.mktLoyaltyNote,
                    style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400),
                  ),
                ],
              ),
            );
            final kpis = AsyncView<LoyaltyStats>(
              value: stats,
              onRetry: () => ref.invalidate(loyaltyStatsProvider),
              data: (st) {
                // Phones: short labels, the period moves to the hint.
                final full = outer.maxWidth >= 480;
                return CrmKpiStrip(
                  columns: outer.maxWidth >= 960 ? 4 : 2,
                  cells: [
                    CrmKpi(
                      label: full ? l.mktStatLiability : l.mktStatLiabilityShort,
                      value: Money.format(st.liability),
                      hint: l.mktStatHolders('${st.holders}'),
                    ),
                    CrmKpi(
                      label: full ? l.mktStatEarned30 : l.mktStatEarned,
                      value: '+${Money.format(st.earned30)}',
                      valueColor: st.earned30 > 0 ? c.successText : null,
                      hint: full ? null : l.mktStat30Days,
                    ),
                    CrmKpi(
                      label: full ? l.mktStatSpent30 : l.mktStatSpent,
                      value: '−${Money.format(st.spent30)}',
                      hint: full ? null : l.mktStat30Days,
                    ),
                    CrmKpi(
                      label: full ? l.mktStatAdjusted30 : l.mktStatAdjusted,
                      value: Money.format(st.adjusted30),
                      hint: full ? l.mktStatAdjustedHint : l.mktStat30Days,
                    ),
                  ],
                );
              },
            );
            return ListView(
              padding: EdgeInsets.fromLTRB(g, DdSpace.s16, g, DdSpace.s24),
              children: [
                MktTabToolbar(
                  leading: Wrap(
                    spacing: DdSpace.s12,
                    runSpacing: DdSpace.s4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      enabled
                          ? DdStatusPill(label: l.mktLoyaltyOn, tone: DdTone.success)
                          : DdStatusPill(
                              label: l.mktLoyaltyOff,
                              tone: DdTone.neutral,
                              icon: Icons.pause, // lucide: pause
                            ),
                      Text(rate, style: dd.type.bodySm.copyWith(color: c.textTertiary)),
                    ],
                  ),
                  actions: [
                    Tooltip(
                      message: canSettings ? l.mktOpenSettings : l.mktNoSettingsRight,
                      child: OutlinedButton.icon(
                        onPressed: canSettings ? () => context.go(AppRoutes.settings) : null,
                        icon: const DdIcon(DdIcons.settings),
                        label: Text(l.mktEditInSettings),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: DdSpace.s16),
                kpis,
                const SizedBox(height: DdSpace.s24),
                // `crm-split` 7fr / 4fr: the program card on the left.
                if (outer.maxWidth >= 1100)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 7, child: program),
                      const Spacer(flex: 4),
                    ],
                  )
                else
                  program,
              ],
            );
          },
        );
      },
    );
  }

  /// `crm-kv` row; on phones the label sits above the value so the value is
  /// not squeezed into a narrow column.
  Widget _kv(BuildContext context, bool narrow, String k, String v, {bool last = false}) {
    final dd = context.dd;
    final c = dd.colors;
    final label = Text(k, style: dd.type.body.copyWith(color: c.textSecondary));
    final value = Text(v, style: dd.type.bodyStrong.copyWith(color: c.textPrimary));
    return Container(
      padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
      decoration: last
          ? null
          : BoxDecoration(
              border: Border(bottom: BorderSide(color: c.borderSubtle)),
            ),
      child: narrow
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [label, value])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: label),
                const SizedBox(width: DdSpace.s12),
                Flexible(child: value),
              ],
            ),
    );
  }
}
