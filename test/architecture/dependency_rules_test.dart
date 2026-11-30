// Module dependency rules (MM §8.2, §8.5; SA §2.2, §2.7).
//
// Rules are data in test/architecture/architecture_rules.json: the module
// table (which module may call which), and the layer rules (core does not
// import modules, domain/ is pure, application/ has no widgets, data/ imports
// core only, ...). The test parses the import/export directives of every
// lib/**.dart file and applies them.
//
// Existing violations are frozen in tool/arch_allow.txt (ratchet: counts may
// only go down). A new import that breaks a rule fails with the list of
// offending lines and what to do about them.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'arch_scan.dart';

const _hints = {
  'core-no-upward': 'lib/core/ is the shared kernel and must not import lib/modules/, '
      'lib/features/ or lib/app/. Move the code that needs the module into that module, or wire '
      'it in the composition root under lib/app/ (MM §8.3, SA §2.2).',
  'domain-root-no-upward': 'lib/domain/ holds cross-module domain types only and must not '
      'import modules, features or the app shell (SA §2.2).',
  'modules-no-ui': 'lib/modules/ must not import screens (lib/features/) or the app shell '
      '(lib/app/). Expose a provider/service from the module and let the screen call it (SA §2.2).',
  'module-calls': 'This module may not call that module (MM §8.2). Call an allowed module, '
      'move the code to the module that owns it, or invert the dependency (the lower module '
      'publishes an event / exposes a port). If MM §8.2 itself changed, update "may_call" in '
      '$rulesPath in the same change.',
  'domain-pure': 'domain/ is pure Dart + drift transactions: no Flutter, Riverpod, PDF, design '
      'tokens or widgets (SA §2.2). Move formatting/colour/widget helpers to application/ or '
      'to the screen in lib/features/.',
  'application-no-widgets': 'application/ has no widgets or BuildContext (SA §2.2). Return data '
      'and let lib/features/ render it; pure helpers from lib/core/widgets/ belong in core '
      '(e.g. a formatting library without Flutter).',
  'data-core-only': 'data/ (repositories, queries) imports lib/core/ and its own data/ only, no '
      'business rules or UI (SA §2.2). Move the rule into domain/ and call it from '
      'application/, or move the shared type into lib/core/ or lib/domain/.',
  'features-no-module-data': 'Screens call application/ providers, not data/ directly (MM §8.1 p.5).',
  'features-isolation': 'lib/features/<a> must not import lib/features/<b> (SA §2.7); shared '
      'widgets go to lib/core/design/ or lib/core/widgets/.',
};

void main() {
  final root = Directory.current.path;
  final rules = ArchRules.load(root);
  final files = libSources(root);
  final counts = scanDependencies(rules, files);
  final allow = parseAllowFile(File('$root/$allowPath').readAsStringSync());
  final knownRules = {...rules.layerRules.map((r) => r.id), 'table-ownership'};

  group('rules file', () {
    test('$rulesPath: module table is consistent', () {
      final problems = <String>[];
      final folders = <String>{};
      for (final m in rules.modules.values) {
        if (!RegExp(r'^M\d\d$').hasMatch(m.id)) problems.add('${m.id}: id must be Mnn');
        if (!m.folder.startsWith('m${m.id.substring(1)}_')) {
          problems.add('${m.id}: folder "${m.folder}" must start with m${m.id.substring(1)}_');
        }
        if (!folders.add(m.folder)) problems.add('${m.id}: folder "${m.folder}" used twice');
        for (final c in m.mayCall) {
          if (!rules.modules.containsKey(c)) problems.add('${m.id}: may_call has unknown $c');
          if (c == m.id) problems.add('${m.id}: may_call lists itself');
        }
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });

    test('every folder under lib/modules/ is a module of $rulesPath', () {
      final unknown = {
        for (final f in files)
          if (rules.unknownModuleFolder(f.path) != null) rules.unknownModuleFolder(f.path)!,
      };
      expect(unknown, isEmpty,
          reason: 'lib/modules/ folders without a module entry: ${unknown.join(', ')}.\n'
              'Use the MM §8.4 folder name (mNN_<name>) or add the module to "modules" in $rulesPath.');
    });

    test('$allowPath parses and names known rules', () {
      expect(allow.errors, isEmpty, reason: allow.errors.join('\n'));
      final unknown = {...allow.entries.keys, ...allow.tracked.keys}.difference(knownRules);
      expect(unknown, isEmpty, reason: 'unknown rules in $allowPath: ${unknown.join(', ')}');
      final missingTracked = [
        for (final r in rules.layerRules)
          if (!r.enforced && !allow.tracked.containsKey(r.id))
            'tracked ${r.id} ${total(counts[r.id]!)}',
      ];
      expect(missingTracked, isEmpty, reason: 'add to $allowPath:\n${missingTracked.join('\n')}');
      final wronglyTracked = [
        for (final r in rules.layerRules)
          if (r.enforced && allow.tracked.containsKey(r.id)) r.id,
      ];
      expect(wronglyTracked, isEmpty,
          reason: 'enforced rules need per-line entries, not "tracked": $wronglyTracked');
    });
  });

  for (final rule in rules.layerRules) {
    test('architecture ${rule.id}${rule.enforced ? '' : ' (tracked)'} does not grow', () {
      final now = counts[rule.id]!;
      if (!rule.enforced) {
        final base = allow.tracked[rule.id];
        final n = total(now);
        if (base != null && n != base) {
          // ignore: avoid_print
          print('architecture ${rule.id} (tracked, not enforced): $n, baseline $base. '
              '${n < base ? 'Lower it in $allowPath: "tracked ${rule.id} $n"' : 'Grew; '
                  '${_hints[rule.id] ?? ''}'}');
        }
        return;
      }
      final problems = ratchet(rule.id, now, allow.entries[rule.id] ?? const {});
      expect(problems, isEmpty, reason: _report(rules, rule, problems));
    });
  }

  group('scanner', () {
    test('resolves relative and package URIs', () {
      expect(resolveUri('lib/features/pos/a.dart', '../../core/money.dart'), 'lib/core/money.dart');
      expect(resolveUri('lib/a/b.dart', './c.dart'), 'lib/a/c.dart');
      expect(resolveUri('lib/a/b.dart', 'package:dreampos/core/x.dart'), 'lib/core/x.dart');
      expect(resolveUri('lib/a/b.dart', 'package:flutter/material.dart'),
          'package:flutter/material.dart');
      expect(resolveUri('lib/a/b.dart', 'dart:io'), 'dart:io');
    });

    test('glob prefixes match whole segments', () {
      expect(globPrefixMatch('lib/modules/m08_pos/domain/x.dart', 'lib/modules/*/domain/'), isTrue);
      expect(globPrefixMatch('lib/modules/m08_pos/data/x.dart', 'lib/modules/*/domain/'), isFalse);
      expect(globPrefixMatch('lib/core/theme.dart', 'lib/core/theme.dart'), isTrue);
      expect(globPrefixMatch('lib/core/theme_x.dart', 'lib/core/theme.dart'), isFalse);
      expect(globPrefixMatch('lib/core/db/x.dart', 'lib/core/'), isTrue);
    });

    test('module of a path', () {
      expect(rules.moduleOf('lib/modules/m08_pos/domain/sale_service.dart'), 'M08');
      expect(rules.moduleOf('lib/features/pos/pos_screen.dart'), isNull);
      expect(rules.unknownModuleFolder('lib/modules/m99_x/a.dart'), 'm99_x');
    });

    test('finds a forbidden module call, a core upward import and an impure domain', () {
      final fake = [
        SourceFile('lib/modules/m04_catalog/domain/a.dart',
            "import 'package:flutter/material.dart';\n"
            "import '../../m08_pos/domain/sale_service.dart' show X;\n"
            "import '../../m03_access/domain/pin.dart';\n"
            "part 'a.g.dart';\n"),
        SourceFile('lib/core/money.dart', "import 'package:dreampos/modules/m08_pos/domain/t.dart';\n"),
        SourceFile('lib/modules/m10_crm/data/r.dart',
            "import 'other_repo.dart';\nimport '../domain/customer_logic.dart';\n"),
      ];
      final c = scanDependencies(rules, fake);
      expect(c['module-calls']!.keys,
          ['lib/modules/m04_catalog/domain/a.dart -> lib/modules/m08_pos/domain/sale_service.dart']);
      expect(c['domain-pure']!.keys,
          ['lib/modules/m04_catalog/domain/a.dart -> package:flutter/material.dart']);
      expect(c['core-no-upward']!.keys,
          ['lib/core/money.dart -> lib/modules/m08_pos/domain/t.dart']);
      expect(c['data-core-only']!.keys,
          ['lib/modules/m10_crm/data/r.dart -> lib/modules/m10_crm/domain/customer_logic.dart']);
    });

    test('ratchet: new and grown entries fail, smaller ones pass', () {
      expect(ratchet('x', {'a': 1}, {'a': 1}, quiet: true), isEmpty);
      expect(ratchet('x', {'a': 1}, {'a': 2}, quiet: true), isEmpty);
      expect(ratchet('x', {'a': 2}, {'a': 1}, quiet: true), hasLength(1));
      expect(ratchet('x', {'b': 1}, {'a': 1}, quiet: true), hasLength(1));
    });
  });
}

String _report(ArchRules rules, LayerRule rule, List<String> problems) {
  final b = StringBuffer()
    ..writeln('Architecture rule "${rule.id}" (${rule.src}) has new violations:')
    ..writeln();
  for (final p in problems) {
    b.writeln('  $p');
    if (rule.kind == 'module_edges') {
      final m = RegExp(r'(lib/modules/\S+) -> (lib/modules/\S+)$').firstMatch(p);
      if (m != null) {
        final from = rules.moduleOf(m[1]!)!, to = rules.moduleOf(m[2]!)!;
        final allowed = rules.modules[from]!.mayCall;
        b.writeln('       $from (${rules.modules[from]!.folder}) -> $to '
            '(${rules.modules[to]!.folder}); $from may call only: '
            '${allowed.isEmpty ? '(nothing, level ${rules.modules[from]!.level})' : allowed.join(', ')}');
      }
    }
  }
  b
    ..writeln()
    ..writeln('How to fix: ${_hints[rule.id] ?? 'see ${rule.src}.'}')
    ..writeln('Baselines in $allowPath may only go down; adding a line there needs an '
        'architecture review (and a reason in the commit message).');
  return b.toString();
}
