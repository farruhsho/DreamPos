// Density of the Dream UI (UI §5.2, PR-UI-06). Heights are set by DdDensity,
// never by Material's VisualDensity (ddTheme keeps VisualDensity.standard).
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../tokens/dd_tokens.g.dart';

/// Three densities (PR-UI-06):
/// - [desktop]: back office and Console with a mouse (Windows/Web);
/// - [touch]: back office on Android, owner mode, sign-in; can be forced on a
///   Windows touch screen by a device setting;
/// - [pos]: the till on any device.
///
/// Density never changes colours.
enum DdDensity { desktop, touch, pos }

/// Back-office density for a platform (UI §5.2): [DdDensity.touch] on
/// Android and iOS (apps, and phone/tablet browsers: on the web
/// [defaultTargetPlatform] is the browser's OS), [DdDensity.desktop] on
/// Windows, macOS, Linux and desktop browsers. The till overrides it with
/// [DdDensity.pos] on its route root.
DdDensity ddPlatformDensity([TargetPlatform? platform]) {
  return switch (platform ?? defaultTargetPlatform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.fuchsia => DdDensity.touch,
    TargetPlatform.windows ||
    TargetPlatform.macOS ||
    TargetPlatform.linux => DdDensity.desktop,
  };
}

/// Control, row, touch-target and icon sizes for one [DdDensity]
/// (UI §5.2, §12.3). Read it with `context.dd.sizes`.
@immutable
class DdSizes extends ThemeExtension<DdSizes> {
  const DdSizes({
    required this.density,
    required this.controlDefault,
    required this.controlSm,
    required this.controlLg,
    required this.row,
    required this.rowCompact,
    required this.touchTarget,
    required this.targetGap,
    required this.icon,
    required this.controlRadius,
    required this.buttonPaddingH,
    required this.chipHeight,
  });

  /// The density these sizes belong to.
  final DdDensity density;

  /// Default height of buttons, fields and selects: 36 / 44 / 56.
  final double controlDefault;

  /// Small control (filters, table toolbars): 32 / 44 / 56. On touch and pos
  /// a control never gets smaller than the touch target.
  final double controlSm;

  /// Large control: 44 / 44 / 64 (pos: payment method).
  final double controlLg;

  /// Table and list row height: 44 / 44 / 56.
  final double row;

  /// Compact table row: 36 / 44 / 56.
  final double rowCompact;

  /// Minimum touch target: 24 / 44 / 56.
  final double touchTarget;

  /// Minimum gap between neighbouring targets: 0 / 0 / 8.
  final double targetGap;

  /// Default icon size: 20 / 20 / 24.
  final double icon;

  /// Radius of buttons and fields: 8 / 8 / 12 (`radius-md` / `radius-lg`).
  final double controlRadius;

  /// Horizontal padding of a default-size button: 12 / 16 / 20.
  final double buttonPaddingH;

  /// Chip height: 28 / 28 / 56.
  final double chipHeight;

  /// Button heights by size (UI §7.2 DdButton), independent of density.
  static const double buttonSm = DdSizesTokens.controlSm; // 32
  static const double buttonMd = DdSizesTokens.controlMd; // 36
  static const double buttonLg = DdSizesTokens.controlLg; // 44
  static const double buttonPos = DdSizesTokens.controlPos; // 56
  static const double buttonPosLg = DdSizesTokens.controlPosLg; // 64
  static const double buttonPosXl = DdSizesTokens.controlPosXl; // 72: pay, NumPad

  /// Back office with a mouse.
  static const DdSizes desktop = DdSizes(
    density: DdDensity.desktop,
    controlDefault: DdSizesTokens.controlMd,
    controlSm: DdSizesTokens.controlSm,
    controlLg: DdSizesTokens.controlLg,
    row: DdSizesTokens.rowComfortable,
    rowCompact: DdSizesTokens.rowCompact,
    touchTarget: 24,
    targetGap: 0,
    icon: DdSizesTokens.iconMd,
    controlRadius: DdRadius.md,
    buttonPaddingH: DdSpace.s12,
    chipHeight: 28,
  );

  /// Touch back office and owner mode.
  static const DdSizes touch = DdSizes(
    density: DdDensity.touch,
    controlDefault: DdSizesTokens.controlLg,
    controlSm: DdSizesTokens.touchMin,
    controlLg: DdSizesTokens.controlLg,
    row: DdSizesTokens.rowComfortable,
    rowCompact: DdSizesTokens.rowComfortable,
    touchTarget: DdSizesTokens.touchMin,
    targetGap: 0,
    icon: DdSizesTokens.iconMd,
    controlRadius: DdRadius.md,
    buttonPaddingH: DdSpace.s16,
    chipHeight: 28,
  );

  /// The till.
  static const DdSizes pos = DdSizes(
    density: DdDensity.pos,
    controlDefault: DdSizesTokens.controlPos,
    controlSm: DdSizesTokens.controlPos,
    controlLg: DdSizesTokens.controlPosLg,
    row: DdSizesTokens.rowPos,
    rowCompact: DdSizesTokens.rowPos,
    touchTarget: DdSizesTokens.touchPos,
    targetGap: DdSpace.s8,
    icon: DdSizesTokens.iconLg,
    controlRadius: DdRadius.lg,
    buttonPaddingH: DdSpace.s20,
    chipHeight: DdSizesTokens.controlPos,
  );

  /// Sizes for [density].
  static DdSizes of(DdDensity density) => switch (density) {
        DdDensity.desktop => desktop,
        DdDensity.touch => touch,
        DdDensity.pos => pos,
      };

  /// [controlRadius] as a [BorderRadius].
  BorderRadius get controlBorderRadius =>
      BorderRadius.all(Radius.circular(controlRadius));

  @override
  DdSizes copyWith({
    DdDensity? density,
    double? controlDefault,
    double? controlSm,
    double? controlLg,
    double? row,
    double? rowCompact,
    double? touchTarget,
    double? targetGap,
    double? icon,
    double? controlRadius,
    double? buttonPaddingH,
    double? chipHeight,
  }) {
    return DdSizes(
      density: density ?? this.density,
      controlDefault: controlDefault ?? this.controlDefault,
      controlSm: controlSm ?? this.controlSm,
      controlLg: controlLg ?? this.controlLg,
      row: row ?? this.row,
      rowCompact: rowCompact ?? this.rowCompact,
      touchTarget: touchTarget ?? this.touchTarget,
      targetGap: targetGap ?? this.targetGap,
      icon: icon ?? this.icon,
      controlRadius: controlRadius ?? this.controlRadius,
      buttonPaddingH: buttonPaddingH ?? this.buttonPaddingH,
      chipHeight: chipHeight ?? this.chipHeight,
    );
  }

  @override
  DdSizes lerp(covariant ThemeExtension<DdSizes>? other, double t) {
    if (other is! DdSizes) return this;
    double l(double a, double b) => lerpDouble(a, b, t)!;
    return DdSizes(
      density: t < 0.5 ? density : other.density,
      controlDefault: l(controlDefault, other.controlDefault),
      controlSm: l(controlSm, other.controlSm),
      controlLg: l(controlLg, other.controlLg),
      row: l(row, other.row),
      rowCompact: l(rowCompact, other.rowCompact),
      touchTarget: l(touchTarget, other.touchTarget),
      targetGap: l(targetGap, other.targetGap),
      icon: l(icon, other.icon),
      controlRadius: l(controlRadius, other.controlRadius),
      buttonPaddingH: l(buttonPaddingH, other.buttonPaddingH),
      chipHeight: l(chipHeight, other.chipHeight),
    );
  }
}
