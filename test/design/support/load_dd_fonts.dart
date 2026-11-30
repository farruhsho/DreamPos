// Loads the Dream UI fonts into the test engine (UI §12.6), the same way as
// loadUxFonts in test/ux/harness.dart. Without it every glyph renders as the
// Ahem box and goldens are useless.
//
// Families loaded:
// - 'Onest' and 'IBMPlexMono' (DdTokens.fontSans / DdTokens.fontMono): from
//   assets/fonts/Onest-*.ttf and assets/fonts/IBMPlexMono-*.ttf (D-028,
//   bundled since 2026-11-30; provenance in tool/fonts/README.md).
// - 'Roboto' and 'RobotoMono' (old AppFonts, still used by PDF/raster until
//   UI §13.4 step 5), plus 'MaterialIcons' from $FLUTTER_ROOT.
import 'dart:io';

import 'package:flutter/services.dart';

bool _loaded = false;

const _roboto = ['assets/fonts/Roboto-Regular.ttf', 'assets/fonts/Roboto-Bold.ttf'];
const _robotoMono = ['assets/fonts/RobotoMono-Regular.ttf', 'assets/fonts/RobotoMono-Bold.ttf'];

/// Idempotent; call from `setUpAll(loadDdFonts)` or `tester.runAsync(loadDdFonts)`.
Future<void> loadDdFonts() async {
  if (_loaded) return;
  final onest = _bundled('Onest');
  final plexMono = _bundled('IBMPlexMono');
  if (onest.isEmpty || plexMono.isEmpty) {
    throw StateError('Dream UI fonts missing in assets/fonts (see tool/fonts/README.md)');
  }
  await _load('Onest', onest);
  await _load('IBMPlexMono', plexMono);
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
