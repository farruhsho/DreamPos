// Build environment (SA ПР‑133, §11.3): what the build carries instead of
// what the user types. Values come from `--dart-define` /
// `--dart-define-from-file=config/env.<name>.json` (see
// config/env.example.json and docs/SYNC_SETUP.md); a build without them
// behaves as before (the sync project is typed in by the owner).
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Environment of a build: `dev` (default), `test` or `prod`.
enum AppEnvironment {
  dev,
  test,
  prod;

  static AppEnvironment parse(String v) => switch (v.trim().toLowerCase()) {
        'prod' || 'production' => prod,
        'test' => test,
        _ => dev,
      };
}

/// The build configuration. [AppEnv.fromBuild] reads the compile-time
/// defines; tests construct it directly (see [appEnvProvider]).
class AppEnv {
  const AppEnv({
    this.environment = AppEnvironment.dev,
    this.firebaseProjectId = '',
    this.firebaseApiKey = '',
    this.updateUrl = '',
    this.updateChannel = 'stable',
  });

  /// The values compiled into this build.
  const AppEnv.fromBuild()
      : environment = _env == 'prod' || _env == 'production'
            ? AppEnvironment.prod
            : _env == 'test'
                ? AppEnvironment.test
                : AppEnvironment.dev,
        firebaseProjectId = const String.fromEnvironment('DREAMPOS_FB_PROJECT_ID'),
        firebaseApiKey = const String.fromEnvironment('DREAMPOS_FB_API_KEY'),
        updateUrl = const String.fromEnvironment('DREAMPOS_UPDATE_URL'),
        updateChannel = const String.fromEnvironment('DREAMPOS_UPDATE_CHANNEL', defaultValue: 'stable');

  static const _env = String.fromEnvironment('DREAMPOS_ENV', defaultValue: 'dev');

  final AppEnvironment environment;

  /// Firebase project id and Web API key of the sync cloud (D-026).
  final String firebaseProjectId;
  final String firebaseApiKey;

  /// Appcast of the updater (ПР‑130); empty: no update checks.
  final String updateUrl;

  /// Update channel (`stable`, `beta`, `pilot`; SA U‑3).
  final String updateChannel;

  /// The build carries the sync endpoint: the sign-in form asks only for the
  /// e-mail and the password.
  bool get hasSyncEndpoint => firebaseProjectId.trim().isNotEmpty && firebaseApiKey.trim().isNotEmpty;

  /// The build has an appcast to check for updates.
  bool get hasUpdateUrl => updateUrl.trim().isNotEmpty;

  /// The platform owner's control of stores applies (a prod build with its
  /// cloud): a store sells only connected, confirmed and checked within
  /// three days (lib/core/platform/subscription.dart, `LicenceIssue`). Dev
  /// and test builds (and the tests) keep the stores unrestricted.
  bool get licenceEnforced => environment == AppEnvironment.prod && hasSyncEndpoint;

  @override
  String toString() => 'AppEnv(${environment.name}, project=$firebaseProjectId, channel=$updateChannel)';
}

/// Build environment; overridden in tests.
final appEnvProvider = Provider<AppEnv>((ref) => const AppEnv.fromBuild());
