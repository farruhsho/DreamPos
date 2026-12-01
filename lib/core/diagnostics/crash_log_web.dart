import 'dart:convert';

import '../platform/browser_storage.dart';
import 'crash_log.dart';

/// The browser crash log.
Future<CrashLog> createCrashLog() async => WebCrashLog();

/// Crash log of the web build: the JSON lines in localStorage
/// (`dreampos.crash`), the oldest dropped above [maxBytes]. «Сохранить
/// журнал» downloads them ([CrashLog.exportText]).
class WebCrashLog extends CrashLog {
  WebCrashLog({super.clock, super.os, super.maxBytes = 256 * 1024}) : super(null);

  static const key = 'dreampos.crash';

  List<String> _lines() {
    final raw = LocalKv.get(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final j = jsonDecode(raw);
      return j is List ? [for (final l in j) if (l is String) l] : [];
    } on FormatException {
      return [];
    }
  }

  @override
  bool get canWrite => true;

  @override
  bool appendLine(String line) {
    final lines = [..._lines(), line];
    var size = lines.fold<int>(0, (n, l) => n + l.length + 1);
    while (lines.length > 1 && size > maxBytes) {
      size -= lines.removeAt(0).length + 1;
    }
    return LocalKv.set(key, jsonEncode(lines));
  }

  @override
  Future<List<String>> readLines() async => _lines();

  @override
  Future<void> clear() async => LocalKv.remove(key);
}
