// Motion tokens (UI §2, PR-UI-01). Hand-written until `motion` is added to
// design/tokens.json; values come from the DS components/bundle.css
// (--dd-dur-*, --dd-ease-*, dd-flash, dd-shimmer).
import 'package:flutter/material.dart';

/// Durations and curves of the Dream UI. Animate only opacity, transform and
/// colour; never layout. Under reduced motion use [DdMotion.none] (all
/// durations zero: the shimmer becomes static, the flash a static highlight).
@immutable
class DdMotion extends ThemeExtension<DdMotion> {
  const DdMotion({
    required this.fast,
    required this.base,
    required this.slow,
    required this.standardCurve,
    required this.enterCurve,
    required this.exitCurve,
    required this.flash,
    required this.flashCurve,
    required this.shimmer,
  });

  /// `--dd-dur-fast` 120 ms: hover, press, colour changes, tile scale.
  final Duration fast;

  /// `--dd-dur` 180 ms: menus, tooltips, toast in, switch thumb.
  final Duration base;

  /// `--dd-dur-slow` 240 ms: dialogs, drawers, sheets, progress.
  final Duration slow;

  /// `--dd-ease` cubic-bezier(0.2, 0, 0, 1).
  final Curve standardCurve;

  /// `--dd-ease-out` cubic-bezier(0, 0, 0.2, 1): elements entering.
  final Curve enterCurve;

  /// `--dd-ease-in` cubic-bezier(0.4, 0, 1, 1): elements leaving.
  final Curve exitCurve;

  /// `dd-flash` 1200 ms: just-scanned cart line, highlight to surface.
  final Duration flash;

  /// Curve of [flash] (ease-out).
  final Curve flashCurve;

  /// `dd-shimmer` 1400 ms, linear, repeating: skeleton shine period.
  final Duration shimmer;

  static const Curve _ease = Cubic(0.2, 0, 0, 1);
  static const Curve _easeOut = Cubic(0, 0, 0.2, 1);
  static const Curve _easeIn = Cubic(0.4, 0, 1, 1);

  /// Normal motion.
  static const DdMotion standard = DdMotion(
    fast: Duration(milliseconds: 120),
    base: Duration(milliseconds: 180),
    slow: Duration(milliseconds: 240),
    standardCurve: _ease,
    enterCurve: _easeOut,
    exitCurve: _easeIn,
    flash: Duration(milliseconds: 1200),
    flashCurve: _easeOut,
    shimmer: Duration(milliseconds: 1400),
  );

  /// Reduced motion (`MediaQuery.disableAnimationsOf`): every duration is zero.
  static const DdMotion none = DdMotion(
    fast: Duration.zero,
    base: Duration.zero,
    slow: Duration.zero,
    standardCurve: _ease,
    enterCurve: _easeOut,
    exitCurve: _easeIn,
    flash: Duration.zero,
    flashCurve: _easeOut,
    shimmer: Duration.zero,
  );

  /// True when all animations are switched off.
  bool get isReduced =>
      fast == Duration.zero &&
      base == Duration.zero &&
      slow == Duration.zero &&
      flash == Duration.zero &&
      shimmer == Duration.zero;

  @override
  DdMotion copyWith({
    Duration? fast,
    Duration? base,
    Duration? slow,
    Curve? standardCurve,
    Curve? enterCurve,
    Curve? exitCurve,
    Duration? flash,
    Curve? flashCurve,
    Duration? shimmer,
  }) {
    return DdMotion(
      fast: fast ?? this.fast,
      base: base ?? this.base,
      slow: slow ?? this.slow,
      standardCurve: standardCurve ?? this.standardCurve,
      enterCurve: enterCurve ?? this.enterCurve,
      exitCurve: exitCurve ?? this.exitCurve,
      flash: flash ?? this.flash,
      flashCurve: flashCurve ?? this.flashCurve,
      shimmer: shimmer ?? this.shimmer,
    );
  }

  /// Motion is discrete: it switches halfway through a theme animation.
  @override
  DdMotion lerp(covariant ThemeExtension<DdMotion>? other, double t) {
    if (other is! DdMotion) return this;
    return t < 0.5 ? this : other;
  }
}
