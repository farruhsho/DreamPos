// The browser database of the web build (docs/WEB.md). Pure Dart: the
// native build compiles it too but never opens anything through it.
import 'dart:convert';
import 'dart:typed_data';

import '../app_version.g.dart';

/// A copy of the browser database taken before a restore (IndexedDB):
/// [at] is null for a key of an unknown form.
typedef BeforeRestoreCopy = ({String key, DateTime? at, int size});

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

  /// The database lives only in the page's memory: a reload loses it.
  static bool get storageLost => storage == 'inMemory';

  /// `sync_state` keys that never leave the live database (the cloud
  /// refresh token, the in-flight push): removed from every copy.
  static const secretSyncKeys = ['refresh_token', 'push_inflight'];

  /// Prefix of the keys of the copies taken before a restore (IndexedDB).
  static const beforeRestorePrefix = 'before-restore';

  /// Key of the [index]-th database copied before the restore at [t]: one
  /// key per restore, never reused, so no copy is ever overwritten.
  static String beforeRestoreKey(DateTime t, [int index = 0]) =>
      '$beforeRestorePrefix-${t.toUtc().millisecondsSinceEpoch}${index > 0 ? '-$index' : ''}';

  /// When the copy under [key] was taken; null for an unknown key (the
  /// single `before-restore` key of the first web builds).
  static DateTime? beforeRestoreTime(String key) {
    final m = RegExp('^$beforeRestorePrefix' r'-(\d+)(?:-\d+)?$').firstMatch(key);
    final ms = m == null ? null : int.tryParse(m.group(1)!);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  /// Starts a staged restore may take before the copies are put back.
  static const restoreMaxAttempts = 3;

  /// The marker of a restore being applied: which copies hold the data from
  /// before it and how many starts tried to open the restored database.
  static Uint8List encodeRestoreMarker(List<String> copies, int attempts) =>
      utf8.encode(jsonEncode({'copies': copies, 'attempts': attempts}));

  /// [encodeRestoreMarker] read back; null when absent or unreadable.
  static ({List<String> copies, int attempts})? decodeRestoreMarker(Uint8List? bytes) {
    if (bytes == null) return null;
    try {
      final j = jsonDecode(utf8.decode(bytes));
      if (j is! Map || j['copies'] is! List || j['attempts'] is! int) return null;
      return (copies: [for (final c in j['copies'] as List) '$c'], attempts: j['attempts'] as int);
    } catch (_) {
      return null;
    }
  }

  /// What a start does with a staged restore, given its marker: `copy` (the
  /// first start: copy the current data, then replace it), `retry` (an
  /// earlier start replaced it but the restored database did not open: no
  /// new copy) or `rollback` (it failed [restoreMaxAttempts] times: the
  /// copy is put back).
  static String restoreStep(({List<String> copies, int attempts})? marker) {
    if (marker == null) return 'copy';
    return marker.attempts >= restoreMaxAttempts ? 'rollback' : 'retry';
  }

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

  /// A copy of [bytes] whose header says "rollback journal" instead of
  /// "WAL" (file format bytes 18/19 = 2). A copied database file has no
  /// `-wal` next to it, and the browser's SQLite has no shared memory for
  /// WAL: as a rollback-journal file it opens everywhere (Windows too).
  /// Other bytes are returned unchanged.
  static Uint8List rollbackJournalHeader(Uint8List bytes) {
    if (bytes.length < 100 || bytes[18] != 2 || bytes[19] != 2) return bytes;
    final out = Uint8List.fromList(bytes);
    out[18] = 1;
    out[19] = 1;
    return out;
  }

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
