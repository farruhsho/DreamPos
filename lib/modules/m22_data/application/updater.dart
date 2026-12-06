// Own updater, core part (SA ПР‑130, §11.5; Э0 without downloads of tools;
// platform-plus R2): check the appcast (update_check.dart, shared with the
// web build), download the package to a temp folder with progress, verify
// its SHA‑256 (streamed, package:crypto), unpack the installer out of a zip
// package and verify it too, the install policy U‑1 and the backup before
// the install (ПР‑134).
//
// Windows: [Updater.launchInstaller] starts the Inno Setup installer
// (installer/dreampos.iss) silently after a second SHA‑256 check, through a
// non-elevated helper ([Updater.relaunchScript]) that asks Windows for the
// elevation, waits and starts the till again as the same user (also when the
// elevation was declined); the caller closes the database and exits. A zip
// package (Firebase Hosting on the Spark plan refuses `.exe`) is unpacked
// with the built-in PowerShell `Expand-Archive` (no extra package).
//
// Android: the zip entry is copied out by the app's own channel
// (java.util.zip, MainActivity.kt) and the verified APK is handed to the
// system package installer through the FileProvider; Android asks the user
// for «Install unknown apps» once and always shows its own confirmation.
//
// The data folder is never touched by an update. Android keeps the app data
// only when the new APK is signed with the same key (docs/PILOT_LAUNCH.md).
// TODO(РВ‑10): also check the Authenticode signature once the code-signing
// certificate is bought (owner decision); until then the SHA‑256 from the
// https appcast is the only check.
import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/app_version.g.dart';
import '../../../core/db/database.dart';
import '../../../core/hardware/camera/device_channel.dart';
import '../domain/update_manifest.dart';
import 'backup_service.dart';
import 'update_check.dart';

export 'update_check.dart';

/// Starts the installer [exe] with [args] (through the helper; tests inject
/// a fake).
typedef InstallerStarter = Future<void> Function(String exe, List<String> args);

/// [Process.start] as the update helper uses it (tests inject a fake).
typedef ProcessStarter = Future<Process> Function(String exe, List<String> args, {ProcessStartMode mode});

/// Runs a process to its end (tests inject a fake).
typedef ProcessRunner = Future<ProcessResult> Function(String exe, List<String> args);

/// The Android side of an install (the app's own device channel; tests
/// inject a fake).
abstract class AndroidPackageInstaller {
  /// The user allowed DreamPOS to install apps.
  Future<bool> canInstall();

  /// Opens the system page «Install unknown apps» of DreamPOS.
  Future<bool> openPermissionSettings();

  /// Copies the file [entry] out of [zip] into [dest]; its path, or null
  /// when the zip has no such file.
  Future<String?> extractEntry(String zip, String entry, String dest);

  /// Opens the system package installer for [apk].
  Future<bool> install(String apk);
}

class DeviceChannelPackageInstaller implements AndroidPackageInstaller {
  const DeviceChannelPackageInstaller();

  @override
  Future<bool> canInstall() => DeviceChannel.canInstallPackages();

  @override
  Future<bool> openPermissionSettings() => DeviceChannel.openInstallPermissionSettings();

  @override
  Future<String?> extractEntry(String zip, String entry, String dest) => DeviceChannel.extractZipEntry(zip, entry, dest);

  @override
  Future<bool> install(String apk) => DeviceChannel.installApk(apk);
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

/// Appcast check, download, unpack and checksum. [client], [tempDir],
/// [runProcess] and [android] are injected in tests.
class Updater {
  Updater({
    http.Client? client,
    this.timeout = const Duration(seconds: 30),
    Future<Directory> Function()? tempDir,
    SemVer? current,
    int? build,
    InstallerStarter? startInstaller,
    bool? windows,
    String? platform,
    ProcessRunner? runProcess,
    AndroidPackageInstaller? android,
  })  : platform = platform ?? (windows == null ? detectPlatform() : (windows ? UpdatePlatforms.windows : null)),
        _client = client ?? http.Client(),
        _tempDir = tempDir ?? _defaultTemp,
        _startInstaller = startInstaller ?? _defaultStart,
        _run = runProcess ?? Process.run,
        _android = android ?? const DeviceChannelPackageInstaller(),
        current = current ?? SemVer.parse(kAppVersion),
        build = build ?? kAppBuild;

  final http.Client _client;
  final InstallerStarter _startInstaller;
  final ProcessRunner _run;
  final AndroidPackageInstaller _android;

  /// [UpdatePlatforms] value of this device; null: no updates here (iOS,
  /// macOS, Linux).
  final String? platform;
  final Duration timeout;
  final Future<Directory> Function() _tempDir;

  /// Running version and build.
  final SemVer current;
  final int build;

  /// The [UpdatePlatforms] value of the running app.
  static String? detectPlatform() {
    if (kIsWeb) return UpdatePlatforms.web;
    if (Platform.isWindows) return UpdatePlatforms.windows;
    if (Platform.isAndroid) return UpdatePlatforms.android;
    return null;
  }

  static Future<Directory> _defaultTemp() async {
    // Android: cache/updates/, the FileProvider root the package installer
    // may read (res/xml/file_paths.xml).
    final base = !kIsWeb && Platform.isAndroid
        ? p.join((await getTemporaryDirectory()).path, 'updates')
        : p.join(Directory.systemTemp.path, 'DreamPOS', 'updates');
    final d = Directory(base);
    await d.create(recursive: true);
    return d;
  }

  UpdateChecker get _checker => UpdateChecker(client: _client, timeout: timeout);

  /// Downloads and parses the appcast at [url] (https only).
  Future<UpdateManifest> fetchManifest(Uri url) => _checker.fetchManifest(url);

  /// Checks [url] for an update on [channel] for this device's platform.
  Future<UpdateCheck> check(Uri url, {required String channel}) =>
      _checker.check(url, channel: channel, platform: platform ?? '', current: current, build: build);

  /// File name of the downloaded installer of [r] (v1 `exe` package).
  static String installerName(UpdateRelease r) => 'DreamPOS-${r.version}+${r.build}-setup.exe';

  /// File name of the download of [r].
  static String packageFileName(UpdateRelease r) => switch (r.package) {
        UpdatePackage.exe => installerName(r),
        UpdatePackage.zip => 'DreamPOS-${r.version}+${r.build}-${r.platform}.zip',
        UpdatePackage.apk => 'DreamPOS-${r.version}+${r.build}.apk',
        UpdatePackage.web => 'DreamPOS-${r.version}+${r.build}-web',
      };

  /// Folder the zip of [r] is unpacked into (inside the temp folder).
  static String unpackDirName(UpdateRelease r) => 'DreamPOS-${r.version}+${r.build}-${r.platform}';

  /// Downloads the package of [r] into the temp folder, reporting
  /// [onProgress] (received, total), then verifies size and SHA‑256. A
  /// mismatch deletes the file and throws [UpdateErrorKind.checksum]. A web
  /// release has nothing to download ([UpdateErrorKind.io]).
  Future<File> download(UpdateRelease r, {void Function(int received, int total)? onProgress}) async {
    if (r.package == UpdatePackage.web) throw UpdateException(UpdateErrorKind.io, 'web');
    final dir = await _tempDir();
    final target = File(p.join(dir.path, packageFileName(r)));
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

  /// PowerShell single-quoted literal of [s].
  static String psQuote(String s) => "'${s.replaceAll("'", "''")}'";

  /// `powershell.exe` arguments that unpack [zip] into [dest] (built-in
  /// `Expand-Archive`, Windows 10+; no extra package).
  static List<String> expandArchiveArgs(String zip, String dest) => [
        '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command',
        "\$ErrorActionPreference = 'Stop'; "
            'Expand-Archive -LiteralPath ${psQuote(zip)} -DestinationPath ${psQuote(dest)} -Force',
      ];

  /// The installer to run for the verified download [downloaded] of [r]:
  /// the download itself, or for a zip its [UpdateRelease.entry] unpacked
  /// into [unpackDirName] and checked against [UpdateRelease.entrySha256]
  /// (a mismatch deletes it: [UpdateErrorKind.checksum]). A zip without the
  /// entry, or one that cannot be unpacked, is [UpdateErrorKind.io]; the
  /// user can still install from the download folder by hand.
  Future<File> unpack(UpdateRelease r, File downloaded) async {
    if (r.package != UpdatePackage.zip) return downloaded;
    final entry = r.entry ?? '';
    final entrySha = r.entrySha256 ?? '';
    if (!UpdateRelease.isSafeEntryName(entry, r.platform) || entrySha.isEmpty) {
      throw UpdateException(UpdateErrorKind.manifest, 'entry');
    }
    final dir = Directory(p.join((await _tempDir()).path, unpackDirName(r)));
    final direct = File(p.join(dir.path, entry));
    // Unpacked and verified earlier.
    if (await direct.exists() && await verifySha256(direct, entrySha)) return direct;
    String? out;
    try {
      switch (r.platform) {
        case UpdatePlatforms.windows when platform == UpdatePlatforms.windows:
          if (await dir.exists()) await dir.delete(recursive: true);
          await dir.create(recursive: true);
          final res = await _run('powershell.exe', expandArchiveArgs(downloaded.path, dir.path));
          if (res.exitCode != 0) throw UpdateException(UpdateErrorKind.io, 'extract');
          out = await _findEntry(dir, entry);
        case UpdatePlatforms.android when platform == UpdatePlatforms.android:
          await dir.create(recursive: true);
          out = await _android.extractEntry(downloaded.path, entry, direct.path);
        default:
          throw UpdateException(UpdateErrorKind.io, 'platform');
      }
    } on UpdateException {
      rethrow;
    } on Exception catch (e) {
      throw UpdateException(UpdateErrorKind.io, 'extract: ${e.runtimeType}');
    }
    if (out == null) throw UpdateException(UpdateErrorKind.io, 'entry');
    final f = File(out);
    if (!p.isWithin(dir.path, f.path)) throw UpdateException(UpdateErrorKind.io, 'entry');
    if (!await verifySha256(f, entrySha)) throw UpdateException(UpdateErrorKind.checksum, 'entry');
    return f;
  }

  /// The first file named exactly [entry] under [dir] (the zip may keep it
  /// in a folder); links are not followed.
  static Future<String?> _findEntry(Directory dir, String entry) async {
    final direct = File(p.join(dir.path, entry));
    if (await direct.exists()) return direct.path;
    await for (final e in dir.list(recursive: true, followLinks: false)) {
      if (e is File && p.basename(e.path) == entry) return e.path;
    }
    return null;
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

  /// Arguments of a silent Inno Setup install: no wizard, no message boxes,
  /// no reboot; running copies are closed by the installer (CloseApplications).
  static const silentArgs = ['/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-'];

  /// AppId of installer/dreampos.iss (its uninstall key tells where the new
  /// version was installed).
  static const installerAppId = '{66845015-4AF7-4D30-B560-B28EFD72CBF7}';

  /// Helper run by [_defaultStart] as the current (not elevated) user: asks
  /// Windows to elevate the installer, waits for it, then starts the till
  /// again as this same user, from the installed folder when the install
  /// succeeded, from [App] when the elevation was declined (the till must
  /// not stay closed). The installer itself never restarts the till: an
  /// elevated restart would run as the administrator who approved the
  /// prompt (another %APPDATA%, the DPAPI token unreadable).
  static const relaunchScript = r'''
param([string]$Setup, [string]$SetupArgs, [string]$App, [string]$AppId, [int]$OldPid = 0)
# What happened, for support: dreampos-update.log next to this script.
$log = Join-Path $PSScriptRoot 'dreampos-update.log'
function Write-UpdateLog([string]$m) { try { "$(Get-Date -Format o) $m" | Out-File -FilePath $log -Append -Encoding utf8 } catch { } }
Write-UpdateLog "start: setup=$Setup app=$App pid=$OldPid"
$ok = $false
try {
  $p = Start-Process -FilePath $Setup -ArgumentList $SetupArgs -Verb RunAs -PassThru -ErrorAction Stop
  $null = $p.Handle  # keeps ExitCode readable after the exit
  $p.WaitForExit()
  $ok = ($p.ExitCode -eq 0)
  Write-UpdateLog "installer exit code $($p.ExitCode)"
} catch { Write-UpdateLog "installer not started: $($_.Exception.Message)" }
$target = $App
if ($ok) {
  foreach ($root in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
    $k = Join-Path $root ($AppId + '_is1')
    $loc = (Get-ItemProperty -Path $k -ErrorAction SilentlyContinue).InstallLocation
    if ($loc -and (Test-Path (Join-Path $loc 'dreampos.exe'))) { $target = Join-Path $loc 'dreampos.exe'; break }
  }
}
# The till that started this script must be gone first (never two copies
# on one database); it exits within seconds of starting the helper.
if ($OldPid -gt 0) { try { Wait-Process -Id $OldPid -Timeout 60 -ErrorAction SilentlyContinue } catch { } }
try { Start-Process -FilePath $target -ErrorAction Stop; Write-UpdateLog "started $target" } catch { Write-UpdateLog "till not started: $($_.Exception.Message)" }
''';

  /// How the helper is started. Never [ProcessStartMode.detached]: a
  /// `powershell.exe` started with DETACHED_PROCESS (no console) ends while
  /// its console host starts, before it runs a line (Windows 11, Windows
  /// PowerShell 5.1: event 40961 «starting the console», never 40962). Up to
  /// 1.1.8 the till then closed, nothing was installed and nothing started
  /// the till again (owner, 2026-12-06: «при нажатии обновить выкидывает и
  /// не обновляется»). A normal start survives the till's exit: Windows
  /// does not end a child with its parent.
  static const helperStartMode = ProcessStartMode.normal;

  /// The helper is still running this long after its start: it waits for
  /// the installer and then for the till to exit, so an earlier end means it
  /// did not start properly. The till then stays open and shows the error
  /// instead of closing.
  static const helperGrace = Duration(seconds: 2);

  /// `powershell.exe` arguments of the helper [script] for the installer
  /// [exe] with [args], the running till [app] and its process id [oldPid].
  static List<String> helperArgs(String script, String exe, List<String> args, {required String app, required int oldPid}) => [
        '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden',
        '-File', script,
        '-Setup', exe,
        '-SetupArgs', args.join(' '),
        '-App', app,
        '-AppId', installerAppId,
        '-OldPid', '$oldPid',
      ];

  static Future<void> _defaultStart(String exe, List<String> args) => startHelper(exe, args);

  /// Writes [relaunchScript] next to the installer [exe] and starts it
  /// ([helperStartMode]). Throws a [ProcessException] when the helper ends
  /// within [grace] (it did not start properly: the caller keeps the till
  /// open and shows the error).
  static Future<void> startHelper(String exe, List<String> args,
      {ProcessStarter start = Process.start, Duration grace = helperGrace, String? app, int? oldPid}) async {
    final script = File(p.join(p.dirname(exe), 'dreampos-update.ps1'));
    await script.writeAsString(relaunchScript, flush: true);
    final helper = await start(
      'powershell.exe',
      helperArgs(script.path, exe, args, app: app ?? Platform.resolvedExecutable, oldPid: oldPid ?? pid),
      mode: helperStartMode,
    );
    // The helper writes nothing; its pipes are drained so it can never wait
    // on a full pipe, and end with the till.
    unawaited(helper.stdout.drain<void>().catchError((_) {}));
    unawaited(helper.stderr.drain<void>().catchError((_) {}));
    unawaited(helper.stdin.close().catchError((_) {}));
    final code = await helper.exitCode.then<int?>((c) => c).timeout(grace, onTimeout: () => null);
    if (code != null) {
      throw ProcessException('powershell.exe', const [], 'update helper ended at once (exit code $code)', code);
    }
  }

  /// Opens the Android page «Install unknown apps» of DreamPOS (after the
  /// UI explained why). False off Android or when it could not be opened.
  Future<bool> openInstallPermissionSettings() async =>
      platform == UpdatePlatforms.android && await _android.openPermissionSettings();

  /// Starts the verified installer [file] of [r] (after [prepareInstall]
  /// made the backup). The checksum is checked again right before the
  /// start, so a file changed on disk after the download is never run: it is
  /// deleted and [UpdateErrorKind.checksum] is thrown.
  ///
  /// Windows: the Inno Setup installer runs silently; the caller closes the
  /// app. Android: the system package installer opens (the app keeps
  /// running until Android replaces it); without the «Install unknown apps»
  /// permission [UpdateErrorKind.permission] is thrown and nothing starts.
  /// Elsewhere (or a release of another platform): [UpdateErrorKind.io].
  Future<void> launchInstaller(UpdateRelease r, File file) async {
    final here = platform;
    if (here == null || r.platform != here || here == UpdatePlatforms.web) {
      throw UpdateException(UpdateErrorKind.io, 'platform');
    }
    if (!await file.exists() || !await verifySha256(file, r.installerSha256)) {
      throw UpdateException(UpdateErrorKind.checksum, 'sha256');
    }
    if (here == UpdatePlatforms.android) {
      if (!await _android.canInstall()) throw UpdateException(UpdateErrorKind.permission, 'install');
      final bool ok;
      try {
        ok = await _android.install(file.path);
      } on Exception catch (e) {
        throw UpdateException(UpdateErrorKind.io, e.runtimeType.toString());
      }
      if (!ok) throw UpdateException(UpdateErrorKind.io, 'installer');
      return;
    }
    try {
      await _startInstaller(file.path, silentArgs);
    } on ProcessException catch (e) {
      throw UpdateException(UpdateErrorKind.io, e.message);
    }
  }

  /// Everything before the installer may run: the U‑1 policy and the
  /// automatic backup (ПР‑134, `auto-before-update-<version>-<ts>`). Returns
  /// the blockers when the policy refuses (no backup is made then).
  /// The installer is started by [launchInstaller].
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
