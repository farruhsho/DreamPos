// Semantic tones (UI §7.1, §7.10). Components take a tone, never a colour;
// the tone resolves to DdColors fields here, in one place.
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../tokens/dd_tokens.g.dart';

/// Semantic tone of a badge, pill, banner, toast or status mark.
enum DdTone { neutral, primary, success, warning, danger, info }

/// The five colour roles of a tone, resolved against a [DdColors] theme.
///
/// - [fill] / [onFill]: solid variant (`dd-badge--*-solid`).
/// - [subtle] / [border] / [text]: subtle variant (`dd-pill--*`,
///   `dd-banner--*`): `*-subtle` background, `*-border` border, `*-text`
///   for the word and icon.
@immutable
class DdToneColors {
  const DdToneColors({
    required this.fill,
    required this.onFill,
    required this.subtle,
    required this.border,
    required this.text,
  });

  final Color fill;
  final Color onFill;
  final Color subtle;
  final Color border;
  final Color text;

  @override
  bool operator ==(Object other) =>
      other is DdToneColors &&
      other.fill == fill &&
      other.onFill == onFill &&
      other.subtle == subtle &&
      other.border == border &&
      other.text == text;

  @override
  int get hashCode => Object.hash(fill, onFill, subtle, border, text);
}

extension DdToneColorsX on DdTone {
  /// Colour roles of this tone in [c] (bundle.css `.dd-pill--*`,
  /// `.dd-badge--*-solid`). Neutral: solid = `surface-inverse` /
  /// `text-on-inverse`, subtle = `surface-2` / `border-default` /
  /// `text-secondary`.
  DdToneColors colors(DdColors c) => switch (this) {
    DdTone.neutral => DdToneColors(
      fill: c.surfaceInverse,
      onFill: c.textOnInverse,
      subtle: c.surface2,
      border: c.borderDefault,
      text: c.textSecondary,
    ),
    DdTone.primary => DdToneColors(
      fill: c.primary,
      onFill: c.onPrimary,
      subtle: c.primarySubtle,
      border: c.primaryBorder,
      text: c.primaryText,
    ),
    DdTone.success => DdToneColors(
      fill: c.success,
      onFill: c.onSuccess,
      subtle: c.successSubtle,
      border: c.successBorder,
      text: c.successText,
    ),
    DdTone.warning => DdToneColors(
      fill: c.warning,
      onFill: c.onWarning,
      subtle: c.warningSubtle,
      border: c.warningBorder,
      text: c.warningText,
    ),
    DdTone.danger => DdToneColors(
      fill: c.danger,
      onFill: c.onDanger,
      subtle: c.dangerSubtle,
      border: c.dangerBorder,
      text: c.dangerText,
    ),
    DdTone.info => DdToneColors(
      fill: c.info,
      onFill: c.onInfo,
      subtle: c.infoSubtle,
      border: c.infoBorder,
      text: c.infoText,
    ),
  };
}
