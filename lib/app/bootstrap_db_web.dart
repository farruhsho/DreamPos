// Web build: a browser database cannot be read before it is opened, so
// there is no pre-open check. A database written by a newer build is
// refused by `AppDatabase.migration` (NewerDatabaseException in onUpgrade),
// which bootstrap turns into the same blocking screen.
import 'dart:io' show Directory, File;

import 'bootstrap.dart' show DbFileCheck, DbFileState;

Future<DbFileCheck> checkDatabaseFile({
  required String dbPath,
  required Future<Directory> Function() backupsDir,
  int? schemaVersion,
  String? version,
  DateTime? now,
}) async =>
    (state: DbFileState.unreadable, userVersion: null, backup: null);

File vacuumIntoReadOnly(String source, String target) =>
    throw UnsupportedError('VACUUM INTO a file is not available in the browser build');

/// Nothing to check before opening in a browser.
Future<DbFileCheck> defaultCheckDatabase() async => (state: DbFileState.unreadable, userVersion: null, backup: null);
