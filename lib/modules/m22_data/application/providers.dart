// Module providers (SA §2.4 RP‑2): moved from lib/core/providers.dart in E3.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/secret_store.dart';
import '../../../domain/posting/flags.dart';
import '../../../core/providers.dart';
import '../data/firebase_transport.dart';
import '../data/sync_service.dart';
import '../data/transport.dart';

// ------------------------------------------------------------ sync (D-025, D-026)

/// Creates the server transport for a configured endpoint: the Firebase
/// transport (Identity Toolkit + Firestore REST, `data/firebase_transport.dart`)
/// in the app. Null inside `flutter test`, so no test can ever reach a real
/// server unless it overrides this provider (tests pass a fake server:
/// `(endpoint) => server.client()`, or a MockClient-backed
/// `FirebaseTransport`).
final syncTransportFactoryProvider = Provider<SyncTransportFactory?>(
    (ref) => runningInFlutterTest ? null : (e) => FirebaseTransport(e, storeSetupAllowed: kCloudV8Ready));

/// Creating / joining a cloud store is possible (`build.cloud_v8`, E6). The
/// Firebase transport refuses both in E5; inside `flutter test` the fake
/// servers keep allowing them (tests override this provider to see the
/// disabled state).
final syncStoreSetupEnabledProvider = Provider<bool>((ref) => kCloudV8Ready || runningInFlutterTest);

/// Periodic/debounced sync. Off inside `flutter test` unless overridden.
final syncSchedulerEnabledProvider = Provider<bool>((ref) => !runningInFlutterTest);

/// Storage protection of the cloud refresh token (ПР‑124): DPAPI on
/// Windows, plain elsewhere and inside `flutter test`.
final secretStoreProvider =
    Provider<SecretStore>((ref) => runningInFlutterTest ? const PlainSecretStore() : SecretStore.platform());

/// The sync engine (one per database). Not configured = does nothing.
final syncServiceProvider = Provider<SyncService>((ref) {
  final s = SyncService(
    ref.watch(databaseProvider),
    transportFactory: ref.watch(syncTransportFactoryProvider),
    schedulerEnabled: ref.watch(syncSchedulerEnabledProvider),
    secrets: ref.watch(secretStoreProvider),
  );
  ref.onDispose(s.dispose);
  return s;
});

/// Live sync status (off / idle / syncing / error / offline, pending count,
/// last sync, last error, store name, environment, device code). Building it
/// runs `SyncService.init()` (loads state; starts the scheduler only when
/// connected).
class SyncStatusNotifier extends Notifier<SyncStatus> {
  @override
  SyncStatus build() {
    final s = ref.watch(syncServiceProvider);
    final sub = s.statusStream.listen((v) {
      if (ref.mounted) state = v;
    });
    ref.onDispose(sub.cancel);
    unawaited(s.init());
    return s.status;
  }
}

final syncStatusProvider = NotifierProvider<SyncStatusNotifier, SyncStatus>(SyncStatusNotifier.new);

/// Transport of the configured endpoint, null until signed in / configured.
final syncTransportProvider = Provider<SyncTransport?>((ref) {
  ref.watch(syncStatusProvider);
  return ref.watch(syncServiceProvider).transport;
});
