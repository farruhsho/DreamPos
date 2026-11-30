import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../core/money.dart';
import '../../../core/providers.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../settings_logic.dart';
import '../settings_providers.dart';
import '../settings_widgets.dart';

/// «Валюта и налоги».
class CurrencySection extends ConsumerStatefulWidget {
  const CurrencySection({super.key});

  @override
  ConsumerState<CurrencySection> createState() => _CurrencySectionState();
}

class _CurrencySectionState extends ConsumerState<CurrencySection> with SettingsFormMixin {
  @override
  List<String> get formKeys => const [SettingKeys.defaultVatPercent];

  @override
  String defaultFor(String key) => '0';

  @override
  String toStored(String key, String display) => formatPercentValue(parsePercent(display) ?? 0);

  String _presetName(CurrencyConfig c, AppLocalizations l) => switch (c.code) {
    'UZS' => l.settingsCurUzs,
    'TJS' => l.settingsCurTjs,
    'KZT' => l.settingsCurKzt,
    'KGS' => l.settingsCurKgs,
    'RUB' => l.settingsCurRub,
    'USD' => l.settingsCurUsd,
    _ => c.code,
  };

  bool _choosing = false;

  Future<void> _choose(CurrencyConfig c, CurrencyConfig current) async {
    if (c.code == current.code || _choosing) return;
    _choosing = true;
    try {
      await _doChoose(c, current);
    } finally {
      _choosing = false;
    }
  }

  Future<void> _doChoose(CurrencyConfig c, CurrencyConfig current) async {
    final locked = await hasAnySale(ref.read(databaseProvider));
    if (!mounted) return;
    if (locked) {
      showError(context, currencyLockedMessage);
      return;
    }
    final products = ref.read(activeProductCountProvider).value ?? 0;
    final sample = 15000 * current.factor;
    final rescale = products > 0 && c.decimals != current.decimals;
    final settings = ref.read(settingsProvider).value ?? const <String, String>{};
    final changes = currencyChangeSettings(c, settings);
    final resetsCash = changes.containsKey(SettingKeys.posBanknotes) || changes.containsKey(SettingKeys.cashRounding);
    final l = context.l10n;
    final ok = await confirm(
      context,
      title: l.settingsCurChangeTitle(c.code),
      message: [
        l.settingsCurChangeSymbol(c.symbol),
        if (rescale)
          l.settingsCurChangeRescale('$products', Money.format(sample, c: current), Money.format(sample, c: c)),
        if (resetsCash) l.settingsCurChangeResetsCash,
        l.settingsCurChangeFinal,
      ].join('\n\n'),
      ok: l.settingsCurChangeOk,
      destructive: rescale,
    );
    if (!ok || !mounted) return;
    // changeCurrency re-checks for sales inside the write transaction.
    await runGuarded(
      context,
      () => changeCurrency(ref.read(databaseProvider), c, settings, userId: currentUserId(ref)),
      success: context.l10n.settingsCurrencyValue(_presetName(c, context.l10n)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider).value ?? const {};
    final current = CurrencyConfig.fromSettings(settings);
    final hasSales = ref.watch(hasSalesProvider);
    final locked = hasSales.value ?? true; // locked until we know
    final dd = context.dd;
    final c0 = dd.colors;
    final l = context.l10n;

    return buildForm(
      title: l.settingsSecCurrency,
      description: l.settingsCurrencyDesc,
      children: [
        SettingsGroup(
          title: l.settingsCurBase,
          titleTrailing: locked && hasSales.hasValue
              ? Tooltip(
                  message: l.settingsCurLockedTooltip,
                  child: DdIcon(DdIcons.lock, size: DdSizesTokens.iconSm, color: c0.textTertiary),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasSales.hasValue && locked) ...[
                InfoBanner(lucide: DdIcons.lock, tone: DdTone.warning, text: l.settingsCurLockedBanner),
                const SizedBox(height: DdSpace.s12),
              ],
              if (hasSales.hasError) ...[
                InfoBanner(
                  lucide: DdIcons.alertCircle,
                  tone: DdTone.danger,
                  text: l.settingsCurCheckFailed(errorText(hasSales.error!)),
                ),
                const SizedBox(height: DdSpace.s12),
              ],
              TileCard(
                children: [
                  for (final c in CurrencyConfig.presets)
                    ListTile(
                      key: ValueKey('currency-${c.code}'),
                      enabled: !locked || c.code == current.code,
                      selected: c.code == current.code,
                      selectedColor: c0.textPrimary,
                      contentPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s4),
                      // ISO code, not the symbol: сум/сомони/сом all start with «с».
                      leading: _CodeBadge(c.code),
                      title: Text('${_presetName(c, l)} (${c.code})', style: dd.type.bodyStrong),
                      subtitle: Text(
                        c.decimals > 0
                            ? l.settingsCurExampleCents(Money.format(123450, c: c))
                            : l.settingsCurExampleNoCents(Money.format(1234500, c: c)),
                        style: dd.type.bodySm.copyWith(color: c0.textTertiary),
                      ),
                      trailing: c.code != current.code
                          ? null
                          : DdIcon(
                              locked ? DdIcons.lock : DdIcons.checkCircle,
                              size: DdSizesTokens.iconSm,
                              color: locked ? c0.textTertiary : c0.primaryText,
                            ),
                      onTap: locked ? null : () => _choose(c, current),
                    ),
                ],
              ),
            ],
          ),
        ),
        SettingsGroup(
          title: l.commonVat,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsCard(
                padding: const EdgeInsets.all(DdSpace.s20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NarrowField(
                      child: TextFormField(
                        controller: ctl(SettingKeys.defaultVatPercent),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: l.settingsVatDefault,
                          suffixText: '%',
                          helperMaxLines: 3,
                          helperText: l.settingsVatHelper,
                        ),
                        validator: (v) => validatePercent(v, max: 50),
                        onFieldSubmitted: (_) => save(),
                      ),
                    ),
                    const SizedBox(height: DdSpace.s12),
                    Wrap(
                      spacing: DdSpace.s8,
                      runSpacing: DdSpace.s8,
                      children: [
                        for (final v in const ['0', '12', '15', '20'])
                          ActionChip(label: Text('$v %'), onPressed: () => ctl(SettingKeys.defaultVatPercent).text = v),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: DdSpace.s12),
              InfoBanner(text: l.settingsVatInfo),
            ],
          ),
        ),
      ],
    );
  }
}

/// ISO code tile (`set-badge-code`): 32, surface-2, mono 600.
class _CodeBadge extends StatelessWidget {
  const _CodeBadge(this.code);
  final String code;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Container(
      constraints: const BoxConstraints(
        minWidth: DdSizesTokens.avatarSm + DdSpace.s16,
        minHeight: DdSizesTokens.controlSm,
      ),
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s6),
      decoration: BoxDecoration(
        color: dd.colors.surface2,
        borderRadius: DdRadius.borderSm,
        border: Border.all(color: dd.colors.borderDefault),
      ),
      // Shrink-wrapped centre: a plain `alignment` would make the badge take
      // the whole ListTile leading slot.
      child: Align(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          code,
          style: dd.type.monoSm.copyWith(color: dd.colors.textSecondary, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
