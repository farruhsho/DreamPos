import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'db_location.dart';
import 'read_pool.dart';
import 'sql_functions.dart';

/// Reader isolates of the app database (see [openNativeConnection]).
const appReadPool = 3;

/// The database file of this device and active store profile
/// ([DbLocation.dbPath]), opened by [openNativeConnection].
QueryExecutor openAppConnection() => DatabaseConnection.delayed(Future(() async {
      await _configureSqlite();
      return openNativeConnection(File(await DbLocation.dbPath()));
    }));

/// The database in [file] on background isolates: one writer, which runs
/// every write and every transaction (one writer, as before: sales and the
/// sync apply are serialised there), and [readPool] readers for SELECTs
/// outside a transaction, live lists and searches included.
///
/// With one connection, a scan at the till waited behind whatever ran
/// before it: a pulled sync page applies inside one write transaction
/// (0.6–1 s for 150 sales of another till on a fast PC), a search counts
/// 20,000 products. In WAL mode the readers see the last committed state
/// and never wait for the writer, so lookups stay at their own cost.
/// A read outside a transaction sees every write that completed before it
/// was started (autocommit: each SELECT takes a fresh snapshot).
///
/// The pool is [ReadPoolExecutor] (drift 2.31's own pool starts queued reads
/// in the wrong zone, see there). Nested transactions are children of the
/// enclosing one (`AppDatabase.transaction`), so live queries re-read only
/// after the outermost commit.
DatabaseConnection openNativeConnection(File file, {int readPool = appReadPool}) {
  final writer = NativeDatabase.createBackgroundConnection(file, setup: setupAppConnection);
  if (readPool == 0) return writer;
  return DatabaseConnection(
    ReadPoolExecutor(
      write: writer.executor,
      reads: [
        for (var i = 0; i < readPool; i++) NativeDatabase.createBackgroundConnection(file, setup: setupAppConnection).executor,
      ],
    ),
    streamQueries: writer.streamQueries,
  );
}

/// Run on every connection of the app database (each on its own isolate,
/// so it must not capture state): the Unicode `like` / `lower` / `upper`,
/// write-ahead logging, which lets the readers run beside the writer (the
/// writer opens first, so the file is in WAL mode before any reader
/// reads), and a busy timeout instead of an immediate SQLITE_BUSY in the
/// rare moments a connection must wait (WAL recovery after a crash).
void setupAppConnection(Database db) {
  registerSqlFunctions(db);
  db.execute('PRAGMA busy_timeout = 5000');
  db.execute('PRAGMA journal_mode = WAL');
}

bool _sqliteConfigured = false;

/// What drift_flutter's `driftDatabase` did before opening: old Android
/// versions need a workaround to load sqlite3, and sqlite3 must keep its
/// temporary files in the app's temp folder (the system one may be
/// inaccessible). Both are process-wide, so they cover the reader isolates.
Future<void> _configureSqlite() async {
  if (_sqliteConfigured) return;
  if (Platform.isAndroid) await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
  sqlite3.tempDirectory = (await getTemporaryDirectory()).path;
  _sqliteConfigured = true;
}
