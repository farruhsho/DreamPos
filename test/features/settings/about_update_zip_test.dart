// Platform-plus R2 in «Настройки → О программе»: a zip package on Windows
// (download → Expand-Archive → the installer inside verified → backup →
// silent install → the app closes) and on Android (the APK copied out by the
// device channel; without «Install unknown apps» the app explains it and
// opens the system setting; then the system installer opens and the app
// keeps running). No real server, no real PowerShell, no real device channel.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/env/app_env.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/settings/settings_providers.dart';
import 'package:dreampos/features/settings/settings_screen.dart';
import 'package:dreampos/modules/m22_data/application/backup_service.dart';
import 'package:dreampos/modules/m22_data/application/update_controller.dart';
import 'package:dreampos/modules/m22_data/application/updater.dart';
import 'package:dreampos/modules/m22_data/domain/update_manifest.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';

const _castUrl = 'https://updates.example.test/update/appcast.json';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  final zipBytes = utf8.encode('PK zip ' * 400);
  final innerBytes = utf8.encode('installer inside ' * 300);
  String sha(List<int> b) => sha256.convert(b).toString();

  Map<String, Object?> cast(String platform) => {
        'versions': [
          {
            'version': '1.5.0',
            'build': 2,
            'channel': 'pilot',
            'platform': platform,
            'package': 'zip',
            'url': 'https://updates.example.test/download/pkg.zip',
            'sha256': sha(zipBytes),
            'size': zipBytes.length,
            'entry': platform == 'windows' ? 'DreamPOS-setup-1.5.0.exe' : 'DreamPOS-sklad.apk',
            'entrySha256': sha(innerBytes),
            'notes': {'ru': 'Штрихкоды'},
          },
        ],
      };

  Future<void> settle(WidgetTester tester, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> ioUntil(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<(Fixture, ProviderContainer)> pumpAbout(WidgetTester tester, Updater updater, Map<String, Object?> appcast,
      {Future<void> Function()? onExit}) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final (f, tmp) = (await tester.runAsync(() async {
      final f = await Fixture.create();
      await f.db.setSetting('setup_done', '1');
      await f.db.customStatement("UPDATE shifts SET status = 'closed'");
      return (f, await Directory.systemTemp.createTemp('dreampos_about_zip'));
    }))!;
    addTearDown(() => tester.runAsync(() => tmp.delete(recursive: true)));
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(f.db),
      appEnvProvider.overrideWithValue(const AppEnv(updateUrl: _castUrl, updateChannel: 'pilot')),
      updaterProvider.overrideWithValue(updater),
      appExitProvider.overrideWithValue(onExit ?? () async => fail('app exit')),
      updateBackupServiceProvider.overrideWith((ref) => BackupService(f.db, () async => tmp,
          dbPath: () async => p.join(tmp.path, 'app', 'dreampos.sqlite'))),
      settingsDocumentsDirProvider.overrideWithValue(() async => tmp),
    ]);
    c.read(sessionProvider.notifier).login(f.owner);
    await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: SettingsScreen())));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('nav-about')));
    await settle(tester);
    return (f, c);
  }

  Future<void> dispose(WidgetTester tester, Fixture f, ProviderContainer c) async {
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(f.db.close);
  }

  Future<Directory> Function() tempIn(WidgetTester tester) {
    Directory? d;
    addTearDown(() => tester.runAsync(() async {
          if (d != null && d!.existsSync()) await d!.delete(recursive: true);
        }));
    return () async => d ??= (await Directory.systemTemp.createTemp('dreampos_upd_zip'));
  }

  Future<void> downloadAndPrepare(WidgetTester tester, ProviderContainer c) async {
    await tester.tap(find.byKey(const ValueKey('about-update-check')));
    await ioUntil(tester, () => c.read(updateControllerProvider).phase == UpdatePhase.available);
    expect(find.text('Доступна версия 1.5.0 (сборка 2)'), findsOneWidget);
    expect(find.byKey(const ValueKey('about-update-checksum')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('about-update-download')));
    await ioUntil(tester, () => c.read(updateControllerProvider).phase != UpdatePhase.downloading);
    expect(c.read(updateControllerProvider).phase, UpdatePhase.verified, reason: '${c.read(updateControllerProvider).error}');
    await tester.tap(find.byKey(const ValueKey('about-update-install')));
    await ioUntil(tester, () => c.read(updateControllerProvider).phase == UpdatePhase.prepared);
    await settle(tester, 2);
  }

  testWidgets('Windows zip: unpacked installer verified, backup, silent start, the app closes', (tester) async {
    final started = <(String, List<String>)>[];
    var exits = 0;
    final updater = Updater(
      client: MockClient((r) async => r.url.path.endsWith('appcast.json')
          ? http.Response.bytes(utf8.encode(jsonEncode(cast('windows'))), 200)
          : http.Response.bytes(zipBytes, 200)),
      tempDir: tempIn(tester),
      current: SemVer.parse('1.0.0'),
      build: 1,
      platform: 'windows',
      runProcess: (exe, args) async {
        final dest = RegExp(r"-DestinationPath '([^']+)'").firstMatch(args.last)!.group(1)!;
        File(p.join(dest, 'DreamPOS-setup-1.5.0.exe'))
          ..createSync(recursive: true)
          ..writeAsBytesSync(innerBytes);
        return ProcessResult(1, 0, '', '');
      },
      startInstaller: (exe, args) async => started.add((exe, args)),
    );
    final (f, c) = await pumpAbout(tester, updater, cast('windows'), onExit: () async => exits++);
    await downloadAndPrepare(tester, c);
    final installer = c.read(updateControllerProvider).file!;
    expect(p.basename(installer.path), 'DreamPOS-setup-1.5.0.exe');
    await tester.tap(find.byKey(const ValueKey('about-update-launch')));
    await settle(tester);
    expect(find.textContaining('Windows попросит разрешение'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Запустить установку').last);
    await ioUntil(tester, () => exits > 0);
    expect(started.single, (installer.path, Updater.silentArgs));
    await dispose(tester, f, c);
  });

  testWidgets('Android zip: permission explained and opened, then the system installer; the app keeps running',
      (tester) async {
    final android = _FakeAndroid(innerBytes)..allowed = false;
    final updater = Updater(
      client: MockClient((r) async => r.url.path.endsWith('appcast.json')
          ? http.Response.bytes(utf8.encode(jsonEncode(cast('android'))), 200)
          : http.Response.bytes(zipBytes, 200)),
      tempDir: tempIn(tester),
      current: SemVer.parse('1.0.0'),
      build: 1,
      platform: 'android',
      android: android,
    );
    final (f, c) = await pumpAbout(tester, updater, cast('android'));
    await downloadAndPrepare(tester, c);
    expect(p.basename(c.read(updateControllerProvider).file!.path), 'DreamPOS-sklad.apk');

    await tester.tap(find.byKey(const ValueKey('about-update-launch')));
    await settle(tester);
    expect(find.textContaining('Откроется установщик Android для версии 1.5.0'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Запустить установку').last);
    await ioUntil(tester, () => find.text('Разрешите установку обновления').evaluate().isNotEmpty);
    expect(find.textContaining('Разрешить установку из этого источника'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Открыть настройки'));
    await ioUntil(tester, () => android.settingsOpened > 0);
    expect(android.settingsOpened, 1);
    expect(android.installed, isEmpty);
    expect(c.read(updateControllerProvider).phase, UpdatePhase.prepared, reason: 'can be started again');
    expect(find.byKey(const ValueKey('about-update-permission')), findsOneWidget);

    android.allowed = true;
    await tester.tap(find.byKey(const ValueKey('about-update-launch')));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Запустить установку').last);
    await ioUntil(tester, () => android.installed.isNotEmpty);
    await settle(tester, 3);
    expect(android.installed.single, c.read(updateControllerProvider).file!.path);
    expect(c.read(updateControllerProvider).phase, UpdatePhase.prepared);
    expect(find.text('Установщик Android открыт — подтвердите установку'), findsOneWidget);
    await dispose(tester, f, c);
  });
}

class _FakeAndroid implements AndroidPackageInstaller {
  _FakeAndroid(this.apk);
  final List<int> apk;
  bool allowed = true;
  int settingsOpened = 0;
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
    File(dest)
      ..createSync(recursive: true)
      ..writeAsBytesSync(apk);
    return dest;
  }

  @override
  Future<bool> install(String path) async {
    installed.add(path);
    return true;
  }
}
