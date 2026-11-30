// W01 / AUTH-12 (Э0, DEVELOPMENT_ROADMAP §7.1 row 4): employee tiles → PIN
// with the per-employee lock when `login_pin_only` = '0'; the quick PIN
// screen of today when the setting is absent (existing shops, UF §4 p.4).
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/auth/login_screen.dart';
import 'package:dreampos/modules/m01_tenancy/domain/settings_logic.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> settle(WidgetTester tester, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<(AppDatabase, ProviderContainer, User)> start(WidgetTester tester, {String? pinOnly, Size? size}) async {
    tester.view.physicalSize = size ?? const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    addTearDown(db.close);
    final (cashier, _) = (await tester.runAsync(() async {
      final auth = AuthService(db);
      await auth.createUser(name: 'Азиз Каримов', role: Role.owner, pin: '2580');
      final c = await auth.createUser(name: 'Дилноза Юсупова', role: Role.cashier, pin: '4826');
      if (pinOnly != null) await db.setSetting(SettingKeys.loginPinOnly, pinOnly);
      return (c, 0);
    }))!;
    final container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: LoginScreen()),
    ));
    await settle(tester);
    return (db, container, cashier);
  }

  Future<void> typePin(WidgetTester tester, String pin) async {
    for (final d in pin.split('')) {
      await tester.tap(find.widgetWithText(OutlinedButton, d).last);
      await tester.pump();
    }
    await tester.tap(find.widgetWithIcon(FilledButton, Icons.arrow_forward));
    await settle(tester);
  }

  testWidgets('absent login_pin_only: the quick PIN screen of today, no tiles', (tester) async {
    await start(tester);
    expect(find.text('PIN сам определит сотрудника'), findsOneWidget);
    expect(find.text('Кто работает за кассой?'), findsNothing);
    expect(find.text('Дилноза Юсупова'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('login_pin_only = 0: tiles with name and role; pick → PIN → signed in', (tester) async {
    final (_, container, cashier) = await start(tester, pinOnly: '0');
    expect(find.text('Кто работает за кассой?'), findsOneWidget);
    expect(find.text('PIN сам определит сотрудника'), findsNothing);
    expect(find.byKey(ValueKey('login-tile-${cashier.id}')), findsOneWidget);
    expect(find.text('Кассир'), findsWidgets);
    expect(find.text('ДЮ'), findsWidgets);

    await tester.tap(find.byKey(ValueKey('login-tile-${cashier.id}')));
    await settle(tester);
    expect(
        tester.widget<Text>(find.byKey(const ValueKey('login-chosen-name'))).data, 'Дилноза Юсупова');

    await typePin(tester, '1111');
    expect(find.text('Неверный PIN. Осталось попыток: 4'), findsOneWidget);
    expect(container.read(sessionProvider), isNull);

    await typePin(tester, '4826');
    expect(container.read(sessionProvider)?.user.id, cashier.id);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('five wrong PINs: lock message with minutes, locked tile with «Заблокирован до»', (tester) async {
    final (db, container, cashier) = await start(tester, pinOnly: '0');
    await tester.tap(find.byKey(ValueKey('login-tile-${cashier.id}')));
    await settle(tester);
    for (var i = 0; i < 5; i++) {
      await typePin(tester, '1111');
    }
    expect(find.text('Учётная запись временно заблокирована. Попробуйте через 5 мин'), findsOneWidget);
    final u = (await tester.runAsync(() => (db.select(db.users)..where((t) => t.id.equals(cashier.id))).getSingle()))!;
    expect(u.lockedUntil, isNotNull);
    expect(find.textContaining('Заблокирован до'), findsWidgets);

    // the correct PIN is refused during the lock
    await typePin(tester, '4826');
    expect(container.read(sessionProvider), isNull);
    expect(find.textContaining('Учётная запись временно заблокирована'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });

  testWidgets('phone: tiles first, PIN as a second step; Esc goes back', (tester) async {
    final (_, _, cashier) = await start(tester, pinOnly: '0', size: const Size(390, 844));
    expect(find.byType(OutlinedButton), findsNothing);
    await tester.tap(find.byKey(ValueKey('login-tile-${cashier.id}')));
    await settle(tester);
    expect(find.byKey(const ValueKey('login-back')), findsOneWidget);
    expect(find.widgetWithIcon(FilledButton, Icons.arrow_forward), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byKey(const ValueKey('login-back')), findsNothing);
    expect(find.text('Кто работает за кассой?'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
