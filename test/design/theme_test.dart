import 'dart:io';

import 'package:dreampos/core/design/components/dd_focus_ring.dart';
import 'package:dreampos/core/design/theme/dd_density.dart';
import 'package:dreampos/core/design/theme/dd_layout.dart';
import 'package:dreampos/core/design/theme/dd_theme.dart';
import 'package:dreampos/core/design/tokens/dd_motion.dart';
import 'package:dreampos/core/design/tokens/dd_tokens.g.dart';
import 'package:dreampos/core/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ddTheme', () {
    for (final b in Brightness.values) {
      for (final d in DdDensity.values) {
        test('builds for ${b.name} × ${d.name}', () {
          final t = ddTheme(brightness: b, density: d);
          final c = b == Brightness.light ? DdColors.light : DdColors.dark;
          expect(t.useMaterial3, isTrue);
          expect(t.brightness, b);
          expect(t.visualDensity, VisualDensity.standard);
          expect(
            t.materialTapTargetSize,
            d == DdDensity.desktop
                ? MaterialTapTargetSize.shrinkWrap
                : MaterialTapTargetSize.padded,
          );
          // Extensions.
          expect(t.extension<DdColors>(), same(c));
          expect(t.extension<DdType>(), same(DdType.standard));
          expect(t.extension<DdSpace>(), isNotNull);
          expect(t.extension<DdRadius>(), isNotNull);
          expect(
            t.extension<DdShadows>(),
            same(b == Brightness.light ? DdShadows.light : DdShadows.dark),
          );
          expect(t.extension<DdMotion>(), same(DdMotion.standard));
          expect(t.extension<DdSizes>(), same(DdSizes.of(d)));
          // Explicit colour scheme (no fromSeed).
          expect(t.colorScheme.primary, c.primary);
          expect(t.colorScheme.onPrimary, c.onPrimary);
          expect(t.colorScheme.surface, c.surface);
          expect(t.colorScheme.onSurface, c.textPrimary);
          expect(t.colorScheme.error, c.danger);
          expect(t.colorScheme.outline, c.borderStrong);
          expect(t.colorScheme.outlineVariant, c.borderDefault);
          expect(t.colorScheme.surfaceTint, const Color(0x00000000));
          expect(t.scaffoldBackgroundColor, c.canvas);
          // Fonts.
          expect(t.textTheme.bodyMedium!.fontFamily, DdTokens.fontSans);
          expect(t.textTheme.bodyMedium!.fontFamilyFallback,
              DdTokens.fontSansFallback);
          expect(t.textTheme.bodyMedium!.color, c.textPrimary);
          // Cached per (brightness, density).
          expect(ddTheme(brightness: b, density: d), same(t));
        });
      }
    }

    test('text theme follows density', () {
      final desk = ddTheme(brightness: Brightness.light).textTheme;
      expect(desk.bodyMedium!.fontSize, 14);
      expect(desk.bodyLarge!.fontSize, 14);
      expect(desk.titleLarge!.fontSize, 18);
      expect(desk.labelSmall!.fontSize, 12);
      final touch = ddTheme(
              brightness: Brightness.light, density: DdDensity.touch)
          .textTheme;
      expect(touch.bodyLarge!.fontSize, 16);
      expect(touch.bodyMedium!.fontSize, 14);
      final pos =
          ddTheme(brightness: Brightness.light, density: DdDensity.pos)
              .textTheme;
      expect(pos.displaySmall!.fontSize, 40);
      expect(pos.bodyMedium!.fontSize, 16);
      expect(pos.labelLarge!.fontWeight, FontWeight.w600);
    });

    test('button heights and radii follow density', () {
      for (final (d, h, r) in [
        (DdDensity.desktop, 36.0, 8.0),
        (DdDensity.touch, 44.0, 8.0),
        (DdDensity.pos, 56.0, 12.0),
      ]) {
        final t = ddTheme(brightness: Brightness.light, density: d);
        final style = t.filledButtonTheme.style!;
        expect(style.minimumSize!.resolve({})!.height, h, reason: d.name);
        final shape = style.shape!.resolve({}) as RoundedRectangleBorder;
        expect(shape.borderRadius, BorderRadius.circular(r), reason: d.name);
        expect(t.outlinedButtonTheme.style!.minimumSize!.resolve({})!.height, h);
        expect(t.textButtonTheme.style!.minimumSize!.resolve({})!.height, h);
        // Focus fill is off: DdFocusRing draws focus.
        expect(style.overlayColor!.resolve({WidgetState.focused}),
            const Color(0x00000000));
        expect(t.listTileTheme.minTileHeight, DdSizes.of(d).row);
      }
    });
  });

  test('DdSizes per density', () {
    expect(DdSizes.of(DdDensity.desktop).controlDefault, 36);
    expect(DdSizes.of(DdDensity.touch).controlDefault, 44);
    const pos = DdSizes.pos;
    expect(DdSizes.of(DdDensity.pos), same(pos));
    expect(pos.controlDefault, 56);
    expect(pos.row, 56);
    expect(pos.touchTarget, 56);
    expect(pos.icon, 24);
    expect(pos.targetGap, 8);
    expect(DdSizes.desktop.row, 44);
    expect(DdSizes.desktop.touchTarget, 24);
    expect(DdSizes.touch.touchTarget, 44);
    expect(DdSizes.desktop.icon, 20);
    expect(DdSizes.buttonPosXl, 72);
    final mid = DdSizes.desktop.lerp(DdSizes.pos, 0.5);
    expect(mid.controlDefault, 46);
    expect(mid.density, DdDensity.pos);
  });

  test('DdLayout breakpoints 600 / 1024 / 1440', () {
    expect(DdLayout.forWidth(390), DdLayout.phone);
    expect(DdLayout.forWidth(599.9), DdLayout.phone);
    expect(DdLayout.forWidth(600), DdLayout.tablet);
    expect(DdLayout.forWidth(1023), DdLayout.tablet);
    expect(DdLayout.forWidth(1024), DdLayout.desktop);
    expect(DdLayout.forWidth(1439), DdLayout.desktop);
    expect(DdLayout.forWidth(1440), DdLayout.wide);
    expect(DdLayout.desktop.atLeast(DdLayout.tablet), isTrue);
    expect(DdLayout.phone.below(DdLayout.tablet), isTrue);
  });

  testWidgets('DdTheme.of gives zero durations under disableAnimations',
      (tester) async {
    late DdTheme normal;
    late DdTheme reduced;
    await tester.pumpWidget(MaterialApp(
      theme: ddTheme(brightness: Brightness.dark, density: DdDensity.pos),
      home: Column(children: [
        Builder(builder: (context) {
          normal = context.dd;
          return const SizedBox();
        }),
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(builder: (context) {
            reduced = DdTheme.of(context);
            return const SizedBox();
          }),
        ),
      ]),
    ));
    expect(normal.motion, same(DdMotion.standard));
    expect(normal.colors, same(DdColors.dark));
    expect(normal.density, DdDensity.pos);
    expect(reduced.motion.isReduced, isTrue);
    expect(reduced.motion.fast, Duration.zero);
    expect(reduced.motion.base, Duration.zero);
    expect(reduced.motion.slow, Duration.zero);
    expect(reduced.motion.shimmer, Duration.zero);
  });

  testWidgets('DdTheme.of falls back without the Dream UI extensions',
      (tester) async {
    late DdTheme dd;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      home: Builder(builder: (context) {
        dd = context.dd;
        return const SizedBox();
      }),
    ));
    expect(dd.colors, same(DdColors.dark));
    expect(dd.sizes, same(DdSizes.desktop));
  });

  test('instance token access: dd.space.s16, dd.radius.lg', () {
    expect(DdSpace.standard.s16, 16);
    expect(DdSpace.standard.s40, DdSpace.s40);
    expect(DdRadius.standard.lg, DdRadius.borderLg);
    expect(DdRadius.standard.full, DdRadius.borderFull);
  });

  test('buildTheme delegates to ddTheme', () {
    final DdDensity d = ddPlatformDensity();
    expect(buildTheme(Brightness.light), same(ddTheme(brightness: Brightness.light, density: d)));
    expect(buildTheme(Brightness.dark), same(ddTheme(brightness: Brightness.dark, density: d)));
    expect(ddPlatformDensity(TargetPlatform.android), DdDensity.touch);
    expect(ddPlatformDensity(TargetPlatform.windows), DdDensity.desktop);
    expect(
      buildTheme(Brightness.light, density: DdDensity.desktop).materialTapTargetSize,
      MaterialTapTargetSize.shrinkWrap,
    );
    expect(buildTheme(Brightness.light).colorScheme.primary, DdColors.light.primary);
  });

  testWidgets('DdFocusRing shows only on keyboard focus', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: ddTheme(brightness: Brightness.light),
      home: Center(
        child: DdFocusRing(
          radius: DdRadius.borderMd,
          child: Focus(
            focusNode: node,
            child: const SizedBox(width: 80, height: 36),
          ),
        ),
      ),
    ));
    Finder ring() => find.descendant(
          of: find.byType(DdFocusRing),
          matching: find.byType(DecoratedBox),
        );
    expect(ring(), findsNothing);

    // Keyboard mode + focus: ring drawn 4 px outside with the focus colour.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    node.requestFocus();
    await tester.pump();
    expect(FocusManager.instance.highlightMode, FocusHighlightMode.traditional);
    expect(ring(), findsOneWidget);
    final box = tester.widget<DecoratedBox>(ring());
    final deco = box.decoration as BoxDecoration;
    expect((deco.border! as Border).top.color, DdColors.light.focusRing);
    expect((deco.border! as Border).top.width, 2);
    expect(deco.borderRadius, BorderRadius.circular(12));
    expect(tester.getSize(ring()), const Size(88, 44));

    // Touch/pointer mode hides it.
    await tester.tapAt(const Offset(1, 1));
    await tester.pump();
    expect(ring(), findsNothing);

    // Back to the keyboard: shown again; losing focus hides it.
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.automatic);
    await tester.pump();
    expect(ring(), findsOneWidget);
    node.unfocus();
    await tester.pump(); // focus change is applied in a microtask
    await tester.pump(); // ... and redrawn on the next frame
    expect(node.hasFocus, isFalse);
    expect(ring(), findsNothing);
  });

  testWidgets('DdFocusRing honours focused override', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ddTheme(brightness: Brightness.dark),
      home: const Center(
        child: DdFocusRing(
          focused: true,
          onInverse: true,
          child: SizedBox(width: 10, height: 10),
        ),
      ),
    ));
    final deco = tester
        .widget<DecoratedBox>(find.descendant(
            of: find.byType(DdFocusRing), matching: find.byType(DecoratedBox)))
        .decoration as BoxDecoration;
    expect((deco.border! as Border).top.color, DdColors.dark.textOnInverse);
  });

  test('design.dart exports every library under lib/core/design', () {
    final root = Directory('lib/core/design');
    final barrel = File('lib/core/design/design.dart').readAsStringSync();
    final exported = RegExp(r"^export '([^']+)';", multiLine: true)
        .allMatches(barrel)
        .map((m) => m.group(1)!)
        .toSet();
    final libs = root
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => !f.readAsStringSync().contains(RegExp(r'^part of', multiLine: true)))
        .map((f) => f.path
            .replaceAll(r'\', '/')
            .substring(root.path.length + 1))
        .where((p) => p != 'design.dart')
        .toSet();
    expect(libs.difference(exported), isEmpty,
        reason: 'add these to lib/core/design/design.dart');
    expect(exported.difference(libs), isEmpty,
        reason: 'design.dart exports files that do not exist');
  });
}
