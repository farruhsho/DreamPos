// Riverpod wiring of the platform console (D-027). The console session is
// separate from the shop's sync session (another account, kept in memory
// only, never written to the shop database) and from the PIN session.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../modules/m22_data/data/sync_service.dart' show runningInFlutterTest;
import '../../modules/m22_data/data/transport.dart';
import 'platform_api.dart';

export 'platform_api.dart';

/// Creates the console API for an endpoint. Null inside `flutter test`
/// unless overridden (tests pass a [PlatformApi] over a MockClient).
final platformApiFactoryProvider =
    Provider<PlatformApiFactory?>((ref) => runningInFlutterTest ? null : PlatformApi.new);

/// The console's cloud session: the signed-in [api] (null when signed out)
/// and the account's [access] (null until it was read, e.g. after a failed
/// read; [PlatformSessionNotifier.refreshAccess] retries).
class PlatformSessionState {
  const PlatformSessionState({this.api, this.access});
  final PlatformApi? api;
  final PlatformAccess? access;

  SyncSession? get session => api?.session;
  bool get signedIn => session != null;

  @override
  String toString() => 'PlatformSessionState(${session?.email}, $access)';
}

class PlatformSessionNotifier extends Notifier<PlatformSessionState> {
  @override
  PlatformSessionState build() => const PlatformSessionState();

  /// The signed-in API; [SyncErrorKind.notSignedIn] when signed out.
  PlatformApi get api => state.api ?? (throw SyncException(SyncErrorKind.notSignedIn));

  PlatformApi _make(SyncEndpoint endpoint) {
    final f = ref.read(platformApiFactoryProvider);
    if (f == null) throw SyncException(SyncErrorKind.notConfigured);
    return f(endpoint);
  }

  /// Signs in to the console, writes the account's profile (best effort)
  /// and reads its platform access. The password is not kept.
  Future<PlatformAccess> signIn({required SyncEndpoint endpoint, required String email, required String password}) =>
      _start(endpoint, (a) => a.signIn(email: email, password: password));

  Future<PlatformAccess> _start(SyncEndpoint endpoint, Future<SyncSession> Function(PlatformApi a) auth) async {
    final a = _make(endpoint);
    await auth(a);
    try {
      await a.touchProfile();
    } catch (_) {}
    state = PlatformSessionState(api: a);
    return refreshAccess(renewToken: false);
  }

  /// Re-reads whether the platform is claimed and the account's role. While
  /// the e-mail is not verified, first takes a fresh ID token and rewrites
  /// the profile (best effort): after the account opened the verification
  /// link, «Проверить снова» makes it appointable without signing in again.
  Future<PlatformAccess> refreshAccess({bool renewToken = true}) async {
    final a = api;
    if (renewToken && !a.emailVerified) {
      try {
        await a.refreshSession();
        if (a.emailVerified) await a.touchProfile();
      } catch (_) {}
    }
    final access = await a.myPlatformRole();
    if (identical(state.api, a)) state = PlatformSessionState(api: a, access: access);
    return access;
  }

  /// «Регистрация владельца платформы» with the one-time code.
  Future<PlatformAccess> claim(String code) async {
    final a = api;
    final access = await a.claimPlatform(code);
    if (identical(state.api, a)) state = PlatformSessionState(api: a, access: access);
    return access;
  }

  /// Leaves the console (drops the tokens).
  Future<void> signOut() async {
    final a = state.api;
    state = const PlatformSessionState();
    await a?.signOut();
  }
}

final platformSessionProvider =
    NotifierProvider<PlatformSessionNotifier, PlatformSessionState>(PlatformSessionNotifier.new);

/// Console reads are not retried automatically (Riverpod's default): a
/// refusal or an offline console shows its error with a «retry» action.
Duration? _noRetry(int retryCount, Object error) => null;

PlatformApi _api(Ref ref) =>
    ref.watch(platformSessionProvider).api ?? (throw SyncException(SyncErrorKind.notSignedIn));

/// Everything the console's lists show ([PlatformApi.snapshot]): read once
/// when the console opens, again on «Обновить» and after a change. While a
/// new read runs or after it failed, the last one stays available
/// (`value`), with its [PlatformSnapshot.fetchedAt] («данные на 14:32»).
final platformSnapshotProvider =
    FutureProvider.autoDispose<PlatformSnapshot>((ref) => _api(ref).snapshot(), retry: _noRetry);

/// «Обзор»: counts. Refresh with `ref.invalidate(platformOverviewProvider)`.
final platformOverviewProvider = FutureProvider.autoDispose<PlatformOverview>((ref) => _api(ref).overview(), retry: _noRetry);

/// «Администраторы» (super admins).
final platformAdminsProvider = FutureProvider.autoDispose<List<PlatformAdmin>>((ref) => _api(ref).listAdmins(), retry: _noRetry);

/// One page of «Магазины»; the argument is the page token (null = first).
final platformStoresPageProvider = FutureProvider.autoDispose.family<PlatformPage<PlatformStore>, String?>(
    (ref, pageToken) => _api(ref).listStores(pageToken: pageToken), retry: _noRetry);

/// A store with its members and registers.
final platformStoreDetailProvider =
    FutureProvider.autoDispose.family<PlatformStoreDetail, String>((ref, storeId) => _api(ref).storeDetail(storeId), retry: _noRetry);

/// One page of «Пользователи», filtered by an e-mail prefix.
final platformProfilesPageProvider =
    FutureProvider.autoDispose.family<PlatformPage<PlatformProfile>, ({String emailPrefix, String? pageToken})>(
        (ref, q) => _api(ref).listProfiles(emailPrefix: q.emailPrefix, pageToken: q.pageToken), retry: _noRetry);

/// Stores an account belongs to.
final platformProfileStoresProvider = FutureProvider.autoDispose.family<List<PlatformMembership>, String>(
    (ref, uid) => _api(ref).profileStores(uid), retry: _noRetry);

// R3 subscriptions (console «Подписка», lib/features/platform/platform_subscription.dart).

/// Subscription of a store (null: none = «Пилот»).
final platformSubscriptionProvider = FutureProvider.autoDispose.family<StoreSubscription?, String>(
    (ref, storeId) => _api(ref).subscription(storeId),
    retry: _noRetry);

/// Subscriptions of the stores of one «Магазины» page (the page token).
final platformPageSubscriptionsProvider =
    FutureProvider.autoDispose.family<Map<String, StoreSubscription?>, String?>((ref, token) async {
  final page = await ref.watch(platformStoresPageProvider(token).future);
  return _api(ref).subscriptions([for (final s in page.items) s.id]);
}, retry: _noRetry);

/// Payments journal of a store.
final platformPaymentsProvider = FutureProvider.autoDispose.family<List<PlatformPayment>, String>(
    (ref, storeId) => _api(ref).payments(storeId),
    retry: _noRetry);

/// History of a store's subscription.
final platformSubscriptionLogProvider = FutureProvider.autoDispose.family<List<SubscriptionLogEntry>, String>(
    (ref, storeId) => _api(ref).subscriptionLog(storeId),
    retry: _noRetry);
