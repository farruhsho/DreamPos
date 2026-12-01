// SA ПР‑130/131: appcast parsing, SemVer, channel choice, «update required».
import 'package:dreampos/modules/m22_data/domain/update_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

final _sha = 'ab' * 32;

Map<String, Object?> _rel(String v, {int build = 1, String channel = 'stable', String? url, String? sha, int size = 100, String? min}) => {
      'version': v,
      'build': build,
      'channel': channel,
      'url': url ?? 'https://updates.example.test/DreamPOS-$v.exe',
      'sha256': sha ?? _sha,
      'size': size,
      'minVersion': ?min,
      'notes': {'ru': 'Исправления $v', 'en': 'Fixes $v'},
      'publishedAt': '2026-11-27T10:00:00Z',
    };

void main() {
  group('SemVer', () {
    test('parse and compare', () {
      expect(SemVer.parse('1.4.2'), const SemVer(1, 4, 2));
      expect(SemVer.parse('v1.10.0') > SemVer.parse('1.9.9'), isTrue);
      expect(SemVer.parse('2.0.0') > SemVer.parse('1.99.99'), isTrue);
      expect(SemVer.parse('1.5.0') > SemVer.parse('1.5.0-beta.2'), isTrue);
      expect(SemVer.parse('1.5.0-beta.10') > SemVer.parse('1.5.0-beta.2'), isTrue);
      expect(SemVer.parse('1.5.0-beta') < SemVer.parse('1.5.0-rc'), isTrue);
      expect(SemVer.parse('1.5.0+77') == SemVer.parse('1.5.0'), isTrue);
      expect(SemVer.parse('1.5.0').toString(), '1.5.0');
      for (final bad in ['', '1.5', '1.5.x', 'latest', '1.5.0.1', '-1.0.0']) {
        expect(SemVer.tryParse(bad), isNull, reason: bad);
      }
    });
  });

  group('UpdateManifest.parse', () {
    test('valid entries, newest first; notes and dates', () {
      final m = UpdateManifest.parse({
        'versions': [_rel('1.4.2'), _rel('1.5.0', build: 150), _rel('1.5.0', build: 151)],
      });
      expect([for (final r in m.releases) '${r.version}+${r.build}'], ['1.5.0+151', '1.5.0+150', '1.4.2+1']);
      final r = m.releases.first;
      expect(r.url.scheme, 'https');
      expect(r.notesIn('uz'), 'Исправления 1.5.0', reason: 'falls back to ru');
      expect(r.notesIn('en'), 'Fixes 1.5.0');
      expect(r.publishedAt, DateTime.utc(2026, 11, 27, 10));
    });

    test('tolerant: invalid entries are skipped', () {
      final m = UpdateManifest.parse({
        'versions': [
          _rel('1.5.0', url: 'http://updates.example.test/x.exe'), // not https
          _rel('1.5.1', sha: 'abc'), // bad checksum
          _rel('1.5.2', size: 0),
          _rel('1.5.3', channel: 'nightly'),
          {..._rel('1.5.4'), 'build': '7'},
          _rel('one.two'),
          'junk',
          _rel('1.5.5', min: 'soon'),
          {..._rel('1.6.0'), 'min_version': '1.2.0', 'published_at': '2026-12-01T00:00:00Z'},
        ],
      });
      expect(m.releases.map((r) => '${r.version}'), ['1.6.0']);
      expect(m.releases.single.minVersion, SemVer.parse('1.2.0'));
      expect(m.releases.single.sha256, _sha);
    });

    test('a document that is not a manifest is refused', () {
      for (final bad in <Object?>[null, 'x', [], {'versions': 'x'}, {'nope': []}, {'versions': [], 'minVersion': 'x'}]) {
        expect(() => UpdateManifest.parse(bad), throwsFormatException, reason: '$bad');
      }
    });
  });

  group('pickUpdate and isUpdateRequired', () {
    final m = UpdateManifest.parse({
      'versions': [
        _rel('1.4.2', build: 142),
        _rel('1.5.0', build: 150, min: '1.3.0'),
        _rel('1.6.0-beta.1', build: 160, channel: 'beta', min: '1.4.0'),
        _rel('1.7.0', build: 170, channel: 'pilot'),
      ],
    });

    test('channel visibility', () {
      expect(pickUpdate(m, current: SemVer.parse('1.4.2'), build: 142, channel: 'stable')?.version, SemVer.parse('1.5.0'));
      expect(pickUpdate(m, current: SemVer.parse('1.4.2'), build: 142, channel: 'beta')?.version,
          SemVer.parse('1.6.0-beta.1'));
      expect(pickUpdate(m, current: SemVer.parse('1.4.2'), build: 142, channel: 'pilot')?.version, SemVer.parse('1.7.0'));
      expect(pickUpdate(m, current: SemVer.parse('1.4.2'), build: 142, channel: 'unknown')?.version,
          SemVer.parse('1.5.0'));
    });

    test('up to date, same version with a newer build, newer local build', () {
      expect(pickUpdate(m, current: SemVer.parse('1.5.0'), build: 150, channel: 'stable'), isNull);
      expect(pickUpdate(m, current: SemVer.parse('1.5.0'), build: 149, channel: 'stable')?.build, 150);
      expect(pickUpdate(m, current: SemVer.parse('9.0.0'), build: 1, channel: 'pilot'), isNull);
    });

    test('minimum version per channel and manifest-wide', () {
      expect(m.minVersionFor('stable'), SemVer.parse('1.3.0'));
      expect(m.minVersionFor('beta'), SemVer.parse('1.4.0'));
      expect(isUpdateRequired(m.minVersionFor('stable'), SemVer.parse('1.2.9')), isTrue);
      expect(isUpdateRequired(m.minVersionFor('stable'), SemVer.parse('1.3.0')), isFalse);
      expect(isUpdateRequired(null, SemVer.parse('0.0.1')), isFalse);
      final wide = UpdateManifest.parse({'minVersion': '2.0.0', 'versions': []});
      expect(wide.minVersionFor('stable'), SemVer.parse('2.0.0'));
      expect(isUpdateRequired(wide.minVersionFor('stable'), SemVer.parse('1.9.0')), isTrue);
    });
  });
}
