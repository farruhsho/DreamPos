// Generates the registry constants of DEVELOPMENT_ROADMAP §3.1 («вход Э4»)
// from docs/phase0/registries/*.json.
//
//   dart run tool/gen_registries.dart           # writes lib/core/registries/*.g.dart
//   dart run tool/gen_registries.dart --check   # exits 1 when a generated file is out of date (CI)
//
// The JSON files are the machine-readable form of the documents (UR §3, §12.3;
// DB §1.8-§1.9, §1.17, §5.0.3, §5.5.6, §5.6.1, §5.10.7; BL §0.7; FIN §3.3.3);
// test/registries/registry_docs_test.dart keeps them equal to the documents.
// To change a value: edit the document, then the JSON, then run this tool.
//
// The generated files hold codes and metadata only (ASCII, no user text:
// texts stay in the ARB files). Uses only dart:convert and dart:io so it runs
// without pub dependencies.
import 'dart:convert';
import 'dart:io';

const registriesDir = 'docs/phase0/registries';
const outputDir = 'lib/core/registries';

/// Registry JSON files read by the generator (README.md documents each).
const registryFiles = [
  'audit_codes.json',
  'conflict_kinds.json',
  'doc_statuses.json',
  'effect_kinds.json',
  'error_codes.json',
  'gl_accounts.json',
  'gl_rules.json',
  'permissions.json',
  'role_templates.json',
  'settings_keys.json',
];

void main(List<String> args) {
  var check = false;
  for (final a in args) {
    switch (a) {
      case '--check':
        check = true;
      case '-h' || '--help':
        stdout.writeln('usage: dart run tool/gen_registries.dart [--check]');
        exit(0);
      default:
        stderr.writeln('unknown argument: $a');
        exit(2);
    }
  }
  final Map<String, String> generated;
  try {
    generated = generateRegistries(readRegistries());
  } on FormatException catch (e) {
    stderr.writeln('gen_registries: ${e.message}');
    exit(2);
  }
  if (check) {
    final stale = staleFiles(generated);
    if (stale.isEmpty) {
      stdout.writeln('gen_registries: OK (${generated.length} files in $outputDir are up to date)');
      exit(0);
    }
    stdout.writeln('gen_registries: out of date: ${stale.join(', ')}; run dart run tool/gen_registries.dart');
    exit(1);
  }
  Directory(outputDir).createSync(recursive: true);
  for (final e in generated.entries) {
    File(e.key).writeAsStringSync(e.value);
  }
  for (final f in Directory(outputDir).listSync()) {
    if (f is File && f.path.endsWith('.g.dart') && !generated.containsKey(_rel(f.path))) {
      stdout.writeln('gen_registries: note: ${_rel(f.path)} is not generated any more; delete it');
    }
  }
  stdout.writeln('gen_registries: wrote ${generated.length} files in $outputDir');
}

String _rel(String p) => p.replaceAll('\\', '/');

/// Registry name (file name without .json) -> JSON text.
Map<String, String> readRegistries([String root = '.']) => {
      for (final f in registryFiles)
        f.substring(0, f.length - 5): File('$root/$registriesDir/$f').readAsStringSync(),
    };

/// Generated paths whose content on disk differs from [generated].
List<String> staleFiles(Map<String, String> generated, [String root = '.']) => [
      for (final e in generated.entries)
        if (!File('$root/${e.key}').existsSync() ||
            normalizeNewlines(File('$root/${e.key}').readAsStringSync()) != e.value)
          e.key,
    ];

/// Git on Windows may check files out with CRLF; compare without `\r`.
String normalizeNewlines(String s) => s.replaceAll('\r\n', '\n');

/// Output path -> full text of each generated file.
Map<String, String> generateRegistries(Map<String, String> jsonTexts) {
  Map<String, dynamic> load(String name) {
    final t = jsonTexts[name];
    if (t == null) throw FormatException('$name.json is missing');
    final Object? j;
    try {
      j = jsonDecode(t);
    } on FormatException catch (e) {
      throw FormatException('$name.json: ${e.message}');
    }
    if (j is! Map<String, dynamic> || j['schema'] != 1) {
      throw FormatException('$name.json: expected an object with "schema": 1');
    }
    return j;
  }

  final audit = load('audit_codes');
  final conflicts = load('conflict_kinds');
  final statuses = load('doc_statuses');
  final effects = load('effect_kinds');
  final errors = load('error_codes');
  final glAccounts = load('gl_accounts');
  final glRules = load('gl_rules');
  final perms = load('permissions');
  final roles = load('role_templates');
  final settingKeys = load('settings_keys');
  final out = {
    '$outputDir/audit_codes.g.dart': _auditCodes(audit),
    '$outputDir/conflict_kinds.g.dart': _conflictKinds(conflicts),
    '$outputDir/doc_statuses.g.dart': _docStatuses(statuses),
    '$outputDir/effect_kinds.g.dart': _effectKinds(effects, glRules),
    '$outputDir/error_codes.g.dart': _errorCodes(errors),
    '$outputDir/gl_accounts.g.dart': _glAccounts(glAccounts),
    '$outputDir/gl_rules.g.dart': _glRules(glRules),
    '$outputDir/permission_catalog.g.dart': _permissions(perms, audit),
    '$outputDir/role_templates.g.dart': _roleTemplates(roles, perms),
    '$outputDir/settings_keys.g.dart': _settingsKeys(settingKeys),
  };
  for (final e in out.entries) {
    final i = e.value.indexOf(RegExp('[Ѐ-ӿ]'));
    if (i >= 0) {
      final line = e.value.substring(0, i).split('\n').length;
      throw FormatException('${e.key}:$line: Cyrillic in generated code (keep user text in ARB, comments in English)');
    }
  }
  return out;
}

// ---------------------------------------------------------------- helpers

/// Dart identifier of a registry value: `gift_card.void_sale` -> `giftCardVoidSale`.
String identifier(String value) {
  final parts = value.split(RegExp(r'[._]')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty || !RegExp(r'^[a-z]').hasMatch(parts.first)) {
    throw FormatException('"$value" cannot be a Dart identifier');
  }
  final b = StringBuffer(parts.first);
  for (final p in parts.skip(1)) {
    b.write(p[0].toUpperCase() + p.substring(1));
  }
  final id = b.toString();
  if (!RegExp(r'^[a-z][A-Za-z0-9]*$').hasMatch(id)) {
    throw FormatException('"$value" -> "$id" is not a valid Dart identifier');
  }
  if (_reserved.contains(id)) throw FormatException('"$value" -> "$id" is a Dart reserved word');
  return id;
}

const _reserved = {
  'assert', 'break', 'case', 'catch', 'class', 'const', 'continue', 'default', 'do', 'else', 'enum', //
  'extends', 'false', 'final', 'finally', 'for', 'if', 'in', 'is', 'new', 'null', 'rethrow', 'return',
  'super', 'switch', 'this', 'throw', 'true', 'try', 'var', 'void', 'while', 'with', 'hashCode', 'runtimeType',
  'toString', 'noSuchMethod',
  // static members the generated classes declare next to the constants
  'all', 'values', 'synonyms', 'existing', 'levels', 'staleSynonyms', 'canonical', 'labelOnly', 'formerNames',
  'documents', 'baseRows', 'legacySources', 'voidInPlace', 'antipode', 'templates', 'dbPending', 'self', 'byPerm',
  'conditional', 'codes', 'byJournal', 'gl', 'pending', 'moneyDocType', 'keyKindOverrides',
};

String q(String s) {
  if (!RegExp(r'^[\x20-\x7e]*$').hasMatch(s)) throw FormatException('non-ASCII value "$s" in generated code');
  return "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$')}'";
}

List<String> strings(Object? v, String where) {
  if (v == null) return const [];
  if (v is! List || v.any((x) => x is! String)) throw FormatException('$where: expected a list of strings');
  return v.cast<String>();
}

List<Map<String, dynamic>> objects(Object? v, String where) {
  if (v is! List || v.any((x) => x is! Map<String, dynamic>)) {
    throw FormatException('$where: expected a list of objects');
  }
  return v.cast<Map<String, dynamic>>();
}

String str(Map<String, dynamic> m, String k, String where) {
  final v = m[k];
  if (v is! String || v.isEmpty) throw FormatException('$where: "$k" must be a non-empty string');
  return v;
}

void unique(Iterable<String> values, String where) {
  final seen = <String>{};
  for (final v in values) {
    if (!seen.add(v)) throw FormatException('$where: "$v" is listed twice');
  }
}

void matchAll(Iterable<String> values, RegExp re, String where) {
  for (final v in values) {
    if (!re.hasMatch(v)) throw FormatException('$where: "$v" does not match ${re.pattern}');
  }
}

/// Writes `static const String <id> = '<value>';` for each value; ids must be unique.
void constants(StringBuffer b, Iterable<String> values, {Map<String, String> docs = const {}, String indent = '  '}) {
  final ids = <String, String>{};
  for (final v in values) {
    final id = identifier(v);
    final prev = ids[id];
    if (prev != null) throw FormatException('"$prev" and "$v" both become the identifier $id');
    ids[id] = v;
    final d = docs[v];
    if (d != null) b.writeln('$indent/// $d');
    b.writeln('${indent}static const String $id = ${q(v)};');
  }
}

String setOf(Iterable<String> values, {String indent = '    '}) => _wrap('{', values.map(q), '}', indent);

String listOf(Iterable<String> values, {String indent = '    '}) => _wrap('[', values.map(q), ']', indent);

String _wrap(String open, Iterable<String> items, String close, String indent) {
  final xs = items.toList();
  if (xs.isEmpty) return '$open$close';
  final one = '$open${xs.join(', ')}$close';
  if (one.length <= 80) return one;
  final b = StringBuffer('$open\n');
  var line = indent;
  for (final x in xs) {
    if (line.length + x.length + 2 > 110 && line.trim().isNotEmpty) {
      b.writeln(line.trimRight());
      line = indent;
    }
    line += '$x, ';
  }
  if (line.trim().isNotEmpty) b.writeln(line.trimRight());
  b.write('${indent.substring(2)}$close');
  return b.toString();
}

String header(String source, String doc) {
  final b = StringBuffer()
    ..writeln('// GENERATED by tool/gen_registries.dart from $registriesDir/$source. Do not edit.')
    ..writeln('// Regenerate: dart run tool/gen_registries.dart   (CI: --check)')
    ..writeln('// $doc')
    ..writeln('// dart format off')
    ..writeln();
  return b.toString();
}

// ---------------------------------------------------------------- audit codes

final _auditRe = RegExp(r'^[a-z_]+(\.[a-z_0-9]+)+$');
const _levels = {'info', 'warning', 'critical'};
const _statuses = {'exists', 'partial', 'new'};

String _auditCodes(Map<String, dynamic> j) {
  final codes = objects(j['codes'], 'audit_codes.codes');
  final values = [for (final c in codes) str(c, 'code', 'audit_codes.codes')];
  unique(values, 'audit_codes.codes');
  matchAll(values, _auditRe, 'audit_codes.codes');
  for (final c in codes) {
    if (!_levels.contains(c['level'])) throw FormatException('audit code ${c['code']}: bad level ${c['level']}');
    if (!_statuses.contains(c['status'])) throw FormatException('audit code ${c['code']}: bad status ${c['status']}');
  }
  final legacy = objects(j['legacy'], 'audit_codes.legacy');
  final labelOnly = objects(j['legacy_label_only'], 'audit_codes.legacy_label_only');
  final stale = objects(j['stale_synonyms'], 'audit_codes.stale_synonyms');
  for (final l in legacy) {
    if (values.contains(l['code'])) throw FormatException('legacy audit code ${l['code']} is also a catalog code');
    if (!values.contains(l['canonical'])) {
      throw FormatException('legacy audit code ${l['code']}: canonical ${l['canonical']} is not a catalog code');
    }
  }
  for (final s in stale) {
    if (values.contains(s['code'])) throw FormatException('stale audit code ${s['code']} is a catalog code');
    if (!values.contains(s['use'])) throw FormatException('stale audit code ${s['code']}: ${s['use']} is unknown');
  }
  final b = StringBuffer(header('audit_codes.json',
      'Audit codes of USER_ROLES_AND_PERMISSIONS §12.3 (audit_log.action), levels §12.2.'));
  b.writeln('/// Importance level of an audit code (UR §12.2).');
  b.writeln('enum AuditLevel { info, warning, critical }');
  b.writeln();
  b.writeln('/// The audit code catalog (UR §12.3): the only values written to');
  b.writeln('/// `audit_log.action`, besides [LegacyAuditCodes]. Synonyms listed in');
  b.writeln('/// [staleSynonyms] are never written.');
  b.writeln('abstract final class AuditCodes {');
  constants(b, values, docs: {for (final c in codes) c['code'] as String: '${c['level']}; ${c['status']}'});
  b.writeln();
  b.writeln('  /// Every catalog code.');
  b.writeln('  static const Set<String> all = ${setOf(values)};');
  b.writeln();
  b.writeln('  /// Level of each catalog code (UR §12.2).');
  b.writeln('  static const Map<String, AuditLevel> levels = {');
  for (final c in codes) {
    b.writeln('    ${q(c['code'] as String)}: AuditLevel.${c['level']},');
  }
  b.writeln('  };');
  b.writeln();
  b.writeln('  /// Codes that exist in v7 code today (status exists or partial).');
  b.writeln('  static const Set<String> existing = ${setOf([
        for (final c in codes)
          if (c['status'] != 'new') c['code'] as String
      ])};');
  b.writeln();
  b.writeln('  /// Former names (UR §12.3 "synonyms that are not used") -> catalog code.');
  b.writeln('  static const Map<String, String> staleSynonyms = {');
  for (final s in stale) {
    b.writeln('    ${q(s['code'] as String)}: ${q(s['use'] as String)},');
  }
  b.writeln('  };');
  b.writeln('}');
  b.writeln();
  b.writeln('/// Codes v7 writes that are not catalog codes (kept until the stage that');
  b.writeln('/// retires them, see audit_codes.json) and labels of old rows.');
  b.writeln('abstract final class LegacyAuditCodes {');
  constants(b, [for (final l in legacy) l['code'] as String], docs: {
    for (final l in legacy) l['code'] as String: 'Canonical: ${l['canonical']}.',
  });
  constants(b, [for (final l in labelOnly) l['code'] as String], docs: {
    for (final l in labelOnly) l['code'] as String: 'Label of old rows only; never written.',
  });
  b.writeln();
  b.writeln('  /// Written legacy code -> catalog code with the same meaning.');
  b.writeln('  static const Map<String, String> canonical = {');
  for (final l in legacy) {
    b.writeln('    ${q(l['code'] as String)}: ${q(l['canonical'] as String)},');
  }
  b.writeln('  };');
  b.writeln();
  b.writeln('  /// Codes that may appear in old rows (and in the Audit tab labels) only.');
  b.writeln('  static const Set<String> labelOnly = ${setOf([for (final l in labelOnly) l['code'] as String])};');
  b.writeln('}');
  return b.toString();
}

// ---------------------------------------------------------------- conflict kinds

final _snake = RegExp(r'^[a-z][a-z0-9]*(_[a-z0-9]+)*$');

String _conflictKinds(Map<String, dynamic> j) {
  final kinds = objects(j['kinds'], 'conflict_kinds.kinds');
  final values = [for (final k in kinds) str(k, 'kind', 'conflict_kinds.kinds')];
  unique(values, 'conflict_kinds.kinds');
  matchAll(values, _snake, 'conflict_kinds.kinds');
  const keyRules = {'row', 'const', 'const:verify', 'device_day', 'period', 'check_device'};
  for (final k in kinds) {
    final rule = k['key'];
    if (rule is! String || !keyRules.contains(rule)) {
      throw FormatException('conflict kind ${k['kind']}: key must be one of $keyRules');
    }
    if (k['key_doc'] is! String) throw FormatException('conflict kind ${k['kind']}: key_doc (DB §5.10.7 «{key}») is missing');
  }
  final former = objects(j['former_names'], 'conflict_kinds.former_names');
  for (final f in former) {
    if (values.contains(f['kind'])) throw FormatException('former conflict kind ${f['kind']} is a current kind');
    if (!values.contains(f['use'])) throw FormatException('former conflict kind ${f['kind']}: ${f['use']} is unknown');
  }
  final b = StringBuffer(header('conflict_kinds.json',
      'Sync conflict kinds of DATABASE_SCHEMA §5.10.7 (sync_conflicts.kind).'));
  b.writeln('/// The conflict kind registry (DB §5.10.7): the only values of');
  b.writeln('/// `sync_conflicts.kind`. Audit codes are a different vocabulary.');
  b.writeln('abstract final class ConflictKinds {');
  constants(b, values, docs: {for (final k in kinds) k['kind'] as String: '${k['status']}'});
  b.writeln();
  b.writeln('  /// Every registry kind.');
  b.writeln('  static const Set<String> all = ${setOf(values)};');
  b.writeln();
  b.writeln('  /// Kinds written by v7 code today (status exists or partial).');
  b.writeln('  static const Set<String> existing = ${setOf([
        for (final k in kinds)
          if (k['status'] != 'new') k['kind'] as String
      ])};');
  b.writeln();
  b.writeln('  /// The `{key}` rule of each kind (DB §5.10.7 column {key}, SA PR-110):');
  b.writeln('  /// `row` — the id of a row (the trigger document, the losing row …);');
  b.writeln('  /// `const` — the kind itself; `const:<c>` — the constant after the colon;');
  b.writeln('  /// `device_day` — `device_id:yyyymmdd`; `period` — the period;');
  b.writeln('  /// `check_device` — `<check>:device_id`.');
  b.writeln('  static const Map<String, String> keyRules = {');
  for (final k in kinds) {
    b.writeln('    ${q(k['kind'] as String)}: ${q(k['key'] as String)},');
  }
  b.writeln('  };');
  b.writeln();
  b.writeln('  /// Former names (DB §5.10.7, column 1) and the kind that replaced them.');
  b.writeln('  static const List<({String former, String use})> formerNames = [');
  for (final f in former) {
    b.writeln('    (former: ${q(f['kind'] as String)}, use: ${q(f['use'] as String)}),');
  }
  b.writeln('  ];');
  b.writeln('}');
  return b.toString();
}

// ---------------------------------------------------------------- statuses

String _className(String table) => identifier(table).replaceRange(0, 1, table[0].toUpperCase());

String _docStatuses(Map<String, dynamic> j) {
  final generic = strings(j['generic'], 'doc_statuses.generic');
  unique(generic, 'doc_statuses.generic');
  final tables = objects(j['tables'], 'doc_statuses.tables');
  unique([for (final t in tables) str(t, 'table', 'doc_statuses.tables')], 'doc_statuses.tables');
  final b = StringBuffer(header('doc_statuses.json',
      'Document statuses: DATABASE_SCHEMA §1.8 lifecycle, v7 values written today, v8 target enums.'));
  b.writeln('/// Status registry (DB §1.8, per-table enums). Status values are stored');
  b.writeln('/// strings: they never change without a schema migration.');
  b.writeln('abstract final class DocStatuses {');
  b.writeln('  /// The generic document lifecycle of DB §1.8 (DdStatus mirrors it).');
  b.writeln('  static const List<String> generic = ${listOf(generic)};');
  b.writeln();
  b.writeln('  /// Values each v7 table writes today.');
  b.writeln('  static const Map<String, Set<String>> v7 = {');
  for (final t in tables) {
    final v7 = strings(t['v7'], 'doc_statuses.${t['table']}.v7');
    unique(v7, 'doc_statuses.${t['table']}.v7');
    matchAll(v7, _snake, 'doc_statuses.${t['table']}.v7');
    if (v7.isNotEmpty) b.writeln('    ${q(t['table'] as String)}: ${setOf(v7, indent: '      ')},');
  }
  b.writeln('  };');
  b.writeln();
  b.writeln('  /// Target values of the v8 schema (data only until E5).');
  b.writeln('  static const Map<String, Set<String>> v8 = {');
  for (final t in tables) {
    final v8 = strings(t['v8'], 'doc_statuses.${t['table']}.v8');
    unique(v8, 'doc_statuses.${t['table']}.v8');
    matchAll(v8, _snake, 'doc_statuses.${t['table']}.v8');
    if (v8.isNotEmpty) b.writeln('    ${q(t['table'] as String)}: ${setOf(v8, indent: '      ')},');
  }
  b.writeln('  };');
  b.writeln();
  void single(String key, String doc) {
    b.writeln('  /// $doc');
    b.writeln('  static const Map<String, String> ${identifier(key)} = {');
    for (final t in tables) {
      final v = t[key];
      if (v == null) continue;
      // since E5 G5 a sticky / initial value may be a v8 one (the tables of
      // v8 written by v8 code: supplier_payments `cancelled`, write_offs …)
      if (v is! String || !{...strings(t['v7'], ''), ...strings(t['v8'], '')}.contains(v)) {
        throw FormatException('doc_statuses.${t['table']}.$key: "$v" is not a v7 or v8 value');
      }
      b.writeln('    ${q(t['table'] as String)}: ${q(v)},');
    }
    b.writeln('  };');
    b.writeln();
  }

  single('sticky', 'Sticky value per table (wins over every other value, lib/core/db/sync_tables.dart).');
  single('initial', 'Initial status a document never returns to (sync_tables.dart initialStatus).');
  b.writeln('  /// Bookkeeping status values per table (sync_tables.dart statStatuses).');
  b.writeln('  static const Map<String, Set<String>> stat = {');
  for (final t in tables) {
    final s = strings(t['stat'], 'doc_statuses.${t['table']}.stat');
    for (final v in s) {
      if (!strings(t['v7'], '').contains(v)) throw FormatException('doc_statuses.${t['table']}.stat: "$v" is not v7');
    }
    if (s.isNotEmpty) b.writeln('    ${q(t['table'] as String)}: ${setOf(s, indent: '      ')},');
  }
  b.writeln('  };');
  b.writeln('}');
  for (final t in tables) {
    final v7 = strings(t['v7'], '');
    if (v7.isEmpty) continue;
    final table = t['table'] as String;
    b.writeln();
    b.writeln('/// Status values of `$table` written by v7.');
    b.writeln('abstract final class ${_className(table)}Status {');
    constants(b, v7);
    b.writeln('}');
  }
  return b.toString();
}

// ---------------------------------------------------------------- effect kinds

final _kindRe = RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$');
final _tableRe = RegExp(r'^[a-z][a-z0-9_]*$');

const _journalClasses = {
  'stock_movements': 'StockEffectKinds',
  'money_movements': 'MoneyEffectKinds',
  'customer_ledger': 'CustomerLedgerKinds',
  'gift_card_ledger': 'GiftCardLedgerKinds',
  'supplier_ledger': 'SupplierLedgerKeyKinds',
  'employee_ledger': 'EmployeeLedgerKinds',
  'other': 'OtherEffectKinds',
};

String _effectKinds(Map<String, dynamic> j, Map<String, dynamic> glRules) {
  final ns = str(j, 'namespace', 'effect_kinds');
  if (!RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$').hasMatch(ns)) {
    throw const FormatException('effect_kinds.namespace must be a lowercase UUID');
  }
  final mirror = str(j, 'mirror_prefix', 'effect_kinds');
  final reversal = str(j, 'reversal_prefix', 'effect_kinds');
  final docTypes = objects(j['doc_types'], 'effect_kinds.doc_types');
  final tables = [for (final d in docTypes) str(d, 'table', 'effect_kinds.doc_types')];
  final baseRows = strings(j['base_rows'], 'effect_kinds.base_rows');
  final legacyDocTypes = strings(j['legacy_doc_types'], 'effect_kinds.legacy_doc_types');
  unique([...tables, ...baseRows, ...legacyDocTypes], 'effect_kinds doc types');
  matchAll([...tables, ...baseRows, ...legacyDocTypes], _tableRe, 'effect_kinds doc types');
  final legacyKinds = strings(j['legacy_kinds'], 'effect_kinds.legacy_kinds');
  final journals = j['journals'];
  if (journals is! Map<String, dynamic>) throw const FormatException('effect_kinds.journals must be an object');
  final byJournal = <String, List<String>>{};
  for (final e in journals.entries) {
    final m = e.value as Map<String, dynamic>;
    if (m.containsKey('kinds_from_gl_rules')) continue;
    final ks = strings(m['kinds'], 'effect_kinds.journals.${e.key}.kinds');
    unique(ks, 'effect_kinds.journals.${e.key}.kinds');
    matchAll(ks, _kindRe, 'effect_kinds.journals.${e.key}.kinds');
    for (final k in ks) {
      if (k.startsWith(mirror)) throw FormatException('${e.key}: "$k" is a mirror kind; list base kinds only');
    }
    if (!_journalClasses.containsKey(e.key)) throw FormatException('effect_kinds.journals: unknown journal ${e.key}');
    byJournal[e.key] = ks;
  }
  final glPrefix = (journals['gl_entries'] as Map<String, dynamic>)['kinds_from_gl_rules'] as String;
  final gl = [for (final r in _ruleCodes(glRules)) if (!r.contains('<')) '$glPrefix$r'];
  final pending = objects(j['pending'], 'effect_kinds.pending');
  for (final v in objects(j['doc_variants'], 'effect_kinds.doc_variants')) {
    if (!(byJournal[v['journal']] ?? const []).contains(v['use'])) {
      throw FormatException('doc_variants: ${v['kind']} -> ${v['use']} is not a kind of ${v['journal']}');
    }
  }
  final overrides = objects(j['key_kind_overrides'], 'effect_kinds.key_kind_overrides');
  for (final o in overrides) {
    if (!byJournal.containsKey(o['journal'])) throw FormatException('key_kind_overrides: unknown journal ${o['journal']}');
    if (!byJournal.values.any((ks) => ks.contains(o['key_kind']))) {
      throw FormatException('key_kind_overrides: ${o['key_kind']} is not a registry kind');
    }
    if (!tables.contains(o['doc_type'])) throw FormatException('key_kind_overrides: unknown doc type ${o['doc_type']}');
  }
  final b = StringBuffer(header('effect_kinds.json',
      'Effect keys (DB §1.1, §1.9, §5.0.3; SA ПР-104), document types and effect kinds per journal.'
          .replaceAll('ПР', 'PR')));
  b.writeln('/// Constants of the effect key formula (API: lib/core/ids/effect_key.dart).');
  b.writeln('abstract final class EffectKeyFormat {');
  b.writeln('  /// UUID v5 namespace of every effect id (unchanged since v5: database.dart effectId).');
  b.writeln('  static const String namespace = ${q(ns)};');
  b.writeln();
  b.writeln("  /// Prefix of a mirror (reversing) kind: 'void.' + kind (DB §1.18 С-3).".replaceAll('С', 'C'));
  b.writeln('  static const String mirrorPrefix = ${q(mirror)};');
  b.writeln();
  b.writeln("  /// First segment of a reversal (antipode) id: `UUIDv5(ns, 'reversal:<table>:<id>')`.");
  b.writeln('  static const String reversalPrefix = ${q(reversal)};');
  b.writeln('}');
  b.writeln();
  b.writeln('/// Document types (doc_type = table name of the document, DB §5.0.3, С-2).'.replaceAll('С', 'C'));
  b.writeln('abstract final class DocTypes {');
  constants(b, [...tables, ...baseRows, ...legacyDocTypes]);
  b.writeln();
  b.writeln('  /// Documents of the DB §5.0.3 registry (part 1 and part 2).');
  b.writeln('  static const Set<String> documents = ${setOf(tables)};');
  b.writeln();
  b.writeln('  /// Base rows of document-less effects (bonus expiry, gift card expiry ...).');
  b.writeln('  static const Set<String> baseRows = ${setOf(baseRows)};');
  b.writeln();
  b.writeln('  /// Sources of legacy rows (migration only).');
  b.writeln('  static const Set<String> legacySources = ${setOf(legacyDocTypes)};');
  b.writeln();
  b.writeln('  /// Documents cancelled by a void in place (mirrors with the same doc_id).');
  b.writeln('  static const Set<String> voidInPlace = ${setOf([
        for (final d in docTypes)
          if (d['cancel'] == 'void') d['table'] as String
      ])};');
  b.writeln();
  b.writeln('  /// Documents reversed by an antipode document (reversalId).');
  b.writeln('  static const Set<String> antipode = ${setOf([
        for (final d in docTypes)
          if (d['cancel'] == 'antipode') d['table'] as String
      ])};');
  b.writeln('}');
  b.writeln();
  b.writeln('/// The four kinds of v5-v7 effects whose ids are effectId(kind, sourceId).');
  b.writeln('/// Frozen: these ids exist in user databases and must never change.');
  b.writeln('abstract final class LegacyEffectKinds {');
  constants(b, legacyKinds);
  b.writeln();
  b.writeln('  static const Set<String> all = ${setOf(legacyKinds)};');
  b.writeln('}');
  for (final e in byJournal.entries) {
    final m = journals[e.key] as Map<String, dynamic>;
    b.writeln();
    b.writeln('/// Base effect kinds of `${e.key}` as they appear in the effect key${m['v8_only'] == true ? ' (v8 only)' : ''}.');
    b.writeln('abstract final class ${_journalClasses[e.key]} {');
    constants(b, e.value);
    b.writeln();
    b.writeln('  static const Set<String> all = ${setOf(e.value)};');
    b.writeln('}');
  }
  b.writeln();
  b.writeln('/// Every effect kind of the registry, by journal (base kinds; each one');
  b.writeln("/// also has its mirror '$mirror' + kind).");
  b.writeln('abstract final class EffectKinds {');
  b.writeln('  static const Map<String, Set<String>> byJournal = {');
  for (final e in byJournal.entries) {
    b.writeln('    ${q(e.key)}: ${_journalClasses[e.key]}.all,');
  }
  b.writeln("    'gl_entries': gl,");
  b.writeln("    'legacy': LegacyEffectKinds.all,");
  b.writeln('  };');
  b.writeln();
  b.writeln("  /// GL kinds: '$glPrefix' + rule code (gl_rules.json; `wo.<reason>` is a template).");
  b.writeln('  static const Set<String> gl = ${setOf(gl)};');
  b.writeln();
  b.writeln('  /// Kinds documents use but the schema has not accepted yet (no writer before their stage).');
  b.writeln('  static const Set<String> pending = ${setOf([for (final p in pending) p['kind'] as String])};');
  b.writeln();
  b.writeln('  /// Every base kind (all journals; a kind may belong to several journals,');
  b.writeln('  /// the key carries doc_type).');
  b.writeln('  static const Set<String> all = ${setOf({for (final v in byJournal.values) ...v, ...gl, ...legacyKinds})};');
  b.writeln();
  b.writeln('  /// Doc type of each money_movements kind (DB §5.5.6).');
  b.writeln('  static const Map<String, String> moneyDocType = {');
  final mdt = (journals['money_movements'] as Map<String, dynamic>)['doc_type_of'] as Map<String, dynamic>;
  for (final e in mdt.entries) {
    final dt = e.value as String;
    if (![...tables, ...legacyDocTypes].contains(dt)) throw FormatException('money kind ${e.key}: unknown doc type $dt');
    b.writeln('    ${q(e.key)}: ${q(dt)},');
  }
  b.writeln('  };');
  b.writeln();
  b.writeln('  /// Key kinds that differ from the kind stored in the journal column.');
  b.writeln('  static const List<({String docType, String columnKind, String keyKind, String journal})> keyKindOverrides = [');
  for (final o in overrides) {
    b.writeln('    (docType: ${q(o['doc_type'] as String)}, columnKind: ${q(o['column_kind'] as String)}, '
        'keyKind: ${q(o['key_kind'] as String)}, journal: ${q(o['journal'] as String)}),');
  }
  b.writeln('  ];');
  b.writeln('}');
  b.writeln();
  final stock = journals['stock_movements'] as Map<String, dynamic>;
  final sup = journals['supplier_ledger'] as Map<String, dynamic>;
  final cl = journals['customer_ledger'] as Map<String, dynamic>;
  void subset(List<String> a, List<String> of, String where) {
    for (final x in a) {
      if (!of.contains(x)) throw FormatException('$where: "$x" is not in the full list');
    }
  }

  final types = strings(stock['types'], 'stock_movements.types');
  final typesV7 = strings(stock['types_v7'], 'stock_movements.types_v7');
  final supCols = strings(sup['column_kinds'], 'supplier_ledger.column_kinds');
  final supV7 = strings(sup['column_kinds_v7'], 'supplier_ledger.column_kinds_v7');
  final clV7 = strings(cl['kinds_v7'], 'customer_ledger.kinds_v7');
  subset(supV7, supCols, 'supplier_ledger.column_kinds_v7');
  subset(clV7, byJournal['customer_ledger']!, 'customer_ledger.kinds_v7');
  subset(typesV7.where((t) => t != 'transfer').toList(), types, 'stock_movements.types_v7');
  b.writeln('/// Column enums of the journals that are not the key kind.');
  b.writeln('abstract final class JournalColumnKinds {');
  b.writeln('  /// stock_movements.type (DB §3.4.1, closed list).');
  b.writeln('  static const Set<String> stockMovementTypes = ${setOf(types)};');
  b.writeln();
  b.writeln("  /// stock_movements.type values v7 writes (tables.dart; 'transfer' is declared, never written).");
  b.writeln('  static const Set<String> stockMovementTypesV7 = ${setOf(typesV7)};');
  b.writeln();
  b.writeln('  /// supplier_ledger.kind (DB §3.5.8).');
  b.writeln('  static const Set<String> supplierLedger = ${setOf(supCols)};');
  b.writeln();
  b.writeln('  /// supplier_ledger.kind values v7 writes.');
  b.writeln('  static const Set<String> supplierLedgerV7 = ${setOf(supV7)};');
  b.writeln();
  b.writeln('  /// customer_ledger.kind values v7 writes (a subset of CustomerLedgerKinds).');
  b.writeln('  static const Set<String> customerLedgerV7 = ${setOf(clV7)};');
  b.writeln('}');
  return b.toString();
}

// ---------------------------------------------------------------- error codes

final _errNo = RegExp(r'^ERR-M\d\d-\d{3}$');

String _errorCodes(Map<String, dynamic> j) {
  final numbers = objects(j['numbers'], 'error_codes.numbers');
  final known = {for (final d in objects(j['known_duplicate_numbers'], 'error_codes.known_duplicate_numbers')) d['no']};
  final seen = <String>{};
  final keys = <String>[];
  final synonyms = <String, String>{};
  for (final n in numbers) {
    final no = str(n, 'no', 'error_codes.numbers');
    if (!_errNo.hasMatch(no)) throw FormatException('error_codes: bad number $no');
    if (!seen.add(no) && !known.contains(no)) {
      throw FormatException('error_codes: $no is listed twice (add it to known_duplicate_numbers only after a doc review)');
    }
    final ks = strings(n['keys'], 'error_codes.$no.keys');
    matchAll(ks, _snake, 'error_codes.$no.keys');
    if (ks.isEmpty && n['unused'] != true) throw FormatException('error_codes: $no has no key and is not unused');
    for (final k in ks) {
      if (!keys.contains(k)) keys.add(k);
    }
    for (final s in strings(n['synonyms'], 'error_codes.$no.synonyms')) {
      final prev = synonyms[s];
      if (prev != null && prev != ks.first) throw FormatException('error synonym $s means both $prev and ${ks.first}');
      synonyms[s] = ks.first;
    }
  }
  for (final s in synonyms.keys) {
    if (keys.contains(s)) throw FormatException('error synonym $s is also a key');
  }
  final legacy = objects(j['legacy'], 'error_codes.legacy');
  for (final l in legacy) {
    if (keys.contains(l['code'])) throw FormatException('legacy error code ${l['code']} is a key');
    if (!keys.contains(l['key'])) throw FormatException('legacy error code ${l['code']}: key ${l['key']} is unknown');
  }
  final b = StringBuffer(header('error_codes.json',
      'Error codes: keys of DATABASE_SCHEMA §1.17 / BUSINESS_LOGIC ERR-Mxx-nnn rows, synonyms of BL §0.7.4.'));
  b.writeln('/// Error keys (`BusinessException.code`, DB §1.17). One key may be raised');
  b.writeln('/// by several modules; [ErrorNumbers] maps the site numbers to keys.');
  b.writeln('abstract final class ErrorCodes {');
  constants(b, keys);
  b.writeln();
  b.writeln('  /// Every key.');
  b.writeln('  static const Set<String> all = ${setOf(keys)};');
  b.writeln();
  b.writeln('  /// Synonyms of BL §0.7.4 (accepted when read, never emitted by new code) -> key.');
  b.writeln('  static const Map<String, String> synonyms = {');
  for (final e in synonyms.entries) {
    b.writeln('    ${q(e.key)}: ${q(e.value)},');
  }
  b.writeln('  };');
  b.writeln('}');
  b.writeln();
  b.writeln('/// The synonyms of [ErrorCodes.synonyms] as constants (for the v7 sites');
  b.writeln('/// that still emit one).');
  b.writeln('abstract final class ErrorCodeSynonyms {');
  constants(b, synonyms.keys, docs: {for (final e in synonyms.entries) e.key: 'Synonym of ${e.value}.'});
  b.writeln('}');
  b.writeln();
  b.writeln('/// Codes v7 emits that are neither keys nor synonyms. The canonical key is');
  b.writeln('/// per site (`shift` at the supplier cash payment means shift_required,');
  b.writeln('/// while the BL synonym `shift` means shift_register).');
  b.writeln('abstract final class LegacyErrorCodes {');
  constants(b, [for (final l in legacy) l['code'] as String],
      docs: {for (final l in legacy) l['code'] as String: 'Canonical at its sites: ${l['key']}.'});
  b.writeln();
  b.writeln('  /// Legacy code -> key it stands for at its v7 sites.');
  b.writeln('  static const Map<String, String> canonical = {');
  for (final l in legacy) {
    b.writeln('    ${q(l['code'] as String)}: ${q(l['key'] as String)},');
  }
  b.writeln('  };');
  b.writeln('}');
  b.writeln();
  b.writeln('/// ERR-Mxx-nnn numbers of BUSINESS_LOGIC with their keys (empty = number');
  b.writeln('/// not used). Shown to users from the stage that redesigns error messages.');
  b.writeln('abstract final class ErrorNumbers {');
  b.writeln('  static const List<({String no, List<String> keys})> all = [');
  for (final n in numbers) {
    b.writeln('    (no: ${q(n['no'] as String)}, keys: ${listOf(strings(n['keys'], ''))}),');
  }
  b.writeln('  ];');
  b.writeln('}');
  return b.toString();
}

// ---------------------------------------------------------------- GL

const _glClasses = {
  'asset', 'liability', 'equity', 'revenue', 'contra_revenue', 'cogs', 'expense', 'other_income', 'other_expense', 'tax', //
};
const _glSubledgers = {'none', 'finance_account', 'customer', 'supplier', 'employee', 'warehouse'};
const _glFlags = {'system', 'manual', 'article', 'group', 'allow_in_expense', 'allow_in_income'};

/// Cash-flow articles (DB §5.5.13).
const _cfArticles = {
  'sales_receipts', 'debt_receipts', 'installment_receipts', 'advances_received', 'gift_card_receipts', 'other_income', //
  'refunds_paid', 'advances_refunded', 'supplier_payments', 'payroll', 'rent', 'utilities', 'acquiring_fees', //
  'bank_fees', 'taxes', 'marketing', 'logistics', 'admin', 'cash_differences', 'other_expense', 'owner_contribution', //
  'owner_draw', 'loans_in', 'loans_out', 'equipment', 'internal_transfer', 'fx_exchange', 'opening_balance',
};

String _glAccounts(Map<String, dynamic> j) {
  final accounts = objects(j['accounts'], 'gl_accounts.accounts');
  final codes = [for (final a in accounts) str(a, 'code', 'gl_accounts.accounts')];
  unique(codes, 'gl_accounts.accounts');
  matchAll(codes, RegExp(r'^[0-9]{4}$'), 'gl_accounts.accounts');
  final noManual = strings(j['no_manual_subledger'], 'gl_accounts.no_manual_subledger');
  for (final c in noManual) {
    if (!codes.contains(c)) throw FormatException('gl_accounts.no_manual_subledger: unknown account $c');
  }
  final b = StringBuffer(header('gl_accounts.json',
      'Management chart of accounts, seeded template v1 (DATABASE_SCHEMA §5.6.1, FINANCIAL_LOGIC §3.1).'));
  b.writeln('/// One account of the seeded chart (names are user text: ARB, stage E12).');
  b.writeln('typedef GlAccountSpec = ({');
  b.writeln('  String code,');
  b.writeln('  String accountClass,');
  b.writeln('  String normalBalance,');
  b.writeln('  bool isGroup,');
  b.writeln('  bool isSystem,');
  b.writeln('  bool allowManual,');
  b.writeln('  bool isArticle,');
  b.writeln('  bool allowInExpense,');
  b.writeln('  bool allowInIncome,');
  b.writeln('  String subledger,');
  b.writeln('  String? parent,');
  b.writeln('  String? cfArticle,');
  b.writeln('});');
  b.writeln();
  b.writeln('/// The chart of accounts template v1: the seed of `gl_accounts` (migration');
  b.writeln('/// step 2 and a new organization, E5 G6) and the GL code behind build.posting_ek.');
  b.writeln('abstract final class GlAccounts {');
  b.writeln('  static const List<GlAccountSpec> all = [');
  for (final a in accounts) {
    final code = a['code'] as String;
    final cls = a['class'];
    final normal = a['normal'];
    final flags = strings(a['flags'], 'gl_accounts.$code.flags');
    final sub = a['subledger'];
    if (!_glClasses.contains(cls)) throw FormatException('gl account $code: bad class $cls');
    if (normal != 'debit' && normal != 'credit') throw FormatException('gl account $code: bad normal $normal');
    if (!_glSubledgers.contains(sub)) throw FormatException('gl account $code: bad subledger $sub');
    for (final f in flags) {
      if (!_glFlags.contains(f)) throw FormatException('gl account $code: bad flag $f');
    }
    final parent = a['parent'] as String?;
    if (parent != null && !codes.contains(parent)) throw FormatException('gl account $code: unknown parent $parent');
    final cf = a['cf'] as String?;
    if (cf != null && !_cfArticles.contains(cf)) throw FormatException('gl account $code: bad cf article $cf');
    b.writeln('    (code: ${q(code)}, accountClass: ${q(cls as String)}, normalBalance: ${q(normal as String)}, '
        'isGroup: ${flags.contains('group')}, isSystem: ${flags.contains('system')}, '
        'allowManual: ${!flags.contains('group') && !noManual.contains(code)}, isArticle: ${flags.contains('article')}, '
        'allowInExpense: ${flags.contains('allow_in_expense')}, allowInIncome: ${flags.contains('allow_in_income')}, '
        'subledger: ${q(sub as String)}, parent: ${parent == null ? 'null' : q(parent)}, '
        'cfArticle: ${cf == null ? 'null' : q(cf)}),');
  }
  b.writeln('  ];');
  b.writeln();
  b.writeln('  /// Every account code.');
  b.writeln('  static const Set<String> codes = ${setOf(codes)};');
  b.writeln('}');
  return b.toString();
}

List<String> _ruleCodes(Map<String, dynamic> j) {
  final rules = objects(j['rules'], 'gl_rules.rules');
  final codes = [for (final r in rules) str(r, 'code', 'gl_rules.rules')];
  unique(codes, 'gl_rules.rules');
  matchAll(codes, RegExp(r'^[a-z_]+\.([a-z_]+|<[a-z_]+>)$'), 'gl_rules.rules');
  return codes;
}

String _glRules(Map<String, dynamic> j) {
  final codes = _ruleCodes(j);
  final rules = objects(j['rules'], 'gl_rules.rules');
  final plain = [for (final c in codes) if (!c.contains('<')) c];
  final templates = [for (final c in codes) if (c.contains('<')) c];
  final b = StringBuffer(header('gl_rules.json', 'GL posting rule codes (FINANCIAL_LOGIC §3.3.3, ПР-ФЛ-01).'
      .replaceAll('ПР-ФЛ', 'PR-FL')));
  b.writeln('/// GL rule codes. The GL effect kind is \'gl.\' + code, its mirror');
  b.writeln('/// \'void.gl.\' + code. Used only by GL code behind build.posting_ek.');
  b.writeln('abstract final class GlRules {');
  constants(b, plain);
  b.writeln();
  b.writeln('  /// Every rule code without a template parameter.');
  b.writeln('  static const Set<String> all = ${setOf(plain)};');
  b.writeln();
  b.writeln('  /// Templates: the part in angle brackets is a parameter (`wo.<reason>`).');
  b.writeln('  static const Set<String> templates = ${setOf(templates)};');
  b.writeln();
  b.writeln('  /// Codes FIN lists that DB §5.6.5 has not accepted yet.');
  b.writeln('  static const Set<String> dbPending = ${setOf([
        for (final r in rules)
          if (r['db_pending'] == true) r['code'] as String
      ])};');
  b.writeln('}');
  return b.toString();
}

// ---------------------------------------------------------------- permissions

final _permRe = RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*){1,3}$');
const _risks = {'low', 'medium', 'high', 'critical'};
const _scopes = {'branch', 'org', 'orgOnly', 'orgOrBranch'};
const _approvals = {'none', 'overLimit', 'missingOrOverLimit'};
const _audits = {'always', 'onApproval', 'none'};
const _legacyPerms = {
  'sell', 'applyDiscount', 'voidSale', 'refund', 'openCloseShift', 'cashInOut', 'viewProducts', 'editProducts', //
  'editPrices', 'viewCost', 'stockOps', 'purchasing', 'viewCustomers', 'editCustomers', 'manageDebts',
  'managePromotions', 'viewReports', 'viewAllShifts', 'manageStaff', 'manageSettings', 'viewAudit',
};

String _permissions(Map<String, dynamic> j, Map<String, dynamic> audit) {
  final perms = objects(j['permissions'], 'permissions.permissions');
  final keys = [for (final p in perms) str(p, 'key', 'permissions.permissions')];
  unique(keys, 'permissions.permissions');
  matchAll(keys, _permRe, 'permissions.permissions');
  unique([for (final p in perms) '${p['no']}'], 'permissions numbers');
  final self = objects(j['self'], 'permissions.self');
  final selfKeys = [for (final s in self) str(s, 'key', 'permissions.self')];
  unique([...keys, ...selfKeys], 'permissions + self');
  matchAll(selfKeys, RegExp(r'^self\.[a-z_]+(\.[a-z_]+)?$'), 'permissions.self');
  final auditCodes = {
    for (final c in objects(audit['codes'], 'audit_codes.codes')) c['code'],
    for (final c in objects(audit['legacy'], 'audit_codes.legacy')) c['code'],
  };
  for (final p in perms) {
    final k = p['key'] as String;
    if (p['no'] is! int) throw FormatException('permission $k: "no" must be an integer');
    if (!RegExp(r'^M\d\d$').hasMatch(p['module'] as String? ?? '')) throw FormatException('permission $k: bad module');
    if (!_risks.contains(p['risk'])) throw FormatException('permission $k: bad risk ${p['risk']}');
    if (!_scopes.contains(p['scope'])) throw FormatException('permission $k: bad scope ${p['scope']}');
    if (!_approvals.contains(p['approval'])) throw FormatException('permission $k: bad approval ${p['approval']}');
    if (!_audits.contains(p['audit'])) throw FormatException('permission $k: bad audit ${p['audit']}');
    for (final r in strings(p['requires'], 'permission $k requires')) {
      if (!keys.contains(r)) throw FormatException('permission $k requires unknown key $r');
      if (r == k) throw FormatException('permission $k requires itself');
    }
    for (final a in strings(p['audit_codes'], 'permission $k audit_codes')) {
      if (!auditCodes.contains(a)) throw FormatException('permission $k: audit code $a is not in audit_codes.json');
    }
    matchAll(strings(p['limits'], 'permission $k limits'), _snake, 'permission $k limits');
    if (p['owner_only'] is! bool) throw FormatException('permission $k: owner_only must be a bool');
  }
  final map = objects(j['legacy_perm_map'], 'permissions.legacy_perm_map');
  final cond = objects(j['legacy_perm_conditional'], 'permissions.legacy_perm_conditional');
  final mapped = [for (final m in map) str(m, 'perm', 'legacy_perm_map')];
  unique(mapped, 'legacy_perm_map');
  if (mapped.toSet().length != _legacyPerms.length || !_legacyPerms.containsAll(mapped)) {
    throw const FormatException('legacy_perm_map must list each of the 21 v7 Perm values once');
  }
  for (final m in [...map, ...cond]) {
    for (final k in strings(m['keys'], 'legacy_perm_map keys')) {
      if (!keys.contains(k)) throw FormatException('legacy_perm_map: unknown key $k');
    }
    for (final p in strings(m['all_of'], 'legacy_perm_conditional all_of')) {
      if (!_legacyPerms.contains(p)) throw FormatException('legacy_perm_conditional: unknown Perm $p');
    }
  }
  final b = StringBuffer(header('permissions.json',
      'Tenant permission catalog of USER_ROLES_AND_PERMISSIONS §3 (+ §3.25 self.*, §3.26, §3.27, §10.2).'));
  b.writeln('/// Risk level of a permission (UR §2.4: Н/С/В/К).'.replaceAll('Н/С/В/К', 'N/S/V/K'));
  b.writeln('enum PermRisk { low, medium, high, critical }');
  b.writeln();
  b.writeln('/// Scope of a permission (UR §5.3: B, O, O*, O/B).');
  b.writeln('enum PermScope { branch, org, orgOnly, orgOrBranch }');
  b.writeln();
  b.writeln('/// Approval mode (UR §3 column «Согл.»: —, Л, П+Л).'.replaceAll('«Согл.»: —, Л, П+Л', '"approval": none, L, P+L'));
  b.writeln('enum PermApproval { none, overLimit, missingOrOverLimit }');
  b.writeln();
  b.writeln('/// Audit mode (UR §3 column audit: every action, approvals only, none).');
  b.writeln('enum PermAudit { always, onApproval, none }');
  b.writeln();
  b.writeln('/// One catalog row (UR §2.3 attributes that the catalog fixes).');
  b.writeln('typedef PermissionSpec = ({');
  b.writeln('  int no,');
  b.writeln('  String key,');
  b.writeln('  String module,');
  b.writeln('  PermRisk risk,');
  b.writeln('  PermScope scope,');
  b.writeln('  List<String> limits,');
  b.writeln('  PermApproval approval,');
  b.writeln('  PermAudit audit,');
  b.writeln('  List<String> auditCodes,');
  b.writeln('  List<String> requires,');
  b.writeln('  bool ownerOnly,');
  b.writeln('});');
  b.writeln();
  b.writeln('/// Permission keys of the tenant catalog (UR §3, rows 1-${perms.length}) and the');
  b.writeln('/// base keys self.* (§3.25). A key outside this class is a defect (DB С-13).'.replaceAll('С', 'C'));
  b.writeln('abstract final class PermKeys {');
  constants(b, keys, docs: {for (final p in perms) p['key'] as String: 'UR §3 No. ${p['no']} (${p['module']}).'});
  constants(b, selfKeys, docs: {for (final s in self) s['key'] as String: 'UR §3.25 ${s['no']}; every active user.'});
  b.writeln();
  b.writeln('  /// Every tenant catalog key (without self.*).');
  b.writeln('  static const Set<String> all = ${setOf(keys)};');
  b.writeln();
  b.writeln('  /// Base keys every active user has (cannot be switched off).');
  b.writeln('  static const Set<String> self = ${setOf(selfKeys)};');
  b.writeln('}');
  b.writeln();
  b.writeln('/// The catalog rows (UR §3) with their attributes.');
  b.writeln('abstract final class PermissionCatalog {');
  b.writeln('  static const List<PermissionSpec> all = [');
  for (final p in perms) {
    b.writeln('    (no: ${p['no']}, key: ${q(p['key'] as String)}, module: ${q(p['module'] as String)}, '
        'risk: PermRisk.${p['risk']}, scope: PermScope.${p['scope']}, '
        'limits: ${listOf(strings(p['limits'], ''))}, approval: PermApproval.${p['approval']}, '
        'audit: PermAudit.${p['audit']}, auditCodes: ${listOf(strings(p['audit_codes'], ''))}, '
        'requires: ${listOf(strings(p['requires'], ''))}, ownerOnly: ${p['owner_only']}),');
  }
  b.writeln('  ];');
  b.writeln();
  b.writeln('  /// Keys of status "new": rights without a counterpart in 1.x (UR §3,');
  b.writeln('  /// column status; UR §10.4 compares the v7 roles with the templates');
  b.writeln('  /// up to these).');
  b.writeln('  static const Set<String> newInV8 = ${setOf([for (final p in perms) if (p['status'] == 'new') p['key'] as String])};');
  b.writeln('}');
  b.writeln();
  b.writeln('/// UR §10.2: v7 `Perm` (by name) -> catalog keys, the data of the');
  b.writeln('/// role -> keys adapter. Conditional rows apply when a role has all the');
  b.writeln('/// listed Perms.');
  b.writeln('abstract final class LegacyPermMap {');
  b.writeln('  static const Map<String, List<String>> byPerm = {');
  for (final m in map) {
    b.writeln('    ${q(m['perm'] as String)}: ${listOf(strings(m['keys'], ''), indent: '      ')},');
  }
  b.writeln('  };');
  b.writeln();
  b.writeln('  static const List<({List<String> allOf, List<String> keys})> conditional = [');
  for (final m in cond) {
    b.writeln('    (allOf: ${listOf(strings(m['all_of'], ''))}, keys: ${listOf(strings(m['keys'], ''))}),');
  }
  b.writeln('  ];');
  b.writeln('}');
  return b.toString();
}

// ---------------------------------------------------------------- role templates

const _roleScopes = {'all': 'all', 'any': 'any', 'branches': 'branches', 'branches_or_all': 'branchesOrAll'};
const _v7Roles = {'manager', 'cashier', 'storekeeper'};

/// Canonical JSON of a limit parameter object (sorted keys at every level):
/// the stored `role_permissions.params_json` text.
String canonicalJson(Object? v) {
  if (v is Map) {
    final keys = v.keys.cast<String>().toList()..sort();
    return '{${keys.map((k) => '${jsonEncode(k)}:${canonicalJson(v[k])}').join(',')}}';
  }
  return jsonEncode(v);
}

String _roleTemplates(Map<String, dynamic> j, Map<String, dynamic> perms) {
  final catalog = {for (final p in objects(perms['permissions'], 'permissions.permissions')) p['key'] as String: p};
  final version = j['catalog_version'];
  if (version is! int || version < 1) throw const FormatException('role_templates.catalog_version must be >= 1');
  final templates = objects(j['templates'], 'role_templates.templates');
  final codes = [for (final t in templates) str(t, 'code', 'role_templates.templates')];
  unique(codes, 'role_templates.templates');
  matchAll(codes, RegExp(r'^[a-z][a-z0-9]*(_[a-z0-9]+)*$'), 'role_templates codes');
  final legacy = objects(j['legacy_roles'], 'role_templates.legacy_roles');
  unique([for (final l in legacy) str(l, 'v7_role', 'role_templates.legacy_roles')], 'role_templates.legacy_roles');
  final b = StringBuffer(header('role_templates.json',
      'Role templates of USER_ROLES_AND_PERMISSIONS §4 and the 1.x migration roles (§10.4; DB §3.2.2, §4.2).'));
  b.writeln('/// Scope of assignment of a template (UR §4.1): only every branch, any,');
  b.writeln('/// branches, branches or every branch.');
  b.writeln('enum RoleTemplateScope { all, any, branches, branchesOrAll }');
  b.writeln();
  b.writeln('/// One template: its permission keys with the default limit parameters');
  b.writeln('/// (canonical JSON text of `role_permissions.params_json`; null = no limit).');
  b.writeln('typedef RoleTemplateSpec = ({');
  b.writeln('  String code,');
  b.writeln('  String nameKey,');
  b.writeln('  int pinMinLength,');
  b.writeln('  RoleTemplateScope scope,');
  b.writeln('  int sortOrder,');
  b.writeln('  Map<String, String?> permissions,');
  b.writeln('});');
  b.writeln();
  b.writeln('/// A migration role "... (DreamPOS 1.x)" of the v7 role `v7Role` (UR §10.4).');
  b.writeln('typedef LegacyRoleSpec = ({String v7Role, String basedOnTemplate, String nameKey, int sortOrder});');
  b.writeln();
  b.writeln('/// `roles.template_code` values (DB §3.2.2).');
  b.writeln('abstract final class RoleTemplateCodes {');
  constants(b, codes);
  b.writeln();
  b.writeln('  static const List<String> values = ${listOf(codes)};');
  b.writeln('}');
  b.writeln();
  b.writeln('abstract final class RoleTemplates {');
  b.writeln('  /// Version of the permission catalog the templates materialize');
  b.writeln('  /// (`roles.catalog_version`).');
  b.writeln('  static const int catalogVersion = $version;');
  b.writeln();
  b.writeln('  static const List<RoleTemplateSpec> templates = [');
  for (final t in templates) {
    final code = t['code'] as String;
    final pin = t['pin_min_length'];
    if (pin is! int || pin < 4 || pin > 8) throw FormatException('template $code: pin_min_length must be 4..8');
    final scope = _roleScopes[t['scope']];
    if (scope == null) throw FormatException('template $code: bad scope ${t['scope']}');
    if (t['sort_order'] is! int) throw FormatException('template $code: sort_order must be an integer');
    final nameKey = str(t, 'name_key', 'template $code');
    final ps = t['permissions'];
    if (ps is! Map<String, dynamic> || ps.isEmpty) {
      throw FormatException('template $code: permissions must be an object');
    }
    b.writeln('    (');
    b.writeln('      code: ${q(code)},');
    b.writeln('      nameKey: ${q(nameKey)},');
    b.writeln('      pinMinLength: $pin,');
    b.writeln('      scope: RoleTemplateScope.$scope,');
    b.writeln('      sortOrder: ${t['sort_order']},');
    b.writeln('      permissions: {');
    for (final e in ps.entries) {
      final spec = catalog[e.key];
      if (spec == null) throw FormatException('template $code: unknown permission ${e.key}');
      if (spec['owner_only'] == true && code != 'owner') {
        throw FormatException('template $code: ${e.key} is owner-only (UR §3.27)');
      }
      final v = e.value;
      if (v != null) {
        if (v is! Map<String, dynamic> || v.isEmpty) {
          throw FormatException('template $code: ${e.key} params must be an object');
        }
        final limits = strings(spec['limits'], '${e.key} limits');
        for (final k in v.keys) {
          if (!limits.contains(k)) throw FormatException('template $code: ${e.key} has no limit parameter $k');
        }
      }
      b.writeln('        ${q(e.key)}: ${v == null ? 'null' : q(canonicalJson(v))},');
    }
    b.writeln('      },');
    b.writeln('    ),');
  }
  b.writeln('  ];');
  b.writeln();
  b.writeln('  static const List<LegacyRoleSpec> legacy = [');
  for (final l in legacy) {
    final v7 = l['v7_role'] as String;
    if (!_v7Roles.contains(v7)) throw FormatException('legacy role $v7: not a v7 role with a legacy form');
    final base = str(l, 'based_on_template', 'legacy role $v7');
    if (!codes.contains(base)) throw FormatException('legacy role $v7: unknown template $base');
    if (l['sort_order'] is! int) throw FormatException('legacy role $v7: sort_order must be an integer');
    b.writeln('    (v7Role: ${q(v7)}, basedOnTemplate: ${q(base)}, nameKey: ${q(str(l, 'name_key', 'legacy role $v7'))}, '
        'sortOrder: ${l['sort_order']}),');
  }
  b.writeln('  ];');
  b.writeln('}');
  return b.toString();
}

// ---------------------------------------------------------------- settings keys

const _settingScopes = {'org', 'branch', 'device'};

String _settingsKeys(Map<String, dynamic> j) {
  final keys = objects(j['keys'], 'settings_keys.keys');
  final values = [for (final k in keys) str(k, 'key', 'settings_keys.keys')];
  unique(values, 'settings_keys.keys');
  matchAll(values, RegExp(r'^[a-z][a-z0-9]*(_[a-z0-9]+)*$'), 'settings_keys.keys');
  final prefixes = strings(j['device_prefixes'], 'settings_keys.device_prefixes');
  for (final k in keys) {
    if (!_settingScopes.contains(k['scope'])) throw FormatException('setting ${k['key']}: bad scope ${k['scope']}');
    final d = k['default'];
    if (d != null && d is! String) throw FormatException('setting ${k['key']}: default must be a string or null');
    str(k, 'source', 'settings_keys.${k['key']}');
    for (final p in prefixes) {
      if ((k['key'] as String).startsWith(p) && k['scope'] != 'device') {
        throw FormatException('setting ${k['key']}: the prefix $p is device-local');
      }
    }
  }
  final b = StringBuffer(header('settings_keys.json',
      'Setting keys, scopes and defaults (DATABASE_SCHEMA §3.1.7, §5.0.10; E5_SCHEMA_FREEZE R-33).'));
  b.writeln('/// Where a setting is stored (DB §3.1.7): `settings` (organization, synced),');
  b.writeln('/// `settings` + `branch_settings` override, or `device_settings` (local).');
  b.writeln('enum SettingScope { org, branch, device }');
  b.writeln();
  b.writeln('/// The setting key registry. A key that is not listed is an organization');
  b.writeln('/// key unless it starts with one of [devicePrefixes].');
  b.writeln('abstract final class SettingKeyRegistry {');
  constants(b, values, docs: {for (final k in keys) k['key'] as String: '${k['scope']}; ${k['source']}'});
  b.writeln();
  b.writeln('  /// Every registry key.');
  b.writeln('  static const Set<String> all = ${setOf(values)};');
  b.writeln();
  b.writeln('  /// Prefixes of device-local keys (sync bookkeeping, UI, printer, hardware, backups).');
  b.writeln('  static const List<String> devicePrefixes = ${listOf(prefixes)};');
  b.writeln();
  b.writeln('  /// Scope of each registry key.');
  b.writeln('  static const Map<String, SettingScope> scopes = {');
  for (final k in keys) {
    b.writeln('    ${q(k['key'] as String)}: SettingScope.${k['scope']},');
  }
  b.writeln('  };');
  b.writeln();
  b.writeln('  /// Value of an absent key (keys without a registry default are absent here).');
  b.writeln('  static const Map<String, String> defaults = {');
  for (final k in keys) {
    if (k['default'] != null) b.writeln('    ${q(k['key'] as String)}: ${q(k['default'] as String)},');
  }
  b.writeln('  };');
  b.writeln('}');
  return b.toString();
}
