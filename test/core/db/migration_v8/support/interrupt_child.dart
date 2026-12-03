// Child process of the interruption test (E5 G1b, interruption_test.dart):
// runs the v8 migration step on the file args[0] through plain sqlite3 (no
// Flutter), writes the marker args[1] in the middle of the transaction (after
// M2) and waits there until the parent kills the process.
import 'dart:io';

import 'package:dreampos/core/db/migration/v8/inputs.dart';
import 'package:dreampos/core/db/migration/v8/sqlite3_sql.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:sqlite3/sqlite3.dart';

Future<void> main(List<String> args) async {
  final db = sqlite3.open(args[0]);
  registerSqlFunctions(db);
  final marker = File(args[1]);
  await runV8OnConnection(
    db,
    V8MigrationInputs(
      orgId: '018f0000-0000-7000-8000-0000000000cc',
      afterStep: {
        'M2': (_) async {
          marker.writeAsStringSync('inside the transaction');
          await Future<void>.delayed(const Duration(hours: 1));
        },
      },
    ),
  );
  stderr.writeln('the parent did not kill this process');
  exit(3);
}
