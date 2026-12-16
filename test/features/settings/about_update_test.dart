// SET‑45 «О программе» (SA ПР‑127/130/131/133/134, bridge 1.9 item 4) and
// the SYS‑32 strip: version and build from pubspec, data versions, «Проверить
// обновления» with its states (none, available, downloading, verified,
// error), the backup before the install (U‑1 asks first with an open
// shift), the crash log count / save / clear, and the clock-skew warning of
// the sync section. No real server: a MockClient appcast.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app_status_banner.dart';
import 'package:dreampos/core/app_version.g.dart';
import 'package:dreampos/core/diagnostics/crash_log.dart';
import 'package:dreampos/core/env/app_env.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/settings/settings_providers.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/features/settings/settings_screen.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart' show cartProvider;
import 'package:dreampos/modules/m22_data/application/backup_service.dart';
import 'package:dreampos/modules/m22_data/application/update_controller.dart';
import 'package:dreampos/modules/m22_data/application/updater.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/domain/update_manifest.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';

const _castUrl = 'https://updates.example.test/stable/appcast.json';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  final installer = utf8.encode('signed installer ' * 300);

  Map<String, Object?> cast({String version = '1.5.0', String? min}) => {
        'versions': [
          {
            'version': version,
            'build': 150,
            'channel': 'stable',
            'url': 'https://updates.example.test/DreamPOS-$version.exe',
            'sha256': sha256.convert(installer).toString(),
            'size': installer.length,
            'minVersion': ?min,
            'notes': {'ru': 'Быстрее печать чеков'},
          },
        ],
      };

  Future<void> settle(WidgetTester tester, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Lets real file IO finish between frames.
  Future<void> io(WidgetTester tester, [int n = 25]) async {
    for (var i = 0; i < n; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Real IO until [done] (at most ~20 s under a loaded suite).
  Future<void> ioUntil(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<(Fixture, ProviderContainer, Directory)> pumpAbout(
    WidgetTester tester, {
    AppEnv env = const AppEnv(updateUrl: _castUrl),
    Map<String, Object?>? appcast,
    bool castFails = false,
    CrashLog? crashLog,
    bool openShift = true,
    Future<String?> Function(String name)? savePath,
    InstallerStarter? startInstaller,
    Future<void> Function()? onExit,
  }) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final (f, tmp) = (await tester.runAsync(() async {
      final f = await Fixture.create();
      await f.db.setSetting('store_name', 'Тестовый магазин');
      await f.db.setSetting('setup_done', '1');
      if (!openShift) await f.db.customStatement("UPDATE shifts SET status = 'closed'");
      return (f, await Directory.systemTemp.createTemp('dreampos_about'));
    }))!;
    addTearDown(() => tester.runAsync(() => tmp.delete(recursive: true)));
    final client = MockClient((r) async {
      if (r.url.toString() == _castUrl) {
        return castFails ? http.Response('down', 503) : http.Response.bytes(utf8.encode(jsonEncode(appcast ?? cast())), 200);
      }
      return http.Response.bytes(installer, 200);
    });
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(f.db),
        appEnvProvider.overrideWithValue(env),
        updaterProvider.overrideWithValue(Updater(
          client: client,
          tempDir: () async => Directory(p.join(tmp.path, 'updates'))..createSync(recursive: true),
          current: SemVer.parse('1.0.0'),
          build: 1,
          windows: true,
          startInstaller: startInstaller ?? (exe, args) async => fail('installer started'),
        )),
        appExitProvider.overrideWithValue(onExit ?? () async => fail('app exit')),
        updateBackupServiceProvider.overrideWith((ref) => BackupService(f.db, () async => tmp,
            dbPath: () async => p.join(tmp.path, 'app', 'dreampos.sqlite'))),
        crashLogProvider.overrideWithValue(crashLog),
        settingsDocumentsDirProvider.overrideWithValue(() async => tmp),
        if (savePath != null) crashLogSavePathProvider.overrideWithValue(savePath),
      ],
    );
    container.read(sessionProvider.notifier).login(f.owner);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: SettingsScreen()),
    ));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('nav-about')));
    await settle(tester);
    return (f, container, tmp);
  }

  Future<void> dispose(WidgetTester tester, Fixture f, ProviderContainer c) async {
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(f.db.close);
  }

  String status(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('about-update-status'))).data!;

  testWidgets('version, build and data versions come from the build', (tester) async {
    final (f, c, _) = await pumpAbout(tester, env: const AppEnv());
    expect(find.text('Версия $kAppVersion · сборка $kAppBuild'), findsOneWidget);
    expect(find.text('схема v$kSchemaVersion · протокол синхронизации $kSyncProto'), findsOneWidget);
    // a build without an appcast never checks
    expect(status(tester), 'Канал обновлений не задан в этой сборке');
    final check = tester.widget<OutlinedButton>(
        find.ancestor(of: find.text('Проверить обновления'), matching: find.byWidgetPredicate((w) => w is OutlinedButton)));
    expect(check.onPressed, isNull);
    await dispose(tester, f, c);
  });

  testWidgets('check → available → download → verified → backup before install (U-1 asks first) → launch', (tester) async {
    final started = <(String, List<String>)>[];
    var exits = 0;
    final (f, c, tmp) = await pumpAbout(tester,
        startInstaller: (exe, args) async => started.add((exe, args)), onExit: () async => exits++);
    expect(status(tester), 'Ещё не проверялось');
    await tester.tap(find.byKey(const ValueKey('about-update-check')));
    await settle(tester);
    expect(find.text('Доступна версия 1.5.0 (сборка 150)'), findsOneWidget);
    expect(find.text('Быстрее печать чеков'), findsOneWidget);
    expect(find.text('Перед обновлением синхронизируйте все кассы. Перед установкой создадим резервную копию.'),
        findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('about-update-download')));
    await ioUntil(tester, () => c.read(updateControllerProvider).phase != UpdatePhase.downloading);
    expect(c.read(updateControllerProvider).phase, UpdatePhase.verified);
    expect(find.text('Обновление загружено, контрольная сумма SHA-256 совпала'), findsOneWidget);

    // The fixture's shift is open on this register: U-1 asks first.
    await tester.tap(find.byKey(const ValueKey('about-update-install')));
    await ioUntil(tester, () => find.text('Установить обновление сейчас?').evaluate().isNotEmpty);
    expect(find.text('Установить обновление сейчас?'), findsOneWidget);
    expect(find.textContaining('На этой кассе открыта смена'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await settle(tester);
    expect(c.read(updateControllerProvider).phase, UpdatePhase.verified);
    expect(Directory(p.join(tmp.path, 'DreamPOS', 'backups')).existsSync(), isFalse, reason: 'no backup yet');

    await tester.tap(find.byKey(const ValueKey('about-update-install')));
    await ioUntil(tester, () => find.text('Всё равно установить').evaluate().isNotEmpty);
    await tester.tap(find.text('Всё равно установить'));
    await ioUntil(tester, () => c.read(updateControllerProvider).phase != UpdatePhase.verified);
    await settle(tester, 2);
    final s = c.read(updateControllerProvider);
    expect(s.phase, UpdatePhase.prepared);
    expect(s.backupName, startsWith('auto-before-update-1.5.0-'));
    expect(find.byKey(const ValueKey('about-update-prepared')), findsOneWidget);
    final backups = Directory(p.join(tmp.path, 'DreamPOS', 'backups')).listSync().map((e) => p.basename(e.path));
    expect(backups, contains(s.backupName));
    expect(started, isEmpty, reason: 'the installer starts only on «Запустить установку»');
    // A background check never replaces the prepared (backed-up) update.
    await c.read(updateControllerProvider.notifier).check(silent: true);
    expect(c.read(updateControllerProvider).phase, UpdatePhase.prepared);

    // R2: never over an open receipt (the cart lives in memory only and the
    // install closes the app): refused with a message, nothing asked.
    final tea = (await tester.runAsync(() => f.product('Чай', price: 5000)))!;
    c.read(cartProvider.notifier).addProduct(tea);
    await tester.tap(find.byKey(const ValueKey('about-update-launch')));
    await settle(tester);
    expect(find.textContaining('В кассе открыт чек'), findsOneWidget);
    expect(find.textContaining('DreamPOS закроется, установит версию 1.5.0'), findsNothing);
    expect(started, isEmpty);
    expect(exits, 0);
    c.read(cartProvider.notifier).clear();
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);

    // «Запустить установку» asks first; Cancel starts nothing.
    await tester.tap(find.byKey(const ValueKey('about-update-launch')));
    await settle(tester);
    expect(find.textContaining('DreamPOS закроется, установит версию 1.5.0'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await settle(tester);
    expect(started, isEmpty);

    await tester.tap(find.byKey(const ValueKey('about-update-launch')));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Запустить установку').last);
    await ioUntil(tester, () => exits > 0);
    expect(started.single.$1, s.file!.path);
    expect(started.single.$2, Updater.silentArgs);
    expect(exits, 1);
    expect(c.read(updateControllerProvider).phase, UpdatePhase.launching);
    await dispose(tester, f, c);
  });

  testWidgets('up to date and server error', (tester) async {
    final (f, c, _) = await pumpAbout(tester, appcast: cast(version: '0.9.0'));
    await tester.tap(find.byKey(const ValueKey('about-update-check')));
    await settle(tester);
    expect(c.read(updateControllerProvider).error, isNull);
    expect(c.read(updateControllerProvider).phase, UpdatePhase.none);
    expect(status(tester), startsWith('Установлена последняя версия'));
    await dispose(tester, f, c);

    final (f2, c2, _) = await pumpAbout(tester, castFails: true);
    await tester.tap(find.byKey(const ValueKey('about-update-check')));
    await settle(tester);
    expect(c2.read(updateControllerProvider).phase, UpdatePhase.error);
    expect(status(tester), 'Сервер обновлений ответил ошибкой. Попробуйте позже.');
    await dispose(tester, f2, c2);
  });

  testWidgets('SYS-32: below the minimum version → About banner and the app strip', (tester) async {
    final (f, c, _) = await pumpAbout(tester, appcast: cast(min: '1.2.0'));
    await tester.tap(find.byKey(const ValueKey('about-update-check')));
    await settle(tester);
    const text = 'Требуется обновление: нужна версия 1.2.0, на этом компьютере $kAppVersion. '
        'Продажи и документы сохраняются на устройстве.';
    expect(find.text(text), findsOneWidget);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const MaterialApp(home: Scaffold(body: AppStatusBanner())),
    ));
    await settle(tester);
    expect(find.byKey(const ValueKey('app-banner-update-required')), findsOneWidget);
    // audit 2026-12-13: the way to update is right on the strip
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('app-banner-update-required')),
            matching: find.text(L.current.appUpdateOpen)),
        findsOneWidget);
    await dispose(tester, f, c);
  });

  testWidgets('a restore waiting for the restart is said on every screen', (tester) async {
    final (f, c, _) = await pumpAbout(tester);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: ProviderContainer(parent: c, overrides: [pendingRestoreProvider.overrideWith((ref) async => true)]),
      child: const MaterialApp(home: Scaffold(body: AppStatusBanner())),
    ));
    await settle(tester);
    expect(find.byKey(const ValueKey('app-banner-restore-pending')), findsOneWidget);
    expect(find.text(L.current.appRestorePendingStrip), findsOneWidget);
    await dispose(tester, f, c);
  });

  testWidgets('crash log: count of 7 days, save, clear', (tester) async {
    final logDir = (await tester.runAsync(() => Directory.systemTemp.createTemp('dreampos_about_log')))!;
    addTearDown(() => tester.runAsync(() => logDir.delete(recursive: true)));
    final log = CrashLog(Directory(p.join(logDir.path, 'logs')));
    log.record(StateError('one'), StackTrace.current);
    log.record(StateError('two for owner@shop.uz'), StackTrace.current);
    final out = p.join(logDir.path, 'saved.log');
    final (f, c, _) = await pumpAbout(tester, crashLog: log, savePath: (name) async {
      expect(name, startsWith('dreampos-crash-'));
      return out;
    });
    await io(tester);
    expect(find.text('Записей за 7 дней: 2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('about-crash-save')));
    await ioUntil(tester, () => find.text('Журнал сохранён: записей 2').evaluate().isNotEmpty);
    expect(find.text('Журнал сохранён: записей 2'), findsOneWidget);
    final saved = File(out).readAsStringSync();
    expect(saved, contains('StateError'));
    expect(saved, isNot(contains('owner@shop.uz')));

    await tester.tap(find.byKey(const ValueKey('about-crash-clear')));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Очистить'));
    await io(tester);
    expect(log.files(), isEmpty);
    expect(find.text('Записей за 7 дней: 0'), findsOneWidget);
    await dispose(tester, f, c);
  });

  testWidgets('sync section: clock skew warning (row 12)', (tester) async {
    final (f, c, _) = await pumpAbout(tester);
    await tester.runAsync(() async {
      for (final e in {
        SyncKeys.connected: '1',
        SyncKeys.storeId: 'store-1',
        SyncKeys.storeName: 'Магазин',
        SyncKeys.clockSkewMs: '-420000',
      }.entries) {
        await f.db.customStatement('INSERT OR REPLACE INTO sync_state(key, value) VALUES (?, ?)', [e.key, e.value]);
      }
    });
    await tester.tap(find.byKey(const ValueKey('nav-sync')));
    await io(tester);
    expect(find.text('Часы кассы расходятся с сервером на 7 мин. Проверьте дату, время и часовой пояс компьютера.'),
        findsOneWidget);
    await dispose(tester, f, c);
  });
}
