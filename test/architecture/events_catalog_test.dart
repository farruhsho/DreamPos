// Domain event catalog (MM §7.2, §8.5).
//
// The catalog is the table of MM §7.2; in code it becomes constants in
// lib/core/events/event_names.dart, and every published event name must be
// one of them. Schema v7 has no events yet: the outbox table, EventOutbox,
// the dispatcher and subscribers come with schema v8 in Э4/Э5, so there are
// no publishers. The constants exist since E3 and cover the whole table.
//
// TODO(E4): when EventOutbox lands, keep this test as is; it starts checking
// the publishers.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'arch_scan.dart';

final _eventName = RegExp(r'^[a-z_]+(\.[a-z_]+)+$');
const _docPath = 'docs/phase0/COMPLETE_MODULE_MAP.md';

/// Event names of MM §7.2: backticked names in the first column of the table.
List<String> docCatalog(String text) {
  final lines = text.split('\n');
  final start = lines.indexWhere((l) => l.startsWith('### 7.2'));
  if (start < 0) return const [];
  final out = <String>[];
  for (final l in lines.skip(start + 1)) {
    if (l.startsWith('## ') || l.startsWith('### ')) break;
    if (!l.startsWith('| `')) continue;
    final first = l.split('|')[1];
    out.addAll(RegExp(r'`([^`]+)`').allMatches(first).map((m) => m[1]!));
  }
  return out;
}

/// String constants of the code catalog.
Map<String, String> codeCatalog(String? text) {
  if (text == null) return const {};
  return {
    for (final m in RegExp(r'''const\s+(?:String\s+)?(\w+)\s*=\s*['"]([^'"]+)['"]''')
        .allMatches(text))
      m[1]!: m[2]!,
  };
}

/// Event names published as raw string literals: `<file>: <name>`.
List<String> rawPublishers(RegExp pattern, List<SourceFile> files) => [
      for (final f in files)
        for (final m in pattern.allMatches(f.text)) '${f.path}: ${m[2]}',
    ];

void main() {
  final root = Directory.current.path;
  final rules = ArchRules.load(root);
  final events = rules.json['events'] as Map<String, dynamic>;
  final catalogPath = (events['code_catalog'] as String).split(' ').first;
  final publisher = RegExp(events['publisher_pattern'] as String);
  final doc = docCatalog(File('$root/$_docPath').readAsStringSync());
  final catalogFile = File('$root/$catalogPath');
  final code = codeCatalog(catalogFile.existsSync() ? catalogFile.readAsStringSync() : null);

  test('MM §7.2 catalog is readable, unique and well-named', () {
    expect(doc, isNotEmpty, reason: 'no event names found under "### 7.2" in $_docPath');
    final dup = {for (final n in doc) if (doc.where((x) => x == n).length > 1) n};
    expect(dup, isEmpty, reason: 'duplicate events in MM §7.2: ${dup.join(', ')}');
    final bad = doc.where((n) => !_eventName.hasMatch(n)).toList();
    expect(bad, isEmpty,
        reason: 'event names must match ${_eventName.pattern} (entity.verb_past): ${bad.join(', ')}');
  });

  test('code catalog ($catalogPath) is a subset of MM §7.2', () {
    expect(catalogFile.existsSync(), isTrue, reason: '$catalogPath is missing');
    final problems = [
      for (final e in code.entries)
        if (!_eventName.hasMatch(e.value))
          '${e.key} = "${e.value}": name must match ${_eventName.pattern}'
        else if (!doc.contains(e.value))
          '${e.key} = "${e.value}": not in MM §7.2; add it to the catalog table there first',
    ];
    final values = code.values.toList();
    for (final v in values.toSet()) {
      if (values.where((x) => x == v).length > 1) problems.add('"$v" is defined twice');
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
    final missing = doc.where((n) => !values.contains(n)).toList();
    expect(missing, isEmpty, reason: 'MM §7.2 events without a constant in $catalogPath: ${missing.join(', ')}');
  });

  test('events are published through catalog constants only', () {
    final raw = rawPublishers(publisher, libSources(root));
    expect(raw, isEmpty,
        reason: 'event names published as string literals:\n  ${raw.join('\n  ')}\n'
            'Use a constant from $catalogPath (and add the event to MM §7.2 if it is new).');
  });

  group('scanner', () {
    test('reads names from a §7.2-like table', () {
      const md = '### 7.2 Каталог\n\n| Событие | x |\n|---|---|\n'
          '| `a.b` / `a.c_d` | M01 |\n| `e.f` | `not.this` |\n\n## §8\n| `g.h` | x |\n';
      expect(docCatalog(md), ['a.b', 'a.c_d', 'e.f']);
    });

    test('finds raw literal publishers, not constants', () {
      List<String> scan(String code) => rawPublishers(publisher, [SourceFile('lib/x.dart', code)]);
      expect(scan("outbox.add('sale.completed', p);"), ['lib/x.dart: sale.completed']);
      expect(scan("EventOutbox.publish(name: 'sale.completed')"), ['lib/x.dart: sale.completed']);
      expect(scan("DomainEvent('stock.moved', {})"), ['lib/x.dart: stock.moved']);
      expect(scan('outbox.add(EventNames.saleCompleted, p);'), isEmpty);
      expect(codeCatalog("const saleCompleted = 'sale.completed';"),
          {'saleCompleted': 'sale.completed'});
    });
  });
}
