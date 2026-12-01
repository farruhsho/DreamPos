// tool/make_appcast.dart (platform-plus R2): a release entry from the built
// packages (zip size and SHA‑256, the installer inside it as `entry` +
// `entrySha256`), merged into an existing appcast (same version, build,
// channel and platform replaced; the rest kept), and accepted by the app's
// own parser; bad input is refused.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dreampos/modules/m22_data/domain/update_manifest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../tool/make_appcast.dart';

void main() {
  late Directory tmp;
  late File zip;
  late File exe;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('dreampos_appcast');
    exe = File(p.join(tmp.path, 'DreamPOS-setup-1.1.0.exe'))..writeAsBytesSync(utf8.encode('MZ setup ' * 100));
    // Not a real zip; only its directory listing (file names) matters here.
    zip = File(p.join(tmp.path, 'DreamPOS-setup-x64.zip'))
      ..writeAsBytesSync([...utf8.encode('PK\u0003\u0004'), ...utf8.encode('DreamPOS-setup-1.1.0.exe'), 1, 2, 3]);
  });
  tearDown(() => tmp.delete(recursive: true));

  const url = 'https://dreampos-37b53.web.app/download/DreamPOS-setup-x64.zip';

  test('zip release: package checksum, entry checksum, notes; the app parses it', () {
    final r = buildRelease(
      version: '1.1.0',
      build: 2,
      channel: 'test',
      platform: 'windows',
      url: url,
      packageFile: zip,
      entryFile: exe,
      notes: const {'ru': 'Штрихкоды', 'en': 'Barcodes'},
      minVersion: '1.0.0',
      publishedAt: DateTime.utc(2026, 12, 1),
    );
    expect(r['package'], 'zip');
    expect(r['sha256'], sha256.convert(zip.readAsBytesSync()).toString());
    expect(r['size'], zip.lengthSync());
    expect(r['entry'], 'DreamPOS-setup-1.1.0.exe');
    expect(r['entrySha256'], sha256.convert(exe.readAsBytesSync()).toString());
    expect(r['enforce'], 'warn');
    expect(r['publishedAt'], '2026-12-01T00:00:00.000Z');

    final cast = mergeAppcast(null, r);
    final m = UpdateManifest.parse(jsonDecode(jsonEncode(cast)));
    final rel = m.releases.single;
    expect((rel.platform, rel.package, rel.channel, rel.entry), ('windows', UpdatePackage.zip, 'test', 'DreamPOS-setup-1.1.0.exe'));
    expect(rel.notesIn('uz'), 'Штрихкоды');
  });

  test('merge: replaces the same release, keeps others (other channel, platform, old v1 entry), newest first', () {
    final old = <String, Object?>{
      'minVersion': '1.0.0',
      'versions': [
        {
          'version': '1.0.5',
          'build': 1,
          'channel': 'pilot',
          'url': 'https://u.example.test/old.exe',
          'sha256': 'c' * 64,
          'size': 5,
        },
      ],
    };
    Map<String, Object?> rel(String channel, {String platform = 'windows', String enforce = 'warn'}) => buildRelease(
          version: '1.1.0',
          build: 2,
          channel: channel,
          platform: platform,
          url: platform == 'web' ? 'https://dreampos-37b53.web.app/app/' : url,
          packageFile: platform == 'web' ? null : zip,
          entryFile: platform == 'web' ? null : exe,
          enforce: enforce,
        );
    var cast = mergeAppcast(old, rel('test'));
    cast = mergeAppcast(cast, rel('pilot'));
    cast = mergeAppcast(cast, rel('pilot', platform: 'web'));
    cast = mergeAppcast(cast, rel('test', enforce: 'block'));
    final list = cast['versions']! as List;
    expect(list, hasLength(4));
    expect(cast['minVersion'], '1.0.0');
    expect((list.last as Map)['version'], '1.0.5');
    final tests = list.where((e) => (e as Map)['channel'] == 'test').toList();
    expect(list.where((e) => (e as Map)['platform'] == 'web'), hasLength(1));
    expect(tests.single, containsPair('enforce', 'block'));
    final m = UpdateManifest.parse(cast);
    expect(m.releases, hasLength(4));
  });

  test('bad input is refused', () {
    Map<String, Object?> build({
      String version = '1.1.0',
      String channel = 'pilot',
      String platform = 'windows',
      String url = url,
      File? package,
      File? entry,
      String enforce = 'warn',
      String? min,
    }) =>
        buildRelease(
          version: version,
          build: 2,
          channel: channel,
          platform: platform,
          url: url,
          packageFile: package ?? zip,
          entryFile: entry ?? exe,
          enforce: enforce,
          minVersion: min,
        );
    expect(() => build(version: '1.1'), throwsA(isA<AppcastError>()));
    expect(() => build(channel: 'nightly'), throwsA(isA<AppcastError>()));
    expect(() => build(platform: 'ios'), throwsA(isA<AppcastError>()));
    expect(() => build(url: 'http://dreampos-37b53.web.app/x.zip'), throwsA(isA<AppcastError>()));
    expect(() => build(enforce: 'maybe'), throwsA(isA<AppcastError>()));
    expect(() => build(min: 'one'), throwsA(isA<AppcastError>()));
    expect(() => build(package: File(p.join(tmp.path, 'missing.zip'))), throwsA(isA<AppcastError>()));
    final other = File(p.join(tmp.path, 'Other-setup.exe'))..writeAsStringSync('x');
    expect(() => build(entry: other), throwsA(isA<AppcastError>().having((e) => e.message, 'message', contains('not in the zip'))));
    final apk = File(p.join(tmp.path, 'DreamPOS-sklad.apk'))..writeAsStringSync('x');
    expect(() => build(entry: apk), throwsA(isA<AppcastError>()), reason: 'a Windows zip carries an .exe');
    expect(() => build(platform: 'android', package: exe), throwsA(isA<AppcastError>()));
  });
}
