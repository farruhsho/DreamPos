import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/web_db.dart';
import '../../../core/db/web_db_ops.dart';
import '../../../core/design/design.dart';
import '../../../core/platform/downloads.dart';
import '../../../core/platform/web_runtime.dart';
import '../../../core/providers.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m01_tenancy/domain/settings_logic.dart';
import '../../../modules/m22_data/application/backup_service.dart';
import '../settings_providers.dart';
import '../settings_widgets.dart';

/// Whether a restore is staged for the next start of the page.
final webPendingRestoreProvider = FutureProvider.autoDispose<bool>((_) => hasStagedWebRestore());

/// Copy of the data taken before the last restore (IndexedDB).
final webBeforeRestoreProvider = FutureProvider.autoDispose<Uint8List?>((_) => beforeRestoreCopy());

/// «Резервное копирование» of the browser build (docs/WEB.md): there is no
/// backups folder and no daily automatic copy; a copy is a download, a
/// restore reads a chosen file and reloads the page.
class WebBackupSection extends ConsumerStatefulWidget {
  const WebBackupSection({super.key});

  @override
  ConsumerState<WebBackupSection> createState() => _WebBackupSectionState();
}

class _WebBackupSectionState extends ConsumerState<WebBackupSection> {
  bool _busy = false;

  BackupService get _svc => ref.read(backupServiceProvider);

  Future<void> _download() async {
    setState(() => _busy = true);
    ({String name, int size})? made;
    await runGuarded(context, () async {
      made = await _svc.downloadBrowserBackup(userId: currentUserId(ref));
    });
    if (!mounted) return;
    setState(() => _busy = false);
    final m = made;
    if (m != null) showSuccess(context, context.l10n.webFileDownloaded(m.name));
  }

  Future<void> _restore() async {
    final l = context.l10n;
    final f = await openFile(acceptedTypeGroups: [
      XTypeGroup(label: l.webBackupFiles, extensions: const ['sqlite', 'db', 'sqlite3']),
      XTypeGroup(label: l.webAllFiles),
    ]);
    if (f == null || !mounted) return;
    final Uint8List bytes;
    try {
      bytes = await f.readAsBytes();
    } catch (e) {
      if (mounted) showError(context, e);
      return;
    }
    if (!mounted) return;
    switch (WebDb.checkRestoreBytes(bytes)) {
      case 'notSqlite':
        showError(context, l.settingsErrNotBackup(f.name));
        return;
      case 'newer':
        showError(context, l.webRestoreNewer(f.name));
        return;
    }
    final ok = await confirm(
      context,
      title: l.settingsRestoreTitle,
      message: l.webRestoreConfirm(f.name),
      ok: l.settingsRestore,
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final done = await runGuarded(
      context,
      () => _svc.stageBrowserRestore(f.name, bytes, userId: currentUserId(ref)),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    ref.invalidate(webPendingRestoreProvider);
    if (!done) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        icon: DdIcon(DdIcons.rotateCcw, size: DdSizesTokens.iconLg, color: c.dd.colors.infoText),
        title: Text(c.l10n.webRestoreReloadTitle),
        content: Text(c.l10n.webRestoreReloadMessage),
        actions: [FilledButton(onPressed: WebRuntime.reload, child: Text(c.l10n.webReload))],
      ),
    );
  }

  Future<void> _cancelRestore() async {
    await runGuarded(context, cancelStagedWebRestore, success: context.l10n.settingsRestoreCancelled);
    ref.invalidate(webPendingRestoreProvider);
  }

  void _downloadBeforeRestore(Uint8List bytes) {
    final now = DateTime.now();
    final name = backupFileName(now).replaceFirst('dreampos-', 'dreampos-before-restore-');
    downloadBytes(name, bytes, mime: 'application/vnd.sqlite3');
    showSuccess(context, context.l10n.webFileDownloaded(name));
  }

  @override
  Widget build(BuildContext context) {
    final pending = ref.watch(webPendingRestoreProvider).value ?? false;
    final before = ref.watch(webBeforeRestoreProvider).value;
    final lastIso = ref.watch(settingProvider(SettingKeys.lastBackupAt));
    final last = lastIso == null ? null : DateTime.tryParse(lastIso)?.toLocal();
    final stale = last == null || DateTime.now().difference(last).inDays >= 7;
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    const iconSm = DdSizesTokens.iconSm;

    final download = FilledButton.icon(
      key: const ValueKey('web-backup-download'),
      onPressed: _busy ? null : _download,
      icon: _busy
          ? SizedBox.square(dimension: iconSm, child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary))
          : const DdIcon(DdIcons.download, size: iconSm),
      label: Text(l.webBackupDownload),
    );

    return SectionView(
      title: l.settingsSecBackup,
      description: l.webBackupDesc,
      actions: [download],
      children: [
        if (pending)
          InfoBanner(
            lucide: DdIcons.rotateCcw,
            tone: DdTone.warning,
            text: l.webRestorePending,
            action: TextButton(onPressed: _cancelRestore, child: Text(l.settingsCancelVerb)),
          ),
        SettingsCard(
          padding: const EdgeInsets.all(DdSpace.s16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SettingsIcon(
                stale ? DdIcons.alertTriangle : DdIcons.checkCircle,
                tone: stale ? DdTone.warning : DdTone.success,
                size: DdSizesTokens.avatarMd,
              ),
              const SizedBox(width: DdSpace.s16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l.settingsLastBackup, style: dd.type.label.copyWith(color: c.textSecondary)),
                    const SizedBox(height: DdSpace.s4),
                    Text(
                      last == null ? l.settingsNeverBackedUp : formatDateTime(last),
                      style: dd.type.kpiSm.copyWith(color: c.textPrimary),
                    ),
                    if (stale) ...[
                      const SizedBox(height: DdSpace.s4),
                      Text(l.settingsBackupWeekly, style: dd.type.caption.copyWith(color: c.warningText)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        InfoBanner(lucide: DdIcons.info, tone: DdTone.info, text: l.webBackupNoAuto),
        TileCard(
          children: [
            SettingRow(
              title: l.webRestoreFromFile,
              help: l.webRestoreFromFileHint,
              control: OutlinedButton.icon(
                key: const ValueKey('web-restore-file'),
                onPressed: _busy ? null : _restore,
                icon: const DdIcon(DdIcons.upload, size: iconSm),
                label: Text(l.webChooseFile),
              ),
            ),
            if (before != null)
              SettingRow(
                title: l.webBeforeRestoreCopy,
                help: l.webBeforeRestoreCopyHint(formatBytes(before.length, l)),
                control: OutlinedButton.icon(
                  onPressed: () => _downloadBeforeRestore(before),
                  icon: const DdIcon(DdIcons.download, size: iconSm),
                  label: Text(l.webDownload),
                ),
              ),
          ],
        ),
        InfoBanner(text: l.webRestoreInfo),
      ],
    );
  }
}
