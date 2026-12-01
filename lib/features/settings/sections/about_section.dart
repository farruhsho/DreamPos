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
import '../../../modules/m22_data/application/update_controller.dart';
import '../../../modules/m22_data/application/updater.dart';
import '../settings_providers.dart';
import '../settings_widgets.dart';

/// «О программе»: version, updates (ПР‑130/131), subscription placeholder,
/// the data versions of this device, support diagnostics and the crash log
/// (ПР‑127) (SET-45).
class AboutSection extends ConsumerWidget {
  const AboutSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final installed = ref.watch(installedAtProvider);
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
        if (kIsWeb) const _WebUpdateGroup() else const _UpdateGroup(),
        SettingsGroup(
          title: l.settingsLicense,
          child: SettingsCard(
            child: AsyncView(
              value: installed,
              onRetry: () => ref.invalidate(installedAtProvider),
              data: (at) {
                final left = trialDaysLeft(at, DateTime.now());
                final expired = left == 0;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SettingRow(
                      title: l.settingsPlan,
                      control: DdStatusPill(
                        label: expired ? l.settingsTrialExpired : l.settingsTrial,
                        tone: expired ? DdTone.danger : DdTone.info,
                      ),
                    ),
                    Divider(height: 1, thickness: 1, color: c.borderSubtle),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          LinearProgressIndicator(
                            value: (trialPeriodDays - left) / trialPeriodDays,
                            minHeight: DdSpace.s6,
                            borderRadius: DdRadius.borderFull,
                            color: expired ? c.danger : c.primary,
                            backgroundColor: c.surface3,
                          ),
                          const SizedBox(height: DdSpace.s8),
                          Text(
                            expired
                                ? l.settingsTrialEnded
                                : l.settingsTrialLeft(left, '$trialPeriodDays', formatDate(at.toLocal())),
                            style: dd.type.bodySm.copyWith(color: c.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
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
      UpdateException(kind: UpdateErrorKind.io) => l.settingsUpdateErrIo,
      _ => errorText(e ?? ''),
    };

/// «Обновления» (SET‑45): check, download with progress, SHA‑256 verified,
/// backup before the install.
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
    final ok = await confirm(
      context,
      title: l.settingsUpdateLaunch,
      message: l.settingsUpdateLaunchConfirm(version),
      ok: l.settingsUpdateLaunch,
    );
    if (!ok || !context.mounted) return;
    try {
      await ref.read(updateControllerProvider.notifier).launchInstaller();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final s = ref.watch(updateControllerProvider);
    final ctl = ref.read(updateControllerProvider.notifier);
    final enabled = ctl.enabled;
    final r = s.release;
    const iconSm = DdSizesTokens.iconSm;
    final checking = s.phase == UpdatePhase.checking;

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
                    // Bridge 1.9 item 4 (DB ч.1 §4.3) and ПР‑134.
                    Text(l.settingsUpdateBeforeNote,
                        key: const ValueKey('about-update-note'),
                        style: dd.type.bodySm.copyWith(color: c.textTertiary)),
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
                  if (r != null && (s.phase == UpdatePhase.available || s.phase == UpdatePhase.error))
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
