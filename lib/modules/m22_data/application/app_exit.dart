// Leaving the process (a store switch restarts the app, an update install
// closes it): the open database is closed with a time limit, then the
// process ends or restarts. After a PIN session the close was seen to never
// complete on Windows (pending work of the open shell); an unbounded wait
// left the app running — on the old store after a switch, or next to the
// installer's relaunched copy after an update. Every write is already
// committed (SQLite WAL), so leaving without a finished close is safe.
import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;

/// How long the app waits for the open database to close before it exits
/// or restarts anyway.
const restartCloseTimeout = Duration(seconds: 3);

/// Runs [close] (the database's close) for at most [timeout]; errors and
/// a close that never completes are logged, never thrown.
Future<void> closeBounded(Future<void> Function() close, {Duration timeout = restartCloseTimeout}) async {
  try {
    await close().timeout(timeout);
  } catch (e) {
    debugPrint('Database not closed before leaving: $e');
  }
}
