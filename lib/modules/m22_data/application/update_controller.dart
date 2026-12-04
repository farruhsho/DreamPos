// State of «Проверить обновления» (SET‑45), of the SYS‑32 banner
// «Требуется обновление» (SA ПР‑130/131) and of the «Доступна новая версия»
// strip (platform-plus R2). The appcast URL and channel come from the build
// (ПР‑133, `AppEnv`); a build without a URL never checks. A platform admin
// may switch this device to the `test` channel ([UpdatePrefs]); the switch
// lives on the device (shared_preferences), never in the store database.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/env/app_env.dart';
import '../../../core/providers.dart';
import '../domain/update_manifest.dart';
import 'app_exit.dart';
import 'backup_service.dart';
import 'updater.dart';

/// Phases of the About update block.
enum UpdatePhase {
  /// Not checked yet (or no appcast in this build).
  idle,
  checking,

  /// Up to date.
  none,

  /// A newer release can be downloaded.
  available,
  downloading,

  /// Downloaded (and unpacked), size and SHA‑256 match.
  verified,

  /// The backup before the install was made (ПР‑134); the user starts the
  /// installer with «Запустить установку».
  prepared,

  /// The installer was started; the app is closing.
  launching,
  error,
}

class UpdateState {
  const UpdateState({
    this.phase = UpdatePhase.idle,
    this.check,
    this.received = 0,
    this.file,
    this.error,
    this.checkedAt,
    this.backupName,
    this.blockers = const {},
  });

  final UpdatePhase phase;
  final UpdateCheck? check;

  /// Bytes downloaded so far.
  final int received;

  /// The verified installer (the `.exe` or `.apk`, unpacked from a zip).
  final File? file;
  final Object? error;
  final DateTime? checkedAt;

  /// Name of the backup made before the install.
  final String? backupName;

  /// What stopped the last install attempt (U‑1).
  final Set<InstallBlocker> blockers;

  UpdateRelease? get release => check?.available;

  /// SYS‑32: this build is below the minimum version of its channel.
  bool get required => check?.required ?? false;

  /// Below a minimum version with `enforce: block`: selling stops once no
  /// receipt is open (the shell decides, see `UpdateRequiredGate`).
  bool get blocking => check?.blocking ?? false;

  /// `<version>+<build>` of the available release (the strip dismissal key).
  String? get releaseKey {
    final r = release;
    return r == null ? null : '${r.version}+${r.build}';
  }

  double? get progress {
    final size = release?.size ?? 0;
    return size <= 0 ? null : (received / size).clamp(0, 1).toDouble();
  }

  UpdateState copyWith({
    UpdatePhase? phase,
    UpdateCheck? check,
    int? received,
    File? file,
    Object? error,
    DateTime? checkedAt,
    String? backupName,
    Set<InstallBlocker>? blockers,
  }) =>
      UpdateState(
        phase: phase ?? this.phase,
        check: check ?? this.check,
        received: received ?? this.received,
        file: file ?? this.file,
        error: error,
        checkedAt: checkedAt ?? this.checkedAt,
        backupName: backupName ?? this.backupName,
        blockers: blockers ?? this.blockers,
      );
}

/// The updater of this build (tests override it).
final updaterProvider = Provider<Updater>((ref) => Updater());

/// Device-local update preferences (shared_preferences: global for the
/// device, not per store, never synced).
class UpdatePrefs {
  const UpdatePrefs({this.channelOverride, this.dismissed});

  /// [UpdateChannels.test] when a platform admin switched this device to the
  /// test channel; null: the channel of the build.
  final String? channelOverride;

  /// `<version>+<build>` whose «Доступна новая версия» strip was closed.
  final String? dismissed;
}

class UpdatePrefsNotifier extends Notifier<UpdatePrefs> {
  static const channelKey = 'update.channel_override';
  static const dismissedKey = 'update.dismissed';

  final _loaded = Completer<void>();

  /// Completes once the saved values were read (or could not be).
  Future<void> get loaded => _loaded.future;

  @override
  UpdatePrefs build() {
    _load();
    return const UpdatePrefs();
  }

  /// Only the test channel can be chosen; anything else is the build's.
  static String? validChannel(String? v) => v == UpdateChannels.test ? v : null;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (ref.mounted) {
        state = UpdatePrefs(
          channelOverride: validChannel(prefs.getString(channelKey)),
          dismissed: prefs.getString(dismissedKey),
        );
      }
    } catch (e) {
      debugPrint('Update prefs: $e');
    } finally {
      if (!_loaded.isCompleted) _loaded.complete();
    }
  }

  /// Switches this device to [channel] ([UpdateChannels.test]) or back to the
  /// build's channel (null). The UI offers `test` only inside the platform
  /// console (a signed-in platform admin); going back is always allowed.
  Future<void> setChannelOverride(String? channel) async {
    final v = validChannel(channel);
    state = UpdatePrefs(channelOverride: v, dismissed: state.dismissed);
    try {
      final prefs = await SharedPreferences.getInstance();
      v == null ? await prefs.remove(channelKey) : await prefs.setString(channelKey, v);
    } catch (e) {
      debugPrint('Update prefs: $e');
    }
  }

  /// Hides the «Доступна новая версия» strip for [releaseKey].
  Future<void> dismiss(String releaseKey) async {
    state = UpdatePrefs(channelOverride: state.channelOverride, dismissed: releaseKey);
    try {
      await (await SharedPreferences.getInstance()).setString(dismissedKey, releaseKey);
    } catch (e) {
      debugPrint('Update prefs: $e');
    }
  }
}

final updatePrefsProvider = NotifierProvider<UpdatePrefsNotifier, UpdatePrefs>(UpdatePrefsNotifier.new);

/// The update channel this device follows: the platform admin's override or
/// the build's channel.
final updateChannelProvider = Provider<String>((ref) {
  final override = ref.watch(updatePrefsProvider.select((p) => p.channelOverride));
  return override ?? ref.watch(appEnvProvider).updateChannel;
});

/// Web build: reloads the page to get the new version (the web job wires
/// `window.location.reload()`; null: no reload button).
final webReloadProvider = Provider<void Function()?>((ref) => null);

/// Backups made before an install (tests override the folder).
final updateBackupServiceProvider =
    Provider<BackupService>((ref) => BackupService(ref.watch(databaseProvider), getApplicationDocumentsDirectory));

/// Closes the app after the installer was started (tests override it).
/// The database close is bounded ([closeBounded]): a close that never
/// completes must not keep this copy running next to the installer (which
/// then force-closes it) or next to the copy started again after a declined
/// elevation prompt.
final appExitProvider = Provider<Future<void> Function()>((ref) => () async {
      await closeBounded(ref.read(databaseProvider).close);
      exit(0);
    });

class UpdateController extends Notifier<UpdateState> {
  @override
  UpdateState build() => const UpdateState();

  AppEnv get _env => ref.read(appEnvProvider);

  /// [UpdatePlatforms] value of this device; null: no updates here (iOS…).
  String? get platform => ref.read(updaterProvider).platform;

  /// The build has an appcast and this platform gets updates. The web build
  /// never checks the appcast: the page compares its own version with the
  /// deployed `version.json` and offers a reload (SessionScope, About;
  /// docs/WEB.md «Обновления»), so there is one update path in the browser.
  bool get enabled => !kIsWeb && _env.hasUpdateUrl && platform != null;

  /// The channel this device follows ([updateChannelProvider]).
  String get channel => ref.read(updateChannelProvider);

  /// Checks the appcast; [silent] keeps an earlier result on failure (the
  /// background check).
  Future<void> check({bool silent = false}) async {
    // A prepared (backed-up) or launching update is never replaced by a check.
    if (!enabled ||
        state.phase == UpdatePhase.checking ||
        state.phase == UpdatePhase.downloading ||
        state.phase == UpdatePhase.prepared ||
        state.phase == UpdatePhase.launching) {
      return;
    }
    final before = state;
    _lastAttempt = DateTime.now();
    if (!silent) state = state.copyWith(phase: UpdatePhase.checking);
    // Whatever changed the state while the appcast was read (a download
    // started from the strip, another check) wins over this result.
    final started = state;
    try {
      // The test channel switch is read from the device first.
      await ref.read(updatePrefsProvider.notifier).loaded.timeout(const Duration(seconds: 5), onTimeout: () {});
      if (!ref.mounted || !identical(state, started)) return;
      final c = await ref.read(updaterProvider).check(Uri.parse(_env.updateUrl.trim()), channel: channel);
      if (!ref.mounted || !identical(state, started)) return;
      // A downloaded and verified package of the same release is kept: the
      // hourly check must not throw away a download waiting for «Установить».
      final kept =
          before.phase == UpdatePhase.verified && before.file != null && _sameRelease(before.release, c.available);
      state = kept
          ? before.copyWith(check: c, checkedAt: DateTime.now())
          : UpdateState(
              phase: c.available == null ? UpdatePhase.none : UpdatePhase.available,
              check: c,
              checkedAt: DateTime.now(),
            );
    } catch (e) {
      if (!ref.mounted || !identical(state, started)) return;
      state = silent ? before : before.copyWith(phase: UpdatePhase.error, error: e, checkedAt: DateTime.now());
    }
  }

  static bool _sameRelease(UpdateRelease? a, UpdateRelease? b) =>
      a != null &&
      b != null &&
      a.version == b.version &&
      a.build == b.build &&
      a.platform == b.platform &&
      a.sha256 == b.sha256;

  /// The background check of [backgroundJobsProvider]: silent, and skipped
  /// when the last check is younger than [minAge] (a till window gets focus
  /// back many times a day).
  Future<void> checkIfStale({Duration minAge = const Duration(minutes: 15), DateTime? now}) async {
    final last = _lastAttempt ?? state.checkedAt;
    if (last != null && (now ?? DateTime.now()).difference(last) < minAge) return;
    await check(silent: true);
  }

  /// When [check] last asked the appcast (failed attempts included).
  DateTime? _lastAttempt;

  /// The channel changed ([UpdatePrefsNotifier.setChannelOverride]): forget
  /// the result of the old channel and check again. A download in progress,
  /// a prepared install or a started one is kept.
  Future<void> channelChanged() async {
    if (state.phase == UpdatePhase.downloading ||
        state.phase == UpdatePhase.prepared ||
        state.phase == UpdatePhase.launching) {
      return;
    }
    state = const UpdateState();
    await check();
  }

  /// Hides the «Доступна новая версия» strip for the available release.
  Future<void> dismissBanner() async {
    final key = state.releaseKey;
    if (key != null) await ref.read(updatePrefsProvider.notifier).dismiss(key);
  }

  /// Web: reloads the page to load the new version (no-op without the hook).
  void reloadWeb() => ref.read(webReloadProvider)?.call();

  /// Android: opens «Install unknown apps» of DreamPOS.
  Future<bool> openInstallPermissionSettings() => ref.read(updaterProvider).openInstallPermissionSettings();

  /// Downloads and verifies the available release; the installer of a zip
  /// package is unpacked and verified too.
  Future<void> download() async {
    final r = state.release;
    if (r == null || state.phase == UpdatePhase.downloading) return;
    state = state.copyWith(phase: UpdatePhase.downloading, received: 0);
    try {
      final updater = ref.read(updaterProvider);
      final pkg = await updater.download(r, onProgress: (n, _) {
        if (ref.mounted) state = state.copyWith(received: n);
      });
      final f = await updater.unpack(r, pkg);
      if (ref.mounted) state = state.copyWith(phase: UpdatePhase.verified, file: f, received: r.size);
    } catch (e) {
      if (ref.mounted) state = state.copyWith(phase: UpdatePhase.error, error: e);
    }
  }

  /// U‑1 policy and the backup before the install (ПР‑134). Returns the
  /// blockers (empty: the backup was made). [consent]: the user agreed to
  /// install with an open shift or unsent changes.
  Future<Set<InstallBlocker>> prepareInstall({bool consent = false, String? userId}) async {
    final r = state.release;
    if (r == null || state.phase != UpdatePhase.verified) return const {};
    final db = ref.read(databaseProvider);
    final policy = await readInstallPolicy(db, userConsent: consent);
    try {
      final out = await ref.read(updaterProvider).prepareInstall(
            r,
            policy: policy,
            backups: ref.read(updateBackupServiceProvider),
            userId: userId,
          );
      if (!ref.mounted) return out.blockers;
      state = out.backup == null
          ? state.copyWith(phase: UpdatePhase.verified, blockers: out.blockers)
          : state.copyWith(phase: UpdatePhase.prepared, backupName: out.backup!.name, blockers: const {});
      return out.blockers;
    } catch (e) {
      if (ref.mounted) state = state.copyWith(phase: UpdatePhase.error, error: e);
      rethrow;
    }
  }

  /// A package prepared earlier (an Android installer that was cancelled,
  /// «Подготовить» long before) goes back to [UpdatePhase.verified], so the
  /// one-step «Обновить» asks U‑1 again and makes a fresh backup.
  void unprepare() {
    if (state.phase == UpdatePhase.prepared && state.file != null) {
      state = state.copyWith(phase: UpdatePhase.verified, blockers: const {});
    }
  }

  /// Starts the prepared installer (SHA‑256 checked again).
  ///
  /// Windows: silently, then closes the app; the installer replaces the
  /// program and starts it again. Android: opens the system package
  /// installer and stays in [UpdatePhase.prepared] (Android replaces the
  /// app; a cancelled install can be started again). Without the Android
  /// install permission it stays prepared and rethrows
  /// [UpdateErrorKind.permission] (the UI explains and opens the setting).
  /// Any other failure leaves the app running in [UpdatePhase.error].
  Future<void> launchInstaller() async {
    final r = state.release;
    final f = state.file;
    if (r == null || f == null || state.phase != UpdatePhase.prepared) return;
    state = state.copyWith(phase: UpdatePhase.launching);
    final updater = ref.read(updaterProvider);
    try {
      await updater.launchInstaller(r, f);
    } on UpdateException catch (e) {
      if (ref.mounted) {
        state = e.kind == UpdateErrorKind.permission
            ? state.copyWith(phase: UpdatePhase.prepared, error: e)
            : state.copyWith(phase: UpdatePhase.error, error: e);
      }
      rethrow;
    } catch (e) {
      if (ref.mounted) state = state.copyWith(phase: UpdatePhase.error, error: e);
      rethrow;
    }
    if (updater.platform == UpdatePlatforms.android) {
      if (ref.mounted) state = state.copyWith(phase: UpdatePhase.prepared);
      return;
    }
    await ref.read(appExitProvider)();
  }
}

final updateControllerProvider = NotifierProvider<UpdateController, UpdateState>(UpdateController.new);
