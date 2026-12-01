import 'dart:typed_data';

import 'web_db.dart';

/// Only the web build has a browser database.
Future<bool> applyPendingWebRestore() async => false;

/// Only the web build has a browser database.
Future<Uint8List?> exportWebDatabase() async => null;

/// Only the web build has a browser database.
Future<String?> verifyWebRestoreBytes(Uint8List bytes) async => WebDb.checkRestoreBytes(bytes);

/// Only the web build has a browser database.
Future<void> stageWebRestore(Uint8List bytes) async => throw UnsupportedError('browser build only');

/// Only the web build has a browser database.
Future<void> webRestoreDone() async {}

/// Only the web build has a browser database.
Future<bool> hasStagedWebRestore() async => false;

/// Only the web build has a browser database.
Future<void> cancelStagedWebRestore() async {}

/// Only the web build has a browser database.
String? webRestoreResult() => null;

/// Only the web build has a browser database.
void clearWebRestoreResult() {}

/// Only the web build has a browser database.
Future<List<BeforeRestoreCopy>> beforeRestoreCopies() async => const [];

/// Only the web build has a browser database.
Future<Uint8List?> readBeforeRestoreCopy(String key) async => null;

/// Only the web build has a browser database.
Future<void> deleteBeforeRestoreCopy(String key) async {}

/// Only the web build scrubs database bytes in memory (native builds attach
/// the backup file instead).
Future<Uint8List> scrubDatabaseBytes(Uint8List bytes, List<String> keys, {bool checkIntegrity = true}) async =>
    throw UnsupportedError('browser build only');
