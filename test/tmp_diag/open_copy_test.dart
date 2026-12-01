import 'dart:io';
import 'package:drift/native.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('open real v2 copy', () async {
    final f = File('C:/Users/Farruh/AppData/Local/Temp/claude/401a8f806f84d21e/53169e31-59f8-495f-89a3-dffa36330c8a/scratchpad/dbcopy/dreampos.sqlite');
    final db = AppDatabase(NativeDatabase(f, setup: registerSqlFunctions));
    try {
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      print('user_version after open: ${v.data}');
      print('users: ${(await db.select(db.users).get()).length}');
      print('setup_done: ${await db.getSetting('setup_done')}');
    } catch (e, st) {
      print('OPEN FAILED: $e\n$st');
      rethrow;
    } finally {
      await db.close();
    }
  });
}
