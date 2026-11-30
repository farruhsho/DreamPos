// UX screenshots of «Платформа DreamPOS» (D-027, docs/specs/platform-admin.md)
// at 390/1024/1440: the entry link on the login screen, cloud sign-in and
// sign-up, «Регистрация владельца платформы» (code, confirmation, wrong
// code), «нет доступа», the console tabs (Обзор, Магазины with the detail
// and its dialogs, Пользователи with the account detail, Администраторы
// with its dialogs) and the shop side: the sync status of a blocked store /
// account and the platform link in Settings → Синхронизация.
// Everything runs against in-memory fakes (the Firestore emulator that
// mirrors the rules, FakeSyncServer); the real owner code is never known.
//
//   SCREENSHOTS=1 SCREENSHOTS_LOCALE=ky SCREENSHOTS_DIR=build/screens_ky \
//     flutter test test/features/platform/platform_ux_screens_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:dreampos/features/settings/sync_widgets.dart' show syncPrefillProvider;
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/sync/sync_harness.dart' show testEmail, testPassword, testEndpoint;
import '../../helpers.dart';
import '../../support/fake_sync_server.dart';
import '../../support/firestore_emulator.dart';
import '../../support/platform_fixture.dart';
import '../../design/support/load_dd_fonts.dart';
import '../../ux/harness.dart' show loadUxFonts, screenshotsEnabled, screenshotsLocale, seedDemoStore, uxSizes;
import 'package:dreampos/modules/m22_data/application/providers.dart';

class _Ux {
  _Ux(this.tester, this.container, this.dir, this.locale);
  final WidgetTester tester;
  final ProviderContainer container;
  final Directory dir;
  final String locale;
  final key = GlobalKey();
  String size = 'desktop';
  final errors = <String>[];

  static Future<_Ux> start(WidgetTester tester, AppDatabase db, List<Override> overrides, {User? login}) async {
    await tester.runAsync(loadUxFonts);
    await tester.runAsync(loadDdFonts); // Dream UI families (Onest/IBMPlexMono)
    final lang = screenshotsLocale;
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      uiLocaleProvider.overrideWith(() => UiLocaleNotifier(lang)),
      ...overrides,
    ]);
    final dir = Directory(Platform.environment['SCREENSHOTS_DIR'] ?? 'build/screens')..createSync(recursive: true);
    final h = _Ux(tester, c, dir, lang);
    h.setSize('desktop');
    if (login != null) c.read(sessionProvider.notifier).login(login);
    await tester.pumpWidget(RepaintBoundary(
      key: h.key,
      child: UncontrolledProviderScope(container: c, child: const DreamPosApp()),
    ));
    await h.settle();
    return h;
  }

  void setSize(String name) {
    size = name;
    tester.view.physicalSize = uxSizes[name]!;
    tester.view.devicePixelRatio = 1;
  }

  Future<void> settle([int rounds = 8]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  /// Runs [body] in the test zone, pumping until it completes.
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
    for (var i = 0; i < 400 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    if (err != null) throw err!;
    expect(done, isTrue, reason: 'operation did not complete');
    return out as T;
  }

  Future<void> go(String route) async {
    container.read(routerProvider).go(route);
    await settle(10);
  }

  Future<void> shot(String name) async {
    final suffix = locale == 'ru' ? '' : '_$locale';
    final file = '${dir.path}/${size}_$name$suffix.png';
    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await boundary.toImage(pixelRatio: 1);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File(file).writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    final errs = <String>[];
    Object? e;
    while ((e = tester.takeException()) != null) {
      errs.add(e.toString());
    }
    final errFile = File('$file.errors.txt');
    if (errs.isNotEmpty) {
      errFile.writeAsStringSync(errs.join('\n\n'));
      errors.add('$file: ${errs.first}');
    } else if (errFile.existsSync()) {
      errFile.deleteSync();
    }
  }

  /// Taps [f]; scrolls to it first only when it is out of view (scrolling
  /// a visible button inside the console's TabBarView would page the tabs).
  Future<void> tap(Finder f, [int rounds = 8]) async {
    if (f.first.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(f.first);
      await settle(2);
    }
    await tester.tap(f.first);
    await settle(rounds);
  }

  Future<void> tapKey(String k, [int rounds = 8]) => tap(find.byKey(ValueKey(k)), rounds);

  Future<void> closeDialogs() async {
    while (find.byType(Dialog).evaluate().isNotEmpty) {
      await Navigator.of(tester.element(find.byType(Dialog).last)).maybePop();
      await settle(3);
    }
  }

  /// Back from a page pushed over the console (store / account detail).
  Future<void> back() async {
    await Navigator.of(tester.element(find.byType(Scaffold).last)).maybePop();
    await settle(4);
  }

  void hideSnack() {
    final s = find.byType(Scaffold);
    if (s.evaluate().isNotEmpty) ScaffoldMessenger.of(tester.element(s.first)).clearSnackBars();
  }

  Future<void> signIn(String email) async {
    await tester.enterText(find.byKey(const ValueKey('sync-email')), email);
    await tester.enterText(find.byKey(const ValueKey('sync-password')), platformPassword);
    await tapKey('sync-sign-in', 12);
  }

  Future<void> finish() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    L.reset();
  }
}

void main() {
  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('platform console ux screens', skip: !screenshotsEnabled, timeout: const Timeout(Duration(minutes: 10)),
      (tester) async {
    SharedPreferences.setMockInitialValues({'ui_locale': screenshotsLocale});
    L.reset();
    final unclaimed = (await tester.runAsync(() => seedPlatform(claim: false)))!;
    final world = (await tester.runAsync(seedPlatform))!;
    // The console talks to whichever platform the step needs.
    var emu = unclaimed.emu;
    final db = memoryDb();
    await tester.runAsync(() => seedDemoStore(db));
    final h = await _Ux.start(tester, db, [
      platformApiFactoryProvider.overrideWithValue((e) => platformTestApi(emu, e)),
      syncPrefillProvider.overrideWith((ref) async => (projectId: emuProject, apiKey: emuApiKey, email: null)),
    ]);
    final w = world;

    for (final size in ['desktop', 'tablet', 'phone']) {
      h.setSize(size);
      await h.go('/login');
      await h.shot('platform_login_link');

      // Cloud sign-in / sign-up.
      await h.tapKey('login-platform', 10);
      await h.shot('platform_sign_in');
      await h.tapKey('sync-auth-sign-up');
      await h.shot('platform_sign_up');
      await h.tapKey('sync-auth-sign-in');

      // Unclaimed platform: «Регистрация владельца платформы».
      emu = unclaimed.emu;
      await h.signIn(platformOwnerEmail);
      await h.shot('platform_claim');
      await tester.enterText(find.byKey(const ValueKey('platform-code')), 'AAAAABBBBBCCCCCDDDDDEEEEE');
      await h.settle(2);
      await h.tapKey('platform-claim-submit');
      await h.shot('platform_claim_confirm');
      await h.tap(find.byType(FilledButton).last, 12);
      await h.shot('platform_claim_wrong_code');
      await h.tapKey('platform-sign-out');

      // Claimed platform: a stranger has no access.
      emu = w.emu;
      await h.signIn(platformStrangerEmail);
      await h.shot('platform_no_access');
      await h.tapKey('platform-no-access-sign-out');

      // The owner's console.
      await h.signIn(platformOwnerEmail);
      h.hideSnack();
      await h.settle(4);
      await h.shot('platform_overview');

      await h.tapKey('platform-tab-stores', 10);
      await h.shot('platform_stores');
      await h.tapKey('platform-create-store');
      await h.shot('platform_create_store');
      await h.closeDialogs();
      await h.tapKey('platform-store-${w.marketId}', 10);
      await h.shot('platform_store_detail');
      await h.tapKey('platform-store-block');
      await h.shot('platform_store_block_reason');
      await h.closeDialogs();
      await h.tapKey('platform-add-member');
      await h.shot('platform_add_member');
      // An account with an unverified e-mail: e-mail + UID, confirm.
      await tester.enterText(find.byKey(const ValueKey('platform-member-email')), platformStrangerEmail);
      await h.settle(2);
      await h.tapKey('platform-add-member-submit', 12);
      await h.shot('platform_add_member_unverified');
      await h.closeDialogs();
      await h.back();
      await h.tapKey('platform-store-${w.blockedStoreId}', 10);
      await h.shot('platform_store_blocked');
      await h.back();

      await h.tapKey('platform-tab-users', 10);
      await h.shot('platform_users');
      await h.tapKey('platform-user-${w.uid(platformClientEmail)}', 10);
      await h.shot('platform_user_detail');
      await h.back();
      await h.tapKey('platform-user-${w.uid(platformStrangerEmail)}', 10);
      await h.shot('platform_user_blocked');
      await h.back();

      await h.tapKey('platform-tab-admins', 10);
      await h.shot('platform_admins');
      await h.tapKey('platform-appoint');
      await h.shot('platform_appoint');
      await h.closeDialogs();
      await h.tapKey('platform-admin-deactivate-${w.uid(platformAdminEmail)}');
      await h.shot('platform_admin_deactivate');
      await h.closeDialogs();

      await h.tapKey('platform-sign-out', 10);
      await h.tapKey('platform-leave', 10);
    }
    await h.finish();
    expect(h.errors, isEmpty);
    await tester.runAsync(db.close);
  });

  testWidgets('shop side: blocked store / account in the sync status, platform link', skip: !screenshotsEnabled,
      timeout: const Timeout(Duration(minutes: 6)), (tester) async {
    SharedPreferences.setMockInitialValues({'ui_locale': screenshotsLocale});
    L.reset();
    final server = FakeSyncServer()..addUser(testEmail, testPassword);
    final db = memoryDb();
    final owner = (await tester.runAsync(() => seedDemoStore(db)))!;
    final h = await _Ux.start(tester, db, [syncTransportFactoryProvider.overrideWithValue((_) => server.client())],
        login: owner);
    final store = await h.drive(() async {
      final s = h.container.read(syncServiceProvider);
      await s.signIn(endpoint: testEndpoint, email: testEmail, password: testPassword);
      return s.createStoreAndUpload(name: 'Магазин «Ташкент Маркет»', environment: StoreEnvironment.test);
    });

    Future<void> blockedShots(String name) async {
      try {
        await h.drive(() => h.container.read(syncServiceProvider).syncNow());
      } on SyncException {
        // expected: blocked
      }
      await h.settle();
      h.hideSnack();
      for (final size in ['desktop', 'tablet', 'phone']) {
        h.setSize(size);
        await h.go('/settings');
        await h.tap(find.byKey(const ValueKey('nav-sync')));
        await h.settle(6);
        await h.shot(name);
        if (name == 'sync_blocked_store') {
          await tester.ensureVisible(find.byKey(const ValueKey('sync-platform-link')));
          await h.settle(2);
          await h.shot('sync_platform_link');
        }
        if (size == 'phone') {
          await Navigator.of(tester.element(find.byType(Scaffold).last)).maybePop();
          await h.settle();
        }
      }
    }

    server.blockStore(store.id);
    await blockedShots('sync_blocked_store');
    server.blockStore(store.id, blocked: false);
    server.blockAccount(testEmail);
    await blockedShots('sync_blocked_account');
    await h.finish();
    expect(h.errors, isEmpty);
    await tester.runAsync(db.close);
  });
}
