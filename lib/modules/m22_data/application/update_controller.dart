// State of «Проверить обновления» (SET‑45) and of the SYS‑32 banner
// «Требуется обновление» (SA ПР‑130/131). The appcast URL and channel come
// from the build (ПР‑133, `AppEnv`); a build without a URL never checks.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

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

  /// Downloaded, size and SHA‑256 match.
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

  /// The verified installer.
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

/// Backups made before an install (tests override the folder).
final updateBackupServiceProvider =
    Provider<BackupService>((ref) => BackupService(ref.watch(databaseProvider), getApplicationDocumentsDirectory));

/// Closes the app after the installer was started (tests override it).
/// The database close is bounded ([closeBounded], integrate/1.1 fff0649): a
/// close that never completes must not keep this copy running next to the
/// installer (which then force-closes it) or next to the copy started again
/// after a declined elevation prompt.
final appExitProvider = Provider<Future<void> Function()>((ref) => () async {
      await closeBounded(ref.read(databaseProvider).close);
      exit(0);
    });

class UpdateController extends Notifier<UpdateState> {
  @override
  UpdateState build() => const UpdateState();

  AppEnv get _env => ref.read(appEnvProvider);

  /// The build has an appcast.
  bool get enabled => _env.hasUpdateUrl;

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
    if (!silent) state = state.copyWith(phase: UpdatePhase.checking);
    try {
      final c = await ref.read(updaterProvider).check(Uri.parse(_env.updateUrl.trim()), channel: _env.updateChannel);
      if (!ref.mounted) return;
      state = UpdateState(
        phase: c.available == null ? UpdatePhase.none : UpdatePhase.available,
        check: c,
        checkedAt: DateTime.now(),
      );
    } catch (e) {
      if (!ref.mounted) return;
      state = silent ? before : before.copyWith(phase: UpdatePhase.error, error: e, checkedAt: DateTime.now());
    }
  }

  /// Downloads and verifies the available release.
  Future<void> download() async {
    final r = state.release;
    if (r == null || state.phase == UpdatePhase.downloading) return;
    state = state.copyWith(phase: UpdatePhase.downloading, received: 0);
    try {
      final f = await ref.read(updaterProvider).download(r, onProgress: (n, _) {
        if (ref.mounted) state = state.copyWith(received: n);
      });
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

  /// Starts the prepared installer silently (SHA‑256 checked again) and
  /// closes the app; the installer replaces the program and starts it again.
  /// A failure leaves the app running in [UpdatePhase.error].
  Future<void> launchInstaller() async {
    final r = state.release;
    final f = state.file;
    if (r == null || f == null || state.phase != UpdatePhase.prepared) return;
    state = state.copyWith(phase: UpdatePhase.launching);
    try {
      await ref.read(updaterProvider).launchInstaller(r, f);
    } catch (e) {
      if (ref.mounted) state = state.copyWith(phase: UpdatePhase.error, error: e);
      rethrow;
    }
    await ref.read(appExitProvider)();
  }
}

final updateControllerProvider = NotifierProvider<UpdateController, UpdateState>(UpdateController.new);
