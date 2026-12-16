import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/painting.dart' show BoxFit;
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:mobile_scanner/mobile_scanner.dart' show BarcodeCapture, ScanWindowUtils;

import '../../barcode/scan_label.dart';
import 'scan_debouncer.dart';

/// One code of a camera frame: its text and where it is on the preview
/// ([polygon] in the preview widget's coordinates; empty when the camera
/// gave no corners — the web decoders without positions).
class SeenCode {
  const SeenCode(this.code, [this.polygon = const []]);
  final String code;
  final List<Offset> polygon;

  /// The box around [polygon] (null without corners).
  Rect? get bounds {
    if (polygon.length < 3) return null;
    var l = polygon.first.dx, r = l, t = polygon.first.dy, b = t;
    for (final p in polygon) {
      if (p.dx < l) l = p.dx;
      if (p.dx > r) r = p.dx;
      if (p.dy < t) t = p.dy;
      if (p.dy > b) b = p.dy;
    }
    return Rect.fromLTRB(l, t, r, b);
  }

  /// True when [p] is on this code (its box, widened by [slop] for a
  /// finger on a thin barcode).
  bool hit(Offset p, {double slop = 16}) => bounds?.inflate(slop).contains(p) ?? false;

  @override
  String toString() => 'SeenCode($code)';
}

/// The codes of [capture], each once, with their outlines mapped onto a
/// preview of [preview] size shown with [fit] (as `MobileScanner` paints
/// it; the camera's corners are in its own image coordinates).
List<SeenCode> seenCodesOf(BarcodeCapture capture, Size preview,
    {BoxFit fit = BoxFit.cover, DeviceOrientation orientation = DeviceOrientation.portraitUp}) {
  final out = <SeenCode>[];
  final landscape = orientation == DeviceOrientation.landscapeLeft || orientation == DeviceOrientation.landscapeRight;
  final camera = landscape ? capture.size.flipped : capture.size;
  final mapCorners = !camera.isEmpty && !preview.isEmpty;
  final ratios = mapCorners
      ? ScanWindowUtils.calculateBoxFitRatio(boxFit: fit, cameraPreviewSize: camera, size: preview)
      : (widthRatio: 1.0, heightRatio: 1.0);
  final padX = (camera.width * ratios.widthRatio - preview.width) / 2;
  final padY = (camera.height * ratios.heightRatio - preview.height) / 2;
  for (final b in capture.barcodes) {
    final code = (b.rawValue ?? b.displayValue ?? '').trim();
    if (code.isEmpty || out.any((x) => x.code == code)) continue;
    final poly = mapCorners && b.corners.length >= 4
        ? [for (final o in b.corners) Offset(o.dx * ratios.widthRatio - padX, o.dy * ratios.heightRatio - padY)]
        : const <Offset>[];
    out.add(SeenCode(code, poly));
  }
  return out;
}

/// What the scanner page shows under the window besides the default hint.
enum ScanHint { none, choose, noImei, noProduct }

/// The decisions of one scanner page, frame by frame (no widgets: tests
/// drive it with synthetic frames). Codes the catalog may know are asked
/// once each through [lookup] (in the background; the next frame uses the
/// answer).
class ScanSession {
  ScanSession({required this.expect, ScanDebouncer? debouncer, this.lookup, this.imeiOnly = false})
      : debouncer = debouncer ?? ScanDebouncer();

  final ScanExpect expect;

  /// [ScanExpect.imei] for a page that closes on the code it takes (one
  /// phone): a code without an IMEI is never taken — the page keeps
  /// saying «point at the IMEI» instead of closing on the box's barcode or
  /// S/N.
  final bool imeiOnly;
  final ScanDebouncer debouncer;

  /// True when the catalog has a product with this code.
  final Future<bool> Function(String code)? lookup;

  final Map<String, bool> _known = {};
  final Set<String> _asking = {};

  /// Codes the user may tap (with their outlines, as last seen).
  List<SeenCode> choices = const [];

  /// Every code of the last frame with codes.
  List<SeenCode> lastSeen = const [];
  ScanHint hint = ScanHint.none;

  Set<String> get known => {for (final e in _known.entries) if (e.value) e.key};

  /// Called when a catalog answer arrived (the page re-reads nothing: the
  /// next frame decides with it).
  void Function()? onKnown;

  /// One frame. Returns the label to handle now, or null (nothing new, or
  /// a choice / hint to show — see [choices], [hint]).
  ScanLabel? onFrame(List<SeenCode> seen) {
    if (seen.isEmpty) return null;
    lastSeen = seen;
    final codes = [for (final s in seen) s.code];
    // codes handled before and still in view stay «seen» while this frame
    // takes nothing (a choice, a hint)
    void keep() => debouncer.refresh(codes);
    if (expect == ScanExpect.product && codes.length > 1) _ask(codes);
    final pick = pickScanCodes(codes, expect, known: known);
    switch (pick) {
      case ScanPickNone():
        return null;
      case ScanPickNoImei():
        keep();
        choices = const [];
        hint = ScanHint.noImei;
        return null;
      case ScanPickNoProduct():
        keep();
        choices = const [];
        hint = ScanHint.noProduct;
        return null;
      case ScanPickChoose(:final codes):
        keep();
        choices = [for (final c in codes) seen.firstWhere((s) => s.code == c)];
        hint = ScanHint.choose;
        return null;
      case ScanPickOne(:final label) when imeiOnly && expect == ScanExpect.imei && label.imeis.isEmpty:
        keep();
        choices = const [];
        hint = ScanHint.noImei;
        return null;
      case ScanPickOne(:final label):
        // new when any code that matters (the code, the phone's IMEIs) is
        // new: IMEI 2 coming into view after IMEI 1 completes the phone.
        // Codes handled a moment ago come with it as [ScanLabel.seenBefore]:
        // the box's barcode read alone and then with its IMEIs is one box,
        // not two.
        final relevant = {label.primary, ...label.imeis};
        final before = <String>{};
        for (final c in relevant) {
          if (!debouncer.accept(c)) before.add(c);
        }
        if (before.length == relevant.length) return null;
        choices = const [];
        hint = ScanHint.none;
        return before.isEmpty ? label : label.completing(before);
    }
  }

  /// A frame that arrived while the page was busy (a scan being handled, a
  /// dialog above the camera): nothing is taken, but codes already handled
  /// and still in view stay «seen», so a slow answer or a question read for
  /// a while never counts the same code again.
  void onBusyFrame(List<SeenCode> seen) => debouncer.refresh([for (final s in seen) s.code]);

  /// The user tapped [code] (a highlight or the list).
  ScanLabel choose(String code) {
    final label = chosenScanLabel(code, [for (final s in lastSeen) s.code], known: known);
    for (final c in {label.primary, ...label.imeis}) {
      debouncer.accept(c);
    }
    clear();
    return label;
  }

  /// Forgets the choice and the hint (they went out of view).
  void clear() {
    choices = const [];
    hint = ScanHint.none;
  }

  void _ask(List<String> codes) {
    final look = lookup;
    if (look == null) return;
    for (final c in codes) {
      if (_known.containsKey(c) || _asking.contains(c)) continue;
      final kind = classifyScanCode(c);
      if (kind == ScanCodeKind.imei || kind == ScanCodeKind.product) continue;
      _asking.add(c);
      look(c).then((v) {
        _known[c] = v;
        _asking.remove(c);
        if (v) onKnown?.call();
      }, onError: (Object _) {
        _known[c] = false;
        _asking.remove(c);
      });
    }
  }
}
