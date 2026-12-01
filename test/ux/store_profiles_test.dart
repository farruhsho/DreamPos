// R5b «тот же ноутбук в другом магазине»: store profiles on the login screen
// («Добавить магазин» / «Сменить магазин»), the way back from the onboarding
// of a freshly added store (exit path) and the list in Settings → Данные, at
// phone (375×812) and desktop (1280×800) width. The registry lives in a temp
// folder; the restart is a fake that only counts.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/store_profiles.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/auth/login_screen.dart';
import 'package:dreampos/features/onboarding/setup_screen.dart';
import 'package:dreampos/features/settings/settings_screen.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart' show parkedCartsFileProvider;
import 'package:dreampos/modules/m22_data/application/providers.dart' show syncTransportFactoryProvider;
import 'package:dreampos/modules/m22_data/application/store_profiles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers.dart';
import '../support/fake_sync_server.dart';

const _sizes = {'phone': Size(375, 812), 'desktop': Size(1280, 800)};

/// The real registry file, written with SYNC IO: async file IO started
/// inside a widget test's fake-async zone never completes.
class _SyncFs extends StoreProfilesFs {
  _SyncFs(super.supportDir);

  @override
  Future<void> save(ProfileRegistry reg, {DateTime? now}) async {
    supportDir.createSync(recursive: true);
    registryFile.writeAsStringSync(reg.encode(), flush: true);
  }

  @override
  Future<ProfileRegistry> add(ProfileRegistry reg, {DateTime? now}) async {
    const id = 'new12345';
    dirOf(id).createSync(recursive: true);
    final next = reg.copyWith(active: id, previous: reg.active, profiles: [...reg.profiles, const StoreProfile(id: id)]);
    await save(next);
    return next;
  }
}

class _World {
  _World(this.tester, this.container, this.fs);
  final WidgetTester tester;
  final ProviderContainer container;
  final StoreProfilesFs fs;
  int restarts = 0;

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

  /// Lets the real file IO of the registry finish (fake async does not).
  Future<void> io() async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The registry as the next start would read it.
  Future<ProfileLoad> load() async => (await tester.runAsync(fs.load))!;

  Future<void> dispose(AppDatabase db) async {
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

Future<Directory> _support(WidgetTester tester) async {
  final d = (await tester.runAsync(() async => Directory.systemTemp.createTempSync('dreampos_r5b')))!;
  addTearDown(() {
    try {
      d.deleteSync(recursive: true);
    } catch (_) {}
  });
  return d;
}

/// The app on [db] with the profiles of [support] ([reg] saved first when
/// given), the whole app or only [home].
Future<_World> _pump(WidgetTester tester, AppDatabase db, Size size, Directory support,
    {ProfileRegistry? reg, Widget? home, User? login, List<Override> extra = const []}) async {
  _size(tester, size);
  final fs = _SyncFs(support);
  final load = (await tester.runAsync(() async {
    if (reg != null) {
      for (final e in reg.profiles) {
        await fs.dirOf(e.id).create(recursive: true);
      }
      await fs.save(reg);
    }
    return fs.load();
  }))!;
  late _World w;
  final c = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(db),
    parkedCartsFileProvider.overrideWithValue(() async => null),
    productPhotoDirProvider.overrideWithValue(() async => Directory.systemTemp),
    storeProfilesBootProvider.overrideWithValue(StoreProfilesBoot(fs, load)),
    appRestartProvider.overrideWithValue(() async => w.restarts++),
    ...extra,
  ]);
  w = _World(tester, c, fs);
  if (login != null) c.read(sessionProvider.notifier).login(login);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: home == null ? const DreamPosApp() : MaterialApp(home: home),
  ));
  await w.settle();
  return w;
}

Future<Fixture> _store(WidgetTester tester, {String name = 'Тестовый магазин'}) async =>
    (await tester.runAsync(() async {
      final f = await Fixture.create();
      await f.db.setSetting('setup_done', '1');
      await f.db.setSetting('store_name', name);
      return f;
    }))!;

ProfileRegistry _two({String active = kDefaultProfileId, String? previous}) => ProfileRegistry(
      active: active,
      previous: previous,
      profiles: const [
        StoreProfile(id: kDefaultProfileId, label: 'Тестовый магазин'),
        StoreProfile(id: 'abcd1234', label: 'Второй магазин'),
      ],
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  for (final MapEntry(key: name, value: size) in _sizes.entries) {
    group('$name ${size.width.toInt()}×${size.height.toInt()}', () {
      testWidgets('one store: «Добавить магазин» creates a profile and restarts into it', (tester) async {
        final f = await _store(tester);
        final support = await _support(tester);
        final w = await _pump(tester, f.db, size, support);
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.byKey(const ValueKey('login-store-position')), findsNothing);
        expect(find.text('Добавить магазин'), findsOneWidget);
        expect(w.fs.registryFile.existsSync(), isFalse, reason: 'a single store writes no registry');

        await w.tapKey('login-stores');
        expect(find.text('Магазины на этом устройстве'), findsOneWidget);
        expect(find.descendant(of: find.byKey(const ValueKey('profile-default')), matching: find.text('Тестовый магазин')),
            findsOneWidget);
        expect(find.text('Открыт сейчас'), findsOneWidget);
        await w.tapKey('profiles-add');
        expect(find.text('Добавить магазин на это устройство?'), findsOneWidget);
        await w.tap(find.widgetWithText(FilledButton, 'Добавить и перезапустить'));
        await w.io();
        expect(w.restarts, 1);

        final load = await w.load();
        expect(load.registry.profiles, hasLength(2));
        expect(load.registry.active, isNot(kDefaultProfileId));
        expect(load.registry.previous, kDefaultProfileId);
        // The open store keeps its own name in the list (not «Магазин 1»),
        // and the new, empty store does not inherit it while the restart
        // is pending.
        expect(load.registry.byId(kDefaultProfileId)!.label, 'Тестовый магазин');
        expect(load.registry.current.label, isNull);
        await w.settle();
        expect((await w.load()).registry.current.label, isNull);
        expect(Directory(p.join(support.path, 'profiles', load.registry.active)).existsSync(), isTrue);
        expect(w.container.read(sessionProvider), isNull, reason: 'no PIN session is opened by a switch');
        await w.dispose(f.db);
      });

      testWidgets('cancel keeps everything as it was', (tester) async {
        final f = await _store(tester);
        final support = await _support(tester);
        final w = await _pump(tester, f.db, size, support);
        await w.tapKey('login-stores');
        await w.tapKey('profiles-add');
        await w.tap(find.text('Отмена').last);
        expect(w.restarts, 0);
        expect(w.fs.registryFile.existsSync(), isFalse);
        expect(Directory(p.join(support.path, 'profiles')).existsSync(), isFalse);
        await w.dispose(f.db);
      });

      testWidgets('two stores: «Магазин 1 из 2», «Сменить магазин» → the other store (restart)', (tester) async {
        final f = await _store(tester);
        final support = await _support(tester);
        final w = await _pump(tester, f.db, size, support, reg: _two());
        // desktop: its own line under the store; phone: in the clock line
        expect(find.textContaining('Магазин 1 из 2'), findsOneWidget);
        await w.tapKey('login-stores');
        expect(find.text('Второй магазин'), findsOneWidget);
        await w.tapKey('profile-abcd1234');
        expect(find.text('Перейти в «Второй магазин»?'), findsOneWidget);
        await w.tap(find.widgetWithText(FilledButton, 'Перейти'));
        await w.io();
        expect(w.restarts, 1);
        final load = await w.load();
        expect(load.registry.active, 'abcd1234');
        expect(load.registry.previous, kDefaultProfileId);
        await w.dispose(f.db);
      });

      testWidgets('a store added here: onboarding «Вернуться к …» goes back and hides the unused profile',
          (tester) async {
        final db = memoryDb();
        final support = await _support(tester);
        final w = await _pump(tester, db, size, support,
            reg: _two(active: 'abcd1234', previous: kDefaultProfileId)
                .update('abcd1234', (e) => const StoreProfile(id: 'abcd1234')),
            extra: [syncTransportFactoryProvider.overrideWithValue((_) => FakeSyncServer().client())]);
        expect(find.byType(SetupScreen), findsOneWidget);
        expect(find.text('Вернуться к «Тестовый магазин»'), findsOneWidget);

        // also from the «Подключиться к существующему магазину» panel
        await w.tapKey('setup-join');
        expect(find.byKey(const ValueKey('setup-back-to-profile')), findsOneWidget);
        await w.tapKey('setup-back-to-profile');
        await w.io();
        expect(w.restarts, 1);
        final load = await w.load();
        expect(load.registry.active, kDefaultProfileId);
        expect(load.registry.byId('abcd1234')!.hidden, isTrue, reason: 'never set up: hidden, folder kept');
        expect(Directory(p.join(support.path, 'profiles', 'abcd1234')).existsSync(), isTrue);
        expect(load.registry.hasChoice, isFalse);
        await w.dispose(db);
      });

      testWidgets('a damaged registry: the login says the main store was opened', (tester) async {
        final f = await _store(tester);
        final support = await _support(tester);
        await tester.runAsync(() async => File(p.join(support.path, 'profiles.json')).writeAsString('{broken'));
        final w = await _pump(tester, f.db, size, support);
        expect(find.byKey(const ValueKey('login-profile-notice')), findsOneWidget);
        expect(find.textContaining('открыт основной магазин'), findsOneWidget);
        await w.dispose(f.db);
      });
    });
  }

  testWidgets('the open store name is written into the list (registry exists)', (tester) async {
    final f = await _store(tester, name: 'Новое имя');
    final support = await _support(tester);
    final w = await _pump(tester, f.db, const Size(1280, 800), support, reg: _two());
    await w.io();
    final load = await w.load();
    expect(load.registry.byId(kDefaultProfileId)!.label, 'Новое имя');
    await w.dispose(f.db);
  });

  testWidgets('Settings → Данные: the stores of this device, rename and hide (files kept)', (tester) async {
    final f = await _store(tester);
    final support = await _support(tester);
    final w = await _pump(tester, f.db, const Size(1280, 800), support,
        reg: _two(), home: const SettingsScreen(), login: f.owner);
    await w.tapKey('nav-data');
    expect(find.byKey(const ValueKey('settings-profiles')), findsOneWidget);
    expect(find.textContaining('Магазин 1 из 2'), findsOneWidget);
    // the open store and the default one cannot be hidden
    expect(find.byKey(const ValueKey('settings-profile-hide-default')), findsNothing);

    await w.tapKey('settings-profile-rename-abcd1234');
    await tester.enterText(find.byType(TextField).last, 'Склад на Чиланзаре');
    await w.tap(find.widgetWithText(FilledButton, 'OK'));
    await w.io();
    expect(find.text('Склад на Чиланзаре'), findsOneWidget);

    await w.tapKey('settings-profile-hide-abcd1234');
    await w.io();
    expect(find.text('Скрыт, данные сохранены'), findsOneWidget);
    final load = await w.load();
    expect(load.registry.byId('abcd1234')!.label, 'Склад на Чиланзаре');
    expect(load.registry.byId('abcd1234')!.hidden, isTrue);
    expect(Directory(p.join(support.path, 'profiles', 'abcd1234')).existsSync(), isTrue);
    await w.dispose(f.db);
  });

  testWidgets('a name typed for the open store survives the restart; cleared, the store name comes back',
      (tester) async {
    final f = await _store(tester);
    final support = await _support(tester);
    var w = await _pump(tester, f.db, const Size(1280, 800), support,
        reg: _two(), home: const SettingsScreen(), login: f.owner);
    await w.io();
    await w.tapKey('nav-data');
    await w.tapKey('settings-profile-rename-default');
    await tester.enterText(find.byType(TextField).last, 'Чиланзар');
    await w.tap(find.widgetWithText(FilledButton, 'OK'));
    await w.io();
    expect((await w.load()).registry.byId(kDefaultProfileId)!.label, 'Чиланзар');
    // «Restart»: a new process reads the registry file; the store's own
    // name (setting) is unchanged and must not overwrite the typed one.
    await tester.pumpWidget(const SizedBox());
    w.container.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    w = await _pump(tester, f.db, const Size(1280, 800), support, home: const SettingsScreen(), login: f.owner);
    await w.io();
    final kept = (await w.load()).registry.byId(kDefaultProfileId)!;
    expect(kept.label, 'Чиланзар');
    expect(kept.customLabel, isTrue);
    // Cleared: back to the store's own name, which follows the store again.
    await w.tapKey('nav-data');
    await w.tapKey('settings-profile-rename-default');
    await tester.enterText(find.byType(TextField).last, '');
    await w.tap(find.widgetWithText(FilledButton, 'OK'));
    await w.io();
    final back = (await w.load()).registry.byId(kDefaultProfileId)!;
    expect(back.label, 'Тестовый магазин');
    expect(back.customLabel, isFalse);
    await w.dispose(f.db);
  });

  testWidgets('no profiles where they are not available (web / iOS / no boot)', (tester) async {
    final f = await _store(tester);
    _size(tester, const Size(1280, 800));
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(f.db),
      parkedCartsFileProvider.overrideWithValue(() async => null),
      productPhotoDirProvider.overrideWithValue(() async => Directory.systemTemp),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const DreamPosApp()));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('login-stores')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(f.db.close);
  });
}
