// Strip under the top bar for conditions that concern the whole app:
//  * SYS‑32 «Требуется обновление» (SA ПР‑131): the appcast says this
//    version is below the minimum. Selling offline is never blocked; the
//    server stops sync for old versions later (rules, not the client).
//  * Bridge 1.9 item 2: the store was moved to the new DreamPOS
//    (`stores/{id}.migratedTo`); sync stopped retrying.
//  * Platform-plus R2 «Доступна новая версия» (info, closable per version):
//    «Что нового» and «Обновить» (the update block in «О программе»; on the
//    web a page reload). Not on the till ([showUpdateInfo] false there), so it
//    never sits over a receipt.
//  * Platform-plus R3 subscription: expired (everyone), grace / ending soon /
//    not checked for 7 days (those who manage the store), see
//    subscription_ui.dart.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_version.g.dart';
import '../core/design/design.dart';
import '../l10n/l10n.dart';
import '../modules/m22_data/application/providers.dart';
import '../modules/m22_data/application/update_controller.dart';
import 'subscription_ui.dart' show subscriptionStrip;
import 'update_ui.dart';

class AppStatusBanner extends ConsumerWidget {
  const AppStatusBanner({super.key, this.showUpdateInfo = true});

  /// Shows the «Доступна новая версия» strip (false on the till).
  final bool showUpdateInfo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final migrated = ref.watch(syncStatusProvider.select((s) => s.migrated));
    final update = ref.watch(updateControllerProvider);
    final dismissed = ref.watch(updatePrefsProvider.select((p) => p.dismissed));
    final min = update.check?.minVersion;
    if (migrated) {
      return DdBanner(
        key: const ValueKey('app-banner-migrated'),
        variant: DdBannerVariant.warning,
        message: l.syncErrMigrated,
        strip: true,
      );
    }
    if (update.required && min != null) {
      return DdBanner(
        key: const ValueKey('app-banner-update-required'),
        variant: DdBannerVariant.warning,
        message: l.appUpdateRequiredMessage('$min', kAppVersion),
        strip: true,
      );
    }
    final sub = subscriptionStrip(context, ref);
    if (sub != null) return sub;
    final r = update.release;
    if (showUpdateInfo && r != null && update.phase == UpdatePhase.available && update.releaseKey != dismissed) {
      final action = updateAction(context, ref);
      final phone = DdLayout.of(context).isPhone;
      return DdBanner(
        key: const ValueKey('app-banner-update-available'),
        variant: DdBannerVariant.info,
        message: l.appUpdateAvailableMessage('${r.version}'),
        strip: true,
        actions: [
          DdBannerAction(label: l.appUpdateWhatsNew, onPressed: () => showUpdateNotesDialog(context, ref, r)),
          if (action != null && !phone) DdBannerAction(label: l.appUpdateOpen, onPressed: action),
        ],
        dismissTooltip: l.appUpdateHide,
        onDismiss: () => ref.read(updateControllerProvider.notifier).dismissBanner(),
      );
    }
    return const SizedBox.shrink();
  }
}
