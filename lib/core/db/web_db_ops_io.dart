import 'dart:typed_data';

/// Only the web build has a browser database.
Future<bool> applyPendingWebRestore() async => false;

/// Only the web build has a browser database.
Future<Uint8List?> exportWebDatabase() async => null;

/// Only the web build has a browser database.
Future<void> stageWebRestore(Uint8List bytes) async => throw UnsupportedError('browser build only');

/// Only the web build has a browser database.
Future<void> webRestoreDone() async {}

/// Only the web build has a browser database.
Future<bool> hasStagedWebRestore() async => false;

/// Only the web build has a browser database.
Future<void> cancelStagedWebRestore() async {}

/// Only the web build has a browser database.
Future<Uint8List?> beforeRestoreCopy() async => null;

/// Only the web build scrubs database bytes in memory (native builds attach
/// the backup file instead).
Future<Uint8List> scrubDatabaseBytes(Uint8List bytes, List<String> keys) async =>
    throw UnsupportedError('browser build only');
