// Golden of DdBrandMark (docs/brand/README.md): the 16 px art up to 24
// device px (golden dpr 1), the 256 art above, light/dark x desktop.
//   flutter test --tags golden [--update-goldens] test/design/golden
@Tags(['golden'])
library;

import 'package:dreampos/core/design/brand/dd_brand_mark.dart';
import 'package:dreampos/core/design/theme/dd_density.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/dd_golden_frame.dart';
import '../support/load_dd_fonts.dart';

class DdBrandMarkSheet extends StatelessWidget {
  const DdBrandMarkSheet({super.key});

  @override
  Widget build(BuildContext context) => const DdSheet(
        width: 520,
        rows: [
          DdSheetRow(label: '16 art', children: [
            DdBrandMark(size: 16),
            DdBrandMark(size: 20),
            DdBrandMark(size: 24),
          ]),
          DdSheetRow(label: '256 art', children: [
            DdBrandMark(size: 32),
            DdBrandMark(size: 40),
            DdBrandMark(size: 56),
            DdBrandMark(size: 96),
          ]),
        ],
      );
}

void main() {
  setUpAll(loadDdFonts);
  ddGoldenMatrix(
    'brand_mark',
    densities: const [DdDensity.desktop],
    sheet: (_) => const DdBrandMarkSheet(),
    // The 12 px row captions trip textContrastGuideline at dpr 1 (see
    // dd_badge_golden_test.dart); the mark has no text.
    contrast: false,
  );
}
