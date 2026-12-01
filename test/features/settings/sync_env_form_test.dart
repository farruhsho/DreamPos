// SA ПР‑133: a build that carries the sync endpoint (--dart-define-from-file)
// fills the project id and the Web API key in the sign-in form and locks
// them; the user types only the e-mail and the password. A build without it
// behaves as before. FakeSyncServer behind the transport factory.
import 'dart:io';

import 'package:dreampos/core/env/app_env.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/settings/settings_providers.dart';
import 'package:dreampos/features/settings/settings_screen.dart';
import 'package:dreampos/modules/m22_data/application/providers.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/sync/sync_harness.dart' show testEmail, testEndpoint, testPassword;
import '../../helpers.dart';
import '../../support/fake_sync_server.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> settle(WidgetTester tester, [int n = 8]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<(Fixture, ProviderContainer)> pumpConnect(WidgetTester tester, AppEnv env) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final server = FakeSyncServer()..addUser(testEmail, testPassword);
    final f = (await tester.runAsync(() async {
      final f = await Fixture.create();
      await f.db.setSetting('store_name', 'Тестовый магазин');
      await f.db.setSetting('setup_done', '1');
      return f;
    }))!;
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(f.db),
      syncTransportFactoryProvider.overrideWithValue((_) => server.client()),
      settingsDocumentsDirProvider.overrideWithValue(() async => Directory.systemTemp),
      appEnvProvider.overrideWithValue(env),
    ]);
    container.read(sessionProvider.notifier).login(f.owner);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: SettingsScreen()),
    ));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('nav-sync')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('sync-connect')));
    await settle(tester);
    return (f, container);
  }

  Future<void> dispose(WidgetTester tester, Fixture f, ProviderContainer c) async {
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(f.db.close);
  }

  EditableText field(WidgetTester tester, String key) => tester.widget<EditableText>(
      find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText)));

  testWidgets('endpoint from the build: prefilled, locked, only e-mail and password', (tester) async {
    final (f, c) = await pumpConnect(
        tester, AppEnv(firebaseProjectId: testEndpoint.projectId, firebaseApiKey: testEndpoint.apiKey));
    expect(field(tester, 'sync-project-id').controller.text, testEndpoint.projectId);
    expect(field(tester, 'sync-api-key').controller.text, testEndpoint.apiKey);
    final project = tester.widget<TextField>(
        find.descendant(of: find.byKey(const ValueKey('sync-project-id')), matching: find.byType(TextField)));
    final key = tester.widget<TextField>(
        find.descendant(of: find.byKey(const ValueKey('sync-api-key')), matching: find.byType(TextField)));
    expect([project.enabled, key.enabled], [false, false]);
    expect(find.text('Задан в этой сборке DreamPOS'), findsNWidgets(2));
    expect(field(tester, 'sync-email').focusNode.hasFocus, isTrue, reason: 'the first field to fill');

    await tester.enterText(find.byKey(const ValueKey('sync-email')), testEmail);
    await tester.enterText(find.byKey(const ValueKey('sync-password')), testPassword);
    await tester.tap(find.byKey(const ValueKey('sync-sign-in')));
    await settle(tester);
    expect(find.text('Вход выполнен: $testEmail'), findsOneWidget);
    final st = (await tester.runAsync(() async => {for (final r in await f.db.select(f.db.syncState).get()) r.key: r.value}))!;
    expect(st[SyncKeys.projectId], testEndpoint.projectId);
    expect(st[SyncKeys.apiKey], testEndpoint.apiKey);
    await dispose(tester, f, c);
  });

  testWidgets('a build without an endpoint: typed in by the owner as before', (tester) async {
    final (f, c) = await pumpConnect(tester, const AppEnv());
    expect(field(tester, 'sync-project-id').controller.text, isEmpty);
    final project = tester.widget<TextField>(
        find.descendant(of: find.byKey(const ValueKey('sync-project-id')), matching: find.byType(TextField)));
    expect(project.enabled, isNot(false));
    expect(find.text('Задан в этой сборке DreamPOS'), findsNothing);
    await dispose(tester, f, c);
  });

  test('AppEnv: endpoint and appcast only when both parts are present', () {
    expect(const AppEnv().hasSyncEndpoint, isFalse);
    expect(const AppEnv(firebaseProjectId: 'p').hasSyncEndpoint, isFalse);
    expect(const AppEnv(firebaseProjectId: 'p', firebaseApiKey: 'k').hasSyncEndpoint, isTrue);
    expect(const AppEnv(updateUrl: ' ').hasUpdateUrl, isFalse);
    // flutter test runs without --dart-define: the build has nothing
    const build = AppEnv.fromBuild();
    expect([build.environment, build.hasSyncEndpoint, build.hasUpdateUrl, build.updateChannel],
        [AppEnvironment.dev, false, false, 'stable']);
  });
}
