// Appcast check of the own updater (SA ПР‑130, platform-plus R2), the part
// every platform shares: download and parse `appcast.json`, pick the release
// of this build's platform and channel, and the SYS‑32 / `enforce: block`
// rules. No `dart:io` here, so the web build uses it as is; download,
// checksum and install live in updater.dart.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/update_manifest.dart';

/// Why an update step failed.
enum UpdateErrorKind {
  /// No connection, timeout.
  network,

  /// The server answered with an error status.
  http,

  /// The manifest is not a valid appcast (or the URL is not https).
  manifest,

  /// The downloaded file does not have the published size or checksum (it
  /// was deleted).
  checksum,

  /// The file could not be written, unpacked or started.
  io,

  /// Android: the user has not allowed DreamPOS to install apps yet («Install
  /// unknown apps»); the UI explains it and opens the system setting.
  permission,
}

class UpdateException implements Exception {
  UpdateException(this.kind, [this.detail]);
  final UpdateErrorKind kind;
  final String? detail;

  @override
  String toString() => 'UpdateException(${kind.name}${detail == null ? '' : ', $detail'})';
}

/// Outcome of a check.
class UpdateCheck {
  const UpdateCheck({
    required this.manifest,
    required this.available,
    required this.required,
    this.minVersion,
    this.blocking = false,
    this.blockingMinVersion,
  });

  final UpdateManifest manifest;

  /// Newest newer release for this build's platform and channel; null: up
  /// to date.
  final UpdateRelease? available;

  /// This build is below the minimum version (SYS‑32).
  final bool required;
  final SemVer? minVersion;

  /// This build is below a minimum version whose release says
  /// `enforce: block`: selling stops once no receipt is open.
  final bool blocking;
  final SemVer? blockingMinVersion;
}

/// Reads the appcast. [client] is injected in tests.
class UpdateChecker {
  UpdateChecker({http.Client? client, this.timeout = const Duration(seconds: 30)})
      : client = client ?? http.Client();

  final http.Client client;
  final Duration timeout;

  /// Downloads and parses the appcast at [url] (https only). The appcast is
  /// never cached by the client (the hosting sends `Cache-Control: no-cache`
  /// for `/update/**`, see docs/PILOT_LAUNCH.md).
  Future<UpdateManifest> fetchManifest(Uri url) async {
    if (url.scheme != 'https') throw UpdateException(UpdateErrorKind.manifest, 'https');
    final http.Response r;
    try {
      r = await client
          .get(url, headers: const {'Accept': 'application/json'})
          .timeout(timeout);
    } on TimeoutException {
      throw UpdateException(UpdateErrorKind.network, 'timeout');
    } on Exception catch (e) {
      throw UpdateException(UpdateErrorKind.network, e.runtimeType.toString());
    }
    if (r.statusCode != 200) throw UpdateException(UpdateErrorKind.http, 'HTTP ${r.statusCode}');
    try {
      return UpdateManifest.parse(jsonDecode(utf8.decode(r.bodyBytes)));
    } on FormatException catch (e) {
      throw UpdateException(UpdateErrorKind.manifest, e.message);
    }
  }

  /// Checks [url] for an update of [current]+[build] on [channel] for
  /// [platform].
  Future<UpdateCheck> check(
    Uri url, {
    required String channel,
    required String platform,
    required SemVer current,
    required int build,
  }) async {
    final m = await fetchManifest(url);
    return evaluate(m, channel: channel, platform: platform, current: current, build: build);
  }

  /// The check result of an already read [m].
  static UpdateCheck evaluate(
    UpdateManifest m, {
    required String channel,
    required String platform,
    required SemVer current,
    required int build,
  }) {
    final min = m.minVersionFor(channel, platform: platform);
    final blockMin = m.minVersionFor(channel, platform: platform, blockingOnly: true);
    return UpdateCheck(
      manifest: m,
      available: pickUpdate(m, current: current, build: build, channel: channel, platform: platform),
      required: isUpdateRequired(min, current),
      minVersion: min,
      blocking: isUpdateRequired(blockMin, current),
      blockingMinVersion: blockMin,
    );
  }
}
