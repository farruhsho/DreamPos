// Price tags with a phone's specs (the owner, 2026-12-05): a phone named by
// the chips of 1.1.6 («iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный») prints its
// model and, under it, memory, RAM and colour — read from the name in any UI
// language, headed in the receipt language; a hand-typed name prints as
// before. The PDF builds with and without the specs.
import 'package:dreampos/features/catalog/phone_specs_ui.dart';
import 'package:dreampos/features/catalog/price_labels.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m04_catalog/domain/phone_specs.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

void main() {
  final ru = L.of('ru');
  final uz = L.of('uz');
  final sets = phoneSpecLabelSets(ru);

  test('a phone named by the chips prints its model and the specs, one per line', () {
    final name = composePhoneName(
        'iPhone 15', PhoneSpecs(storageGb: 128, ramGb: 6, color: PhoneColor.black), phoneSpecLabels(ru));
    final r = labelPhoneSpecs(name, sets, ru)!;
    expect(r.model, 'iPhone 15');
    expect(r.lines, ['Память: 128 ГБ', 'ОЗУ: 6 ГБ', 'Цвет: Чёрный']);
  });

  test('a name written on a uz till: values as written, headings in the receipt language', () {
    final name = composePhoneName('Redmi Note 13', PhoneSpecs(storageGb: 1024, color: PhoneColor.blue), phoneSpecLabels(uz));
    final r = labelPhoneSpecs(name, sets, ru)!;
    expect(r.model, 'Redmi Note 13');
    expect(r.lines.first, startsWith('Память: 1 '));
    expect(r.lines.last, startsWith('Цвет: '));
    expect(r.lines, hasLength(2), reason: 'no RAM chosen');
  });

  test('a hand-typed name is not a phone: printed as it is', () {
    expect(labelPhoneSpecs('Футболка, белый', sets, ru), isNull);
    expect(labelPhoneSpecs('iPhone 13, 128 Гб', sets, ru), isNull);
    expect(labelPhoneSpecs('Молоко 1л', sets, ru), isNull);
  });

  testWidgets('the label PDF builds with the specs and without them, in every size', (tester) async {
    final f = await Fixture.create();
    addTearDown(f.db.close);
    final phone = await f.product(
        composePhoneName('Galaxy A55', PhoneSpecs(storageGb: 256, ramGb: 8, color: PhoneColor.gray), phoneSpecLabels(ru)),
        price: 4500000);
    final milk = await f.product('Молоко', price: 12000);
    for (final layout in LabelLayout.values) {
      for (final specs in [true, false]) {
        final bytes = await tester.runAsync(() => buildPriceLabelsPdf([phone, milk],
            layout: layout, showSpecs: specs, specLabels: sets, storeName: 'Магазин'));
        expect(String.fromCharCodes(bytes!.take(5)), '%PDF-', reason: '$layout specs=$specs');
      }
    }
  });
}
