// Loads the frozen v7 / v4 fixtures (E5 G1a) into temporary SQLite files.
//
// A v7 fixture is data only (test/fixtures/v7/<name>.sql): the loader creates
// the tables and indexes of test/fixtures/v7/schema_v7.sql, runs the INSERT
// dump (which ends with PRAGMA user_version = 7), then creates the triggers —
// so loading writes no outbox rows. A v4 fixture (test/fixtures/v4/<name>.sql)
// is a whole file: schema and data. Only temporary directories are used.
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

const v7FixtureDir = 'test/fixtures/v7';
const v4FixtureDir = 'test/fixtures/v4';

/// Every v7 fixture (DB §4.6, ROADMAP §6.9; E5_SCHEMA_FREEZE §6).
const v7Fixtures = [
  'empty',
  'demo',
  'rich',
  'rich_requires_limit',
  'rich_kg',
  'rich_no_loyalty',
  'backoffice',
  'connected',
  'orphan_notnull',
];

/// Fixtures with dangling references on purpose (`foreign_key_check` is not
/// empty): the rich family and the NOT NULL orphan.
const fixturesWithDanglingRefs = {'rich', 'rich_requires_limit', 'rich_kg', 'rich_no_loyalty', 'orphan_notnull'};

/// The v4 files of the upgrade chain.
const v4Fixtures = ['basic', 'gift'];

/// The CREATE statements of schema_v7.sql, in file order.
List<String> schemaV7Statements() => [
      for (final l in File('$v7FixtureDir/schema_v7.sql').readAsLinesSync())
        if (l.isNotEmpty && !l.startsWith('--')) l.substring(0, l.length - 1),
    ];

/// A fresh temporary directory (deleted after the test).
Directory fixtureTempDir() {
  final d = Directory.systemTemp.createTempSync('dreampos_fixture_');
  _dirs.add(d);
  return d;
}

final _dirs = <Directory>[];

/// Deletes the directories made by [fixtureTempDir].
void deleteFixtureTempDirs() {
  for (final d in _dirs) {
    try {
      d.deleteSync(recursive: true);
    } catch (_) {
      // a file may still be open on Windows; the system temp is cleaned later
    }
  }
  _dirs.clear();
}

/// Loads the v7 fixture [name] into `<dir>/<name>.sqlite` (user_version 7).
File loadV7Fixture(String name, [Directory? dir]) {
  final file = File('${(dir ?? fixtureTempDir()).path}${Platform.pathSeparator}$name.sqlite');
  final schema = schemaV7Statements();
  final db = sql.sqlite3.open(file.path);
  try {
    db.execute('BEGIN');
    for (final s in schema.where((s) => !s.startsWith('CREATE TRIGGER'))) {
      db.execute(s);
    }
    db.execute(File('$v7FixtureDir/$name.sql').readAsStringSync());
    for (final s in schema.where((s) => s.startsWith('CREATE TRIGGER'))) {
      db.execute(s);
    }
    db.execute('COMMIT');
  } finally {
    db.dispose();
  }
  return file;
}

/// Loads the whole-file v4 fixture [name] into `<dir>/v4_<name>.sqlite`.
File loadV4Fixture(String name, [Directory? dir]) {
  final file = File('${(dir ?? fixtureTempDir()).path}${Platform.pathSeparator}v4_$name.sqlite');
  final db = sql.sqlite3.open(file.path);
  try {
    db.execute(File('$v4FixtureDir/$name.sql').readAsStringSync());
  } finally {
    db.dispose();
  }
  return file;
}

/// `<fixture>.truth.json` of [dir].
Map<String, Object?> readTruthFile(String name, {String dir = v7FixtureDir}) =>
    (jsonDecode(File('$dir/$name.truth.json').readAsStringSync()) as Map).cast();

/// The application database over a loaded fixture file.
AppDatabase openFixture(File file) => AppDatabase(NativeDatabase(file, setup: registerSqlFunctions));
