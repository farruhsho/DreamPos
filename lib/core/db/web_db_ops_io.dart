import 'dart:typed_data';

/// Only the web build has a browser database.
Future<bool> applyPendingWebRestore() async => false;

/// Only the web build has a browser database.
Future<Uint8List?> exportWebDatabase() async => null;

/// Only the web build has a browser database.
Future<void> stageWebRestore(Uint8List bytes) async => throw UnsupportedError('browser build only');

/// Only the web build has a browser database.
Future<void> webRestoreDone() async {}
