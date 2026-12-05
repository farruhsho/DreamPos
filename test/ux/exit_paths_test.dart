// R4 «не могу после выйти»: every way out of the app's screens, at phone
// (375×812) and desktop (1280×800) width. PIN session «Заблокировать» (back
// office and till), cloud sign-out (Settings → Синхронизация «Отключить»),
// the platform console («Выйти», «Вернуться ко входу», Android back) and its
// sign-in / claim / no-access cards, the console on a fresh install (no
// store yet), and the setup wizard (Android back per step, «Подключиться к
// существующему магазину» back, «Сменить аккаунт», «Отключиться от
// магазина» when the first download keeps failing). No real server: the
// in-memory Firestore emulator (console) and FakeSyncServer (shop sync).
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/auth/login_screen.dart';
import 'package:dreampos/features/onboarding/setup_screen.dart';
import 'package:dreampos/features/platform/platform_screen.dart';
import 'package:dreampos/features/settings/settings_providers.dart';
import 'package:dreampos/features/settings/settings_screen.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/core/db/store_profiles.dart';
import 'package:dreampos/modules/m22_data/application/providers.dart';
import 'package:dreampos/modules/m22_data/application/store_profiles.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart' show parkedCartsFileProvider;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/sync/sync_harness.dart' show testEmail, testPassword, testEndpoint;
import '../helpers.dart';
import '../support/fake_sync_server.dart';
import '../support/platform_fixture.dart';

const _sizes = {'phone': Size(375, 812), 'desktop': Size(1280, 800)};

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

  /// The Android system back button.
  Future<void> back([int n = 10]) async {
    await tester.binding.handlePopRoute();
    await settle(n);
  }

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

/// The whole app on [db] with [overrides].
Future<_App> _pumpApp(WidgetTester tester, AppDatabase db, Size size,
    {List<Override> overrides = const [], User? login}) async {
  _size(tester, size);
  final c = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(db),
    // never the test runner's app folder
    parkedCartsFileProvider.overrideWithValue(() async => null),
    productPhotoDirProvider.overrideWithValue(() async => Directory.systemTemp),
    ...overrides,
  ]);
  if (login != null) c.read(sessionProvider.notifier).login(login);
  await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const DreamPosApp()));
  final app = _App(tester, c, db);
  await app.settle();
  return app;
}

/// A set-up store with an owner (open shift) and a cashier.
Future<(Fixture, User)> _store(WidgetTester tester) async => (await tester.runAsync(() async {
      final f = await Fixture.create();
      await f.db.setSetting('setup_done', '1');
      await f.db.setSetting('store_name', 'Тестовый магазин');
      final cashier = await AuthService(f.db).createUser(name: 'Кассир', role: Role.cashier, pin: '4826');
      return (f, cashier);
    }))!;

void _expectLogin(_App app) {
  expect(find.byType(LoginScreen), findsOneWidget);
  expect(app.container.read(sessionProvider), isNull);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  for (final MapEntry(key: name, value: size) in _sizes.entries) {
    group('$name ${size.width.toInt()}×${size.height.toInt()}', () {
      // ------------------------------------------------ 1. PIN session lock
      testWidgets('back office: profile menu «Заблокировать» → PIN login', (tester) async {
        final (f, _) = await _store(tester);
        final app = await _pumpApp(tester, f.db, size, login: f.owner);
        expect(app.container.read(routerProvider).state.uri.path, '/app/dashboard');
        await app.tap(find.byTooltip('Профиль'));
        await app.tap(find.text('Заблокировать / сменить кассира').last);
        _expectLogin(app);
        await app.dispose();
      });

      testWidgets('back office: the menu (sidebar / rail / burger drawer) has «Заблокировать»', (tester) async {
        final (f, _) = await _store(tester);
        final app = await _pumpApp(tester, f.db, size, login: f.owner);
        if (name == 'phone') await app.tap(find.byTooltip('Меню'));
        await app.tap(find.byTooltip('Заблокировать / сменить кассира'));
        _expectLogin(app);
        await app.dispose();
      });

      testWidgets('till (cashier): profile menu «Заблокировать» → PIN login', (tester) async {
        final (f, cashier) = await _store(tester);
        final app = await _pumpApp(tester, f.db, size, login: cashier);
        expect(app.container.read(routerProvider).state.uri.path, '/pos');
        await app.tap(find.byTooltip('Профиль'));
        await app.tap(find.text('Заблокировать / сменить кассира').last);
        _expectLogin(app);
        await app.dispose();
      });

      // ----------------------------------- 2. cloud sign-out (disconnect)
      testWidgets('Settings → Синхронизация «Отключить»: back to the sign-in, data kept', (tester) async {
        final (f, _) = await _store(tester);
        final server = FakeSyncServer()..addUser(testEmail, testPassword);
        _size(tester, size);
        final c = ProviderContainer(overrides: [
          databaseProvider.overrideWithValue(f.db),
          syncTransportFactoryProvider.overrideWithValue((_) => server.client()),
          settingsDocumentsDirProvider.overrideWithValue(() async => Directory.systemTemp),
        ]);
        c.read(sessionProvider.notifier).login(f.owner);
        await tester.pumpWidget(UncontrolledProviderScope(
            container: c, child: const MaterialApp(home: SettingsScreen())));
        final app = _App(tester, c, f.db);
        await app.settle();
        await app.drive(() async {
          final s = c.read(syncServiceProvider);
          await s.signIn(endpoint: testEndpoint, email: testEmail, password: testPassword);
          await s.createStoreAndUpload(name: 'Облачный магазин', environment: StoreEnvironment.test);
        });
        await app.tapKey('nav-sync');
        await app.tapKey('sync-disconnect');
        expect(find.text('Отключить синхронизацию?'), findsOneWidget);
        await app.tap(find.widgetWithText(FilledButton, 'Отключить'));
        expect(await app.drive(c.read(syncServiceProvider).isConnected), isFalse);
        expect(find.text('Синхронизация выключена'), findsOneWidget);
        expect(find.byKey(const ValueKey('sync-disconnect')), findsNothing);
        await app.dispose();
      });

      // ----------------------------------------- 3./4. platform console
      testWidgets('console sign-in: «Вернуться ко входу» and Android back lead to the PIN login', (tester) async {
        final w = (await tester.runAsync(() => seedPlatform(stores: false)))!;
        final (f, _) = await _store(tester);
        final app = await _pumpApp(tester, f.db, size, overrides: platformOverrides(w.emu));
        await app.tapKey('login-platform');
        expect(find.text('Вход в консоль платформы'), findsOneWidget);
        expect(find.text('Вернуться ко входу в магазин'), findsOneWidget);
        await app.tapKey('platform-back-to-shop');
        _expectLogin(app);

        await app.tapKey('login-platform');
        expect(find.byType(PlatformScreen), findsOneWidget);
        await app.back();
        expect(find.byType(PlatformScreen), findsNothing, reason: 'Android back leaves the console, not the app');
        _expectLogin(app);
        await app.dispose();
      });

      testWidgets('console: «Выйти» shows the sign-in with a way back; Android back leaves; session dropped',
          (tester) async {
        final w = (await tester.runAsync(() => seedPlatform(stores: false)))!;
        final (f, _) = await _store(tester);
        final app = await _pumpApp(tester, f.db, size, overrides: platformOverrides(w.emu));
        app.container.read(routerProvider).go('/platform');
        await app.settle();
        await _signIn(app, platformOwnerEmail);
        expect(find.byKey(const ValueKey('platform-console')), findsOneWidget);

        await app.tapKey('platform-sign-out');
        expect(find.text('Вход в консоль платформы'), findsOneWidget);
        expect(find.byKey(const ValueKey('platform-back-to-shop')), findsOneWidget);
        await _signIn(app, platformOwnerEmail);
        expect(find.byKey(const ValueKey('platform-console')), findsOneWidget);

        await app.back();
        _expectLogin(app);
        await app.settle(3);
        expect(app.container.read(platformSessionProvider).signedIn, isFalse);
        await app.dispose();
      });

      testWidgets('console from the settings (PIN session): «Выйти из консоли» returns to the settings',
          (tester) async {
        final w = (await tester.runAsync(() => seedPlatform(stores: false)))!;
        final (f, _) = await _store(tester);
        final app = await _pumpApp(tester, f.db, size, overrides: platformOverrides(w.emu), login: f.owner);
        app.container.read(routerProvider).go('/app/settings');
        await app.settle();
        unawaited(app.container.read(routerProvider).push('/platform'));
        await app.settle();
        expect(find.byType(PlatformScreen), findsOneWidget);
        await app.tapKey('platform-leave');
        expect(find.byType(PlatformScreen), findsNothing);
        expect(find.byType(SettingsScreen), findsOneWidget);
        expect(app.container.read(sessionProvider), isNotNull, reason: 'the shop session is untouched');
        await app.dispose();
      });

      testWidgets('claim card: «Войти другим аккаунтом» and «Вернуться ко входу»', (tester) async {
        final w = (await tester.runAsync(() => seedPlatform(claim: false)))!;
        final (f, _) = await _store(tester);
        final app = await _pumpApp(tester, f.db, size, overrides: platformOverrides(w.emu));
        app.container.read(routerProvider).go('/platform');
        await app.settle();
        await _signIn(app, platformOwnerEmail);
        expect(find.byKey(const ValueKey('platform-claim')), findsOneWidget);
        await app.tapKey('platform-claim-sign-out');
        expect(find.text('Вход в консоль платформы'), findsOneWidget);
        await _signIn(app, platformOwnerEmail);
        await app.tapKey('platform-back-to-shop');
        _expectLogin(app);
        await app.dispose();
      });

      testWidgets('no-access card: «Вернуться ко входу» and Android back', (tester) async {
        final w = (await tester.runAsync(() => seedPlatform(stores: false)))!;
        final (f, _) = await _store(tester);
        final app = await _pumpApp(tester, f.db, size, overrides: platformOverrides(w.emu));
        app.container.read(routerProvider).go('/platform');
        await app.settle();
        await _signIn(app, platformStrangerEmail);
        expect(find.byKey(const ValueKey('platform-no-access')), findsOneWidget);
        await app.tapKey('platform-back-to-shop');
        _expectLogin(app);

        app.container.read(routerProvider).go('/platform');
        await app.settle();
        await _signIn(app, platformStrangerEmail);
        await app.back();
        _expectLogin(app);
        await app.dispose();
      });

      // --------------------------------- 5. console on a fresh install
      testWidgets('fresh install: the wizard opens the console; back returns to the wizard', (tester) async {
        final w = (await tester.runAsync(() => seedPlatform(stores: false)))!;
        final db = memoryDb();
        final app = await _pumpApp(tester, db, size, overrides: platformOverrides(w.emu));
        expect(find.byType(SetupScreen), findsOneWidget);
        await app.tapKey('setup-platform');
        expect(find.text('Вход в консоль платформы'), findsOneWidget);
        expect(find.text('Вернуться к настройке магазина'), findsOneWidget);
        await _signIn(app, platformOwnerEmail);
        expect(find.byKey(const ValueKey('platform-console')), findsOneWidget,
            reason: 'the platform owner manages stores without a store on this laptop');
        await app.back();
        expect(find.byType(SetupScreen), findsOneWidget);
        expect(find.byType(PlatformScreen), findsNothing);

        await app.tapKey('setup-platform');
        await app.tapKey('platform-back-to-shop');
        expect(find.byType(SetupScreen), findsOneWidget);
        await app.dispose();
      });

      // ------------------------------------- 6./7. setup wizard
      testWidgets('wizard: Android back goes one step back; join panel back returns to the wizard',
          (tester) async {
        final server = FakeSyncServer()..addUser(testEmail, testPassword);
        final db = memoryDb();
        final app = await _pumpApp(tester, db, size,
            overrides: [syncTransportFactoryProvider.overrideWithValue((_) => server.client())]);
        expect(find.text('Шаг 1 из 3'), findsWidgets);
        await tester.enterText(find.byType(TextFormField).first, 'Мой магазин');
        await app.tap(find.text('Далее'));
        expect(find.text('Шаг 2 из 3'), findsWidgets);
        await app.back();
        expect(find.text('Шаг 1 из 3'), findsWidgets);
        expect(find.byType(SetupScreen), findsOneWidget);

        await app.tapKey('setup-join');
        expect(find.text('Подключение к магазину'), findsOneWidget);
        await app.back();
        expect(find.text('Подключение к магазину'), findsNothing);
        expect(find.text('Шаг 1 из 3'), findsWidgets);

        // Signed in with the wrong account: «Сменить аккаунт».
        await app.tapKey('setup-join');
        await _fillSyncSignIn(tester);
        await app.tapKey('sync-sign-in');
        expect(find.text('Вход выполнен: $testEmail'), findsOneWidget);
        await app.tapKey('setup-join-switch-account');
        expect(find.byKey(const ValueKey('sync-email')), findsOneWidget);
        await app.tapKey('setup-join-back');
        expect(find.text('Шаг 1 из 3'), findsWidgets);
        await app.dispose();
      });
    });
  }

  testWidgets('interrupted join: «Отключиться от магазина» is a way out; only that store can be rejoined',
      (tester) async {
    final server = FakeSyncServer()..addUser(testEmail, testPassword);
    final storeId = (await tester.runAsync(() => _seedCloudStore(server, 'Облачный магазин')))!;
    final db = memoryDb();
    final app = await _pumpApp(tester, db, _sizes['phone']!,
        overrides: [syncTransportFactoryProvider.overrideWithValue((_) => server.client())]);
    final svc = app.container.read(syncServiceProvider);
    svc.debugBeforeApply = (i, change) async {
      if (change.entity == 'settings') throw StateError('connection lost');
    };
    await app.tapKey('setup-join');
    await _fillSyncSignIn(tester);
    await app.tapKey('sync-sign-in');
    await app.tapKey('setup-join-submit', 20);
    expect(find.text('Повторить загрузку'), findsOneWidget);
    expect(find.byKey(const ValueKey('setup-join-abort')), findsOneWidget);

    await app.tapKey('setup-join-abort');
    expect(find.text('Прервать подключение?'), findsOneWidget);
    await app.tap(find.descendant(of: find.byType(Dialog), matching: find.text('Отключиться от магазина')), 14);
    expect(await app.drive(svc.isConnected), isFalse);
    expect(await app.drive(svc.joinAborted), isTrue);
    expect(find.byKey(const ValueKey('setup-join-leftover')), findsOneWidget);
    expect(find.byKey(const ValueKey('setup-join-back')), findsNothing, reason: 'no local store on top');
    expect(find.text('Далее'), findsNothing);

    // Another store of the account is refused (rows of the first one stay).
    final otherId = (await tester.runAsync(() => _seedCloudStore(server, 'Другой магазин')))!;
    final refused = await app.drive(() async {
      await svc.signIn(endpoint: testEndpoint, email: testEmail, password: testPassword);
      try {
        await svc.joinStore(otherId);
        return null;
      } on SyncException catch (e) {
        return e.kind;
      }
    });
    expect(refused, SyncErrorKind.notEmpty);
    expect(await app.drive(svc.isConnected), isFalse);

    // The connection is back: the same store is joined again and the wizard
    // finishes on the PIN login.
    svc.debugBeforeApply = null;
    await _fillSyncSignIn(tester);
    await app.tapKey('sync-sign-in');
    await app.tap(find.text('Облачный магазин'));
    await app.tapKey('setup-join-submit', 24);
    expect(find.text('Введите PIN-код'), findsOneWidget);
    expect(await app.drive(() => db.getSetting('setup_done')), '1');
    expect(await app.drive(svc.joinAborted), isFalse);
    expect(storeId, isNotEmpty);
    await app.dispose();
  });

  for (final MapEntry(key: name, value: size) in _sizes.entries) {
    testWidgets('$name: interrupted join left behind: the console and «Добавить магазин» are ways out',
        (tester) async {
      // The store of the interrupted join was deleted or the account lost
      // access: rejoining is impossible, a local store on top is refused.
      final server = FakeSyncServer()..addUser(testEmail, testPassword);
      final db = memoryDb();
      await tester.runAsync(() => db.customStatement(
          "INSERT OR REPLACE INTO sync_state (key, value) VALUES ('${SyncKeys.joinAborted}', '1')"));
      final support = (await tester.runAsync(() async => Directory.systemTemp.createTempSync('dreampos_leftover')))!;
      addTearDown(() {
        try {
          support.deleteSync(recursive: true);
        } catch (_) {}
      });
      final fs = StoreProfilesFs(support);
      final load = (await tester.runAsync(fs.load))!;
      var restarts = 0;
      final app = await _pumpApp(tester, db, size, overrides: [
        syncTransportFactoryProvider.overrideWithValue((_) => server.client()),
        storeProfilesBootProvider.overrideWithValue(StoreProfilesBoot(fs, load)),
        appRestartProvider.overrideWithValue(() async => restarts++),
      ]);
      expect(find.byKey(const ValueKey('setup-join-leftover')), findsOneWidget);
      expect(find.byKey(const ValueKey('setup-join-back')), findsNothing, reason: 'no local store on top');
      expect(find.byKey(const ValueKey('setup-platform')), findsOneWidget);
      expect(find.byKey(const ValueKey('setup-add-store')), findsOneWidget);
      await app.tapKey('setup-add-store');
      expect(find.text('Добавить магазин на это устройство?'), findsOneWidget);
      await app.tap(find.text('Добавить и перезапустить'));
      for (var i = 0; i < 40 && restarts == 0; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(restarts, 1, reason: 'restarts into a new, empty store');
      final reg = (await tester.runAsync(fs.load))!.registry;
      expect(reg.active, isNot(kDefaultProfileId));
      expect(reg.previous, kDefaultProfileId, reason: '«Вернуться к …» leads back to the left-behind data');
      await app.dispose();
    });
  }
}

Future<void> _signIn(_App app, String email) async {
  await app.tester.enterText(find.byKey(const ValueKey('sync-email')), email);
  await app.tester.enterText(find.byKey(const ValueKey('sync-password')), platformPassword);
  await app.tapKey('sync-sign-in', 14);
}

Future<void> _fillSyncSignIn(WidgetTester tester) async {
  await tester.enterText(find.byKey(const ValueKey('sync-project-id')), testEndpoint.projectId);
  await tester.enterText(find.byKey(const ValueKey('sync-api-key')), testEndpoint.apiKey);
  await tester.enterText(find.byKey(const ValueKey('sync-email')), testEmail);
  await tester.enterText(find.byKey(const ValueKey('sync-password')), testPassword);
  await tester.pump();
}

/// A store created on another register with an owner and settings.
Future<String> _seedCloudStore(FakeSyncServer server, String name) async {
  final db = memoryDb();
  await AuthService(db).createUser(name: 'Хозяин', role: Role.owner, pin: '2580');
  await db.setSetting('store_name', name);
  await db.setSetting('currency_code', 'UZS');
  final svc = SyncService(db, transportFactory: (_) => server.client());
  await svc.signIn(endpoint: testEndpoint, email: testEmail, password: testPassword);
  final info = await svc.createStoreAndUpload(name: name, environment: StoreEnvironment.test);
  svc.dispose();
  await db.close();
  return info.id;
}

void unawaited(Future<void> f) {}
