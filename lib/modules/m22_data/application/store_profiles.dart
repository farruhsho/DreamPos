// Store profiles on one device (platform-plus R5b): the list of stores, the
// switch («Сменить магазин»), «Добавить магазин» and the return from the
// onboarding of a freshly added store. Files and fallbacks: core
// store_profiles.dart; paths: core DbLocation.
//
// A switch writes the registry and RESTARTS the app: the database of the
// store being left is closed first, the new process opens the other one.
// It is offered only on the login screen and the onboarding (no PIN
// session, so no open receipt).
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/store_profiles.dart';
import '../../../core/hardware/camera/device_channel.dart';
import '../../../core/providers.dart';
import 'app_exit.dart';
import 'providers.dart' show syncStatusProvider;

export 'app_exit.dart' show restartCloseTimeout;

/// What main() found before the database was opened; null on the web and in
/// tests (no profiles there unless a test overrides it).
final storeProfilesBootProvider = Provider<StoreProfilesBoot?>((ref) => kIsWeb ? null : StoreProfilesBoot.current);

/// Closes the open database and restarts the app; null where a restart is
/// not possible (web, iOS). Tests override it with a fake.
final appRestartProvider = Provider<Future<void> Function()?>((ref) {
  if (kIsWeb) return null;
  // The close is bounded: after a PIN session it was seen to never complete
  // on Windows (pending work of the open shell), which left the app running
  // on the old store while the registry already named the new one. Every
  // write is committed (SQLite WAL), and the new process opens ANOTHER
  // store's file, so leaving without a finished close is safe.
  Future<void> closeDb() => closeBounded(ref.read(databaseProvider).close);

  if (Platform.isAndroid) {
    return () async {
      await closeDb();
      // The activity ends the process itself; when it cannot, the next
      // manual start opens the chosen store anyway.
      if (!await DeviceChannel.restartApp()) exit(0);
    };
  }
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    return () async {
      await closeDb();
      try {
        await Process.start(Platform.resolvedExecutable, const [], mode: ProcessStartMode.detached);
      } catch (e) {
        debugPrint('Store profiles: restart failed ($e), the next start opens the chosen store');
      }
      exit(0);
    };
  }
  return null;
});

/// Profiles as the UI sees them.
class StoreProfilesState {
  const StoreProfilesState({
    required this.registry,
    this.available = false,
    this.notice = ProfileNotice.none,
    this.missingId,
    this.persisted = false,
  });

  final ProfileRegistry registry;

  /// Profiles can be added / switched on this device (desktop, Android).
  final bool available;

  /// Why the requested profile was not opened on this start.
  final ProfileNotice notice;
  final String? missingId;

  /// `profiles.json` exists (written once a second store was added).
  final bool persisted;

  StoreProfile get current => registry.current;

  /// The open profile is a store added on this device that came from
  /// another one (its onboarding offers «Вернуться к …»).
  StoreProfile? get returnTarget {
    if (!available || current.isDefault && registry.previous == null) return null;
    final prev = registry.byId(registry.previous);
    if (prev != null && prev.id != current.id) return prev;
    return current.isDefault ? null : registry.byId(kDefaultProfileId);
  }

  StoreProfilesState copyWith({ProfileRegistry? registry, bool? persisted}) => StoreProfilesState(
    registry: registry ?? this.registry,
    available: available,
    notice: notice,
    missingId: missingId,
    persisted: persisted ?? this.persisted,
  );
}

class StoreProfilesController extends Notifier<StoreProfilesState> {
  StoreProfilesFs? _fs;

  /// The profile whose database this process opened. After «Добавить» /
  /// «Перейти» the registry already names the next one while the restart
  /// is pending: the name of the open store must not land on that entry.
  String? _openId;
  Future<void> _writing = Future.value();

  @override
  StoreProfilesState build() {
    final boot = ref.watch(storeProfilesBootProvider);
    final restart = ref.watch(appRestartProvider);
    _fs = boot?.fs;
    if (boot == null) return StoreProfilesState(registry: ProfileRegistry.single());
    final reg = boot.load.registry;
    _openId = reg.active;
    // Keep the list's name of the open store in step with the store itself.
    ref.listen<String?>(settingProvider('store_name'), (_, v) => _syncCurrent(label: v), fireImmediately: true);
    ref.listen<String?>(syncStatusProvider.select((s) => s.storeId), (_, v) => _syncCurrent(storeId: v),
        fireImmediately: true);
    return StoreProfilesState(
      registry: reg,
      available: restart != null,
      notice: boot.load.notice,
      missingId: boot.load.missingId,
      persisted: reg.profiles.length > 1,
    );
  }

  StoreProfilesFs get _requireFs {
    final fs = _fs;
    if (fs == null || !state.available) throw StateError('Store profiles are not available on this device');
    return fs;
  }

  Future<void> _save(ProfileRegistry reg) {
    final fs = _requireFs;
    final done = _writing.then((_) => fs.save(reg));
    _writing = done.catchError((_) {});
    return done;
  }

  /// Writes the open store's name / cloud id into its entry (only once the
  /// registry file exists: a single-store device keeps no file).
  void _syncCurrent({String? label, String? storeId}) {
    // the listeners fire before build() returns: wait for the state
    scheduleMicrotask(() async {
      if (!ref.mounted) return;
      final s = state;
      if (!s.persisted || !s.available) return;
      final cur = s.registry.byId(_openId) ?? s.current;
      if (cur.id != s.registry.active) return; // a restart is pending
      final name = label?.trim();
      // A name typed in the list («Переименовать в списке») is kept.
      final wantLabel = !cur.customLabel && name != null && name.isNotEmpty && name != cur.label;
      final wantStore = storeId != null && storeId.isNotEmpty && storeId != cur.storeId;
      if (!wantLabel && !wantStore) return;
      final next = s.registry.update(
        cur.id,
        (e) => e.copyWith(label: wantLabel ? name : null, storeId: wantStore ? storeId : null),
      );
      try {
        await _save(next);
        if (ref.mounted) state = state.copyWith(registry: next);
      } catch (e) {
        debugPrint('Store profiles: name not saved: $e');
      }
    });
  }

  Future<void> _restart() async {
    final restart = ref.read(appRestartProvider);
    if (restart == null) throw StateError('No restart on this device');
    await restart();
  }

  /// Opens profile [id] (restarts the app). A hidden profile is shown again.
  Future<void> switchTo(String id) async {
    final reg = state.registry;
    if (id == reg.active || reg.byId(id) == null) return;
    final next = reg.update(id, (e) => e.copyWith(hidden: false)).copyWith(active: id, previous: reg.active);
    await _save(next);
    state = state.copyWith(registry: next, persisted: true);
    await _restart();
  }

  /// Adds an empty store profile and restarts into its onboarding (create a
  /// new store or join an existing one). The open store is not changed.
  Future<void> addStore() async {
    final fs = _requireFs;
    // The open store's name goes into the list now: until this first add
    // there was no registry file to keep it in (the list showed «Магазин 1»).
    var reg = state.registry;
    final name = ref.read(settingProvider('store_name'))?.trim();
    if (name != null && name.isNotEmpty && reg.current.label == null) {
      reg = reg.update(reg.current.id, (e) => e.copyWith(label: name));
    }
    final next = await fs.add(reg);
    state = state.copyWith(registry: next, persisted: true);
    await _restart();
  }

  /// From the onboarding of an added store: back to the store it was added
  /// from. A store that was never set up ([setupDone] false) is hidden from
  /// the list; its folder is kept.
  Future<void> returnBack({required bool setupDone}) async {
    final target = state.returnTarget;
    if (target == null) return;
    var next = state.registry;
    final cur = next.current;
    if (!setupDone && !cur.isDefault) next = next.update(cur.id, (e) => e.copyWith(hidden: true));
    next = next.update(target.id, (e) => e.copyWith(hidden: false)).copyWith(active: target.id, previous: cur.id);
    await _save(next);
    state = state.copyWith(registry: next, persisted: true);
    await _restart();
  }

  /// Name of [id] in the list, kept across restarts (empty: back to the
  /// store's own name, which then follows the store again).
  Future<void> rename(String id, String label) async {
    final reg = state.registry;
    if (reg.byId(id) == null) return;
    final t = label.trim();
    final next = reg.copyWith(profiles: [
      for (final e in reg.profiles)
        if (e.id == id)
          StoreProfile(
            id: e.id,
            label: t.isEmpty ? null : t,
            storeId: e.storeId,
            createdAt: e.createdAt,
            hidden: e.hidden,
            customLabel: t.isNotEmpty,
          )
        else
          e,
    ]);
    await _save(next);
    state = state.copyWith(registry: next, persisted: true);
    // Cleared for the open store: its own name comes back at once.
    if (t.isEmpty && id == _openId) _syncCurrent(label: ref.read(settingProvider('store_name')));
  }

  /// Hides [id] from the switch list (not the open store, not the default
  /// one). Nothing is deleted.
  Future<void> setHidden(String id, bool hidden) async {
    final reg = state.registry;
    final e = reg.byId(id);
    if (e == null || (hidden && (e.isDefault || id == reg.active))) return;
    final next = reg.update(id, (e) => e.copyWith(hidden: hidden));
    await _save(next);
    state = state.copyWith(registry: next, persisted: true);
  }

  /// Folder of profile [id] (for «Открыть папку»); null when unavailable.
  String? folderOf(String id) => _fs?.dirOf(id).path;
}

final storeProfilesProvider =
    NotifierProvider<StoreProfilesController, StoreProfilesState>(StoreProfilesController.new);
