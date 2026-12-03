// [LegacySql] over a plain package:sqlite3 connection: the migration step
// without drift (the bench tool, the rehearsal of a raw file and the
// interruption test run it in a pure Dart process).
import 'package:sqlite3/common.dart';

import '../../sql_functions.dart';
import '../legacy_v7/legacy_sql.dart';
import '../legacy_v7/legacy_steps.dart';
import 'inputs.dart';
import 'migration_v8.dart';
import 'report.dart';

final class Sqlite3LegacySql implements LegacySql {
  /// [db] must have the SQL functions of the app ([registerSqlFunctions]).
  Sqlite3LegacySql(this.db);

  /// Registers the app's SQL functions on [db] and wraps it.
  factory Sqlite3LegacySql.withFunctions(CommonDatabase db) {
    registerSqlFunctions(db);
    return Sqlite3LegacySql(db);
  }

  final CommonDatabase db;

  @override
  Future<void> exec(String sql, [List<Object?> args = const []]) async => db.execute(sql, args);

  @override
  Future<List<Map<String, Object?>>> select(String sql, [List<Object?> args = const []]) async => [
        for (final r in db.select(sql, args)) {for (final c in r.keys) c: r[c]},
      ];
}

/// The whole `from < 8` step of `AppDatabase.onUpgrade` on a raw connection:
/// one transaction with the frozen v7 chain and the v8 step (rolled back on
/// any error). For tools and tests that run without drift.
Future<MigrationReport> runV8OnConnection(CommonDatabase db, V8MigrationInputs inputs) async {
  final sql = Sqlite3LegacySql(db);
  final from = db.userVersion;
  db.execute('BEGIN');
  try {
    await runLegacyV7Steps(sql, from, inTransaction: (body) => body());
    final report = await runV8Migration(sql, inputs, fromVersion: from);
    db.execute('COMMIT');
    return report;
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  }
}
