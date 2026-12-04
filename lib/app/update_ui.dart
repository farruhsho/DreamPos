// In-app update pieces shared by the shell (platform-plus R2): the «Что
// нового» dialog of the «Доступна новая версия» strip, the way to the update
// block in «Настройки → О программе», and the «Требуется обновление» gate of
// the till for a release that says `enforce: block`.
//
// «Обновить» in one step (the owner, 2026-12-04): the strip, its dialog,
// the till's update button and the gate download, back up and start the
// installer after one question ([runUpdate]); «О программе» keeps its step
// buttons and shares the steps ([prepareUpdate], [launchUpdate]).
//
// The gate is never a dead end: «Обновить сейчас» (or, for a cashier, who
// to ask), «Резервная копия» and «Заблокировать»; the top bar, the till
// menu and the back office stay reachable, and it never covers an open
// receipt (the shell shows it only with an empty cart).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:go_router/go_router.dart';

import '../core/app_version.g.dart';
import '../core/design/design.dart';
import '../core/format.dart' show errorText;
import '../core/permissions.dart';
import '../core/providers.dart';
import '../core/widgets/widgets.dart' show confirm, showError, showSuccess;
import '../features/settings/settings_providers.dart' show settingsRequestedSectionProvider;
import '../l10n/l10n.dart';
import '../modules/m08_pos/application/cart_controller.dart' show cartProvider;
import '../modules/m22_data/application/update_controller.dart';
import '../modules/m22_data/application/updater.dart';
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
/// web build wired the hook), the others update in one step ([runUpdate]).
/// Null for a user who may not install (a cashier).
VoidCallback? updateAction(BuildContext context, WidgetRef ref) {
  final ctl = ref.read(updateControllerProvider.notifier);
  if (ctl.platform == UpdatePlatforms.web) {
    return ref.read(webReloadProvider) == null ? null : ctl.reloadWeb;
  }
  if (!canOpenUpdateSettings(ref)) return null;
  return () => runUpdate(context);
}

/// `ref.read` of a widget or `read` of the app's [ProviderContainer].
typedef UpdateRead = T Function<T>(ProviderListenable<T> provider);

/// Localized text of an update failure.
String updateErrorText(AppLocalizations l, Object? e) => switch (e) {
      UpdateException(kind: UpdateErrorKind.network) => l.settingsUpdateErrNetwork,
      UpdateException(kind: UpdateErrorKind.http) => l.settingsUpdateErrServer,
      UpdateException(kind: UpdateErrorKind.manifest) => l.settingsUpdateErrManifest,
      UpdateException(kind: UpdateErrorKind.checksum) => l.settingsUpdateErrChecksum,
      UpdateException(kind: UpdateErrorKind.io, :final detail?)
          when detail.startsWith('extract') || detail == 'entry' =>
        l.settingsUpdateErrUnpack,
      UpdateException(kind: UpdateErrorKind.io) => l.settingsUpdateErrIo,
      UpdateException(kind: UpdateErrorKind.permission) => l.settingsUpdateErrPermission,
      _ => errorText(e ?? ''),
    };

/// Android: explains «Install unknown apps» and opens the system setting.
Future<void> explainInstallPermission(BuildContext context, UpdateRead read) async {
  final l = context.l10n;
  final ok = await confirm(
    context,
    title: l.settingsUpdatePermissionTitle,
    message: l.settingsUpdatePermissionMessage,
    ok: l.settingsUpdatePermissionOpen,
  );
  if (ok) await read(updateControllerProvider.notifier).openInstallPermissionSettings();
}

/// U‑1 policy and the backup before the install (ПР‑134) of a verified
/// package: an open shift or unsent changes ask first. True when the
/// package is prepared and the installer may start. [busy] shows a
/// progress window while the backup is made.
Future<bool> prepareUpdate(BuildContext context, UpdateRead read, {bool busy = false}) async {
  final l = context.l10n;
  final ctl = read(updateControllerProvider.notifier);
  final userId = read(sessionProvider)?.user.id;
  Future<Set<InstallBlocker>> prepare({bool consent = false}) {
    Future<Set<InstallBlocker>> job() => ctl.prepareInstall(consent: consent, userId: userId);
    return busy ? _withBusy(context, l.appUpdateBackupBusy, job) : job();
  }

  try {
    final blockers = await prepare();
    if (blockers.isNotEmpty) {
      if (!context.mounted) return false;
      final ok = await confirm(
        context,
        title: l.settingsUpdateBlockedTitle,
        message: [
          if (blockers.contains(InstallBlocker.shiftOpen)) l.settingsUpdateBlockedShift,
          if (blockers.contains(InstallBlocker.outboxPending)) l.settingsUpdateBlockedOutbox,
        ].join('\n'),
        ok: l.settingsUpdateInstallAnyway,
      );
      if (!ok || !context.mounted) return false;
      await prepare(consent: true);
    }
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
  return read(updateControllerProvider).phase == UpdatePhase.prepared;
}

/// Starts the prepared installer. R2: never during an open receipt — the
/// till's cart lives in memory only and the install closes the app (Android
/// replaces the process): the receipt must be paid, parked or cleared
/// first. [ask] confirms first (the step button of «О программе»; the
/// one-step «Обновить» asked before the download).
Future<void> launchUpdate(BuildContext context, UpdateRead read, String version, {bool ask = true}) async {
  final l = context.l10n;
  if (read(cartProvider).isNotEmpty) {
    showError(context, l.settingsUpdateCartOpen);
    return;
  }
  final ctl = read(updateControllerProvider.notifier);
  final android = ctl.platform == UpdatePlatforms.android;
  if (ask) {
    final ok = await confirm(
      context,
      title: l.settingsUpdateLaunch,
      message: android ? l.settingsUpdateLaunchConfirmAndroid(version) : l.settingsUpdateLaunchConfirm(version),
      ok: l.settingsUpdateLaunch,
    );
    if (!ok || !context.mounted) return;
  }
  try {
    await ctl.launchInstaller();
    if (android && context.mounted) showSuccess(context, l.settingsUpdateAndroidOpened);
  } on UpdateException catch (e) {
    if (!context.mounted) return;
    if (e.kind == UpdateErrorKind.permission) {
      await explainInstallPermission(context, read);
    } else {
      showError(context, updateErrorText(l, e));
    }
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

/// «Обновить» in one step on Windows and Android: one question, the
/// download with its progress ([UpdateDownloadDialog], which can be
/// minimized: the download goes on and the next «Установить обновление»
/// continues here), the backup with the U‑1 questions, then the installer.
/// It continues from the step an earlier attempt reached. The browser
/// reloads the page instead.
///
/// The strip or button that started it may disappear meanwhile (the strip
/// shows an available release only), so the dialogs use the root
/// navigator and the providers are read from the app's container.
Future<void> runUpdate(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final ctx = Navigator.of(context, rootNavigator: true).context;
  final UpdateRead read = container.read;
  final ctl = read(updateControllerProvider.notifier);
  var s = read(updateControllerProvider);
  final r = s.release;
  if (r == null || s.phase == UpdatePhase.launching || s.phase == UpdatePhase.checking) return;
  if (ctl.platform == UpdatePlatforms.web) {
    ctl.reloadWeb();
    return;
  }
  final l = ctx.l10n;
  if (read(cartProvider).isNotEmpty) {
    showError(ctx, l.settingsUpdateCartOpen);
    return;
  }
  if (s.phase != UpdatePhase.downloading) {
    final mb = (r.size / 1000000).ceil();
    final ok = await confirm(
      ctx,
      title: l.appUpdateRunTitle('${r.version}'),
      message: ctl.platform == UpdatePlatforms.android ? l.appUpdateRunAndroid('$mb') : l.appUpdateRunWindows('$mb'),
      ok: l.appUpdateOpen,
    );
    if (!ok || !ctx.mounted) return;
  }
  s = read(updateControllerProvider);
  if (s.phase != UpdatePhase.verified && s.phase != UpdatePhase.prepared) {
    if (s.phase != UpdatePhase.downloading) unawaited(ctl.download());
    final done = await showDdDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      builder: (_) => const UpdateDownloadDialog(),
    );
    if (done != true || !ctx.mounted) return;
    s = read(updateControllerProvider);
    if (s.phase != UpdatePhase.verified) {
      showError(ctx, updateErrorText(l, s.error));
      return;
    }
  }
  if (s.phase == UpdatePhase.verified && !await prepareUpdate(ctx, read, busy: true)) return;
  if (!ctx.mounted) return;
  await launchUpdate(ctx, read, '${r.version}', ask: false);
}

/// Shows a modal progress window with [text] while [job] runs.
Future<T> _withBusy<T>(BuildContext context, String text, Future<T> Function() job) async {
  final nav = Navigator.of(context, rootNavigator: true);
  var open = true;
  unawaited(showDdDialog<void>(
    context: nav.context,
    barrierDismissible: false,
    builder: (c) => PopScope(
      canPop: false,
      child: DdDialog(
        key: const ValueKey('update-busy'),
        title: text,
        child: const Padding(
          padding: EdgeInsets.symmetric(vertical: DdSpace.s8),
          child: LinearProgressIndicator(),
        ),
      ),
    ),
  ).then((_) => open = false));
  try {
    return await job();
  } finally {
    if (open) nav.pop();
  }
}

/// The download of [runUpdate]: progress and «Свернуть». Pops true once the
/// download ended (verified or failed: the caller reads the state), false
/// when minimized (the download goes on).
class UpdateDownloadDialog extends ConsumerStatefulWidget {
  const UpdateDownloadDialog({super.key});

  @override
  ConsumerState<UpdateDownloadDialog> createState() => _UpdateDownloadDialogState();
}

class _UpdateDownloadDialogState extends ConsumerState<UpdateDownloadDialog> {
  bool _closed = false;

  void _close(bool done) {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(done);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final s = ref.watch(updateControllerProvider);
    if (s.phase != UpdatePhase.downloading && !_closed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _close(true));
    }
    final r = s.release;
    String mb(int bytes) => (bytes / 1000000).toStringAsFixed(1);
    return PopScope(
      canPop: false,
      child: DdDialog(
        key: const ValueKey('update-download-dialog'),
        title: l.appUpdateDownloadTitle('${r?.version ?? ''}'),
        actions: [
          TextButton(
            key: const ValueKey('update-download-hide'),
            onPressed: () => _close(false),
            child: Text(l.appUpdateDownloadHide),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(value: s.progress),
            const SizedBox(height: DdSpace.s8),
            Text(
              l.appUpdateDownloadProgress(mb(s.received), mb(r?.size ?? 0)),
              style: dd.type.bodySm.copyWith(color: dd.colors.textSecondary),
            ),
            const SizedBox(height: DdSpace.s12),
            Text(l.appUpdateDownloadHint, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
          ],
        ),
      ),
    );
  }
}

/// Text of the till's update button, or null when it is hidden: a release
/// for this platform is available and its install has not started. The
/// browser shows its own strip instead.
String? updateButtonLabel(AppLocalizations l, UpdateState s, String? platform) {
  final r = s.release;
  if (r == null || platform == null || platform == UpdatePlatforms.web) return null;
  return switch (s.phase) {
    UpdatePhase.available || UpdatePhase.error => l.appUpdateButton('${r.version}'),
    UpdatePhase.downloading => l.appUpdateButtonDownloading('${((s.progress ?? 0) * 100).floor()}'),
    UpdatePhase.verified || UpdatePhase.prepared => l.appUpdateButtonInstall,
    _ => null,
  };
}

/// The till's update button: [runUpdate] for those who may install, the
/// notes with «ask the owner» for the others.
void openUpdateFromTill(BuildContext context, WidgetRef ref) {
  final r = ref.read(updateControllerProvider).release;
  if (r == null) return;
  if (canOpenUpdateSettings(ref)) {
    runUpdate(context);
  } else {
    showUpdateNotesDialog(context, ref, r);
  }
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
                      onPressed: () => runUpdate(context),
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
