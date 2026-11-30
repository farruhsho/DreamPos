// Design lint with a ratchet (UI §12.7, ПР‑UI‑15; impl.md §6).
//
// Walks lib/**/*.dart (except lib/core/design/**, *.g.dart, *_pdf.dart,
// lib/core/printing/**, lib/core/hardware/pdf_fonts.dart, the receipt and gift receipt
// renderers in lib/modules/, price_labels.dart) and counts direct design values
// that should come from Dream UI tokens. Per-rule baselines and per-line
// exceptions live in tool/design_allow.txt (format at the top of that file).
//
// - an enforced rule fails when its count grows above the baseline;
// - when a count drops the test passes and prints a hint to lower the
//   baseline, so the ratchet only moves down;
// - tracked rules (AppColors, Icons) are counted and printed, never fail.
//
//   flutter test test/design/design_lint_test.dart
//   DESIGN_LINT_VERBOSE=1 flutter test test/design/design_lint_test.dart   # per-file counts
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const allowPath = 'tool/design_allow.txt';

class LintRule {
  const LintRule(this.id, this.pattern, this.description);
  final String id;
  final String pattern;
  final String description;
  RegExp get regex => RegExp(pattern);
}

/// impl.md §6. Order is the report order.
const lintRules = [
  LintRule('raw-color', r'Color\(0x[0-9A-Fa-f]+\)', 'raw colour literal; use DdColors'),
  LintRule('material-colors', r'\bColors\.(?!transparent\b)\w+',
      'Material palette colour; use DdColors (Colors.transparent is allowed)'),
  LintRule('app-colors', r'\bAppColors\.', 'old AppColors token; migrate to DdColors'),
  LintRule('alpha', r'\.withValues\(alpha:', 'ad-hoc alpha; use a *Subtle/*Border token'),
  LintRule('font-size', r'fontSize:\s*[0-9]', 'font size literal; use a DdType style'),
  LintRule('radius', r'BorderRadius\.circular\(\s*[0-9]', 'radius literal; use DdRadius'),
  LintRule('weight', r'FontWeight\.(w700|w800|w900|bold)',
      'weight above 600; 700 only in DdType.posTotal'),
  LintRule('icons', r'\bIcons\.\w+', 'Material icon; migrate to the Dream UI icon set'),
  LintRule('from-seed', r'fromSeed\(', 'ColorScheme.fromSeed; use ddTheme'),
];

class Baseline {
  Baseline(this.count, {required this.enforced});
  final int count;
  final bool enforced;
}

class AllowEntry {
  AllowEntry(this.path, this.pattern, this.reason);

  /// Repo-relative file, or a folder ending with '/'.
  final String path;

  /// Literal substring of the source line.
  final String pattern;
  final String reason;

  bool covers(String file, String line) =>
      (path.endsWith('/') ? file.startsWith(path) : file == path) && line.contains(pattern);
}

class AllowFile {
  AllowFile(this.baselines, this.entries, this.errors);
  final Map<String, Baseline> baselines;
  final List<AllowEntry> entries;
  final List<String> errors;
}

final _baselineLine = RegExp(r'^baseline\s+([a-z0-9-]+)\s+(\d+)(\s+tracked)?\s*(#.*)?$');
final _entryLine = RegExp(r'^([^:\s][^:]*):\s+(.+?)\s+(?:—|--)\s+(.+)$');

AllowFile parseAllowFile(String text) {
  final baselines = <String, Baseline>{};
  final entries = <AllowEntry>[];
  final errors = <String>[];
  final lines = text.split(RegExp(r'\r?\n'));
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final b = _baselineLine.firstMatch(line);
    if (b != null) {
      baselines[b[1]!] = Baseline(int.parse(b[2]!), enforced: b[3] == null);
      continue;
    }
    final e = _entryLine.firstMatch(line);
    if (e != null) {
      entries.add(AllowEntry(e[1]!.trim(), e[2]!, e[3]!));
      continue;
    }
    errors.add('$allowPath:${i + 1}: cannot parse "$line"');
  }
  return AllowFile(baselines, entries, errors);
}

/// Print renderers (ESC/POS, receipt PDFs) are not Dream UI and are not scanned.
const _printRenderers = [
  'lib/core/printing/',
  'lib/core/hardware/pdf_fonts.dart',
  'lib/modules/m08_pos/application/receipt.dart',
  'lib/modules/m11_marketing/application/gift_receipt.dart',
];

bool isScanned(String rel) {
  if (!rel.startsWith('lib/') || !rel.endsWith('.dart')) return false;
  if (rel.startsWith('lib/core/design/') || _printRenderers.any(rel.startsWith)) return false;
  final name = rel.split('/').last;
  return !name.endsWith('.g.dart') && !name.endsWith('_pdf.dart') && name != 'price_labels.dart';
}

/// Drops comment lines and a trailing `// ...` comment (outside strings), so
/// docs and commented-out code are not counted.
String stripComment(String line) {
  final t = line.trimLeft();
  if (t.startsWith('//') || t.startsWith('*') || t.startsWith('/*')) return '';
  String? quote;
  for (var i = 0; i < line.length - 1; i++) {
    final c = line[i];
    if (quote != null) {
      if (c == r'\') {
        i++;
      } else if (c == quote) {
        quote = null;
      }
    } else if (c == "'" || c == '"') {
      quote = c;
    } else if (c == '/' && line[i + 1] == '/') {
      return line.substring(0, i);
    }
  }
  return line;
}

/// rule id -> file -> count.
Map<String, Map<String, int>> scanLib(String root, List<AllowEntry> allow) {
  final result = {for (final r in lintRules) r.id: <String, int>{}};
  final regexes = {for (final r in lintRules) r.id: r.regex};
  final files = Directory('$root/lib')
      .listSync(recursive: true)
      .whereType<File>()
      .map((f) => (f, f.path.substring(root.length + 1).replaceAll(r'\', '/')))
      .where((e) => isScanned(e.$2))
      .toList()
    ..sort((a, b) => a.$2.compareTo(b.$2));
  for (final (file, rel) in files) {
    for (final raw in file.readAsLinesSync()) {
      final line = stripComment(raw);
      if (line.trim().isEmpty) continue;
      if (allow.any((a) => a.covers(rel, raw))) continue;
      for (final r in lintRules) {
        final n = regexes[r.id]!.allMatches(line).length;
        if (n > 0) result[r.id]![rel] = (result[r.id]![rel] ?? 0) + n;
      }
    }
  }
  return result;
}

int total(Map<String, int> perFile) => perFile.values.fold(0, (a, b) => a + b);

String topFiles(Map<String, int> perFile, [int n = 10]) {
  final sorted = perFile.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  return sorted.take(n).map((e) => '    ${e.value.toString().padLeft(4)}  ${e.key}').join('\n');
}

void main() {
  final root = Directory.current.path;
  final allow = parseAllowFile(File('$root/$allowPath').readAsStringSync());
  final counts = scanLib(root, allow.entries);
  final verbose = Platform.environment['DESIGN_LINT_VERBOSE'] == '1';

  test('tool/design_allow.txt parses and has a baseline for every rule', () {
    expect(allow.errors, isEmpty, reason: allow.errors.join('\n'));
    final missing = [
      for (final r in lintRules)
        if (!allow.baselines.containsKey(r.id)) 'baseline ${r.id} ${total(counts[r.id]!)}',
    ];
    expect(missing, isEmpty, reason: 'add to $allowPath:\n${missing.join('\n')}');
    final unknown = allow.baselines.keys.where((k) => !lintRules.any((r) => r.id == k));
    expect(unknown, isEmpty, reason: 'unknown rules in $allowPath');
  });

  test('exceptions in tool/design_allow.txt point at existing paths', () {
    final stale = [
      for (final e in allow.entries)
        if (e.path.endsWith('/')
            ? !Directory('$root/${e.path}').existsSync()
            : !File('$root/${e.path}').existsSync())
          '${e.path}: ${e.pattern}',
    ];
    expect(stale, isEmpty, reason: 'remove stale entries:\n${stale.join('\n')}');
  });

  for (final rule in lintRules) {
    test('design lint: ${rule.id} does not grow', () {
      final perFile = counts[rule.id]!;
      final now = total(perFile);
      final base = allow.baselines[rule.id];
      if (base == null) return; // reported by the parse test
      final label = base.enforced ? '' : ' (tracked, not enforced yet)';
      if (verbose) {
        // ignore: avoid_print
        print('design lint ${rule.id}: $now / baseline ${base.count}$label\n'
            '${topFiles(perFile, 1000)}');
      }
      if (now < base.count) {
        // ignore: avoid_print
        print('design lint ${rule.id}: $now < baseline ${base.count}$label. Lower it in '
            '$allowPath: "baseline ${rule.id} $now${base.enforced ? '' : ' tracked'}"');
      }
      if (!base.enforced) {
        if (now > base.count) {
          // ignore: avoid_print
          print('design lint ${rule.id}: $now > baseline ${base.count}$label');
        }
        return;
      }
      expect(now, lessThanOrEqualTo(base.count),
          reason: '${rule.id} (${rule.description}) grew: $now > baseline ${base.count}.\n'
              'Use Dream UI tokens/components instead (UI §12.7), or add a justified\n'
              '"path: pattern — reason" exception to $allowPath. Top files:\n'
              '${topFiles(perFile)}');
    });
  }

  group('scanner', () {
    test('scope excludes the design system, generated and print files', () {
      expect(isScanned('lib/features/pos/pos_screen.dart'), isTrue);
      expect(isScanned('lib/core/theme.dart'), isTrue);
      expect(isScanned('lib/core/design/tokens/dd_motion.dart'), isFalse);
      expect(isScanned('lib/core/db/database.g.dart'), isFalse);
      expect(isScanned('lib/features/x/receipt_pdf.dart'), isFalse);
      expect(isScanned('lib/core/printing/escpos.dart'), isFalse);
      expect(isScanned('lib/core/hardware/pdf_fonts.dart'), isFalse);
      expect(isScanned('lib/core/hardware/scale_panel.dart'), isTrue);
      expect(isScanned('lib/features/catalog/price_labels.dart'), isFalse);
      expect(isScanned('lib/modules/m11_marketing/application/gift_receipt.dart'), isFalse);
      expect(isScanned('lib/modules/m09_returns/application/return_slip.dart'), isTrue);
    });

    test('regexes', () {
      bool hit(String id, String s) => lintRules.firstWhere((r) => r.id == id).regex.hasMatch(s);
      expect(hit('raw-color', 'Color(0xFF112233)'), isTrue);
      expect(hit('material-colors', 'Colors.white'), isTrue);
      expect(hit('material-colors', 'Colors.transparent'), isFalse);
      expect(hit('material-colors', 'AppColors.primary'), isFalse);
      expect(hit('app-colors', 'AppColors.primary'), isTrue);
      expect(hit('alpha', 'c.withValues(alpha: .5)'), isTrue);
      expect(hit('font-size', 'fontSize: 13'), isTrue);
      expect(hit('font-size', 'fontSize: size'), isFalse);
      expect(hit('radius', 'BorderRadius.circular( 8)'), isTrue);
      expect(hit('radius', 'BorderRadius.circular(r)'), isFalse);
      expect(hit('weight', 'FontWeight.w700'), isTrue);
      expect(hit('weight', 'FontWeight.bold'), isTrue);
      expect(hit('weight', 'FontWeight.w600'), isFalse);
      expect(hit('icons', 'Icons.add'), isTrue);
      expect(hit('from-seed', 'ColorScheme.fromSeed(seedColor: c)'), isTrue);
    });

    test('comments are not counted', () {
      expect(stripComment('  // Colors.white'), '');
      expect(stripComment('/// Icons.add'), '');
      expect(stripComment("x('a//b'); // Icons.add"), "x('a//b'); ");
    });

    test('allow-file format', () {
      final f = parseAllowFile('# c\n'
          'baseline raw-color 3\n'
          'baseline icons 7 tracked\n'
          'lib/core/theme.dart: Color(0xFF — legacy palette\n'
          'lib/features/x/: Colors.black -- shadows\n'
          'garbage\n');
      expect(f.baselines['raw-color']!.count, 3);
      expect(f.baselines['raw-color']!.enforced, isTrue);
      expect(f.baselines['icons']!.enforced, isFalse);
      expect(f.entries, hasLength(2));
      expect(f.entries[0].covers('lib/core/theme.dart', 'a = Color(0xFF000000);'), isTrue);
      expect(f.entries[1].covers('lib/features/x/y.dart', 'Colors.black'), isTrue);
      expect(f.entries[1].covers('lib/features/z.dart', 'Colors.black'), isFalse);
      expect(f.errors, hasLength(1));
    });
  });
}
