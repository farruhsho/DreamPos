import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../core/providers.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../settings_logic.dart';
import '../settings_widgets.dart';

/// «Магазин»: store requisites printed on the receipt + receipt options
/// (SET-02 profile, SET-21 receipt and preview).
class StoreSection extends ConsumerStatefulWidget {
  const StoreSection({super.key});

  @override
  ConsumerState<StoreSection> createState() => _StoreSectionState();
}

class _StoreSectionState extends ConsumerState<StoreSection> with SettingsFormMixin {
  @override
  List<String> get formKeys => const [
    SettingKeys.storeName,
    SettingKeys.storeAddress,
    SettingKeys.storePhone,
    SettingKeys.storeTaxId,
    SettingKeys.receiptFooter,
  ];

  @override
  String toStored(String key, String display) =>
      key == SettingKeys.receiptFooter ? display.trimRight() : display.trim();

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider).value ?? const {};
    final width = settings[SettingKeys.receiptWidthMm] == '58' ? '58' : '80';
    final preview = {...settings, for (final k in formKeys) k: ctl(k).text};
    final l = context.l10n;

    final name = TextFormField(
      controller: ctl(SettingKeys.storeName),
      // Keyboard would pop up on phones/tablets on opening the section.
      autofocus: context.isWide,
      maxLength: 120,
      decoration: InputDecoration(
        labelText: l.settingsStoreName,
        helperMaxLines: 3,
        helperText: l.settingsStoreNameHelper,
      ),
      validator: validateStoreName,
      textInputAction: TextInputAction.next,
      onFieldSubmitted: (_) => save(),
    );
    final address = TextFormField(
      controller: ctl(SettingKeys.storeAddress),
      maxLength: 160,
      decoration: InputDecoration(labelText: l.commonAddress, hintText: l.settingsAddressHint),
      onFieldSubmitted: (_) => save(),
    );
    final phone = TextFormField(
      controller: ctl(SettingKeys.storePhone),
      keyboardType: TextInputType.phone,
      decoration: InputDecoration(labelText: l.commonPhone, hintText: '+998 90 123-45-67'),
      validator: validatePhone,
      onFieldSubmitted: (_) => save(),
    );
    final taxId = TextFormField(
      controller: ctl(SettingKeys.storeTaxId),
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: l.settingsTaxId, helperMaxLines: 3, helperText: l.settingsTaxIdHelper),
      validator: validateTaxId,
      onFieldSubmitted: (_) => save(),
    );
    final footer = TextFormField(
      controller: ctl(SettingKeys.receiptFooter),
      minLines: 2,
      maxLines: 6,
      maxLength: 300,
      keyboardType: TextInputType.multiline,
      decoration: InputDecoration(
        labelText: l.settingsFooter,
        hintText: l.settingsFooterHint,
        alignLabelWithHint: true,
      ),
      validator: validateReceiptFooter,
    );

    // `dd-form-row`: two columns when there is room, one on phones. The store
    // name stays the first field.
    final fields = SettingsCard(
      padding: const EdgeInsets.all(DdSpace.s20),
      child: LayoutBuilder(
        builder: (context, c) {
          final two = c.maxWidth >= 520;
          Widget pair(Widget a, Widget b) => two
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: a),
                    const SizedBox(width: DdSpace.s16),
                    Expanded(child: b),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    a,
                    const SizedBox(height: DdSpace.s16),
                    b,
                  ],
                );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              pair(name, phone),
              const SizedBox(height: DdSpace.s16),
              pair(address, taxId),
              const SizedBox(height: DdSpace.s16),
              footer,
            ],
          );
        },
      ),
    );

    final receiptOptions = TileCard(
      children: [
        SettingRow(
          title: l.settingsPaperWidth,
          help: l.settingsPaperWidthHint,
          control: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: '58', label: Text(l.settingsMm('58'))),
              ButtonSegment(value: '80', label: Text(l.settingsMm('80'))),
            ],
            selected: {width},
            onSelectionChanged: (v) =>
                runGuarded(context, () => applySettings(ref, {SettingKeys.receiptWidthMm: v.first})),
          ),
        ),
        SettingSwitch(
          settingKey: SettingKeys.autoPrintReceipt,
          title: l.settingsAutoPrint,
          subtitle: l.settingsAutoPrintHint,
        ),
        // l10n foundation: receipt language picker (store setting receipt_locale)
        const ReceiptLanguageTile(),
      ],
    );

    final previewCard = _ReceiptPreview(
      text: sampleReceiptText(preview, width: receiptCharsForWidth(width)),
      widthMm: width,
    );

    final profile = SettingsGroup(title: l.settingsGroupProfile, stacked: true, child: fields);
    final receipt = SettingsGroup(title: l.commonReceipt, stacked: true, child: receiptOptions);

    return buildForm(
      title: l.settingsSecStore,
      description: l.settingsStoreDesc,
      children: [
        LayoutBuilder(
          builder: (context, c) {
            // SET-21: form | preview side by side when there is room.
            if (c.maxWidth >= 760) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        profile,
                        const SizedBox(height: DdSpace.s24),
                        receipt,
                      ],
                    ),
                  ),
                  const SizedBox(width: DdSpace.s24),
                  SizedBox(width: 380, child: previewCard),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                profile,
                const SizedBox(height: DdSpace.s16),
                receipt,
                const SizedBox(height: DdSpace.s16),
                previewCard,
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Receipt sample on a `set-stage`: surface-2 stage, paper on surface.
class _ReceiptPreview extends StatelessWidget {
  const _ReceiptPreview({required this.text, required this.widthMm});
  final String text;
  final String widthMm;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(context.l10n.settingsReceiptSample, style: dd.type.heading3.copyWith(color: c.textPrimary)),
            ),
            DdBadge(label: context.l10n.settingsMm(widthMm)),
          ],
        ),
        const SizedBox(height: DdSpace.s8),
        Container(
          padding: const EdgeInsets.all(DdSpace.s24),
          decoration: BoxDecoration(
            color: c.surface2,
            borderRadius: DdRadius.borderLg,
            border: Border.all(color: c.borderDefault),
          ),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s16),
              decoration: BoxDecoration(color: c.surface, borderRadius: DdRadius.borderXs, boxShadow: dd.shadows.sm),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(text.trimRight(), style: dd.type.receipt.copyWith(color: c.textPrimary)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
