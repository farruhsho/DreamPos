// WCAG contrast of the Dream UI text/background token pairs (UI §3, §11.6),
// light and dark. Not tagged golden: runs everywhere. Computed from the
// token values, because textContrastGuideline samples anti-aliased pixels
// and misreads 12 px text at devicePixelRatio 1.
import 'dart:math' as math;

import 'package:dreampos/core/design/tokens/dd_tokens.g.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// (foreground name, background name, fg, bg, minimum ratio).
List<(String, String, Color, Color, double)> textPairs(DdColors c) {
  const aa = 4.5;
  final surfaces = {'canvas': c.canvas, 'surface': c.surface, 'surface-2': c.surface2};
  return [
    for (final s in surfaces.entries) ...[
      ('text-primary', s.key, c.textPrimary, s.value, aa),
      ('text-secondary', s.key, c.textSecondary, s.value, aa),
      ('text-tertiary', s.key, c.textTertiary, s.value, aa),
      ('primary-text', s.key, c.primaryText, s.value, aa),
      ('success-text', s.key, c.successText, s.value, aa),
      ('warning-text', s.key, c.warningText, s.value, aa),
      ('danger-text', s.key, c.dangerText, s.value, aa),
      ('info-text', s.key, c.infoText, s.value, aa),
    ],
    ('primary-text', 'primary-subtle', c.primaryText, c.primarySubtle, aa),
    ('success-text', 'success-subtle', c.successText, c.successSubtle, aa),
    ('warning-text', 'warning-subtle', c.warningText, c.warningSubtle, aa),
    ('danger-text', 'danger-subtle', c.dangerText, c.dangerSubtle, aa),
    ('info-text', 'info-subtle', c.infoText, c.infoSubtle, aa),
    // DdBanner message text: text-primary on the tone's subtle background.
    for (final (n, bg) in [
      ('primary-subtle', c.primarySubtle),
      ('success-subtle', c.successSubtle),
      ('warning-subtle', c.warningSubtle),
      ('danger-subtle', c.dangerSubtle),
      ('info-subtle', c.infoSubtle),
    ])
      ('text-primary', n, c.textPrimary, bg, aa),
    ('on-primary', 'primary', c.onPrimary, c.primary, aa),
    ('on-primary', 'primary-hover', c.onPrimary, c.primaryHover, aa),
    ('on-success', 'success', c.onSuccess, c.success, aa),
    ('on-warning', 'warning', c.onWarning, c.warning, aa),
    ('on-danger', 'danger', c.onDanger, c.danger, aa),
    ('on-danger', 'danger-hover', c.onDanger, c.dangerHover, aa),
    ('on-info', 'info', c.onInfo, c.info, aa),
    ('text-on-inverse', 'surface-inverse', c.textOnInverse, c.surfaceInverse, aa),
    ('text-on-inverse-muted', 'surface-inverse', c.textOnInverseMuted, c.surfaceInverse, aa),
    // Non-text UI (WCAG 1.4.11): focus ring and strong border on surfaces.
    ('focus-ring', 'surface', c.focusRing, c.surface, 3),
    ('border-strong', 'surface', c.borderStrong, c.surface, 3),
  ];
}

void main() {
  for (final (name, colors) in [('light', DdColors.light), ('dark', DdColors.dark)]) {
    test('token text pairs meet WCAG AA ($name)', () {
      final failures = [
        for (final (fg, bg, f, b, min) in textPairs(colors))
          if (contrast(f, b) < min)
            '$fg on $bg: ${contrast(f, b).toStringAsFixed(2)} < $min',
      ];
      expect(failures, isEmpty, reason: failures.join('\n'));
    });
  }

  test('contrast helper', () {
    expect(contrast(const Color(0xFF000000), const Color(0xFFFFFFFF)), closeTo(21, 0.01));
    expect(contrast(const Color(0xFF777777), const Color(0xFF777777)), closeTo(1, 0.001));
  });
}
