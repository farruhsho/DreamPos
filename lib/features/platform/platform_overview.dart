// «Обзор» of the platform console (ADM-02). STUB carried over from the
// tabbed console: the overview page agent replaces it with the money-first
// overview (tiles that open filtered lists, «ending soon», «needs payment»).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/platform/platform_providers.dart';
import '../../l10n/l10n.dart';
import 'platform_shell.dart';
import 'platform_widgets.dart';

class PlatformOverviewPage extends ConsumerWidget {
  const PlatformOverviewPage({super.key, required this.access});
  final PlatformAccess access;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final email = ref.watch(platformSessionProvider).session?.email ?? '';
    final overview = ref.watch(platformOverviewProvider);
    void goTab(int i) => ref.read(platformNavProvider.notifier).open(switch (i) {
          1 => PlatformSection.stores,
          2 => PlatformSection.users,
          3 => PlatformSection.admins,
          _ => PlatformSection.overview,
        });
    Widget grid(List<Widget> Function(double width) cards) => LayoutBuilder(
      builder: (context, box) {
        final cols = box.maxWidth >= 1000 ? 5 : (box.maxWidth >= 700 ? 3 : 2);
        final w = (box.maxWidth - DdSpace.s12 * (cols - 1)) / cols;
        return Wrap(spacing: DdSpace.s12, runSpacing: DdSpace.s12, children: cards(w));
      },
    );
    return PlatformScrollPage(
      key: const ValueKey('platform-overview'),
      children: [
        PlatformHead(
          title: l.platformTabOverview,
          subtitle: access.isOwner ? l.platformSignedInAsOwner(email) : l.platformSignedInAsAdmin(email),
        ),
        switch (overview) {
          AsyncData(:final value) => grid((w) {
            Widget card(String key, String label, int n, DdIconData icon, DdTone tone, int tab) => SizedBox(
              width: w,
              child: _StatTile(
                key: ValueKey('platform-stat-$key'),
                label: label,
                value: '$n',
                icon: icon,
                tone: tone,
                onTap: () => goTab(tab),
              ),
            );
            return [
              card('stores', l.platformStatStores, value.stores, DdIcons.building, DdTone.neutral, 1),
              card(
                'blocked-stores',
                l.platformStatBlockedStores,
                value.blockedStores,
                DdIcons.ban,
                value.blockedStores > 0 ? DdTone.danger : DdTone.neutral,
                1,
              ),
              card('profiles', l.platformStatProfiles, value.profiles, DdIcons.users, DdTone.neutral, 2),
              card(
                'blocked-profiles',
                l.platformStatBlockedProfiles,
                value.blockedProfiles,
                DdIcons.userX,
                value.blockedProfiles > 0 ? DdTone.danger : DdTone.neutral,
                2,
              ),
              card(
                'admins',
                l.platformStatAdmins,
                value.activeAdmins,
                DdIcons.idCard,
                DdTone.neutral,
                access.isOwner ? 3 : 0,
              ),
            ];
          }),
          AsyncError(:final error) => PlatformErrorBox(error, onRetry: () => ref.invalidate(platformOverviewProvider)),
          _ => grid((w) => [for (var i = 0; i < 5; i++) SizedBox(width: w, child: const _StatTile.loading())]),
        },
        const SizedBox(height: DdSpace.s16),
        Text(l.platformOverviewHint, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
        const SizedBox(height: DdSpace.s16),
      ],
    );
  }
}

/// `dd-stat`: the label with an icon, then the value (the label is the
/// first Text, the value the second).
class _StatTile extends StatelessWidget {
  const _StatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.tone = DdTone.neutral,
    this.onTap,
  }) : loading = false;

  const _StatTile.loading() : label = '', value = '', icon = null, tone = DdTone.neutral, onTap = null, loading = true;

  final String label;
  final String value;
  final DdIconData? icon;
  final DdTone tone;
  final VoidCallback? onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final phone = DdLayout.of(context).isPhone;
    final accent = tone == DdTone.neutral ? null : tone.colors(c).text;
    final labelStyle = dd.type.label.copyWith(color: c.textSecondary);
    final labelBox =
        MediaQuery.textScalerOf(context).scale(labelStyle.fontSize ?? DdSpace.s12) * (labelStyle.height ?? 1.3) * 2;
    return DdCard(
      onTap: onTap,
      semanticLabel: onTap == null ? null : label,
      padding: EdgeInsets.all(phone ? DdSpace.s12 : DdSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: loading
            ? const [
                DdSkeleton.text(width: 120),
                SizedBox(height: DdSpace.s12),
                DdSkeleton.block(width: 64, height: 28),
              ]
            : [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The label box always takes two lines, so every tile
                    // has the same height and the figures line up.
                    Expanded(
                      child: SizedBox(
                        height: labelBox,
                        child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: labelStyle),
                      ),
                    ),
                    if (icon != null) ...[
                      const SizedBox(width: DdSpace.s8),
                      DdIcon(icon!, size: DdSizesTokens.iconSm, color: accent ?? c.textTertiary),
                    ],
                  ],
                ),
                const SizedBox(height: DdSpace.s8),
                Text(value, style: (phone ? dd.type.kpiSm : dd.type.kpi).copyWith(color: accent ?? c.textPrimary)),
              ],
      ),
    );
  }
}
