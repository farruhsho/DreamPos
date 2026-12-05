// Phone characteristics in the product editor: memory, RAM and colour from
// ready lists (lib/modules/m04_catalog/domain/phone_specs.dart).
import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/domain/phone_specs.dart';
import 'product_ui.dart';

/// The name parts in every UI language, [current] first ([readPhoneName]:
/// a phone named on a ru till opens with its chips on a uz one).
List<PhoneSpecLabels> phoneSpecLabelSets(AppLocalizations current) => [
      phoneSpecLabels(current),
      for (final code in supportedLanguageCodes)
        if (code != current.localeName) phoneSpecLabels(L.of(code)),
    ];

/// The phone parts of [name] for printing: the model and (heading, value)
/// pairs for memory, RAM and colour, headings in [pl]; null when the name
/// was not written by the chips ([readPhoneName] in any language of
/// [sets]). Values as written in the name, or in [values] when given (the
/// spec card prints them in its own language; a colour typed by hand stays
/// as typed). One reader for both prints: the price tag ([labelPhoneSpecs]
/// in price_labels.dart) and the spec card.
({String model, List<(String, String)> parts})? phoneSpecParts(
    String name, List<PhoneSpecLabels> sets, AppLocalizations pl,
    {PhoneSpecLabels? values}) {
  final r = readPhoneName(name, sets);
  if (r == null) return null;
  final s = r.specs;
  final v = values ?? r.labels;
  final color = s.color != null ? v.color(s.color!) : s.otherColor?.trim();
  return (
    model: r.model,
    parts: [
      if (s.storageGb != null) (pl.prodPhoneStorage, v.size(s.storageGb!)),
      if (s.ramGb != null) (pl.prodPhoneRam, v.size(s.ramGb!)),
      if (color != null && color.isNotEmpty) (pl.prodPhoneColor, color),
    ],
  );
}

/// The name parts in the UI language.
PhoneSpecLabels phoneSpecLabels(AppLocalizations l) => PhoneSpecLabels(
      gb: l.prodPhoneGb,
      tb: l.prodPhoneTb,
      ram: l.prodPhoneRamPart,
      color: (c) => switch (c) {
        PhoneColor.black => l.prodColorBlack,
        PhoneColor.white => l.prodColorWhite,
        PhoneColor.gray => l.prodColorGray,
        PhoneColor.silver => l.prodColorSilver,
        PhoneColor.gold => l.prodColorGold,
        PhoneColor.blue => l.prodColorBlue,
        PhoneColor.lightBlue => l.prodColorLightBlue,
        PhoneColor.green => l.prodColorGreen,
        PhoneColor.red => l.prodColorRed,
        PhoneColor.pink => l.prodColorPink,
        PhoneColor.purple => l.prodColorPurple,
        PhoneColor.yellow => l.prodColorYellow,
        PhoneColor.orange => l.prodColorOrange,
        PhoneColor.titanium => l.prodColorTitanium,
      },
    );

/// Memory, RAM and colour chips, the «другой цвет» field and the resulting
/// name. A tap on the selected chip clears it.
class PhoneSpecsFields extends StatelessWidget {
  const PhoneSpecsFields({
    super.key,
    required this.specs,
    required this.labels,
    required this.otherColor,
    required this.preview,
    required this.onChanged,
    this.storageFocus,
  });
  final PhoneSpecs specs;

  /// «Добавить вариант»: the memory chip that takes the focus (its node and
  /// size; the editor focuses it and scrolls to it).
  final ({FocusNode node, int gb})? storageFocus;

  /// How the chips are spelled: the language the name is written in.
  final PhoneSpecLabels labels;
  final TextEditingController otherColor;

  /// The name as it will be saved.
  final String preview;

  /// [specs] was changed (in place).
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    Widget group(String title, List<Widget> chips) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: dd.type.label.copyWith(color: c.textSecondary)),
          const SizedBox(height: DdSpace.s6),
          Wrap(spacing: DdSpace.s6, runSpacing: DdSpace.s6, crossAxisAlignment: WrapCrossAlignment.center, children: chips),
        ]);
    return Column(
      key: const ValueKey('phone-specs'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        group(l.prodPhoneStorage, [
          for (final g in phoneStorageGb)
            pChoiceChip(context, key: ValueKey('phone-storage-$g'), label: labels.size(g), selected: specs.storageGb == g,
                focusNode: storageFocus?.gb == g ? storageFocus!.node : null, onSelected: (_) {
              specs.storageGb = specs.storageGb == g ? null : g;
              onChanged();
            }),
        ]),
        const SizedBox(height: DdSpace.s12),
        group(l.prodPhoneRam, [
          for (final g in phoneRamGb)
            pChoiceChip(context, key: ValueKey('phone-ram-$g'), label: labels.size(g), selected: specs.ramGb == g,
                onSelected: (_) {
              specs.ramGb = specs.ramGb == g ? null : g;
              onChanged();
            }),
        ]),
        const SizedBox(height: DdSpace.s12),
        group(l.prodPhoneColor, [
          for (final col in PhoneColor.values)
            pChoiceChip(context,
                key: ValueKey('phone-color-${col.name}'), label: labels.color(col), selected: specs.color == col,
                onSelected: (_) {
              specs.color = specs.color == col ? null : col;
              if (specs.color != null) otherColor.clear();
              specs.otherColor = null;
              onChanged();
            }),
          SizedBox(
            width: 160,
            child: TextField(
              key: const ValueKey('phone-color-other'),
              controller: otherColor,
              maxLength: 40,
              decoration: InputDecoration(
                hintText: l.prodPhoneColorOther,
                counterText: '',
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s8),
              ),
              onChanged: (v) {
                specs.otherColor = v;
                if (v.trim().isNotEmpty) specs.color = null;
                onChanged();
              },
            ),
          ),
        ]),
        const SizedBox(height: DdSpace.s12),
        Text(l.prodPhoneNamePreview(preview),
            key: const ValueKey('phone-name-preview'), style: dd.type.bodySm.copyWith(color: c.textSecondary)),
      ],
    );
  }
}
