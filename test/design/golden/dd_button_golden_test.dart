// Golden of DdButton (UI §7.2): variants x states, light/dark x
// desktop/touch/pos, plus one uz run for label length.
//   flutter test --tags golden [--update-goldens] test/design/golden
@Tags(['golden'])
library;

import 'package:dreampos/core/design/components/dd_button.dart';
import 'package:dreampos/core/design/theme/dd_density.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/dd_golden_frame.dart';
import '../support/load_dd_fonts.dart';

const _hoverKey = ValueKey('hover');

typedef ButtonLabels = ({String save, String cancel, String delete, String voidSale});

const ru = (save: 'Сохранить', cancel: 'Отмена', delete: 'Удалить', voidSale: 'Аннулировать');
const uz = (save: 'Saqlash', cancel: 'Bekor qilish', delete: 'O‘chirish', voidSale: 'Bekor qilish (storno)');

class DdButtonSheet extends StatelessWidget {
  const DdButtonSheet({super.key, this.labels = ru, this.density = DdDensity.desktop});
  final ButtonLabels labels;

  /// The till shows no button below 56 (pos), so pos skips sm/md/lg.
  final DdDensity density;

  @override
  Widget build(BuildContext context) {
    void tap() {}
    String label(DdButtonVariant v) => switch (v) {
          DdButtonVariant.primary => labels.save,
          DdButtonVariant.secondary ||
          DdButtonVariant.ghost ||
          DdButtonVariant.link => labels.cancel,
          DdButtonVariant.danger => labels.delete,
          DdButtonVariant.dangerSecondary => labels.voidSale,
        };
    return DdSheet(
      rows: [
        for (final v in DdButtonVariant.values)
          // Inline links have no box: not a till control (targets >= 56).
          if (density != DdDensity.pos || v != DdButtonVariant.link)
          DdSheetRow(label: v.name, children: [
            DdButton(label: label(v), onPressed: tap, variant: v),
            DdButton(label: label(v), onPressed: tap, variant: v, icon: Icons.add),
            DdButton(label: label(v), onPressed: null, variant: v),
            DdButton(label: label(v), onPressed: tap, variant: v, loading: true),
          ]),
        DdSheetRow(label: 'hover / focus', children: [
          DdButton(key: _hoverKey, label: labels.save, onPressed: tap),
          DdButton(label: labels.cancel, onPressed: tap,
              variant: DdButtonVariant.secondary, autofocus: true),
        ]),
        DdSheetRow(label: 'sizes', children: [
          for (final s in DdButtonSize.values)
            if (density != DdDensity.pos || s.height >= DdButtonSize.pos.height)
            DdButton(label: labels.save, onPressed: tap, size: s),
        ]),
        DdSheetRow(label: 'hotkey', children: [
          DdButton(label: labels.save, onPressed: tap, hotkey: 'F9'),
        ]),
        DdSheetRow(label: 'block', children: [
          SizedBox(width: 320, child: DdButton(label: labels.save, onPressed: tap, block: true)),
        ]),
      ],
    );
  }
}

Future<void> _hoverAndFocus(WidgetTester tester) async {
  await ddHover(tester, find.byKey(_hoverKey));
}

void main() {
  setUpAll(loadDdFonts);
  setUp(() => FocusManager.instance.highlightStrategy =
      FocusHighlightStrategy.alwaysTraditional);
  tearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);

  // Contrast is not run here: the disabled row is deliberately low-contrast
  // (WCAG exempts inactive controls) and the guideline cannot tell.
  ddGoldenMatrix(
    'button',
    densities: DdDensity.values,
    sheet: (d) => DdButtonSheet(density: d),
    interact: _hoverAndFocus,
    contrast: false,
    tapTargets: true,
  );
  ddGoldenMatrix(
    'button',
    densities: const [DdDensity.desktop],
    brightnesses: const [Brightness.light],
    locale: const Locale('uz'),
    sheet: (_) => const DdButtonSheet(labels: uz),
    interact: _hoverAndFocus,
    contrast: false,
  );

  testWidgets('DdButton semantics: button role, label, enabled state', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpDdGolden(
      tester,
      DdGoldenFrame(
        brightness: Brightness.light,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          DdButton(label: ru.save, onPressed: () {}),
          DdButton(label: ru.cancel, onPressed: null),
        ]),
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel(ru.save)),
      containsSemantics(label: ru.save, isButton: true, isEnabled: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel(ru.cancel)),
      containsSemantics(label: ru.cancel, isButton: true, isEnabled: false),
    );
    handle.dispose();
  });
}
