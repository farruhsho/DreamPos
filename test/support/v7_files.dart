// Files of an old schema for the tests of the frozen upgrade chain (E5 G4):
// since the one rebuild of `products` / `stock_movements` a file made by
// this build cannot be "stripped down" to v2 / v3 any more (the frozen v5
// normalisation and the v7 indexes read the v7 columns), so the old files
// start from the frozen v7 schema (test/fixtures/v7/schema_v7.sql) and are
// stripped from there, like test/core/db/migration_v8/legacy_chain_test.dart.
import 'dart:io';

import 'package:sqlite3/sqlite3.dart' as sql;

/// A file of the frozen v7 schema without data (`user_version` 7) in [dir].
File v7SchemaFile(Directory dir, String name) {
  final f = File('${dir.path}${Platform.pathSeparator}$name');
  final c = sql.sqlite3.open(f.path);
  try {
    c.execute(File('test/fixtures/v7/schema_v7.sql').readAsStringSync());
    c.execute('PRAGMA user_version = 7');
  } finally {
    c.dispose();
  }
  return f;
}

/// Runs [statements] on the closed file [f] (raw SQL, no triggers of the
/// app's connection).
void rawExec(File f, List<String> statements, [List<List<Object?>> args = const []]) {
  final c = sql.sqlite3.open(f.path);
  try {
    for (final (i, s) in statements.indexed) {
      c.execute(s, i < args.length ? args[i] : const []);
    }
  } finally {
    c.dispose();
  }
}
