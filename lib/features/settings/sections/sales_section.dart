import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../core/money.dart';
import '../../../core/providers.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m01_tenancy/domain/settings_logic.dart';
import '../settings_widgets.dart';

/// «Продажи»: rules the POS enforces.
class SalesSection extends ConsumerStatefulWidget {
  const SalesSection({super.key});

  @override
  ConsumerState<SalesSection> createState() => _SalesSectionState();
}

class _SalesSectionState extends ConsumerState<SalesSection> with SettingsFormMixin {
  CurrencyConfig get _cur => Money.currency;

  /// Sample total for the rounding example; has a non-round minor part so the
  /// example shows an actual change for currencies with decimals as well.
  int get _roundingSample => 12370 * _cur.factor + (_cur.decimals > 0 ? 37 : 0);

  @override
  List<String> get formKeys => const [SettingKeys.returnDays, SettingKeys.posBanknotes];

  @override
  String defaultFor(String key) => key == SettingKeys.returnDays ? '14' : '';

  @override
  String toDisplay(String key, String stored) =>
      key == SettingKeys.posBanknotes ? banknotesToInput(stored, _cur) : stored;

  @override
  String toStored(String key, String display) =>
      key == SettingKeys.posBanknotes ? parseBanknotes(display, _cur).stored : '${int.parse(display.trim())}';

  Future<bool> _confirmShift(BuildContext context, bool on) async {
    if (on) return true;
    return confirm(
      context,
      title: context.l10n.settingsShiftOffTitle,
      message: context.l10n.settingsShiftOffMessage,
      ok: context.l10n.settingsShiftOffOk,
      destructive: true,
    );
  }

  Future<bool> _confirmNegative(BuildContext context, bool on) async {
    if (!on) return true;
    return confirm(
      context,
      title: context.l10n.settingsNegativeTitle,
      message: context.l10n.settingsNegativeMessage,
      ok: context.l10n.settingsAllow,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider).value ?? const {};
    final rounding = settings[SettingKeys.cashRounding] ?? 'none';
    final days = int.tryParse(ctl(SettingKeys.returnDays).text.trim());
    final defaults = defaultBanknotes(_cur);
    final parsed = parseBanknotes(ctl(SettingKeys.posBanknotes).text, _cur);
    final shown = parsed.ok && parsed.values.isNotEmpty ? parsed.values : defaults;
    final l = context.l10n;
    final dd = context.dd;

    return buildForm(
      title: l.settingsSecSales,
      description: l.settingsSalesDesc,
      children: [
        SettingsGroup(
          title: l.settingsControl,
          child: TileCard(
            children: [
              SettingSwitch(
                settingKey: SettingKeys.requireShift,
                defaultOn: true,
                title: l.settingsRequireShift,
                subtitle: l.settingsRequireShiftHint,
                confirmChange: _confirmShift,
              ),
              SettingSwitch(
                settingKey: SettingKeys.allowNegativeStock,
                title: l.settingsAllowNegative,
                subtitle: l.settingsAllowNegativeHint,
                confirmChange: _confirmNegative,
              ),
              SettingSwitch(
                settingKey: SettingKeys.debtRequiresLimit,
                title: l.settingsDebtLimit,
                subtitle: l.settingsDebtLimitHint,
              ),
            ],
          ),
        ),
        // SET-30-security «PIN и вход на кассе»: the sign-in mode (UR §7.1
        // ПР-U07, AUTH-12) and the lock steps of INV-12. Absent = PIN-only.
        SettingsGroup(
          title: l.settingsLoginGroup,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isLoginPinOnly(settings[SettingKeys.loginPinOnly])) ...[
                InfoBanner(
                  key: const ValueKey('login-pin-only-banner'),
                  text: l.settingsLoginPinOnlyBanner,
                  tone: DdTone.warning,
                  lucide: DdIcons.shieldAlert,
                ),
                const SizedBox(height: DdSpace.s12),
              ],
              TileCard(
                children: [
                  SettingSwitch(
                    key: const ValueKey('login-pin-only-switch'),
                    settingKey: SettingKeys.loginPinOnly,
                    defaultOn: true,
                    title: l.settingsLoginPinOnly,
                    subtitle: l.settingsLoginPinOnlyHint,
                  ),
                  SettingRow(
                    title: l.settingsLoginLockTitle,
                    help: l.settingsLoginLockHint,
                    control: Text(l.settingsLoginLockSteps,
                        style: dd.type.bodyStrong.copyWith(color: dd.colors.textSecondary)),
                  ),
                ],
              ),
            ],
          ),
        ),
        SettingsGroup(
          title: l.settingsReturns,
          child: SettingsCard(
            padding: const EdgeInsets.all(DdSpace.s20),
            child: NarrowField(
              maxWidth: 480,
              child: DdTextField(
                controller: ctl(SettingKeys.returnDays),
                keyboardType: TextInputType.number,
                label: l.settingsReturnDays,
                suffixText: l.settingsDaysSuffix,
                helperMaxLines: 3,
                helper: days == 0 ? l.settingsReturnNoLimit : l.settingsReturnWithin('${days ?? '…'}'),
                numeric: true,
                validator: validateReturnDays,
                onSubmitted: (_) => save(),
              ),
            ),
          ),
        ),
        SettingsGroup(
          title: l.settingsQuickCash,
          child: SettingsCard(
            padding: const EdgeInsets.all(DdSpace.s20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DdTextField(
                  controller: ctl(SettingKeys.posBanknotes),
                  label: l.settingsBanknotesLabel,
                  hint: defaults.map((v) => Money.toInput(v, c: _cur)).join(', '),
                  helperMaxLines: 3,
                  helper: l.settingsBanknotesHelper('$maxBanknotes'),
                  suffixText: _cur.symbol,
                  validator: (v) => parseBanknotes(v ?? '', _cur).error,
                  onSubmitted: (_) => save(),
                ),
                const SizedBox(height: DdSpace.s16),
                Text(l.settingsPosButtons, style: dd.type.label.copyWith(color: dd.colors.textSecondary)),
                const SizedBox(height: DdSpace.s8),
                Wrap(
                  spacing: DdSpace.s8,
                  runSpacing: DdSpace.s8,
                  children: [
                    for (final v in shown)
                      Chip(
                        label: Text(
                          Money.format(v, withSymbol: false, c: _cur),
                          style: dd.type.label.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        SettingsGroup(
          title: l.settingsCashRounding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsCard(
                padding: const EdgeInsets.all(DdSpace.s20),
                child: NarrowField(
                  maxWidth: 480,
                  child: DdField(
                    label: l.settingsRoundingLabel,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('rounding-$rounding'),
                      initialValue: cashRoundingOptions.contains(rounding) ? rounding : 'none',
                      items: [
                        for (final o in cashRoundingOptions)
                          DropdownMenuItem(value: o, child: Text(cashRoundingLabel(o, _cur, l))),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        runGuarded(
                          context,
                          () => applySettings(ref, {SettingKeys.cashRounding: v}),
                          success: l.settingsRoundingChanged(cashRoundingLabel(v, _cur, l).toLowerCase()),
                        );
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(height: DdSpace.s12),
              InfoBanner(
                text: rounding == 'none'
                    ? l.settingsRoundingOff
                    : l.settingsRoundingExample(
                        Money.format(_roundingSample, c: _cur),
                        Money.format(roundCash(_roundingSample, int.tryParse(rounding) ?? 0), c: _cur),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
