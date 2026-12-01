// Adds (or replaces) one release in the updater's appcast (platform-plus R2,
// docs/PILOT_LAUNCH.md «Выпуск обновления»). The lead runs it after building
// the packages; it never uploads anything (hosting is deployed by hand).
//
//   dart run tool/make_appcast.dart \
//     --appcast build/hosting/update/appcast.json \
//     --version 1.1.0 --build 2 --channel test --platform windows \
//     --url https://dreampos-37b53.web.app/download/DreamPOS-setup-x64.zip \
//     --package-file dist/DreamPOS-setup-x64.zip \
//     --entry-file dist/DreamPOS-setup-1.1.0.exe \
//     --notes notes-1.1.0.json [--min-version 1.0.0] [--enforce warn|block]
//
// * `--package-file`: the file the URL serves (zip, exe or apk): its size and
//   SHA‑256 go into the appcast. Not for `--platform web`.
// * `--entry-file`: for a zip, the same installer that was put into the zip
//   (`archive` is not a dependency, so the tool does not unpack the zip): its
//   file name becomes `entry`, its SHA‑256 `entrySha256`. The tool checks
//   that the zip lists a file of that name.
// * `--notes`: a JSON object {"ru": "…", "uz": "…", "ky": "…", "en": "…"};
//   or `--notes-ru "…"` (and -uz, -ky, -en).
// * The same version+build+channel+platform is replaced; everything else in
//   the appcast is kept. To release a tested build to the shops, run it again
//   with `--channel pilot` (same files, same checksums).
//
// The result is checked with the app's own parser before it is written.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dreampos/modules/m22_data/domain/update_manifest.dart';

const usage = '''
usage: dart run tool/make_appcast.dart --appcast <appcast.json> --version X.Y.Z --build N
         --channel pilot|test|beta|stable --platform windows|android|web --url https://…
         [--package-file <zip|exe|apk>] [--entry-file <exe|apk inside the zip>]
         [--notes <notes.json>] [--notes-ru "…"] [--notes-uz "…"] [--notes-ky "…"] [--notes-en "…"]
         [--min-version X.Y.Z] [--enforce warn|block] [--published-at <ISO-8601>]''';

/// Bad input of the tool (exit code 2).
class AppcastError implements Exception {
  AppcastError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// SHA‑256 (lower-case hex) and size of [f].
({String sha256, int size}) fileDigest(File f) {
  final bytes = f.readAsBytesSync();
  return (sha256: sha256.convert(bytes).toString(), size: bytes.length);
}

/// A zip lists [name] in its directory (file names are stored as plain
/// bytes, so a byte search is enough for a sanity check).
bool zipMentions(File zip, String name) {
  final hay = zip.readAsBytesSync();
  final needle = utf8.encode(name);
  outer:
  for (var i = 0; i + needle.length <= hay.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (hay[i + j] != needle[j]) continue outer;
    }
    return true;
  }
  return false;
}

/// The appcast entry of one release.
Map<String, Object?> buildRelease({
  required String version,
  required int build,
  required String channel,
  required String platform,
  required String url,
  File? packageFile,
  File? entryFile,
  Map<String, String> notes = const {},
  String? minVersion,
  String enforce = 'warn',
  DateTime? publishedAt,
}) {
  if (SemVer.tryParse(version) == null) throw AppcastError('--version: not X.Y.Z');
  if (build < 0) throw AppcastError('--build: negative');
  if (!UpdateChannels.all.contains(channel)) throw AppcastError('--channel: ${UpdateChannels.all.join('|')}');
  if (!UpdatePlatforms.all.contains(platform)) throw AppcastError('--platform: ${UpdatePlatforms.all.join('|')}');
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) throw AppcastError('--url: https only');
  if (minVersion != null && SemVer.tryParse(minVersion) == null) throw AppcastError('--min-version: not X.Y.Z');
  if (enforce != 'warn' && enforce != 'block') throw AppcastError('--enforce: warn|block');
  final out = <String, Object?>{
    'version': version,
    'build': build,
    'channel': channel,
    'platform': platform,
  };
  if (platform == UpdatePlatforms.web) {
    out['package'] = 'web';
    out['url'] = url;
  } else {
    if (packageFile == null || !packageFile.existsSync()) throw AppcastError('--package-file: missing');
    final lower = packageFile.path.toLowerCase();
    final String package;
    if (lower.endsWith('.zip')) {
      package = 'zip';
    } else if (lower.endsWith('.exe') && platform == UpdatePlatforms.windows) {
      package = 'exe';
    } else if (lower.endsWith('.apk') && platform == UpdatePlatforms.android) {
      package = 'apk';
    } else {
      throw AppcastError('--package-file: .zip, .exe (windows) or .apk (android)');
    }
    final d = fileDigest(packageFile);
    out['package'] = package;
    out['url'] = url;
    out['sha256'] = d.sha256;
    out['size'] = d.size;
    if (package == 'zip') {
      if (entryFile == null || !entryFile.existsSync()) throw AppcastError('--entry-file: required for a zip');
      final name = entryFile.uri.pathSegments.last;
      if (!UpdateRelease.isSafeEntryName(name, platform)) {
        throw AppcastError('--entry-file: ${platform == UpdatePlatforms.windows ? '.exe' : '.apk'} expected');
      }
      if (!zipMentions(packageFile, name)) throw AppcastError('--entry-file: $name is not in the zip');
      out['entry'] = name;
      out['entrySha256'] = fileDigest(entryFile).sha256;
    }
  }
  if (minVersion != null) out['minVersion'] = minVersion;
  out['enforce'] = enforce;
  if (notes.isNotEmpty) out['notes'] = notes;
  out['publishedAt'] = (publishedAt ?? DateTime.now()).toUtc().toIso8601String();
  return out;
}

/// [existing] (a decoded appcast or null) with [release] added; the same
/// version+build+channel+platform is replaced. Releases newest first.
Map<String, Object?> mergeAppcast(Map<String, Object?>? existing, Map<String, Object?> release) {
  final base = <String, Object?>{...?existing};
  final list = <Map<String, Object?>>[
    for (final e in (base['versions'] as List?) ?? const [])
      if (e is Map) Map<String, Object?>.from(e),
  ];
  String key(Map<String, Object?> e) =>
      '${e['version']}+${e['build']}/${e['channel'] ?? 'stable'}/${e['platform'] ?? 'windows'}';
  list.removeWhere((e) => key(e) == key(release));
  list.add(release);
  list.sort((a, b) {
    final va = SemVer.tryParse('${a['version']}'), vb = SemVer.tryParse('${b['version']}');
    final c = (va == null || vb == null) ? 0 : vb.compareTo(va);
    if (c != 0) return c;
    return ((b['build'] as int?) ?? 0).compareTo((a['build'] as int?) ?? 0);
  });
  base['versions'] = list;
  // The app parses it, so a release the app would skip is an error here.
  final parsed = UpdateManifest.parse(base);
  final ok = parsed.releases.any((r) =>
      '${r.version}' == release['version'] &&
      r.build == release['build'] &&
      r.channel == release['channel'] &&
      r.platform == release['platform']);
  if (!ok) throw AppcastError('the app would not accept this release');
  return base;
}

void main(List<String> args) {
  final opts = <String, String>{};
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (a == '-h' || a == '--help') {
      stdout.writeln(usage);
      exit(0);
    }
    if (!a.startsWith('--') || i + 1 >= args.length) {
      stderr.writeln('bad argument: $a\n$usage');
      exit(2);
    }
    opts[a.substring(2)] = args[++i];
  }
  try {
    String need(String k) => opts[k] ?? (throw AppcastError('--$k is required'));
    final notes = <String, String>{};
    if (opts['notes'] case final path?) {
      final j = jsonDecode(File(path).readAsStringSync());
      if (j is! Map) throw AppcastError('--notes: a JSON object');
      for (final e in j.entries) {
        if (e.value is String) notes['${e.key}'] = e.value as String;
      }
    }
    for (final lang in const ['ru', 'uz', 'ky', 'en']) {
      if (opts['notes-$lang'] case final t?) notes[lang] = t;
    }
    final release = buildRelease(
      version: need('version'),
      build: int.tryParse(need('build')) ?? (throw AppcastError('--build: a number')),
      channel: need('channel'),
      platform: need('platform'),
      url: need('url'),
      packageFile: opts['package-file'] == null ? null : File(opts['package-file']!),
      entryFile: opts['entry-file'] == null ? null : File(opts['entry-file']!),
      notes: notes,
      minVersion: opts['min-version'],
      enforce: opts['enforce'] ?? 'warn',
      publishedAt: opts['published-at'] == null ? null : DateTime.parse(opts['published-at']!),
    );
    final file = File(need('appcast'));
    final existing = file.existsSync() ? jsonDecode(file.readAsStringSync()) as Map<String, Object?> : null;
    final merged = mergeAppcast(existing, release);
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(merged)}\n');
    stdout.writeln('appcast: ${file.path}: ${release['version']}+${release['build']} '
        '${release['channel']}/${release['platform']} (${(merged['versions'] as List).length} release(s))');
  } on AppcastError catch (e) {
    stderr.writeln('make_appcast: $e');
    exit(2);
  } on FormatException catch (e) {
    stderr.writeln('make_appcast: ${e.message}');
    exit(2);
  }
}
