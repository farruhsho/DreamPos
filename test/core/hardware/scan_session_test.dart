// The scanner page's decisions frame by frame, from synthetic camera frames
// (BarcodeCapture with corners): a phone box label no longer blocks, the
// choice is offered with outlines where the user taps, IMEI 2 coming into
// view completes the phone (lib/core/hardware/camera/scan_session.dart).
import 'dart:ui';

import 'package:dreampos/core/barcode/scan_label.dart';
import 'package:dreampos/core/hardware/camera/scan_debouncer.dart';
import 'package:dreampos/core/hardware/camera/scan_session.dart';
import 'package:flutter/painting.dart' show BoxFit;
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../support/imei_fixture.dart';

const _ean = '4006381333931';
const _ean2 = '4600000000015';
const _sn = 'R58W12ABCDE';

/// A frame of a 1080×1920 (portrait) camera with [codes] at their image
/// rectangles.
BarcodeCapture frame(Map<String, Rect> codes, {Size size = const Size(1080, 1920)}) => BarcodeCapture(
      size: size,
      barcodes: [
        for (final e in codes.entries)
          Barcode(
            rawValue: e.key,
            format: BarcodeFormat.code128,
            size: e.value.size,
            corners: [e.value.topLeft, e.value.topRight, e.value.bottomRight, e.value.bottomLeft],
          ),
      ],
    );

void main() {
  final imei1 = imeiOf(123450);
  final imei2 = imeiOf(123451);
  // a box label: four lines a few millimetres apart
  final label = {
    _ean: const Rect.fromLTWH(300, 700, 480, 60),
    imei1: const Rect.fromLTWH(300, 780, 480, 50),
    imei2: const Rect.fromLTWH(300, 850, 480, 50),
    _sn: const Rect.fromLTWH(300, 920, 480, 50),
  };
  const preview = Size(540, 960); // the phone's screen, half the camera's pixels

  test('corners map onto the preview (cover fit), each code once', () {
    final seen = seenCodesOf(frame({...label}), preview);
    expect([for (final s in seen) s.code], [_ean, imei1, imei2, _sn]);
    final box = seen.first.bounds!;
    expect(box.left, closeTo(150, 0.01));
    expect(box.top, closeTo(350, 0.01));
    expect(box.width, closeTo(240, 0.01));
    // a camera wider than the screen is cropped at the sides (cover)
    final wide = seenCodesOf(frame({_ean: const Rect.fromLTWH(0, 0, 100, 100)}, size: const Size(1440, 1920)), preview);
    expect(wide.single.bounds!.left, closeTo(-90, 0.01));
    // landscape: the camera's size is flipped
    final land = seenCodesOf(frame({_ean: const Rect.fromLTWH(0, 0, 100, 100)}, size: const Size(1920, 1080)), preview,
        orientation: DeviceOrientation.landscapeLeft);
    expect(land.single.bounds!.width, closeTo(50, 0.01));
    // no corners (a web decoder): no outline, still listed
    final bare = seenCodesOf(BarcodeCapture(barcodes: const [Barcode(rawValue: _ean)]), preview);
    expect(bare.single.polygon, isEmpty);
    expect(bare.single.hit(const Offset(10, 10)), isFalse);
    // blank and repeated values are dropped
    final dup = seenCodesOf(
        BarcodeCapture(barcodes: const [Barcode(rawValue: _ean), Barcode(rawValue: ' '), Barcode(displayValue: _ean)]),
        preview,
        fit: BoxFit.contain);
    expect(dup, hasLength(1));
  });

  test('product expected: the whole label is taken at once (the EAN with both IMEIs), once', () {
    final s = ScanSession(expect: ScanExpect.product);
    final got = s.onFrame(seenCodesOf(frame(label), preview))!;
    expect(got.primary, _ean);
    expect(got.imeis, [imei1, imei2]);
    expect(s.choices, isEmpty);
    // the same label on the next frames: nothing new
    expect(s.onFrame(seenCodesOf(frame(label), preview)), isNull);
  });

  test('IMEI expected: IMEI 1 alone, then the label with IMEI 2 — the phone again, now with IMEI 2', () {
    var now = DateTime(2026, 12, 13, 10);
    final s = ScanSession(expect: ScanExpect.imei, debouncer: ScanDebouncer(clock: () => now));
    final first = s.onFrame(seenCodesOf(frame({imei1: label[imei1]!}), preview))!;
    expect(first.imeis, [imei1]);
    now = now.add(const Duration(milliseconds: 300));
    final both = s.onFrame(seenCodesOf(frame(label), preview))!;
    expect(both.primary, imei1);
    expect(both.imeis, [imei1, imei2]);
    expect(both.product, _ean);
    now = now.add(const Duration(milliseconds: 300));
    expect(s.onFrame(seenCodesOf(frame(label), preview)), isNull);
  });

  test('IMEI expected, the strip holds the EAN and the S/N: a hint, nothing taken', () {
    final s = ScanSession(expect: ScanExpect.imei);
    expect(s.onFrame(seenCodesOf(frame({_ean: label[_ean]!, _sn: label[_sn]!}), preview)), isNull);
    expect(s.hint, ScanHint.noImei);
  });

  test('two products\' EANs: outlined choices; a tap on an outline (or the list) takes that code', () {
    final s = ScanSession(expect: ScanExpect.product);
    final two = {_ean: const Rect.fromLTWH(100, 700, 400, 80), _ean2: const Rect.fromLTWH(600, 700, 400, 80)};
    expect(s.onFrame(seenCodesOf(frame(two), preview)), isNull);
    expect(s.hint, ScanHint.choose);
    expect([for (final c in s.choices) c.code], [_ean, _ean2]);
    // the second outline on the screen: x 300..500, y 350..390
    final tap = const Offset(400, 370);
    final hit = s.choices.firstWhere((c) => c.hit(tap));
    expect(hit.code, _ean2);
    // a finger just under a thin barcode still hits it
    expect(s.choices.first.hit(const Offset(150, 400)), isTrue);
    expect(s.choices.first.hit(const Offset(150, 480)), isFalse);
    final chosen = s.choose(hit.code);
    expect(chosen.primary, _ean2);
    expect(s.choices, isEmpty);
    expect(s.hint, ScanHint.none);
    // the chosen code does not come again at once; the other one is still a
    // choice while both are in view
    expect(s.onFrame(seenCodesOf(frame(two), preview)), isNull);
  });

  test('one code fitting among the choices is taken without a tap', () {
    final s = ScanSession(expect: ScanExpect.product);
    expect(s.onFrame(seenCodesOf(frame({_ean: label[_ean]!, _ean2: label[_sn]!}), preview)), isNull);
    expect(s.hint, ScanHint.choose);
    final got = s.onFrame(seenCodesOf(frame({_ean: label[_ean]!, _sn: label[_sn]!}), preview));
    expect(got?.primary, _ean);
    expect(s.hint, ScanHint.none);
  });

  test('a code the catalog knows becomes the product code on a later frame', () async {
    final asked = <String>[];
    final s = ScanSession(
        expect: ScanExpect.product,
        lookup: (code) async {
          asked.add(code);
          return code == 'PH-0042';
        });
    final codes = {'PH-0042': label[_ean]!, _sn: label[_sn]!};
    expect(s.onFrame(seenCodesOf(frame(codes), preview)), isNull);
    expect(s.hint, ScanHint.choose);
    await Future<void>.delayed(Duration.zero);
    final got = s.onFrame(seenCodesOf(frame(codes), preview));
    expect(got?.primary, 'PH-0042');
    expect(asked, unorderedEquals(['PH-0042', _sn]), reason: 'each code asked once');
  });

  // Audit 2026-12-13: the debouncer was not fed while a scan was handled or
  // while several codes were in view, so the same code fired again.
  test('a code still in view while its scan is handled (a slow answer, a question) is not taken again', () {
    var now = DateTime(2026, 12, 13, 10);
    final s = ScanSession(expect: ScanExpect.product, debouncer: ScanDebouncer(clock: () => now));
    final ean = seenCodesOf(frame({_ean: label[_ean]!}), preview);
    expect(s.onFrame(ean)?.primary, _ean);
    // the handler takes 3 s (a confirm dialog read): frames keep coming
    for (var i = 0; i < 10; i++) {
      now = now.add(const Duration(milliseconds: 300));
      s.onBusyFrame(ean);
    }
    now = now.add(const Duration(milliseconds: 300));
    expect(s.onFrame(ean), isNull, reason: 'never left the view');
    // out of view for the gap: a new scan (the same product again)
    now = now.add(const Duration(seconds: 2));
    expect(s.onFrame(ean)?.primary, _ean);
  });

  test('a code taken, then seen only among several codes, is not taken again when alone', () {
    var now = DateTime(2026, 12, 13, 10);
    final s = ScanSession(expect: ScanExpect.product, debouncer: ScanDebouncer(clock: () => now));
    final ean = seenCodesOf(frame({_ean: label[_ean]!}), preview);
    final two = seenCodesOf(frame({_ean: label[_ean]!, _ean2: label[_sn]!}), preview);
    expect(s.onFrame(ean)?.primary, _ean);
    for (var i = 0; i < 10; i++) {
      now = now.add(const Duration(milliseconds: 300));
      expect(s.onFrame(two), isNull);
      expect(s.hint, ScanHint.choose);
    }
    now = now.add(const Duration(milliseconds: 300));
    expect(s.onFrame(ean), isNull, reason: 'it stayed in view the whole time');
    // a code never taken is still new when it is alone
    final other = seenCodesOf(frame({_ean2: label[_sn]!}), preview);
    expect(s.onFrame(other)?.primary, _ean2);
  });

  test('one phone (the page closes on its code): a lone EAN or S/N is never taken — «point at the IMEI»', () {
    final s = ScanSession(expect: ScanExpect.imei, imeiOnly: true);
    expect(s.onFrame(seenCodesOf(frame({_ean: label[_ean]!}), preview)), isNull);
    expect(s.hint, ScanHint.noImei);
    expect(s.onFrame(seenCodesOf(frame({_sn: label[_sn]!}), preview)), isNull);
    expect(s.hint, ScanHint.noImei);
    final got = s.onFrame(seenCodesOf(frame({imei1: label[imei1]!}), preview));
    expect(got?.imeis, [imei1]);
    // a page that stays open (continuous) still takes the EAN (it explains it)
    final cont = ScanSession(expect: ScanExpect.imei);
    expect(cont.onFrame(seenCodesOf(frame({_ean: label[_ean]!}), preview))?.primary, _ean);
  });

  test('ScanDebouncer.refresh keeps handled codes only', () {
    var now = DateTime(2026, 12, 13, 10);
    final d = ScanDebouncer(clock: () => now);
    expect(d.accept('A'), isTrue);
    now = now.add(const Duration(seconds: 1));
    d.refresh(['A', 'B']);
    now = now.add(const Duration(seconds: 1));
    expect(d.accept('A'), isFalse, reason: 'refreshed 1 s ago');
    expect(d.accept('B'), isTrue, reason: 'never handled: still new');
  });

  // Review 2026-12-16: the box barcode read alone, then with its IMEIs, was
  // delivered twice as a new box (counted / added twice).
  test('the box barcode alone, then with its IMEIs: the second label completes the first, never a new box', () {
    var now = DateTime(2026, 12, 16, 10);
    final s = ScanSession(expect: ScanExpect.product, debouncer: ScanDebouncer(clock: () => now));
    final first = s.onFrame(seenCodesOf(frame({_ean: label[_ean]!}), preview))!;
    expect(first.completes, isFalse);
    expect(first.imeis, isEmpty);
    now = now.add(const Duration(milliseconds: 300));
    final more = s.onFrame(seenCodesOf(frame(label), preview))!;
    expect(more.primary, _ean);
    expect(more.imeis, [imei1, imei2]);
    expect(more.completes, isTrue);
    expect(more.repeatsPrimary, isTrue);
    expect(more.seenBefore, {_ean});
    now = now.add(const Duration(milliseconds: 300));
    expect(s.onFrame(seenCodesOf(frame(label), preview)), isNull);
    // IMEI first, then the whole label: the barcode is new, the IMEI not
    final t = ScanSession(expect: ScanExpect.product, debouncer: ScanDebouncer(clock: () => now));
    expect(t.onFrame(seenCodesOf(frame({imei1: label[imei1]!}), preview))?.primary, imei1);
    now = now.add(const Duration(milliseconds: 300));
    final whole = t.onFrame(seenCodesOf(frame(label), preview))!;
    expect(whole.primary, _ean);
    expect(whole.repeatsPrimary, isFalse);
    expect(whole.seenBefore, {imei1});
  });

  test('a product card\'s barcode: IMEIs alone in view are never taken — «point at the product barcode»', () {
    final s = ScanSession(expect: ScanExpect.barcode, imeiOnly: true);
    expect(s.onFrame(seenCodesOf(frame({imei1: label[imei1]!, imei2: label[imei2]!}), preview)), isNull);
    expect(s.hint, ScanHint.noProduct);
    expect(s.onFrame(seenCodesOf(frame(label), preview))?.primary, _ean);
  });
}
