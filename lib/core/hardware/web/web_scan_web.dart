import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:web/web.dart' as web;

import 'web_scan_shared.dart';

export 'web_scan_shared.dart';

/// Browser camera scanner (mobile_scanner web) without any CDN: the native
/// `BarcodeDetector` where the browser has one, else the self-hosted
/// zxing-wasm when its files are on the site, else nothing (manual entry).
abstract final class WebScan {
  /// The browser can give the page a camera (secure page, mediaDevices).
  static bool get cameraPresent {
    try {
      return web.window.isSecureContext && (web.window.navigator as JSObject).has('mediaDevices');
    } catch (_) {
      return false;
    }
  }

  static bool get hasBarcodeDetector {
    try {
      return globalContext.has('BarcodeDetector');
    } catch (_) {
      return false;
    }
  }

  static Future<WebScanEngine>? _engine;

  /// Chooses the decoder once per page. Always points mobile_scanner at the
  /// self-hosted script first, so the plugin never loads one from a CDN.
  static Future<WebScanEngine> prepare() => _engine ??= _prepare();

  static Future<WebScanEngine> _prepare() async {
    final platform = MobileScannerPlatform.instance;
    final script = Uri.base.resolve(ZxingFiles.script).toString();
    // First call wins in the plugin: nothing can replace it with a CDN later.
    platform.setBarcodeLibraryScriptUrl(script);
    if (await _nativeUsable()) {
      platform.setWebBarcodeReader(WebBarcodeReader.barcodeDetector);
      return WebScanEngine.native;
    }
    if (await _loadZxing(script)) {
      platform.setWebBarcodeReader(WebBarcodeReader.zxingWasm);
      return WebScanEngine.zxing;
    }
    // Never started: the scanner page shows manual entry instead.
    platform.setWebBarcodeReader(WebBarcodeReader.barcodeDetector);
    return WebScanEngine.none;
  }

  static Future<bool> _nativeUsable() async {
    if (!hasBarcodeDetector) return false;
    try {
      final ctor = globalContext['BarcodeDetector'] as JSObject;
      final r = await (ctor.callMethod<JSPromise<JSArray<JSString>>>('getSupportedFormats'.toJS)).toDart;
      return nativeFormatsUsable(r.toDart.map((s) => s.toDart));
    } catch (e) {
      debugPrint('WebScan: BarcodeDetector: $e');
      return false;
    }
  }

  /// Loads the self-hosted zxing-wasm reader (script id of mobile_scanner,
  /// so the plugin does not inject its own) and points its wasm file to
  /// this site. False when the files are not on the site.
  static Future<bool> _loadZxing(String script) async {
    try {
      final head = await web.window.fetch(script.toJS, web.RequestInit(method: 'HEAD', cache: 'no-store')).toDart;
      if (!head.ok) return false;
      const id = 'mobile-scanner-zxing-wasm';
      if (web.document.querySelector('script#$id') == null) {
        final done = Completer<bool>();
        final el = web.HTMLScriptElement()
          ..id = id
          ..src = script
          ..async = true;
        el.onload = ((web.Event _) => done.complete(true)).toJS;
        el.onerror = ((web.Event _) {
          el.remove();
          done.complete(false);
        }).toJS;
        web.document.head!.append(el);
        if (!await done.future) return false;
      }
      final zx = globalContext['ZXingWASM'] as JSObject?;
      if (zx == null) return false;
      final wasm = Uri.base.resolve(ZxingFiles.wasm).toString();
      JSString locate(JSString path, JSString prefix) =>
          path.toDart.endsWith('.wasm') ? wasm.toJS : '${prefix.toDart}${path.toDart}'.toJS;
      final overrides = JSObject()..['locateFile'] = locate.toJS;
      final opts = JSObject()..['overrides'] = overrides;
      zx.callMethod<JSAny?>('prepareZXingModule'.toJS, opts);
      return true;
    } catch (e) {
      debugPrint('WebScan: zxing-wasm: $e');
      return false;
    }
  }

  static web.AudioContext? _audio;

  /// Short tone (WebAudio; the Android build beeps natively): the
  /// confirmation by default, a lower [frequency] for a refusal.
  static Future<void> beep({double frequency = 1760}) async {
    try {
      final ctx = _audio ??= web.AudioContext();
      if (ctx.state == 'suspended') await ctx.resume().toDart;
      final osc = ctx.createOscillator()
        ..type = 'square'
        ..frequency.value = frequency;
      final gain = ctx.createGain()..gain.value = 0.06;
      osc.connect(gain);
      gain.connect(ctx.destination);
      final t = ctx.currentTime;
      osc.start(t);
      osc.stop(t + 0.09);
    } catch (_) {
      // no audio: the visual feedback is enough
    }
  }
}
