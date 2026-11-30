// Table ownership (MM §3.1 "Проверка полноты", §8.5).
//
// Every drift table of AppDatabase has exactly one owning module
// ("tables.owners" in test/architecture/architecture_rules.json). Only the
// owner writes to it: drift into/update/delete/insert... calls and raw
// INSERT/UPDATE/DELETE SQL in string literals are counted in every other
// file. lib/core/db/ (schema, migrations, triggers, AppDatabase helpers) and
// lib/modules/m22_data/ (sync apply, backup restore) are exempt.
//
// Existing violations are frozen in tool/arch_allow.txt (ratchet).
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'arch_scan.dart';

void main() {
  final root = Directory.current.path;
  final rules = ArchRules.load(root);
  final files = libSources(root);
  final allow = parseAllowFile(File('$root/$allowPath').readAsStringSync());

  test('every drift table has exactly one owning module', () {
    final declared = driftTables(root); // accessor -> sql name
    final owners = {for (final t in rules.tables) t.accessor: t};
    final problems = <String>[
      for (final e in declared.entries)
        if (!owners.containsKey(e.key))
          'table ${e.value} (db.${e.key}) has no owner: add "${e.value}": ["Mnn", "${e.key}"] '
              'to tables.owners in $rulesPath (owner per MM §3.1)',
      for (final t in rules.tables)
        if (!declared.containsKey(t.accessor))
          'tables.owners lists ${t.sqlName} (db.${t.accessor}), which is not a table of '
              'AppDatabase any more: remove or rename it',
      for (final t in rules.tables)
        if (declared.containsKey(t.accessor) && declared[t.accessor] != t.sqlName)
          'tables.owners: db.${t.accessor} is "${declared[t.accessor]}" in SQL, not "${t.sqlName}"',
      for (final t in rules.tables)
        if (!rules.modules.containsKey(t.owner)) '${t.sqlName}: unknown owner module ${t.owner}',
    ];
    final accessors = rules.tables.map((t) => t.accessor).toList();
    for (final a in accessors.toSet()) {
      if (accessors.where((x) => x == a).length > 1) problems.add('db.$a has more than one owner');
    }
    expect(declared, isNotEmpty, reason: 'no tables found in lib/core/db/database.g.dart');
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('tables are written only by their owning module (does not grow)', () {
    final now = scanTableWrites(rules, files)['table-ownership']!;
    final problems = ratchet('table-ownership', now, allow.entries['table-ownership'] ?? const {});
    final owners = {for (final t in rules.tables) t.sqlName: t};
    final b = StringBuffer()
      ..writeln('Writes to a table from outside its owning module (MM §3.1, §8.5):')
      ..writeln();
    for (final p in problems) {
      b.writeln('  $p');
      final m = RegExp(r' writes (\w+)$').firstMatch(p);
      final t = m == null ? null : owners[m[1]!];
      if (t != null) {
        b.writeln('       owner ${t.owner}: call its service in '
            'lib/modules/${rules.modules[t.owner]!.folder}/ instead of writing db.${t.accessor}');
      }
    }
    b
      ..writeln()
      ..writeln('How to fix: go through the owning module (domain/ service or application/ '
          'provider). Schema, migrations and triggers belong in lib/core/db/. If the owner in '
          'MM §3.1 changed, update tables.owners in $rulesPath.')
      ..writeln('Baselines in $allowPath may only go down.');
    expect(problems, isEmpty, reason: b.toString());
  });

  group('scanner', () {
    final probe = ArchRules.load(root);
    List<String> writes(String path, String code) =>
        scanTableWrites(probe, [SourceFile(path, code)])['table-ownership']!.keys.toList();

    test('drift writes from a non-owner are found', () {
      const f = 'lib/modules/m08_pos/domain/x.dart';
      expect(writes(f, 'await db.into(db.customers).insert(c);'), ['$f writes customers']);
      expect(writes(f, '(db.update(db.customers)..where(w)).write(c);'), ['$f writes customers']);
      expect(writes(f, 'await (delete(customers)..where(w)).go();'), ['$f writes customers']);
      expect(writes(f, "await db.customStatement('UPDATE customers SET x = 1');"),
          ['$f writes customers']);
      expect(writes(f, "customUpdate('insert or replace into gift_cards (id) values (1)');"),
          ['$f writes gift_cards']);
    });

    test('reads, owners, comments and exempt folders are not writes', () {
      expect(writes('lib/modules/m08_pos/domain/x.dart', 'db.select(db.customers).get();'), isEmpty);
      expect(writes('lib/modules/m08_pos/domain/x.dart', 'into(db.customersArchive)'), isEmpty);
      expect(writes('lib/modules/m10_crm/data/x.dart', 'into(db.customers).insert(c);'), isEmpty);
      expect(writes('lib/modules/m08_pos/domain/x.dart', '  // into(db.customers)'), isEmpty);
      expect(writes('lib/core/db/database.dart', 'into(customers).insert(c);'), isEmpty);
      expect(writes('lib/modules/m22_data/data/x.dart', 'into(db.customers).insert(c);'), isEmpty);
      expect(writes('lib/features/x/y.dart', "customSelect('SELECT * FROM customers')"), isEmpty);
    });
  });
}
