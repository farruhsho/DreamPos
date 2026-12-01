// Builds the browser version of DreamPOS into build/web (docs/WEB.md).
//
//   dart run tool/build_web.dart [--env config/env.prod.json] [--base-href /app/] [--skip-flutter]
//
// Steps:
//   1. compile the drift worker (tool/web/drift_worker.dart -> web/drift_worker.js);
//   2. flutter build web --release --base-href /app/ --no-web-resources-cdn
//      --pwa-strategy none --dart-define-from-file=<env>;
//   3. copy the OCR language data (android/app/src/main/assets/tessdata) into
//      build/web/tessdata (not duplicated in git);
//   4. drop the empty service worker (web/flutter_bootstrap.js never registers one);
//   5. check that every file the app loads is present and report every CDN
//      address left in the output (plugin code paths the app never calls).
//
// Run it from Git Bash, PowerShell or cmd: the arguments are passed to
// flutter by this program, so Git Bash cannot rewrite `/app/` into a path.
import 'dart:io';

const _required = [
  'index.html',
  'flutter_bootstrap.js',
  'main.dart.js',
  'manifest.json',
  'version.json',
  'sqlite3.wasm',
  'drift_worker.js',
  'canvaskit/canvaskit.js',
  'canvaskit/canvaskit.wasm',
  'vendor/tesseract/6.0.1/tesseract.min.js',
  'vendor/tesseract/6.0.1/worker.min.js',
  'vendor/tesseract-core/6.0.0/tesseract-core-lstm.wasm.js',
  'vendor/tesseract-core/6.0.0/tesseract-core-simd-lstm.wasm.js',
  'tessdata/rus.traineddata',
  'tessdata/eng.traineddata',
  'tessdata/uzb.traineddata',
  'tessdata/uzb_cyrl.traineddata',
];

/// Files that start the app: a CDN address here would be loaded on every start.
const _mustBeClean = ['index.html', 'flutter_bootstrap.js', 'drift_worker.js'];

final _cdn = RegExp(r'(cdn\.jsdelivr\.net|unpkg\.com|gstatic\.com|fonts\.googleapis\.com|cdnjs\.cloudflare\.com)');

Future<void> main(List<String> args) async {
  String opt(String name, String def) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : def;
  }

  final env = opt('--env', 'config/env.prod.json');
  final baseHref = opt('--base-href', '/app/');
  final skipFlutter = args.contains('--skip-flutter');
  if (!baseHref.startsWith('/') || !baseHref.endsWith('/')) _fail('--base-href must start and end with "/": $baseHref');
  if (!File(env).existsSync()) _fail('no $env (copy config/env.example.json and fill it in; it is gitignored)');

  _step('1/5 drift worker');
  await _run('dart', ['compile', 'js', '-O4', 'tool/web/drift_worker.dart', '-o', 'web/drift_worker.js']);
  for (final extra in ['web/drift_worker.js.deps', 'web/drift_worker.js.map']) {
    final f = File(extra);
    if (f.existsSync()) f.deleteSync();
  }

  if (!skipFlutter) {
    _step('2/5 flutter build web');
    await _run('flutter', [
      'build',
      'web',
      '--release',
      '--base-href',
      baseHref,
      '--no-web-resources-cdn',
      '--pwa-strategy',
      'none',
      '--dart-define-from-file=$env',
    ]);
  }

  final out = Directory('build/web');
  if (!out.existsSync()) _fail('build/web is missing');

  _step('3/5 OCR language data');
  final tessIn = Directory('android/app/src/main/assets/tessdata');
  final tessOut = Directory('build/web/tessdata')..createSync(recursive: true);
  for (final f in tessIn.listSync().whereType<File>().where((f) => f.path.endsWith('.traineddata'))) {
    f.copySync('${tessOut.path}/${f.uri.pathSegments.last}');
  }

  _step('4/5 service worker');
  final sw = File('build/web/flutter_service_worker.js');
  if (sw.existsSync()) sw.deleteSync();

  _step('5/5 checks');
  final missing = [for (final r in _required) if (!File('build/web/$r').existsSync()) r];
  if (missing.isNotEmpty) _fail('missing in build/web: ${missing.join(', ')}');
  final base = File('build/web/index.html').readAsStringSync();
  if (!base.contains('<base href="$baseHref">')) _fail('index.html has no <base href="$baseHref">');

  final report = <String, int>{};
  for (final f in out.listSync(recursive: true).whereType<File>()) {
    final rel = f.path.substring(out.path.length + 1).replaceAll(r'\', '/');
    if (!(rel.endsWith('.js') || rel.endsWith('.html') || rel.endsWith('.json'))) continue;
    final n = _cdn.allMatches(f.readAsStringSync()).length;
    if (n > 0) report[rel] = n;
  }
  // flutter.js (inlined in flutter_bootstrap.js) keeps its default CanvasKit
  // address, unused because the build config says useLocalCanvasKit and
  // web/flutter_bootstrap.js sets canvasKitBaseUrl.
  final boot = File('build/web/flutter_bootstrap.js').readAsStringSync();
  if (!boot.contains('"useLocalCanvasKit":true')) _fail('flutter_bootstrap.js does not use the local CanvasKit');
  final bootCdn = _cdn.allMatches(boot.replaceAll('https://www.gstatic.com/flutter-canvaskit', '')).length;
  for (final c in _mustBeClean) {
    final n = c == 'flutter_bootstrap.js' ? bootCdn : report[c] ?? 0;
    if (n > 0) _fail('$c refers to a CDN ($n time(s))');
  }
  stdout.writeln('CDN addresses left in the output (code paths the app never calls, docs/WEB.md):');
  if (report.isEmpty) stdout.writeln('  none');
  for (final e in report.entries) {
    stdout.writeln('  ${e.key}: ${e.value}');
  }

  var total = 0;
  for (final f in out.listSync(recursive: true).whereType<File>()) {
    total += f.lengthSync();
  }
  final main = File('build/web/main.dart.js').lengthSync();
  stdout.writeln('build/web: ${(total / 1048576).toStringAsFixed(1)} MB in total, '
      'main.dart.js ${(main / 1048576).toStringAsFixed(1)} MB');
  stdout.writeln('OK: build/web is ready for /app/ (hosting rules: firebase/hosting_web.json)');
}

void _step(String s) => stdout.writeln('== $s');

Never _fail(String message) {
  stderr.writeln('build_web: $message');
  exit(1);
}

Future<void> _run(String exe, List<String> args) async {
  final p = await Process.start(exe, args, runInShell: Platform.isWindows, mode: ProcessStartMode.inheritStdio);
  final code = await p.exitCode;
  if (code != 0) _fail('$exe ${args.join(' ')} exited with $code');
}
