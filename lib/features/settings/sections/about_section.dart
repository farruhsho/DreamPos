import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_version.g.dart';
import '../../../core/design/design.dart';
import '../../../core/diagnostics/crash_log.dart';
import '../../../core/platform/downloads.dart';
import '../../../core/platform/web_runtime.dart';
import '../../../core/providers.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m01_tenancy/domain/settings_logic.dart';
import '../../../modules/m08_pos/application/cart_controller.dart' show cartProvider;
import '../../../l10n/subscription_labels.dart';
import '../../../modules/m22_data/application/subscription_providers.dart';
import '../../../modules/m22_data/application/update_controller.dart';
import '../../../modules/m22_data/application/updater.dart';
import '../../../modules/m22_data/domain/update_manifest.dart';
import '../settings_providers.dart';
import '../settings_widgets.dart';

/// «О программе»: version, updates (ПР‑130/131), subscription placeholder,
/// the data versions of this device, support diagnostics and the crash log
/// (ПР‑127) (SET-45).
class AboutSection extends ConsumerWidget {
  const AboutSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final diag = ref.watch(diagnosticsProvider);
    final settings = ref.watch(settingsProvider).value ?? const {};
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;

    return SectionView(
      title: l.settingsSecAbout,
      description: l.settingsSecAboutHint,
      children: [
        // Hero card: wordmark, version, tagline.
        SettingsCard(
          padding: const EdgeInsets.all(DdSpace.s20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const DdBrandMark(key: ValueKey('about-brand-mark'), size: DdSizesTokens.avatarXl),
              const SizedBox(width: DdSpace.s20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('DreamPOS', style: dd.type.heading1.copyWith(color: c.textPrimary)),
                    const SizedBox(height: DdSpace.s2),
                    Text(
                      l.settingsVersionBuild(appVersion, '$kAppBuild'),
                      key: const ValueKey('about-version'),
                      style: dd.type.body.copyWith(color: c.textSecondary),
                    ),
                    const SizedBox(height: DdSpace.s4),
                    Text(l.settingsAboutTagline, style: dd.type.bodySm.copyWith(color: c.textTertiary)),
                  ],
                ),
              ),
            ],
          ),
        ),
        // Browser: the page reloads into the deployed version (version.json),
        // no installer and no appcast (docs/WEB.md «Обновления»).
        if (kIsWeb) const _WebUpdateGroup() else const _UpdateGroup(),
        // R3: the store's real subscription (the cached cloud document; a
        // store without one is «Пилот»), not the old 30-day trial placeholder.
        const _SubscriptionGroup(),
        SettingsGroup(
          title: l.settingsThisDevice,
          child: SettingsCard(
            child: SettingRow(
              key: const ValueKey('about-data-version'),
              title: l.settingsDataVersion,
              help: l.settingsDataVersionValue('$kSchemaVersion', '$kSyncProto'),
            ),
          ),
        ),
        SettingsGroup(
          title: l.settingsSupport,
          description: l.settingsSupportHint,
          child: SettingsCard(
            padding: const EdgeInsets.all(DdSpace.s20),
            child: AsyncView(
              value: diag,
              onRetry: () => ref.invalidate(diagnosticsProvider),
              data: (d) {
                final text = diagnosticsText(
                  platform: d.platform,
                  dbSize: d.dbSize,
                  counts: d.counts,
                  settings: settings,
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SettingsCodeBox(text, padding: const EdgeInsets.all(DdSpace.s12)),
                    const SizedBox(height: DdSpace.s12),
                    Wrap(
                      spacing: DdSpace.s8,
                      runSpacing: DdSpace.s8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => copyToClipboard(context, text, message: l.settingsInfoCopied),
                          icon: const DdIcon(DdIcons.copy, size: DdSizesTokens.iconSm),
                          label: Text(l.settingsCopyInfo),
                        ),
                        TextButton.icon(
                          onPressed: () => ref.invalidate(diagnosticsProvider),
                          icon: const DdIcon(DdIcons.refresh, size: DdSizesTokens.iconSm),
                          label: Text(l.settingsRefresh),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const _CrashLogGroup(),
      ],
    );
  }
}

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

/// Name of an update channel (SA U‑3; `test` = platform-plus R2).
String updateChannelLabel(AppLocalizations l, String channel) => switch (channel) {
      UpdateChannels.beta => l.settingsUpdateChannelBeta,
      UpdateChannels.pilot => l.settingsUpdateChannelPilot,
      UpdateChannels.test => l.settingsUpdateChannelTest,
      _ => l.settingsUpdateChannelStable,
    };

/// Android: explains «Install unknown apps» and opens the system setting.
Future<void> explainInstallPermission(BuildContext context, WidgetRef ref) async {
  final l = context.l10n;
  final ok = await confirm(
    context,
    title: l.settingsUpdatePermissionTitle,
    message: l.settingsUpdatePermissionMessage,
    ok: l.settingsUpdatePermissionOpen,
  );
  if (ok) await ref.read(updateControllerProvider.notifier).openInstallPermissionSettings();
}

/// Browser build: no installer. The page loads the deployed version on
/// every reload; the deployed version is shown with a reload button when it
/// differs from the running one.
class _WebUpdateGroup extends ConsumerWidget {
  const _WebUpdateGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final deployed = ref.watch(webDeployedVersionProvider);
    final d = deployed.value;
    final newer = d != null && (d.version != appVersion || d.build != kAppBuild);
    return SettingsGroup(
      title: l.settingsUpdates,
      child: SettingsCard(
        key: const ValueKey('about-web-update'),
        child: SettingRow(
          leading: SettingsIcon(
            newer ? DdIcons.download : DdIcons.checkCircle,
            tone: newer ? DdTone.info : DdTone.success,
          ),
          title: newer ? l.webUpdateAvailable(d.version, '${d.build}') : l.webUpdateAuto,
          help: l.webUpdateHint,
          control: Wrap(
            spacing: DdSpace.s8,
            children: [
              if (!newer)
                IconButton(
                  tooltip: l.settingsRefresh,
                  onPressed: () => ref.invalidate(webDeployedVersionProvider),
                  icon: const DdIcon(DdIcons.refresh),
                ),
              if (newer)
                FilledButton(onPressed: WebRuntime.reload, child: Text(l.webReload)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Version of the deployed site (`version.json`), browser build only.
final webDeployedVersionProvider =
    FutureProvider.autoDispose<({String version, int build})?>((_) => WebRuntime.deployedVersion());

/// «Обновления» (SET‑45): check, download with progress, SHA‑256 verified,
/// backup before the install.
class _UpdateGroup extends ConsumerWidget {
  const _UpdateGroup();

  Future<void> _install(BuildContext context, WidgetRef ref) async {
    final l = context.l10n;
    final ctl = ref.read(updateControllerProvider.notifier);
    final userId = ref.read(sessionProvider)?.user.id;
    try {
      var blockers = await ctl.prepareInstall(userId: userId);
      if (blockers.isEmpty || !context.mounted) return;
      final ok = await confirm(
        context,
        title: l.settingsUpdateBlockedTitle,
        message: [
          if (blockers.contains(InstallBlocker.shiftOpen)) l.settingsUpdateBlockedShift,
          if (blockers.contains(InstallBlocker.outboxPending)) l.settingsUpdateBlockedOutbox,
        ].join('\n'),
        ok: l.settingsUpdateInstallAnyway,
      );
      if (!ok || !context.mounted) return;
      blockers = await ctl.prepareInstall(consent: true, userId: userId);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _launch(BuildContext context, WidgetRef ref, String version) async {
    final l = context.l10n;
    // R2: never during an open receipt. The till's cart lives in memory only
    // and the install closes the app (Android replaces the process): the
    // receipt must be paid, parked or cleared first.
    if (ref.read(cartProvider).isNotEmpty) {
      showError(context, l.settingsUpdateCartOpen);
      return;
    }
    final ctl = ref.read(updateControllerProvider.notifier);
    final android = ctl.platform == UpdatePlatforms.android;
    final ok = await confirm(
      context,
      title: l.settingsUpdateLaunch,
      message: android ? l.settingsUpdateLaunchConfirmAndroid(version) : l.settingsUpdateLaunchConfirm(version),
      ok: l.settingsUpdateLaunch,
    );
    if (!ok || !context.mounted) return;
    try {
      await ctl.launchInstaller();
      if (android && context.mounted) showSuccess(context, l.settingsUpdateAndroidOpened);
    } on UpdateException catch (e) {
      if (!context.mounted) return;
      if (e.kind == UpdateErrorKind.permission) {
        await explainInstallPermission(context, ref);
      } else {
        showError(context, updateErrorText(l, e));
      }
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _backToMainChannel(WidgetRef ref) async {
    await ref.read(updatePrefsProvider.notifier).setChannelOverride(null);
    await ref.read(updateControllerProvider.notifier).channelChanged();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final s = ref.watch(updateControllerProvider);
    final ctl = ref.read(updateControllerProvider.notifier);
    final channel = ref.watch(updateChannelProvider);
    final testChannel = ref.watch(updatePrefsProvider.select((p) => p.channelOverride != null));
    final enabled = ctl.enabled;
    final r = s.release;
    const iconSm = DdSizesTokens.iconSm;
    final checking = s.phase == UpdatePhase.checking;
    final web = r?.package == UpdatePackage.web;
    final webReload = web && ref.watch(webReloadProvider) != null;

    final status = switch (s.phase) {
      _ when !enabled => l.settingsUpdateNoChannel,
      UpdatePhase.idle => l.settingsUpdateNotChecked,
      UpdatePhase.checking => l.settingsUpdateChecking,
      UpdatePhase.none => l.settingsUpdateLatest(formatDateTime(s.checkedAt ?? DateTime.now())),
      UpdatePhase.error => updateErrorText(l, s.error),
      _ => l.settingsUpdateLastCheck(formatDateTime(s.checkedAt ?? DateTime.now())),
    };

    return SettingsGroup(
      title: l.settingsUpdates,
      child: SettingsCard(
        key: const ValueKey('about-updates'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (s.required && s.check?.minVersion != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s16, DdSpace.s20, 0),
                child: InfoBanner(
                  key: const ValueKey('about-update-required'),
                  tone: DdTone.danger,
                  lucide: DdIcons.alertCircle,
                  text: l.appUpdateRequiredMessage('${s.check!.minVersion}', appVersion),
                ),
              ),
            if (r != null) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s16, DdSpace.s20, DdSpace.s4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.settingsUpdateAvailable('${r.version}', '${r.build}'),
                      key: const ValueKey('about-update-available'),
                      style: dd.type.bodyStrong.copyWith(color: c.textPrimary),
                    ),
                    if (r.notesIn(Localizations.localeOf(context).languageCode) case final notes?) ...[
                      const SizedBox(height: DdSpace.s4),
                      Text(notes, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
                    ],
                    const SizedBox(height: DdSpace.s8),
                    if (web)
                      Text(l.settingsUpdateWebHint,
                          key: const ValueKey('about-update-web-hint'),
                          style: dd.type.bodySm.copyWith(color: c.textTertiary))
                    else ...[
                      // Bridge 1.9 item 4 (DB ч.1 §4.3) and ПР‑134.
                      Text(l.settingsUpdateBeforeNote,
                          key: const ValueKey('about-update-note'),
                          style: dd.type.bodySm.copyWith(color: c.textTertiary)),
                      const SizedBox(height: DdSpace.s4),
                      // The owner can check a package he downloaded himself.
                      SelectableText(
                        '${l.settingsUpdateSize((r.size / (1024 * 1024)).toStringAsFixed(1))} · '
                        '${l.settingsUpdateChecksum(r.sha256)}',
                        key: const ValueKey('about-update-checksum'),
                        style: dd.type.caption.copyWith(color: c.textTertiary),
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          key: const ValueKey('about-update-copy-link'),
                          onPressed: () => copyToClipboard(context, '${r.url}', message: l.settingsInfoCopied),
                          icon: const DdIcon(DdIcons.copy, size: iconSm),
                          label: Text(l.settingsUpdateCopyLink),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (s.phase == UpdatePhase.downloading)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LinearProgressIndicator(
                        value: s.progress,
                        minHeight: DdSpace.s6,
                        borderRadius: DdRadius.borderFull,
                        color: c.primary,
                        backgroundColor: c.surface3,
                      ),
                      const SizedBox(height: DdSpace.s4),
                      Text(
                        l.settingsUpdateDownloading('${((s.progress ?? 0) * 100).round()}'),
                        style: dd.type.bodySm.copyWith(color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
              if (s.phase == UpdatePhase.verified)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s8),
                  child: InfoBanner(
                    key: const ValueKey('about-update-verified'),
                    tone: DdTone.success,
                    lucide: DdIcons.shieldCheck,
                    text: l.settingsUpdateVerified,
                  ),
                ),
              if (s.phase == UpdatePhase.prepared && s.file != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s8),
                  child: InfoBanner(
                    key: const ValueKey('about-update-prepared'),
                    tone: DdTone.success,
                    lucide: DdIcons.archive,
                    text: l.settingsUpdatePrepared(s.backupName ?? '', s.file!.path),
                    action: TextButton(
                      onPressed: () => copyToClipboard(context, s.file!.path, message: l.settingsInfoCopied),
                      child: Text(l.settingsUpdateCopyPath),
                    ),
                  ),
                ),
              if (s.error case UpdateException(kind: UpdateErrorKind.permission))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s8),
                  child: InfoBanner(
                    key: const ValueKey('about-update-permission'),
                    tone: DdTone.warning,
                    lucide: DdIcons.alertCircle,
                    text: l.settingsUpdateErrPermission,
                    action: TextButton(
                      onPressed: () => explainInstallPermission(context, ref),
                      child: Text(l.settingsUpdatePermissionOpen),
                    ),
                  ),
                ),
            ],
            if (enabled) ...[
              Divider(height: 1, thickness: 1, color: c.borderSubtle),
              SettingRow(
                key: const ValueKey('about-update-channel'),
                title: l.settingsUpdateChannel,
                help: testChannel ? l.settingsUpdateChannelTestHint : null,
                control: Wrap(
                  spacing: DdSpace.s8,
                  runSpacing: DdSpace.s8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DdStatusPill(
                      key: const ValueKey('about-update-channel-pill'),
                      label: updateChannelLabel(l, channel),
                      tone: testChannel ? DdTone.warning : DdTone.neutral,
                    ),
                    if (testChannel)
                      TextButton(
                        key: const ValueKey('about-update-channel-back'),
                        onPressed: s.phase == UpdatePhase.downloading || s.phase == UpdatePhase.launching
                            ? null
                            : () => _backToMainChannel(ref),
                        child: Text(l.settingsUpdateChannelBack),
                      ),
                  ],
                ),
              ),
            ],
            Divider(height: 1, thickness: 1, color: c.borderSubtle),
            SettingRow(
              title: l.settingsUpdateCheckTitle,
              helpWidget: Text(
                status,
                key: const ValueKey('about-update-status'),
                style: dd.type.bodySm.copyWith(color: s.phase == UpdatePhase.error ? c.dangerText : c.textTertiary),
              ),
              control: Wrap(
                spacing: DdSpace.s8,
                runSpacing: DdSpace.s8,
                children: [
                  if (webReload && (s.phase == UpdatePhase.available || s.phase == UpdatePhase.error))
                    FilledButton.icon(
                      key: const ValueKey('about-update-reload'),
                      onPressed: ctl.reloadWeb,
                      icon: const DdIcon(DdIcons.refresh, size: iconSm),
                      label: Text(l.settingsUpdateWebReload),
                    ),
                  if (r != null && !web && (s.phase == UpdatePhase.available || s.phase == UpdatePhase.error))
                    FilledButton.icon(
                      key: const ValueKey('about-update-download'),
                      onPressed: ctl.download,
                      icon: const DdIcon(DdIcons.download, size: iconSm),
                      label: Text(l.settingsUpdateDownload),
                    ),
                  if (s.phase == UpdatePhase.prepared && s.file != null && r != null)
                    FilledButton.icon(
                      key: const ValueKey('about-update-launch'),
                      onPressed: () => _launch(context, ref, '${r.version}'),
                      icon: const DdIcon(DdIcons.download, size: iconSm),
                      label: Text(l.settingsUpdateLaunch),
                    ),
                  if (s.phase == UpdatePhase.verified)
                    FilledButton.icon(
                      key: const ValueKey('about-update-install'),
                      onPressed: () => _install(context, ref),
                      icon: const DdIcon(DdIcons.archive, size: iconSm),
                      label: Text(l.settingsUpdateInstall),
                    ),
                  OutlinedButton.icon(
                    key: const ValueKey('about-update-check'),
                    onPressed: !enabled || checking || s.phase == UpdatePhase.downloading ? null : ctl.check,
                    icon: checking
                        ? const SizedBox.square(dimension: iconSm, child: CircularProgressIndicator(strokeWidth: 2))
                        : const DdIcon(DdIcons.refresh, size: iconSm),
                    label: Text(l.settingsUpdateCheck),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// «Журнал сбоев» (ПР‑127 stage 1): entries of the last 7 days, save, clear.
class _CrashLogGroup extends ConsumerWidget {
  const _CrashLogGroup();

  Future<void> _save(BuildContext context, WidgetRef ref, CrashLog log) async {
    final l = context.l10n;
    final now = DateTime.now();
    final name =
        'dreampos-crash-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}.log';
    try {
      if (kIsWeb) {
        // No save dialog in a browser: the log is a download.
        final out = await log.exportText();
        downloadBytes(name, Uint8List.fromList(utf8.encode(out.text)), mime: 'text/plain');
        if (context.mounted) showSuccess(context, l.settingsCrashLogSaved('${out.lines}'));
        return;
      }
      final path = await ref.read(crashLogSavePathProvider)(name);
      if (path == null) return;
      final n = await log.exportTo(path);
      if (context.mounted) showSuccess(context, l.settingsCrashLogSaved('$n'));
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _clear(BuildContext context, WidgetRef ref, CrashLog log) async {
    final l = context.l10n;
    final ok = await confirm(context, title: l.settingsCrashLogClearTitle, ok: l.settingsCrashLogClear, destructive: true);
    if (!ok) return;
    await log.clear();
    ref.invalidate(crashLogCountProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final log = ref.watch(crashLogProvider);
    final count = ref.watch(crashLogCountProvider).value;
    const iconSm = DdSizesTokens.iconSm;
    return SettingsGroup(
      title: l.settingsCrashLog,
      description: l.settingsCrashLogHint,
      child: SettingsCard(
        key: const ValueKey('about-crash-log'),
        child: SettingRow(
          title: log == null ? l.settingsCrashLogOff : l.settingsCrashLogCount('${count ?? 0}'),
          helpWidget: Text(l.settingsCrashLogPrivacy, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
          control: log == null
              ? null
              : Wrap(
                  spacing: DdSpace.s8,
                  runSpacing: DdSpace.s8,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('about-crash-save'),
                      onPressed: () => _save(context, ref, log),
                      icon: const DdIcon(DdIcons.download, size: iconSm),
                      label: Text(l.settingsCrashLogSave),
                    ),
                    TextButton(
                      key: const ValueKey('about-crash-clear'),
                      onPressed: (count ?? 0) == 0 && log.files().isEmpty ? null : () => _clear(context, ref, log),
                      child: Text(l.settingsCrashLogClear),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// «Лицензия»: tariff and status of the store's subscription as the shop app
/// enforces it ([subscriptionProvider]), the end date and the contact for
/// payments. The pilot store (no subscription document) shows «Пилот».
class _SubscriptionGroup extends ConsumerWidget {
  const _SubscriptionGroup();

  static DdTone toneOf(SubStatus s) => switch (s) {
        SubStatus.pilot || SubStatus.active => DdTone.success,
        SubStatus.trial => DdTone.info,
        SubStatus.grace => DdTone.warning,
        SubStatus.expired || SubStatus.blocked => DdTone.danger,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final sub = ref.watch(subscriptionProvider);
    final until = sub.subscription.endsAt;
    final showTerm = sub.status != SubStatus.pilot && until != null;
    return SettingsGroup(
      title: l.settingsLicense,
      child: SettingsCard(
        key: const ValueKey('about-subscription'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingRow(
              title: l.subscriptionSettingsRow,
              control: DdStatusPill(
                label: sub.status == SubStatus.pilot
                    ? tariffLabel(l, sub.tariff)
                    : l.subscriptionSettingsValue(tariffLabel(l, sub.tariff), subStatusLabel(l, sub.status)),
                tone: toneOf(sub.status),
              ),
            ),
            if (showTerm || sub.status != SubStatus.pilot) ...[
              Divider(height: 1, thickness: 1, color: c.borderSubtle),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s16),
                child: Text(
                  [
                    if (showTerm) l.subscriptionUntil(formatDate(until.toLocal())),
                    if (showTerm && sub.daysLeft != null && sub.daysLeft! > 0) l.subscriptionDaysLeft('${sub.daysLeft}'),
                    subscriptionContactLine(l, sub.subscription),
                  ].join(' · '),
                  style: dd.type.bodySm.copyWith(color: c.textSecondary),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
