// Harness of the v7 -> v8 migration tests (E5 G1b, E5_SCHEMA_FREEZE §4, §6;
// DB §4.6): fixtures migrated through AppDatabase with fixed inputs, raw
// (sqlite3) dumps and hashes of files, schema signatures. Temp dirs only.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import 'fixture_loader.dart';

/// Organization id injected for the standalone fixtures (Р-24: tests pass it).
const fixtureOrgId = '018f0000-0000-7000-8000-0000000000aa';

/// Fixed clock of the device's own rows.
final fixtureNow = DateTime.utc(2026, 12, 1, 9);

/// Inputs of a test migration (fixed org id and clock).
V8MigrationInputs fixtureInputs({
  String? thisRegister,
  String? failAt,
  Map<String, MigrationHook> afterStep = const {},
  Future<void> Function()? afterCommit,
  void Function(MigrationReport report)? onReport,
  String? orgId = fixtureOrgId,
  Future<void> Function(String reason)? backup,
}) =>
    V8MigrationInputs(
      orgId: orgId,
      thisRegister: thisRegister,
      deviceName: 'Test PC',
      platform: 'windows',
      appVersion: 'test',
      now: () => fixtureNow,
      failAt: failAt,
      afterStep: afterStep,
      afterCommit: afterCommit,
      onReport: onReport,
      backupBeforeLevelRerun: backup,
    );

/// AppDatabase over [file] with [inputs].
AppDatabase openWith(File file, V8MigrationInputs inputs) =>
    AppDatabase(NativeDatabase(file, setup: registerSqlFunctions), inputs);

/// Opens [db] (runs the migration); returns the error the open threw.
Future<Object?> openError(AppDatabase db) async {
  try {
    await db.customSelect('SELECT 1').get();
    return null;
  } catch (e) {
    return e;
  }
}

/// Loads the v7 fixture [name], migrates it and returns the open database.
Future<(File, AppDatabase)> migrated(String name, {V8MigrationInputs? inputs, Directory? dir}) async {
  final f = loadV7Fixture(name, dir);
  final db = openWith(f, inputs ?? fixtureInputs());
  final err = await openError(db);
  if (err != null) throw err;
  return (f, db);
}

/// SHA-256 of a file (null when it does not exist).
String? fileHash(String path) {
  final f = File(path);
  return f.existsSync() ? sha256.convert(f.readAsBytesSync()).toString() : null;
}

/// `PRAGMA user_version` of a closed file.
int userVersionOf(File f) {
  final c = sql.sqlite3.open(f.path, mode: sql.OpenMode.readOnly);
  try {
    return c.userVersion;
  } finally {
    c.dispose();
  }
}

/// The CREATE statements of a closed file in schema_v7.sql order (tables,
/// indexes, triggers; rowid order inside each kind).
List<String> rawSchema(File f) {
  final c = sql.sqlite3.open(f.path, mode: sql.OpenMode.readOnly);
  try {
    return [
      for (final r in c.select("SELECT sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%' "
          "ORDER BY CASE type WHEN 'table' THEN 0 WHEN 'index' THEN 1 ELSE 2 END, rowid"))
        r['sql'] as String,
    ];
  } finally {
    c.dispose();
  }
}

/// Every row of every table of a closed file, sorted (a data dump that does
/// not depend on rowids). [skip]: tables left out.
Map<String, List<String>> rawDump(File f, {Set<String> skip = const {}}) {
  final c = sql.sqlite3.open(f.path, mode: sql.OpenMode.readOnly);
  try {
    final out = <String, List<String>>{};
    for (final t in c.select("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' "
        'ORDER BY name')) {
      final name = t['name'] as String;
      if (skip.contains(name)) continue;
      out[name] = [for (final r in c.select('SELECT * FROM "$name"')) jsonEncode(r)]..sort();
    }
    return out;
  } finally {
    c.dispose();
  }
}

/// Rows of [table] of an open database.
Future<List<Map<String, Object?>>> rows(GeneratedDatabase db, String sql, [List<Object?> args = const []]) async =>
    [for (final r in await db.customSelect(sql, variables: [for (final a in args) Variable(a)]).get()) r.data];

/// Tables (columns as a set: name, type, NOT NULL, default, PK; foreign
/// keys), indexes (name, unique, columns, condition) and triggers by their SQL
/// (E5_SCHEMA_FREEZE §6.2: column order is ignored, ADD COLUMN appends).
Future<Map<String, Object?>> schemaSignature(GeneratedDatabase db) async {
  Future<List<Map<String, Object?>>> q(String s) async => [for (final r in await db.customSelect(s).get()) r.data];
  final out = <String, Object?>{};
  for (final t in await q("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name")) {
    final n = t['name']! as String;
    out['table $n'] = {
      'columns': ([
        for (final c in await q('PRAGMA table_info("$n")'))
          '${c['name']} ${c['type']} notnull=${c['notnull']} default=${c['dflt_value']} pk=${c['pk']}',
      ]..sort()),
      'fks': ([
        for (final f in await q('PRAGMA foreign_key_list("$n")')) '${f['from']} -> ${f['table']}.${f['to']}',
      ]..sort()),
    };
  }
  for (final i in await q("SELECT type, name, sql FROM sqlite_master WHERE type IN ('index', 'trigger') "
      'AND sql IS NOT NULL ORDER BY type, name')) {
    out['${i['type']} ${i['name']}'] = (i['sql'] as String).replaceAll('IF NOT EXISTS ', '');
  }
  return out;
}

/// Schema signature of a fresh v8 database (onCreate).
Future<Map<String, Object?>> onCreateSignature() async {
  final fresh = AppDatabase(NativeDatabase.memory(setup: registerSqlFunctions));
  try {
    await fresh.customSelect('SELECT 1').get();
    return await schemaSignature(fresh);
  } finally {
    await fresh.close();
  }
}

/// Differences of two signatures (empty when equal).
List<String> signatureDiff(Map<String, Object?> a, Map<String, Object?> b) => [
      for (final k in {...a.keys, ...b.keys}.toList()..sort())
        if (jsonEncode(a[k]) != jsonEncode(b[k])) '$k:\n  migrated: ${a[k]}\n  onCreate: ${b[k]}',
    ];

/// The v7 file state that a failed / refused migration must leave: version
/// 7, exactly the frozen v7 schema, the same data as [pristine].
void expectValidV7(File f, Map<String, List<String>> pristine, void Function(Object?, Object?, String) expectEq) {
  expectEq(userVersionOf(f), 7, 'user_version');
  expectEq(rawSchema(f), schemaV7Statements(), 'schema = schema_v7.sql');
  final now = rawDump(f);
  expectEq(jsonEncode(now), jsonEncode(pristine), 'data dump');
}
