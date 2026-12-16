// Platform-plus R2 in the whole app, at phone (375×812) and desktop
// (1280×800) width: the «Доступна новая версия» strip («Что нового»,
// «Обновить» → the one-step question (update_one_step_test.dart has the
// rest), «Скрыть» remembered per version),
// never on the till; the «Требуется обновление» gate of a release with
// `enforce: block` (only with an empty cart, never a dead end: «Обновить
// сейчас», «Резервная копия», «Заблокировать»; a cashier is told whom to
// ask); the console card «Обновления этого устройства» (test channel) and
// the way back in «О программе». No real server: a MockClient appcast and the
// in-memory Firestore emulator for the console.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/env/app_env.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/auth/login_screen.dart';
import 'package:dreampos/features/settings/settings_providers.dart';
import 'package:dreampos/features/settings/settings_screen.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart' show parkedCartsFileProvider;
import 'package:dreampos/modules/m22_data/application/backup_service.dart';
import 'package:dreampos/modules/m22_data/application/update_controller.dart';
import 'package:dreampos/modules/m22_data/application/updater.dart';
import 'package:dreampos/modules/m22_data/domain/update_manifest.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers.dart';
import '../support/platform_fixture.dart';

const _sizes = {'phone': Size(375, 812), 'desktop': Size(1280, 800)};
const _castUrl = 'https://updates.example.test/update/appcast.json';

Map<String, Object?> _cast({String? enforce, String? min}) => {
      'versions': [
        {
          'version': '1.6.0',
          'build': 3,
          'channel': 'test',
          'platform': 'windows',
          'url': 'https://updates.example.test/t.exe',
          'sha256': 'b' * 64,
          'size': 10,
          'notes': {'ru': 'Тестовая сборка'},
        },
        {
          'version': '1.5.0',
          'build': 2,
          'channel': 'pilot',
          'platform': 'windows',
          'url': 'https://updates.example.test/p.exe',
          'sha256': 'a' * 64,
          'size': 10,
          'minVersion': ?min,
          'enforce': ?enforce,
          'notes': {'ru': 'Генерация штрихкодов'},
        },
      ],
    };

class _App {
  _App(this.tester, this.container, this.db);
  final WidgetTester tester;
  final ProviderContainer container;
  final AppDatabase db;

  Future<void> settle([int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(Finder f, [int n = 10]) async {
    if (f.first.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(f.first);
      await tester.pump();
    }
    await tester.tap(f.first);
    await settle(n);
  }

  Future<void> tapKey(String key, [int n = 10]) => tap(find.byKey(ValueKey(key)), n);

  Future<T> drive<T>(Future<T> Function() body) async {
    T? out;
    Object? err;
    var done = false;
    body().then((v) {
      out = v;
      done = true;
    }, onError: (Object e) {
      err = e;
      done = true;
    });
    for (var i = 0; i < 200 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    if (err != null) throw err!;
    expect(done, isTrue, reason: 'operation did not complete');
    return out as T;
  }

  Future<void> check() async {
    await drive(() => container.read(updateControllerProvider.notifier).check());
    await settle();
  }

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(db.close);
  }
}

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

List<Override> _updateOverrides(AppDatabase db, Map<String, Object?> cast) => [
      appEnvProvider.overrideWithValue(const AppEnv(updateUrl: _castUrl, updateChannel: 'pilot')),
      updaterProvider.overrideWithValue(Updater(
        client: MockClient((r) async => http.Response.bytes(utf8.encode(jsonEncode(cast)), 200)),
        current: SemVer.parse('1.0.0'),
        build: 1,
        windows: true,
        startInstaller: (_, _) async => fail('installer started'),
      )),
      updateBackupServiceProvider.overrideWith((ref) => BackupService(db, () async => Directory.systemTemp)),
      settingsDocumentsDirProvider.overrideWithValue(() async => Directory.systemTemp),
      appExitProvider.overrideWithValue(() async => fail('app exit')),
    ];

Future<_App> _pumpApp(WidgetTester tester, AppDatabase db, Size size,
    {Map<String, Object?>? cast, List<Override> overrides = const [], User? login}) async {
  _size(tester, size);
  final c = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(db),
    parkedCartsFileProvider.overrideWithValue(() async => null),
    productPhotoDirProvider.overrideWithValue(() async => Directory.systemTemp),
    ..._updateOverrides(db, cast ?? _cast()),
    ...overrides,
  ]);
  if (login != null) c.read(sessionProvider.notifier).login(login);
  await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const DreamPosApp()));
  final app = _App(tester, c, db);
  await app.settle();
  return app;
}

Future<(Fixture, User)> _store(WidgetTester tester) async => (await tester.runAsync(() async {
      final f = await Fixture.create();
      await f.db.setSetting('setup_done', '1');
      await f.db.setSetting('store_name', 'Тестовый магазин');
      final cashier = await AuthService(f.db).createUser(name: 'Кассир', role: Role.cashier, pin: '4826');
      return (f, cashier);
    }))!;

const _strip = ValueKey('app-banner-update-available');

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  for (final MapEntry(key: name, value: size) in _sizes.entries) {
    group('$name ${size.width.toInt()}×${size.height.toInt()}', () {
      testWidgets('new version strip: «Что нового» → «Обновить» asks the one question; «Скрыть» is remembered',
          (tester) async {
        final (f, _) = await _store(tester);
        final app = await _pumpApp(tester, f.db, size, login: f.owner);
        expect(find.byKey(_strip), findsNothing, reason: 'nothing before a check');
        await app.check();
        expect(find.byKey(_strip), findsOneWidget);
        expect(find.textContaining('Доступна новая версия DreamPOS 1.5.0'), findsOneWidget);
        expect(find.text('Обновить'), findsOneWidget, reason: 'the phone strip has «Обновить» too (block variant)');

        await app.tap(find.text('Что нового'));
        expect(find.byKey(const ValueKey('update-notes-dialog')), findsOneWidget);
        expect(find.text('Что нового в версии 1.5.0'), findsOneWidget);
        expect(find.text('Генерация штрихкодов'), findsOneWidget);
        await app.tapKey('update-notes-update', 14);
        expect(find.text('Обновить DreamPOS до версии 1.5.0?'), findsOneWidget, reason: 'one step, one question');
        await app.tap(find.text('Отмена'));
        expect(app.container.read(updateControllerProvider).phase, UpdatePhase.available);

        // «О программе» still shows the release, its checksum and channel.
        app.container.read(settingsRequestedSectionProvider.notifier).request('about');
        app.container.read(routerProvider).go('/app/settings');
        await app.settle(14);
        expect(find.byType(SettingsScreen, skipOffstage: false), findsOneWidget);
        expect(find.byKey(const ValueKey('about-updates')), findsOneWidget);
        expect(find.byKey(const ValueKey('about-update-available')), findsOneWidget);
        expect(find.byKey(const ValueKey('about-update-checksum')), findsOneWidget);
        expect(find.textContaining('a' * 64), findsOneWidget, reason: 'the owner can compare the checksum');
        expect(find.byKey(const ValueKey('about-update-channel-pill')), findsOneWidget);
        expect(find.text('Основной (магазины)'), findsOneWidget);

        app.container.read(routerProvider).go('/app/dashboard');
        await app.settle();
        expect(find.byKey(_strip), findsOneWidget);
        await app.tap(find.byTooltip('Скрыть'));
        expect(find.byKey(_strip), findsNothing);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(UpdatePrefsNotifier.dismissedKey), '1.5.0+2');
        await app.dispose();
      });

      testWidgets('cashier on the till: no new-version strip, and a warn-only release never blocks', (tester) async {
        final (f, cashier) = await _store(tester);
        final app = await _pumpApp(tester, f.db, size, login: cashier);
        expect(app.container.read(routerProvider).state.uri.path, '/pos');
        await app.check();
        expect(find.byKey(_strip), findsNothing, reason: 'never over a receipt');
        expect(find.byKey(const ValueKey('update-required-gate')), findsNothing, reason: 'warn only');
        await app.dispose();
      });

      testWidgets('enforce block: the till gate (cashier) never a dead end: «Заблокировать» → PIN login',
          (tester) async {
        final (f, cashier) = await _store(tester);
        final app = await _pumpApp(tester, f.db, size, login: cashier, cast: _cast(min: '1.2.0', enforce: 'block'));
        await app.check();
        expect(find.byKey(const ValueKey('app-banner-update-required')), findsOneWidget);
        expect(find.byKey(const ValueKey('update-required-gate')), findsOneWidget);
        expect(find.text('Требуется обновление'), findsWidgets);
        expect(find.textContaining('нужна версия 1.2.0 или новее', findRichText: true), findsOneWidget);
        expect(find.byKey(const ValueKey('update-gate-update')), findsNothing, reason: 'a cashier cannot install');
        expect(find.textContaining('Обновление устанавливает владелец или администратор'), findsOneWidget);
        await app.tapKey('update-gate-lock');
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(app.container.read(sessionProvider), isNull);
        await app.dispose();
      });

      testWidgets('enforce block: never over an open receipt; owner «Обновить сейчас» asks the one question',
          (tester) async {
        final (f, _) = await _store(tester);
        final product = (await tester.runAsync(() => f.product('Чай', price: 5000)))!;
        final app = await _pumpApp(tester, f.db, size, login: f.owner, cast: _cast(min: '1.2.0', enforce: 'block'));
        app.container.read(routerProvider).go('/pos');
        await app.settle();
        app.container.read(cartProvider.notifier).addProduct(product);
        await app.settle();
        await app.check();
        expect(app.container.read(updateControllerProvider).blocking, isTrue);
        expect(find.byKey(const ValueKey('update-required-gate')), findsNothing,
            reason: 'the receipt in progress is finished first');

        app.container.read(cartProvider.notifier).clear();
        await app.settle();
        expect(find.byKey(const ValueKey('update-required-gate')), findsOneWidget);
        expect(find.byKey(const ValueKey('update-gate-backup')), findsOneWidget);
        await app.tapKey('update-gate-update', 14);
        expect(find.text('Обновить DreamPOS до версии 1.5.0?'), findsOneWidget);
        await app.tap(find.text('Отмена'));
        expect(find.byKey(const ValueKey('update-required-gate')), findsOneWidget, reason: 'cancelled: the gate stays');
        await app.dispose();
      });

      testWidgets('console: «Обновления этого устройства» → test channel; «О программе» goes back', (tester) async {
        final w = (await tester.runAsync(() => seedPlatform(stores: false)))!;
        final (f, _) = await _store(tester);
        final app = await _pumpApp(tester, f.db, size, overrides: platformOverrides(w.emu));
        app.container.read(routerProvider).go('/platform');
        await app.settle();
        await app.tester.enterText(find.byKey(const ValueKey('sync-email')), platformOwnerEmail);
        await app.tester.enterText(find.byKey(const ValueKey('sync-password')), platformPassword);
        await app.tapKey('sync-sign-in', 14);
        // The designed console keeps the channel in its own section
        // «Обновления» (a drawer item on a phone).
        await platformOpenMenuFor(tester, 'platform-tab-updates');
        await app.tapKey('platform-tab-updates', 14);
        expect(find.byKey(const ValueKey('platform-update-channel')), findsOneWidget);
        // the channel by its name, not its id «pilot»
        expect(find.text('Как у магазинов: Основной (магазины)'), findsOneWidget);

        await app.tapKey('platform-update-channel-test', 14);
        await app.settle();
        expect(app.container.read(updatePrefsProvider).channelOverride, UpdateChannels.test);
        expect((await SharedPreferences.getInstance()).getString(UpdatePrefsNotifier.channelKey), 'test');
        expect(app.container.read(updateControllerProvider).release?.version, SemVer.parse('1.6.0'),
            reason: 'checked again on the test channel');
        await app.dispose();

        // «О программе» on that device: the badge and the way back (no
        // platform sign-in needed to go back).
        final (f2, _) = await _store(tester);
        _size(tester, size);
        final c = ProviderContainer(overrides: [
          databaseProvider.overrideWithValue(f2.db),
          ..._updateOverrides(f2.db, _cast()),
        ]);
        c.read(sessionProvider.notifier).login(f2.owner);
        await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: SettingsScreen())));
        final about = _App(tester, c, f2.db);
        await about.settle();
        await about.tapKey('nav-about');
        await about.check();
        expect(find.text('Тестовый'), findsOneWidget);
        expect(c.read(updateControllerProvider).release?.version, SemVer.parse('1.6.0'));
        await about.tapKey('about-update-channel-back');
        await about.settle();
        expect(c.read(updatePrefsProvider).channelOverride, isNull);
        expect(c.read(updateControllerProvider).release?.version, SemVer.parse('1.5.0'));
        expect(find.byKey(const ValueKey('about-update-channel-back')), findsNothing);
        await about.dispose();
      });
    });
  }
}
