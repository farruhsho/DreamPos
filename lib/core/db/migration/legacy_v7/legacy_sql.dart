// The minimal SQL surface of the frozen v7 code (E5 G1a, E5_SCHEMA_FREEZE
// Р-9): raw statements and raw selects, no drift table classes. The legacy
// upgrade steps, the v5 normalisation and the v7 `verifyAll` run on it, so
// they keep the v7 shapes after the drift classes move to v8 (E5 G1b).
import 'package:uuid/uuid.dart';

abstract interface class LegacySql {
  /// Runs one statement with positional `?` arguments.
  Future<void> exec(String sql, [List<Object?> args = const []]);

  /// Runs a query; every row as column → value.
  Future<List<Map<String, Object?>>> select(String sql, [List<Object?> args = const []]);
}

const _uuid = Uuid();

/// Id of a row written by the frozen v7 code: UUID v4, as `newId()` of v7.
String legacyNewId() => _uuid.v4();

/// Unix seconds of [t]: the drift v7 storage of a `DateTimeColumn`.
int legacySeconds(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// `Qty.round` of v7 (3 decimals).
double legacyQtyRound(double q) => (q * 1000).roundToDouble() / 1000;

/// Column names of [table] (`PRAGMA table_info`).
Future<Set<String>> legacyColumnNames(LegacySql db, String table) async =>
    {for (final r in await db.select('PRAGMA table_info($table)')) r['name']! as String};
