// In-app update pieces shared by the shell (platform-plus R2): the «Что
// нового» dialog of the «Доступна новая версия» strip, the way to the update
// block in «Настройки → О программе», and the «Требуется обновление» gate of
// the till for a release that says `enforce: block`.
//
// The gate is never a dead end: «Обновить сейчас» (or, for a cashier, who
// to ask), «Резервная копия» and «Заблокировать»; the top bar, the till
// menu and the back office stay reachable, and it never covers an open
// receipt (the shell shows it only with an empty cart).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_version.g.dart';
import '../core/design/design.dart';
import '../core/permissions.dart';
import '../core/providers.dart';
import '../features/settings/settings_providers.dart' show settingsRequestedSectionProvider;
import '../l10n/l10n.dart';
import '../modules/m22_data/application/update_controller.dart';
import '../modules/m22_data/domain/update_manifest.dart';
import 'routes.dart';

/// The signed-in user may open Settings (and so install an update).
bool canOpenUpdateSettings(WidgetRef ref) => ref.read(sessionProvider)?.can(Perm.manageSettings) ?? false;

/// Opens «Настройки → [section]» (default «О программе»: the update block).
void openUpdateSettings(BuildContext context, WidgetRef ref, {String section = 'about'}) {
  ref.read(settingsRequestedSectionProvider.notifier).request(section);
  context.go(AppRoutes.settings);
}

/// The «Обновить» action of this platform: web reloads the page (when the
/// web build wired the hook), the others open the update block.
VoidCallback? updateAction(BuildContext context, WidgetRef ref) {
  final ctl = ref.read(updateControllerProvider.notifier);
  if (ctl.platform == UpdatePlatforms.web) {
    return ref.read(webReloadProvider) == null ? null : ctl.reloadWeb;
  }
  if (!canOpenUpdateSettings(ref)) return null;
  return () => openUpdateSettings(context, ref);
}

/// «Что нового в версии X»: the notes in the UI language, the size, the
/// promise that data is kept, and «Обновить» (or who to ask).
Future<void> showUpdateNotesDialog(BuildContext context, WidgetRef ref, UpdateRelease r) {
  return showDdDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (c) {
      final l = c.l10n;
      final dd = c.dd;
      final notes = r.notesIn(Localizations.localeOf(c).languageCode);
      final action = updateAction(context, ref);
      final web = r.platform == UpdatePlatforms.web;
      return DdDialog(
        key: const ValueKey('update-notes-dialog'),
        title: l.appUpdateWhatsNewTitle('${r.version}'),
        closeTooltip: l.commonClose,
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(l.commonClose)),
          if (action != null)
            FilledButton(
              key: const ValueKey('update-notes-update'),
              onPressed: () {
                Navigator.pop(c);
                action();
              },
              child: Text(l.appUpdateOpen),
            ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(notes ?? l.appUpdateNoNotes, style: dd.type.body.copyWith(color: dd.colors.textPrimary)),
            const SizedBox(height: DdSpace.s12),
            if (!web) Text(l.appUpdateDataSafe, style: dd.type.bodySm.copyWith(color: dd.colors.textSecondary)),
            if (action == null && !web) ...[
              const SizedBox(height: DdSpace.s8),
              Text(l.appUpdateAskAdmin, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
            ],
          ],
        ),
      );
    },
  );
}

/// The till of a build below a `enforce: block` minimum version (only shown
/// with an empty cart). [onLock] locks the session like the top bar does.
class UpdateRequiredGate extends ConsumerWidget {
  const UpdateRequiredGate({super.key, required this.onLock});

  final VoidCallback onLock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final s = ref.watch(updateControllerProvider);
    final min = s.check?.blockingMinVersion ?? s.check?.minVersion;
    final canSettings = canOpenUpdateSettings(ref);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(DdSpace.s16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: DdSizesTokens.formMax),
          child: Column(
            key: const ValueKey('update-required-gate'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DdBanner(
                variant: DdBannerVariant.danger,
                title: l.appUpdateBlockTitle,
                message: l.appUpdateBlockMessage(kAppVersion, '${min ?? ''}'),
              ),
              const SizedBox(height: DdSpace.s16),
              if (!canSettings) ...[
                Text(l.appUpdateAskAdmin, style: context.dd.type.bodySm.copyWith(color: context.dd.colors.textSecondary)),
                const SizedBox(height: DdSpace.s16),
              ],
              Wrap(
                spacing: DdSpace.s8,
                runSpacing: DdSpace.s8,
                alignment: WrapAlignment.center,
                children: [
                  if (canSettings)
                    FilledButton.icon(
                      key: const ValueKey('update-gate-update'),
                      onPressed: () => openUpdateSettings(context, ref),
                      icon: const DdIcon(DdIcons.download, size: DdSizesTokens.iconSm),
                      label: Text(l.appUpdateBlockUpdate),
                    ),
                  if (canSettings)
                    OutlinedButton.icon(
                      key: const ValueKey('update-gate-backup'),
                      onPressed: () => openUpdateSettings(context, ref, section: 'backup'),
                      icon: const DdIcon(DdIcons.archive, size: DdSizesTokens.iconSm),
                      label: Text(l.appUpdateBlockBackup),
                    ),
                  OutlinedButton.icon(
                    key: const ValueKey('update-gate-lock'),
                    onPressed: onLock,
                    icon: const DdIcon(DdIcons.lock, size: DdSizesTokens.iconSm),
                    label: Text(l.appUpdateBlockLock),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
