// «Обновить» in one step (the owner, 2026-12-04) in the whole app: the till
// bar's update button (desktop with its label, phone as an icon), one
// question, the download with its progress window («Свернуть» keeps it
// going), the U‑1 question and the backup, then the installer; an open
// receipt is refused first; a cashier gets the notes and whom to ask. Also
// the background check: throttled on return to the app, never undoing a
// download that started meanwhile, never dropping a downloaded package.
// No real server: a MockClient appcast and package.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/env/app_env.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/settings/settings_providers.dart';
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
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers.dart';

const _castUrl = 'https://updates.example.test/update/appcast.json';
final _installer = utf8.encode('signed installer ' * 300);

Map<String, Object?> _cast() => {
      'versions': [
        {
          'version': '1.5.0',
          'build': 2,
          'channel': 'pilot',
          'platform': 'windows',
          'url': 'https://updates.example.test/DreamPOS-setup-1.5.0.exe',
          'sha256': sha256.convert(_installer).toString(),
          'size': _installer.length,
          'notes': {'ru': 'Генерация штрихкодов'},
        },
      ],
    };

/// The fake server: counts appcast requests; [hold] delays the package
/// (or, with [holdCast], the appcast) until completed.
class _Server {
  int castRequests = 0;
  Completer<void>? hold;
  bool holdCast = false;

  MockClient get client => MockClient((r) async {
        if (r.url.toString() == _castUrl) {
          castRequests++;
          if (holdCast) await hold?.future;
          return http.Response.bytes(utf8.encode(jsonEncode(_cast())), 200);
        }
        if (!holdCast) await hold?.future;
        return http.Response.bytes(_installer, 200);
      });
}

class _App {
  _App(this.tester, this.container, this.f, this.tea, this.server, this.started, this.exits);
  final WidgetTester tester;
  final ProviderContainer container;
  final Fixture f;

  /// A product made before the app starts (drift is not used from both
  /// the fake and the real zone while the app runs).
  final Product tea;
  AppDatabase get db => f.db;
  final _Server server;
  final List<String> started;
  final List<int> exits;

  UpdateState get state => container.read(updateControllerProvider);

  Future<void> settle([int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Real IO until [done] (at most ~20 s under a loaded suite).
  Future<void> ioUntil(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> tap(Finder f, [int n = 10]) async {
    await tester.tap(f.first);
    await settle(n);
  }

  Future<void> tapKey(String key, [int n = 10]) => tap(find.byKey(ValueKey(key)), n);

  Future<void> check() async {
    var done = false;
    container.read(updateControllerProvider.notifier).check().whenComplete(() => done = true);
    await ioUntil(() => done);
    await settle();
  }

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(db.close);
  }
}

Future<_App> _pump(WidgetTester tester, Size size, {bool cashier = false}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final (f, user, tea, tmp) = (await tester.runAsync(() async {
    final f = await Fixture.create();
    await f.db.setSetting('setup_done', '1');
    await f.db.setSetting('store_name', 'Тестовый магазин');
    final u = cashier ? await AuthService(f.db).createUser(name: 'Кассир', role: Role.cashier, pin: '4826') : f.owner;
    final tea = await f.product('Чай', price: 5000);
    return (f, u, tea, await Directory.systemTemp.createTemp('dreampos_one_step'));
  }))!;
  addTearDown(() => tester.runAsync(() => tmp.delete(recursive: true)));
  final server = _Server();
  final started = <String>[];
  final exits = <int>[];
  final c = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(f.db),
    parkedCartsFileProvider.overrideWithValue(() async => null),
    productPhotoDirProvider.overrideWithValue(() async => Directory.systemTemp),
    appEnvProvider.overrideWithValue(const AppEnv(updateUrl: _castUrl, updateChannel: 'pilot')),
    updaterProvider.overrideWithValue(Updater(
      client: server.client,
      tempDir: () async => Directory(p.join(tmp.path, 'updates'))..createSync(recursive: true),
      current: SemVer.parse('1.0.0'),
      build: 1,
      windows: true,
      startInstaller: (exe, args) async => started.add(p.basename(exe)),
    )),
    updateBackupServiceProvider.overrideWith((ref) =>
        BackupService(f.db, () async => tmp, dbPath: () async => p.join(tmp.path, 'app', 'dreampos.sqlite'))),
    settingsDocumentsDirProvider.overrideWithValue(() async => tmp),
    appExitProvider.overrideWithValue(() async => exits.add(1)),
  ]);
  c.read(sessionProvider.notifier).login(user);
  await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const DreamPosApp()));
  final app = _App(tester, c, f, tea, server, started, exits);
  await app.settle();
  c.read(routerProvider).go('/pos');
  await app.settle();
  return app;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('desktop till: «Обновление 1.5.0» → one question → download → U-1 → backup → installer', (tester) async {
    final app = await _pump(tester, const Size(1280, 800));
    expect(find.byKey(const Key('pos-update')), findsNothing, reason: 'nothing before a check');
    await app.check();
    expect(find.byKey(const Key('pos-update')), findsOneWidget);
    expect(find.text('Обновление 1.5.0'), findsOneWidget);
    expect(find.byKey(const ValueKey('app-banner-update-available')), findsNothing, reason: 'no strip on the till');

    // An open receipt is refused before anything is asked or downloaded.
    app.container.read(cartProvider.notifier).addProduct(app.tea);
    await app.settle();
    await app.tapKey('pos-update');
    expect(find.textContaining('В кассе открыт чек'), findsOneWidget);
    expect(find.text('Обновить DreamPOS до версии 1.5.0?'), findsNothing);
    expect(app.state.phase, UpdatePhase.available);
    app.container.read(cartProvider.notifier).clear();
    await app.settle(30);

    await app.tapKey('pos-update');
    expect(find.text('Обновить DreamPOS до версии 1.5.0?'), findsOneWidget);
    expect(find.textContaining('сделает резервную копию и перезапустится'), findsOneWidget);
    await app.tap(find.text('Обновить'), 2);
    await app.ioUntil(() => find.text('Установить обновление сейчас?').evaluate().isNotEmpty);
    // The fixture's shift is open on this register: U-1 asks first.
    expect(find.textContaining('На этой кассе открыта смена'), findsOneWidget);
    expect(app.started, isEmpty);
    await app.tap(find.text('Всё равно установить'), 2);
    await app.ioUntil(() => app.exits.isNotEmpty);
    expect(app.started, ['DreamPOS-1.5.0+2-setup.exe'], reason: 'the verified installer, once');
    expect(app.exits, [1], reason: 'Windows: the app closes for the installer');
    expect(app.state.backupName, startsWith('auto-before-update-1.5.0-'));
    await app.dispose();
  });

  testWidgets('«Свернуть»: the download goes on, the button says «Установить обновление», a check keeps the package',
      (tester) async {
    final app = await _pump(tester, const Size(1280, 800));
    await app.check();
    app.server.hold = Completer<void>();
    await app.tapKey('pos-update');
    await app.tap(find.text('Обновить'), 3);
    expect(find.byKey(const ValueKey('update-download-dialog')), findsOneWidget);
    expect(app.state.phase, UpdatePhase.downloading);
    expect(find.textContaining('Скачивание 0%'), findsOneWidget, reason: 'the till button shows the progress');
    await app.tapKey('update-download-hide');
    expect(find.byKey(const ValueKey('update-download-dialog')), findsNothing);

    app.server.hold!.complete();
    await app.ioUntil(() => app.state.phase == UpdatePhase.verified);
    await app.settle();
    expect(find.text('Установить обновление'), findsOneWidget);
    expect(find.text('Установить обновление сейчас?'), findsNothing, reason: 'minimized: nothing pops up by itself');
    expect(app.started, isEmpty);

    // The hourly check must not throw the downloaded package away.
    final file = app.state.file;
    await app.check();
    expect(app.state.phase, UpdatePhase.verified);
    expect(app.state.file, same(file));

    await app.tapKey('pos-update');
    await app.tap(find.text('Обновить'), 2);
    await app.ioUntil(() => find.text('Всё равно установить').evaluate().isNotEmpty);
    await app.tap(find.text('Всё равно установить'), 2);
    await app.ioUntil(() => app.exits.isNotEmpty);
    expect(app.started, ['DreamPOS-1.5.0+2-setup.exe']);
    await app.dispose();
  });

  testWidgets('phone till: the update icon; a cashier gets the notes and whom to ask', (tester) async {
    final app = await _pump(tester, const Size(375, 812), cashier: true);
    expect(app.container.read(routerProvider).state.uri.path, '/pos');
    await app.check();
    expect(find.byKey(const ValueKey('phone-update')), findsOneWidget);
    await app.tapKey('phone-update');
    expect(find.byKey(const ValueKey('update-notes-dialog')), findsOneWidget);
    expect(find.text('Генерация штрихкодов'), findsOneWidget);
    expect(find.textContaining('Обновление устанавливает владелец или администратор'), findsOneWidget);
    expect(find.byKey(const ValueKey('update-notes-update')), findsNothing, reason: 'a cashier cannot install');
    expect(find.text('Обновить DreamPOS до версии 1.5.0?'), findsNothing);
    await app.dispose();
  });

  testWidgets('phone back office: the strip has «Обновить», which asks the one question', (tester) async {
    final app = await _pump(tester, const Size(375, 812));
    app.container.read(routerProvider).go('/app/dashboard');
    await app.settle();
    await app.check();
    expect(find.byKey(const ValueKey('app-banner-update-available')), findsOneWidget);
    await app.tap(find.descendant(of: find.byKey(const ValueKey('app-banner-update-available')), matching: find.text('Обновить')));
    expect(find.text('Обновить DreamPOS до версии 1.5.0?'), findsOneWidget);
    await app.tap(find.text('Отмена'));
    expect(app.state.phase, UpdatePhase.available, reason: 'cancelled: nothing downloaded');
    await app.dispose();
  });

  testWidgets('background check: throttled on return, and a download started meanwhile wins', (tester) async {
    final app = await _pump(tester, const Size(1280, 800));
    final ctl = app.container.read(updateControllerProvider.notifier);
    await app.check();
    final asked = app.server.castRequests;
    await tester.runAsync(() => ctl.checkIfStale(now: DateTime.now().add(const Duration(minutes: 5))));
    expect(app.server.castRequests, asked, reason: 'checked 5 min ago: skipped');
    await tester.runAsync(() => ctl.checkIfStale(now: DateTime.now().add(const Duration(minutes: 20))));
    expect(app.server.castRequests, asked + 1);

    // A silent check is in flight when the download starts: its answer must
    // not turn the download back into «available».
    app.server
      ..hold = Completer<void>()
      ..holdCast = true;
    var checked = false;
    final before = app.server.castRequests;
    ctl.check(silent: true).whenComplete(() => checked = true);
    await app.ioUntil(() => app.server.castRequests > before);
    expect(app.server.castRequests, before + 1, reason: 'the appcast answer is held');
    app.server.holdCast = false;
    var downloaded = false;
    ctl.download().whenComplete(() => downloaded = true);
    expect(app.state.phase, UpdatePhase.downloading);
    app.server.hold!.complete();
    await app.ioUntil(() => checked && downloaded);
    expect(app.state.phase, UpdatePhase.verified);
    await app.dispose();
  });
}
