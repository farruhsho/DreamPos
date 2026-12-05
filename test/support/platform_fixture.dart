// A populated platform for the console UI tests and screenshots (D-027): an
// in-memory Firestore emulator with the platform owner, a super admin, two
// client accounts, a stranger, stores (one blocked, one with registers) and
// the test owner code. Everything goes through PlatformApi and the rules
// mirror; no real server is ever contacted. The real owner code is never
// known here: [platformTestCode] is a test-only code whose hash replaces the
// rules hash in the emulator.
import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:dreampos/features/settings/sync_widgets.dart' show syncPrefillProvider;
import 'package:flutter_riverpod/misc.dart' show Override;

import 'firestore_emulator.dart';

const platformEndpoint = SyncEndpoint(projectId: emuProject, apiKey: emuApiKey);

/// Test-only owner code, as issued (groups of five).
const platformTestCode = 'TQ7WM-K2R9X-HP4ZD-8VN3C-JF6LB';
const platformOwnerEmail = 'owner@dreamdev.test';
const platformAdminEmail = 'support@dreamdev.test';
const platformClientEmail = 'farid@market.test';
const platformClient2Email = 'aziza@shop.test';
const platformStrangerEmail = 'guest@mail.test';
const platformPassword = 'pw-test-only-1';

PlatformApi platformTestApi(FirestoreEmulator emu, [SyncEndpoint endpoint = platformEndpoint]) =>
    PlatformApi(endpoint, client: emu.client, retryDelay: (_) => const Duration(milliseconds: 1));

/// Provider overrides: the console talks to [emu]; the sign-in form is
/// prefilled with the emulator project.
List<Override> platformOverrides(FirestoreEmulator emu, {String? email}) => [
      platformApiFactoryProvider.overrideWithValue((e) => platformTestApi(emu, e)),
      syncPrefillProvider.overrideWith((ref) async => (projectId: emuProject, apiKey: emuApiKey, email: email)),
    ];

class PlatformWorld {
  PlatformWorld(this.emu);
  final FirestoreEmulator emu;
  final uids = <String, String>{};
  String? marketId;
  String? testStoreId;
  String? blockedStoreId;

  String uid(String email) => uids[email]!;
}

Future<PlatformApi> _signedIn(FirestoreEmulator emu, String email) async {
  final a = platformTestApi(emu);
  await a.signIn(email: email, password: platformPassword);
  await a.touchProfile();
  return a;
}

/// Accounts with profiles; with [claim] the owner claims the platform,
/// appoints the super admin and creates stores for the clients.
Future<PlatformWorld> seedPlatform({bool claim = true, bool admin = true, bool stores = true}) async {
  final emu = FirestoreEmulator()..ownerCodeHash = sha256Hex(platformTestCode);
  final w = PlatformWorld(emu);
  for (final e in [platformOwnerEmail, platformAdminEmail, platformClientEmail, platformClient2Email, platformStrangerEmail]) {
    // The stranger never verified its e-mail (the console shows it).
    w.uids[e] = emu.addUser(e, platformPassword, verified: e != platformStrangerEmail);
    await _signedIn(emu, e);
  }
  if (!claim) return w;
  final owner = await _signedIn(emu, platformOwnerEmail);
  await owner.claimPlatform(platformTestCode);
  if (admin) await owner.appointAdmin(platformAdminEmail, name: 'Support');
  if (!stores) return w;
  final market = await owner.createStoreForClient(
    clientUid: w.uid(platformClientEmail),
    name: 'Магазин «Ташкент Маркет»',
    environment: StoreEnvironment.production,
    plan: 'Бизнес',
    notes: 'Две кассы, оплата ежемесячно.',
  );
  w.marketId = market.id;
  await owner.addMember(market.id, w.uid(platformClient2Email));
  final now = DateTime.now();
  emu.patch('stores/${market.id}', {'nextCode': 2, 'nextSeq': 1284, 'hasData': true});
  emu.patch('stores/${market.id}/devices/dev-a', {
    'code': 'A',
    'name': 'Касса 1',
    'createdAt': now.subtract(const Duration(days: 30)).toUtc().toIso8601String(),
    'lastSeenAt': now.subtract(const Duration(minutes: 5)).toUtc().toIso8601String(),
  });
  emu.patch('stores/${market.id}/devices/dev-b', {
    'code': 'B',
    'name': 'Касса 2',
    'createdAt': now.subtract(const Duration(days: 12)).toUtc().toIso8601String(),
    'lastSeenAt': now.subtract(const Duration(hours: 3)).toUtc().toIso8601String(),
  });
  final test = await owner.createStoreForClient(
    clientUid: w.uid(platformClient2Email),
    name: 'Тестовый магазин Азизы',
    environment: StoreEnvironment.test,
  );
  w.testStoreId = test.id;
  final blocked = await owner.createStoreForClient(
    clientUid: w.uid(platformStrangerEmail),
    name: 'Магазин «Самарканд»',
    environment: StoreEnvironment.production,
  );
  w.blockedStoreId = blocked.id;
  await owner.setStoreBlocked(blocked.id, blocked: true, reason: 'Неоплата за октябрь');
  await owner.setProfileBlocked(w.uid(platformStrangerEmail), blocked: true, reason: 'Подозрительная активность');
  return w;
}

/// Before tapping a console menu item ([key] `platform-tab-…`): on a phone
/// the menu is a drawer, opened here with «Меню» when the item is not on
/// screen.
Future<void> platformOpenMenuFor(WidgetTester tester, String key) async {
  if (!key.startsWith('platform-tab-')) return;
  if (find.byKey(ValueKey(key)).hitTestable().evaluate().isNotEmpty) return;
  final menu = find.byKey(const ValueKey('platform-menu'));
  if (menu.evaluate().isEmpty) return;
  await tester.tap(menu.first);
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}
