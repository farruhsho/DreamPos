// The web build cannot read user_version before opening the database: the
// migration itself refuses a database of a newer build (it never writes the
// lower version back) and bootstrap shows the blocking screen.
import 'package:drift/native.dart';
import 'package:dreampos/app/bootstrap.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:dreampos/core/money.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

void main() {
  late CurrencyConfig saved;
  setUp(() => saved = Money.currency);
  tearDown(() => Money.currency = saved);

  test('a newer database opened without the file check blocks and keeps its version', () async {
    final raw = sql.sqlite3.openInMemory();
    addTearDown(raw.dispose);
    raw.execute('CREATE TABLE t (x)');
    raw.userVersion = 9;
    SharedPreferences.setMockInitialValues({});
    final boot = await bootstrap(
      applyRestore: () async => false,
      checkDb: () async => throw UnsupportedError('no file in a browser'),
      openDb: () =>
          AppDatabase(NativeDatabase.opened(raw, setup: registerSqlFunctions, closeUnderlyingOnClose: false)),
    );
    expect(boot.blocked, isTrue);
    expect(boot.newerSchema, 9);
    expect(boot.db, isNull);
    expect(raw.userVersion, 9);
  });
}
