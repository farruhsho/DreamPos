// Frame for Dream UI goldens (UI §12.6, impl.md §5).
//
//   setUpAll(loadDdFonts);
//   await pumpDdGolden(tester, DdGoldenFrame(brightness: b, density: d, child: sheet));
//   await expectLater(find.byKey(ddGoldenKey), matchesGoldenFile('goldens/dd_x_light_desktop.png'));
//
// The frame installs `ddTheme(brightness, density)` on a MaterialApp, paints
// the `canvas` token behind the sheet and wraps the sheet in a
// RepaintBoundary keyed [ddGoldenKey], sized to its content, so the PNG
// contains only the sheet (plus [padding]).
import 'package:dreampos/core/design/theme/dd_density.dart';
import 'package:dreampos/core/design/theme/dd_theme.dart';
import 'package:dreampos/core/design/tokens/dd_tokens.g.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

/// Key of the RepaintBoundary the golden is taken from.
const ddGoldenKey = ValueKey('dd-golden');

/// Logical size of the test surface; sheets must fit inside it.
const ddGoldenSurface = Size(1280, 2000);

class DdGoldenFrame extends StatelessWidget {
  const DdGoldenFrame({
    super.key,
    required this.brightness,
    this.density = DdDensity.desktop,
    this.locale,
    this.padding = 16,
    this.width,
    required this.child,
  });

  final Brightness brightness;
  final DdDensity density;

  /// UI locale of the sheet (`uz` run for string length). Default ru.
  final Locale? locale;
  final double padding;

  /// Fixed sheet width; null sizes the sheet to its content.
  final double? width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = ddTheme(brightness: brightness, density: density);
    final loc = locale ?? const Locale('ru');
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      locale: loc,
      supportedLocales: [loc],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Builder(
        builder: (context) {
          final canvas = Theme.of(context).extension<DdColors>()?.canvas ??
              (brightness == Brightness.dark ? DdColors.dark : DdColors.light).canvas;
          return Material(
            type: MaterialType.transparency,
            child: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: ddGoldenKey,
                child: ColoredBox(
                  color: canvas,
                  child: Padding(
                    padding: EdgeInsets.all(padding),
                    child: width == null ? child : SizedBox(width: width, child: child),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Sets a 1x surface of [ddGoldenSurface], pumps [frame] and lets state
/// animations finish. Fixed-time pumps instead of pumpAndSettle: loading
/// spinners never settle, and fake time keeps their frame deterministic.
Future<void> pumpDdGolden(WidgetTester tester, Widget frame) async {
  tester.view.physicalSize = ddGoldenSurface;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(frame);
  await ddSettle(tester);
}

/// Pumps [ddSettleTime] in steps; longer than every DdMotion duration.
Future<void> ddSettle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(ddSettleTime ~/ 5);
  }
}

const ddSettleTime = Duration(milliseconds: 500);

/// File name per impl.md §5: `goldens/dd_<comp>_<brightness>_<density>.png`.
String ddGoldenFile(String comp, Brightness b, DdDensity d, {String? locale}) =>
    'goldens/dd_${comp}_${b.name}_${d.name}${locale == null ? '' : '_$locale'}.png';

/// One labelled row of a component sheet: a caption on the left and the
/// states in a Wrap on the right.
class DdSheetRow extends StatelessWidget {
  const DdSheetRow({super.key, required this.label, required this.children});

  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<DdColors>() ??
        (theme.brightness == Brightness.dark ? DdColors.dark : DdColors.light);
    return Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 140,
            child: Text(label,
                style: DdType.standard.caption.copyWith(color: colors.textSecondary)),
          ),
          Flexible(
            child: Wrap(
              spacing: DdSpace.s12,
              runSpacing: DdSpace.s12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: children,
            ),
          ),
        ],
      ),
    );
  }
}

/// A sheet: a fixed-width column of [DdSheetRow]s sized to its content.
class DdSheet extends StatelessWidget {
  const DdSheet({super.key, this.width = 960, required this.rows});

  final double width;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: rows,
        ),
      );
}

/// Registers one golden test per brightness x density:
/// `goldens/dd_<comp>_<brightness>_<density>[_<locale>].png`.
///
/// [interact] runs after the first pump (hover a button, move focus) and
/// before the comparison. [contrast] adds `textContrastGuideline`;
/// [tapTargets] adds `labeledTapTargetGuideline`, plus
/// `androidTapTargetGuideline` (48 px) for the pos density.
void ddGoldenMatrix(
  String comp, {
  required List<DdDensity> densities,
  required Widget Function(DdDensity density) sheet,
  List<Brightness> brightnesses = Brightness.values,
  Locale? locale,
  Future<void> Function(WidgetTester tester)? interact,
  bool contrast = true,
  bool tapTargets = false,
}) {
  for (final b in brightnesses) {
    for (final d in densities) {
      final file = ddGoldenFile(comp, b, d, locale: locale?.languageCode);
      testWidgets('golden $file', (tester) async {
        await pumpDdGolden(
          tester,
          DdGoldenFrame(brightness: b, density: d, locale: locale, child: sheet(d)),
        );
        if (interact != null) {
          await interact(tester);
          await ddSettle(tester);
        }
        await expectLater(find.byKey(ddGoldenKey), matchesGoldenFile(file));
        if (contrast) await expectLater(tester, meetsGuideline(textContrastGuideline));
        if (tapTargets) {
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          if (d == DdDensity.pos) {
            await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          }
        }
      });
    }
  }
}

/// Moves a mouse pointer over [finder] (hover state). The pointer is
/// removed when the test ends.
Future<void> ddHover(WidgetTester tester, Finder finder) async {
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: Offset.zero);
  addTearDown(gesture.removePointer);
  await gesture.moveTo(tester.getCenter(finder));
}
