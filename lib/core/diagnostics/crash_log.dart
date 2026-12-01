// Local crash log, stage 1 of the own crash pipeline (SA ПР‑127, §10.4):
// uncaught Flutter, platform and zone errors become JSON lines in
// `<dataDir>/logs/crash.log` (rotated at 1 MB, 3 files kept). Nothing leaves
// the machine: the owner saves the log from «О программе» and sends it to
// support. An external crash service (РВ‑09) needs the owner's decision.
//
// Personal data is scrubbed before anything is written: e-mail addresses,
// runs of 9+ digits (phones, card and account numbers), tokens after
// `refresh_token` / `Bearer` and the user name in home folder paths. Writing never throws: a broken folder, a full
// disk or a locked file only lose the line.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_version.g.dart';
import '../platform/platform_info.dart';

/// Where an error was caught.
abstract final class CrashKinds {
  static const flutter = 'flutter';
  static const platform = 'platform';
  static const zone = 'zone';

  /// Caught and shown to the user, recorded so a release build can still be
  /// diagnosed (e.g. a failed product photo pick).
  static const handled = 'handled';
}

class CrashLog {
  /// [dir] is the `logs` folder (created on the first write); null keeps
  /// nothing (the handlers still forward to the previous ones).
  CrashLog(this.dir, {DateTime Function()? clock, String? os, this.maxBytes = 1024 * 1024, this.keepFiles = 3})
      : _clock = clock ?? DateTime.now,
        os = os ?? _os();

  final Directory? dir;
  final DateTime Function() _clock;

  /// Operating system line written with every entry.
  final String os;

  /// Size at which crash.log is rotated.
  final int maxBytes;

  /// Files kept: crash.log, crash.log.1 … crash.log.(keepFiles−1).
  final int keepFiles;

  static const fileName = 'crash.log';

  /// Frames of a stack trace kept per entry.
  static const maxFrames = 50;

  /// Longest message kept per entry.
  static const maxMessage = 2000;

  /// The log of this process (set by [install]).
  static CrashLog? instance;

  static String _os() => PlatformInfo.osLabel();

  File? get file => dir == null ? null : File('${dir!.path}${Platform.pathSeparator}$fileName');

  File _rotated(int i) => File('${file!.path}.$i');

  /// All log files, newest first (existing ones only).
  List<File> files() {
    final f = file;
    if (f == null) return const [];
    return [
      for (final x in [f, for (var i = 1; i < keepFiles; i++) _rotated(i)])
        if (x.existsSync()) x,
    ];
  }

  /// Installs the handlers: [FlutterError.onError] (then the previous
  /// handler, so the console output stays) and
  /// [PlatformDispatcher.onError] (handled: returns true). main() wraps the
  /// app in `runZonedGuarded(…, log.recordZone)`.
  void install() {
    instance = this;
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      record(details.exception, details.stack, kind: CrashKinds.flutter, context: details.context?.toString());
      previous?.call(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      record(error, stack, kind: CrashKinds.platform);
      return true;
    };
  }

  /// `runZonedGuarded` error callback.
  void recordZone(Object error, StackTrace stack) {
    record(error, stack, kind: CrashKinds.zone);
    debugPrint('Uncaught: $error\n$stack');
  }

  /// Appends one JSON line; never throws. Returns whether it was written.
  bool record(Object error, StackTrace? stack, {String kind = CrashKinds.zone, String? context}) {
    try {
      if (!canWrite) return false;
      var message = scrub('${error.runtimeType}: $error');
      if (context != null && context.isNotEmpty) message = '$message (${scrub(context)})';
      if (message.length > maxMessage) message = message.substring(0, maxMessage);
      final line = jsonEncode({
        'at': _clock().toUtc().toIso8601String(),
        'version': kAppVersion,
        'build': kAppBuild,
        'schema': kSchemaVersion,
        'os': os,
        'kind': kind,
        'message': message,
        'stack': stackFrames(stack),
      });
      return appendLine(line);
    } catch (_) {
      return false;
    }
  }

  /// Whether [record] has somewhere to write ([dir] set; the web log
  /// always).
  @protected
  bool get canWrite => file != null;

  /// Stores one JSON line (crash.log with rotation; the web build keeps a
  /// ring in localStorage, crash_log_web.dart). May throw.
  @protected
  bool appendLine(String line) {
    final f = file!;
    dir!.createSync(recursive: true);
    _rotateIfNeeded(f, line.length + 1);
    f.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
    return true;
  }

  /// Every stored line, oldest first.
  @protected
  Future<List<String>> readLines() async {
    final lines = <String>[];
    for (final f in files().reversed) {
      lines.addAll((await f.readAsLines()).where((l) => l.trim().isNotEmpty));
    }
    return lines;
  }

  void _rotateIfNeeded(File f, int incoming) {
    if (!f.existsSync() || f.lengthSync() + incoming <= maxBytes) return;
    final last = _rotated(keepFiles - 1);
    if (last.existsSync()) last.deleteSync();
    for (var i = keepFiles - 2; i >= 1; i--) {
      final from = _rotated(i);
      if (from.existsSync()) from.renameSync(_rotated(i + 1).path);
    }
    if (keepFiles > 1) {
      f.renameSync(_rotated(1).path);
    } else {
      f.deleteSync();
    }
  }

  /// The first [maxFrames] frames of [stack], scrubbed.
  static List<String> stackFrames(StackTrace? stack, {int max = maxFrames}) {
    if (stack == null) return const [];
    return [
      for (final l in stack.toString().split('\n').where((l) => l.trim().isNotEmpty).take(max)) scrub(l.trimRight()),
    ];
  }

  static final _email = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}');
  static final _digits = RegExp(r'\d{9,}');
  static final _refresh = RegExp(r'''(refresh_?token["']?\s*[:=]?\s*["']?)[^\s"'&,;}]+''', caseSensitive: false);
  static final _bearer = RegExp(r'(Bearer\s+)[A-Za-z0-9._~+/=-]+', caseSensitive: false);
  static final _homeDir = RegExp(r'([\\/](?:Users|home)[\\/])[^\\/:*?"<>|\r\n]+', caseSensitive: false);

  /// Removes personal data and secrets from [text].
  static String scrub(String text) => text
      .replaceAllMapped(_refresh, (m) => '${m[1]}<redacted>')
      .replaceAllMapped(_bearer, (m) => '${m[1]}<redacted>')
      .replaceAllMapped(_homeDir, (m) => '${m[1]}<user>')
      .replaceAll(_email, '<email>')
      .replaceAll(_digits, '<digits>');

  /// Entries written at or after [since] (all files).
  Future<int> countSince(DateTime since) async {
    var n = 0;
    try {
      for (final l in await readLines()) {
        try {
          final j = jsonDecode(l);
          final at = j is Map && j['at'] is String ? DateTime.tryParse(j['at'] as String) : null;
          if (at != null && !at.isBefore(since.toUtc())) n++;
        } on FormatException {
          // a torn line (power loss mid-write): skipped
        }
      }
    } catch (_) {}
    return n;
  }

  /// Writes all entries, oldest first, to [path]; returns the number of
  /// lines written.
  Future<int> exportTo(String path) async {
    final out = await exportText();
    await File(path).writeAsString(out.text, flush: true);
    return out.lines;
  }

  /// All entries, oldest first, as the text of a log file (the web build
  /// downloads it).
  Future<({String text, int lines})> exportText() async {
    final lines = await readLines();
    return (text: lines.isEmpty ? '' : '${lines.join('\n')}\n', lines: lines.length);
  }

  /// Deletes every log file.
  Future<void> clear() async {
    for (final f in files()) {
      try {
        await f.delete();
      } catch (_) {}
    }
  }
}

/// The crash log of this process (null in tests unless overridden).
final crashLogProvider = Provider<CrashLog?>((ref) => CrashLog.instance);
