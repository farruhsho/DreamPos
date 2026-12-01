import 'dart:typed_data';

import 'package:drift/wasm.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:sqlite3/wasm.dart';

import '../platform/browser_storage.dart';
import 'web_db.dart';

const _pendingKey = 'pending';

/// Key of the copy of the database taken before a restore replaced it.
const beforeRestoreKey = 'before-restore';

Future<WasmProbeResult> _probe() =>
    WasmDatabase.probe(sqlite3Uri: WebDb.sqlite3Uri, driftWorkerUri: WebDb.workerUri, databaseName: WebDb.name);

Iterable<ExistingDatabase> _mine(WasmProbeResult p) => p.existingDatabases.where((e) => e.$2 == WebDb.name);

/// Stages [bytes] (checked with [WebDb.checkRestoreBytes]) to replace the
/// browser database on the next start (the page is reloaded after this).
Future<void> stageWebRestore(Uint8List bytes) async {
  final why = WebDb.checkRestoreBytes(bytes);
  if (why != null) throw StateError('restore refused: $why');
  await BlobStore(BlobStore.restore).put(_pendingKey, WebDb.rollbackJournalHeader(bytes));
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
Future<void> cancelStagedWebRestore() => BlobStore(BlobStore.restore).delete(_pendingKey);

/// The copy of the database taken before the last restore (kept in
/// IndexedDB, never deleted automatically); null when there is none.
Future<Uint8List?> beforeRestoreCopy() async {
  try {
    return await BlobStore(BlobStore.backups).get(beforeRestoreKey);
  } catch (_) {
    return null;
  }
}

Future<WasmSqlite3>? _sqlite;
var _vfsCount = 0;

/// [bytes] of a database checked (`PRAGMA integrity_check`) and with the
/// `sync_state` rows [keys] securely deleted, in a SQLite of the page's own
/// memory (the live database is not touched). Throws when the copy is
/// damaged (an export torn by a concurrent write: try again).
Future<Uint8List> scrubDatabaseBytes(Uint8List bytes, List<String> keys) async {
  final sqlite = await (_sqlite ??= WasmSqlite3.loadFromUrl(WebDb.sqlite3Uri));
  final fs = InMemoryFileSystem(name: 'dreampos-copy-${_vfsCount++}');
  sqlite.registerVirtualFileSystem(fs);
  const path = '/copy.sqlite';
  try {
    sqlite.open(path, vfs: fs.name).dispose(); // creates the empty file
    fs.fileData[path]!.addAll(WebDb.rollbackJournalHeader(bytes));
    final db = sqlite.open(path, vfs: fs.name);
    try {
      final check = db.select('PRAGMA integrity_check');
      if (check.isEmpty || check.first.values.first != 'ok') {
        throw StateError('integrity_check: ${check.map((r) => r.values.first).take(3).join('; ')}');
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
/// replaces the database. The current database is exported to the
/// [BlobStore.backups] store first (never deleted automatically), then
/// deleted, and the staged bytes become the new database when drift creates
/// it ([WebDb.takeInitialBytes]). The staged copy is removed only after the
/// database opened ([webRestoreDone]). Returns true when a restore is
/// applied.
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
  if (WebDb.checkRestoreBytes(bytes) != null) {
    await staged.delete(_pendingKey);
    return false;
  }
  final probe = await _probe();
  for (final e in _mine(probe)) {
    final old = await probe.exportDatabase(e);
    if (old != null) await BlobStore(BlobStore.backups).put(beforeRestoreKey, old);
    await probe.deleteDatabase(e);
  }
  WebDb.stageInitialBytes(bytes);
  return true;
}

/// The restored database is open: the staged copy is not needed any more.
Future<void> webRestoreDone() async {
  try {
    await BlobStore(BlobStore.restore).delete(_pendingKey);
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
