// Update channel manifest of the own Windows updater (SA ПР‑130, §11.5):
// `appcast.json` with the published releases. Pure Dart: parsing, SemVer
// comparison, choice of the release for this build and channel, and the
// «update required» rule (ПР‑131: a required update stops sync later on the
// server side; offline selling is never blocked).
//
// {
//   "minVersion": "1.4.0",                     // optional, for every channel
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
// snake_case keys (`min_version`, `published_at`) are accepted too. The
// parser is tolerant: an entry that is not valid (no https url, a bad
// checksum, an unknown version format…) is skipped, so one bad entry never
// hides the others; a document that is not a manifest at all is refused.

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

  static const all = [stable, beta, pilot];

  /// Channels whose releases a build on [channel] may install: `stable`
  /// sees stable, `beta` stable + beta, `pilot` everything. Unknown → stable.
  static Set<String> visibleFrom(String channel) => switch (channel) {
        beta => {stable, beta},
        pilot => {stable, beta, pilot},
        _ => {stable},
      };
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
  });

  final SemVer version;
  final int build;
  final String channel;

  /// Installer URL (https only).
  final Uri url;

  /// Lower-case hex SHA‑256 of the installer (64 characters).
  final String sha256;

  /// Installer size in bytes (> 0).
  final int size;

  /// Versions below this one must update (SYS‑32).
  final SemVer? minVersion;

  /// Release notes by language (`ru`, `uz`, `ky`, `en`).
  final Map<String, String> notes;
  final DateTime? publishedAt;

  /// Notes in [lang], falling back to ru, then en, then any.
  String? notesIn(String lang) => notes[lang] ?? notes['ru'] ?? notes['en'] ?? notes.values.firstOrNull;

  /// Newer than the running [version]+[build].
  bool isNewerThan(SemVer version, int build) {
    final c = this.version.compareTo(version);
    return c > 0 || (c == 0 && this.build > build);
  }

  static final _hex64 = RegExp(r'^[0-9a-fA-F]{64}$');

  /// Null when [j] is not a valid release.
  static UpdateRelease? tryParse(Object? j) {
    if (j is! Map) return null;
    final version = SemVer.tryParse(j['version'] is String ? j['version'] as String : null);
    final build = j['build'];
    final channel = j['channel'] is String ? (j['channel'] as String).trim() : UpdateChannels.stable;
    final url = j['url'] is String ? Uri.tryParse((j['url'] as String).trim()) : null;
    final sha = j['sha256'];
    final size = j['size'];
    if (version == null ||
        build is! int ||
        build < 0 ||
        !UpdateChannels.all.contains(channel) ||
        url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        sha is! String ||
        !_hex64.hasMatch(sha) ||
        size is! int ||
        size <= 0) {
      return null;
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
    );
  }
}

/// A parsed `appcast.json`.
class UpdateManifest {
  const UpdateManifest(this.releases, {this.minVersion});

  /// Valid releases, newest first.
  final List<UpdateRelease> releases;

  /// Manifest-wide minimum version (any channel).
  final SemVer? minVersion;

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
    return UpdateManifest(releases, minVersion: min);
  }

  /// The minimum version for [channel]: the manifest-wide one or the
  /// highest `minVersion` of the releases visible from [channel].
  SemVer? minVersionFor(String channel) {
    final visible = UpdateChannels.visibleFrom(channel);
    var best = minVersion;
    for (final r in releases) {
      final m = r.minVersion;
      if (m != null && visible.contains(r.channel) && (best == null || m > best)) best = m;
    }
    return best;
  }
}

/// The newest release of [manifest] visible from [channel] that is newer
/// than [current]+[build]; null when this build is up to date.
UpdateRelease? pickUpdate(UpdateManifest manifest,
    {required SemVer current, required int build, required String channel}) {
  final visible = UpdateChannels.visibleFrom(channel);
  for (final r in manifest.releases) {
    if (visible.contains(r.channel) && r.isNewerThan(current, build)) return r;
  }
  return null;
}

/// SYS‑32: [current] is below the required [minVersion].
bool isUpdateRequired(SemVer? minVersion, SemVer current) => minVersion != null && current < minVersion;
