import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// localStorage (per site, survives reloads; cleared with the site data).
abstract final class LocalKv {
  static String? get(String key) {
    try {
      return web.window.localStorage.getItem(key);
    } catch (_) {
      return null;
    }
  }

  /// False when the browser refused (quota, private mode).
  static bool set(String key, String value) {
    try {
      web.window.localStorage.setItem(key, value);
      return true;
    } catch (_) {
      return false;
    }
  }

  static void remove(String key) {
    try {
      web.window.localStorage.removeItem(key);
    } catch (_) {}
  }
}

/// Binary files in the IndexedDB database `dreampos_files`, one object
/// store per kind ([stores]); values are `Uint8Array`s under string keys.
class BlobStore {
  BlobStore(this.store);

  final String store;

  static const photos = 'photos';
  static const invoices = 'invoices';
  static const restore = 'restore';
  static const backups = 'backups';
  static const stores = [photos, invoices, restore, backups];

  static const _dbName = 'dreampos_files';
  static const _dbVersion = 1;
  static Future<web.IDBDatabase>? _db;

  static Future<web.IDBDatabase> _open() => _db ??= () {
        final c = Completer<web.IDBDatabase>();
        final req = web.window.indexedDB.open(_dbName, _dbVersion);
        req.onupgradeneeded = ((web.Event _) {
          final db = req.result as web.IDBDatabase;
          for (final s in stores) {
            if (!db.objectStoreNames.contains(s)) db.createObjectStore(s);
          }
        }).toJS;
        req.onsuccess = ((web.Event _) => c.complete(req.result as web.IDBDatabase)).toJS;
        req.onerror = ((web.Event _) {
          _db = null;
          c.completeError(StateError('IndexedDB $_dbName: ${req.error?.message}'));
        }).toJS;
        req.onblocked = ((web.Event _) {}).toJS;
        return c.future;
      }();

  static Future<JSAny?> _done(web.IDBRequest r) {
    final c = Completer<JSAny?>();
    r.onsuccess = ((web.Event _) => c.complete(r.result)).toJS;
    r.onerror = ((web.Event _) => c.completeError(StateError('IndexedDB: ${r.error?.message}'))).toJS;
    return c.future;
  }

  Future<web.IDBObjectStore> _store(String mode) async =>
      (await _open()).transaction(store.toJS, mode).objectStore(store);

  Future<Uint8List?> get(String key) async {
    final v = await _done((await _store('readonly')).get(key.toJS));
    if (v == null || v.isUndefinedOrNull) return null;
    if (v.isA<JSUint8Array>()) return (v as JSUint8Array).toDart;
    if (v.isA<JSArrayBuffer>()) return (v as JSArrayBuffer).toDart.asUint8List();
    return null;
  }

  Future<void> put(String key, Uint8List bytes) async {
    await _done((await _store('readwrite')).put(bytes.toJS, key.toJS));
  }

  Future<void> delete(String key) async {
    await _done((await _store('readwrite')).delete(key.toJS));
  }

  Future<List<String>> keys() async {
    final v = await _done((await _store('readonly')).getAllKeys());
    if (v == null || !v.isA<JSArray>()) return const [];
    return [
      for (final k in (v as JSArray<JSAny?>).toDart)
        if (k != null && k.isA<JSString>()) (k as JSString).toDart,
    ];
  }
}
