import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Browser services of the web build.
abstract final class WebRuntime {
  /// Name of the Web Lock held by the one active DreamPOS tab.
  static const lockName = 'dreampos-main';

  /// Asks the browser to keep this site's storage (no eviction under storage
  /// pressure; Safari: no 7-day deletion for a Home Screen app). Returns
  /// whether the storage is persistent; null when the browser cannot tell.
  static Future<bool?> persistStorage() async {
    try {
      final storage = web.window.navigator.storage;
      if ((await storage.persisted().toDart).toDart) return true;
      return (await storage.persist().toDart).toDart;
    } catch (_) {
      return null;
    }
  }

  static final _held = Completer<void>();

  /// Makes this tab the only active DreamPOS tab of the browser (two tabs
  /// would run two sync loops with one register id). Returns false when
  /// another tab holds it ([steal] takes it over: that tab's [onLost] runs).
  /// Browsers without Web Locks (very old Safari) always get true.
  static Future<bool> holdSingleTab({bool steal = false, void Function()? onLost}) async {
    final nav = web.window.navigator;
    if (!(nav as JSObject).has('locks')) return true;
    final granted = Completer<bool>();
    JSAny? callback(web.Lock? lock) {
      if (lock == null) {
        granted.complete(false);
        return null;
      }
      granted.complete(true);
      // Held until the page goes away (or another tab steals it).
      return _held.future.toJS;
    }

    final options = steal ? web.LockOptions(steal: true) : web.LockOptions(ifAvailable: true);
    try {
      nav.locks.request(lockName, options, callback.toJS).toDart.then((_) {}, onError: (Object _) {
        // Rejected with AbortError: another tab stole the lock.
        if (granted.isCompleted) onLost?.call();
        if (!granted.isCompleted) granted.complete(true);
      });
    } catch (_) {
      return true;
    }
    return granted.future;
  }

  static bool Function()? _warn;
  static bool _listening = false;

  /// While [warn] returns true, closing or reloading the tab asks first (the
  /// browser shows its own text). Null removes the guard.
  static void setLeaveGuard(bool Function()? warn) {
    _warn = warn;
    if (_listening || warn == null) return;
    _listening = true;
    web.window.addEventListener(
      'beforeunload',
      ((web.Event e) {
        final w = _warn;
        if (w == null || !w()) return;
        e.preventDefault();
        if (e.isA<web.BeforeUnloadEvent>()) (e as web.BeforeUnloadEvent).returnValue = 'x';
      }).toJS,
    );
  }

  /// `version.json` of the deployed site (written by `flutter build web`),
  /// bypassing the HTTP cache; null when it cannot be read.
  static Future<({String version, int build})?> deployedVersion() async {
    try {
      final url = Uri.base.resolve('version.json?t=${DateTime.now().millisecondsSinceEpoch}').toString();
      final r = await web.window.fetch(url.toJS, web.RequestInit(cache: 'no-store')).toDart;
      if (!r.ok) return null;
      final j = jsonDecode((await r.text().toDart).toDart);
      if (j is! Map || j['version'] is! String) return null;
      final b = j['build_number'];
      return (version: j['version'] as String, build: b is int ? b : int.tryParse('$b') ?? 0);
    } catch (_) {
      return null;
    }
  }

  static void reload() => web.window.location.reload();
}
