import 'package:flutter/material.dart';

import 'design/theme/dd_density.dart';
import 'design/theme/dd_theme.dart';
export 'design/tokens/dd_tokens.g.dart' show DdSpace;

/// Legacy DreamPOS tokens. The Dream UI design system (lib/core/design,
/// `context.dd`) replaces them; migration is UI §13. Values stay unchanged
/// until each module is migrated; test/design/design_lint_test.dart (ratchet)
/// tracks the remaining uses.
@Deprecated('Use Dream UI colour tokens by meaning: context.dd.colors '
    '(primary / primaryText, successText / successSubtle, warningText, '
    'dangerText / danger, infoText, moneyPositive / moneyNegative). UI §13.1')
class AppColors {
  static const brand = Color(0xFF4338CA); // indigo 700
  static const success = Color(0xFF15803D);
  static const warning = Color(0xFFB45309);
  static const danger = Color(0xFFB91C1C);
  static const info = Color(0xFF0369A1);
}

/// Bundled font families (see pubspec `fonts:`).
@Deprecated('Use DdTokens.fontSans / fontMono or the DdType styles '
    '(context.dd.type.mono, monoSm, receipt). UI §13.1')
class AppFonts {
  static const sans = 'Roboto';
  /// Use for receipts, codes, aligned numbers. Never 'monospace' (not a real
  /// family on Windows).
  static const mono = 'RobotoMono';
}

@Deprecated('Use DdSpace: xs→s4, s→s8, m→s12, l→s16, xl→s24, xxl→s32 '
    '(identical values). UI §13.1')
class Gap {
  static const xs = 4.0;
  static const s = 8.0;
  static const m = 12.0;
  static const l = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

@Deprecated('Use DdBreakpoints / DdLayout.of(context): compact→tablet 600, '
    'medium→desktop 1024, expanded→wide 1440 (values change). UI §13.1')
class Breakpoints {
  static const compact = 600.0;
  static const medium = 1000.0;
  static const expanded = 1400.0;
}

/// App theme. Delegates to the Dream UI [ddTheme] (UI §13.4 step 1) with the
/// platform's back-office density ([ddPlatformDensity]: `touch` on Android
/// and iOS, `desktop` on Windows and the web) unless [density] is given; the
/// till switches to `DdDensity.pos` on its own route root.
ThemeData buildTheme(Brightness b, {DdDensity? density}) =>
    ddTheme(brightness: b, density: density ?? ddPlatformDensity());
