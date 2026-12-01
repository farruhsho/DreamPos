// Phone smoke (plan_final G17): the screens a warehouse phone goes through —
// first start / «Подключиться к существующему магазину», the PIN login and
// the stock tiles — lay out without overflow at 360x640 and 390x844.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/hardware/camera/camera_scan.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/auth/login_screen.dart';
import 'package:dreampos/features/stock/inventory_screen.dart';
import 'package:dreampos/modules/m01_tenancy/domain/settings_logic.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/sync/sync_harness.dart' show testEmail, testPassword;
import '../helpers.dart';
import '../support/fake_sync_server.dart';
import 'package:dreampos/modules/m22_data/application/providers.dart';

class _LoggedIn extends SessionNotifier {
  _LoggedIn(this.u);
  final User u;
  @override
  Session? build() => Session(u);
}

const _sizes = [Size(360, 640), Size(390, 844)];

Future<void> _settle(WidgetTester tester, [int n = 10]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void _size(WidgetTester tester, Size s) {
  tester.view.physicalSize = s;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  for (final s in _sizes) {
    final tag = '${s.width.toInt()}x${s.height.toInt()}';

    testWidgets('$tag: first start and the join form', (tester) async {
      _size(tester, s);
      final db = memoryDb();
      final server = FakeSyncServer()..addUser(testEmail, testPassword);
      final c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        syncTransportFactoryProvider.overrideWithValue((_) => server.client()),
      ]);
      await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const DreamPosApp()));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const ValueKey('setup-join')));
      await tester.tap(find.byKey(const ValueKey('setup-join')));
      await _settle(tester);
      expect(find.text('Подключение к магазину'), findsOneWidget);
      expect(find.byKey(const ValueKey('sync-email')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(db.close);
    });

    for (final pinOnly in [null, '0']) {
      testWidgets('$tag: PIN login (${pinOnly == null ? 'quick PIN' : 'tiles'})', (tester) async {
        _size(tester, s);
        final db = memoryDb();
        addTearDown(db.close);
        await tester.runAsync(() async {
          final auth = AuthService(db);
          await auth.createUser(name: 'Азиз Каримов', role: Role.owner, pin: '2580');
          await auth.createUser(name: 'Кладовщик Склада Длинное Имя', role: Role.storekeeper, pin: '4826');
          if (pinOnly != null) await db.setSetting(SettingKeys.loginPinOnly, pinOnly);
        });
        await tester.pumpWidget(ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const MaterialApp(home: LoginScreen()),
        ));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(LoginScreen), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      });
    }

    testWidgets('$tag: stock tiles', (tester) async {
      _size(tester, s);
      final f = (await tester.runAsync(Fixture.create))!;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(f.db),
          sessionProvider.overrideWith(() => _LoggedIn(f.owner)),
          cameraScanSupportProvider.overrideWithValue(true),
        ],
        child: const MaterialApp(home: InventoryScreen()),
      ));
      await _settle(tester);
      expect(find.byKey(const ValueKey('hub-receipt')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('hub-receipt')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('camera-scan')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(f.db.close);
    });
  }
}
