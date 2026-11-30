import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../core/providers.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m01_tenancy/domain/settings_logic.dart';
import '../settings_widgets.dart';

/// «Внешний вид»: light / dark theme (applied instantly by app.dart) and the
/// interface language (SET-14).
class AppearanceSection extends ConsumerWidget {
  const AppearanceSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(settingProvider(SettingKeys.themeMode));
    final mode = v == 'light' || v == 'dark' ? v! : 'system';
    final l = context.l10n;
    void pick(String m) {
      if (m == mode) return;
      runGuarded(context, () => applySettings(ref, {SettingKeys.themeMode: m}));
    }

    final choices = [('system', l.settingsThemeAuto), ('light', l.settingsThemeLight), ('dark', l.settingsThemeDark)];
    return SectionView(
      title: l.settingsSecAppearance,
      description: l.settingsAppearanceDesc,
      children: [
        SettingsGroup(
          title: l.settingsTheme,
          description: l.settingsThemeHint,
          child: SettingsCard(
            padding: const EdgeInsets.all(DdSpace.s20),
            child: LayoutBuilder(
              builder: (context, c) {
                // `set-choice` cards: 3 columns, stacked on narrow phones.
                final cards = [
                  for (final (value, label) in choices)
                    _ThemeChoice(
                      key: ValueKey('theme-$value'),
                      mode: value,
                      label: label,
                      selected: mode == value,
                      onTap: () => pick(value),
                    ),
                ];
                if (c.maxWidth < 420) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, w) in cards.indexed) ...[if (i > 0) const SizedBox(height: DdSpace.s12), w],
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (i, w) in cards.indexed) ...[
                      if (i > 0) const SizedBox(width: DdSpace.s12),
                      Expanded(child: w),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
        // l10n foundation: UI language picker (device preference ui_locale)
        SettingsGroup(
          title: l.coreUiLanguage,
          child: SettingsCard(
            padding: const EdgeInsets.all(DdSpace.s20),
            child: Align(alignment: AlignmentDirectional.centerStart, child: const UiLanguagePicker()),
          ),
        ),
      ],
    );
  }
}

/// Theme option card (`set-choice`): mini preview, radio mark and label.
class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({super.key, required this.mode, required this.label, required this.selected, required this.onTap});

  final String mode;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final preview = switch (mode) {
      'light' => _Preview(palette: DdColors.light),
      'dark' => _Preview(palette: DdColors.dark),
      _ => Row(
        children: [
          Expanded(
            child: _Preview(palette: DdColors.light, half: _Half.start),
          ),
          Expanded(
            child: _Preview(palette: DdColors.dark, half: _Half.end),
          ),
        ],
      ),
    };
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? c.primarySubtle : c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: DdRadius.borderLg,
          side: BorderSide(color: selected ? c.primary : c.borderDefault, width: selected ? 2 : 1),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: const RoundedRectangleBorder(borderRadius: DdRadius.borderLg),
          child: Padding(
            padding: const EdgeInsets.all(DdSpace.s12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: DdSpace.s64, child: preview),
                const SizedBox(height: DdSpace.s12),
                Row(
                  children: [
                    _RadioMark(selected: selected),
                    const SizedBox(width: DdSpace.s8),
                    Expanded(
                      child: Text(label, style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _Half { start, end }

/// Mini window in a theme's palette: canvas with a sidebar strip and a card.
class _Preview extends StatelessWidget {
  const _Preview({required this.palette, this.half});
  final DdColors palette;
  final _Half? half;

  @override
  Widget build(BuildContext context) {
    final radius = switch (half) {
      null => DdRadius.borderMd,
      _Half.start => const BorderRadius.horizontal(left: Radius.circular(DdRadius.md)),
      _Half.end => const BorderRadius.horizontal(right: Radius.circular(DdRadius.md)),
    };
    return Container(
      decoration: BoxDecoration(
        color: palette.canvas,
        borderRadius: radius,
        border: Border.all(color: palette.borderDefault),
      ),
      padding: const EdgeInsets.all(DdSpace.s6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (half != _Half.end) ...[
            Container(
              width: DdSpace.s16,
              decoration: BoxDecoration(color: palette.surface2, borderRadius: DdRadius.borderXs),
            ),
            const SizedBox(width: DdSpace.s6),
          ],
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: DdRadius.borderXs,
                border: Border.all(color: palette.borderSubtle),
              ),
              padding: const EdgeInsets.all(DdSpace.s6),
              alignment: AlignmentDirectional.topStart,
              child: FractionallySizedBox(
                widthFactor: 0.6,
                child: Container(
                  height: DdSpace.s6,
                  decoration: BoxDecoration(color: palette.primary, borderRadius: DdRadius.borderFull),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 16 px radio mark (`dd-radio`).
class _RadioMark extends StatelessWidget {
  const _RadioMark({required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Container(
      width: DdSpace.s16,
      height: DdSpace.s16,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: c.surface,
        border: Border.all(color: selected ? c.primary : c.borderStrong, width: selected ? 5 : 1.5),
      ),
    );
  }
}
