// Loads the Dream UI fonts into the test engine (UI §12.6), the same way as
// loadUxFonts in test/ux/harness.dart. Without it every glyph renders as the
// Ahem box and goldens are useless.
//
// Families loaded:
// - 'Onest' and 'IBMPlexMono' (DdTokens.fontSans / DdTokens.fontMono): from
//   assets/fonts/Onest-*.ttf and assets/fonts/IBMPlexMono-*.ttf when those
//   files are bundled. Until then (owner consent for the fonts is pending)
//   the Roboto / RobotoMono TTFs are registered UNDER the names 'Onest' and
//   'IBMPlexMono' as stand-ins, so goldens render with real glyphs. When the
//   real TTFs land, goldens must be regenerated (--update-goldens).
// - 'Roboto' and 'RobotoMono' (the temporary fontFamilyFallback and the old
//   AppFonts), plus 'MaterialIcons' from $FLUTTER_ROOT.
import 'dart:io';

import 'package:flutter/services.dart';

bool _loaded = false;

/// True when the real Onest TTFs were found and loaded (not the stand-ins).
bool ddRealFontsLoaded = false;

const _roboto = ['assets/fonts/Roboto-Regular.ttf', 'assets/fonts/Roboto-Bold.ttf'];
const _robotoMono = ['assets/fonts/RobotoMono-Regular.ttf', 'assets/fonts/RobotoMono-Bold.ttf'];

/// Idempotent; call from `setUpAll(loadDdFonts)` or `tester.runAsync(loadDdFonts)`.
Future<void> loadDdFonts() async {
  if (_loaded) return;
  final onest = _bundled('Onest');
  final plexMono = _bundled('IBMPlexMono');
  ddRealFontsLoaded = onest.isNotEmpty;
  await _load('Onest', onest.isNotEmpty ? onest : _roboto);
  await _load('IBMPlexMono', plexMono.isNotEmpty ? plexMono : _robotoMono);
  await _load('Roboto', _roboto);
  await _load('RobotoMono', _robotoMono);
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? r'C:\dev\flutter';
  await _load('MaterialIcons',
      ['$flutterRoot/bin/cache/artifacts/material_fonts/materialicons-regular.otf']);
  _loaded = true;
}

/// TTF/OTF files in assets/fonts whose name starts with `<family>-`.
List<String> _bundled(String family) {
  final dir = Directory('assets/fonts');
  if (!dir.existsSync()) return const [];
  final files = dir
      .listSync()
      .whereType<File>()
      .map((f) => f.path.replaceAll(r'\', '/'))
      .where((p) {
        final name = p.split('/').last;
        return name.startsWith('$family-') && (name.endsWith('.ttf') || name.endsWith('.otf'));
      })
      .toList()
    ..sort();
  return files;
}

Future<void> _load(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    final bytes = File(f).readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}
