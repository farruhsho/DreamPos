import 'dart:typed_data';

import 'package:drift/wasm.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:sqlite3/wasm.dart';

import '../platform/browser_storage.dart';
import 'web_db.dart';

const _pendingKey = 'pending';

/// Marker of a restore being applied ([WebDb.encodeRestoreMarker]).
const _markerKey = 'applying';

/// localStorage: the restored database opened (set before the staged copy
/// is removed: a removal that failed must not re-apply the restore over a
/// day of work).
const _doneFlag = 'dreampos.restoreDone';

/// localStorage: why the last restore was not applied (`aborted`,
/// `rolledBack`), shown in «Резервное копирование».
const _resultKey = 'dreampos.restoreResult';

Future<WasmProbeResult> _probe() =>
    WasmDatabase.probe(sqlite3Uri: WebDb.sqlite3Uri, driftWorkerUri: WebDb.workerUri, databaseName: WebDb.name);

Iterable<ExistingDatabase> _mine(WasmProbeResult p) => p.existingDatabases.where((e) => e.$2 == WebDb.name);

/// Why [bytes] cannot be restored here, or null: [WebDb.checkRestoreBytes]
/// (`notSqlite`, `newer`), then `damaged` when the copy fails
/// `PRAGMA integrity_check` (a cut-off download, a broken file).
Future<String?> verifyWebRestoreBytes(Uint8List bytes) async {
  final why = WebDb.checkRestoreBytes(bytes);
  if (why != null) return why;
  try {
    await scrubDatabaseBytes(bytes, const []);
  } catch (e) {
    debugPrint('Web restore: file refused: $e');
    return 'damaged';
  }
  return null;
}

/// Stages [bytes] (checked like [verifyWebRestoreBytes], secrets removed)
/// to replace the browser database on the next start (the page is reloaded
/// after this).
Future<void> stageWebRestore(Uint8List bytes) async {
  final why = WebDb.checkRestoreBytes(bytes);
  if (why != null) throw StateError('restore refused: $why');
  final clean = await scrubDatabaseBytes(bytes, WebDb.secretSyncKeys); // throws when damaged
  final staged = BlobStore(BlobStore.restore);
  await staged.delete(_markerKey);
  LocalKv.remove(_doneFlag);
  LocalKv.remove(_resultKey);
  await staged.put(_pendingKey, clean);
}

/// Whether a restore is staged for the next start.
Future<bool> hasStagedWebRestore() async {
  try {
    return await BlobStore(BlobStore.restore).get(_pendingKey) != null;
  } catch (_) {
    return false;
  }
}

/// Drops a staged restore.
Future<void> cancelStagedWebRestore() async {
  final staged = BlobStore(BlobStore.restore);
  await staged.delete(_pendingKey);
  await staged.delete(_markerKey);
}

/// Why the last staged restore was not applied (`aborted`: the current data
/// could not be copied, nothing changed; `rolledBack`: the restored database
/// did not open, the data from before it was put back); null otherwise.
String? webRestoreResult() => LocalKv.get(_resultKey);

/// Hides [webRestoreResult].
void clearWebRestoreResult() => LocalKv.remove(_resultKey);

/// The copies of the database taken before restores (IndexedDB, never
/// deleted automatically), newest first.
Future<List<BeforeRestoreCopy>> beforeRestoreCopies() async {
  try {
    final store = BlobStore(BlobStore.backups);
    final out = <BeforeRestoreCopy>[];
    for (final k in await store.keys()) {
      if (!k.startsWith(WebDb.beforeRestorePrefix)) continue;
      final b = await store.get(k);
      if (b != null) out.add((key: k, at: WebDb.beforeRestoreTime(k), size: b.length));
    }
    out.sort((a, b) => (b.at?.millisecondsSinceEpoch ?? 0).compareTo(a.at?.millisecondsSinceEpoch ?? 0));
    return out;
  } catch (_) {
    return const [];
  }
}

/// Bytes of the copy under [key] (a copy of a damaged database may still
/// hold secrets: scrub before handing it out).
Future<Uint8List?> readBeforeRestoreCopy(String key) => BlobStore(BlobStore.backups).get(key);

/// Deletes the copy under [key] (only when the owner asks).
Future<void> deleteBeforeRestoreCopy(String key) => BlobStore(BlobStore.backups).delete(key);

Future<WasmSqlite3>? _sqlite;
var _vfsCount = 0;

/// [bytes] of a database checked (`PRAGMA integrity_check`) and with the
/// `sync_state` rows [keys] securely deleted, in a SQLite of the page's own
/// memory (the live database is not touched). Throws when the copy is
/// damaged (an export torn by a concurrent write: try again).
///
/// [checkIntegrity] false skips the check (a copy kept from a damaged
/// database: its secrets are still removed when SQLite can write it).
Future<Uint8List> scrubDatabaseBytes(Uint8List bytes, List<String> keys, {bool checkIntegrity = true}) async {
  final sqlite = await (_sqlite ??= WasmSqlite3.loadFromUrl(WebDb.sqlite3Uri));
  final fs = InMemoryFileSystem(name: 'dreampos-copy-${_vfsCount++}');
  sqlite.registerVirtualFileSystem(fs);
  const path = '/copy.sqlite';
  try {
    sqlite.open(path, vfs: fs.name).dispose(); // creates the empty file
    fs.fileData[path]!.addAll(WebDb.rollbackJournalHeader(bytes));
    final db = sqlite.open(path, vfs: fs.name);
    try {
      if (checkIntegrity) {
        final check = db.select('PRAGMA integrity_check');
        if (check.isEmpty || check.first.values.first != 'ok') {
          throw StateError('integrity_check: ${check.map((r) => r.values.first).take(3).join('; ')}');
        }
      }
      final has = db.select("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'sync_state'");
      if (has.isNotEmpty && keys.isNotEmpty) {
        db.execute('PRAGMA secure_delete = ON');
        db.execute('DELETE FROM sync_state WHERE key IN (${List.filled(keys.length, '?').join(', ')})', keys);
      }
    } finally {
      db.dispose();
    }
    return Uint8List.fromList(fs.fileData[path]!);
  } finally {
    sqlite.unregisterVirtualFileSystem(fs);
  }
}

/// Start of the web build, before the database is opened: a staged restore
/// replaces the database (docs/WEB.md, restore). Returns true when the
/// database is replaced ([WebDb.takeInitialBytes] creates it).
///
/// First start ([WebDb.restoreStep] `copy`): every current database is
/// exported (secrets removed) under its own timestamped key in
/// [BlobStore.backups] (never overwritten, never deleted automatically) and
/// a marker naming those copies is written BEFORE anything is deleted. When
/// a copy cannot be made the restore is dropped and nothing changes. A later
/// start with the marker still there means the restored database did not
/// open (damaged, migration failed, tab closed or timed out): it is
/// replaced again without a new copy (`retry`), and after
/// [WebDb.restoreMaxAttempts] starts the copy is put back (`rollback`). The
/// staged copy and the marker are removed by [webRestoreDone].
Future<bool> applyPendingWebRestore() async {
  final staged = BlobStore(BlobStore.restore);
  Uint8List? bytes;
  try {
    bytes = await staged.get(_pendingKey);
  } catch (e) {
    debugPrint('Web restore: staged copy not readable: $e');
    return false;
  }
  if (bytes == null) return false;
  if (LocalKv.get(_doneFlag) != null) {
    // The restored database opened on an earlier start; only the clean-up
    // failed. Never apply it again.
    await _dropStaged();
    LocalKv.remove(_doneFlag);
    return false;
  }
  if (WebDb.checkRestoreBytes(bytes) != null) {
    await _dropStaged();
    return false;
  }
  ({List<String> copies, int attempts})? marker;
  try {
    marker = WebDb.decodeRestoreMarker(await staged.get(_markerKey));
  } catch (_) {
    marker = null; // at worst one more copy (keys never collide)
  }
  final probe = await _probe();
  final existing = _mine(probe).toList();
  switch (WebDb.restoreStep(marker)) {
    case 'copy':
      try {
        final t = DateTime.now();
        final copies = <String>[];
        for (var i = 0; i < existing.length; i++) {
          final old = await probe.exportDatabase(existing[i]);
          if (old == null || old.isEmpty) throw StateError('the current database could not be exported');
          Uint8List safe;
          try {
            safe = await scrubDatabaseBytes(old, WebDb.secretSyncKeys);
          } catch (e) {
            // A damaged database is kept as it is (the download scrubs it).
            debugPrint('Web restore: copy kept unchecked: $e');
            safe = old;
          }
          final key = WebDb.beforeRestoreKey(t, i);
          final store = BlobStore(BlobStore.backups);
          await store.put(key, safe);
          if (await store.get(key) == null) throw StateError('copy $key not stored');
          copies.add(key);
        }
        await staged.put(_markerKey, WebDb.encodeRestoreMarker(copies, 1));
      } catch (e) {
        debugPrint('Web restore: aborted, nothing changed: $e');
        await _dropStaged();
        LocalKv.set(_resultKey, 'aborted');
        return false;
      }
    case 'retry':
      await staged.put(_markerKey, WebDb.encodeRestoreMarker(marker!.copies, marker.attempts + 1));
    default: // rollback
      final key = marker!.copies.isEmpty ? null : marker.copies.first;
      Uint8List? copy;
      if (key != null) {
        try {
          copy = await BlobStore(BlobStore.backups).get(key);
        } catch (_) {}
      }
      debugPrint('Web restore: the restored database did not open, putting back ${key ?? '-'}');
      for (final e in existing) {
        await probe.deleteDatabase(e);
      }
      await _dropStaged();
      LocalKv.set(_resultKey, 'rolledBack');
      if (copy == null) return false;
      WebDb.stageInitialBytes(copy);
      return true;
  }
  for (final e in existing) {
    await probe.deleteDatabase(e);
  }
  WebDb.stageInitialBytes(bytes);
  return true;
}

Future<void> _dropStaged() async {
  final staged = BlobStore(BlobStore.restore);
  try {
    await staged.delete(_pendingKey);
  } catch (_) {}
  try {
    await staged.delete(_markerKey);
  } catch (_) {}
}

/// The restored database is open: the staged copy and its marker are not
/// needed any more.
Future<void> webRestoreDone() async {
  LocalKv.set(_doneFlag, '1');
  await _dropStaged();
  try {
    if (await BlobStore(BlobStore.restore).get(_pendingKey) == null) LocalKv.remove(_doneFlag);
  } catch (_) {}
}

/// Bytes of the live browser database (a `.sqlite` file a Windows till can
/// restore too); null when there is none.
Future<Uint8List?> exportWebDatabase() async {
  final probe = await _probe();
  for (final e in _mine(probe)) {
    return probe.exportDatabase(e);
  }
  return null;
}
