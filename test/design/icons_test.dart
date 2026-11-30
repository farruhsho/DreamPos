// DdIcons / DdIcon (UI §6): generated Lucide geometry from the canvas
// sprites (tool/gen_icons.py) and the stroke painter.
//   flutter test test/design/icons_test.dart
//   flutter test --tags golden [--update-goldens] test/design/icons_test.dart
import 'package:dreampos/core/design/icons/dd_icon.dart';
import 'package:dreampos/core/design/icons/dd_icons.g.dart';
import 'package:dreampos/core/design/theme/dd_density.dart';
import 'package:dreampos/core/design/theme/dd_theme.dart';
import 'package:dreampos/core/design/tokens/dd_tokens.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/dd_golden_frame.dart';
import 'support/load_dd_fonts.dart';

class _IconSheet extends StatelessWidget {
  const _IconSheet();

  @override
  Widget build(BuildContext context) {
    final colors = context.dd.colors;
    return SizedBox(
      width: 1200,
      child: Wrap(
        children: [
          for (final e in DdIcons.byName.entries)
            SizedBox(
              width: 120,
              height: 56,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  DdIcon(e.value, size: DdSizesTokens.iconMd, color: colors.textPrimary),
                  const SizedBox(height: DdSpace.s4),
                  Text(
                    e.key,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DdType.standard.caption.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

void main() {
  test('every icon parses into a non-empty path inside the 24 viewBox', () {
    expect(DdIcons.byName, hasLength(232));
    for (final MapEntry(key: name, value: icon) in DdIcons.byName.entries) {
      expect(icon.name, name);
      expect(icon.commands, isNotEmpty, reason: name);
      final b = icon.path.getBounds();
      expect(b.isEmpty && b.width == 0 && b.height == 0, isFalse, reason: '$name is empty');
      expect(b.left, greaterThanOrEqualTo(-0.001), reason: '$name $b');
      expect(b.top, greaterThanOrEqualTo(-0.001), reason: '$name $b');
      expect(b.right, lessThanOrEqualTo(24.001), reason: '$name $b');
      expect(b.bottom, lessThanOrEqualTo(24.001), reason: '$name $b');
    }
  });

  test('path is cached per icon', () {
    expect(identical(DdIcons.chevronRight.path, DdIcons.chevronRight.path), isTrue);
    expect(DdIcons.byName['chevron-right'], same(DdIcons.chevronRight));
  });

  for (final b in Brightness.values) {
    testWidgets('DdIcon takes size and colour from IconTheme (${b.name})', (tester) async {
      final theme = ddTheme(brightness: b, density: DdDensity.desktop);
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Column(
            children: [
              const DdIcon(DdIcons.search, key: ValueKey('plain')),
              IconButton(
                tooltip: 'Search',
                iconSize: 24,
                color: theme.extension<DdColors>()!.primaryText,
                onPressed: () {},
                icon: const DdIcon(DdIcons.search, key: ValueKey('in-button')),
              ),
              const ListTile(leading: DdIcon(DdIcons.user, key: ValueKey('in-tile')), title: Text('x')),
              const DdIcon(DdIcons.bell, size: 16, semanticLabel: 'Bell', key: ValueKey('sized')),
            ],
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byKey(const ValueKey('plain'))), const Size(20, 20));
      expect(tester.getSize(find.byKey(const ValueKey('in-button'))), const Size(24, 24));
      expect(tester.getSize(find.byKey(const ValueKey('sized'))), const Size(16, 16));
      expect(tester.getSize(find.byKey(const ValueKey('in-tile'))).width, greaterThan(0));
      expect(find.bySemanticsLabel('Bell'), findsOneWidget);
      final painter = tester
          .widget<CustomPaint>(find.descendant(
              of: find.byKey(const ValueKey('in-button')), matching: find.byType(CustomPaint)))
          .painter!;
      expect(painter.toString(), isNotEmpty);
    });
  }

  group('golden', () {
    setUpAll(loadDdFonts);
    for (final b in Brightness.values) {
      testWidgets('golden dd_icons_${b.name}', (tester) async {
        await pumpDdGolden(tester, DdGoldenFrame(brightness: b, child: const _IconSheet()));
        await expectLater(
          find.byKey(ddGoldenKey),
          matchesGoldenFile('golden/goldens/dd_icons_${b.name}_desktop.png'),
        );
      }, tags: 'golden');
    }
  });
}
