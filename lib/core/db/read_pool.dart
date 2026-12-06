// One writer and a pool of readers as one drift executor (connection_io.dart).
//
// A copy of drift's own `MultiExecutor.withReadPool` with the fix of drift
// 2.34.1 (#3824). DreamPOS is pinned to drift 2.31, because newer drift needs
// sqlite3 3.x, and in 2.31 a read that waited for a free reader was started
// in the zone of whichever read freed it. Drift's cancellation is
// zone-scoped, so a cancelled live query (its search term was replaced, its
// table changed again) cancelled every read queued behind it: a scan got
// «Operation was cancelled», a list stopped updating.
import 'dart:async';

import 'package:drift/drift.dart';

/// Updating statements, transactions and exclusive blocks run on [write];
/// SELECTs outside a transaction on one of [reads] (a SELECT with RETURNING
/// writes, so it goes to [write]).
class ReadPoolExecutor extends QueryExecutor {
  ReadPoolExecutor({required QueryExecutor write, required List<QueryExecutor> reads})
      : _write = write,
        _reads = reads,
        _idle = [...reads];

  final QueryExecutor _write;
  final List<QueryExecutor> _reads;
  final List<QueryExecutor> _idle;
  final List<_PendingSelect> _queue = [];

  @override
  SqlDialect get dialect => _write.dialect;

  @override
  Future<bool> ensureOpen(QueryExecutorUser user) async {
    // The writer first: it runs the migration and beforeOpen; the readers
    // open the migrated file and run nothing.
    if (!await _write.ensureOpen(user)) return false;
    final opened = await Future.wait([for (final r in _reads) r.ensureOpen(_NoMigrations(user))]);
    return opened.every((ok) => ok);
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(String statement, List<Object?> args) {
    if (statement.contains('RETURNING') || _reads.isEmpty) return _write.runSelect(statement, args);
    final pending = _PendingSelect(statement, args);
    _queue.add(pending);
    _next();
    return pending.completer.future;
  }

  void _next() {
    if (_queue.isEmpty || _idle.isEmpty) return;
    final reader = _idle.removeAt(0);
    final pending = _queue.removeAt(0);
    // in the zone it was issued from, not the zone of the read that freed
    // the reader (drift 2.34.1)
    pending.completer.complete(pending.zone.run(() => Future.sync(() async {
          try {
            return await reader.runSelect(pending.statement, pending.args);
          } finally {
            _idle.add(reader);
            _next();
          }
        })));
  }

  @override
  Future<int> runInsert(String statement, List<Object?> args) => _write.runInsert(statement, args);

  @override
  Future<int> runUpdate(String statement, List<Object?> args) => _write.runUpdate(statement, args);

  @override
  Future<int> runDelete(String statement, List<Object?> args) => _write.runDelete(statement, args);

  @override
  Future<void> runCustom(String statement, [List<Object?>? args]) => _write.runCustom(statement, args);

  @override
  Future<void> runBatched(BatchedStatements statements) => _write.runBatched(statements);

  @override
  TransactionExecutor beginTransaction() => _write.beginTransaction();

  @override
  QueryExecutor beginExclusive() => _write.beginExclusive();

  @override
  Future<void> close() async {
    await _write.close();
    await Future.wait([for (final r in _reads) r.close()]);
  }
}

class _PendingSelect {
  _PendingSelect(this.statement, this.args) : zone = Zone.current;
  final String statement;
  final List<Object?> args;
  final Zone zone;
  final completer = Completer<List<Map<String, Object?>>>();
}

/// A reader opens the file the writer has migrated: no migration, no
/// beforeOpen.
class _NoMigrations extends QueryExecutorUser {
  _NoMigrations(this.inner);
  final QueryExecutorUser inner;

  @override
  int get schemaVersion => inner.schemaVersion;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}
