import 'dart:typed_data';

import 'package:drift/wasm.dart';
import 'package:flutter/foundation.dart' show debugPrint;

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
  await BlobStore(BlobStore.restore).put(_pendingKey, bytes);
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
