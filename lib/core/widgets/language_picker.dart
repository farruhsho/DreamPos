// Language pickers: UI language (device preference `ui_locale`) and receipt
// language (store setting `receipt_locale`). See docs/L10N.md.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../providers.dart';
import '../design/design.dart';
import '../registries/audit_codes.g.dart';

/// Choice chips with the native language names; switches the UI at once.
class UiLanguagePicker extends ConsumerWidget {
  const UiLanguagePicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(uiLocaleProvider);
    return Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: [
      for (final code in supportedLanguageCodes)
        ChoiceChip(
          key: ValueKey('ui-lang-$code'),
          label: Text(languageNativeNames[code]!),
          selected: current == code,
          onSelected: (_) => ref.read(uiLocaleProvider.notifier).set(code),
        ),
    ]);
  }
}

/// Compact chip («RU ▾») for the login screen.
class UiLanguageChip extends ConsumerWidget {
  const UiLanguageChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(uiLocaleProvider);
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    return PopupMenuButton<String>(
      key: const ValueKey('ui-lang-chip'),
      tooltip: context.l10n.coreUiLanguage,
      initialValue: current,
      onSelected: (code) => ref.read(uiLocaleProvider.notifier).set(code),
      itemBuilder: (_) => [
        for (final code in supportedLanguageCodes)
          PopupMenuItem(value: code, child: Text(languageNativeNames[code]!)),
      ],
      // `.dd-chip`-like control: surface, border-default, full radius.
      child: Container(
        constraints: const BoxConstraints(minHeight: DdSizesTokens.controlSm),
        padding: const EdgeInsetsDirectional.fromSTEB(
            DdSpace.s12, DdSpace.s4, DdSpace.s8, DdSpace.s4),
        decoration: BoxDecoration(
          color: c.surface,
          border: Border.all(color: c.borderDefault),
          borderRadius: DdRadius.borderFull,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          DdIcon(DdIcons.globe, size: DdSizesTokens.iconSm, color: c.textSecondary),
          const SizedBox(width: DdSpace.s6),
          Text(languageShortNames[current]!,
              style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
          const SizedBox(width: DdSpace.s4),
          DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconSm, color: c.textTertiary),
        ]),
      ),
    );
  }
}

/// Settings tile «Язык чека»: store setting `receipt_locale` (default ru).
class ReceiptLanguageTile extends ConsumerWidget {
  const ReceiptLanguageTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(receiptLocaleProvider);
    return ListTile(
      leading: const DdIcon(DdIcons.languages),
      title: Text(context.l10n.coreReceiptLanguage),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: DdSpace.s8),
        child: Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: [
          for (final code in supportedLanguageCodes)
            ChoiceChip(
              key: ValueKey('receipt-lang-$code'),
              label: Text(languageNativeNames[code]!),
              selected: current == code,
              onSelected: (_) async {
                if (code == current) return;
                // same audit/sync trail as the settings module's saveSettings()
                final db = ref.read(databaseProvider);
                final old = await db.getSetting('receipt_locale');
                await db.transaction(() async {
                  await db.setSetting('receipt_locale', code);
                  await db.audit(AuditCodes.settingsChange,
                      userId: ref.read(sessionProvider)?.user.id,
                      entity: 'settings',
                      entityId: 'receipt_locale',
                      details: 'receipt_locale: ${old ?? '—'} → $code');
                  await db.markDirty('settings', 'receipt_locale');
                });
              },
            ),
        ]),
      ),
    );
  }
}
