// Strip under the top bar for conditions that concern the whole app:
//  * SYS‑32 «Требуется обновление» (SA ПР‑131): the appcast says this
//    version is below the minimum. Selling offline is never blocked; the
//    server stops sync for old versions later (rules, not the client).
//  * Bridge 1.9 item 2: the store was moved to the new DreamPOS
//    (`stores/{id}.migratedTo`); sync stopped retrying.
//  * Platform-plus R2 «Доступна новая версия» (info, closable per version):
//    «Что нового» and «Обновить» (one step, [runUpdate]; on the web a page
//    reload), then the download progress and «Установить обновление». Not on
//    the till ([showUpdateInfo] false there), so it never sits over a
//    receipt: the till bar has its own update button.
//  * Platform-plus R3 subscription: expired (everyone), grace / ending soon /
//    not checked for 7 days (those who manage the store), see
//    subscription_ui.dart.
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_version.g.dart';
import '../core/design/design.dart';
import '../features/settings/settings_providers.dart' show pendingRestoreProvider;
import '../l10n/l10n.dart';
import '../modules/m22_data/application/providers.dart';
import '../modules/m22_data/application/update_controller.dart';
import '../modules/m22_data/domain/update_manifest.dart' show UpdatePlatforms;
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
    // a restore from a backup waits for the restart: sales made meanwhile
    // on this device would be replaced by the copy
    if (!kIsWeb && (ref.watch(pendingRestoreProvider).value ?? false)) {
      return DdBanner(
        key: const ValueKey('app-banner-restore-pending'),
        variant: DdBannerVariant.warning,
        message: l.appRestorePendingStrip,
        strip: !DdLayout.of(context).isPhone,
      );
    }
    final sub = subscriptionStrip(context, ref);
    if (update.required && min != null) {
      // the way to update right on the strip; the subscription strip (sales
      // stop in N days…) is not hidden by it
      final action = updateAction(context, ref);
      final downloading = update.phase == UpdatePhase.downloading;
      final ready = update.phase == UpdatePhase.verified || update.phase == UpdatePhase.prepared;
      final required = DdBanner(
        key: const ValueKey('app-banner-update-required'),
        variant: DdBannerVariant.warning,
        message: l.appUpdateRequiredMessage('$min', kAppVersion),
        strip: !DdLayout.of(context).isPhone || action == null,
        actions: [
          if (action != null)
            DdBannerAction(
              label: ready
                  ? l.appUpdateButtonInstall
                  : downloading
                      ? l.appUpdateShowProgress
                      : l.appUpdateOpen,
              onPressed: action,
            ),
        ],
      );
      if (sub == null) return required;
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [required, sub]);
    }
    if (sub != null) return sub;
    final r = update.release;
    final web = ref.read(updateControllerProvider.notifier).platform == UpdatePlatforms.web;
    // Available; on Windows and Android also while it downloads and once it
    // is downloaded («Установить обновление» continues the one step).
    final downloading = !web && update.phase == UpdatePhase.downloading;
    final ready = !web && (update.phase == UpdatePhase.verified || update.phase == UpdatePhase.prepared);
    if (showUpdateInfo &&
        r != null &&
        (update.phase == UpdatePhase.available || downloading || ready) &&
        update.releaseKey != dismissed) {
      final action = updateAction(context, ref);
      // A phone gets the block variant: the one-line strip has no room for
      // the message and two actions there.
      final phone = DdLayout.of(context).isPhone;
      final percent = ((update.progress ?? 0) * 100).floor();
      return DdBanner(
        key: const ValueKey('app-banner-update-available'),
        variant: DdBannerVariant.info,
        message: ready
            ? l.appUpdateReadyMessage('${r.version}')
            : downloading
                ? l.appUpdateButtonDownloading('$percent')
                : l.appUpdateAvailableMessage('${r.version}'),
        strip: !phone,
        actions: [
          if (!ready && !downloading)
            DdBannerAction(label: l.appUpdateWhatsNew, onPressed: () => showUpdateNotesDialog(context, ref, r)),
          if (action != null)
            DdBannerAction(
              label: ready
                  ? l.appUpdateButtonInstall
                  : downloading
                      ? l.appUpdateShowProgress
                      : l.appUpdateOpen,
              onPressed: action,
            ),
        ],
        dismissTooltip: l.appUpdateHide,
        onDismiss: () => ref.read(updateControllerProvider.notifier).dismissBanner(),
      );
    }
    return const SizedBox.shrink();
  }
}
