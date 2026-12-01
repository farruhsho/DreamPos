// Own updater, core part (SA ПР‑130, §11.5; Э0 without downloads of tools):
// check the appcast, download the installer to a temp folder with progress,
// verify its SHA‑256 (streamed, package:crypto), the install policy U‑1 and
// the backup before the install (ПР‑134).
//
// Launching the installer is NOT here yet: the Inno Setup installer and the
// Authenticode signature (РВ‑10) need the owner's consent to download and
// buy tools. [Updater.prepareInstall] stops after the backup.
// TODO(РВ‑10): run the verified Inno Setup installer `/VERYSILENT` after the
// Authenticode check, then exit; needs owner consent for the download.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../../core/app_version.g.dart';
import '../../../core/db/database.dart';
import '../domain/update_manifest.dart';
import 'backup_service.dart';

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

  /// The file could not be written.
  io,
}

class UpdateException implements Exception {
  UpdateException(this.kind, [this.detail]);
  final UpdateErrorKind kind;
  final String? detail;

  @override
  String toString() => 'UpdateException(${kind.name}${detail == null ? '' : ', $detail'})';
}

/// What stops an install right now (SA U‑1).
enum InstallBlocker {
  /// A shift is open on this register.
  shiftOpen,

  /// Changes of this register are not in the cloud yet.
  outboxPending,
}

/// Inputs of the install policy.
class InstallPolicy {
  const InstallPolicy({required this.openShiftHere, required this.outboxPending, this.userConsent = false});

  final bool openShiftHere;

  /// Unsent changes of this register (0 when sync is off).
  final int outboxPending;

  /// The user explicitly agreed to install now anyway.
  final bool userConsent;

  Set<InstallBlocker> get blockers => {
        if (openShiftHere) InstallBlocker.shiftOpen,
        if (outboxPending > 0) InstallBlocker.outboxPending,
      };
}

/// SA U‑1: never restart the till with an open shift or a non-empty outbox
/// without the user's consent.
bool canInstallNow(InstallPolicy policy) => policy.blockers.isEmpty || policy.userConsent;

/// Reads the U‑1 inputs: an open shift of this register (a shift without a
/// register code, or with this register's code, see M14 `shift_drawer`) and
/// the unsent outbox of a connected database.
Future<InstallPolicy> readInstallPolicy(AppDatabase db, {bool userConsent = false}) async {
  final code = await db.deviceCode();
  final open = await db.customSelect(
    "SELECT COUNT(*) AS n FROM shifts WHERE status = 'open' AND (? IS NULL OR device_code IS NULL OR device_code = ?)",
    variables: [Variable<String>(code), Variable<String>(code)],
  ).getSingle();
  final connected = await db.customSelect("SELECT value FROM sync_state WHERE key = 'connected'").getSingleOrNull();
  var pending = 0;
  if (connected?.read<String>('value') == '1') {
    pending = (await db.customSelect('SELECT COUNT(*) AS n FROM sync_outbox WHERE synced_at IS NULL').getSingle())
        .read<int>('n');
  }
  return InstallPolicy(openShiftHere: open.read<int>('n') > 0, outboxPending: pending, userConsent: userConsent);
}

/// Outcome of [Updater.check].
class UpdateCheck {
  const UpdateCheck({required this.manifest, required this.available, required this.required, this.minVersion});

  final UpdateManifest manifest;

  /// Newest newer release for this build's channel; null: up to date.
  final UpdateRelease? available;

  /// This build is below the minimum version (SYS‑32).
  final bool required;
  final SemVer? minVersion;
}

/// Appcast check, download and checksum. [client] and [tempDir] are
/// injected in tests.
class Updater {
  Updater({
    http.Client? client,
    this.timeout = const Duration(seconds: 30),
    Future<Directory> Function()? tempDir,
    SemVer? current,
    int? build,
  })  : _client = client ?? http.Client(),
        _tempDir = tempDir ?? _defaultTemp,
        current = current ?? SemVer.parse(kAppVersion),
        build = build ?? kAppBuild;

  final http.Client _client;
  final Duration timeout;
  final Future<Directory> Function() _tempDir;

  /// Running version and build.
  final SemVer current;
  final int build;

  static Future<Directory> _defaultTemp() async {
    final d = Directory(p.join(Directory.systemTemp.path, 'DreamPOS', 'updates'));
    await d.create(recursive: true);
    return d;
  }

  /// Downloads and parses the appcast at [url] (https only).
  Future<UpdateManifest> fetchManifest(Uri url) async {
    if (url.scheme != 'https') throw UpdateException(UpdateErrorKind.manifest, 'https');
    final http.Response r;
    try {
      r = await _client.get(url, headers: const {'Accept': 'application/json'}).timeout(timeout);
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

  /// Checks [url] for an update on [channel].
  Future<UpdateCheck> check(Uri url, {required String channel}) async {
    final m = await fetchManifest(url);
    final min = m.minVersionFor(channel);
    return UpdateCheck(
      manifest: m,
      available: pickUpdate(m, current: current, build: build, channel: channel),
      required: isUpdateRequired(min, current),
      minVersion: min,
    );
  }

  /// File name of the downloaded installer of [r].
  static String installerName(UpdateRelease r) => 'DreamPOS-${r.version}+${r.build}-setup.exe';

  /// Downloads the installer of [r] into the temp folder, reporting
  /// [onProgress] (received, total), then verifies size and SHA‑256. A
  /// mismatch deletes the file and throws [UpdateErrorKind.checksum].
  Future<File> download(UpdateRelease r, {void Function(int received, int total)? onProgress}) async {
    final dir = await _tempDir();
    final target = File(p.join(dir.path, installerName(r)));
    final part = File('${target.path}.part');
    // A verified earlier download is reused.
    if (await target.exists() && await verifySha256(target, r.sha256)) return target;
    final http.StreamedResponse res;
    try {
      res = await _client.send(http.Request('GET', r.url)).timeout(timeout);
    } on TimeoutException {
      throw UpdateException(UpdateErrorKind.network, 'timeout');
    } on Exception catch (e) {
      throw UpdateException(UpdateErrorKind.network, e.runtimeType.toString());
    }
    if (res.statusCode != 200) throw UpdateException(UpdateErrorKind.http, 'HTTP ${res.statusCode}');
    var received = 0;
    IOSink? sink;
    try {
      sink = part.openWrite();
      await for (final chunk in res.stream.timeout(timeout)) {
        received += chunk.length;
        if (received > r.size) throw UpdateException(UpdateErrorKind.checksum, 'size');
        sink.add(chunk);
        onProgress?.call(received, r.size);
      }
      await sink.flush();
      await sink.close();
      sink = null;
    } on UpdateException {
      await _closeAndDelete(sink, part);
      rethrow;
    } on TimeoutException {
      await _closeAndDelete(sink, part);
      throw UpdateException(UpdateErrorKind.network, 'timeout');
    } on FileSystemException catch (e) {
      await _closeAndDelete(sink, part);
      throw UpdateException(UpdateErrorKind.io, e.osError?.message ?? e.message);
    } on Exception catch (e) {
      await _closeAndDelete(sink, part);
      throw UpdateException(UpdateErrorKind.network, e.runtimeType.toString());
    }
    if (received != r.size) {
      await _deleteQuietly(part);
      throw UpdateException(UpdateErrorKind.checksum, 'size');
    }
    if (!await verifySha256(part, r.sha256)) throw UpdateException(UpdateErrorKind.checksum, 'sha256');
    if (await target.exists()) await target.delete();
    return part.rename(target.path);
  }

  static Future<void> _closeAndDelete(IOSink? sink, File f) async {
    try {
      await sink?.close();
    } catch (_) {}
    await _deleteQuietly(f);
  }

  static Future<void> _deleteQuietly(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// SHA‑256 of [file] (streamed) equals [hex]; a mismatch (or an unreadable
  /// file) deletes the file and returns false.
  static Future<bool> verifySha256(File file, String hex) async {
    try {
      final digest = await sha256.bind(file.openRead()).first;
      if (digest.toString() == hex.trim().toLowerCase()) return true;
    } catch (_) {}
    await _deleteQuietly(file);
    return false;
  }

  /// Everything before the installer may run: the U‑1 policy and the
  /// automatic backup (ПР‑134, `auto-before-update-<version>-<ts>`). Returns
  /// the blockers when the policy refuses (no backup is made then).
  ///
  /// The installer itself is not launched yet (see the file header).
  Future<({Set<InstallBlocker> blockers, BackupInfo? backup})> prepareInstall(
    UpdateRelease r, {
    required InstallPolicy policy,
    required BackupService backups,
    String? userId,
    DateTime? now,
  }) async {
    if (!canInstallNow(policy)) return (blockers: policy.blockers, backup: null);
    final b = await backups.createBefore(reason: AutoBackupReasons.update, version: '${r.version}', now: now, userId: userId);
    return (blockers: const <InstallBlocker>{}, backup: b);
  }
}
