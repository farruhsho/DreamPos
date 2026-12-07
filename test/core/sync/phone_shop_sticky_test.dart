// «Магазин телефонов» stays on once the platform owner turned it on (the
// owner, 2026-12-07: «если один раз включил, то до конца работал»): a
// register keeps the store switch on while the subscription document has no
// key for it (a console of 1.1.8 or older rewrote the document without the
// keys it does not know), and only an explicit false turns it off. A failed
// read keeps the cache; a copy of another store is never carried over. At
// start the app shows the copy bootstrap read before the first frame, and a
// failed first read of the sync state is tried again. FakeSyncServer only.
import 'package:dreampos/core/platform/subscription.dart';
import 'package:dreampos/core/providers.dart' show databaseProvider;
import 'package:dreampos/modules/m06_stock/domain/imei/imei_rules.dart';
import 'package:dreampos/modules/m22_data/application/providers.dart'
    show bootSyncStatusProvider, syncServiceProvider, syncStatusProvider;
import 'package:dreampos/modules/m22_data/application/subscription_providers.dart'
    show phoneShopProvider, subscriptionGateProvider;
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart' show memoryDb;
import 'sync_harness.dart';

Map<String, Object?> _doc({String tariff = 'pilot', Map<String, Object?> features = const {}, int rev = 1}) => {
  'tariff': tariff,
  'graceDays': 7,
  'sellWhenExpired': true,
  'features': features,
  'limits': const <String, Object?>{},
  'rev': rev,
};

Future<String?> _state(SyncDevice d, String key) async =>
    (await (d.db.select(d.db.syncState)..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

Future<void> _setState(SyncDevice d, String key, String value) =>
    d.db.customStatement('INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)', [key, value]);

/// The app's wiring over the device's real sync service: the UI's
/// `phoneShopProvider` and the gate the IMEI rule reads.
ProviderContainer _app(SyncDevice d) {
  final c = ProviderContainer(
    overrides: [databaseProvider.overrideWithValue(d.db), syncServiceProvider.overrideWithValue(d.sync)],
  );
  c.read(subscriptionGateProvider);
  return c;
}

/// «Магазин телефонов» as the UI and the IMEI rule see it now.
({bool ui, bool imei}) _phoneShop(SyncDevice d) {
  final c = _app(d);
  try {
    return (ui: c.read(phoneShopProvider), imei: ImeiRules.phoneShopOn(d.db));
  } finally {
    c.dispose();
    SubscriptionGate.install(d.db, null);
  }
}

Future<void> _read(SyncDevice d) => d.sync.syncNow(checkSubscription: true);

void main() {
  group('keepStoreSwitches', () {
    final on = StoreSubscription(tariff: Tariff.start, features: const {SubFeature.phoneShop: true}, rev: 3);
    final none = StoreSubscription(tariff: Tariff.business, features: const {SubFeature.credit: true}, rev: 4);
    CachedSubscription cache(String store, StoreSubscription? s) =>
        CachedSubscription(storeId: store, subscription: s, fetchedAt: DateTime.utc(2026, 12, 7));

    test('a missing key after on stays on; the rest of the new document is kept', () {
      final kept = keepStoreSwitches(none, cache('st', on), 'st')!;
      expect(kept.feature(SubFeature.phoneShop), isTrue);
      expect(kept.tariff, Tariff.business);
      expect(kept.features, {SubFeature.credit: true, SubFeature.phoneShop: true});
      expect(kept.rev, 4);
    });

    test('an explicit false turns it off; true stays true', () {
      final off = StoreSubscription(tariff: Tariff.start, features: const {SubFeature.phoneShop: false});
      expect(keepStoreSwitches(off, cache('st', on), 'st')!.feature(SubFeature.phoneShop), isFalse);
      expect(keepStoreSwitches(on, cache('st', on), 'st')!.feature(SubFeature.phoneShop), isTrue);
    });

    test('nothing to keep: another store, no copy, a copy without it, an explicit false before, no document', () {
      expect(keepStoreSwitches(none, cache('other', on), 'st'), same(none), reason: "another store's copy");
      expect(keepStoreSwitches(none, null, 'st'), same(none));
      expect(keepStoreSwitches(none, cache('st', null), 'st'), same(none), reason: '«Пилот» before');
      expect(keepStoreSwitches(none, cache('st', none), 'st'), same(none), reason: 'never on (a 1.1.8 copy)');
      final offBefore = StoreSubscription(tariff: Tariff.start, features: const {SubFeature.phoneShop: false});
      expect(keepStoreSwitches(none, cache('st', offBefore), 'st'), same(none), reason: 'off stays off');
      expect(keepStoreSwitches(null, cache('st', on), 'st'), isNull, reason: 'no document: nothing to carry it in');
    });
  });

  test('on, then a document without the key (an older console): stays on for the UI and the IMEI rule', () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    expect(_phoneShop(a), (ui: false, imei: false), reason: 'no document: off');

    a.server.setSubscription(storeId, _doc(features: {SubFeature.phoneShop: true}));
    await _read(a);
    expect(_phoneShop(a), (ui: true, imei: true));

    // A console of 1.1.8 changed the tariff and dropped the key it does not
    // know: the tills keep it on, also after more reads and a restart.
    a.server.setSubscription(storeId, _doc(tariff: 'business', features: {SubFeature.credit: true}, rev: 2));
    await _read(a);
    expect(_phoneShop(a), (ui: true, imei: true));
    expect(a.sync.status.subscription!.subscription!.tariff, Tariff.business, reason: 'the rest is the new document');
    expect(a.sync.status.subscription!.subscription!.feature(SubFeature.credit), isTrue);
    await _read(a);
    final restarted = SyncService(a.db);
    expect((await restarted.refreshStatus()).subscription!.subscription!.feature(SubFeature.phoneShop), isTrue);
    restarted.dispose();
    expect(_phoneShop(a), (ui: true, imei: true));

    // Only an explicit false turns it off; a missing key then keeps it off.
    a.server.setSubscription(storeId, _doc(features: {SubFeature.phoneShop: false}, rev: 3));
    await _read(a);
    expect(_phoneShop(a), (ui: false, imei: false));
    a.server.setSubscription(storeId, _doc(rev: 4));
    await _read(a);
    expect(_phoneShop(a), (ui: false, imei: false));

    // On again.
    a.server.setSubscription(storeId, _doc(features: {SubFeature.phoneShop: true}, rev: 5));
    await _read(a);
    expect(_phoneShop(a), (ui: true, imei: true));
    await a.close();
  });

  test('a refused read keeps it on', () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    a.server.setSubscription(storeId, _doc(features: {SubFeature.phoneShop: true}));
    await _read(a);
    a.server.refuseSubscription = true;
    await _read(a);
    expect(await _state(a, SyncKeys.subscriptionFailedAt), isNotNull, reason: 'the read failed');
    expect(a.sync.status.lastError, isNull);
    expect(_phoneShop(a), (ui: true, imei: true));
    await a.close();
  });

  test("another store's copy is not carried over", () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    // The cache still holds another store (on) when this store is read.
    await _setState(
      a,
      SyncKeys.subscription,
      CachedSubscription(
        storeId: 'another-store',
        subscription: const StoreSubscription(tariff: Tariff.pilot, features: {SubFeature.phoneShop: true}),
        fetchedAt: DateTime.now().toUtc(),
      ).encode(),
    );
    a.server.setSubscription(storeId, _doc());
    await _read(a);
    expect(a.sync.status.subscription!.storeId, storeId);
    expect(_phoneShop(a), (ui: false, imei: false));
    await a.close();
  });

  test('a copy written by 1.1.8 (no key), then a document with true: on', () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    // What a 1.1.8 register cached: the document without the key it did
    // not know.
    await _setState(
      a,
      SyncKeys.subscription,
      CachedSubscription(
        storeId: storeId,
        subscription: const StoreSubscription(tariff: Tariff.pilot),
        fetchedAt: DateTime.now().toUtc(),
      ).encode(),
    );
    await a.sync.refreshStatus();
    expect(_phoneShop(a), (ui: false, imei: false));
    a.server.setSubscription(storeId, _doc(features: {SubFeature.phoneShop: true}));
    await _read(a);
    expect(_phoneShop(a), (ui: true, imei: true));
    await a.close();
  });

  test('the IMEI rule wants the cache of the gate\'s store', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final cache = CachedSubscription(
      storeId: 'old-store',
      subscription: const StoreSubscription(tariff: Tariff.pilot, features: {SubFeature.phoneShop: true}),
      fetchedAt: DateTime.now().toUtc(),
    );
    SubscriptionGate.install(db, SubscriptionGate(cache, storeId: 'old-store'));
    expect(ImeiRules.phoneShopOn(db), isTrue);
    // Joined another store, not read yet: the old store's copy is not it.
    SubscriptionGate.install(db, SubscriptionGate(cache, storeId: 'new-store'));
    expect(ImeiRules.phoneShopOn(db), isFalse);
    SubscriptionGate.install(db, null);
    expect(ImeiRules.phoneShopOn(db), isFalse);
  });

  test('at start: on from the first read with the copy bootstrap read, before the engine read its state', () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    a.server.setSubscription(storeId, _doc(features: {SubFeature.phoneShop: true}));
    await _read(a);

    // A new start on the same database: bootstrap's read, then the app.
    final seed = await SyncService.storedStatus(a.db);
    expect(seed.storeId, storeId);
    expect(seed.configured, isTrue);
    expect(seed.subscription!.subscription!.feature(SubFeature.phoneShop), isTrue);
    expect(seed.timeMark, isNotNull);
    expect(seed.pending, 0);

    final cold = SyncService(a.db);
    final c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(a.db),
        syncServiceProvider.overrideWithValue(cold),
        bootSyncStatusProvider.overrideWithValue(seed),
      ],
    );
    expect(cold.statusLoaded, isFalse);
    expect(c.read(phoneShopProvider), isTrue, reason: 'the first read, before init read anything');
    expect(cold.statusLoaded, isFalse);
    await cold.init();
    expect(cold.statusLoaded, isTrue);
    await pumpEventQueue();
    expect(c.read(syncStatusProvider).storeId, storeId);
    expect(c.read(phoneShopProvider), isTrue);
    c.dispose();
    cold.dispose();

    // Without bootstrap's copy (as before) the first read is «off».
    final bare = SyncService(a.db);
    final c2 = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(a.db), syncServiceProvider.overrideWithValue(bare)],
    );
    expect(c2.read(phoneShopProvider), isFalse);
    c2.dispose();
    bare.dispose();
    await a.close();
  });

  test('a failed first read of the sync state is tried again', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final sync = _FlakySync(db, failures: 1);
    addTearDown(sync.dispose);
    await sync.init();
    expect(sync.reads, 2, reason: 'read again after ${SyncService.initRetries.first}');
    expect(sync.initialized, isTrue);
    expect(sync.statusLoaded, isTrue);
  });

  test('a sync while the first read waits to be tried again keeps the store: never «off»', () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    a.server.setSubscription(storeId, _doc(features: {SubFeature.phoneShop: true}));
    await _read(a);

    // A new start whose first read of the sync state fails; the cashier taps
    // «Синхронизировать» (or the gate's «Проверить») during the wait.
    final seed = await SyncService.storedStatus(a.db);
    final cold = _FlakySync(a.db, failures: 1, transportFactory: (_) => a.server.client());
    final c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(a.db),
        syncServiceProvider.overrideWithValue(cold),
        bootSyncStatusProvider.overrideWithValue(seed),
      ],
    );
    final stores = <String?>[];
    final flags = <bool>[];
    c.listen(syncStatusProvider, (_, s) => stores.add(s.storeId), fireImmediately: true);
    c.listen(phoneShopProvider, (_, on) => flags.add(on), fireImmediately: true);
    final init = cold.init();
    await pumpEventQueue();
    expect(cold.reads, 1);
    expect(cold.statusLoaded, isFalse, reason: 'waiting to read again');

    final sync = cold.syncNow(checkSubscription: true);
    await pumpEventQueue();
    expect(c.read(syncStatusProvider).storeId, storeId, reason: 'syncing: still the store');
    expect(c.read(phoneShopProvider), isTrue);
    await sync;
    await init;
    await pumpEventQueue();
    expect(stores, everyElement(storeId));
    expect(flags, everyElement(isTrue));
    expect(c.read(phoneShopProvider), isTrue);
    c.dispose();
    cold.dispose();
    await a.close();
  });

  test('a sync that cannot read the state either never shows the empty start value', () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    a.server.setSubscription(storeId, _doc(features: {SubFeature.phoneShop: true}));
    await _read(a);

    final seed = await SyncService.storedStatus(a.db);
    final cold = _FlakySync(a.db, failures: 100, transportFactory: (_) => a.server.client());
    final c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(a.db),
        syncServiceProvider.overrideWithValue(cold),
        bootSyncStatusProvider.overrideWithValue(seed),
      ],
    );
    final flags = <bool>[];
    c.listen(phoneShopProvider, (_, on) => flags.add(on), fireImmediately: true);
    final init = cold.init();
    await pumpEventQueue();
    // The sync itself runs (its own reads work); every read of the status
    // fails, so there is no status of this service to show yet.
    await cold.syncNow(checkSubscription: true).then((_) {}, onError: (_) {});
    await pumpEventQueue();
    expect(cold.statusLoaded, isFalse);
    expect(flags, everyElement(isTrue));
    expect(c.read(syncStatusProvider).storeId, storeId);
    c.dispose();
    cold.dispose();
    await init;
    await a.close();
  });

  test('a service disposed while it waits to read again stops', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final sync = _FlakySync(db, failures: 100);
    final init = sync.init();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    sync.dispose();
    await init;
    expect(sync.reads, 1);
    expect(sync.initialized, isFalse);
  });
}

/// Its first [failures] reads of the stored state fail (a busy database).
class _FlakySync extends SyncService {
  _FlakySync(super.db, {required this.failures, super.transportFactory});
  int failures;
  int reads = 0;

  @override
  Future<SyncStatus> refreshStatus() {
    reads++;
    if (failures > 0) {
      failures--;
      return Future.error(StateError('database is locked'));
    }
    return super.refreshStatus();
  }
}
