import 'dart:io';

import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/store_profiles_ui.dart' show StoreProfilesSettingsGroup;
import '../../../core/db/web_db.dart';
import '../../../core/providers.dart';
import '../../../core/design/design.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m01_tenancy/domain/settings_logic.dart';
import '../settings_providers.dart';
import '../settings_widgets.dart';

/// «Данные»: demo mode info and CSV export.
class DataSection extends ConsumerStatefulWidget {
  const DataSection({super.key});

  @override
  ConsumerState<DataSection> createState() => _DataSectionState();
}

class _DataSectionState extends ConsumerState<DataSection> {
  String? _busy;

  /// Path of the last export (a file name in the browser build, where the
  /// export is a download).
  String? _lastExport;

  Future<void> _export(String what) async {
    setState(() => _busy = what);
    final svc = ref.read(backupServiceProvider);
    String? path;
    // a phone's documents folder is the app's own: no file manager shows
    // it — the table also goes to the clipboard (as the platform exports do)
    final phone = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
    var copied = false;
    await runGuarded(context, () async {
      if (kIsWeb) {
        path = await svc.downloadExport(what, userId: currentUserId(ref));
        return;
      }
      final File f = what == 'products'
          ? await svc.exportProducts(userId: currentUserId(ref))
          : await svc.exportCustomers(userId: currentUserId(ref));
      path = f.path;
      if (phone) {
        try {
          final text = await f.readAsString();
          // not awaited: the clipboard never blocks the message
          unawaited(Clipboard.setData(ClipboardData(text: text)));
          copied = true;
        } catch (_) {
          // the file is there; only the copy failed
        }
      }
    });
    if (!mounted) return;
    setState(() {
      _busy = null;
      if (path != null) _lastExport = path;
    });
    if (path != null) {
      final l = context.l10n;
      showSuccess(context, kIsWeb ? l.webFileDownloaded(path!) : (copied ? l.settingsFileSavedPhone(path!) : l.settingsFileSaved(path!)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final demo = ref.watch(settingProvider(SettingKeys.demoMode)) == '1';
    final dbPath = ref.watch(databasePathProvider).value;
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;

    Widget exportRow(String what, String title, String subtitle) => SettingRow(
      title: title,
      help: subtitle,
      control: OutlinedButton.icon(
        onPressed: _busy != null ? null : () => _export(what),
        icon: _busy == what
            ? const SizedBox.square(dimension: DdSizesTokens.iconSm, child: CircularProgressIndicator(strokeWidth: 2))
            : const DdIcon(DdIcons.download, size: DdSizesTokens.iconSm),
        label: const Text('CSV'),
      ),
    );

    return SectionView(
      title: l.settingsSecData,
      description: l.settingsDataDesc,
      children: [
        // R5b: the stores kept on this device (only where profiles work).
        const StoreProfilesSettingsGroup(),
        SettingsGroup(
          title: l.settingsMode,
          child: SettingsCard(
            padding: const EdgeInsets.all(DdSpace.s20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // SET-32 hero style: tone tile, title, text.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SettingsIcon(
                      demo ? DdIcons.flask : DdIcons.database,
                      tone: demo ? DdTone.warning : DdTone.success,
                      size: DdSizesTokens.avatarMd,
                    ),
                    const SizedBox(width: DdSpace.s16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            demo ? l.settingsDemoMode : l.settingsLiveDb,
                            style: dd.type.heading3.copyWith(color: c.textPrimary),
                          ),
                          const SizedBox(height: DdSpace.s4),
                          Text(
                            demo ? l.settingsDemoText : l.settingsLiveText,
                            style: dd.type.body.copyWith(color: c.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (demo) ...[
                  const SizedBox(height: DdSpace.s16),
                  InfoBanner(tone: DdTone.warning, lucide: DdIcons.alertTriangle, text: l.settingsDemoWarning),
                  const SizedBox(height: DdSpace.s16),
                  // Web: no program to close and no file; the browser's site data is the database.
                  SettingsSteps(kIsWeb
                      ? [l.settingsDemoStep1, l.webDemoStep2, l.webDemoStep3, l.webDemoStep4]
                      : [l.settingsDemoStep1, l.settingsDemoStep2, l.settingsDemoStep3, l.settingsDemoStep4]),
                  if (dbPath != null && !kIsWeb) ...[
                    const SizedBox(height: DdSpace.s16),
                    SettingsCodeBox(l.settingsDbFile(dbPath)),
                    const SizedBox(height: DdSpace.s8),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: () => copyToClipboard(context, dbPath, message: l.settingsPathCopied),
                        icon: const DdIcon(DdIcons.copy, size: DdSizesTokens.iconSm),
                        label: Text(l.settingsCopyDbPath),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
        SettingsGroup(
          title: l.commonExport,
          description: kIsWeb ? l.webExportInfo : l.settingsExportInfo,
          child: TileCard(
            children: [
              exportRow('products', l.commonProducts, l.settingsExportProductsHint),
              exportRow('customers', l.commonCustomers, l.settingsExportCustomersHint),
              if (_lastExport != null)
                SettingRow(
                  leading: const SettingsIcon(DdIcons.checkCircle, tone: DdTone.success),
                  title: l.settingsLastFile,
                  helpWidget: SelectableText(_lastExport!, style: dd.type.monoSm.copyWith(color: c.textTertiary)),
                  control: kIsWeb
                      ? null
                      : IconButton(
                          tooltip: l.settingsCopyPath,
                          icon: const DdIcon(DdIcons.copy),
                          onPressed: () => copyToClipboard(context, _lastExport!, message: l.settingsPathCopied),
                        ),
                ),
            ],
          ),
        ),
        if (kIsWeb) const _BrowserStorageGroup(),
      ],
    );
  }
}

/// Browser build: where the data lives and whether the browser keeps it
/// (docs/WEB.md, risks).
class _BrowserStorageGroup extends ConsumerWidget {
  const _BrowserStorageGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final persisted = ref.watch(webStoragePersistedProvider).value;
    final mode = WebDb.storage ?? '?';
    final unsafe = WebDb.storageUnsafe;
    return SettingsGroup(
      title: l.webStorageTitle,
      description: l.webStorageHint,
      child: TileCard(
        children: [
          SettingRow(
            leading: SettingsIcon(DdIcons.database, tone: unsafe ? DdTone.danger : DdTone.success),
            title: l.webStorageMode,
            helpWidget: SettingsCodeBox(mode),
          ),
          SettingRow(
            leading: SettingsIcon(
              persisted == true ? DdIcons.checkCircle : DdIcons.alertTriangle,
              tone: persisted == true ? DdTone.success : DdTone.warning,
            ),
            title: persisted == true ? l.webStoragePersisted : l.webStorageNotPersisted,
            help: persisted == true ? null : l.webStorageNotPersistedHint,
          ),
          if (unsafe)
            InfoBanner(lucide: DdIcons.alertTriangle, tone: DdTone.danger, text: l.webStorageUnsafe),
        ],
      ),
    );
  }
}
