import 'dart:io';

import '../db/db_location.dart';
import 'crash_log.dart';

/// `<dataDir>/logs/crash.log` (no folder: a log that keeps nothing).
Future<CrashLog> createCrashLog() async {
  Directory? logs;
  try {
    logs = Directory('${(await DbLocation.dataDir()).path}${Platform.pathSeparator}logs');
  } catch (_) {}
  return CrashLog(logs);
}
