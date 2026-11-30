// lib/core/design/tokens/dd_tokens.g.dart must match design/tokens.json
// (UI §12.2; CI also runs `dart run tool/gen_tokens.dart --check`).
import 'dart:convert';
import 'dart:io';

import 'package:dreampos/core/design/tokens/dd_motion.dart';
import 'package:dreampos/core/design/tokens/dd_tokens.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/gen_tokens.dart' as gen;

void main() {
  test('dd_tokens.g.dart is up to date with design/tokens.json', () {
    final fresh = gen.generateTokens(File(gen.tokensPath).readAsStringSync());
    final onDisk = gen.normalizeNewlines(File(gen.outputPath).readAsStringSync());
    expect(onDisk == fresh, isTrue,
        reason: 'run: dart run tool/gen_tokens.dart');
  });

  test('release field is semver and matches the generated constant', () {
    final json = jsonDecode(File(gen.tokensPath).readAsStringSync()) as Map<String, dynamic>;
    expect(json['version'], 1);
    expect(json['release'], ddTokensRelease);
  });

  test('converter rules', () {
    expect(gen.color('#0c111b73'), 'Color(0x730C111B)');
    expect(gen.color('#f5f7f9'), 'Color(0xFFF5F7F9)');
    expect(gen.camel('surface-2'), 'surface2');
    expect(gen.camel('text-on-inverse-muted'), 'textOnInverseMuted');
    expect(gen.camel('2xl'), 'xxl');
    expect(gen.shadow('0 2px 4px -1px #0c111b0f'),
        ['BoxShadow(color: Color(0x0F0C111B), offset: Offset(0.0, 2.0), blurRadius: 2.6, spreadRadius: -1.0)']);
    expect(gen.shadow('0 0 0 1px #ffffff0a'), ['BoxShadow(color: Color(0x0AFFFFFF), spreadRadius: 1.0)']);
  });

  test('colour spot checks', () {
    expect(DdColors.light.canvas, const Color(0xFFF5F7F9));
    expect(DdColors.dark.canvas, const Color(0xFF0F1114));
    expect(DdColors.light.scrim, const Color(0x730C111B));
    expect(DdColors.dark.scrim, const Color(0xA3000000));
    for (final c in [DdColors.light, DdColors.dark]) {
      expect(c.moneyPositive, c.successText);
      expect(c.moneyNegative, c.dangerText);
      expect(c.chart, hasLength(8));
      expect(c.chartSeq, hasLength(5));
      expect(c.chartDiv, hasLength(5));
    }
    expect(DdColors.light.chartSeq[2], const Color(0xFF7984E9));
    final mid = DdColors.light.lerp(DdColors.dark, 0.5);
    expect(mid.canvas, Color.lerp(DdColors.light.canvas, DdColors.dark.canvas, 0.5));
    expect(DdColors.light.copyWith(canvas: const Color(0xFF000000)).canvas, const Color(0xFF000000));
  });

  test('type, shadow, space, radius spot checks', () {
    final t = DdType.standard;
    expect(t.posTotal.fontWeight, FontWeight.w700);
    expect(t.posTotal.fontFeatures, const [FontFeature.tabularFigures()]);
    expect(t.numeric.fontFeatures, const [FontFeature.tabularFigures()]);
    expect(t.body.fontFeatures, isNull);
    expect(t.body.fontFamily, 'Onest');
    expect(t.body.fontFamilyFallback, ['Roboto']);
    expect(t.mono.fontFamily, 'IBMPlexMono');
    expect(t.heading1.letterSpacing, closeTo(-0.36, 1e-9));
    expect(t.display.height! * t.display.fontSize!, closeTo(40, 1e-3));
    expect(t.body.leadingDistribution, TextLeadingDistribution.even);
    expect(t.body.color, isNull);

    expect(DdShadows.dark.lg.last, const BoxShadow(color: Color(0x0AFFFFFF), spreadRadius: 1));
    expect(DdShadows.light.md.first.blurRadius, 2.6);

    const insets = EdgeInsets.all(DdSpace.s16);
    expect(insets.left, 16);
    expect(DdSpace.scale.first, 0);
    expect(DdSpace.scale.last, 64);
    expect(DdRadius.borderMd, BorderRadius.circular(8));
    expect(DdRadius.xxl, 20);
    expect(DdSizesTokens.controlPos, 56);
    expect(DdSizesTokens.iconStroke, 1.75);
    expect(DdBreakpointTokens.desktop, 1024);
    expect(DdZIndex.tooltip, 80);
    expect(DdOpacity.disabled, 0.45);
  });

  test('motion', () {
    expect(DdMotion.standard.fast, const Duration(milliseconds: 120));
    expect(DdMotion.standard.isReduced, isFalse);
    expect(DdMotion.none.isReduced, isTrue);
    expect(DdMotion.standard.lerp(DdMotion.none, 0.4), same(DdMotion.standard));
    expect(DdMotion.standard.lerp(DdMotion.none, 0.6), same(DdMotion.none));
  });
}
