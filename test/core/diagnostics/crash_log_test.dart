// SA ПР‑127 stage 1 (W40): local crash log — JSON lines, rotation at the
// size limit keeping 3 files, scrubbing of personal data, the Flutter /
// platform handlers, and no exception ever escapes.
import 'dart:convert';
import 'dart:io';

import 'package:dreampos/core/app_version.g.dart';
import 'package:dreampos/core/diagnostics/crash_log.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('dreampos_crash'));
  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  Directory logs() => Directory(p.join(tmp.path, 'logs'));

  test('one JSON line with the required fields', () {
    final log = CrashLog(logs(), clock: () => DateTime.utc(2026, 12, 1, 10), os: 'windows 11');
    expect(log.record(StateError('boom'), StackTrace.current, kind: CrashKinds.zone), isTrue);
    final lines = log.file!.readAsLinesSync();
    expect(lines, hasLength(1));
    final j = jsonDecode(lines.single) as Map<String, Object?>;
    expect(j.keys, containsAll(['at', 'version', 'build', 'schema', 'os', 'kind', 'message', 'stack']));
    expect(j['at'], '2026-12-01T10:00:00.000Z');
    expect([j['version'], j['build'], j['schema']], [kAppVersion, kAppBuild, kSchemaVersion]);
    expect(j['os'], 'windows 11');
    expect(j['kind'], 'zone');
    expect(j['message'], 'StateError: Bad state: boom');
    expect((j['stack'] as List), isNotEmpty);
  });

  test('stack is cut to 50 frames, long messages are cut', () {
    final frames = List.generate(80, (i) => '#$i      f$i (package:x/y.dart:$i:1)').join('\n');
    expect(CrashLog.stackFrames(StackTrace.fromString(frames)), hasLength(CrashLog.maxFrames));
    final log = CrashLog(logs());
    log.record(Exception('x' * 5000), null);
    final j = jsonDecode(log.file!.readAsLinesSync().single) as Map;
    expect((j['message'] as String).length, CrashLog.maxMessage);
    expect(j['stack'], isEmpty);
  });

  test('scrubbing: e-mails, long digit runs, refresh tokens, Bearer tokens', () {
    const raw = 'user owner@shop.uz phone 998901234567 card 4111111111111111 '
        'body {"refresh_token":"AMf-vBx9_secret"} grant_type=refresh_token&refresh_token=AMf-abc.def '
        'Authorization: Bearer eyJhbGciOi.payload.sig, receipt A-15 qty 12345678';
    final s = CrashLog.scrub(raw);
    for (final leak in ['owner@shop.uz', '998901234567', '4111111111111111', 'AMf-vBx9_secret', 'AMf-abc.def', 'eyJhbGciOi']) {
      expect(s, isNot(contains(leak)), reason: leak);
    }
    expect(s, contains('<email>'));
    expect(s, contains('<digits>'));
    expect(s, contains('Bearer <redacted>'));
    expect(s, contains('A-15'), reason: 'document numbers stay');
    expect(s, contains('12345678'), reason: 'runs shorter than 9 digits stay');

    final log = CrashLog(logs());
    log.record(Exception('sync failed for owner@shop.uz token Bearer abc.def'), StackTrace.fromString('#0 at 998901234567'));
    final text = log.file!.readAsStringSync();
    expect(text, isNot(contains('owner@shop.uz')));
    expect(text, isNot(contains('abc.def')));
    expect(text, isNot(contains('998901234567')));
  });

  test('scrubbing: the user name in home folder paths', () {
    final s = CrashLog.scrub(r"PathNotFoundException: path = 'C:\Users\Ivanov\Pictures\a.jpg' and /home/petrov/x.png");
    expect(s, isNot(contains('Ivanov')));
    expect(s, isNot(contains('petrov')));
    expect(s, contains(r'C:\Users\<user>\Pictures\a.jpg'));
    expect(s, contains('/home/<user>/x.png'));
    // a package path in a stack frame stays readable
    expect(CrashLog.scrub('package:dreampos/features/catalog/product_photo_field.dart:120'),
        'package:dreampos/features/catalog/product_photo_field.dart:120');
  });

  test('rotation at the size limit keeps 3 files', () async {
    final log = CrashLog(logs(), maxBytes: 2000);
    for (var i = 0; i < 60; i++) {
      log.record(Exception('error number $i ${'.' * 100}'), null);
    }
    final names = logs().listSync().map((e) => p.basename(e.path)).toSet();
    expect(names, {'crash.log', 'crash.log.1', 'crash.log.2'});
    for (final f in log.files()) {
      expect(f.lengthSync(), lessThanOrEqualTo(2000));
    }
    // the newest entry is in crash.log, the oldest kept ones in crash.log.2
    expect(log.file!.readAsStringSync(), contains('error number 59'));
    expect(File('${log.file!.path}.2').readAsStringSync(), isNot(contains('error number 0 ')));

    final out = p.join(tmp.path, 'export.log');
    final n = await log.exportTo(out);
    final exported = File(out).readAsLinesSync();
    expect(exported, hasLength(n));
    expect(exported.last, contains('error number 59'), reason: 'oldest first');
    await log.clear();
    expect(log.files(), isEmpty);
  });

  test('countSince counts the last days and skips torn lines', () async {
    var now = DateTime.utc(2026, 11, 1);
    final log = CrashLog(logs(), clock: () => now);
    log.record(Exception('old'), null);
    now = DateTime.utc(2026, 11, 28);
    log.record(Exception('new 1'), null);
    log.record(Exception('new 2'), null);
    log.file!.writeAsStringSync('{"at": "2026-11-29T00:0', mode: FileMode.append); // power loss mid-write
    expect(await log.countSince(DateTime.utc(2026, 11, 24)), 2);
  });

  test('a broken folder or no folder never throws', () {
    final file = File(p.join(tmp.path, 'not-a-dir'))..writeAsStringSync('x');
    final broken = CrashLog(Directory(file.path));
    expect(broken.record(Exception('x'), StackTrace.current), isFalse);
    expect(CrashLog(null).record(Exception('x'), null), isFalse);
    expect(CrashLog(null).files(), isEmpty);
  });

  testWidgets('installed handlers write a line and keep the previous handler', (tester) async {
    final prevFlutter = FlutterError.onError;
    final prevPlatform = PlatformDispatcher.instance.onError;
    final prevInstance = CrashLog.instance;
    final seen = <FlutterErrorDetails>[];
    FlutterError.onError = seen.add;
    addTearDown(() {
      FlutterError.onError = prevFlutter;
      PlatformDispatcher.instance.onError = prevPlatform;
      CrashLog.instance = prevInstance;
    });
    final log = CrashLog(logs())..install();
    expect(CrashLog.instance, same(log));

    FlutterError.onError!(FlutterErrorDetails(exception: Exception('layout for owner@shop.uz'), stack: StackTrace.current));
    expect(seen, hasLength(1), reason: 'the console handler still runs');
    expect(PlatformDispatcher.instance.onError!(StateError('async'), StackTrace.current), isTrue);
    log.recordZone(ArgumentError('zone'), StackTrace.current);

    final kinds = [for (final l in log.file!.readAsLinesSync()) (jsonDecode(l) as Map)['kind']];
    expect(kinds, ['flutter', 'platform', 'zone']);
    expect(log.file!.readAsStringSync(), isNot(contains('owner@shop.uz')));
  });
}
