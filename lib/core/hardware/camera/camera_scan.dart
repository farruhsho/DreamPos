import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../l10n/l10n.dart';
import '../../barcode/scan_label.dart';
import '../../design/design.dart';
import '../../money.dart';
import '../../platform/platform_info.dart';
import '../../providers.dart';
import '../../widgets/pickers.dart' show findByCode;
import '../../widgets/widgets.dart' show QtyField;
import '../web_scan.dart';
import 'device_channel.dart';
import 'scan_debouncer.dart';
import 'scan_session.dart';

export '../../barcode/scan_label.dart' show ScanExpect, ScanLabel;

/// Phone camera barcode scanning (mobile_scanner; Android, and phone
/// browsers in the web build: docs/MOBILE.md, docs/WEB.md).
///
/// Desktop tills keep their HID scanners: there [cameraScanSupportProvider] is
/// false and every camera button is hidden. Tests override both providers
/// (a fake [CameraScanner] feeds codes without a camera).

/// True where the camera scanner exists: Android, the iOS app (docs/IOS.md);
/// in a browser, a page with
/// camera access on a phone or where the browser decodes barcodes itself
/// (desktop tills keep their HID scanners). Overridable in tests.
final cameraScanSupportProvider = Provider<bool>((_) => kIsWeb
    ? WebScan.cameraPresent && (PlatformInfo.isPhoneBrowser || WebScan.hasBarcodeDetector)
    : Platform.isAndroid || Platform.isIOS);

/// Opens the scanner. Overridable in tests.
final cameraScannerProvider = Provider<CameraScanner>((_) => const MobileCameraScanner());

/// True when the catalog has a product with this code: with several codes
/// in view, a code that is not an EAN (an internal Code 128, a SKU) still
/// counts as a product code ([ScanSession]).
final scanCodeKnownProvider = Provider<Future<bool> Function(String code)>(
    (ref) => (code) async => await findByCode(ref.read(databaseProvider), code) != null);

/// What happened to a scanned code, shown on the scanner page.
enum ScanFeedbackKind { ok, unknown, error, info }

/// Result of handling one scanned code in continuous mode. The actions are
/// offered on the scanner page under the message: [onPlusOne] «+1»,
/// [onSetQty] «Кол-во…» (keypad), [onCreate] «Создать товар» (unknown code).
/// Each returns the feedback that replaces this one (null keeps it). The
/// [BuildContext] passed to [onCreate] is the scanner page's, so a page it
/// pushes opens above the camera.
@immutable
class ScanFeedback {
  const ScanFeedback(
    this.kind,
    this.message, {
    this.onPlusOne,
    this.onSetQty,
    this.qty,
    this.unit,
    this.onCreate,
  });

  const ScanFeedback.ok(String message,
      {Future<ScanFeedback?> Function()? onPlusOne,
      Future<ScanFeedback?> Function(double qty)? onSetQty,
      double? qty,
      String? unit})
      : this(ScanFeedbackKind.ok, message, onPlusOne: onPlusOne, onSetQty: onSetQty, qty: qty, unit: unit);

  const ScanFeedback.unknown(String message, {Future<ScanFeedback?> Function(BuildContext context)? onCreate})
      : this(ScanFeedbackKind.unknown, message, onCreate: onCreate);

  const ScanFeedback.error(String message) : this(ScanFeedbackKind.error, message);

  /// Nothing to say and nothing done: no signal, the last message stays
  /// (a label read again with more of it in view by a screen that takes
  /// only the code — see [ScanLabel.repeatsPrimary]).
  static const nothing = ScanFeedback(ScanFeedbackKind.info, '');

  final ScanFeedbackKind kind;
  final String message;
  final Future<ScanFeedback?> Function()? onPlusOne;
  final Future<ScanFeedback?> Function(double qty)? onSetQty;

  /// Current quantity of the line (prefills «Кол-во…»).
  final double? qty;

  /// Unit code of the line (`pcs`, `kg` …) for the keypad validation.
  final String? unit;
  final Future<ScanFeedback?> Function(BuildContext context)? onCreate;
}

/// Handles one accepted code in continuous mode.
typedef ScanHandler = Future<ScanFeedback> Function(String code);

/// [onCode] for a screen that takes only the code: a label that repeats a
/// code handled a moment ago (the box's barcode read again with its IMEIs
/// now in view) is the same box — nothing new.
Future<ScanFeedback> _onePrimary(ScanLabel label, ScanHandler onCode) =>
    label.repeatsPrimary ? Future.value(ScanFeedback.nothing) : onCode(label.primary);

/// Handles what was read at once in continuous mode: the code and the
/// rest of its label (a phone box: product code, IMEI 1, IMEI 2).
typedef LabelScanHandler = Future<ScanFeedback> Function(ScanLabel label);

/// Opens the camera scanner.
abstract class CameraScanner {
  const CameraScanner();

  /// Single mode: the first accepted code, or null when closed.
  Future<String?> scanOne(BuildContext context, {String? title});

  /// Continuous mode: every accepted code goes to [onCode]; completes when
  /// the scanner is closed.
  Future<void> scanMany(BuildContext context, {required ScanHandler onCode, String? title});

  /// Single mode for a screen that says what it [expect]s: with several
  /// codes in view the fitting one is taken, or the user taps one; the
  /// label carries the codes read with it. Null when closed. (A scanner
  /// without labels — a test fake — gives its single code.)
  Future<ScanLabel?> scanLabel(BuildContext context, {String? title, ScanExpect expect = ScanExpect.any}) async {
    final code = await scanOne(context, title: title);
    return code == null ? null : ScanLabel.single(code);
  }

  /// Continuous mode of [scanLabel].
  Future<void> scanLabels(BuildContext context,
          {required LabelScanHandler onLabel, String? title, ScanExpect expect = ScanExpect.any}) =>
      scanMany(context, title: title, onCode: (code) => onLabel(ScanLabel.single(code)));
}

/// The real scanner: a full-screen [CameraScanPage] on the root navigator.
class MobileCameraScanner extends CameraScanner {
  const MobileCameraScanner();

  @override
  Future<String?> scanOne(BuildContext context, {String? title}) async =>
      (await scanLabel(context, title: title))?.primary;

  @override
  Future<void> scanMany(BuildContext context, {required ScanHandler onCode, String? title}) =>
      scanLabels(context, title: title, onLabel: (label) => _onePrimary(label, onCode));

  @override
  Future<ScanLabel?> scanLabel(BuildContext context, {String? title, ScanExpect expect = ScanExpect.any}) =>
      Navigator.of(context, rootNavigator: true).push<ScanLabel>(
        MaterialPageRoute(fullscreenDialog: true, builder: (_) => CameraScanPage(title: title, expect: expect)),
      );

  @override
  Future<void> scanLabels(BuildContext context,
          {required LabelScanHandler onLabel, String? title, ScanExpect expect = ScanExpect.any}) =>
      Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute(
            fullscreenDialog: true, builder: (_) => CameraScanPage(title: title, onLabel: onLabel, expect: expect)),
      );
}

/// Barcode formats the scanner reads (retail EAN/UPC, Code 128 shipping
/// labels and IMEI / S/N on phone boxes, QR, GS1 DataMatrix marking codes).
const List<BarcodeFormat> kScanFormats = [
  BarcodeFormat.ean13,
  BarcodeFormat.ean8,
  BarcodeFormat.upcA,
  BarcodeFormat.upcE,
  BarcodeFormat.code128,
  BarcodeFormat.qrCode,
  BarcodeFormat.dataMatrix,
];

/// The camera's resolution where it can be chosen (Android): Full HD, so
/// the thin bars of an IMEI on a box label resolve; the analysis stays on
/// a throttled stream ([DetectionSpeed.normal], 150 ms).
const Size kScanResolution = Size(1920, 1080);

/// Zoom steps «1× / 2× / 3×» as the camera's linear zoom (0 = widest, 1 =
/// the most). Approximate: Android maps the linear value to the ratio
/// through the field of view, so 2× ≈ 0.57 and 3× ≈ 0.76 on a camera that
/// zooms up to 8×.
const List<(String, double)> kScanZoomSteps = [('1×', 0), ('2×', 0.57), ('3×', 0.76)];

/// Shapes of the scan window: the usual one, a large one (a whole label
/// held close), and a narrow strip that takes one line of a dense label.
enum ScanWindowMode { normal, large, strip }

/// The scan window on a page of [size] (below [topInset] of bars).
Rect scanWindowRect(Size size, ScanWindowMode mode, {double topInset = 0}) {
  final w = switch (mode) {
    ScanWindowMode.large => (size.width * 0.94).clamp(220.0, 560.0),
    _ => (size.width * 0.8).clamp(200.0, 420.0),
  };
  final h = switch (mode) {
    ScanWindowMode.normal => (w * 0.6).clamp(140.0, 240.0),
    ScanWindowMode.large => (w * 0.9).clamp(200.0, 380.0),
    ScanWindowMode.strip => 72.0,
  };
  final top = math.max(size.height * 0.36 - h / 2, topInset);
  return Rect.fromLTWH((size.width - w) / 2, top, w, h);
}

/// Full-screen camera scanner. Without [onLabel] it is single mode (pops
/// with the first accepted [ScanLabel]); with it, continuous mode (each
/// accepted label is handled, the result shown as a toast with «+1» /
/// «Кол-во…» / «Создать товар», «Готово» closes).
///
/// Only codes inside the scan window count. With several codes in the
/// window (a phone box label) the code the screen [expect]s is taken
/// ([pickScanCodes]); when several fit, they are outlined on the preview and
/// listed under the window («Выберите код») and the user taps one. A code
/// counts again only after it has been out of view for 1.5 s
/// ([ScanDebouncer]). Zoom: «1× / 2× / 3×», the slider or a pinch; a tap on
/// the preview focuses there; the window can be large or a narrow strip.
class CameraScanPage extends ConsumerStatefulWidget {
  const CameraScanPage({super.key, this.title, this.onLabel, this.expect = ScanExpect.any});
  final String? title;
  final LabelScanHandler? onLabel;
  final ScanExpect expect;

  @override
  ConsumerState<CameraScanPage> createState() => _CameraScanPageState();
}

class _CameraScanPageState extends ConsumerState<CameraScanPage> {
  final _controller = MobileScannerController(
    formats: kScanFormats,
    detectionSpeed: DetectionSpeed.normal,
    detectionTimeoutMs: 150,
    cameraResolution: kIsWeb ? null : kScanResolution,
  );
  final _debouncer = ScanDebouncer();
  late final ScanSession _session;
  final _history = <ScanFeedback>[];
  ScanFeedback? _last;
  bool _busy = false;
  ScanWindowMode _mode = ScanWindowMode.normal;

  /// Clears the choice once its codes have been out of view a while.
  Timer? _choiceTimer;

  /// Where the last tap focused (a ring for a moment).
  Offset? _focusAt;
  Timer? _focusTimer;
  double _pinchBase = 0;

  /// Completes when the running scan / action ends ([_busy] goes false), so
  /// a button action waits for it instead of being dropped.
  Completer<void>? _idle;

  /// A dialog or editor is open above the camera: detections are ignored
  /// (the controller is stopped too, but a capture may already be queued).
  bool _paused = false;

  void _setBusy(bool v) {
    _busy = v;
    if (v) {
      _idle ??= Completer<void>();
    } else {
      final c = _idle;
      _idle = null;
      if (c != null && !c.isCompleted) c.complete();
    }
  }

  int _accepted = 0;

  bool get _continuous => widget.onLabel != null;

  /// Web: the browser's barcode decoder (null while it is being chosen);
  /// [WebScanEngine.none] shows manual code entry instead of the camera.
  WebScanEngine? _engine;

  /// The preview's size (the whole page).
  Size _preview = Size.zero;

  @override
  void initState() {
    super.initState();
    _session = ScanSession(
      expect: widget.expect,
      debouncer: _debouncer,
      lookup: ref.read(scanCodeKnownProvider),
      // one phone (the page closes on it): only an IMEI is taken
      imeiOnly: !_continuous,
    );
    if (kIsWeb) {
      WebScan.prepare().then((e) {
        if (mounted) setState(() => _engine = e);
      });
    }
  }

  @override
  void dispose() {
    _choiceTimer?.cancel();
    _focusTimer?.cancel();
    unawaited(_controller.dispose());
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (!mounted) return;
    final seen = seenCodesOf(capture, _preview, orientation: _controller.value.deviceOrientation);
    if (_busy || _paused) {
      // the code being handled is still in view: not a new scan afterwards
      _session.onBusyFrame(seen);
      return;
    }
    final hadChoice = _session.choices.isNotEmpty || _session.hint != ScanHint.none;
    final label = _session.onFrame(seen);
    if (_session.hint != ScanHint.none) {
      if (!hadChoice) unawaited(HapticFeedback.selectionClick());
      _choiceTimer?.cancel();
      _choiceTimer = Timer(const Duration(seconds: 4), () {
        if (!mounted) return;
        setState(_session.clear);
      });
      setState(() {});
      return;
    }
    if (label == null) {
      if (hadChoice) setState(() {});
      return;
    }
    _choiceTimer?.cancel();
    if (hadChoice) setState(() {});
    await _accept(label);
  }

  /// The user tapped one of the codes on offer.
  Future<void> _choose(String code) async {
    if (_busy || _paused || !mounted) return;
    _choiceTimer?.cancel();
    final label = _session.choose(code);
    setState(() {});
    await _accept(label);
  }

  /// A typed code (web without a barcode decoder).
  Future<void> _manual(String raw) async {
    final code = raw.trim();
    if (code.isEmpty || _busy || _paused || !mounted) return;
    await _accept(ScanLabel.single(code));
  }

  Future<void> _accept(ScanLabel label) async {
    if (!_continuous) {
      _setBusy(true);
      await _signal(ScanFeedbackKind.ok);
      if (mounted) Navigator.of(context).pop(label);
      return;
    }
    _setBusy(true);
    ScanFeedback fb;
    try {
      fb = await widget.onLabel!(label);
    } catch (e) {
      fb = ScanFeedback.error('$e');
    }
    if (identical(fb, ScanFeedback.nothing)) {
      _setBusy(false);
      return;
    }
    _accepted++;
    await _signal(fb.kind);
    _show(fb);
    _setBusy(false);
  }

  /// ok: the beep and a firm buzz; info (nothing added yet — asked after
  /// the camera, «now the IMEI»…): a light tap without the beep, so it is
  /// never taken for an added item; a problem: a heavy buzz.
  Future<void> _signal(ScanFeedbackKind kind) async {
    if (kind == ScanFeedbackKind.ok) {
      unawaited(HapticFeedback.mediumImpact());
      unawaited(DeviceChannel.beep());
    } else if (kind == ScanFeedbackKind.info) {
      unawaited(HapticFeedback.lightImpact());
    } else {
      unawaited(HapticFeedback.heavyImpact());
    }
  }

  void _show(ScanFeedback? fb) {
    if (fb == null || !mounted) return;
    setState(() {
      _last = fb;
      _history.insert(0, fb);
      if (_history.length > 3) _history.removeLast();
    });
  }

  Future<void> _run(Future<ScanFeedback?> Function() action) async {
    // A scan being handled finishes first; the action then runs (never
    // silently dropped).
    while (_busy) {
      await _idle?.future;
      if (!mounted) return;
    }
    _setBusy(true);
    try {
      final fb = await action();
      if (fb != null) await _signal(fb.kind);
      _show(fb);
    } catch (e) {
      _show(ScanFeedback.error('$e'));
    } finally {
      _setBusy(false);
    }
  }

  /// «Создать товар»: the editor opens above the camera, which is stopped
  /// meanwhile (no scans behind the editor, less battery).
  Future<void> _create(ScanFeedback fb) async {
    await _pause();
    await _run(() => fb.onCreate!(context));
    await _resume();
  }

  /// The camera runs (not the web manual entry, not while choosing).
  bool get _cameraOn => !kIsWeb || (_engine != null && _engine != WebScanEngine.none);

  Future<void> _pause() async {
    _paused = true;
    if (!_cameraOn) return;
    try {
      await _controller.stop();
    } catch (_) {}
  }

  Future<void> _resume() async {
    if (!mounted) return;
    if (!_cameraOn) {
      _paused = false;
      return;
    }
    try {
      await _controller.start();
    } catch (_) {}
    // Whatever was in view while paused must not count as a new scan.
    _debouncer.holdAll();
    _paused = false;
  }

  // -------------------------------------------------------- zoom, focus

  /// Zoom and focus: the phone app (the browsers' cameras do not take them).
  bool get _optics => !kIsWeb;

  Future<void> _zoom(double v) async {
    if (!_optics) return;
    try {
      await _controller.setZoomScale(v.clamp(0.0, 1.0));
    } catch (_) {}
  }

  /// A tap on the preview: a code on offer is chosen; elsewhere the camera
  /// focuses there.
  Future<void> _onTap(Offset at) async {
    for (final s in _session.choices) {
      if (s.hit(at)) return _choose(s.code);
    }
    if (!_optics || _preview.isEmpty) return;
    setState(() => _focusAt = at);
    _focusTimer?.cancel();
    _focusTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) setState(() => _focusAt = null);
    });
    try {
      await _controller.setFocusPoint(Offset(at.dx / _preview.width, at.dy / _preview.height));
    } catch (_) {}
  }

  void _nextMode() => setState(() => _mode = ScanWindowMode.values[(_mode.index + 1) % ScanWindowMode.values.length]);

  Future<void> _askQty(ScanFeedback fb) async {
    final l = context.l10n;
    final ctl = TextEditingController(text: fb.qty == null ? '' : Qty.format(fb.qty!));
    // No scans behind the keypad (they would add lines unseen).
    await _pause();
    if (!mounted) return;
    final q = await showDialog<double>(
      context: context,
      barrierColor: context.dd.colors.scrim,
      builder: (c) {
        void submit() {
          final v = QtyField.parse(ctl.text);
          if (v != null && v > 0) Navigator.pop(c, v);
        }

        return AlertDialog(
          insetPadding: const EdgeInsets.all(DdSpace.s16),
          title: Text(l.coreScanQtyTitle),
          content: DdTextField(
            controller: ctl,
            autofocus: true,
            numeric: true,
            label: l.commonQty,
            suffixText: fb.unit == null ? null : Qty.unitLabel(fb.unit!, l),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(l.commonCancel)),
            FilledButton(onPressed: submit, child: Text(l.commonApply)),
          ],
        );
      },
    );
    ctl.dispose();
    if (q != null && fb.onSetQty != null) await _run(() => fb.onSetQty!(q));
    await _resume();
  }

  String _hintText(AppLocalizations l) => switch (_session.hint) {
        ScanHint.choose => l.coreScanChoose,
        ScanHint.noImei => l.coreScanNoImei,
        ScanHint.noProduct => l.coreScanNoProduct,
        ScanHint.none => switch (widget.expect) {
            ScanExpect.product || ScanExpect.barcode => l.coreScanHintProduct,
            ScanExpect.imei => l.coreScanHintImei,
            ScanExpect.any => l.coreScanHint,
          },
      };

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    _preview = size;
    final window = scanWindowRect(size, _mode, topInset: pad.top + 120);
    final waiting = kIsWeb && _engine == null;
    final manual = kIsWeb && _engine == WebScanEngine.none;
    final camera = !waiting && !manual;
    final choices = _session.choices;
    final warn = _session.hint != ScanHint.none;
    return Scaffold(
      // The keyboard must not shrink the preview under a scan window
      // computed from the full screen.
      resizeToAvoidBottomInset: false,
      backgroundColor: c.surfaceInverse,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (waiting) Center(child: CircularProgressIndicator(color: c.textOnInverse)),
          if (camera)
            MobileScanner(
              controller: _controller,
              scanWindow: window,
              onDetect: _onDetect,
              errorBuilder: (context, error) => _ScanError(
                error: error,
                onRetry: () => _controller.start(),
              ),
            ),
          if (camera)
            GestureDetector(
              key: const ValueKey('scan-preview'),
              behavior: HitTestBehavior.translucent,
              onTapUp: (d) => _onTap(d.localPosition),
              onScaleStart: (_) => _pinchBase = _controller.value.zoomScale,
              onScaleUpdate: (d) {
                if (d.pointerCount < 2) return;
                unawaited(_zoom(_pinchBase + (d.scale - 1) * 0.5));
              },
            ),
          if (camera) IgnorePointer(child: CustomPaint(painter: _WindowPainter(window, c.scrim, c.textOnInverse))),
          if (camera && choices.isNotEmpty)
            IgnorePointer(
              child: CustomPaint(
                painter: _ChoicePainter([for (final s in choices) s.polygon], c.warning, c.onWarning, t.label),
              ),
            ),
          if (camera && _focusAt != null)
            IgnorePointer(child: CustomPaint(painter: _FocusPainter(_focusAt!, c.textOnInverse))),
          if (camera && _optics)
            Positioned(
              left: 0,
              right: 0,
              top: window.top - 52,
              child: _OpticsBar(controller: _controller, mode: _mode, onMode: _nextMode, onZoom: _zoom),
            ),
          if (camera && _optics)
            Positioned(
              left: window.left,
              width: window.width,
              top: window.bottom + DdSpace.s4,
              child: _ZoomSlider(controller: _controller, onZoom: _zoom),
            ),
          if (camera)
            Positioned(
              left: DdSpace.s16,
              right: DdSpace.s16,
              top: window.bottom + (_optics ? 48 : DdSpace.s12),
              child: Text(
                _hintText(l),
                key: const ValueKey('scan-hint'),
                textAlign: TextAlign.center,
                style: t.bodyStrong.copyWith(color: warn ? c.warning : c.textOnInverse),
              ),
            ),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _TopBar(
                  title: widget.title ?? l.coreScanTitle,
                  controller: camera ? _controller : null,
                  onClose: () => Navigator.of(context).pop(),
                ),
                if (manual) _ManualEntry(onCode: _manual),
                const Spacer(),
                if (_continuous)
                  _BottomPanel(
                    last: _last,
                    history: _history,
                    accepted: _accepted,
                    onPlusOne: _last?.onPlusOne == null ? null : () => _run(_last!.onPlusOne!),
                    onSetQty: _last?.onSetQty == null ? null : () => _askQty(_last!),
                    onCreate: _last?.onCreate == null ? null : () => _create(_last!),
                    onDone: () => Navigator.of(context).pop(),
                  ),
              ],
            ),
          ),
          if (camera && choices.isNotEmpty)
            Positioned(
              left: DdSpace.s12,
              right: DdSpace.s12,
              top: window.bottom + (_optics ? 76 : 40),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: ScanChoicePanel(
                    codes: [for (final s in choices) s.code],
                    known: _session.known,
                    onPick: _choose,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The label of a code kind on the choice list.
String scanCodeKindLabel(ScanCodeKind k, AppLocalizations l) => switch (k) {
      ScanCodeKind.product => l.coreScanKindProduct,
      ScanCodeKind.imei => l.coreScanKindImei,
      ScanCodeKind.serial => l.coreScanKindSerial,
      ScanCodeKind.other => l.coreScanKindOther,
    };

/// «Выберите код»: the codes on offer, numbered as on the preview; a tap
/// takes one.
class ScanChoicePanel extends StatelessWidget {
  const ScanChoicePanel({super.key, required this.codes, required this.onPick, this.known = const {}});
  final List<String> codes;
  final ValueChanged<String> onPick;

  /// Codes the catalog knows (shown as «Товар»).
  final Set<String> known;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    return Container(
      key: const ValueKey('scan-choices'),
      padding: const EdgeInsets.all(DdSpace.s8),
      decoration: BoxDecoration(color: c.surface, borderRadius: DdRadius.borderLg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(DdSpace.s8, DdSpace.s4, DdSpace.s8, DdSpace.s4),
            child: Text(l.coreScanChooseTitle, style: t.label.copyWith(color: c.textSecondary)),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 4 * 52.0),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                for (final (i, code) in codes.indexed)
                  InkWell(
                    key: ValueKey('scan-choice-$i'),
                    borderRadius: DdRadius.borderMd,
                    onTap: () => onPick(code),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: DdSizesTokens.touchMin),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s4),
                        child: Row(children: [
                          Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: c.warning, shape: BoxShape.circle),
                            child: Text('${i + 1}', style: t.label.copyWith(color: c.onWarning)),
                          ),
                          const SizedBox(width: DdSpace.s8),
                          SizedBox(
                            width: 64,
                            child: Text(
                              scanCodeKindLabel(classifyScanCode(code, known: known.contains(code)), l),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.bodySm.copyWith(color: c.textSecondary),
                            ),
                          ),
                          Expanded(
                            child: Text(code,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: t.mono.copyWith(color: c.textPrimary)),
                          ),
                          DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconSm, color: c.textTertiary),
                        ]),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Zoom steps and the window shape, above the scan window.
class _OpticsBar extends StatelessWidget {
  const _OpticsBar({required this.controller, required this.mode, required this.onMode, required this.onZoom});
  final MobileScannerController controller;
  final ScanWindowMode mode;
  final VoidCallback onMode;
  final ValueChanged<double> onZoom;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final (icon, tip) = switch (mode) {
      ScanWindowMode.normal => (DdIcons.scan, l.coreScanWindowNormal),
      ScanWindowMode.large => (DdIcons.maximize, l.coreScanWindowLarge),
      ScanWindowMode.strip => (DdIcons.minimize, l.coreScanWindowStrip),
    };
    return ValueListenableBuilder<MobileScannerState>(
      valueListenable: controller,
      builder: (context, s, _) {
        if (!s.isInitialized || !s.isRunning) return const SizedBox.shrink();
        final z = s.zoomScale;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final (label, v) in kScanZoomSteps) ...[
              _Chip(
                key: ValueKey('scan-zoom-$label'),
                label: label,
                on: (z - v).abs() < 0.04,
                onTap: () => onZoom(v),
                style: t.label,
                colors: c,
              ),
              const SizedBox(width: DdSpace.s8),
            ],
            const SizedBox(width: DdSpace.s8),
            IconButton(
              key: const ValueKey('scan-window-mode'),
              tooltip: tip,
              onPressed: onMode,
              style: IconButton.styleFrom(
                minimumSize: const Size(DdSizesTokens.touchMin, DdSizesTokens.touchMin),
                backgroundColor: c.scrim,
              ),
              icon: DdIcon(icon, size: DdSizesTokens.iconMd, color: c.textOnInverse),
            ),
          ],
        );
      },
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(
      {super.key, required this.label, required this.on, required this.onTap, required this.style, required this.colors});
  final String label;
  final bool on;
  final VoidCallback onTap;
  final TextStyle style;
  final DdColors colors;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: on,
        child: InkResponse(
          onTap: onTap,
          radius: 28,
          child: Container(
            width: DdSizesTokens.touchMin,
            height: DdSizesTokens.touchMin,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? colors.warning : colors.scrim, shape: BoxShape.circle),
            child: Text(label, style: style.copyWith(color: on ? colors.onWarning : colors.textOnInverse)),
          ),
        ),
      );
}

/// The zoom slider under the scan window.
class _ZoomSlider extends StatelessWidget {
  const _ZoomSlider({required this.controller, required this.onZoom});
  final MobileScannerController controller;
  final ValueChanged<double> onZoom;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return ValueListenableBuilder<MobileScannerState>(
      valueListenable: controller,
      builder: (context, s, _) {
        if (!s.isInitialized || !s.isRunning) return const SizedBox.shrink();
        return Row(children: [
          DdIcon(DdIcons.zoomIn, size: DdSizesTokens.iconSm, color: c.textOnInverse),
          Expanded(
            child: Slider(
              key: const ValueKey('scan-zoom-slider'),
              value: s.zoomScale.clamp(0.0, 1.0),
              onChanged: onZoom,
              label: context.l10n.coreScanZoom,
              activeColor: c.warning,
              inactiveColor: c.textTertiary,
            ),
          ),
        ]);
      },
    );
  }
}

/// Outlines and numbers the codes on offer on the preview.
class _ChoicePainter extends CustomPainter {
  _ChoicePainter(this.polygons, this.color, this.onColor, this.style);
  final List<List<Offset>> polygons;
  final Color color;
  final Color onColor;
  final TextStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    for (final (i, poly) in polygons.indexed) {
      if (poly.length < 3) continue;
      final path = Path()..addPolygon(poly, true);
      // outline only: a fill would cover the bars the camera still reads
      canvas.drawPath(path, stroke);
      var anchor = poly.first;
      for (final p in poly) {
        if (p.dy < anchor.dy || (p.dy == anchor.dy && p.dx < anchor.dx)) anchor = p;
      }
      final tp = TextPainter(
        text: TextSpan(text: '${i + 1}', style: style.copyWith(color: onColor)),
        textDirection: TextDirection.ltr,
      )..layout();
      final center = anchor + const Offset(0, -12);
      canvas.drawCircle(center, 11, Paint()..color = color);
      tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(_ChoicePainter old) => true;
}

/// A ring where the camera was asked to focus.
class _FocusPainter extends CustomPainter {
  _FocusPainter(this.at, this.color);
  final Offset at;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawCircle(
        at,
        28,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );

  @override
  bool shouldRepaint(_FocusPainter old) => old.at != at || old.color != color;
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.controller, required this.onClose});
  final String title;

  /// Null without a camera (web manual entry): no torch / switch buttons.
  final MobileScannerController? controller;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    Widget btn(DdIconData icon, String tip, VoidCallback? onTap, {bool on = false}) => IconButton(
          tooltip: tip,
          onPressed: onTap,
          style: IconButton.styleFrom(
            minimumSize: const Size(DdSizesTokens.touchMin, DdSizesTokens.touchMin),
            backgroundColor: on ? c.warning : c.scrim,
          ),
          icon: DdIcon(icon, size: DdSizesTokens.iconMd, color: on ? c.onWarning : c.textOnInverse),
        );
    return Padding(
      padding: const EdgeInsets.all(DdSpace.s8),
      child: Row(
        children: [
          btn(DdIcons.x, l.commonClose, onClose),
          const SizedBox(width: DdSpace.s8),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.heading3.copyWith(color: c.textOnInverse),
            ),
          ),
          if (controller case final controller?)
            ValueListenableBuilder<MobileScannerState>(
              valueListenable: controller,
              builder: (context, s, _) {
                final torch = s.torchState;
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (torch != TorchState.unavailable)
                      btn(DdIcons.flashlight, l.coreScanTorch, () => controller.toggleTorch(),
                          on: torch == TorchState.on),
                    if ((s.availableCameras ?? 2) > 1) ...[
                      const SizedBox(width: DdSpace.s8),
                      btn(DdIcons.refresh, l.coreScanSwitchCamera, () => controller.switchCamera()),
                    ],
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _BottomPanel extends StatelessWidget {
  const _BottomPanel({
    required this.last,
    required this.history,
    required this.accepted,
    required this.onPlusOne,
    required this.onSetQty,
    required this.onCreate,
    required this.onDone,
  });
  final ScanFeedback? last;
  final List<ScanFeedback> history;
  final int accepted;
  final VoidCallback? onPlusOne;
  final VoidCallback? onSetQty;
  final VoidCallback? onCreate;
  final VoidCallback onDone;

  static DdTone toneOf(ScanFeedbackKind k) => switch (k) {
        ScanFeedbackKind.ok => DdTone.success,
        ScanFeedbackKind.unknown => DdTone.warning,
        ScanFeedbackKind.error => DdTone.danger,
        ScanFeedbackKind.info => DdTone.info,
      };

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    return Container(
      margin: const EdgeInsets.all(DdSpace.s12),
      padding: const EdgeInsets.all(DdSpace.s12),
      decoration: BoxDecoration(color: c.surface, borderRadius: DdRadius.borderLg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, fb) in history.indexed)
            Container(
              key: ValueKey('scan-toast-$i'),
              margin: const EdgeInsets.only(bottom: DdSpace.s8),
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s8),
              decoration: BoxDecoration(
                color: toneOf(fb.kind).colors(c).subtle,
                border: Border.all(color: toneOf(fb.kind).colors(c).border),
                borderRadius: DdRadius.borderMd,
              ),
              child: Text(
                fb.message,
                maxLines: i == 0 ? 3 : 1,
                overflow: TextOverflow.ellipsis,
                style: (i == 0 ? t.bodyStrong : t.bodySm).copyWith(color: toneOf(fb.kind).colors(c).text),
              ),
            ),
          if (history.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: DdSpace.s8),
              child: Text(l.coreScanWaiting, style: t.body.copyWith(color: c.textSecondary)),
            ),
          Wrap(
            spacing: DdSpace.s8,
            runSpacing: DdSpace.s8,
            alignment: WrapAlignment.end,
            children: [
              if (onCreate != null)
                OutlinedButton.icon(
                  onPressed: onCreate,
                  icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
                  label: Text(l.coreScanCreateProduct),
                ),
              if (onPlusOne != null) OutlinedButton(onPressed: onPlusOne, child: Text(l.coreScanPlusOne)),
              if (onSetQty != null) OutlinedButton(onPressed: onSetQty, child: Text(l.coreScanSetQty)),
              FilledButton(
                onPressed: onDone,
                child: Text(accepted == 0 ? l.commonClose : l.coreScanDoneCount('$accepted')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Darkens everything but the scan window and outlines it.
class _WindowPainter extends CustomPainter {
  _WindowPainter(this.window, this.scrim, this.frame);
  final Rect window;
  final Color scrim;
  final Color frame;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(window, const Radius.circular(DdRadius.lg));
    final path = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(r)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, Paint()..color = scrim);
    canvas.drawRRect(
      r,
      Paint()
        ..color = frame
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_WindowPainter old) => old.window != window || old.scrim != scrim || old.frame != frame;
}

/// Camera could not start: permission denied (retry / app settings) or no
/// camera.
class _ScanError extends StatelessWidget {
  const _ScanError({required this.error, required this.onRetry});
  final MobileScannerException error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
    return ColoredBox(
      color: context.dd.colors.surface,
      child: SafeArea(
        child: Center(
          child: DdEmptyState(
            kind: DdEmptyKind.error,
            title: denied ? l.coreScanNoPermissionTitle : l.coreScanUnavailableTitle,
            message: denied ? l.coreScanNoPermissionMessage : l.coreScanUnavailableMessage,
            actionLabel: l.commonRetry,
            onAction: onRetry,
            secondaryActionLabel: denied ? (kIsWeb ? l.webCameraHelp : l.coreScanOpenSettings) : null,
            onSecondaryAction: denied
                ? () => kIsWeb ? showWebCameraHelp(context) : DeviceChannel.openAppSettings()
                : null,
          ),
        ),
      ),
    );
  }
}

/// Web: how to allow the camera in this browser (there is no app settings
/// page to open).
Future<void> showWebCameraHelp(BuildContext context) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(c.l10n.webCameraHelpTitle),
        content: Text(PlatformInfo.isIosBrowser ? c.l10n.webCameraHelpIos : c.l10n.webCameraHelpOther),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(c.l10n.commonClose))],
      ),
    );

/// Web without a barcode decoder: why the camera is not used, and a field
/// for the code (Enter or the button sends it like a scanned code).
class _ManualEntry extends StatefulWidget {
  const _ManualEntry({required this.onCode});
  final Future<void> Function(String code) onCode;

  @override
  State<_ManualEntry> createState() => _ManualEntryState();
}

class _ManualEntryState extends State<_ManualEntry> {
  final _ctl = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _ctl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _ctl.text;
    _ctl.clear();
    await widget.onCode(code);
    if (mounted) _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    return Container(
      key: const ValueKey('scan-manual'),
      margin: const EdgeInsets.all(DdSpace.s12),
      padding: const EdgeInsets.all(DdSpace.s12),
      decoration: BoxDecoration(color: c.surface, borderRadius: DdRadius.borderLg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.webScanNoDecoder, style: t.body.copyWith(color: c.textSecondary)),
          const SizedBox(height: DdSpace.s12),
          Row(
            children: [
              Expanded(
                child: DdTextField(
                  key: const ValueKey('scan-manual-field'),
                  controller: _ctl,
                  focusNode: _focus,
                  autofocus: true,
                  label: l.commonBarcode,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                ),
              ),
              const SizedBox(width: DdSpace.s8),
              FilledButton(onPressed: _submit, child: Text(l.webScanManualApply)),
            ],
          ),
        ],
      ),
    );
  }
}


/// Camera button next to a barcode field: hidden where there is no camera
/// scanner ([cameraScanSupportProvider]). Exactly one of: [onScan] keeps the
/// camera open and sends every code to it (continuous); [onCode] gets one
/// code (single); [onScanLabel] / [onLabel] the same with the codes read
/// with it (a phone box label); [onPressed] opens the scanner itself (e.g.
/// to act after it closes). [expect] says which code of a label is wanted.
class CameraScanButton extends ConsumerWidget {
  const CameraScanButton({
    super.key,
    this.onCode,
    this.onScan,
    this.onLabel,
    this.onScanLabel,
    this.onPressed,
    this.title,
    this.outlined = true,
    this.expect = ScanExpect.any,
  }) : assert(
          (onCode != null ? 1 : 0) +
                  (onScan != null ? 1 : 0) +
                  (onLabel != null ? 1 : 0) +
                  (onScanLabel != null ? 1 : 0) +
                  (onPressed != null ? 1 : 0) ==
              1,
          'exactly one of onCode / onScan / onLabel / onScanLabel / onPressed',
        );

  /// Single mode: the scanned code.
  final ValueChanged<String>? onCode;

  /// Continuous mode.
  final ScanHandler? onScan;

  /// Single mode: the code and its label.
  final ValueChanged<ScanLabel>? onLabel;

  /// Continuous mode with labels.
  final LabelScanHandler? onScanLabel;

  /// Opens the scanner itself.
  final VoidCallback? onPressed;
  final String? title;

  /// Outlined 48 px square (next to a field); false: plain icon button
  /// (inside a field as its suffix).
  final bool outlined;
  final ScanExpect expect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(cameraScanSupportProvider)) return const SizedBox.shrink();
    final l = context.l10n;
    final c = context.dd.colors;
    Future<void> open() async {
      if (onPressed != null) return onPressed!();
      final scanner = ref.read(cameraScannerProvider);
      if (onScan != null || onScanLabel != null) {
        await scanner.scanLabels(context,
            title: title, expect: expect, onLabel: onScanLabel ?? (label) => _onePrimary(label, onScan!));
      } else {
        final label = await scanner.scanLabel(context, title: title, expect: expect);
        if (label == null) return;
        if (onLabel != null) {
          onLabel!(label);
        } else {
          onCode!(label.primary);
        }
      }
    }

    if (!outlined) {
      return IconButton(
        key: const ValueKey('camera-scan'),
        tooltip: l.coreScanWithCamera,
        onPressed: open,
        icon: DdIcon(DdIcons.camera, size: DdSizesTokens.iconSm, color: c.textSecondary),
      );
    }
    return IconButton.outlined(
      key: const ValueKey('camera-scan'),
      tooltip: l.coreScanWithCamera,
      onPressed: open,
      icon: const DdIcon(DdIcons.camera),
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderMd),
        side: BorderSide(color: c.borderDefault),
      ),
    );
  }
}
