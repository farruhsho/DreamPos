// Module providers (SA §2.4 RP‑2): moved from lib/core/providers.dart in E3.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/photo_sync.dart';
import '../../../core/platform/secret_store.dart';
import '../../../core/providers.dart';
import '../../m04_catalog/application/product_photo_sync.dart';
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
final syncTransportFactoryProvider =
    Provider<SyncTransportFactory?>((ref) => runningInFlutterTest ? null : FirebaseTransport.new);

/// Periodic/debounced sync. Off inside `flutter test` unless overridden.
final syncSchedulerEnabledProvider = Provider<bool>((ref) => !runningInFlutterTest);

/// Storage protection of the cloud refresh token (ПР‑124): DPAPI on
/// Windows, plain elsewhere and inside `flutter test`.
final secretStoreProvider =
    Provider<SecretStore>((ref) => runningInFlutterTest ? const PlainSecretStore() : SecretStore.platform());

/// Product photos for the sync engine: M04's photo store (folder natively,
/// IndexedDB on the web). Null inside `flutter test` unless overridden, like
/// [syncTransportFactoryProvider]: widget tests drive the engine in a
/// fake-async zone where file IO never completes; the photo sync tests pass
/// their own store.
final syncPhotoPortProvider =
    Provider<SyncPhotoPort?>((ref) => runningInFlutterTest ? null : ProductPhotoSyncPort(ref.read));

/// The sync engine (one per database). Not configured = does nothing.
final syncServiceProvider = Provider<SyncService>((ref) {
  final s = SyncService(
    ref.watch(databaseProvider),
    transportFactory: ref.watch(syncTransportFactoryProvider),
    schedulerEnabled: ref.watch(syncSchedulerEnabledProvider),
    secrets: ref.watch(secretStoreProvider),
    photos: ref.watch(syncPhotoPortProvider),
  );
  ref.onDispose(s.dispose);
  return s;
});

/// The sync status the database stored, read at bootstrap before the first
/// frame (`SyncService.storedStatus`; null in tests unless overridden).
final bootSyncStatusProvider = Provider<SyncStatus?>((ref) => null);

/// Live sync status (off / idle / syncing / error / offline, pending count,
/// last sync, last error, store name, environment, device code). Building it
/// runs `SyncService.init()` (loads state; starts the scheduler only when
/// connected). Until the engine read its state it is the copy read at
/// bootstrap ([bootSyncStatusProvider]): the store's subscription and
/// «Магазин телефонов» never read as «off» while the app starts.
class SyncStatusNotifier extends Notifier<SyncStatus> {
  @override
  SyncStatus build() {
    final s = ref.watch(syncServiceProvider);
    final sub = s.statusStream.listen((v) {
      if (ref.mounted) state = v;
    });
    ref.onDispose(sub.cancel);
    unawaited(s.init());
    return s.statusLoaded ? s.status : (ref.watch(bootSyncStatusProvider) ?? s.status);
  }
}

final syncStatusProvider = NotifierProvider<SyncStatusNotifier, SyncStatus>(SyncStatusNotifier.new);

/// Transport of the configured endpoint, null until signed in / configured.
final syncTransportProvider = Provider<SyncTransport?>((ref) {
  ref.watch(syncStatusProvider);
  return ref.watch(syncServiceProvider).transport;
});
