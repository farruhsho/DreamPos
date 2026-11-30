import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../core/providers.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m01_tenancy/domain/settings_logic.dart';
import '../settings_providers.dart';
import '../settings_widgets.dart';

/// «О программе»: version, subscription placeholder, support diagnostics
/// (SET-45).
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
              const SettingsIcon(DdIcons.store, tone: DdTone.primary, size: DdSizesTokens.avatarMd),
              const SizedBox(width: DdSpace.s20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('DreamPOS', style: dd.type.heading1.copyWith(color: c.textPrimary)),
                    const SizedBox(height: DdSpace.s2),
                    Text(l.settingsVersion(appVersion), style: dd.type.body.copyWith(color: c.textSecondary)),
                    const SizedBox(height: DdSpace.s4),
                    Text(l.settingsAboutTagline, style: dd.type.bodySm.copyWith(color: c.textTertiary)),
                  ],
                ),
              ),
            ],
          ),
        ),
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
      ],
    );
  }
}
