import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/design/design.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m22_data/application/backup_service.dart';
import '../../../modules/m22_data/application/store_profiles.dart' show appRestartProvider;
import '../../../modules/m01_tenancy/domain/settings_logic.dart';
import '../settings_providers.dart';
import '../settings_widgets.dart';

/// «Резервное копирование».
class BackupSection extends ConsumerStatefulWidget {
  const BackupSection({super.key});

  @override
  ConsumerState<BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends ConsumerState<BackupSection> {
  bool _busy = false;

  BackupService get _svc => ref.read(backupServiceProvider);

  void _refresh() {
    ref.invalidate(backupsListProvider);
    ref.invalidate(pendingRestoreProvider);
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    BackupInfo? made;
    await runGuarded(context, () async {
      made = await _svc.create(userId: currentUserId(ref));
    });
    if (!mounted) return;
    setState(() => _busy = false);
    _refresh();
    if (made != null) {
      showSuccess(context, context.l10n.settingsBackupCreated(made!.name, formatBytes(made!.size, context.l10n)));
    }
  }

  Future<void> _delete(BackupInfo b) async {
    final l = context.l10n;
    final ok = await confirm(
      context,
      title: l.settingsBackupDeleteTitle,
      message: l.settingsBackupDeleteMessage(b.name, formatDateTime(b.date), formatBytes(b.size, l)),
      ok: l.commonDelete,
      destructive: true,
    );
    if (!ok || !mounted) return;
    await runGuarded(
      context,
      () => _svc.delete(b, userId: currentUserId(ref)),
      success: context.l10n.settingsBackupDeleted,
    );
    _refresh();
  }

  Future<void> _restore(BackupInfo b) async {
    final l = context.l10n;
    final ok = await confirm(
      context,
      title: l.settingsRestoreTitle,
      message: l.settingsRestoreMessage(formatDateTime(b.date)),
      ok: l.settingsRestore,
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final done = await runGuarded(context, () async {
      await _svc.create(userId: currentUserId(ref)); // safety copy of current data
      await _svc.stageRestore(b, userId: currentUserId(ref));
    });
    if (!mounted) return;
    setState(() => _busy = false);
    _refresh();
    if (done) {
      // «Перезапустить сейчас» where the app can restart itself: no sale is
      // made between the staging and the restart
      final restart = ref.read(appRestartProvider);
      final now = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const SettingsIcon(DdIcons.rotateCcw, tone: DdTone.info, size: DdSizesTokens.avatarMd),
          title: Text(c.l10n.settingsRestartTitle),
          content: Text(c.l10n.settingsRestartMessage),
          actions: [
            if (restart != null) TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.l10n.settingsRestartLater)),
            FilledButton(
              key: const ValueKey('backup-restart-now'),
              onPressed: () => Navigator.pop(c, restart != null),
              child: Text(restart != null ? c.l10n.settingsRestartNow : c.l10n.settingsGotIt),
            ),
          ],
        ),
      );
      if (now == true && restart != null) await restart();
    }
  }

  Future<void> _cancelRestore() async {
    await runGuarded(
      context,
      () => _svc.cancelPendingRestore(userId: currentUserId(ref)),
      success: context.l10n.settingsRestoreCancelled,
    );
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final backups = ref.watch(backupsListProvider);
    final pending = ref.watch(pendingRestoreProvider).value ?? false;
    final lastIso = ref.watch(settingProvider(SettingKeys.lastBackupAt));
    final last = lastIso == null ? null : DateTime.tryParse(lastIso)?.toLocal();
    final stale = last == null || DateTime.now().difference(last).inDays >= 7;
    final dirPath = ref.watch(_backupsDirProvider).value;
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;

    final create = FilledButton.icon(
      onPressed: _busy ? null : _create,
      icon: _busy
          ? SizedBox.square(
              dimension: DdSizesTokens.iconSm,
              child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary),
            )
          : const DdIcon(DdIcons.archive, size: DdSizesTokens.iconSm),
      label: Text(l.settingsBackupCreateNow),
    );

    return SectionView(
      title: l.settingsSecBackup,
      description: l.settingsBackupDesc,
      actions: [create],
      children: [
        // a phone keeps its copies in the app's own memory: they go with the
        // app (and with the phone)
        if (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS)
          InfoBanner(
            lucide: DdIcons.info,
            tone: DdTone.info,
            text: l.settingsBackupPhoneNote,
          ),
        if (pending)
          InfoBanner(
            lucide: DdIcons.rotateCcw,
            tone: DdTone.warning,
            text: l.settingsRestorePending,
            action: TextButton(onPressed: _cancelRestore, child: Text(l.settingsCancelVerb)),
          ),
        // Last backup as a stat card (SET-35 `set-stat-sm`).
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
        TileCard(
          children: [
            SettingSwitch(
              settingKey: SettingKeys.autoBackupDaily,
              title: l.settingsAutoBackup,
              subtitle: l.settingsAutoBackupHint,
            ),
            if (dirPath != null)
              SettingRow(
                title: l.settingsBackupFolder,
                helpWidget: Padding(
                  padding: const EdgeInsets.only(top: DdSpace.s4),
                  child: SettingsCodeBox(dirPath),
                ),
                control: IconButton(
                  tooltip: l.settingsCopyPath,
                  icon: const DdIcon(DdIcons.copy),
                  onPressed: () => copyToClipboard(context, dirPath, message: l.settingsPathCopied),
                ),
              ),
          ],
        ),
        SettingsGroup(
          title: l.settingsBackups,
          stacked: true,
          trailing: IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: l.settingsRefresh,
            onPressed: _refresh,
            icon: const DdIcon(DdIcons.refresh),
          ),
          child: SettingsCard(
            child: AsyncView(
              value: backups,
              onRetry: _refresh,
              data: (list) => list.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(DdSpace.s20),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SettingsIcon(DdIcons.archive),
                          const SizedBox(width: DdSpace.s12),
                          Expanded(
                            child: Text(l.settingsNoBackups, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, b) in list.indexed) ...[
                          if (i > 0) Divider(height: 1, thickness: 1, color: c.borderSubtle),
                          ListTile(
                            contentPadding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s2, DdSpace.s8, DdSpace.s2),
                            leading: const SettingsIcon(DdIcons.archive),
                            title: Text(
                              formatDateTime(b.date),
                              style: dd.type.bodyStrong.copyWith(
                                color: c.textPrimary,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            subtitle: Text(
                              b.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: dd.type.monoSm.copyWith(color: c.textTertiary),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(formatBytes(b.size, l), style: dd.type.numeric.copyWith(color: c.textSecondary)),
                                PopupMenuButton<String>(
                                  tooltip: l.commonActions,
                                  enabled: !_busy,
                                  icon: const DdIcon(DdIcons.moreHorizontal),
                                  onSelected: (v) => switch (v) {
                                    'restore' => _restore(b),
                                    'copy' => copyToClipboard(context, b.file.path, message: l.settingsPathCopied),
                                    _ => _delete(b),
                                  },
                                  itemBuilder: (_) => [
                                    PopupMenuItem(
                                      value: 'restore',
                                      child: SettingsMenuRow(DdIcons.history, l.settingsRestore),
                                    ),
                                    PopupMenuItem(
                                      value: 'copy',
                                      child: SettingsMenuRow(DdIcons.copy, l.settingsCopyPath),
                                    ),
                                    const PopupMenuDivider(),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: SettingsMenuRow(DdIcons.trash, l.commonDelete, danger: true),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        ),
        InfoBanner(text: l.settingsRestoreInfo),
      ],
    );
  }
}

final _backupsDirProvider = FutureProvider.autoDispose<String>(
  (ref) async => (await ref.watch(backupServiceProvider).backupsDir()).path,
);
