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
/// one-step «Обновить» asked its own question). [busy] keeps a modal window
/// open from the cart check until the installer runs, so the till takes no
/// scan into a receipt that the exit would drop.
Future<void> launchUpdate(BuildContext context, UpdateRead read, String version,
    {bool ask = true, bool busy = false}) async {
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
    await (busy ? _withBusy(context, l.appUpdateLaunchBusy, ctl.launchInstaller) : ctl.launchInstaller());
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
/// download with its progress ([UpdateDownloadDialog]), the U‑1 question and
/// a fresh backup, then the installer. The browser reloads the page instead.
///
/// The progress window can be minimized: the download goes on, its end is
/// reported by a message, and the next «Установить обновление» asks again.
/// Reopened while a download runs (it was minimized, or «Скачать» of «О
/// программе» started it), it only shows the progress: an install always
/// follows a question of this call.
///
/// The strip or button that started it may disappear meanwhile (the strip
/// changes with the phase), so the dialogs use the root navigator and the
/// providers are read from the app's container.
Future<void> runUpdate(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final ctx = Navigator.of(context, rootNavigator: true).context;
  final UpdateRead read = container.read;
  final ctl = read(updateControllerProvider.notifier);
  final s = read(updateControllerProvider);
  final r = s.release;
  if (r == null || s.phase == UpdatePhase.launching || s.phase == UpdatePhase.checking) return;
  if (ctl.platform == UpdatePlatforms.web) {
    ctl.reloadWeb();
    return;
  }
  final l = ctx.l10n;
  final version = '${r.version}';
  if (s.phase == UpdatePhase.downloading) {
    if (await _watchDownload(ctx, container, version) && ctx.mounted) showSuccess(ctx, l.appUpdateReadyToast(version));
    return;
  }
  if (read(cartProvider).isNotEmpty) {
    showError(ctx, l.settingsUpdateCartOpen);
    return;
  }
  // A package prepared earlier is prepared again: U‑1 and the backup are
  // those of this moment.
  ctl.unprepare();
  final ready = read(updateControllerProvider).phase == UpdatePhase.verified;
  final android = ctl.platform == UpdatePlatforms.android;
  final mb = '${(r.size / 1000000).ceil()}';
  final ok = await confirm(
    ctx,
    title: l.appUpdateRunTitle(version),
    message: switch ((ready, android)) {
      (true, true) => l.appUpdateRunReadyAndroid,
      (true, false) => l.appUpdateRunReadyWindows,
      (false, true) => l.appUpdateRunAndroid(mb),
      (false, false) => l.appUpdateRunWindows(mb),
    },
    ok: l.appUpdateOpen,
  );
  if (!ok || !ctx.mounted) return;
  if (read(updateControllerProvider).phase != UpdatePhase.verified) {
    if (read(updateControllerProvider).phase != UpdatePhase.downloading) unawaited(ctl.download());
    if (!await _watchDownload(ctx, container, version) || !ctx.mounted) return;
  }
  if (!await prepareUpdate(ctx, read, busy: true) || !ctx.mounted) return;
  await launchUpdate(ctx, read, version, ask: false, busy: true);
}

/// Shows the running download ([UpdateDownloadDialog]). True when it ended
/// verified while the window was open; a failure is shown here. Minimized:
/// false, and the end of the download is reported by a message later.
Future<bool> _watchDownload(BuildContext ctx, ProviderContainer container, String version) async {
  final done = await showDdDialog<bool>(
    context: ctx,
    barrierDismissible: false,
    builder: (_) => const UpdateDownloadDialog(),
  );
  final s = container.read(updateControllerProvider);
  if (done == true) {
    if (s.phase == UpdatePhase.verified) return true;
    if (s.phase == UpdatePhase.error && ctx.mounted) showError(ctx, updateErrorText(ctx.l10n, s.error));
    return false;
  }
  if (ctx.mounted) _reportDownloadEnd(ctx, container, version);
  return false;
}

/// The one listener that reports a minimized download's end.
ProviderSubscription<UpdatePhase>? _downloadReport;

/// Reports the end of a minimized download: «скачано» or the failure (the
/// strip and the till button change too, but nobody may be looking).
void _reportDownloadEnd(BuildContext ctx, ProviderContainer container, String version) {
  _downloadReport?.close();
  void report(UpdatePhase phase) {
    if (phase == UpdatePhase.downloading) return;
    _downloadReport?.close();
    _downloadReport = null;
    if (!ctx.mounted) return;
    if (phase == UpdatePhase.verified) {
      showSuccess(ctx, ctx.l10n.appUpdateReadyToast(version));
    } else if (phase == UpdatePhase.error) {
      showError(ctx, updateErrorText(ctx.l10n, container.read(updateControllerProvider).error));
    }
  }

  _downloadReport = container.listen<UpdatePhase>(
    updateControllerProvider.select((s) => s.phase),
    (_, phase) => report(phase),
  );
  report(container.read(updateControllerProvider).phase);
}

/// Shows a modal progress window with [text] while [job] runs.
Future<T> _withBusy<T>(BuildContext context, String text, Future<T> Function() job) async {
  final nav = Navigator.of(context, rootNavigator: true);
  var open = true;
  Route<Object?>? route;
  unawaited(showDdDialog<void>(
    context: nav.context,
    barrierDismissible: false,
    builder: (c) {
      route ??= ModalRoute.of(c);
      return PopScope(
        canPop: false,
        child: DdDialog(
          key: const ValueKey('update-busy'),
          title: text,
          child: const Padding(
            padding: EdgeInsets.symmetric(vertical: DdSpace.s8),
            child: LinearProgressIndicator(),
          ),
        ),
      );
    },
  ).then((_) => open = false));
  try {
    return await job();
  } finally {
    if (open) _closeRoute(nav, route);
  }
}

/// Closes [route] itself, not whatever was pushed above it meanwhile (the
/// exit question of the window's close button, for one).
void _closeRoute(NavigatorState nav, Route<Object?>? route, [Object? result]) {
  if (route == null || route.isCurrent) {
    nav.pop(result);
  } else if (route.isActive) {
    nav.removeRoute(route, result);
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
    _closeRoute(Navigator.of(context), ModalRoute.of(context), done);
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

/// Name of an update channel (SA U‑3; `test` = platform-plus R2).
String updateChannelLabel(AppLocalizations l, String channel) => switch (channel) {
      UpdateChannels.beta => l.settingsUpdateChannelBeta,
      UpdateChannels.pilot => l.settingsUpdateChannelPilot,
      UpdateChannels.test => l.settingsUpdateChannelTest,
      _ => l.settingsUpdateChannelStable,
    };
