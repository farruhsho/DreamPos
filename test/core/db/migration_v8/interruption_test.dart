// Interruption (E5 G1b; DB §4.1 п. 1, §4.5): the process is killed in the
// middle of the migration transaction; on the next open SQLite rolls the
// journal back and the file is the v7 file it was — version 7, exactly the
// v7 schema, the same data. The migration then runs again normally.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sql;

import 'fixture_loader.dart';
import 'harness.dart';

/// The `dart` of the SDK that runs this test (flutter_tester lives in
/// `<flutter>/bin/cache/artifacts/engine/<platform>/`).
String? _dartExecutable() {
  final exe = Platform.isWindows ? 'dart.exe' : 'dart';
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 6; i++) {
    final c = File(p.join(dir.path, 'dart-sdk', 'bin', exe));
    if (c.existsSync()) return c.path;
    final d = File(p.join(dir.path, 'cache', 'dart-sdk', 'bin', exe));
    if (d.existsSync()) return d.path;
    dir = dir.parent;
  }
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final c = File(p.join(root, 'bin', 'cache', 'dart-sdk', 'bin', exe));
    if (c.existsSync()) return c.path;
  }
  return null;
}

void main() {
  tearDownAll(deleteFixtureTempDirs);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('a process killed inside the migration transaction leaves a valid v7 file', () async {
    final dart = _dartExecutable();
    expect(dart, isNotNull, reason: 'the Dart SDK next to ${Platform.resolvedExecutable}');
    final f = loadV7Fixture('rich');
    final pristine = rawDump(f);
    final marker = File('${f.path}.marker');
    final proc = await Process.start(
        dart!, ['test/core/db/migration_v8/support/interrupt_child.dart', f.path, marker.path],
        workingDirectory: Directory.current.path);
    final err = StringBuffer();
    proc.stderr.transform(utf8.decoder).listen(err.write);
    final deadline = DateTime.now().add(const Duration(minutes: 3));
    while (!marker.existsSync()) {
      if (DateTime.now().isAfter(deadline)) {
        proc.kill(ProcessSignal.sigkill);
        fail('the child never reached the middle of the migration: $err');
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(File('${f.path}-journal').existsSync(), isTrue, reason: 'the transaction is open');
    proc.kill(ProcessSignal.sigkill);
    await proc.exitCode;
    // the next connection rolls the hot journal back
    final rw = sql.sqlite3.open(f.path);
    rw.select('SELECT COUNT(*) FROM sqlite_master');
    rw.dispose();
    expectValidV7(f, pristine, (a, b, r) => expect(a, b, reason: r));
    // and the migration runs normally afterwards
    final db = openWith(f, fixtureInputs());
    expect(await openError(db), isNull);
    await db.close();
    expect(userVersionOf(f), 8);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
