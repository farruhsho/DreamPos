// Golden of the token palette: colour swatches and the type ramp
// (UI §3-§4, §12.6). Depends only on dd_tokens.g.dart.
//   flutter test --tags golden test/design/golden
//   flutter test --tags golden --update-goldens test/design/golden
@Tags(['golden'])
library;

import 'package:dreampos/core/design/theme/dd_density.dart';
import 'package:dreampos/core/design/tokens/dd_tokens.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/dd_golden_frame.dart';
import '../support/load_dd_fonts.dart';

/// Every DdColors role with its token name, in tokens.json order.
List<(String, Color)> colorRoles(DdColors c) => [
      ('canvas', c.canvas), ('surface', c.surface), ('surface-2', c.surface2),
      ('surface-3', c.surface3), ('surface-overlay', c.surfaceOverlay),
      ('surface-raised', c.surfaceRaised), ('surface-inverse', c.surfaceInverse),
      ('scrim', c.scrim), ('border-subtle', c.borderSubtle),
      ('border-default', c.borderDefault), ('border-strong', c.borderStrong),
      ('text-primary', c.textPrimary), ('text-secondary', c.textSecondary),
      ('text-tertiary', c.textTertiary), ('text-disabled', c.textDisabled),
      ('text-on-inverse', c.textOnInverse), ('text-on-inverse-muted', c.textOnInverseMuted),
      ('focus-ring', c.focusRing), ('primary', c.primary), ('primary-hover', c.primaryHover),
      ('primary-pressed', c.primaryPressed), ('on-primary', c.onPrimary),
      ('primary-subtle', c.primarySubtle), ('primary-subtle-hover', c.primarySubtleHover),
      ('primary-border', c.primaryBorder), ('primary-text', c.primaryText),
      ('success', c.success), ('on-success', c.onSuccess), ('success-subtle', c.successSubtle),
      ('success-border', c.successBorder), ('success-text', c.successText),
      ('warning', c.warning), ('on-warning', c.onWarning), ('warning-subtle', c.warningSubtle),
      ('warning-border', c.warningBorder), ('warning-text', c.warningText),
      ('danger', c.danger), ('danger-hover', c.dangerHover), ('on-danger', c.onDanger),
      ('danger-subtle', c.dangerSubtle), ('danger-border', c.dangerBorder),
      ('danger-text', c.dangerText), ('info', c.info), ('on-info', c.onInfo),
      ('info-subtle', c.infoSubtle), ('info-border', c.infoBorder), ('info-text', c.infoText),
      ('money-positive', c.moneyPositive), ('money-negative', c.moneyNegative),
      ('highlight', c.highlight), ('skeleton', c.skeleton), ('skeleton-shine', c.skeletonShine),
      ('chart-grid', c.chartGrid), ('chart-axis', c.chartAxis),
      for (var i = 0; i < c.chart.length; i++) ('chart-${i + 1}', c.chart[i]),
      for (var i = 0; i < c.chartSeq.length; i++) ('chart-seq-${i + 1}', c.chartSeq[i]),
      for (var i = 0; i < c.chartDiv.length; i++) ('chart-div-${i + 1}', c.chartDiv[i]),
    ];

List<(String, TextStyle)> typeRamp(DdType t) => [
      ('display', t.display), ('heading-1', t.heading1), ('heading-2', t.heading2),
      ('heading-3', t.heading3), ('body', t.body), ('body-strong', t.bodyStrong),
      ('body-sm', t.bodySm), ('label', t.label), ('table-head', t.tableHead),
      ('caption', t.caption), ('kpi', t.kpi), ('kpi-sm', t.kpiSm), ('numeric', t.numeric),
      ('numeric-strong', t.numericStrong), ('delta', t.delta), ('pos-total', t.posTotal),
      ('pos-heading', t.posHeading), ('pos-price', t.posPrice), ('pos-body', t.posBody),
      ('pos-body-strong', t.posBodyStrong), ('pos-label', t.posLabel), ('pos-key', t.posKey),
      ('pos-button', t.posButton), ('mono', t.mono), ('mono-sm', t.monoSm),
      ('receipt', t.receipt),
    ];

String hex(Color c) => '#${c.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';

class DdTokensSheet extends StatelessWidget {
  const DdTokensSheet({super.key, required this.colors});
  final DdColors colors;

  @override
  Widget build(BuildContext context) {
    const t = DdType.standard;
    final caption = t.caption.copyWith(color: colors.textSecondary);
    return SizedBox(
      width: 1200,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Colors', style: t.heading2.copyWith(color: colors.textPrimary)),
          const SizedBox(height: DdSpace.s12),
          Wrap(
            spacing: DdSpace.s8,
            runSpacing: DdSpace.s8,
            children: [
              for (final (name, color) in colorRoles(colors))
                SizedBox(
                  width: 140,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 40,
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: DdRadius.borderSm,
                          border: Border.all(color: colors.borderSubtle),
                        ),
                      ),
                      const SizedBox(height: DdSpace.s4),
                      Text(name, style: t.caption.copyWith(color: colors.textPrimary)),
                      Text(hex(color), style: t.monoSm.copyWith(color: colors.textSecondary)),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: DdSpace.s24),
          Text('Type', style: t.heading2.copyWith(color: colors.textPrimary)),
          const SizedBox(height: DdSpace.s12),
          for (final (name, style) in typeRamp(t))
            Padding(
              padding: const EdgeInsets.only(bottom: DdSpace.s8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(width: 160, child: Text(name, style: caption)),
                  Expanded(
                    child: Text('Итого 1 250 000 сум · Daromad 0123456789',
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: style.copyWith(color: colors.textPrimary)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

void main() {
  setUpAll(loadDdFonts);

  for (final b in Brightness.values) {
    testWidgets('dd tokens palette ${b.name}', (tester) async {
      final colors = b == Brightness.dark ? DdColors.dark : DdColors.light;
      await pumpDdGolden(
        tester,
        DdGoldenFrame(brightness: b, child: DdTokensSheet(colors: colors)),
      );
      await expectLater(
        find.byKey(ddGoldenKey),
        matchesGoldenFile(ddGoldenFile('tokens', b, DdDensity.desktop)),
      );
      // Contrast of the token pairs is asserted numerically in
      // dd_contrast_test.dart: textContrastGuideline misreads the 12 px
      // anti-aliased swatch labels at devicePixelRatio 1.
    });
  }
}
