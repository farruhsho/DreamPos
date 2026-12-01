// Update channel manifest of the own updater (SA ПР‑130, §11.5):
// `appcast.json` with the published releases. Pure Dart: parsing, SemVer
// comparison, choice of the release for this build, channel and platform,
// and the «update required» rule (ПР‑131: a required update stops sync later
// on the server side; offline selling is never blocked).
//
// {
//   "minVersion": "1.4.0",                     // optional, for every channel
//   "enforce": "warn",                         // optional, for minVersion above
//   "versions": [
//     {"version": "1.5.0", "build": 150, "channel": "stable",
//      "url": "https://…/DreamPOS-1.5.0-setup.exe",
//      "sha256": "<64 hex>", "size": 90177536,
//      "minVersion": "1.4.0",                  // optional
//      "notes": {"ru": "…", "uz": "…", "ky": "…", "en": "…"},
//      "publishedAt": "2026-11-27T10:00:00Z"}
//   ]
// }
//
// Appcast v2 (platform-plus R2) adds, per release: `platform` (`windows`,
// `android`, `web`; absent = `windows`, so the v1 format above still
// parses), `package` (`exe` (default on Windows), `zip`, `apk` (default on
// Android), `web`), for a `zip` the installer inside it (`entry`, a bare file
// name, and `entrySha256`), and `enforce` (`warn` default, `block`: a build
// below this release's `minVersion` stops selling, see [UpdateEnforce]). A
// `web` release needs no checksum (the browser reloads the site).
//
//     {"version": "1.1.0", "build": 2, "channel": "pilot", "platform": "windows",
//      "package": "zip", "url": "https://…/download/DreamPOS-setup-x64.zip",
//      "sha256": "<zip>", "size": 123, "entry": "DreamPOS-setup-1.1.0.exe",
//      "entrySha256": "<exe>", "minVersion": "1.0.0", "enforce": "warn"}
//
// snake_case keys (`min_version`, `published_at`, `entry_sha256`) are
// accepted too. The parser is tolerant: an entry that is not valid (no https
// url, a bad checksum, an unknown version format, platform or package…) is
// skipped, so one bad entry never hides the others; a document that is not a
// manifest at all is refused.

/// Semantic version `MAJOR.MINOR.PATCH[-pre]` (build metadata `+…` ignored).
class SemVer implements Comparable<SemVer> {
  const SemVer(this.major, this.minor, this.patch, [this.pre = '']);

  final int major;
  final int minor;
  final int patch;

  /// Pre-release tag (`beta.1`); empty for a release.
  final String pre;

  static final _re = RegExp(r'^v?(\d{1,6})\.(\d{1,6})\.(\d{1,6})(?:-([0-9A-Za-z.-]{1,64}))?(?:\+[0-9A-Za-z.-]*)?$');

  /// Null when [text] is not a version.
  static SemVer? tryParse(String? text) {
    final m = _re.firstMatch((text ?? '').trim());
    if (m == null) return null;
    return SemVer(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!), m.group(4) ?? '');
  }

  static SemVer parse(String text) => tryParse(text) ?? (throw FormatException('version', text));

  @override
  int compareTo(SemVer o) {
    for (final d in [major - o.major, minor - o.minor, patch - o.patch]) {
      if (d != 0) return d.sign;
    }
    // A release is newer than its pre-releases (SemVer §11).
    if (pre == o.pre) return 0;
    if (pre.isEmpty) return 1;
    if (o.pre.isEmpty) return -1;
    final a = pre.split('.'), b = o.pre.split('.');
    for (var i = 0; i < a.length && i < b.length; i++) {
      final x = int.tryParse(a[i]), y = int.tryParse(b[i]);
      final c = x != null && y != null
          ? x.compareTo(y)
          : x != null
              ? -1
              : y != null
                  ? 1
                  : a[i].compareTo(b[i]);
      if (c != 0) return c.sign;
    }
    return (a.length - b.length).sign;
  }

  bool operator <(SemVer o) => compareTo(o) < 0;
  bool operator >(SemVer o) => compareTo(o) > 0;
  bool operator <=(SemVer o) => compareTo(o) <= 0;
  bool operator >=(SemVer o) => compareTo(o) >= 0;

  @override
  bool operator ==(Object other) => other is SemVer && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch, pre);

  @override
  String toString() => pre.isEmpty ? '$major.$minor.$patch' : '$major.$minor.$patch-$pre';
}

/// Update channels (SA U‑3), from the most to the least conservative.
abstract final class UpdateChannels {
  static const stable = 'stable';
  static const beta = 'beta';
  static const pilot = 'pilot';

  /// The platform owner's own devices try a build here before the shops
  /// (`pilot`) get it (platform-plus R2). Only a signed-in platform admin
  /// switches a device to it (console «Обзор» → «Обновления этого
  /// устройства»).
  static const test = 'test';

  static const all = [stable, beta, pilot, test];

  /// Channels whose releases a build on [channel] may install: `stable`
  /// sees stable, `beta` stable + beta, `pilot` stable + beta + pilot,
  /// `test` everything. Unknown → stable. `pilot` never sees `test`.
  static Set<String> visibleFrom(String channel) => switch (channel) {
        beta => {stable, beta},
        pilot => {stable, beta, pilot},
        test => {stable, beta, pilot, test},
        _ => {stable},
      };
}

/// Platforms a release is built for (appcast v2 `platform`). iOS, macOS and
/// Linux have no updates (no release can name them).
abstract final class UpdatePlatforms {
  static const windows = 'windows';
  static const android = 'android';
  static const web = 'web';

  static const all = [windows, android, web];
}

/// How a release is delivered (appcast v2 `package`).
enum UpdatePackage {
  /// The Inno Setup installer itself (Windows, the v1 format).
  exe,

  /// A zip with the installer inside ([UpdateRelease.entry]): Firebase
  /// Hosting on the Spark plan refuses `.exe` and `.apk` files.
  zip,

  /// The Android package itself.
  apk,

  /// The web build: the browser reloads the site.
  web;

  static UpdatePackage? tryParse(String v) => switch (v) {
        'exe' => exe,
        'zip' => zip,
        'apk' => apk,
        'web' => web,
        _ => null,
      };
}

/// What a build below a release's `minVersion` does (appcast v2 `enforce`).
enum UpdateEnforce {
  /// The SYS‑32 strip and About only; selling goes on (default).
  warn,

  /// Selling stops until the update is installed, but never in the middle of
  /// a receipt, never offline (no appcast read), and the back office, backups
  /// and «Заблокировать» stay reachable.
  block,
}

/// One published release.
class UpdateRelease {
  const UpdateRelease({
    required this.version,
    required this.build,
    required this.channel,
    required this.url,
    required this.sha256,
    required this.size,
    this.minVersion,
    this.notes = const {},
    this.publishedAt,
    this.platform = UpdatePlatforms.windows,
    this.package = UpdatePackage.exe,
    this.entry,
    this.entrySha256,
    this.enforce = UpdateEnforce.warn,
  });

  final SemVer version;
  final int build;
  final String channel;

  /// Download URL (https only): the installer, the zip or the web app.
  final Uri url;

  /// Lower-case hex SHA‑256 of the downloaded file (64 characters; may be
  /// empty for a [UpdatePackage.web] release).
  final String sha256;

  /// Size of the downloaded file in bytes (> 0; 0 allowed for web).
  final int size;

  /// Versions below this one must update (SYS‑32).
  final SemVer? minVersion;

  /// Release notes by language (`ru`, `uz`, `ky`, `en`).
  final Map<String, String> notes;
  final DateTime? publishedAt;

  /// [UpdatePlatforms] value.
  final String platform;
  final UpdatePackage package;

  /// [UpdatePackage.zip]: the installer inside the zip (a bare file name)
  /// and its lower-case SHA‑256.
  final String? entry;
  final String? entrySha256;

  /// What a build below [minVersion] does.
  final UpdateEnforce enforce;

  /// SHA‑256 of the file that is finally run (the entry of a zip).
  String get installerSha256 => package == UpdatePackage.zip ? (entrySha256 ?? '') : sha256;

  /// Notes in [lang], falling back to ru, then en, then any.
  String? notesIn(String lang) => notes[lang] ?? notes['ru'] ?? notes['en'] ?? notes.values.firstOrNull;

  /// Newer than the running [version]+[build].
  bool isNewerThan(SemVer version, int build) {
    final c = this.version.compareTo(version);
    return c > 0 || (c == 0 && this.build > build);
  }

  static final _hex64 = RegExp(r'^[0-9a-fA-F]{64}$');

  /// A zip entry name: a bare file name (no folder, no drive, no `..`) with
  /// the installer extension of [platform] (`.exe` / `.apk`).
  static bool isSafeEntryName(String name, String platform) {
    final ext = switch (platform) {
      UpdatePlatforms.windows => '.exe',
      UpdatePlatforms.android => '.apk',
      _ => null,
    };
    return ext != null &&
        name.length > ext.length &&
        name.length <= 128 &&
        name.trim() == name &&
        !name.contains('/') &&
        !name.contains(r'\') &&
        !name.contains(':') &&
        !name.contains('..') &&
        !name.codeUnits.any((u) => u < 0x20) &&
        name.toLowerCase().endsWith(ext);
  }

  /// Null when [j] is not a valid release.
  static UpdateRelease? tryParse(Object? j) {
    if (j is! Map) return null;
    final version = SemVer.tryParse(j['version'] is String ? j['version'] as String : null);
    final build = j['build'];
    final channel = j['channel'] is String ? (j['channel'] as String).trim() : UpdateChannels.stable;
    final url = j['url'] is String ? Uri.tryParse((j['url'] as String).trim()) : null;
    final platformRaw = j['platform'];
    final platform = platformRaw == null ? UpdatePlatforms.windows : (platformRaw is String ? platformRaw.trim() : '');
    if (!UpdatePlatforms.all.contains(platform)) return null;
    final packageRaw = j['package'];
    final package = packageRaw == null
        ? switch (platform) {
            UpdatePlatforms.android => UpdatePackage.apk,
            UpdatePlatforms.web => UpdatePackage.web,
            _ => UpdatePackage.exe,
          }
        : (packageRaw is String ? UpdatePackage.tryParse(packageRaw.trim()) : null);
    // A package the platform cannot install (an unknown one included).
    final fits = switch (package) {
      UpdatePackage.exe => platform == UpdatePlatforms.windows,
      UpdatePackage.apk => platform == UpdatePlatforms.android,
      UpdatePackage.zip => platform == UpdatePlatforms.windows || platform == UpdatePlatforms.android,
      UpdatePackage.web => platform == UpdatePlatforms.web,
      null => false,
    };
    if (!fits) return null;
    final web = package == UpdatePackage.web;
    final sha = j['sha256'] ?? (web ? '' : null);
    final size = j['size'] ?? (web ? 0 : null);
    if (version == null ||
        build is! int ||
        build < 0 ||
        !UpdateChannels.all.contains(channel) ||
        url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        sha is! String ||
        !(_hex64.hasMatch(sha) || (web && sha.isEmpty)) ||
        size is! int ||
        size < 0 ||
        (size == 0 && !web)) {
      return null;
    }
    String? entry;
    String? entrySha;
    if (package == UpdatePackage.zip) {
      final e = j['entry'];
      final es = j['entrySha256'] ?? j['entry_sha256'];
      if (e is! String || !isSafeEntryName(e, platform) || es is! String || !_hex64.hasMatch(es)) return null;
      entry = e;
      entrySha = es.toLowerCase();
    }
    final minRaw = j['minVersion'] ?? j['min_version'];
    final min = minRaw is String ? SemVer.tryParse(minRaw) : null;
    if (minRaw != null && min == null) return null;
    final notesRaw = j['notes'];
    final notes = <String, String>{
      if (notesRaw is Map)
        for (final e in notesRaw.entries)
          if (e.key is String && e.value is String) e.key as String: e.value as String,
    };
    final pub = j['publishedAt'] ?? j['published_at'];
    return UpdateRelease(
      version: version,
      build: build,
      channel: channel,
      url: url,
      sha256: sha.toLowerCase(),
      size: size,
      minVersion: min,
      notes: notes,
      publishedAt: pub is String ? DateTime.tryParse(pub)?.toUtc() : null,
      platform: platform,
      package: package!,
      entry: entry,
      entrySha256: entrySha,
      enforce: _enforce(j['enforce']),
    );
  }
}

/// `block` stops selling; anything else (absent, unknown) only warns.
UpdateEnforce _enforce(Object? v) => v is String && v.trim() == 'block' ? UpdateEnforce.block : UpdateEnforce.warn;

/// A parsed `appcast.json`.
class UpdateManifest {
  const UpdateManifest(this.releases, {this.minVersion, this.enforce = UpdateEnforce.warn});

  /// Valid releases, newest first.
  final List<UpdateRelease> releases;

  /// Manifest-wide minimum version (any channel, any platform).
  final SemVer? minVersion;

  /// What a build below the manifest-wide [minVersion] does.
  final UpdateEnforce enforce;

  /// Parses a decoded manifest. Throws [FormatException] when [json] is not
  /// a manifest (not an object, no `versions` list, a bad `minVersion`);
  /// invalid entries inside it are skipped.
  static UpdateManifest parse(Object? json) {
    if (json is! Map) throw const FormatException('manifest: not an object');
    final list = json['versions'];
    if (list is! List) throw const FormatException('manifest: no versions');
    final minRaw = json['minVersion'] ?? json['min_version'];
    final min = minRaw == null ? null : SemVer.tryParse(minRaw is String ? minRaw : null);
    if (minRaw != null && min == null) throw const FormatException('manifest: minVersion');
    final releases = <UpdateRelease>[];
    for (final e in list) {
      final r = UpdateRelease.tryParse(e);
      if (r != null) releases.add(r);
    }
    releases.sort((a, b) {
      final c = b.version.compareTo(a.version);
      return c != 0 ? c : b.build.compareTo(a.build);
    });
    return UpdateManifest(releases, minVersion: min, enforce: _enforce(json['enforce']));
  }

  /// The minimum version for [channel] on [platform]: the manifest-wide one
  /// or the highest `minVersion` of the releases of [platform] visible from
  /// [channel]. [blockingOnly]: only the minimums whose release (or
  /// manifest) says [UpdateEnforce.block].
  SemVer? minVersionFor(String channel, {String platform = UpdatePlatforms.windows, bool blockingOnly = false}) {
    final visible = UpdateChannels.visibleFrom(channel);
    var best = blockingOnly && enforce != UpdateEnforce.block ? null : minVersion;
    for (final r in releases) {
      final m = r.minVersion;
      if (m == null || r.platform != platform || !visible.contains(r.channel)) continue;
      if (blockingOnly && r.enforce != UpdateEnforce.block) continue;
      if (best == null || m > best) best = m;
    }
    return best;
  }
}

/// The newest release of [manifest] for [platform] visible from [channel]
/// that is newer than [current]+[build]; null when this build is up to date
/// (or nothing is published for [platform]).
UpdateRelease? pickUpdate(UpdateManifest manifest,
    {required SemVer current,
    required int build,
    required String channel,
    String platform = UpdatePlatforms.windows}) {
  final visible = UpdateChannels.visibleFrom(channel);
  for (final r in manifest.releases) {
    if (r.platform == platform && visible.contains(r.channel) && r.isNewerThan(current, build)) return r;
  }
  return null;
}

/// SYS‑32: [current] is below the required [minVersion].
bool isUpdateRequired(SemVer? minVersion, SemVer current) => minVersion != null && current < minVersion;
