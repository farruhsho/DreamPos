// «Платформа DreamPOS» UI (D-027): the entry link on the login screen, cloud
// sign-in, «Регистрация владельца платформы» with the grouped one-time code,
// «нет доступа», and the console tabs (Обзор, Магазины with the store detail,
// Пользователи, Администраторы) against the in-memory Firestore emulator that
// mirrors firebase/firestore.rules. No real server; the real owner code is
// never known here (a test code's hash replaces it in the emulator).
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/core/design/design.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:dreampos/features/platform/platform_claim.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/sync/sync_harness.dart' show testEmail, testPassword, testEndpoint;
import '../../helpers.dart';
import '../../support/fake_sync_server.dart';
import '../../support/firestore_emulator.dart';
import '../../support/platform_fixture.dart';
import 'package:dreampos/modules/m22_data/application/providers.dart';

class _App {
  _App(this.tester, this.container, this.fixture);
  final WidgetTester tester;
  final ProviderContainer container;
  final Fixture fixture;

  Future<void> settle([int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(Finder f, [int n = 10]) async {
    // Scroll only to a target out of view: ensureVisible on a visible
    // button inside the TabBarView would page the tabs sideways.
    if (f.first.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(f.first);
      await tester.pump();
    }
    await tester.tap(f.first);
    await settle(n);
  }

  Future<void> tapKey(String key, [int n = 10]) async {
    await platformOpenMenuFor(tester, key);
    await tap(find.byKey(ValueKey(key)), n);
  }

  Future<void> signIn(String email) async {
    await tester.enterText(find.byKey(const ValueKey('sync-email')), email);
    await tester.enterText(find.byKey(const ValueKey('sync-password')), platformPassword);
    await tapKey('sync-sign-in', 14);
  }

  /// Enters a reason in the open reason dialog and confirms.
  Future<void> reason(String text) async {
    await tester.enterText(find.byKey(const ValueKey('platform-reason')), text);
    await tapKey('platform-reason-ok', 14);
  }

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(fixture.db.close);
  }
}

Future<_App> _pump(WidgetTester tester, FirestoreEmulator emu,
    {Size size = const Size(1400, 1000), List<Override> extra = const [], bool login = false}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final f = (await tester.runAsync(() async {
    final f = await Fixture.create();
    await f.db.setSetting('setup_done', '1');
    await f.db.setSetting('store_name', 'Тестовый магазин');
    return f;
  }))!;
  final c = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(f.db), ...platformOverrides(emu), ...extra]);
  if (login) c.read(sessionProvider.notifier).login(f.owner);
  await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const DreamPosApp()));
  final app = _App(tester, c, f);
  await app.settle();
  return app;
}

/// Opens /platform and signs in as [email].
Future<_App> _console(WidgetTester tester, PlatformWorld w, String email, {Size size = const Size(1400, 1000)}) async {
  final app = await _pump(tester, w.emu, size: size);
  app.container.read(routerProvider).go('/platform');
  await app.settle();
  await app.signIn(email);
  return app;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  group('owner code input', () {
    test('groups of five, separators and line breaks dropped, case kept', () {
      expect(formatPlatformCode('tq7wmK2R9X'), 'tq7wm-K2R9X');
      expect(formatPlatformCode(' TQ7WM - K2R9X\nHP4ZD 8VN3C\tJF6LB '), platformTestCode);
      expect(formatPlatformCode('TQ7WM–K2R9X'), 'TQ7WM-K2R9X'); // en dash from a messenger
      expect(platformCodeCandidates('TQ7WMK2R9XHP4ZD8VN3CJF6LB'), [platformTestCode, 'TQ7WMK2R9XHP4ZD8VN3CJF6LB']);
      expect(platformCodeCandidates('ABCD'), ['ABCD']);
    });

    test('formatter keeps the cursor after the same characters', () {
      final f = PlatformCodeFormatter();
      final out = f.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(text: 'ABCDEF', selection: TextSelection.collapsed(offset: 6)),
      );
      expect(out.text, 'ABCDE-F');
      expect(out.selection.baseOffset, 7);
    });
  });

  testWidgets('login link → sign in → claim with the code (wrong, then right) → console; leaving signs out',
      (tester) async {
    final w = (await tester.runAsync(() => seedPlatform(claim: false)))!;
    final app = await _pump(tester, w.emu);
    expect(find.byKey(const ValueKey('login-platform')), findsOneWidget);
    await app.tapKey('login-platform');
    expect(find.text('Вход в консоль платформы'), findsOneWidget);
    // Sign-in only: no registration of a new account here (owner, 2026-12-04).
    expect(find.byKey(const ValueKey('sync-auth-mode')), findsNothing);
    expect(find.byKey(const ValueKey('sync-auth-sign-up')), findsNothing);
    expect(find.byKey(const ValueKey('sync-auth-to-sign-up')), findsNothing);
    expect(find.text('Создать аккаунт'), findsNothing);
    // Project and key come prefilled from the shop's sync settings.
    expect(tester.widget<TextField>(find.descendant(of: find.byKey(const ValueKey('sync-project-id')), matching: find.byType(TextField))).controller!.text,
        emuProject);

    await app.signIn(platformOwnerEmail);
    expect(find.text('Регистрация владельца платформы'), findsWidgets);
    expect(find.textContaining(platformOwnerEmail), findsWidgets);

    // Too short -> validation, nothing sent.
    await tester.enterText(find.byKey(const ValueKey('platform-code')), 'abc');
    await app.tapKey('platform-claim-submit');
    expect(find.text('Код слишком короткий.'), findsOneWidget);

    // Wrong code: confirmed, refused, nothing claimed.
    await tester.enterText(find.byKey(const ValueKey('platform-code')), 'AAAAABBBBBCCCCC');
    await tester.pump();
    expect(tester.widget<TextField>(find.descendant(of: find.byKey(const ValueKey('platform-code')), matching: find.byType(TextField))).controller!.text,
        'AAAAA-BBBBB-CCCCC');
    await app.tapKey('platform-claim-submit');
    expect(find.text('Стать владельцем платформы?'), findsOneWidget);
    await app.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Стать владельцем')));
    expect(find.text('Неверный код владельца платформы.'), findsOneWidget);
    expect(w.emu.exists('platform/config'), isFalse);

    // Cancelling the confirmation sends nothing.
    final before = w.emu.requests.length;
    await tester.enterText(find.byKey(const ValueKey('platform-code')), platformTestCode.replaceAll('-', ''));
    await app.tapKey('platform-claim-submit');
    await app.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Отмена')));
    expect(w.emu.requests.length, before);

    // Pasted without dashes: grouped and accepted.
    await app.tapKey('platform-claim-submit');
    await app.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Стать владельцем')), 16);
    expect(w.emu.exists('platform/config'), isTrue);
    expect(w.emu.fields('platform/config')['ownerUid'], w.uid(platformOwnerEmail));
    expect(find.byKey(const ValueKey('platform-console')), findsOneWidget);
    for (final t in ['overview', 'stores', 'users', 'admins']) {
      expect(find.byKey(ValueKey('platform-tab-$t')), findsOneWidget);
    }
    expect(app.container.read(platformSessionProvider).access?.isOwner, isTrue);

    await app.tapKey('platform-leave');
    expect(find.byKey(const ValueKey('login-platform')), findsOneWidget);
    await app.settle(2);
    expect(app.container.read(platformSessionProvider).signedIn, isFalse);
    await app.dispose();
  });

  testWidgets('a code issued without dashes is accepted when typed in groups; double tap sends one claim',
      (tester) async {
    final w = (await tester.runAsync(() => seedPlatform(claim: false)))!;
    const plain = 'Zx81Qw93Er27Ty46Ui05Op1As';
    w.emu.ownerCodeHash = sha256Hex(plain);
    final app = await _console(tester, w, platformOwnerEmail);
    await tester.enterText(find.byKey(const ValueKey('platform-code')), formatPlatformCode(plain));
    int commits() => w.emu.requests.where((r) => r.url.path.endsWith(':commit')).length;
    final before = commits();
    w.emu.delay = const Duration(milliseconds: 300);
    await app.tapKey('platform-claim-submit', 2);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Стать владельцем')));
    await tester.pump(const Duration(milliseconds: 50));
    // In flight: the button is disabled, a second tap does nothing.
    final btn = tester.widget<ButtonStyleButton>(find.byKey(const ValueKey('platform-claim-submit')));
    expect(btn.onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('platform-claim-submit')), warnIfMissed: false);
    await app.settle(30);
    expect(find.byType(AlertDialog), findsNothing);
    expect(w.emu.fields('platform/config')['code'], plain);
    expect(commits() - before, 2, reason: 'grouped form refused, plain form accepted; no third attempt');
    expect(find.byKey(const ValueKey('platform-console')), findsOneWidget);
    await app.dispose();
  });

  testWidgets('not an admin: «Нет доступа»; a deactivated super admin is told so', (tester) async {
    final w = (await tester.runAsync(() => seedPlatform(stores: false)))!;
    final app = await _console(tester, w, platformStrangerEmail);
    expect(find.byKey(const ValueKey('platform-no-access')), findsOneWidget);
    expect(find.textContaining('не администратор платформы'), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-console')), findsNothing);
    // Its e-mail is not verified: it can send itself the letter here.
    expect(find.byKey(const ValueKey('platform-verify-banner')), findsOneWidget);
    await app.tapKey('platform-verify-send', 14);
    expect(w.emu.verificationsSent, [platformStrangerEmail]);
    expect(find.text('Письмо отправлено на $platformStrangerEmail'), findsOneWidget);

    // The owner turns the super admin off; the admin signs in.
    await tester.runAsync(() async {
      final owner = platformTestApi(w.emu);
      await owner.signIn(email: platformOwnerEmail, password: platformPassword);
      await owner.setAdminActive(w.uid(platformAdminEmail), false, reason: 'Отпуск');
    });
    await app.tapKey('platform-no-access-sign-out');
    expect(find.text('Вход в консоль платформы'), findsOneWidget);
    await app.signIn(platformAdminEmail);
    expect(find.textContaining('отключён владельцем платформы'), findsOneWidget);
    expect(find.text('Причина: Отпуск'), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-verify-banner')), findsNothing, reason: 'verified e-mail');

    // Turned on again: «Проверить снова» opens the console (no admin tab).
    await tester.runAsync(() async {
      final owner = platformTestApi(w.emu);
      await owner.signIn(email: platformOwnerEmail, password: platformPassword);
      await owner.setAdminActive(w.uid(platformAdminEmail), true);
    });
    await app.tapKey('platform-no-access-retry', 14);
    expect(find.byKey(const ValueKey('platform-console')), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-tab-admins')), findsNothing);
    await app.dispose();
  });

  testWidgets('overview counts; stores: search, blocked tab, detail block / unblock with a reason, plan, notes',
      (tester) async {
    final w = (await tester.runAsync(seedPlatform))!;
    final app = await _console(tester, w, platformOwnerEmail);
    expect(find.byKey(const ValueKey('platform-overview')), findsOneWidget);
    String stat(String key) => tester
        .widget<Text>(find.descendant(of: find.byKey(ValueKey('platform-stat-$key')), matching: find.byType(Text)).at(1))
        .data!;
    // The store count is in the head («3 магазина · 2 ждут подтверждения ·
    // данные на …»); the tiles count blocked stores, accounts and admins.
    expect(find.textContaining('3 магазина · 2 ждут подтверждения'), findsOneWidget);
    expect(stat('blocked-stores'), '1');
    expect(stat('profiles'), '5');
    expect(stat('blocked-profiles'), '1');
    expect(stat('admins'), '1');

    await app.tapKey('platform-tab-stores');
    expect(find.byKey(ValueKey('platform-store-${w.marketId}')), findsOneWidget);
    expect(find.byKey(ValueKey('platform-store-${w.blockedStoreId}')), findsOneWidget);
    await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('platform-stores-search')), matching: find.byType(TextField)), 'ташкент');
    await app.settle(5);
    expect(find.byKey(ValueKey('platform-store-${w.marketId}')), findsOneWidget);
    expect(find.byKey(ValueKey('platform-store-${w.testStoreId}')), findsNothing);
    await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('platform-stores-search')), matching: find.byType(TextField)), '');
    await app.settle(5);
    // «Заблокированы» (the last status tab).
    await app.tapKey('platform-stores-tab-7');
    expect(find.byKey(ValueKey('platform-store-${w.blockedStoreId}')), findsOneWidget);
    expect(find.byKey(ValueKey('platform-store-${w.marketId}')), findsNothing);
    await app.tapKey('platform-stores-tab-0');

    // Detail: members, registers, last activity.
    await app.tapKey('platform-store-${w.marketId}', 14);
    expect(find.byKey(const ValueKey('platform-store-detail')), findsOneWidget);
    expect(find.text('Касса 1'), findsOneWidget);
    expect(find.text('Касса 2'), findsOneWidget);
    expect(find.text(platformClientEmail), findsWidgets);
    expect(find.text('Бизнес'), findsWidgets);

    // Block: a reason is required.
    await app.tapKey('platform-store-block');
    expect(find.byKey(const ValueKey('platform-reason-dialog')), findsOneWidget);
    await app.tapKey('platform-reason-ok', 2);
    expect(find.text('Обязательное поле'), findsOneWidget);
    expect(w.emu.fields('stores/${w.marketId}')['blocked'], isNot(true));
    await app.reason('Неоплата');
    expect(w.emu.fields('stores/${w.marketId}')['blocked'], isTrue);
    expect(w.emu.fields('stores/${w.marketId}')['blockedReason'], 'Неоплата');
    expect(find.byKey(const ValueKey('platform-blocked-banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-store-unblock')), findsOneWidget);

    // Cancelled unblock changes nothing.
    await app.tapKey('platform-store-unblock');
    await app.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Отмена')));
    expect(w.emu.fields('stores/${w.marketId}')['blocked'], isTrue);
    await app.tapKey('platform-store-unblock');
    await app.reason('Оплатили');
    expect(w.emu.fields('stores/${w.marketId}')['blocked'], isFalse);
    expect(find.byKey(const ValueKey('platform-store-block')), findsOneWidget);

    // Plan and notes.
    await app.tapKey('platform-store-plan');
    await tester.enterText(find.byKey(const ValueKey('platform-text')), 'Премиум');
    await app.tapKey('platform-text-ok', 14);
    expect(w.emu.fields('stores/${w.marketId}')['plan'], 'Премиум');
    await app.tapKey('platform-store-notes');
    await tester.enterText(find.byKey(const ValueKey('platform-text')), 'Звонить после 18:00');
    await app.tapKey('platform-text-ok', 14);
    expect(w.emu.fields('stores/${w.marketId}')['notes'], 'Звонить после 18:00');
    expect(find.text('Звонить после 18:00'), findsOneWidget);
    await app.dispose();
  });

  testWidgets('store members: add by e-mail (unknown e-mail explained), remove with a reason, restore; create a store for a client',
      (tester) async {
    final w = (await tester.runAsync(seedPlatform))!;
    final app = await _console(tester, w, platformOwnerEmail);
    await app.tapKey('platform-tab-stores');
    await app.tapKey('platform-store-${w.marketId}', 14);

    await app.tapKey('platform-add-member');
    await tester.enterText(find.byKey(const ValueKey('platform-member-email')), 'nobody@mail.test');
    await app.tapKey('platform-add-member-submit', 14);
    expect(find.textContaining('Аккаунт с этим email не найден'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('platform-member-email')), platformAdminEmail);
    await app.tapKey('platform-add-member-submit', 16);
    expect(find.byKey(const ValueKey('platform-add-member-dialog')), findsNothing);
    final adminUid = w.uid(platformAdminEmail);
    expect(w.emu.fields('stores/${w.marketId}/members/$adminUid')['role'], 'admin');
    expect(find.byKey(ValueKey('platform-member-$adminUid')), findsOneWidget);

    // The same account again with another role: the role changes (and says so).
    await app.tapKey('platform-add-member');
    await tester.enterText(find.byKey(const ValueKey('platform-member-email')), platformAdminEmail);
    final addDialog = find.byKey(const ValueKey('platform-add-member-dialog'));
    await app.tap(find.descendant(of: addDialog, matching: find.text('Владелец')), 4);
    await app.tapKey('platform-add-member-submit', 16);
    expect(w.emu.fields('stores/${w.marketId}/members/$adminUid')['role'], 'owner');
    expect(find.text('Роль $platformAdminEmail в магазине изменена'), findsOneWidget);

    // An unverified e-mail: the admin sees the e-mail and the UID and confirms.
    final strangerUid = w.uid(platformStrangerEmail);
    await app.tapKey('platform-add-member');
    await tester.enterText(find.byKey(const ValueKey('platform-member-email')), platformStrangerEmail);
    await app.tapKey('platform-add-member-submit', 16);
    final warning = find.ancestor(of: find.text('E-mail не подтверждён'), matching: find.byType(AlertDialog));
    expect(warning, findsOneWidget);
    expect(find.textContaining('UID: $strangerUid'), findsOneWidget);
    await app.tap(find.descendant(of: warning, matching: find.text('Отмена')), 10);
    expect(w.emu.exists('stores/${w.marketId}/members/$strangerUid'), isFalse);
    await app.tapKey('platform-add-member-submit', 16);
    await app.tap(find.text('Всё равно продолжить'), 16);
    expect(w.emu.fields('stores/${w.marketId}/members/$strangerUid')['role'], 'admin');

    final c2 = w.uid(platformClient2Email);
    await app.tapKey('platform-member-remove-$c2');
    await app.reason('Уволилась');
    expect(w.emu.fields('stores/${w.marketId}/members/$c2')['removed'], isTrue);
    expect(w.emu.exists('stores/${w.marketId}/members/$c2'), isTrue, reason: 'never deleted');
    expect(find.byKey(ValueKey('platform-member-restore-$c2')), findsOneWidget);
    await app.tapKey('platform-member-restore-$c2');
    await app.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Вернуть')), 14);
    expect(w.emu.fields('stores/${w.marketId}/members/$c2')['removed'], isNot(true));

    // Back to the list: create a store for a client.
    await app.tap(find.byType(BackButton).last);
    await app.settle();
    await app.tapKey('platform-create-store');
    await app.tapKey('platform-create-store-submit', 2);
    expect(find.text('Обязательное поле'), findsWidgets);
    await tester.enterText(find.byKey(const ValueKey('platform-client-email')), platformClient2Email);
    await tester.enterText(find.byKey(const ValueKey('platform-store-name')), 'Аптека «Шифо»');
    await tester.enterText(find.byKey(const ValueKey('platform-store-plan-field')), 'Старт');
    await app.tapKey('platform-create-store-submit', 18);
    expect(find.byKey(const ValueKey('platform-create-store-dialog')), findsNothing);
    final created = w.emu.docIds('stores').where((id) => w.emu.fields('stores/$id')['name'] == 'Аптека «Шифо»').single;
    expect(w.emu.fields('stores/$created')['createdBy'], c2);
    expect(w.emu.fields('stores/$created')['environment'], 'production');
    expect(w.emu.fields('stores/$created/members/$c2')['role'], 'owner');
    expect(find.byKey(const ValueKey('platform-store-detail')), findsOneWidget);
    expect(find.text('Аптека «Шифо»'), findsWidgets);
    await app.dispose();
  });

  testWidgets('users: e-mail prefix search, block / unblock with a reason, their stores; own account is protected',
      (tester) async {
    final w = (await tester.runAsync(seedPlatform))!;
    final app = await _console(tester, w, platformOwnerEmail, size: const Size(390, 844));
    await app.tapKey('platform-tab-users');
    expect(find.byKey(ValueKey('platform-user-${w.uid(platformClientEmail)}')), findsOneWidget);
    await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('platform-users-search')), matching: find.byType(TextField)), 'FAR');
    await app.settle(8);
    expect(find.byKey(ValueKey('platform-user-${w.uid(platformClientEmail)}')), findsOneWidget);
    expect(find.byKey(ValueKey('platform-user-${w.uid(platformClient2Email)}')), findsNothing);

    await app.tapKey('platform-user-${w.uid(platformClientEmail)}', 14);
    expect(find.byKey(const ValueKey('platform-user-detail')), findsOneWidget);
    expect(find.text('Магазин «Ташкент Маркет»'), findsOneWidget);
    await app.tapKey('platform-user-block');
    await app.reason('Жалоба клиента');
    final uid = w.uid(platformClientEmail);
    expect(w.emu.fields('profiles/$uid')['blocked'], isTrue);
    expect(find.byKey(const ValueKey('platform-blocked-banner')), findsOneWidget);
    await app.tapKey('platform-user-unblock');
    await app.reason('Разобрались');
    expect(w.emu.fields('profiles/$uid')['blocked'], isFalse);

    // The store in the account's list opens its detail.
    await app.tapKey('platform-user-store-${w.marketId}', 14);
    expect(find.byKey(const ValueKey('platform-store-detail')), findsOneWidget);
    await app.tap(find.byType(BackButton).last);
    await app.settle();
    await app.tap(find.byType(BackButton).last);
    await app.settle();

    // Own account: no block button.
    await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('platform-users-search')), matching: find.byType(TextField)), 'owner');
    await app.settle(8);
    await app.tapKey('platform-user-${w.uid(platformOwnerEmail)}', 14);
    expect(find.byKey(const ValueKey('platform-user-block')), findsNothing);
    expect(find.text('Это ваш аккаунт: его нельзя заблокировать.'), findsOneWidget);
    await app.dispose();
  });

  testWidgets('admins (owner only): appoint by e-mail, deactivate with confirmation, reactivate', (tester) async {
    final w = (await tester.runAsync(() => seedPlatform(admin: false, stores: false)))!;
    final app = await _console(tester, w, platformOwnerEmail);
    await app.tapKey('platform-tab-admins');
    expect(find.byKey(const ValueKey('platform-admins-empty')), findsOneWidget);

    await app.tapKey('platform-appoint');
    await tester.enterText(find.byKey(const ValueKey('platform-appoint-email')), platformOwnerEmail);
    await app.tapKey('platform-appoint-submit', 14);
    expect(find.text('Это действие нельзя применить к своему аккаунту.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('platform-appoint-email')), platformAdminEmail);
    await tester.enterText(find.byKey(const ValueKey('platform-appoint-name')), 'Поддержка');
    await app.tapKey('platform-appoint-submit', 16);
    final uid = w.uid(platformAdminEmail);
    expect(w.emu.fields('platformAdmins/$uid')['active'], isTrue);
    expect(find.byKey(ValueKey('platform-admin-$uid')), findsOneWidget);

    // Deactivating is destructive: it asks for a reason (kept and shown).
    await app.tapKey('platform-admin-deactivate-$uid');
    expect(find.text('Отключить супер-администратора?'), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-reason')), findsOneWidget);
    await app.tapKey('platform-reason-ok');
    expect(w.emu.fields('platformAdmins/$uid')['active'], isTrue, reason: 'no reason, nothing sent');
    await tester.enterText(find.byKey(const ValueKey('platform-reason')), 'Перешёл в другой отдел');
    await app.tapKey('platform-reason-ok', 14);
    expect(w.emu.fields('platformAdmins/$uid')['active'], isFalse);
    expect(w.emu.fields('platformAdmins/$uid')['deactivatedReason'], 'Перешёл в другой отдел');
    expect(w.emu.exists('platformAdmins/$uid'), isTrue);
    expect(find.text('Причина: Перешёл в другой отдел'), findsOneWidget);
    await app.tapKey('platform-admin-reactivate-$uid');
    await app.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Включить')), 14);
    expect(w.emu.fields('platformAdmins/$uid')['active'], isTrue);
    await app.dispose();
  });

  testWidgets('shop side: a blocked store / account is named in Settings → Синхронизация; the link opens the console',
      (tester) async {
    final emu = FirestoreEmulator();
    final server = FakeSyncServer()..addUser(testEmail, testPassword);
    final app = await _pump(tester, emu,
        extra: [syncTransportFactoryProvider.overrideWithValue((_) => server.client())], login: true);
    final sync = app.container.read(syncServiceProvider);
    /// Runs [body] in the test zone, pumping frames until it completes.
    Future<T> drive<T>(Future<T> Function() body) async {
      T? out;
      var done = false;
      body().then((v) {
        out = v;
        done = true;
      });
      for (var i = 0; i < 400 && !done; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(done, isTrue, reason: 'operation did not complete');
      return out as T;
    }

    final store = await drive(() async {
      await sync.signIn(endpoint: testEndpoint, email: testEmail, password: testPassword);
      return sync.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);
    });

    Future<void> syncBlocked() async {
      final blocked = await drive(() async {
        try {
          await sync.syncNow();
          return false;
        } on SyncException catch (e) {
          return e.kind == SyncErrorKind.blocked;
        }
      });
      expect(blocked, isTrue);
      await app.settle();
    }

    server.blockStore(store.id);
    await syncBlocked();
    app.container.read(routerProvider).go('/settings');
    await app.settle();
    await app.tapKey('nav-sync');
    final banner = find.byKey(const ValueKey('sync-last-error'));
    expect(find.descendant(of: banner, matching: find.textContaining('Магазин заблокирован администратором платформы')),
        findsOneWidget);
    expect(
        find.descendant(
            of: banner, matching: find.byWidgetPredicate((w) => w is DdIcon && identical(w.icon, DdIcons.ban))),
        findsOneWidget);

    server.blockStore(store.id, blocked: false);
    server.blockAccount(testEmail);
    await syncBlocked();
    expect(find.descendant(of: banner, matching: find.textContaining('Аккаунт заблокирован')), findsOneWidget);

    // «Платформа DreamPOS» from the settings; back returns to them.
    await app.tapKey('sync-platform-link');
    expect(find.text('Вход в консоль платформы'), findsOneWidget);
    await app.tapKey('platform-leave');
    expect(find.byKey(const ValueKey('sync-platform-link')), findsOneWidget);
    await app.dispose();
  });

  testWidgets('errors: a failed store list shows «Повторить»; the console works on a phone', (tester) async {
    final w = (await tester.runAsync(seedPlatform))!;
    final app = await _console(tester, w, platformOwnerEmail, size: const Size(390, 844));
    w.emu.failOps.add('list');
    // Read again if something already holds the platform snapshot: the
    // registry then keeps the rows under a banner with «Повторить».
    app.container.invalidate(platformSnapshotProvider);
    await app.tapKey('platform-tab-stores');
    expect(find.text('Повторить'), findsOneWidget);
    w.emu.failOps.clear();
    await app.tap(find.text('Повторить'), 14);
    expect(find.byKey(ValueKey('platform-store-${w.marketId}')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.dispose();
  });
}
