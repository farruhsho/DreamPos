// Strip under the top bar for conditions that concern the whole app:
//  * SYS‑32 «Требуется обновление» (SA ПР‑131): the appcast says this
//    version is below the minimum. Selling offline is never blocked; the
//    server stops sync for old versions later (rules, not the client).
//  * Bridge 1.9 item 2: the store was moved to the new DreamPOS
//    (`stores/{id}.migratedTo`); sync stopped retrying.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_version.g.dart';
import '../core/design/design.dart';
import '../l10n/l10n.dart';
import '../modules/m22_data/application/providers.dart';
import '../modules/m22_data/application/update_controller.dart';

class AppStatusBanner extends ConsumerWidget {
  const AppStatusBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final migrated = ref.watch(syncStatusProvider.select((s) => s.migrated));
    final update = ref.watch(updateControllerProvider);
    final min = update.check?.minVersion;
    final String message;
    final Key key;
    if (migrated) {
      message = l.syncErrMigrated;
      key = const ValueKey('app-banner-migrated');
    } else if (update.required && min != null) {
      message = l.appUpdateRequiredMessage('$min', kAppVersion);
      key = const ValueKey('app-banner-update-required');
    } else {
      return const SizedBox.shrink();
    }
    return DdBanner(key: key, variant: DdBannerVariant.warning, message: message, strip: true);
  }
}
