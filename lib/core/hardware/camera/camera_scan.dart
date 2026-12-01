import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../l10n/l10n.dart';
import '../../design/design.dart';
import '../../money.dart';
import '../../platform/platform_info.dart';
import '../../widgets/widgets.dart' show QtyField;
import '../web_scan.dart';
import 'device_channel.dart';
import 'scan_debouncer.dart';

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

/// Opens the camera scanner.
abstract class CameraScanner {
  const CameraScanner();

  /// Single mode: the first accepted code, or null when closed.
  Future<String?> scanOne(BuildContext context, {String? title});

  /// Continuous mode: every accepted code goes to [onCode]; completes when
  /// the scanner is closed.
  Future<void> scanMany(BuildContext context, {required ScanHandler onCode, String? title});
}

/// The real scanner: a full-screen [CameraScanPage] on the root navigator.
class MobileCameraScanner extends CameraScanner {
  const MobileCameraScanner();

  @override
  Future<String?> scanOne(BuildContext context, {String? title}) =>
      Navigator.of(context, rootNavigator: true).push<String>(
        MaterialPageRoute(fullscreenDialog: true, builder: (_) => CameraScanPage(title: title)),
      );

  @override
  Future<void> scanMany(BuildContext context, {required ScanHandler onCode, String? title}) =>
      Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute(fullscreenDialog: true, builder: (_) => CameraScanPage(title: title, onCode: onCode)),
      );
}

/// Barcode formats the scanner reads (retail EAN/UPC, Code 128 shipping
/// labels, QR, GS1 DataMatrix marking codes).
const List<BarcodeFormat> kScanFormats = [
  BarcodeFormat.ean13,
  BarcodeFormat.ean8,
  BarcodeFormat.upcA,
  BarcodeFormat.upcE,
  BarcodeFormat.code128,
  BarcodeFormat.qrCode,
  BarcodeFormat.dataMatrix,
];

/// Full-screen camera scanner. Without [onCode] it is single mode (pops with
/// the first accepted code); with it, continuous mode (each accepted code is
/// handled, the result shown as a toast with «+1» / «Кол-во…» / «Создать
/// товар», «Готово» closes).
///
/// Only codes inside the scan window count; with several codes in the
/// window nothing is accepted («наведите на один штрихкод»). A code counts
/// again only after it has been out of view for 1.5 s ([ScanDebouncer]).
class CameraScanPage extends StatefulWidget {
  const CameraScanPage({super.key, this.title, this.onCode});
  final String? title;
  final ScanHandler? onCode;

  @override
  State<CameraScanPage> createState() => _CameraScanPageState();
}

class _CameraScanPageState extends State<CameraScanPage> {
  final _controller = MobileScannerController(
    formats: kScanFormats,
    detectionSpeed: DetectionSpeed.normal,
    detectionTimeoutMs: 150,
  );
  final _debouncer = ScanDebouncer();
  final _history = <ScanFeedback>[];
  ScanFeedback? _last;
  bool _busy = false;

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
  bool _several = false;
  int _accepted = 0;

  bool get _continuous => widget.onCode != null;

  /// Web: the browser's barcode decoder (null while it is being chosen);
  /// [WebScanEngine.none] shows manual code entry instead of the camera.
  WebScanEngine? _engine;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      WebScan.prepare().then((e) {
        if (mounted) setState(() => _engine = e);
      });
    }
  }

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy || _paused || !mounted) return;
    final codes = <String>{
      for (final b in capture.barcodes)
        if ((b.rawValue ?? b.displayValue ?? '').trim().isNotEmpty) (b.rawValue ?? b.displayValue)!,
    };
    final several = codes.length > 1;
    if (several != _several) setState(() => _several = several);
    if (codes.length != 1) return;
    final code = codes.single;
    if (!_debouncer.accept(code)) return;
    await _accept(code);
  }

  /// A typed code (web without a barcode decoder).
  Future<void> _manual(String raw) async {
    final code = raw.trim();
    if (code.isEmpty || _busy || _paused || !mounted) return;
    await _accept(code);
  }

  Future<void> _accept(String code) async {
    if (!_continuous) {
      _setBusy(true);
      await _signal(ScanFeedbackKind.ok);
      if (mounted) Navigator.of(context).pop(code);
      return;
    }
    _setBusy(true);
    ScanFeedback fb;
    try {
      fb = await widget.onCode!(code);
    } catch (e) {
      fb = ScanFeedback.error('$e');
    }
    _accepted++;
    await _signal(fb.kind);
    _show(fb);
    _setBusy(false);
  }

  Future<void> _signal(ScanFeedbackKind kind) async {
    if (kind == ScanFeedbackKind.ok || kind == ScanFeedbackKind.info) {
      unawaited(HapticFeedback.mediumImpact());
      unawaited(DeviceChannel.beep());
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

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final size = MediaQuery.sizeOf(context);
    // Wide, short window: 1D barcodes fill it; QR/DataMatrix fit too.
    final winW = (size.width * 0.8).clamp(200.0, 420.0);
    final winH = (winW * 0.6).clamp(140.0, 240.0);
    final top = size.height * 0.36 - winH / 2;
    final window = Rect.fromLTWH((size.width - winW) / 2, top, winW, winH);
    final waiting = kIsWeb && _engine == null;
    final manual = kIsWeb && _engine == WebScanEngine.none;
    final camera = !waiting && !manual;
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
          if (camera) IgnorePointer(child: CustomPaint(painter: _WindowPainter(window, c.scrim, c.textOnInverse))),
          if (camera)
            Positioned(
              left: DdSpace.s16,
              right: DdSpace.s16,
              top: window.bottom + DdSpace.s12,
              child: Text(
                _several ? l.coreScanOneOnly : l.coreScanHint,
                textAlign: TextAlign.center,
                style: t.bodyStrong.copyWith(color: _several ? c.warning : c.textOnInverse),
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
        ],
      ),
    );
  }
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
/// scanner ([cameraScanSupportProvider]). [onScan] keeps the camera open and
/// sends every code to it (continuous); [onCode] gets one code (single);
/// [onPressed] opens the scanner itself (e.g. to act after it closes).
class CameraScanButton extends ConsumerWidget {
  const CameraScanButton({super.key, this.onCode, this.onScan, this.onPressed, this.title, this.outlined = true})
      : assert(
          (onCode != null ? 1 : 0) + (onScan != null ? 1 : 0) + (onPressed != null ? 1 : 0) == 1,
          'exactly one of onCode / onScan / onPressed',
        );

  /// Single mode: the scanned code.
  final ValueChanged<String>? onCode;

  /// Continuous mode.
  final ScanHandler? onScan;

  /// Opens the scanner itself.
  final VoidCallback? onPressed;
  final String? title;

  /// Outlined 48 px square (next to a field); false: plain icon button
  /// (inside a field as its suffix).
  final bool outlined;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(cameraScanSupportProvider)) return const SizedBox.shrink();
    final l = context.l10n;
    final c = context.dd.colors;
    Future<void> open() async {
      if (onPressed != null) return onPressed!();
      final scanner = ref.read(cameraScannerProvider);
      if (onScan != null) {
        await scanner.scanMany(context, onCode: onScan!, title: title);
      } else {
        final code = await scanner.scanOne(context, title: title);
        if (code != null) onCode!(code);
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
