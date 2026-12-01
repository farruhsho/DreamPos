// Android build configuration (docs/MOBILE.md, plan_final §2): the release
// manifest has network and camera access, the camera is optional, the
// FileProvider is private and limited to cache/invoices/ and cache/updates/
// (in-app update, platform-plus R2), and
// the launcher icon is the brand mark.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  final manifest = _read('android/app/src/main/AndroidManifest.xml');

  test('release manifest: INTERNET and CAMERA, camera not required', () {
    expect(manifest, contains('android:name="android.permission.INTERNET"'));
    expect(manifest, contains('android:name="android.permission.CAMERA"'));
    expect(
      RegExp(r'<uses-feature\s+android:name="android.hardware.camera"\s+android:required="false"').hasMatch(manifest),
      isTrue,
    );
    expect(manifest, contains('android:label="DreamPOS"'));
  });

  test('FileProvider is not exported and only shares cache/invoices/ and cache/updates/', () {
    final provider = RegExp(r'<provider[\s\S]*?</provider>').firstMatch(manifest)?.group(0);
    expect(provider, isNotNull);
    expect(provider, contains('androidx.core.content.FileProvider'));
    expect(provider, contains('android:exported="false"'));
    final paths = _read('android/app/src/main/res/xml/file_paths.xml');
    final roots = RegExp(r'<(\w+-path)\s').allMatches(paths).map((m) => m.group(1)).toList();
    expect(roots, ['cache-path', 'cache-path']);
    final shared = RegExp(r'path="([^"]*)"').allMatches(paths).map((m) => m.group(1)).toList();
    expect(shared, ['invoices/', 'updates/'], reason: 'R2: the package installer reads verified APKs only');
  });

  test('in-app update (R2): REQUEST_INSTALL_PACKAGES', () {
    expect(manifest, contains('android:name="android.permission.REQUEST_INSTALL_PACKAGES"'));
  });

  test('adaptive launcher icon and release build settings', () {
    final adaptive = _read('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml');
    expect(adaptive, contains('@mipmap/ic_launcher_foreground'));
    expect(adaptive, contains('@mipmap/ic_launcher_monochrome'));
    for (final d in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      for (final f in ['ic_launcher', 'ic_launcher_foreground', 'ic_launcher_monochrome']) {
        expect(File('android/app/src/main/res/mipmap-$d/$f.png').existsSync(), isTrue, reason: '$d/$f');
      }
    }
    final gradle = _read('android/app/build.gradle.kts');
    expect(gradle, contains('РВ-10'), reason: 'debug signing is temporary (owner decision РВ-10)');
    expect(gradle, contains('proguard-rules.pro'));
    final root = _read('android/build.gradle.kts');
    expect(root, contains('includeGroup("cz.adaptech.tesseract4android")'), reason: 'jitpack scoped to one group');
  });

  test('scanner and OCR packages are pinned exactly', () {
    final pubspec = _read('pubspec.yaml');
    expect(RegExp(r'^\s+mobile_scanner: \d+\.\d+\.\d+$', multiLine: true).hasMatch(pubspec), isTrue);
    expect(RegExp(r'^\s+tesseract_ocr: \d+\.\d+\.\d+$', multiLine: true).hasMatch(pubspec), isTrue);
  });

  test('tessdata_fast files are bundled with the sizes recorded in docs/MOBILE.md', () {
    const sizes = {
      'rus.traineddata': 3861738,
      'eng.traineddata': 4113088,
      'uzb.traineddata': 6470703,
      'uzb_cyrl.traineddata': 1563501,
    };
    final docs = _read('docs/MOBILE.md');
    for (final e in sizes.entries) {
      final f = File('android/app/src/main/assets/tessdata/${e.key}');
      expect(f.existsSync(), isTrue, reason: e.key);
      expect(f.lengthSync(), e.value, reason: e.key);
      expect(docs, contains(e.key));
    }
    expect(File('android/app/src/main/assets/tessdata/LICENSE.tessdata_fast').existsSync(), isTrue);
    // Kept uncompressed in the APK (copied out on first use).
    expect(_read('android/app/build.gradle.kts'), contains('noCompress += "traineddata"'));
  });
}
