import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../core/money.dart';
import '../../../core/providers.dart';
import '../../../l10n/l10n.dart';
import '../settings_logic.dart';
import '../settings_widgets.dart';

/// «Лояльность»: bonus program parameters.
class LoyaltySection extends ConsumerStatefulWidget {
  const LoyaltySection({super.key});

  @override
  ConsumerState<LoyaltySection> createState() => _LoyaltySectionState();
}

class _LoyaltySectionState extends ConsumerState<LoyaltySection> with SettingsFormMixin {
  @override
  List<String> get formKeys => const [SettingKeys.loyaltyEarnPercent, SettingKeys.loyaltyMaxRedeemPercent];

  @override
  String defaultFor(String key) => key == SettingKeys.loyaltyEarnPercent ? '0' : '100';

  @override
  String toDisplay(String key, String stored) => stored.replaceAll('.', ',');

  @override
  String toStored(String key, String display) => formatPercentValue(parsePercent(display) ?? 0);

  @override
  Widget build(BuildContext context) {
    final enabled = SettingSwitch.isOn(ref.watch(settingProvider(SettingKeys.loyaltyEnabled)));
    final earn = parsePercent(ctl(SettingKeys.loyaltyEarnPercent).text);
    final redeem = parsePercent(ctl(SettingKeys.loyaltyMaxRedeemPercent).text);
    final valid = earn != null && redeem != null && earn >= 0 && earn <= 100 && redeem >= 0 && redeem <= 100;
    final l = context.l10n;

    final dd = context.dd;
    return buildForm(
      title: l.settingsSecLoyalty,
      description: l.settingsLoyaltyDesc,
      actions: [
        DdStatusPill(
          label: enabled ? l.commonEnabled : l.commonDisabled,
          tone: enabled ? DdTone.success : DdTone.neutral,
        ),
      ],
      children: [
        TileCard(
          children: [
            SettingSwitch(
              settingKey: SettingKeys.loyaltyEnabled,
              title: l.settingsLoyaltyEnabled,
              subtitle: l.settingsLoyaltyEnabledHint,
            ),
          ],
        ),
        SettingsGroup(
          title: l.settingsRules,
          child: SettingsCard(
            padding: const EdgeInsets.all(DdSpace.s20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!enabled) ...[InfoBanner(text: l.settingsLoyaltyOff), const SizedBox(height: DdSpace.s16)],
                LayoutBuilder(
                  builder: (context, c) {
                    final earnField = TextFormField(
                      controller: ctl(SettingKeys.loyaltyEarnPercent),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: l.settingsEarnLabel,
                        suffixText: '%',
                        helperMaxLines: 3,
                        helperText: l.settingsPercentRangeHelper,
                      ),
                      validator: (v) => validatePercent(v),
                      onFieldSubmitted: (_) => save(),
                    );
                    final redeemField = TextFormField(
                      controller: ctl(SettingKeys.loyaltyMaxRedeemPercent),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: l.settingsRedeemLabel,
                        suffixText: l.settingsRedeemSuffix,
                        helperMaxLines: 3,
                        helperText: l.settingsPercentRangeHelper,
                      ),
                      validator: (v) => validatePercent(v),
                      onFieldSubmitted: (_) => save(),
                    );
                    if (c.maxWidth < 520) {
                      return Column(
                        children: [
                          earnField,
                          const SizedBox(height: DdSpace.s12),
                          redeemField,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: earnField),
                        const SizedBox(width: DdSpace.s16),
                        Expanded(child: redeemField),
                      ],
                    );
                  },
                ),
                const SizedBox(height: DdSpace.s16),
                InfoBanner(
                  lucide: DdIcons.calculator,
                  tone: valid ? DdTone.success : DdTone.warning,
                  text: valid ? loyaltyExample(earn, redeem, Money.currency, l) : l.settingsLoyaltyEnterPercents,
                ),
                const SizedBox(height: DdSpace.s12),
                Text(l.settingsLoyaltyReturnInfo, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
