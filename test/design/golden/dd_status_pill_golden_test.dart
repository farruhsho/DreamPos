// Golden of DdStatusPill (UI §7.5, §7.10): every document status, dot and
// icon marks, light/dark x desktop/pos.
//   flutter test --tags golden [--update-goldens] test/design/golden
@Tags(['golden'])
library;

import 'package:dreampos/core/design/components/dd_status_pill.dart';
import 'package:dreampos/core/design/status/dd_status.dart';
import 'package:dreampos/core/design/status/dd_tone.dart';
import 'package:dreampos/core/design/theme/dd_density.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/dd_golden_frame.dart';
import '../support/load_dd_fonts.dart';

const statusRu = {
  DdStatus.draft: 'Черновик',
  DdStatus.pendingApproval: 'На согласовании',
  DdStatus.rejected: 'Отклонён',
  DdStatus.cancelled: 'Отменён',
  DdStatus.posted: 'Проведён',
  DdStatus.reversed: 'Сторнирован',
  DdStatus.voided: 'Аннулирован',
  DdStatus.unknown: 'Неизвестно',
};

class DdStatusPillSheet extends StatelessWidget {
  const DdStatusPillSheet({super.key});

  @override
  Widget build(BuildContext context) => DdSheet(
        rows: [
          DdSheetRow(label: 'status', children: [
            for (final s in DdStatus.values) DdStatusPill.status(s, label: statusRu[s]!),
          ]),
          DdSheetRow(label: 'status dense', children: [
            for (final s in DdStatus.values)
              DdStatusPill.status(s, label: statusRu[s]!, dense: true),
          ]),
          DdSheetRow(label: 'tones', children: [
            for (final t in DdTone.values) DdStatusPill(label: t.name, tone: t),
          ]),
          DdSheetRow(label: 'tones + icon', children: [
            for (final t in DdTone.values)
              DdStatusPill(label: t.name, tone: t, icon: Icons.check_circle_outline),
          ]),
        ],
      );
}

void main() {
  setUpAll(loadDdFonts);
  ddGoldenMatrix(
    'status_pill',
    densities: const [DdDensity.desktop, DdDensity.pos],
    sheet: (_) => const DdStatusPillSheet(),
    // 12 px caption text: textContrastGuideline samples the anti-aliased
    // glyph edges at dpr 1 and reports impossible ratios (1.3); the token
    // pairs are checked numerically in dd_contrast_test.dart.
    contrast: false,
  );
}
