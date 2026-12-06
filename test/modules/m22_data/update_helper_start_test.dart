// The Windows update helper must survive its start (owner, 2026-12-06: «в
// Windows при нажатии «Обновить» версия выкидывает и не обновляется»).
// Up to 1.1.8 the helper `powershell.exe` was started DETACHED (no console):
// it ended while its console host started (event log 40961 without 40962),
// so the till closed, no installer ran and nothing started the till again.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dreampos/modules/m22_data/application/updater.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// A process that ends when [exit] completes.
class _FakeProcess implements Process {
  _FakeProcess(this.exit);
  final Future<int> exit;
  final _in = StreamController<List<int>>();
  @override
  Future<int> get exitCode => exit;
  @override
  Stream<List<int>> get stdout => const Stream.empty();
  @override
  Stream<List<int>> get stderr => const Stream.empty();
  @override
  IOSink get stdin => IOSink(_in.sink);
  @override
  int get pid => 4242;
  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) => true;
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('upd_helper'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('the helper is never started detached', () {
    expect(Updater.helperStartMode, isNot(ProcessStartMode.detached));
    expect(Updater.helperStartMode, isNot(ProcessStartMode.detachedWithStdio));
  });

  test('a helper still running after the grace: started, script written, arguments in order', () async {
    final setup = p.join(tmp.path, 'DreamPOS-setup-1.1.9.exe');
    final calls = <(String, List<String>, ProcessStartMode)>[];
    final never = Completer<int>();
    await Updater.startHelper(setup, Updater.silentArgs,
        start: (exe, args, {ProcessStartMode mode = ProcessStartMode.normal}) async {
          calls.add((exe, args, mode));
          return _FakeProcess(never.future);
        },
        grace: const Duration(milliseconds: 50),
        app: r'C:\Program Files\Dream Dev\DreamPOS\dreampos.exe',
        oldPid: 777);
    final (exe, args, mode) = calls.single;
    expect(exe, 'powershell.exe');
    expect(mode, ProcessStartMode.normal);
    final script = p.join(tmp.path, 'dreampos-update.ps1');
    expect(File(script).readAsStringSync(), Updater.relaunchScript);
    expect(args.sublist(args.indexOf('-File'), args.indexOf('-File') + 2), ['-File', script]);
    expect(args[args.indexOf('-Setup') + 1], setup);
    expect(args[args.indexOf('-SetupArgs') + 1], Updater.silentArgs.join(' '));
    expect(args[args.indexOf('-App') + 1], r'C:\Program Files\Dream Dev\DreamPOS\dreampos.exe');
    expect(args[args.indexOf('-AppId') + 1], Updater.installerAppId);
    expect(args[args.indexOf('-OldPid') + 1], '777');
  });

  test('a helper that ends at once is an error: the till stays open (no exit)', () async {
    final setup = p.join(tmp.path, 'DreamPOS-setup-1.1.9.exe');
    await expectLater(
        Updater.startHelper(setup, Updater.silentArgs,
            start: (exe, args, {ProcessStartMode mode = ProcessStartMode.normal}) async => _FakeProcess(Future.value(-1)),
            grace: const Duration(seconds: 1)),
        throwsA(isA<ProcessException>().having((e) => e.errorCode, 'code', -1)));
  });

  test('Windows: the real helper outlives the grace, waits for the till, logs what happened', () async {
    // The installer is missing (Start-Process fails without any elevation
    // prompt), the till to wait for is this test process, and the till to
    // start again does not exist: nothing visible happens on the machine.
    final setup = p.join(tmp.path, 'missing-setup.exe');
    final started = <Process>[];
    await Updater.startHelper(setup, Updater.silentArgs,
        start: (exe, args, {ProcessStartMode mode = ProcessStartMode.normal}) async {
          final proc = await Process.start(exe, args, mode: mode);
          started.add(proc);
          return proc;
        },
        app: p.join(tmp.path, 'missing-till.exe'),
        oldPid: pid);
    final helper = started.single;
    try {
      final log = File(p.join(tmp.path, 'dreampos-update.log'));
      for (var i = 0; i < 100 && !(log.existsSync() && log.readAsStringSync().contains('installer not started')); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final text = utf8.decode(log.readAsBytesSync(), allowMalformed: true);
      expect(text, contains('start: setup=$setup'));
      expect(text, contains('installer not started'));
      // Still waiting for this «till» to exit.
      expect(await helper.exitCode.then<int?>((c) => c).timeout(const Duration(milliseconds: 500), onTimeout: () => null),
          isNull);
    } finally {
      helper.kill();
      await helper.exitCode.timeout(const Duration(seconds: 10), onTimeout: () => -1);
    }
  }, skip: !Platform.isWindows, timeout: const Timeout(Duration(seconds: 60)));
}
