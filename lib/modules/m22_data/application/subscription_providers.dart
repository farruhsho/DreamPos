// Platform-plus R3 in the shop app: the store's subscription as the sync
// engine cached it (`sync_state.sub_json`, read after a sync at most every
// 6 hours), the state the UI enforces and the gate the permission guard
// asks (lib/core/platform/subscription.dart).
//
// Nothing here ever restricts a store that has no subscription document
// («Пилот»), a store never read (fail-open), or a database not connected to
// the cloud (an offline-only shop keeps the local trial of «О программе»).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/subscription.dart';
import '../../../core/providers.dart';
import 'providers.dart';

export '../../../core/platform/subscription.dart';

/// The clock of the subscription checks (tests override it).
final subscriptionClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// What the shop enforces now. The time is the register's clock corrected
/// by the last measured server difference (a clock set back does not
/// extend the subscription).
final subscriptionProvider = Provider<SubscriptionState>((ref) {
  final st = ref.watch(syncStatusProvider);
  if (st.storeId == null) return SubscriptionState.none;
  final now = ref.watch(subscriptionClockProvider)().add(st.clockSkew ?? Duration.zero);
  return SubscriptionState.of(st.subscription, storeId: st.storeId, now: now);
});

/// Installs the [SubscriptionGate] of the database (the permission guard
/// refuses new documents / selling / features outside the tariff with the
/// registry codes). Watched by the session scope.
final subscriptionGateProvider = Provider<void>((ref) {
  final db = ref.watch(databaseProvider);
  final st = ref.watch(syncStatusProvider);
  final cache = st.subscription;
  final storeId = st.storeId;
  SubscriptionGate.install(
    db,
    cache == null || storeId == null
        ? null
        : SubscriptionGate(cache,
            storeId: storeId, clockOffset: st.clockSkew ?? Duration.zero, clock: ref.watch(subscriptionClockProvider)),
  );
  ref.onDispose(() => SubscriptionGate.install(db, null));
});
