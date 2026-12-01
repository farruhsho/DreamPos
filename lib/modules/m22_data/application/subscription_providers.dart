// Platform-plus R3 in the shop app: the store's subscription as the sync
// engine cached it (`sync_state.sub_json`, read after a sync at most every
// 6 hours), the state the UI enforces and the gate the permission guard
// asks (lib/core/platform/subscription.dart).
//
// Nothing here ever restricts a store that has no subscription document
// («Пилот»), a store never read (fail-open), or a database that never cached
// a subscription (an offline-only shop keeps the local trial of «О
// программе»). A database that DID cache one keeps enforcing it after
// «Отключить» (disconnecting must not lift a limit; only joining another
// store replaces the cache).
//
// The enforcement time is the register clock corrected by the last measured
// server difference, never earlier than the latest time this database is
// known to have reached (`SyncStatus.timeMark`: the server time of the last
// sync, unsynced local changes, the highest corrected clock seen): setting
// the clock back while offline does not bring an expired subscription back.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/subscription.dart';
import '../../../core/providers.dart';
import '../data/sync_service.dart' show SyncStatus;
import 'providers.dart';

export '../../../core/platform/subscription.dart';

/// The clock of the subscription checks (tests override it).
final subscriptionClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The store whose cached subscription applies: the connected store, else
/// (after «Отключить») the store the cache belongs to.
String? _enforcedStore(SyncStatus st) => st.storeId ?? st.subscription?.storeId;

/// What the shop enforces now (see the file header for the time).
final subscriptionProvider = Provider<SubscriptionState>((ref) {
  final st = ref.watch(syncStatusProvider);
  final storeId = _enforcedStore(st);
  if (storeId == null) return SubscriptionState.none;
  final now = subscriptionNow(ref.watch(subscriptionClockProvider)().add(st.clockSkew ?? Duration.zero), st.timeMark);
  return SubscriptionState.of(st.subscription, storeId: storeId, now: now);
});

/// Installs the [SubscriptionGate] of the database (the permission guard
/// refuses new documents / selling / features outside the tariff with the
/// registry codes). Watched by the session scope.
final subscriptionGateProvider = Provider<void>((ref) {
  final db = ref.watch(databaseProvider);
  final st = ref.watch(syncStatusProvider);
  final cache = st.subscription;
  final storeId = _enforcedStore(st);
  SubscriptionGate.install(
    db,
    cache == null || storeId == null
        ? null
        : SubscriptionGate(cache,
            storeId: storeId,
            clockOffset: st.clockSkew ?? Duration.zero,
            clock: ref.watch(subscriptionClockProvider),
            timeFloor: st.timeMark),
  );
  ref.onDispose(() => SubscriptionGate.install(db, null));
});
