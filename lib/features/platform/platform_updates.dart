// Console «Обзор» → «Обновления этого устройства» (platform-plus R2): the
// platform owner (or a super admin) moves THIS device to the `test` update
// channel to try a new build before the shops (channel `pilot`) get it.
// The card exists only inside the console, so the switch cannot be turned on
// without a platform sign-in; going back is also offered in «О программе»
// for anyone. The choice is stored on the device (shared_preferences), never
// in a store database or in the cloud.
//
// Browser build: there is no update channel (the page reloads into the
// deployed site, docs/WEB.md «Обновления»), so the card only says so.
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/env/app_env.dart';
import '../../core/widgets/widgets.dart' show showSuccess;
import '../../l10n/l10n.dart';
import '../../modules/m22_data/application/update_controller.dart';
import '../../modules/m22_data/domain/update_manifest.dart';
import '../../app/update_ui.dart' show updateChannelLabel;
import 'platform_widgets.dart';

class PlatformUpdateChannelCard extends ConsumerWidget {
  const PlatformUpdateChannelCard({super.key, this.web = kIsWeb});

  /// The browser build (tests set it).
  final bool web;

  Future<void> _set(BuildContext context, WidgetRef ref, String? channel) async {
    await ref.read(updatePrefsProvider.notifier).setChannelOverride(channel);
    if (!context.mounted) return;
    showSuccess(context, context.l10n.platformUpdatesSwitched(updateChannelLabel(context.l10n, ref.read(updateChannelProvider))));
    await ref.read(updateControllerProvider.notifier).channelChanged();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    if (web) {
      return PlatformSectionCard(
        key: const ValueKey('platform-update-channel'),
        title: l.platformUpdatesTitle,
        subtitle: l.webUpdateHint,
        padded: true,
        child: Text(
          l.webUpdateAuto,
          key: const ValueKey('platform-update-channel-web'),
          style: dd.type.bodySm.copyWith(color: dd.colors.textSecondary),
        ),
      );
    }
    final env = ref.watch(appEnvProvider);
    final test = ref.watch(updatePrefsProvider.select((p) => p.channelOverride == UpdateChannels.test));
    final busy = ref.watch(updateControllerProvider.select((s) =>
        s.phase == UpdatePhase.downloading || s.phase == UpdatePhase.prepared || s.phase == UpdatePhase.launching));
    return PlatformSectionCard(
      key: const ValueKey('platform-update-channel'),
      title: l.platformUpdatesTitle,
      subtitle: l.platformUpdatesHint,
      padded: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<bool>(
            key: const ValueKey('platform-update-channel-switch'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: false,
                label: Text(l.platformUpdatesDefault(updateChannelLabel(l, env.updateChannel)), key: const ValueKey('platform-update-channel-default')),
              ),
              ButtonSegment(
                value: true,
                label: Text(l.platformUpdatesTest, key: const ValueKey('platform-update-channel-test')),
              ),
            ],
            selected: {test},
            onSelectionChanged: busy
                ? null
                : (v) => _set(context, ref, v.first ? UpdateChannels.test : null),
          ),
          if (!env.hasUpdateUrl) ...[
            const SizedBox(height: DdSpace.s8),
            Text(
              l.platformUpdatesNoUrl,
              key: const ValueKey('platform-update-channel-no-url'),
              style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary),
            ),
          ],
        ],
      ),
    );
  }
}

/// «Обновления» of the console menu: this device's update channel (it used
/// to sit under «Обзор»).
class PlatformUpdatesPage extends StatelessWidget {
  const PlatformUpdatesPage({super.key});

  @override
  Widget build(BuildContext context) => PlatformScrollPage(
        key: const ValueKey('platform-updates'),
        children: [
          PlatformHead(title: context.l10n.platformNavUpdates, subtitle: context.l10n.platformUpdatesPageHint),
          const PlatformUpdateChannelCard(),
        ],
      );
}
