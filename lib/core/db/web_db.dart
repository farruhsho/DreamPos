// The browser database of the web build (docs/WEB.md). Pure Dart: the
// native build compiles it too but never opens anything through it.
import 'dart:typed_data';

import '../app_version.g.dart';

/// Names, files and state of the browser database.
abstract final class WebDb {
  /// drift database name (OPFS folder / IndexedDB database).
  static const name = 'dreampos';

  /// Shown where native builds show the database file path.
  static const pathLabel = 'browser://dreampos';

  /// SQLite engine (approved download, docs/WEB.md), next to index.html.
  static Uri get sqlite3Uri => Uri.base.resolve('sqlite3.wasm');

  /// drift worker compiled from tool/web/drift_worker.dart.
  static Uri get workerUri => Uri.base.resolve('drift_worker.js');

  /// drift's storage of this session (`opfsLocks`, `sharedIndexedDb`, …);
  /// null until the database is open.
  static String? storage;

  /// Browser features drift found missing (names of MissingBrowserFeature).
  static Set<String> missingFeatures = const {};

  /// Storage that does not survive a reload or is not safe with two tabs.
  static bool get storageUnsafe => storage == 'inMemory' || storage == 'unsafeIndexedDb';

  static Uint8List? _initial;

  /// A restore staged the bytes of the database to create.
  static bool get restoreStaged => _initial != null;

  /// Stages [bytes] as the content of the database that is about to be
  /// created (a restore deleted the old one first).
  static void stageInitialBytes(Uint8List bytes) => _initial = bytes;

  /// drift's `initializeDatabase`: the staged bytes, once.
  static Future<Uint8List?> takeInitialBytes() async {
    final b = _initial;
    _initial = null;
    return b;
  }

  /// Called by the connection once drift opened the database.
  static void opened(String storageName, Set<String> missing) {
    storage = storageName;
    missingFeatures = missing;
  }

  static const _header = 'SQLite format 3\u0000';

  /// Why [bytes] cannot be restored here, or null when they can: `notSqlite`
  /// (no SQLite header) or `newer` (written by a newer DreamPOS schema,
  /// `PRAGMA user_version` at offset 60).
  static String? checkRestoreBytes(Uint8List bytes, {int schemaVersion = kSchemaVersion}) {
    if (bytes.length < 100 || String.fromCharCodes(bytes.sublist(0, 16)) != _header) return 'notSqlite';
    final userVersion = ByteData.sublistView(bytes, 60, 64).getUint32(0);
    if (userVersion > schemaVersion) return 'newer';
    return null;
  }
}
