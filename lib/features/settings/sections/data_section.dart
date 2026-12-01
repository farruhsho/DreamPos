import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/store_profiles_ui.dart' show StoreProfilesSettingsGroup;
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
  File? _lastExport;

  Future<void> _export(String what) async {
    setState(() => _busy = what);
    final svc = ref.read(backupServiceProvider);
    File? f;
    await runGuarded(context, () async {
      f = what == 'products'
          ? await svc.exportProducts(userId: currentUserId(ref))
          : await svc.exportCustomers(userId: currentUserId(ref));
    });
    if (!mounted) return;
    setState(() {
      _busy = null;
      if (f != null) _lastExport = f;
    });
    if (f != null) showSuccess(context, context.l10n.settingsFileSaved(f!.path));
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
                  SettingsSteps([l.settingsDemoStep1, l.settingsDemoStep2, l.settingsDemoStep3, l.settingsDemoStep4]),
                  if (dbPath != null) ...[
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
          description: l.settingsExportInfo,
          child: TileCard(
            children: [
              exportRow('products', l.commonProducts, l.settingsExportProductsHint),
              exportRow('customers', l.commonCustomers, l.settingsExportCustomersHint),
              if (_lastExport != null)
                SettingRow(
                  leading: const SettingsIcon(DdIcons.checkCircle, tone: DdTone.success),
                  title: l.settingsLastFile,
                  helpWidget: SelectableText(_lastExport!.path, style: dd.type.monoSm.copyWith(color: c.textTertiary)),
                  control: IconButton(
                    tooltip: l.settingsCopyPath,
                    icon: const DdIcon(DdIcons.copy),
                    onPressed: () => copyToClipboard(context, _lastExport!.path, message: l.settingsPathCopied),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
