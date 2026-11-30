// Golden of DdBadge (UI §7.5): tones subtle/solid, icon, counters,
// light/dark x desktop.
//   flutter test --tags golden [--update-goldens] test/design/golden
@Tags(['golden'])
library;

import 'package:dreampos/core/design/components/dd_badge.dart';
import 'package:dreampos/core/design/status/dd_tone.dart';
import 'package:dreampos/core/design/theme/dd_density.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/dd_golden_frame.dart';
import '../support/load_dd_fonts.dart';

const toneRu = {
  DdTone.neutral: 'Архив',
  DdTone.primary: 'Новый',
  DdTone.success: 'Оплачен',
  DdTone.warning: 'Мало',
  DdTone.danger: 'Нет в наличии',
  DdTone.info: 'Весовой',
};

class DdBadgeSheet extends StatelessWidget {
  const DdBadgeSheet({super.key});

  @override
  Widget build(BuildContext context) => DdSheet(
        rows: [
          DdSheetRow(label: 'subtle', children: [
            for (final t in DdTone.values) DdBadge(label: toneRu[t]!, tone: t),
          ]),
          DdSheetRow(label: 'subtle + icon', children: [
            for (final t in DdTone.values)
              DdBadge(label: toneRu[t]!, tone: t, icon: Icons.star_outline),
          ]),
          DdSheetRow(label: 'solid', children: [
            for (final t in DdTone.values) DdBadge(label: toneRu[t]!, tone: t, solid: true),
          ]),
          DdSheetRow(label: 'count', children: [
            DdBadge.count(3),
            DdBadge.count(42, tone: DdTone.primary),
            DdBadge.count(120),
            DdBadge.count(7, tone: DdTone.neutral),
          ]),
        ],
      );
}

void main() {
  setUpAll(loadDdFonts);
  ddGoldenMatrix(
    'badge',
    densities: const [DdDensity.desktop],
    sheet: (_) => const DdBadgeSheet(),
    // 12 px caption text: textContrastGuideline samples the anti-aliased
    // glyph edges at dpr 1 and reports impossible ratios (1.3); the token
    // pairs are checked numerically in dd_contrast_test.dart.
    contrast: false,
  );
}
