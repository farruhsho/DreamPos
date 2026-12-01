// Platform-plus R2: appcast v2 (platform, package, zip entry, enforce, the
// `test` channel; the v1 format still parses), the Windows zip package
// (PowerShell Expand-Archive through an injected runner: arguments, entry
// missing, entry checksum, a found entry outside the folder), the Android
// path (entry copied by the device channel, «Install unknown apps» not
// granted, the system installer opened, the app keeps running), and the
// controller (device-local test channel, banner dismissal per version,
// `enforce: block` only for the release that says so).
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/env/app_env.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/modules/m22_data/application/backup_service.dart';
import 'package:dreampos/modules/m22_data/application/update_controller.dart';
import 'package:dreampos/modules/m22_data/application/updater.dart';
import 'package:dreampos/modules/m22_data/domain/update_manifest.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';

const _castUrl = 'https://updates.example.test/update/appcast.json';
final _hexA = 'a' * 64;
final _hexB = 'b' * 64;

Map<String, Object?> _rel({
  String version = '1.5.0',
  int build = 2,
  String channel = 'pilot',
  String? platform,
  String? package,
  String? entry,
  String? entrySha,
  String? sha,
  int? size,
  String? min,
  String? enforce,
  String url = 'https://updates.example.test/download/DreamPOS-setup-x64.zip',
}) =>
    {
      'version': version,
      'build': build,
      'channel': channel,
      'platform': ?platform,
      'package': ?package,
      'url': url,
      'sha256': sha ?? _hexA,
      'size': size ?? 10,
      'entry': ?entry,
      'entrySha256': ?entrySha,
      'minVersion': ?min,
      'enforce': ?enforce,
    };

void main() {
  group('appcast v2', () {
    test('platform, package, entry and enforce; v1 entries are Windows exe', () {
      final m = UpdateManifest.parse({
        'versions': [
          _rel(version: '1.0.1', channel: 'stable', url: 'https://u.example.test/a.exe'),
          _rel(platform: 'windows', package: 'zip', entry: 'DreamPOS-setup-1.5.0.exe', entrySha: _hexB.toUpperCase()),
          _rel(platform: 'android', package: 'zip', entry: 'DreamPOS-sklad.apk', entrySha: _hexB, enforce: 'block'),
          _rel(version: '1.4.0', platform: 'android'),
          {'version': '1.5.0', 'build': 2, 'channel': 'pilot', 'platform': 'web', 'url': 'https://u.example.test/app/'},
        ],
      });
      expect(m.releases, hasLength(5));
      final v1 = m.releases.singleWhere((r) => r.version == SemVer.parse('1.0.1'));
      expect((v1.platform, v1.package, v1.entry, v1.enforce),
          (UpdatePlatforms.windows, UpdatePackage.exe, null, UpdateEnforce.warn));
      expect(v1.installerSha256, _hexA);
      final win = m.releases.firstWhere((r) => r.platform == 'windows' && r.package == UpdatePackage.zip);
      expect(win.entry, 'DreamPOS-setup-1.5.0.exe');
      expect(win.installerSha256, _hexB, reason: 'the entry checksum, lower-cased');
      final apk = m.releases.firstWhere((r) => r.platform == 'android' && r.package == UpdatePackage.zip);
      expect(apk.enforce, UpdateEnforce.block);
      expect(m.releases.firstWhere((r) => r.version == SemVer.parse('1.4.0')).package, UpdatePackage.apk);
      final web = m.releases.firstWhere((r) => r.platform == 'web');
      expect((web.package, web.sha256, web.size), (UpdatePackage.web, '', 0));
    });

    test('invalid v2 entries are skipped, the rest stays', () {
      final bad = [
        _rel(platform: 'ios'),
        _rel(platform: 'windows', package: 'msix'),
        _rel(platform: 'windows', package: 'apk'),
        _rel(platform: 'android', package: 'exe'),
        _rel(platform: 'web', package: 'zip', entry: 'a.exe', entrySha: _hexB),
        _rel(platform: 'windows', package: 'zip'), // no entry
        _rel(platform: 'windows', package: 'zip', entry: 'a.exe'), // no entry checksum
        _rel(platform: 'windows', package: 'zip', entry: '../a.exe', entrySha: _hexB),
        _rel(platform: 'windows', package: 'zip', entry: r'sub\a.exe', entrySha: _hexB),
        _rel(platform: 'windows', package: 'zip', entry: 'sub/a.exe', entrySha: _hexB),
        _rel(platform: 'windows', package: 'zip', entry: 'C:a.exe', entrySha: _hexB),
        _rel(platform: 'windows', package: 'zip', entry: 'a.apk', entrySha: _hexB),
        _rel(platform: 'android', package: 'zip', entry: 'a.exe', entrySha: _hexB),
        _rel(channel: 'nightly'),
        _rel(platform: 'windows', size: 0),
      ];
      final m = UpdateManifest.parse({
        'versions': [...bad, _rel(version: '1.6.0', platform: 'windows')],
      });
      expect(m.releases.single.version, SemVer.parse('1.6.0'));
    });

    test('the test channel: test sees everything, pilot never sees test', () {
      expect(UpdateChannels.visibleFrom('test'), {'stable', 'beta', 'pilot', 'test'});
      expect(UpdateChannels.visibleFrom('pilot'), isNot(contains('test')));
      final m = UpdateManifest.parse({
        'versions': [
          _rel(version: '1.6.0', channel: 'test', platform: 'windows'),
          _rel(version: '1.5.0', channel: 'pilot', platform: 'windows'),
        ],
      });
      final cur = SemVer.parse('1.0.0');
      expect(pickUpdate(m, current: cur, build: 1, channel: 'pilot')!.version, SemVer.parse('1.5.0'));
      expect(pickUpdate(m, current: cur, build: 1, channel: 'test')!.version, SemVer.parse('1.6.0'));
    });

    test('platform filter: each platform gets its own release; iOS none', () {
      final m = UpdateManifest.parse({
        'versions': [
          _rel(version: '1.6.0', platform: 'android'),
          _rel(version: '1.5.0', platform: 'windows'),
        ],
      });
      final cur = SemVer.parse('1.0.0');
      expect(pickUpdate(m, current: cur, build: 1, channel: 'pilot')!.version, SemVer.parse('1.5.0'));
      expect(pickUpdate(m, current: cur, build: 1, channel: 'pilot', platform: 'android')!.version,
          SemVer.parse('1.6.0'));
      expect(pickUpdate(m, current: cur, build: 1, channel: 'pilot', platform: 'web'), isNull);
      expect(pickUpdate(m, current: cur, build: 1, channel: 'pilot', platform: 'ios'), isNull);
    });

    test('blocking minimum: only releases (or the manifest) that say block, per platform and channel', () {
      final m = UpdateManifest.parse({
        'versions': [
          _rel(version: '1.6.0', platform: 'windows', min: '1.5.0', enforce: 'block', channel: 'test'),
          _rel(version: '1.5.0', platform: 'windows', min: '1.4.0'),
          _rel(version: '1.5.0', platform: 'android', min: '1.5.0', enforce: 'block'),
        ],
      });
      final cur = SemVer.parse('1.0.0');
      final pilot = UpdateChecker.evaluate(m, channel: 'pilot', platform: 'windows', current: cur, build: 1);
      expect(pilot.required, isTrue);
      expect(pilot.minVersion, SemVer.parse('1.4.0'));
      expect(pilot.blocking, isFalse, reason: 'the pilot release only warns; the blocking one is on test');
      final test = UpdateChecker.evaluate(m, channel: 'test', platform: 'windows', current: cur, build: 1);
      expect((test.blocking, test.blockingMinVersion), (true, SemVer.parse('1.5.0')));
      final android = UpdateChecker.evaluate(m, channel: 'pilot', platform: 'android', current: cur, build: 1);
      expect(android.blocking, isTrue);
      final fresh =
          UpdateChecker.evaluate(m, channel: 'test', platform: 'windows', current: SemVer.parse('1.5.0'), build: 1);
      expect(fresh.blocking, isFalse);

      final wide = UpdateManifest.parse({'minVersion': '1.2.0', 'enforce': 'block', 'versions': []});
      expect(UpdateChecker.evaluate(wide, channel: 'pilot', platform: 'web', current: cur, build: 1).blocking, isTrue);
      final wideWarn = UpdateManifest.parse({'minVersion': '1.2.0', 'versions': []});
      final w = UpdateChecker.evaluate(wideWarn, channel: 'pilot', platform: 'web', current: cur, build: 1);
      expect((w.required, w.blocking), (true, false));
    });
  });

  group('updater: zip and Android', () {
    late Directory tmp;
    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      tmp = await Directory.systemTemp.createTemp('dreampos_update_v2');
    });
    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    final zipBytes = utf8.encode('PK zip bytes ' * 500);
    final exeBytes = utf8.encode('MZ installer ' * 700);
    String sha(List<int> b) => sha256.convert(b).toString();

    UpdateRelease zipRelease({String platform = 'windows', String? entry, String? entrySha}) => UpdateRelease(
          version: SemVer.parse('1.5.0'),
          build: 2,
          channel: 'pilot',
          url: Uri.parse('https://updates.example.test/download/pkg.zip'),
          sha256: sha(zipBytes),
          size: zipBytes.length,
          platform: platform,
          package: UpdatePackage.zip,
          entry: entry ?? (platform == 'windows' ? 'DreamPOS-setup-1.5.0.exe' : 'DreamPOS-sklad.apk'),
          entrySha256: entrySha ?? sha(exeBytes),
        );

    http.Client server() => MockClient((r) async => http.Response.bytes(zipBytes, 200));

    Future<Directory> temp() async => Directory(p.join(tmp.path, 'updates'))..createSync(recursive: true);

    test('expandArchiveArgs quotes paths for PowerShell', () {
      final args = Updater.expandArchiveArgs(r"C:\Temp\it's\a.zip", r'C:\Temp\out dir');
      expect(args.take(5), ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command']);
      expect(args.last, contains(r"-LiteralPath 'C:\Temp\it''s\a.zip'"));
      expect(args.last, contains(r"-DestinationPath 'C:\Temp\out dir' -Force"));
      expect(args.last, startsWith(r"$ErrorActionPreference = 'Stop'"));
    });

    test('Windows: download → Expand-Archive → entry found in a folder → verified', () async {
      final calls = <List<String>>[];
      final u = Updater(
        client: server(),
        tempDir: temp,
        platform: 'windows',
        runProcess: (exe, args) async {
          calls.add([exe, ...args]);
          final dest = RegExp(r"-DestinationPath '([^']+)'").firstMatch(args.last)!.group(1)!;
          File(p.join(dest, 'DreamPOS', 'DreamPOS-setup-1.5.0.exe'))
            ..createSync(recursive: true)
            ..writeAsBytesSync(exeBytes);
          return ProcessResult(1, 0, '', '');
        },
      );
      final r = zipRelease();
      final zip = await u.download(r);
      expect(p.basename(zip.path), 'DreamPOS-1.5.0+2-windows.zip');
      final exe = await u.unpack(r, zip);
      expect(p.basename(exe.path), 'DreamPOS-setup-1.5.0.exe');
      expect(p.isWithin(p.join(tmp.path, 'updates', Updater.unpackDirName(r)), exe.path), isTrue);
      expect(calls.single.first, 'powershell.exe');
      expect(calls.single.last, contains(zip.path.replaceAll("'", "''")));

      // Unpacked and verified earlier: reused, nothing run again (top level).
      File(p.join(tmp.path, 'updates', Updater.unpackDirName(r), 'DreamPOS-setup-1.5.0.exe'))
          .writeAsBytesSync(exeBytes);
      await u.unpack(r, zip);
      expect(calls, hasLength(1));

      // The installer starts with the entry checksum checked again.
      final started = <String>[];
      final u2 = Updater(platform: 'windows', tempDir: temp, startInstaller: (e, _) async => started.add(e));
      await u2.launchInstaller(r, exe);
      expect(started.single, exe.path);
    });

    test('Windows: failed extraction, missing entry, wrong entry checksum', () async {
      final r = zipRelease();
      final zip = File(p.join((await temp()).path, 'pkg.zip'))..writeAsBytesSync(zipBytes);

      final fails = Updater(platform: 'windows', tempDir: temp, runProcess: (_, _) async => ProcessResult(1, 1, '', 'bad'));
      await expectLater(
          fails.unpack(r, zip), throwsA(isA<UpdateException>().having((e) => e.detail, 'detail', 'extract')));

      final empty = Updater(platform: 'windows', tempDir: temp, runProcess: (_, _) async => ProcessResult(1, 0, '', ''));
      await expectLater(
          empty.unpack(r, zip),
          throwsA(isA<UpdateException>()
              .having((e) => e.kind, 'kind', UpdateErrorKind.io)
              .having((e) => e.detail, 'detail', 'entry')));

      File? planted;
      final wrong = Updater(
        platform: 'windows',
        tempDir: temp,
        runProcess: (exe, args) async {
          final dest = RegExp(r"-DestinationPath '([^']+)'").firstMatch(args.last)!.group(1)!;
          planted = File(p.join(dest, 'DreamPOS-setup-1.5.0.exe'))..writeAsBytesSync(utf8.encode('tampered'));
          return ProcessResult(1, 0, '', '');
        },
      );
      await expectLater(
          wrong.unpack(r, zip), throwsA(isA<UpdateException>().having((e) => e.kind, 'kind', UpdateErrorKind.checksum)));
      expect(planted!.existsSync(), isFalse, reason: 'a file that fails the check is deleted');

      // A zip of another platform is never unpacked here.
      await expectLater(Updater(platform: 'android', tempDir: temp).unpack(r, zip),
          throwsA(isA<UpdateException>().having((e) => e.detail, 'detail', 'platform')));
    });

    test('Android: entry copied by the channel, permission asked first, installer opened', () async {
      final android = _FakeAndroid(exeBytes);
      final u = Updater(client: server(), tempDir: temp, platform: 'android', android: android);
      final r = zipRelease(platform: 'android');
      final zip = await u.download(r);
      final apk = await u.unpack(r, zip);
      expect(android.extracted.single, (zip.path, 'DreamPOS-sklad.apk', apk.path));
      expect(p.basename(apk.path), 'DreamPOS-sklad.apk');

      android.allowed = false;
      await expectLater(
          u.launchInstaller(r, apk), throwsA(isA<UpdateException>().having((e) => e.kind, 'kind', UpdateErrorKind.permission)));
      expect(android.installed, isEmpty);
      expect(await u.openInstallPermissionSettings(), isTrue);
      expect(android.settingsOpened, 1);

      android.allowed = true;
      await u.launchInstaller(r, apk);
      expect(android.installed.single, apk.path);

      android.opens = false;
      await expectLater(
          u.launchInstaller(r, apk), throwsA(isA<UpdateException>().having((e) => e.detail, 'detail', 'installer')));

      // A plain APK package is verified against its own checksum.
      final plain = UpdateRelease(
        version: SemVer.parse('1.5.0'),
        build: 2,
        channel: 'pilot',
        url: Uri.parse('https://updates.example.test/a.apk'),
        sha256: sha(exeBytes),
        size: exeBytes.length,
        platform: 'android',
        package: UpdatePackage.apk,
      );
      final f = File(p.join(tmp.path, 'plain.apk'))..writeAsBytesSync(exeBytes);
      expect(await u.unpack(plain, f), f);
      android.opens = true;
      await u.launchInstaller(plain, f);
      expect(android.installed, hasLength(2));
    });

    test('a release of another platform or a web release is never started or downloaded', () async {
      final r = zipRelease(platform: 'android');
      final f = File(p.join(tmp.path, 'x.apk'))..writeAsBytesSync(exeBytes);
      await expectLater(Updater(platform: 'windows', tempDir: temp, startInstaller: (_, _) async => fail('started'))
          .launchInstaller(r, f), throwsA(isA<UpdateException>().having((e) => e.detail, 'detail', 'platform')));
      final web = UpdateRelease(
        version: SemVer.parse('1.5.0'),
        build: 2,
        channel: 'pilot',
        url: Uri.parse('https://u.example.test/app/'),
        sha256: '',
        size: 0,
        platform: 'web',
        package: UpdatePackage.web,
      );
      await expectLater(Updater(platform: 'web', tempDir: temp).download(web),
          throwsA(isA<UpdateException>().having((e) => e.kind, 'kind', UpdateErrorKind.io)));
    });
  });

  group('controller', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    });

    Map<String, Object?> cast() => {
          'versions': [
            _rel(version: '1.6.0', channel: 'test', platform: 'windows', url: 'https://u.example.test/t.exe'),
            _rel(version: '1.5.0', channel: 'pilot', platform: 'windows', url: 'https://u.example.test/p.exe'),
            _rel(version: '1.7.0', channel: 'pilot', platform: 'android', url: 'https://u.example.test/a.apk'),
          ],
        };

    Future<(ProviderContainer, Fixture, List<Uri>)> make({String? platform = 'windows', Map<String, Object?>? appcast}) async {
      final f = await Fixture.create();
      final seen = <Uri>[];
      final c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(f.db),
        appEnvProvider.overrideWithValue(const AppEnv(updateUrl: _castUrl, updateChannel: 'pilot')),
        updaterProvider.overrideWithValue(Updater(
          client: MockClient((r) async {
            seen.add(r.url);
            return http.Response.bytes(utf8.encode(jsonEncode(appcast ?? cast())), 200);
          }),
          current: SemVer.parse('1.0.0'),
          build: 1,
          platform: platform,
          windows: platform == null ? false : null, // null platform: no updates here
        )),
        updateBackupServiceProvider.overrideWith((ref) => BackupService(f.db, () async => Directory.systemTemp)),
      ]);
      addTearDown(() async {
        c.dispose();
        await f.db.close();
      });
      return (c, f, seen);
    }

    test('channel override: device-local, only «test», re-checks, and back', () async {
      final (c, _, _) = await make();
      final ctl = c.read(updateControllerProvider.notifier);
      await ctl.check();
      expect(c.read(updateControllerProvider).release!.version, SemVer.parse('1.5.0'));

      await c.read(updatePrefsProvider.notifier).setChannelOverride('stable');
      expect(c.read(updatePrefsProvider).channelOverride, isNull, reason: 'only the test channel can be chosen');

      await c.read(updatePrefsProvider.notifier).setChannelOverride(UpdateChannels.test);
      await ctl.channelChanged();
      expect(c.read(updateChannelProvider), 'test');
      expect(c.read(updateControllerProvider).release!.version, SemVer.parse('1.6.0'));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(UpdatePrefsNotifier.channelKey), 'test');

      await c.read(updatePrefsProvider.notifier).setChannelOverride(null);
      await ctl.channelChanged();
      expect(c.read(updateControllerProvider).release!.version, SemVer.parse('1.5.0'));
      expect(prefs.getString(UpdatePrefsNotifier.channelKey), isNull);
    });

    test('a saved override is read before the first check', () async {
      SharedPreferences.setMockInitialValues({UpdatePrefsNotifier.channelKey: 'test'});
      final (c, _, _) = await make();
      await c.read(updateControllerProvider.notifier).check();
      expect(c.read(updateControllerProvider).release!.version, SemVer.parse('1.6.0'));
    });

    test('platform: Android gets the Android release; no platform (iOS) never checks', () async {
      final (c, _, _) = await make(platform: 'android');
      await c.read(updateControllerProvider.notifier).check();
      expect(c.read(updateControllerProvider).release!.version, SemVer.parse('1.7.0'));

      final (c2, _, seen) = await make(platform: null);
      final ctl = c2.read(updateControllerProvider.notifier);
      expect(ctl.enabled, isFalse);
      await ctl.check();
      expect(seen, isEmpty);
      expect(c2.read(updateControllerProvider).phase, UpdatePhase.idle);
    });

    test('banner dismissal is remembered per version', () async {
      final (c, _, _) = await make();
      final ctl = c.read(updateControllerProvider.notifier);
      await ctl.check();
      expect(c.read(updateControllerProvider).releaseKey, '1.5.0+2');
      await ctl.dismissBanner();
      expect(c.read(updatePrefsProvider).dismissed, '1.5.0+2');
      expect((await SharedPreferences.getInstance()).getString(UpdatePrefsNotifier.dismissedKey), '1.5.0+2');
    });

    test('blocking only when the release says block', () async {
      final (c, _, _) = await make(appcast: {
        'versions': [_rel(version: '1.5.0', platform: 'windows', min: '1.2.0', url: 'https://u.example.test/p.exe')],
      });
      await c.read(updateControllerProvider.notifier).check();
      expect((c.read(updateControllerProvider).required, c.read(updateControllerProvider).blocking), (true, false));

      final (c2, _, _) = await make(appcast: {
        'versions': [
          _rel(version: '1.5.0', platform: 'windows', min: '1.2.0', enforce: 'block', url: 'https://u.example.test/p.exe'),
        ],
      });
      await c2.read(updateControllerProvider.notifier).check();
      expect(c2.read(updateControllerProvider).blocking, isTrue);
      // A failed background check keeps the last result (offline never
      // unblocks or blocks by itself).
    });

    test('web: reload hook; nothing to download', () async {
      var reloads = 0;
      final f = await Fixture.create();
      final c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(f.db),
        appEnvProvider.overrideWithValue(const AppEnv(updateUrl: _castUrl, updateChannel: 'pilot')),
        webReloadProvider.overrideWithValue(() => reloads++),
        updaterProvider.overrideWithValue(Updater(
          client: MockClient((r) async => http.Response.bytes(
              utf8.encode(jsonEncode({
                'versions': [
                  {'version': '1.5.0', 'build': 2, 'channel': 'pilot', 'platform': 'web', 'url': 'https://u.example.test/app/'},
                ],
              })),
              200)),
          current: SemVer.parse('1.0.0'),
          build: 1,
          platform: 'web',
        )),
      ]);
      addTearDown(() async {
        c.dispose();
        await f.db.close();
      });
      final ctl = c.read(updateControllerProvider.notifier);
      await ctl.check();
      expect(c.read(updateControllerProvider).release!.package, UpdatePackage.web);
      ctl.reloadWeb();
      expect(reloads, 1);
      await ctl.download();
      expect(c.read(updateControllerProvider).phase, UpdatePhase.error);
    });
  });
}

class _FakeAndroid implements AndroidPackageInstaller {
  _FakeAndroid(this.apkBytes);
  final List<int> apkBytes;
  bool allowed = true;
  bool opens = true;
  int settingsOpened = 0;
  final extracted = <(String, String, String)>[];
  final installed = <String>[];

  @override
  Future<bool> canInstall() async => allowed;

  @override
  Future<bool> openPermissionSettings() async {
    settingsOpened++;
    return true;
  }

  @override
  Future<String?> extractEntry(String zip, String entry, String dest) async {
    extracted.add((zip, entry, dest));
    File(dest)
      ..createSync(recursive: true)
      ..writeAsBytesSync(apkBytes);
    return dest;
  }

  @override
  Future<bool> install(String apk) async {
    if (opens) installed.add(apk);
    return opens;
  }
}
