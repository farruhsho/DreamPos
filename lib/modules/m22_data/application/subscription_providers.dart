// Platform-plus R3 in the shop app: the store's subscription as the sync
// engine cached it (`sync_state.sub_json`, read after a sync at most every
// 6 hours), the state the UI enforces and the gate the permission guard
// asks (lib/core/platform/subscription.dart).
//
// Dev and test builds: nothing here ever restricts a store that has no
// subscription document («Пилот»), a store never read (fail-open), or a
// database that never cached a subscription. A database that DID cache one
// keeps enforcing it after «Отключить» (disconnecting must not lift a limit;
// only joining another store replaces the cache).
//
// Prod builds (`AppEnv.licenceEnforced`, the platform owner's control of
// 2026-12-04) fail closed instead: a store that is not connected, not
// checked yet, not confirmed by the platform owner, blocked, not checked for
// three days or whose register clock was set back does not sell
// (`LicenceIssue`).
//
// The enforcement time is the register clock corrected by the last measured
// server difference, never earlier than the latest time this database is
// known to have reached (`SyncStatus.timeMark`: the server time of the last
// sync, unsynced local changes, the highest corrected clock seen): setting
// the clock back while offline does not bring an expired subscription back.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/env/app_env.dart' show appEnvProvider;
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
  final enforced = ref.watch(appEnvProvider).licenceEnforced;
  final storeId = _enforcedStore(st);
  if (storeId == null) return enforced ? SubscriptionState.notConnected : SubscriptionState.none;
  final clock = ref.watch(subscriptionClockProvider)().add(st.clockSkew ?? Duration.zero);
  final now = subscriptionNow(clock, st.timeMark);
  return SubscriptionState.of(st.subscription,
      storeId: storeId,
      now: now,
      enforced: enforced,
      connected: st.storeId != null,
      clock: clock,
      // Server times only: the raw device times of unsynced changes in
      // [SyncStatus.timeMark] would make a clock running ahead look set back.
      timeMark: st.clockMark);
});

/// «Магазин телефонов» is on for this store ([SubFeature.phoneShop]: the
/// platform owner's switch, in no tariff): the product editor's memory /
/// RAM / colour chips, «Шаблон телефона» and «Добавить вариант». Follows
/// [SubscriptionState.feature] in every build, so a store without a
/// subscription document («Пилот», dev and test builds included) has it
/// off. Names written by the chips earlier still open with their chips.
final phoneShopProvider = Provider<bool>((ref) => ref.watch(subscriptionProvider).feature(SubFeature.phoneShop));

/// Installs the [SubscriptionGate] of the database (the permission guard
/// refuses new documents / selling / features outside the tariff with the
/// registry codes). Watched by the session scope.
final subscriptionGateProvider = Provider<void>((ref) {
  final db = ref.watch(databaseProvider);
  final st = ref.watch(syncStatusProvider);
  final cache = st.subscription;
  final storeId = _enforcedStore(st);
  final enforced = ref.watch(appEnvProvider).licenceEnforced;
  SubscriptionGate.install(
    db,
    !enforced && (cache == null || storeId == null)
        ? null
        : SubscriptionGate(cache,
            storeId: storeId,
            clockOffset: st.clockSkew ?? Duration.zero,
            clock: ref.watch(subscriptionClockProvider),
            timeFloor: st.timeMark,
            clockMark: st.clockMark,
            enforced: enforced,
            connected: st.storeId != null),
  );
  // Not removed on dispose: the provider is disposed at every sync status
  // change and rebuilt later, and in between the guard would ask no gate
  // (everything allowed). The rebuild replaces it; a session that ends
  // leaves it in place for the same database, which is harmless.
});
