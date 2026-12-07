// Phone smoke (plan_final G17): the screens a warehouse phone goes through —
// first start / «Подключиться к существующему магазину», the PIN login, the
// stock tiles and the till with the camera (selling from the phone) — lay
// out without overflow at 360x640 and 390x844; the till and its receipt
// page also with a large Android font (x1.3) in ru, uz and ky.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/hardware/camera/camera_scan.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/auth/login_screen.dart';
import 'package:dreampos/features/pos/pos_screen.dart';
import 'package:dreampos/features/stock/inventory_screen.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m01_tenancy/domain/settings_logic.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart' show parkedCartsFileProvider;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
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

    testWidgets('$tag: the till with the camera and its receipt page', (tester) async {
      _size(tester, s);
      final f = (await tester.runAsync(() async {
        final f = await Fixture.create();
        await f.product('Молоко «Простоквашино» 3,2 % ультрапастеризованное 1 л', price: 15900);
        await f.product('Хлеб', price: 4000);
        return f;
      }))!;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(f.db),
          sessionProvider.overrideWith(() => _LoggedIn(f.owner)),
          parkedCartsFileProvider.overrideWithValue(() async => null),
          cameraScanSupportProvider.overrideWithValue(true),
        ],
        child: const MaterialApp(home: PosScreen()),
      ));
      await _settle(tester);
      expect(find.byKey(const ValueKey('pos-camera-bar')), findsOneWidget);
      expect(find.byKey(const ValueKey('pos-camera')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Хлеб'), warnIfMissed: false);
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('pos-open-cart')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('pos-cart-camera')), findsOneWidget);
      expect(find.byKey(const ValueKey('pos-pay')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(f.db.close);
    });

    // Review F1: «Сканировать» on the receipt page must not push the bar
    // over the back arrow with a large Android font.
    for (final loc in ['ru', 'uz', 'ky']) {
      testWidgets('$tag, $loc, font x1.3: the till and its receipt page with the camera', (tester) async {
        _size(tester, s);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        L.setCurrent(loc);
        final f = (await tester.runAsync(() async {
          final f = await Fixture.create();
          await f.product('Хлеб', price: 4000);
          return f;
        }))!;
        await tester.pumpWidget(ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(f.db),
            sessionProvider.overrideWith(() => _LoggedIn(f.owner)),
            parkedCartsFileProvider.overrideWithValue(() async => null),
            cameraScanSupportProvider.overrideWithValue(true),
          ],
          child: MaterialApp(
            locale: Locale(loc),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const PosScreen(),
          ),
        ));
        await _settle(tester);
        expect(find.byKey(const ValueKey('pos-camera-bar')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Хлеб'), warnIfMissed: false);
        await _settle(tester);
        await tester.tap(find.byKey(const ValueKey('pos-open-cart')));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        // the camera stays clear of the back arrow, «Чек» is whole
        final camera = tester.getRect(find.byKey(const ValueKey('pos-cart-camera')));
        final back = tester.getRect(find.byType(BackButton));
        expect(camera.left, greaterThanOrEqualTo(back.right));
        final title = find.descendant(of: find.byType(AppBar), matching: find.text(L.current.commonReceipt));
        expect(tester.renderObject<RenderParagraph>(title).didExceedMaxLines, isFalse);
        expect(find.byKey(const ValueKey('pos-pay')), findsOneWidget);
        // the back arrow goes back (once «Добавлено» at the top is gone)
        await tester.pump(const Duration(seconds: 3));
        await tester.tap(find.byType(BackButton));
        await tester.pump(const Duration(seconds: 1));
        await _settle(tester);
        expect(find.byKey(const ValueKey('pos-cart-camera')), findsNothing);
        expect(find.byKey(const ValueKey('pos-camera-bar')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(f.db.close);
      });
    }
  }

  // Where it fits (a tablet held upright still has the phone layout), the
  // receipt page's camera keeps its label.
  testWidgets('768x1024: the receipt page shows «Сканировать» with its label', (tester) async {
    _size(tester, const Size(768, 1024));
    final f = (await tester.runAsync(() async {
      final f = await Fixture.create();
      await f.product('Хлеб', price: 4000);
      return f;
    }))!;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(f.db),
        sessionProvider.overrideWith(() => _LoggedIn(f.owner)),
        parkedCartsFileProvider.overrideWithValue(() async => null),
        cameraScanSupportProvider.overrideWithValue(true),
      ],
      child: const MaterialApp(home: PosScreen()),
    ));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('pos-open-cart')));
    await _settle(tester);
    expect(
      find.descendant(of: find.byKey(const ValueKey('pos-cart-camera')), matching: find.text(L.current.posCameraScan)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(f.db.close);
  });
}
