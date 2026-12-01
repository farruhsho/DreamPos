import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/web_db.dart';
import '../../../core/db/web_db_ops.dart';
import '../../../core/design/design.dart';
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

/// Copies of the data taken before restores (IndexedDB), newest first.
final webBeforeRestoreProvider = FutureProvider.autoDispose<List<BeforeRestoreCopy>>((_) => beforeRestoreCopies());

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

  /// Why the last restore was not applied ([webRestoreResult]).
  String? _result = webRestoreResult();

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
    setState(() => _busy = true);
    final why = await verifyWebRestoreBytes(bytes);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (why) {
      case 'notSqlite':
        showError(context, l.settingsErrNotBackup(f.name));
        return;
      case 'newer':
        showError(context, l.webRestoreNewer(f.name));
        return;
      case 'damaged':
        showError(context, l.webRestoreDamaged(f.name));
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

  Future<void> _downloadBeforeRestore(BeforeRestoreCopy copy) async {
    String? name;
    await runGuarded(context, () async {
      name = await _svc.downloadBeforeRestoreCopy(copy, userId: currentUserId(ref));
    });
    final n = name;
    if (mounted && n != null) showSuccess(context, context.l10n.webFileDownloaded(n));
  }

  Future<void> _deleteBeforeRestore(BeforeRestoreCopy copy) async {
    final l = context.l10n;
    final ok = await confirm(
      context,
      title: l.commonDelete,
      message: l.webBeforeRestoreDeleteConfirm(_copyDate(copy)),
      ok: l.commonDelete,
      destructive: true,
    );
    if (!ok || !mounted) return;
    await runGuarded(context, () => _svc.deleteBeforeRestore(copy, userId: currentUserId(ref)));
    ref.invalidate(webBeforeRestoreProvider);
  }

  static String _copyDate(BeforeRestoreCopy c) => c.at == null ? '—' : formatDateTime(c.at!.toLocal());

  void _hideResult() {
    clearWebRestoreResult();
    setState(() => _result = null);
  }

  @override
  Widget build(BuildContext context) {
    final pending = ref.watch(webPendingRestoreProvider).value ?? false;
    final copies = ref.watch(webBeforeRestoreProvider).value ?? const <BeforeRestoreCopy>[];
    final result = _result;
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
        if (result != null)
          InfoBanner(
            lucide: DdIcons.alertTriangle,
            tone: result == 'rolledBack' ? DdTone.danger : DdTone.warning,
            text: result == 'rolledBack' ? l.webRestoreRolledBack : l.webRestoreAborted,
            action: TextButton(onPressed: _hideResult, child: Text(l.commonClose)),
          ),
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
            for (final copy in copies)
              SettingRow(
                title: l.webBeforeRestoreCopy,
                help: l.webBeforeRestoreCopyHint(_copyDate(copy), formatBytes(copy.size, l)),
                control: Wrap(
                  spacing: DdSpace.s8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _downloadBeforeRestore(copy),
                      icon: const DdIcon(DdIcons.download, size: iconSm),
                      label: Text(l.webDownload),
                    ),
                    IconButton(
                      tooltip: l.commonDelete,
                      onPressed: () => _deleteBeforeRestore(copy),
                      icon: const DdIcon(DdIcons.trash, size: iconSm),
                    ),
                  ],
                ),
              ),
          ],
        ),
        InfoBanner(text: l.webRestoreInfo),
      ],
    );
  }
}
