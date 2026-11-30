// Scanner shared by the architecture tests (MM §8.5): reads
// test/architecture/architecture_rules.json, parses the import/export
// directives and drift writes of every lib/**.dart file, and parses the
// ratchet baselines in tool/arch_allow.txt.
//
// The rules are data; this file only knows how to apply them. Keys produced
// here ("<file> -> <target>", "<file> writes <table>") are the keys of the
// baseline file, so keep them stable.
import 'dart:convert';
import 'dart:io';

const rulesPath = 'test/architecture/architecture_rules.json';
const allowPath = 'tool/arch_allow.txt';
const _pkg = 'package:dreampos/';

/// One violation kind (rule id) -> key -> count.
typedef Counts = Map<String, Map<String, int>>;

class ModuleRule {
  ModuleRule(this.id, this.folder, this.level, this.mayCall);
  final String id;
  final String folder;
  final int level;
  final List<String> mayCall;
}

class LayerRule {
  LayerRule(this.raw)
      : id = raw['id'] as String,
        enforced = raw['enforced'] as bool? ?? true,
        kind = raw['kind'] as String?,
        from = _strings(raw['from']),
        fromGlob = raw['from_glob'] as String?,
        fromExcept = _strings(raw['from_except']),
        deny = _strings(raw['deny']),
        src = raw['src'] as String? ?? '';
  final Map<String, dynamic> raw;
  final String id;
  final bool enforced;
  final String? kind;
  final List<String> from;
  final String? fromGlob;
  final List<String> fromExcept;
  final List<String> deny;
  final String src;

  bool appliesTo(String path) {
    if (from.isNotEmpty && !from.any(path.startsWith)) return false;
    if (fromGlob != null && !globPrefixMatch(path, fromGlob!)) return false;
    if (fromExcept.any(path.startsWith)) return false;
    return true;
  }
}

class TableOwner {
  TableOwner(this.sqlName, this.owner, this.accessor);
  final String sqlName;
  final String owner;
  final String accessor;
}

class ArchRules {
  ArchRules(this.json)
      : modules = {
          for (final e in (json['modules'] as Map<String, dynamic>).entries)
            e.key: ModuleRule(
              e.key,
              (e.value as Map)['folder'] as String,
              (e.value as Map)['level'] as int,
              _strings((e.value as Map)['may_call']),
            ),
        },
        layerRules = [
          for (final r in json['layer_rules'] as List) LayerRule(r as Map<String, dynamic>),
        ],
        tables = [
          for (final e in ((json['tables'] as Map)['owners'] as Map<String, dynamic>).entries)
            TableOwner(e.key, (e.value as List)[0] as String, (e.value as List)[1] as String),
        ],
        writersAlwaysAllowed = _strings((json['tables'] as Map)['writers_always_allowed']),
        writePatterns = _strings((json['tables'] as Map)['write_patterns']);

  factory ArchRules.load(String root) =>
      ArchRules(jsonDecode(File('$root/$rulesPath').readAsStringSync()) as Map<String, dynamic>);

  final Map<String, dynamic> json;
  final Map<String, ModuleRule> modules;
  final List<LayerRule> layerRules;
  final List<TableOwner> tables;
  final List<String> writersAlwaysAllowed;
  final List<String> writePatterns;

  late final Map<String, String> _byFolder = {for (final m in modules.values) m.folder: m.id};

  /// Module id (e.g. "M08") of a repo-relative path under lib/modules/, else null.
  String? moduleOf(String path) {
    if (!path.startsWith('lib/modules/')) return null;
    final parts = path.split('/');
    return parts.length > 2 ? _byFolder[parts[2]] : null;
  }

  /// Folder under lib/modules/ that has no entry in the rules (reported by a test).
  String? unknownModuleFolder(String path) {
    if (!path.startsWith('lib/modules/')) return null;
    final parts = path.split('/');
    if (parts.length < 4) return null;
    return _byFolder.containsKey(parts[2]) ? null : parts[2];
  }
}

List<String> _strings(Object? v) => v == null ? const [] : [for (final x in v as List) x as String];

/// `pattern` is a path prefix ending in '/', an exact file, or a prefix with
/// whole-segment '*' wildcards such as `lib/modules/*/domain/`.
bool globPrefixMatch(String path, String pattern) {
  if (!pattern.contains('*')) {
    return pattern.endsWith('/') ? path.startsWith(pattern) : path == pattern;
  }
  final pat = pattern.endsWith('/') ? pattern.substring(0, pattern.length - 1) : pattern;
  final ps = pat.split('/');
  final xs = path.split('/');
  if (xs.length <= ps.length && pattern.endsWith('/')) return false;
  if (xs.length < ps.length) return false;
  for (var i = 0; i < ps.length; i++) {
    if (ps[i] != '*' && ps[i] != xs[i]) return false;
  }
  return true;
}

// ---------------------------------------------------------------- sources

class SourceFile {
  SourceFile(this.path, this.text);
  final String path; // repo-relative, forward slashes
  final String text;
}

/// Every lib/**.dart except generated code and lib/l10n/ (sorted by path).
List<SourceFile> libSources(String root) {
  final out = <SourceFile>[];
  for (final e in Directory('$root/lib').listSync(recursive: true)) {
    if (e is! File || !e.path.endsWith('.dart')) continue;
    final rel = e.path.substring(root.length + 1).replaceAll('\\', '/');
    if (rel.endsWith('.g.dart') || rel.startsWith('lib/l10n/')) continue;
    out.add(SourceFile(rel, e.readAsStringSync()));
  }
  out.sort((a, b) => a.path.compareTo(b.path));
  return out;
}

final _directive = RegExp(
    r'''^[ \t]*(import|export|part(?:[ \t]+of)?)\s+(['"])([^'"\r\n]+)\2''',
    multiLine: true);

/// Repo-relative target of an internal URI, or the URI itself for dart:/other packages.
String resolveUri(String from, String uri) {
  if (uri.startsWith(_pkg)) return 'lib/${uri.substring(_pkg.length)}';
  if (uri.contains(':')) return uri;
  final parts = from.split('/')..removeLast();
  for (final seg in uri.split('/')) {
    if (seg == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else if (seg != '.' && seg.isNotEmpty) {
      parts.add(seg);
    }
  }
  return parts.join('/');
}

/// Import and export targets of a file (part directives are not dependencies).
List<String> importsOf(SourceFile f) => [
      for (final m in _directive.allMatches(f.text))
        if (!m[1]!.startsWith('part')) resolveUri(f.path, m[3]!),
    ];

// ---------------------------------------------------------------- dependency rules

Counts scanDependencies(ArchRules rules, List<SourceFile> files) {
  final counts = <String, Map<String, int>>{for (final r in rules.layerRules) r.id: {}};
  void hit(String rule, String key) => counts[rule]![key] = (counts[rule]![key] ?? 0) + 1;

  for (final f in files) {
    final imports = importsOf(f);
    final srcMod = rules.moduleOf(f.path);
    for (final rule in rules.layerRules) {
      if (!rule.appliesTo(f.path)) continue;
      for (final t in imports) {
        switch (rule.kind) {
          case 'module_edges':
            final dst = rules.moduleOf(t);
            if (srcMod != null && dst != null && dst != srcMod &&
                !rules.modules[srcMod]!.mayCall.contains(dst)) {
              hit(rule.id, '${f.path} -> $t');
            }
          case 'feature_cross_imports':
            if (t.startsWith('lib/features/')) {
              final a = f.path.split('/')[2], b = t.split('/')[2];
              if (a != b && !a.endsWith('.dart') && !b.endsWith('.dart')) {
                hit(rule.id, 'features/$a -> features/$b');
              }
            }
          default:
            for (final d in rule.deny) {
              var isHit = d.startsWith('package:') ? t.startsWith(d) : globPrefixMatch(t, d);
              // data/ may use data/ of its own module.
              if (isHit && rule.id == 'data-core-only' && srcMod != null &&
                  rules.moduleOf(t) == srcMod && t.contains('/data/')) {
                isHit = false;
              }
              if (isHit) {
                hit(rule.id, '${f.path} -> $t');
                break;
              }
            }
        }
      }
    }
  }
  return counts;
}

// ---------------------------------------------------------------- table ownership

/// Tables declared in the generated drift database: accessor -> SQL name.
Map<String, String> driftTables(String root) {
  final g = File('$root/lib/core/db/database.g.dart').readAsStringSync();
  final sqlByClass = <String, String>{};
  final classRe = RegExp(r'^class \$(\w+)Table extends', multiLine: true);
  final nameRe = RegExp(r"static const String \$name = '([^']+)';");
  final starts = classRe.allMatches(g).toList();
  for (var i = 0; i < starts.length; i++) {
    final end = i + 1 < starts.length ? starts[i + 1].start : g.length;
    final n = nameRe.firstMatch(g.substring(starts[i].start, end));
    if (n != null) sqlByClass[starts[i][1]!] = n[1]!;
  }
  final out = <String, String>{};
  for (final m in RegExp(r'late final \$(\w+)Table (\w+) =').allMatches(g)) {
    out[m[2]!] = sqlByClass[m[1]!] ?? '?';
  }
  return out;
}

RegExp _compile(String pattern) {
  var p = pattern;
  var caseSensitive = true;
  if (p.startsWith('(?i)')) {
    p = p.substring(4);
    caseSensitive = false;
  }
  return RegExp(p, caseSensitive: caseSensitive);
}

final _stringLiteral = RegExp(
    r"'''(.*?)'''" '|' r'"""(.*?)"""' '|' r"'([^'\n]*)'" '|' r'"([^"\n]*)"',
    dotAll: true);

/// Writes (drift insert/update/delete and raw SQL in string literals) to a
/// table from a file outside its owning module. Key: `<file> writes <table>`.
Counts scanTableWrites(ArchRules rules, List<SourceFile> files) {
  final out = <String, int>{};
  final compiled = [
    for (final t in rules.tables)
      (
        t,
        _compile(rules.writePatterns[0].replaceAll('ACCESSOR', RegExp.escape(t.accessor))),
        _compile(rules.writePatterns[1].replaceAll('SQLNAME', RegExp.escape(t.sqlName))),
      ),
  ];
  for (final f in files) {
    if (rules.writersAlwaysAllowed.any(f.path.startsWith)) continue;
    final srcMod = rules.moduleOf(f.path);
    final code = f.text
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');
    final literals = [
      for (final m in _stringLiteral.allMatches(code))
        m[1] ?? m[2] ?? m[3] ?? m[4] ?? '',
    ];
    for (final (t, drift, sql) in compiled) {
      if (srcMod == t.owner) continue;
      var n = drift.allMatches(code).length;
      for (final lit in literals) {
        n += sql.allMatches(lit).length;
      }
      if (n > 0) out['${f.path} writes ${t.sqlName}'] = n;
    }
  }
  return {'table-ownership': out};
}

// ---------------------------------------------------------------- baselines (tool/arch_allow.txt)

class AllowFile {
  AllowFile(this.entries, this.tracked, this.errors);

  /// Enforced rules: rule -> key -> allowed count.
  final Map<String, Map<String, int>> entries;

  /// Tracked rules: rule -> allowed total (printed, never fails).
  final Map<String, int> tracked;
  final List<String> errors;
}

final _entryLine = RegExp(r'^([a-z0-9-]+)\s+(\d+)\s+(.+?)\s*$');
final _trackedLine = RegExp(r'^tracked\s+([a-z0-9-]+)\s+(\d+)\s*(#.*)?$');

AllowFile parseAllowFile(String text) {
  final entries = <String, Map<String, int>>{};
  final tracked = <String, int>{};
  final errors = <String>[];
  for (final (i, raw) in text.split('\n').indexed) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final t = _trackedLine.firstMatch(line);
    if (t != null) {
      tracked[t[1]!] = int.parse(t[2]!);
      continue;
    }
    final e = _entryLine.firstMatch(line);
    if (e == null) {
      errors.add('$allowPath:${i + 1}: cannot parse "$line"');
      continue;
    }
    final m = entries.putIfAbsent(e[1]!, () => {});
    if (m.containsKey(e[3]!)) errors.add('$allowPath:${i + 1}: duplicate entry "$line"');
    m[e[3]!] = int.parse(e[2]!);
  }
  return AllowFile(entries, tracked, errors);
}

int total(Map<String, int> m) => m.values.fold(0, (a, b) => a + b);

/// Lines to paste into tool/arch_allow.txt for the current counts of [rule].
String allowLines(String rule, Map<String, int> now) {
  final keys = now.keys.toList()..sort();
  return keys.map((k) => '$rule ${now[k]} $k').join('\n');
}

/// Ratchet check of one enforced rule. Returns the problems (empty = ok) and
/// prints a hint when the baseline can be lowered.
List<String> ratchet(String rule, Map<String, int> now, Map<String, int> allowed,
    {bool quiet = false}) {
  final problems = <String>[];
  final keys = {...now.keys}.toList()..sort();
  for (final k in keys) {
    final a = allowed[k] ?? 0;
    if (now[k]! > a) {
      problems.add(a == 0 ? 'NEW  ${now[k]}x  $k' : 'MORE ${now[k]}x (baseline $a)  $k');
    }
  }
  final lower = [
    for (final e in allowed.entries)
      if ((now[e.key] ?? 0) < e.value) '$rule ${e.value} ${e.key}  ->  now ${now[e.key] ?? 0}',
  ];
  if (lower.isNotEmpty && !quiet) {
    // ignore: avoid_print
    print('architecture $rule: fewer violations than the baseline. Lower or remove these '
        'lines in $allowPath (0 = delete the line):\n  ${lower.join('\n  ')}');
  }
  return problems;
}
