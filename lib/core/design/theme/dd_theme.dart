// Theme factory and token access of the Dream UI (UI §12.3-12.5, §12.8).
import 'package:flutter/material.dart';

import '../tokens/dd_motion.dart';
import '../tokens/dd_tokens.g.dart';
import 'dd_component_themes.dart';
import 'dd_density.dart';

final Map<(Brightness, DdDensity), ThemeData> _cache = {};

/// The Dream UI [ThemeData] for [brightness] and [density].
///
/// Builds an explicit [ColorScheme] from tokens (no `fromSeed`), the Onest
/// text theme, all Dream UI extensions and the Material component themes.
/// Results are cached per (brightness, density) (§12.8), so calling this in
/// `build` is cheap.
///
/// The till wraps its route root in
/// `Theme(data: ddTheme(brightness: b, density: DdDensity.pos), child: ...)`.
ThemeData ddTheme({
  required Brightness brightness,
  DdDensity density = DdDensity.desktop,
}) =>
    _cache.putIfAbsent((brightness, density), () => _build(brightness, density));

ThemeData _build(Brightness brightness, DdDensity density) {
  final light = brightness == Brightness.light;
  final c = light ? DdColors.light : DdColors.dark;
  final shadows = light ? DdShadows.light : DdShadows.dark;
  const type = DdType.standard;
  final sizes = DdSizes.of(density);
  final scheme = ddColorScheme(brightness);
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: DdTokens.fontSans,
    fontFamilyFallback: DdTokens.fontSansFallback,
    // Heights come from DdDensity. Without this line Material uses `compact`
    // on Windows/macOS/Linux and silently shrinks controls by 8 px.
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: density == DdDensity.desktop
        ? MaterialTapTargetSize.shrinkWrap // mouse: targets >= 24
        : MaterialTapTargetSize.padded, // touch, pos: >= 48 hit area
    scaffoldBackgroundColor: c.canvas,
    canvasColor: c.surface,
    dividerColor: c.borderSubtle,
    hintColor: c.textTertiary,
    disabledColor: c.textDisabled,
    textTheme: type.toTextTheme(density).apply(
          bodyColor: c.textPrimary,
          displayColor: c.textPrimary,
        ),
    iconTheme: IconThemeData(size: sizes.icon),
    extensions: <ThemeExtension<dynamic>>[
      c,
      type,
      DdSpace.standard,
      DdRadius.standard,
      shadows,
      DdMotion.standard,
      sizes,
    ],
  );
  return ddApplyComponentThemes(
    base,
    colors: c,
    type: type,
    sizes: sizes,
    shadows: shadows,
  );
}

/// The explicit Material [ColorScheme] mapping of the Dream UI tokens
/// (UI §12.4).
ColorScheme ddColorScheme(Brightness brightness) {
  final c = brightness == Brightness.light ? DdColors.light : DdColors.dark;
  return ColorScheme(
    brightness: brightness,
    primary: c.primary,
    onPrimary: c.onPrimary,
    primaryContainer: c.primarySubtle,
    onPrimaryContainer: c.primaryText,
    secondary: c.textSecondary,
    onSecondary: c.surface,
    secondaryContainer: c.primarySubtle,
    onSecondaryContainer: c.primaryText,
    tertiary: c.info,
    onTertiary: c.onInfo,
    error: c.danger,
    onError: c.onDanger,
    errorContainer: c.dangerSubtle,
    onErrorContainer: c.dangerText,
    surface: c.surface,
    onSurface: c.textPrimary,
    onSurfaceVariant: c.textSecondary,
    surfaceContainerLowest: c.surface,
    surfaceContainerLow: c.canvas,
    surfaceContainer: c.surface2,
    surfaceContainerHigh: c.surface3,
    surfaceContainerHighest: c.surface3,
    outline: c.borderStrong,
    outlineVariant: c.borderDefault,
    inverseSurface: c.surfaceInverse,
    onInverseSurface: c.textOnInverse,
    inversePrimary: c.primaryBorder,
    shadow: const Color(0xFF000000),
    scrim: c.scrim,
    surfaceTint: const Color(0x00000000),
  );
}

/// Maps the Dream UI type scale onto Material 3 [TextTheme] slots for the
/// Material widgets that read slots themselves (UI §12.4 table).
extension DdTypeTextTheme on DdType {
  TextTheme toTextTheme(DdDensity density) {
    if (density == DdDensity.pos) {
      return TextTheme(
        displayLarge: posTotal,
        displayMedium: posTotal,
        displaySmall: posTotal,
        headlineLarge: posHeading,
        headlineMedium: posHeading,
        headlineSmall: posHeading,
        titleLarge: posHeading,
        titleMedium: posBodyStrong,
        titleSmall: posLabel,
        bodyLarge: posBody,
        bodyMedium: posBody,
        bodySmall: posLabel,
        labelLarge: posBodyStrong,
        labelMedium: posLabel,
        labelSmall: caption,
      );
    }
    final touch = density == DdDensity.touch;
    return TextTheme(
      displayLarge: display,
      displayMedium: display,
      displaySmall: display,
      headlineLarge: heading1,
      headlineMedium: heading1,
      headlineSmall: heading1,
      titleLarge: heading2,
      titleMedium: heading3,
      titleSmall: bodyStrong,
      // M3 text fields use bodyLarge; on touch fields are 16/24 (`--lg`).
      bodyLarge: touch ? posBody : body,
      bodyMedium: body,
      bodySmall: bodySm,
      labelLarge: bodyStrong,
      labelMedium: label,
      labelSmall: caption,
    );
  }
}

/// All Dream UI token groups of the current theme. Get it with `context.dd`.
///
/// Falls back to the default tokens for the theme's brightness when the
/// surrounding [Theme] was not built by [ddTheme] (e.g. a bare `MaterialApp`
/// in a test).
@immutable
class DdTheme {
  const DdTheme(
    this.colors,
    this.type,
    this.space,
    this.radius,
    this.shadows,
    this.motion,
    this.sizes,
  );

  final DdColors colors;
  final DdType type;
  final DdSpace space;
  final DdRadius radius;
  final DdShadows shadows;
  final DdMotion motion;
  final DdSizes sizes;

  /// Current density (from [sizes]).
  DdDensity get density => sizes.density;

  /// Reads the tokens from the nearest [Theme]. Substitutes [DdMotion.none]
  /// when the platform asks to disable animations
  /// (`MediaQuery.disableAnimationsOf`).
  static DdTheme of(BuildContext context) {
    final t = Theme.of(context);
    final light = t.brightness == Brightness.light;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return DdTheme(
      t.extension<DdColors>() ?? (light ? DdColors.light : DdColors.dark),
      t.extension<DdType>() ?? DdType.standard,
      t.extension<DdSpace>() ?? DdSpace.standard,
      t.extension<DdRadius>() ?? DdRadius.standard,
      t.extension<DdShadows>() ?? (light ? DdShadows.light : DdShadows.dark),
      reduce ? DdMotion.none : (t.extension<DdMotion>() ?? DdMotion.standard),
      t.extension<DdSizes>() ?? DdSizes.desktop,
    );
  }
}

/// `context.dd.colors.surface`, `context.dd.type.body`, ...
extension DdContext on BuildContext {
  DdTheme get dd => DdTheme.of(this);
}
