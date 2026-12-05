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

/// [seedPlatform] plus a platform that looks lived-in, for the console's
/// money pages, registry tabs and screenshots (`rich` stores keyed by role):
///  * `active`  — «Бизнес», paid monthly for 8 months, 2 registers (5 min and
///    3 h ago), 18 days left;
///  * `ending`  — «Старт», paid, 3 days left, one register 2 days ago;
///  * `trial`   — «Бизнес» trial, 9 days left;
///  * `grace`   — «Старт», term ended 4 days ago (grace 7), register 5 days
///    ago (no upload);
///  * `expired` — «Бизнес», term ended 25 days ago, last paid 3 months ago,
///    selling stopped (`sellWhenExpired` off);
///  * `pilot`   — free pilot, 1 register;
///  * `network` — «Сеть», paid 3 months ahead in one payment, 4 registers
///    against a limit of 2 (overridden), owner e-mail unverified;
///  * `pendingOld` — waiting for confirmation for 6 days;
/// plus the base world's market (pending, 2 registers), test store (pending)
/// and blocked store. Payment dates are back-dated (the console records the
/// date the money came, as the rules allow).
Future<(PlatformWorld, Map<String, String>)> seedPlatformRich() async {
  final w = await seedPlatform();
  final owner = platformTestApi(w.emu);
  await owner.signIn(email: platformOwnerEmail, password: platformPassword);
  final now = DateTime.now();
  final ids = <String, String>{};
  String iso(Duration ago) => now.subtract(ago).toUtc().toIso8601String();
  DateTime monthsAgo(int m, [int day = 5]) => DateTime(now.year, now.month - m, day, 12);

  Future<String> store(String key, String name, String client) async {
    final s = await owner.createStoreForClient(
        clientUid: w.uid(client), name: name, environment: StoreEnvironment.production);
    ids[key] = s.id;
    return s.id;
  }

  void device(String storeId, String code, Duration? seenAgo, {Duration created = const Duration(days: 90)}) {
    w.emu.patch('stores/$storeId/devices/dev-$code', {
      'code': code,
      'name': 'DreamPOS',
      'createdAt': iso(created),
      'lastSeenAt': iso(seenAgo ?? created),
    });
  }

  Future<void> confirm(String id, StoreSubscription s) =>
      owner.changeSubscription(id, action: 'create', summary: 'Подтверждён', change: (_) => s, createOnly: true);

  Future<void> pay(String id, int amount, DateTime paidAt, {int months = 1, String method = 'Перевод'}) =>
      owner.changeSubscription(id,
          action: 'payment',
          summary: 'Оплата',
          change: (c) => c,
          payment: PlatformPaymentDraft(amount: amount, paidAt: paidAt, method: method, months: months));

  final active = await store('active', 'Супермаркет «Baraka»', platformClientEmail);
  await confirm(active, StoreSubscription(tariff: Tariff.business, paidUntil: now.add(const Duration(days: 18)).toUtc()));
  for (var m = 7; m >= 0; m--) {
    await pay(active, 250000, monthsAgo(m, 3), method: m.isEven ? 'Перевод' : 'Наличные');
  }
  w.emu.patch('stores/$active', {'nextCode': 2, 'nextSeq': 48210, 'hasData': true});
  device(active, 'A', const Duration(minutes: 5));
  device(active, 'B', const Duration(hours: 3));

  final ending = await store('ending', 'Магазин «Сардор»', platformClient2Email);
  await confirm(ending, StoreSubscription(tariff: Tariff.start, paidUntil: now.add(const Duration(days: 3)).toUtc()));
  await pay(ending, 120000, monthsAgo(1, 20));
  w.emu.patch('stores/$ending', {'nextCode': 1, 'nextSeq': 3120, 'hasData': true});
  device(ending, 'A', const Duration(days: 2));

  final trial = await store('trial', 'Аптека «Шифо»', platformClientEmail);
  await confirm(trial, StoreSubscription(tariff: Tariff.business, trialUntil: now.add(const Duration(days: 9)).toUtc()));
  w.emu.patch('stores/$trial', {'nextCode': 1, 'nextSeq': 410, 'hasData': true});
  device(trial, 'A', const Duration(minutes: 40), created: const Duration(days: 5));

  final grace = await store('grace', 'Кафе «Чинар»', platformClient2Email);
  await confirm(grace, StoreSubscription(tariff: Tariff.start, paidUntil: now.subtract(const Duration(days: 4)).toUtc()));
  await pay(grace, 120000, monthsAgo(1, 1));
  w.emu.patch('stores/$grace', {'nextCode': 1, 'nextSeq': 2210, 'hasData': true});
  device(grace, 'A', const Duration(days: 5));

  final expired = await store('expired', 'Бутик «Ипак йули»', platformClientEmail);
  // Selling stops after the grace days (as the console's confirmation sets).
  await confirm(expired,
      StoreSubscription(tariff: Tariff.business, paidUntil: now.subtract(const Duration(days: 25)).toUtc(), sellWhenExpired: false));
  await pay(expired, 250000, monthsAgo(3, 10));
  w.emu.patch('stores/$expired', {'nextCode': 1, 'nextSeq': 990, 'hasData': true});
  device(expired, 'A', const Duration(days: 26));

  final pilot = await store('pilot', 'Хозмаг «Уста»', platformClient2Email);
  await confirm(pilot, const StoreSubscription(tariff: Tariff.pilot, sellWhenExpired: false));
  w.emu.patch('stores/$pilot', {'nextCode': 1, 'nextSeq': 15400, 'hasData': true});
  device(pilot, 'A', const Duration(minutes: 1));

  final network = await store('network', 'Сеть «Korzinka Mini»', platformStrangerEmail);
  await confirm(network,
      StoreSubscription(tariff: Tariff.network, paidUntil: now.add(const Duration(days: 70)).toUtc(), limits: {SubLimit.registers: 2}));
  await pay(network, 2400000, monthsAgo(0, 1), months: 3);
  await pay(network, 800000, monthsAgo(4, 2));
  w.emu.patch('stores/$network', {'nextCode': 4, 'nextSeq': 120500, 'hasData': true});
  for (final c in ['A', 'B', 'C', 'D']) {
    device(network, c, Duration(minutes: 10 + c.codeUnitAt(0)));
  }

  final old = await store('pendingOld', 'Магазин «Нур»', platformClientEmail);
  w.emu.patch('stores/$old', {'createdAt': iso(const Duration(days: 6))});
  return (w, ids);
}
