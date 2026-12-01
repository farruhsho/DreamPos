import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show PlatformException;
import 'package:web/web.dart' as web;

import '../../ocr/hocr.dart';
import '../../ocr/ocr_page.dart';
import '../../platform/browser_storage.dart';
import '../../platform/platform_info.dart';
import '../ocr/invoice_ocr.dart';
import 'web_ocr_shared.dart';

export 'web_ocr_shared.dart';

/// WebAssembly and workers: everything tesseract.js needs.
bool webOcrSupported() {
  try {
    return globalContext.has('WebAssembly') && globalContext.has('Worker');
  } catch (_) {
    return false;
  }
}

InvoiceOcr createWebInvoiceOcr() => WebInvoiceOcr();

InvoiceImageSource createWebInvoiceImageSource() => const WebInvoiceImageSource();

// ------------------------------------------------------------ photo source

/// Invoice photos in the browser: the phone camera through
/// `<input type=file accept=image/* capture=environment>` (iPhone Safari,
/// Android Chrome open the camera), any image through the file picker. The
/// original is kept in IndexedDB under its sha256 for [keep] (D2 duplicate
/// check uses the hash); the page shows it from a `blob:` URL.
class WebInvoiceImageSource extends InvoiceImageSource {
  const WebInvoiceImageSource();

  static const keep = Duration(days: 90);
  static const _indexKey = 'dreampos.invoices.index';

  /// On a computer the "camera" input is only a file dialog: the picker
  /// button is enough there.
  @override
  bool get canTakePhoto => PlatformInfo.isPhoneBrowser;

  @override
  Future<InvoiceImage?> takePhoto() async {
    final bytes = await _pickWithInput();
    return bytes == null || bytes.isEmpty ? null : _keep(bytes);
  }

  @override
  Future<InvoiceImage?> pickImage(String label) async {
    final f = await openFile(acceptedTypeGroups: [
      XTypeGroup(
        label: label,
        extensions: const ['jpg', 'jpeg', 'png', 'webp', 'heic'],
        mimeTypes: const ['image/jpeg', 'image/png', 'image/webp', 'image/heic'],
      ),
    ]);
    if (f == null) return null;
    final bytes = await f.readAsBytes();
    return bytes.isEmpty ? null : _keep(bytes);
  }

  /// No camera app can kill the page here: nothing is ever pending.
  @override
  Future<InvoiceImage?> pending() async => null;

  @override
  Future<void> clearPending() async {}

  /// Must be called straight from the button's handler: browsers open a
  /// file input only during a user gesture.
  static Future<Uint8List?> _pickWithInput() {
    final done = Completer<Uint8List?>();
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = 'image/*'
      ..capture = 'environment'
      ..style.display = 'none';
    void finish(Uint8List? v) {
      if (!done.isCompleted) done.complete(v);
      input.remove();
    }

    Future<void> read() async {
      final file = input.files?.item(0);
      if (file == null) return finish(null);
      try {
        final buf = await file.arrayBuffer().toDart;
        finish(buf.toDart.asUint8List());
      } catch (e) {
        if (!done.isCompleted) done.completeError(e);
        input.remove();
      }
    }

    input.onchange = ((web.Event _) {
      unawaited(read());
    }).toJS;
    // Chrome 113+ / Safari 16.4+ report a closed dialog.
    input.addEventListener('cancel', ((web.Event _) => finish(null)).toJS);
    web.document.body!.append(input);
    input.click();
    return done.future;
  }

  Future<InvoiceImage> _keep(Uint8List bytes) async {
    final hash = sha256.convert(bytes).toString();
    final store = BlobStore(BlobStore.invoices);
    try {
      if (await store.get(hash) == null) await store.put(hash, bytes);
      final index = InvoicePhotoIndex.decode(LocalKv.get(_indexKey));
      index.storedAt.putIfAbsent(hash, () => DateTime.now().millisecondsSinceEpoch);
      for (final old in index.takeExpired(DateTime.now(), keep)) {
        if (old != hash) await store.delete(old);
      }
      LocalKv.set(_indexKey, index.encode());
    } catch (e) {
      // Keeping the original is a convenience: a full or blocked browser
      // storage must not stop the import.
      debugPrint('WebInvoiceImageSource: original not kept: $e');
    }
    final url = web.URL.createObjectURL(web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: _mime(bytes))));
    return InvoiceImage(url, hash);
  }

  static String _mime(Uint8List b) {
    if (b.length > 3 && b[0] == 0x89 && b[1] == 0x50) return 'image/png';
    if (b.length > 11 && b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) return 'image/webp';
    return 'image/jpeg';
  }
}

// ------------------------------------------------------------------- OCR

@JS('Tesseract')
external _Tesseract? get _tesseractGlobal;

extension type _Tesseract._(JSObject _) implements JSObject {
  external JSPromise<_TWorker> createWorker(JSArray<JSString> langs, int oem, JSObject options);
}

extension type _TWorker._(JSObject _) implements JSObject {
  external JSPromise<JSObject> recognize(JSAny image, JSObject options, JSObject output);
  external JSPromise<JSAny?> terminate();
}

/// Tesseract in the browser: the self-hosted tesseract.js 6.0.1 with its
/// LSTM core and the tessdata_fast language files of the Android build (no
/// CDN; the `tesseract_ocr` plugin's own web code loads from jsDelivr and is
/// never called). Reads hOCR (words with positions) like the Android path,
/// the plain text when hOCR is empty. One worker per language set; it is
/// closed after [idle] to give the memory back (phones).
class WebInvoiceOcr extends InvoiceOcr {
  WebInvoiceOcr();

  static const idle = Duration(minutes: 2);

  static bool _busy = false;
  static Future<void>? _script;
  static _TWorker? _worker;
  static String? _workerLangs;
  static Timer? _idleTimer;
  static String? _lastPrepared;

  static Future<void> _loadScript() => _script ??= () {
        final done = Completer<void>();
        final el = web.HTMLScriptElement()
          ..src = Uri.base.resolve(TesseractFiles.script).toString()
          ..async = true;
        el.onload = ((web.Event _) => done.complete()).toJS;
        el.onerror = ((web.Event _) {
          el.remove();
          _script = null;
          done.completeError(StateError('tesseract.js not loaded'));
        }).toJS;
        web.document.head!.append(el);
        return done.future;
      }();

  static Future<_TWorker> _workerFor(String langs) async {
    final w = _worker;
    if (w != null && _workerLangs == langs) return w;
    await _terminate();
    await _loadScript();
    final t = _tesseractGlobal;
    if (t == null) throw StateError('tesseract.js not loaded');
    final langsDir = Uri.base.resolve(TesseractFiles.langs).toString();
    final options = JSObject()
      ..['workerPath'] = Uri.base.resolve(TesseractFiles.worker).toString().toJS
      ..['corePath'] = Uri.base.resolve(TesseractFiles.core).toString().toJS
      ..['langPath'] = (langsDir.endsWith('/') ? langsDir.substring(0, langsDir.length - 1) : langsDir).toJS
      ..['gzip'] = false.toJS
      ..['workerBlobURL'] = false.toJS;
    final created = await t.createWorker([for (final l in langs.split('+')) l.toJS].toJS, 1, options).toDart;
    _worker = created;
    _workerLangs = langs;
    return created;
  }

  static Future<void> _terminate() async {
    _idleTimer?.cancel();
    final w = _worker;
    _worker = null;
    _workerLangs = null;
    if (w == null) return;
    try {
      await w.terminate().toDart;
    } catch (_) {}
  }

  @override
  Future<String> prepare(String imagePath, {int rotate = 0}) async {
    final url = await prepareInvoiceImage(imagePath, rotate: rotate);
    final old = _lastPrepared;
    _lastPrepared = url;
    if (old != null) web.URL.revokeObjectURL(old);
    return url;
  }

  @override
  Future<OcrResult> recognize(String imagePath, {required String langs}) async {
    if (_busy) throw PlatformException(code: 'BUSY', message: 'OCR is already running');
    _busy = true;
    _idleTimer?.cancel();
    try {
      final w = await _workerFor(langs);
      final output = JSObject()
        ..['text'] = true.toJS
        ..['hocr'] = true.toJS;
      final r = await w.recognize(imagePath.toJS, JSObject(), output).toDart;
      final data = r['data'] as JSObject?;
      final hocr = (data?['hocr'] as JSString?)?.toDart ?? '';
      final page = parseHocr(hocr);
      if (!page.isEmpty) return OcrResult(page, 'hocr');
      final text = (data?['text'] as JSString?)?.toDart ?? '';
      return OcrResult(OcrPage.fromText(text), 'text');
    } finally {
      _busy = false;
      _idleTimer = Timer(idle, () => unawaited(_terminate()));
    }
  }
}

/// The photo at [url] ready for OCR, like the Android preparation: EXIF
/// orientation applied, turned by [rotate] degrees, the long side at most
/// 3200 px, gray; a PNG `blob:` URL.
Future<String> prepareInvoiceImage(String url, {int rotate = 0}) async {
  final resp = await web.window.fetch(url.toJS).toDart;
  final blob = await resp.blob().toDart;
  final bmp = await web.window.createImageBitmap(blob, web.ImageBitmapOptions(imageOrientation: 'from-image')).toDart;
  try {
    final size = ocrTargetSize(bmp.width, bmp.height);
    final turn = ((rotate % 360) + 360) % 360;
    final swap = turn == 90 || turn == 270;
    final canvas = web.HTMLCanvasElement()
      ..width = swap ? size.height : size.width
      ..height = swap ? size.width : size.height;
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
    ctx
      ..imageSmoothingEnabled = true
      ..imageSmoothingQuality = 'high'
      ..translate(canvas.width / 2, canvas.height / 2)
      ..rotate(turn * math.pi / 180)
      ..drawImage(bmp, -size.width / 2, -size.height / 2, size.width, size.height);
    final img = ctx.getImageData(0, 0, canvas.width, canvas.height);
    final px = img.data.toDart;
    for (var i = 0; i + 3 < px.length; i += 4) {
      final y = (px[i] * 299 + px[i + 1] * 587 + px[i + 2] * 114) ~/ 1000;
      px[i] = y;
      px[i + 1] = y;
      px[i + 2] = y;
    }
    ctx.putImageData(img, 0, 0);
    final done = Completer<web.Blob>();
    canvas.toBlob(
      ((web.Blob? b) {
        if (b == null) {
          done.completeError(StateError('toBlob'));
        } else {
          done.complete(b);
        }
      }).toJS,
      'image/png',
    );
    return web.URL.createObjectURL(await done.future);
  } finally {
    bmp.close();
  }
}
