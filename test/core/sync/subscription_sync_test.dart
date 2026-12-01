// Platform-plus R3 in the shop app: the sync engine reads the store's
// subscription after a sync (at most every 6 hours, or at once on the manual
// «Синхронизировать»), caches it in sync_state, keeps the cache when the
// read fails (rules older than R3), counts a store without a document as
// «Пилот», and refuses to join a store whose tariff has no room for another
// register. The permission guard then refuses new back-office documents of
// an expired store, selling when the platform owner switched it off, and
// sale on credit outside the tariff — existing data is untouched.
// FakeSyncServer only.
import 'package:dreampos/core/platform/subscription.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/modules/m03_access/domain/access_rules.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_sync_server.dart';
import 'sync_harness.dart';

Future<String?> _state(SyncDevice d, String key) async {
  final r = await (d.db.select(d.db.syncState)..where((s) => s.key.equals(key))).getSingleOrNull();
  return r?.value;
}

Future<void> _setState(SyncDevice d, String key, String value) =>
    d.db.customStatement('INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)', [key, value]);

Map<String, Object?> _doc({
  String tariff = 'business',
  DateTime? paidUntil,
  DateTime? trialUntil,
  bool sellWhenExpired = true,
  Map<String, Object?> features = const {},
  Map<String, Object?> limits = const {},
}) =>
    {
      'tariff': tariff,
      'paidUntil': paidUntil?.toUtc().toIso8601String(),
      'trialUntil': trialUntil?.toUtc().toIso8601String(),
      'graceDays': 7,
      'sellWhenExpired': sellWhenExpired,
      'features': features,
      'limits': limits,
      'rev': 1,
    };

void _install(SyncDevice d) {
  final st = d.sync.status;
  SubscriptionGate.install(d.db, SubscriptionGate(st.subscription, storeId: st.storeId));
}

void main() {
  test('no document: cached as «Пилот», nothing restricted', () async {
    final [a] = await cluster(1);
    final cache = a.sync.status.subscription;
    expect(cache, isNotNull, reason: 'read after the first sync');
    expect(cache!.storeId, a.sync.status.storeId);
    expect(cache.subscription, isNull);
    final state = SubscriptionState.of(cache, storeId: a.sync.status.storeId, now: DateTime.now());
    expect(state.status, SubStatus.pilot);
    expect(state.readOnly, isFalse);
    expect(SubscriptionGate.of(a.db), isNull, reason: "the app installs it; nothing in tests");
    await a.close();
  });

  test('read at most every 6 hours, at once with checkSubscription, failures keep the cache', () async {
    final [a] = await cluster(1);
    final server = a.server;
    final storeId = a.sync.status.storeId!;
    final reads = server.subscriptionReads;

    server.setSubscription(storeId, _doc(paidUntil: DateTime.now().add(const Duration(days: 30))));
    await a.syncNow();
    expect(server.subscriptionReads, reads, reason: 'the cache is fresh');
    expect(a.sync.status.subscription!.subscription, isNull);

    await a.sync.syncNow(checkSubscription: true);
    expect(server.subscriptionReads, reads + 1);
    expect(a.sync.status.subscription!.subscription!.tariff, Tariff.business);

    // Rules older than R3 refuse the read: not a sync error, the cache stays.
    server.refuseSubscription = true;
    await a.sync.syncNow(checkSubscription: true);
    expect(a.sync.status.lastError, isNull);
    expect(a.sync.status.subscription!.subscription!.tariff, Tariff.business);
    expect(await _state(a, SyncKeys.subscriptionFailedAt), isNotNull);

    // An old cache is read again by a normal sync (after the retry wait).
    server.refuseSubscription = false;
    server.setSubscription(storeId, _doc(tariff: 'start', paidUntil: DateTime.now().add(const Duration(days: 30))));
    final old = DateTime.now().subtract(SyncService.subscriptionEvery + const Duration(minutes: 1));
    final cache = CachedSubscription.decode(await _state(a, SyncKeys.subscription))!;
    await _setState(a, SyncKeys.subscription,
        CachedSubscription(storeId: cache.storeId, subscription: cache.subscription, fetchedAt: old).encode());
    await _setState(a, SyncKeys.subscriptionFailedAt,
        '${DateTime.now().subtract(SyncService.subscriptionRetry + const Duration(minutes: 1)).millisecondsSinceEpoch}');
    await a.syncNow();
    expect(a.sync.status.subscription!.subscription!.tariff, Tariff.start);

    // The document removed again: «Пилот».
    server.setSubscription(storeId, null);
    await a.sync.syncNow(checkSubscription: true);
    expect(a.sync.status.subscription!.subscription, isNull);
    await a.close();
  });

  test('expired: new back-office documents refused, selling by the store switch, data untouched', () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    final p = await a.product('Чай', qty: 5);
    final before = await a.productById(p.id);
    final expired = DateTime.now().subtract(const Duration(days: 30));

    a.server.setSubscription(storeId, _doc(paidUntil: expired));
    await a.sync.syncNow(checkSubscription: true);
    _install(a);
    expect(SubscriptionGate.of(a.db)!.state.status, SubStatus.expired);

    // A write-off is a new document: refused with the registry code.
    await expectLater(
      a.stock.writeOff(productId: p.id, qty: 1, reason: 'Брак', userId: a.userId),
      throwsA(isA<AccessDeniedException>().having((e) => e.code, 'code', ErrorCodes.subscriptionReadonly)),
    );
    // Selling stays allowed by default (sellWhenExpired).
    await a.sell(p.id, 1);
    expect((await a.productById(p.id)).stockQty, before.stockQty - 1);

    // The platform owner switched selling off for this store.
    a.server.setSubscription(storeId, _doc(paidUntil: expired, sellWhenExpired: false));
    await a.sync.syncNow(checkSubscription: true);
    _install(a);
    await expectLater(
      a.sell(p.id, 1),
      throwsA(isA<AccessDeniedException>().having((e) => e.code, 'code', ErrorCodes.posBlockedSubscription)),
    );
    // Nothing was hidden or deleted; sync keeps running.
    expect((await a.productById(p.id)).stockQty, before.stockQty - 1);
    expect(a.sync.status.lastError, isNull);

    // Paid again: everything works.
    a.server.setSubscription(storeId, _doc(paidUntil: DateTime.now().add(const Duration(days: 30))));
    await a.sync.syncNow(checkSubscription: true);
    _install(a);
    await a.stock.writeOff(productId: p.id, qty: 1, reason: 'Брак', userId: a.userId);
    await a.sell(p.id, 1);
    SubscriptionGate.install(a.db, null);
    await a.close();
  });

  test('sale on credit outside the tariff is refused; inside it works', () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    final p = await a.product('Сахар', qty: 5);
    final c = await a.customer('Иван');
    a.server.setSubscription(storeId, _doc(tariff: 'start', paidUntil: DateTime.now().add(const Duration(days: 30))));
    await a.sync.syncNow(checkSubscription: true);
    _install(a);
    await expectLater(
      a.sell(p.id, 1, pays: [PaymentInput('debt', 1000)], customerId: c.id),
      throwsA(isA<AccessDeniedException>().having((e) => e.code, 'code', ErrorCodes.moduleNotInPlan)),
    );
    // A per-store override turns it on.
    a.server.setSubscription(
        storeId,
        _doc(
            tariff: 'start',
            paidUntil: DateTime.now().add(const Duration(days: 30)),
            features: {SubFeature.credit: true}));
    await a.sync.syncNow(checkSubscription: true);
    _install(a);
    await a.sell(p.id, 1, pays: [PaymentInput('debt', 1000)], customerId: c.id);
    SubscriptionGate.install(a.db, null);
    await a.close();
  });

  test('joining is refused when the tariff has no room for another register', () async {
    final server = FakeSyncServer()..addUser(testEmail, testPassword);
    final [a] = await cluster(1, server: server);
    final storeId = a.sync.status.storeId!;
    server.setSubscription(storeId, _doc(tariff: 'start', paidUntil: DateTime.now().add(const Duration(days: 30))));

    final b = SyncDevice.create(server, 'B');
    await b.signIn();
    await expectLater(
      b.sync.joinStore(storeId),
      throwsA(isA<SyncException>()
          .having((e) => e.kind, 'kind', SyncErrorKind.tariffLimit)
          .having((e) => e.detail, 'detail', 'registers')),
    );
    expect(await b.sync.isConnected(), isFalse);

    // A larger limit for this store: the join goes through.
    server.setSubscription(
        storeId,
        _doc(
            tariff: 'start',
            paidUntil: DateTime.now().add(const Duration(days: 30)),
            limits: {SubLimit.registers: 2}));
    await b.sync.joinStore(storeId);
    expect(await b.sync.isConnected(), isTrue);
    await a.close();
    await b.close();
  });
}
