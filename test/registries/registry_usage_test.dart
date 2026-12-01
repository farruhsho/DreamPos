// Registry <-> lib/ (DEVELOPMENT_ROADMAP §3.1, layer c): the values the v7
// code writes or reads are registry values, written through the generated
// constants, and the few v7 values outside the canon (legacy aliases) appear
// only at the sites the registry lists for them.
//
// UR §12.3 names this check test/arch/audit_codes_test.dart; it lives here
// next to the other registry tests.
import 'dart:convert';
import 'dart:io';

import 'package:dreampos/core/db/sync_tables.dart';
import 'package:dreampos/core/design/status/dd_status.dart';
import 'package:dreampos/core/registries/registries.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m22_data/data/conflict_text.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../architecture/arch_scan.dart';

Map<String, dynamic> _json(String name) =>
    jsonDecode(File('docs/phase0/registries/$name.json').readAsStringSync()) as Map<String, dynamic>;

/// Source without `//` comments (string contents are kept).
String stripComments(String text) => text.split('\n').map((l) {
      final i = l.indexOf('//');
      if (i < 0) return l;
      final before = l.substring(0, i);
      final quotes = "'".allMatches(before).length + '"'.allMatches(before).length;
      return quotes.isEven ? before : l;
    }).join('\n');

/// End index of the first argument of a call whose '(' ends at [start].
int firstArgEnd(String text, int start) {
  var depth = 0;
  String? quote;
  for (var i = start; i < text.length; i++) {
    final c = text[i];
    if (quote != null) {
      if (c == r'\') {
        i++;
      } else if (c == quote) {
        quote = null;
      }
    } else if (c == "'" || c == '"') {
      quote = c;
    } else if ('([{'.contains(c)) {
      depth++;
    } else if (')]}'.contains(c)) {
      if (depth == 0) return i;
      depth--;
    } else if (c == ',' && depth == 0) {
      return i;
    }
  }
  return text.length;
}

final _literal = RegExp(r'''(['"])((?:\\.|(?!\1).)*)\1''');

final _auditCode = RegExp(r'^[a-z_]+(\.[a-z_]+)+$');

/// Text of the arguments of a call whose '(' ends at [start] (balanced parentheses).
String callArgs(String code, int start) {
  var depth = 1, i = start;
  while (i < code.length && depth > 0) {
    if (code[i] == '(') depth++;
    if (code[i] == ')') depth--;
    i++;
  }
  return code.substring(start, i);
}

/// String literals inside the first argument of every `<call>(` in [f]:
/// `file:line: literal`.
List<({String where, String value})> firstArgLiterals(SourceFile f, RegExp call) {
  final code = stripComments(f.text);
  final out = <({String where, String value})>[];
  for (final m in call.allMatches(code)) {
    final arg = code.substring(m.end, firstArgEnd(code, m.end));
    for (final l in _literal.allMatches(arg)) {
      out.add((where: '${f.path}:${'\n'.allMatches(code.substring(0, m.start)).length + 1}', value: l[2]!));
    }
  }
  return out;
}

/// Files of lib/ that mention [identifier] outside comments.
Set<String> filesUsing(List<SourceFile> files, String identifier) => {
      for (final f in files)
        if (RegExp('\\b${RegExp.escape(identifier)}\\b').hasMatch(stripComments(f.text))) f.path,
    };

/// `/// <column>: a | b | c` doc comment right above `class <name>` in tables.dart.
Set<String> tableComment(String tables, String className, String column) {
  final lines = tables.split('\n');
  final i = lines.indexWhere((l) => l.startsWith('class $className '));
  expect(i, greaterThan(0), reason: 'class $className not found in tables.dart');
  var j = i - 1;
  while (j >= 0 && !lines[j].startsWith('///')) {
    j--;
  }
  final doc = <String>[];
  while (j >= 0 && lines[j].startsWith('///')) {
    doc.insert(0, lines[j].substring(3).trim());
    j--;
  }
  final text = doc.join(' ');
  final m = RegExp('$column: ([a-z_ |]+)').firstMatch(text);
  expect(m, isNotNull, reason: 'no "$column:" comment above $className');
  return {
    for (final w in m![1]!.split('|')) if (w.trim().isNotEmpty) w.trim().split(' ').first,
  };
}

void main() {
  final root = Directory.current.path;
  final files = libSources(root);
  // the drift schema, one file per DB section since E5 G1b
  final tables = [
    for (final f in (Directory('$root/lib/core/db/tables').listSync().whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path))))
      f.readAsStringSync(),
  ].join('\n');

  group('audit codes', () {
    test('db.audit(...) and AuditRecord(...) take catalog constants; every cash kind has its code', () {
      // E4: the shift posters write `cash.<kind>` through a constant map
      // (shift_posters.dart `_cashAuditCodes`) instead of the interpolated
      // 'cash.$kind' of the pre-engine ShiftService.
      final raw = [for (final f in files) ...firstArgLiterals(f, RegExp(r'\.audit\(|\bAuditRecord\('))];
      final problems = [
        for (final r in raw) '${r.where}: raw audit code "${r.value}" (use AuditCodes.* / LegacyAuditCodes.*)',
      ];
      // kind is a cash_movements.kind value: each has a UR §12.3 code.
      for (final k in tableComment(tables, 'CashMovements', 'kind')) {
        if (!AuditCodes.all.contains('cash.$k')) problems.add('cash_movements.kind $k: cash.$k is not a UR §12.3 code');
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });

    test('audit_log.action is queried with constants', () {
      final raw = [
        for (final f in files)
          for (final r in firstArgLiterals(f, RegExp(r'\.action\s*\.\s*(?:equals|isIn|like)\(')))
            // a group prefix such as '${f.group}%' is not a code
            if (_auditCode.hasMatch(r.value)) r,
      ];
      expect(raw, isEmpty, reason: raw.map((r) => '${r.where}: ${r.value}').join('\n'));
    });

    test('legacy audit codes appear only at their registry sites', () {
      final reg = _json('audit_codes');
      final problems = <String>[];
      for (final l in [...reg['legacy'] as List, ...reg['legacy_label_only'] as List]) {
        final code = l['code'] as String;
        final id = 'LegacyAuditCodes.${_ident(code)}';
        final used = filesUsing(files, id);
        final sites = {...(l['sites'] as List).cast<String>()};
        for (final f in used.difference(sites)) {
          problems.add('$f uses $id ($code); allowed only in ${sites.join(', ')} (audit_codes.json legacy)');
        }
        for (final s in sites.difference(used)) {
          problems.add('$s no longer uses $id: remove it from sites in audit_codes.json (ratchet)');
        }
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  });

  group('error codes', () {
    test('BusinessException codes are registry constants', () {
      final problems = <String>[];
      final call = RegExp(r'\bBusinessException\(');
      for (final f in files) {
        final code = stripComments(f.text);
        for (final m in call.allMatches(code)) {
          final args = callArgs(code, m.end);
          final c = RegExp(r'''\bcode:\s*['"]([^'"]*)['"]''').firstMatch(args);
          if (c != null) problems.add('${f.path}: raw code "${c[1]}" (use ErrorCodes.*)');
        }
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });

    test('legacy codes and emitted synonyms appear only at their registry sites', () {
      final reg = _json('error_codes');
      final problems = <String>[];
      void check(List<dynamic> entries, String cls) {
        for (final l in entries) {
          final id = '$cls.${_ident(l['code'] as String)}';
          final used = filesUsing(files, id);
          final sites = {...(l['sites'] as List).cast<String>()};
          for (final f in used.difference(sites)) {
            problems.add('$f uses $id; allowed only in ${sites.join(', ')} (error_codes.json)');
          }
          for (final s in sites.difference(used)) {
            problems.add('$s no longer uses $id: remove it from error_codes.json (ratchet)');
          }
        }
      }

      check(reg['legacy'] as List, 'LegacyErrorCodes');
      check(reg['synonym_emitters'] as List, 'ErrorCodeSynonyms');
      final otherSynonyms = ErrorCodes.synonyms.keys
          .where((s) => !(reg['synonym_emitters'] as List).any((e) => e['code'] == s))
          .map((s) => 'ErrorCodeSynonyms.${_ident(s)}');
      for (final id in otherSynonyms) {
        final used = filesUsing(files, id);
        if (used.isNotEmpty) problems.add('${used.join(', ')} emit $id: new code emits the key, not a synonym');
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  });

  group('effect ids', () {
    test('effectId(...) is called with a legacy kind constant only', () {
      final problems = <String>[];
      for (final f in files) {
        if (f.path == 'lib/core/db/database.dart') continue; // the definition
        final code = stripComments(f.text);
        for (final m in RegExp(r'\beffectId\(').allMatches(code)) {
          final arg = code.substring(m.end, firstArgEnd(code, m.end)).trim();
          if (!RegExp(r'^LegacyEffectKinds\.\w+$').hasMatch(arg)) {
            problems.add('${f.path}: effectId($arg, ...) - only the 4 legacy kinds keep this formula; '
                'new effects use effectKey() (lib/core/ids/effect_key.dart)');
          }
        }
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });

    test('v7 journal column values are registry values (tables.dart)', () {
      // E5 G4: `stock_movements` has its v8 shape (DB §3.4.1 closed list;
      // the v7 values are a subset of it)
      expect(tableComment(tables, 'StockMovements', 'type'), JournalColumnKinds.stockMovementTypes);
      expect(JournalColumnKinds.stockMovementTypes.containsAll(JournalColumnKinds.stockMovementTypesV7.difference({'transfer'})),
          isTrue);
      expect(tableComment(tables, 'CustomerLedger', 'kind'), JournalColumnKinds.customerLedgerV7);
      // E5 G5: `supplier_ledger` has its v8 shape (DB §3.5.8 closed list; the
      // v7 values are a subset of it)
      expect(tableComment(tables, 'SupplierLedger', 'kind'), JournalColumnKinds.supplierLedger);
      expect(JournalColumnKinds.supplierLedger.containsAll(JournalColumnKinds.supplierLedgerV7), isTrue);
      for (final k in tableComment(tables, 'CashMovements', 'kind')) {
        expect(MoneyEffectKinds.all, contains('cash.$k'), reason: 'cash_movements.kind $k has no money kind cash.$k');
      }
    });
  });

  group('conflict kinds', () {
    test('no raw kind literal is written to or read from sync_conflicts', () {
      final problems = <String>[];
      for (final f in files) {
        final code = stripComments(f.text);
        for (final m in RegExp(r'SyncConflictsCompanion(?:\.insert)?\(').allMatches(code)) {
          if (RegExp(r'''\bkind:\s*['"]''').hasMatch(callArgs(code, m.end))) {
            problems.add('${f.path}: raw conflict kind');
          }
        }
        // `.kind.equals('x')` also queries ledger kinds: flag conflict kinds only.
        for (final m in RegExp(r'''\.kind\s*\.\s*equals\(\s*['"]([a-z_]+)['"]''').allMatches(code)) {
          if (ConflictKinds.all.contains(m[1])) {
            problems.add('${f.path}:${'\n'.allMatches(code.substring(0, m.start)).length + 1}: raw conflict kind ${m[1]}');
          }
        }
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });

    test('every kind v7 writes has its own label in conflict_text.dart', () {
      final l = lookupAppLocalizations(const Locale('ru'));
      final other = l.syncConflictKindOther;
      final missing = [
        for (final k in ConflictKinds.existing)
          if (ConflictText.kindLabel(l, k) == other) k,
      ];
      expect(missing, isEmpty, reason: 'kinds with status exists/partial in DB §5.10.7 but no label');
    });
  });

  group('statuses', () {
    test('DdStatus codes == the DB §1.8 lifecycle of the registry', () {
      expect([for (final s in DdStatus.values) if (s != DdStatus.unknown) s.code], DocStatuses.generic);
    });

    test('sync_tables.dart sticky / initial / stat statuses match the registry', () {
      expect({for (final e in stickyStatus.entries) e.key: e.value.value}, DocStatuses.sticky);
      expect(initialStatus, DocStatuses.initial);
      expect(statStatuses, DocStatuses.stat);
    });

    test('v7 status columns of tables.dart are registry values', () {
      const classes = {
        'sales': 'Sales',
        'gift_card_sales': 'GiftCardSales',
        'goods_receipts': 'GoodsReceipts',
        'inventory_counts': 'InventoryCounts',
        'purchase_orders': 'PurchaseOrders',
        'shifts': 'Shifts',
        'gift_cards': 'GiftCards',
        'warranty_claims': 'WarrantyClaims',
      };
      expect(classes.keys.toSet(), DocStatuses.v7.keys.toSet());
      // E5 G5: the receipts, counts and orders have their v8 status lists
      // (the v7 values are a subset of them)
      const v8Shaped = {'goods_receipts', 'inventory_counts', 'purchase_orders'};
      for (final e in classes.entries) {
        final v8 = v8Shaped.contains(e.key);
        expect(tableComment(tables, e.value, 'status'), v8 ? DocStatuses.v8[e.key] : DocStatuses.v7[e.key], reason: e.key);
        if (v8) expect(DocStatuses.v8[e.key]!.containsAll(DocStatuses.v7[e.key]!), isTrue, reason: e.key);
      }
    });
  });

  group('scanner', () {
    test('first-argument literals and comments', () {
      List<String> scan(String code) =>
          [for (final r in firstArgLiterals(SourceFile('lib/x.dart', code), RegExp(r'\.audit\('))) r.value];
      expect(scan("db.audit('a.b', details: 'x');"), ['a.b']);
      expect(scan("db.audit(ok ? 'a.b' : 'a.c', userId: u);"), ['a.b', 'a.c']);
      expect(scan('db.audit(AuditCodes.authLogin);'), isEmpty);
      expect(scan("// db.audit('a.b');"), isEmpty);
      expect(scan("db.audit(\n  'a.b',\n  userId: x);"), ['a.b']);
    });

    test('table comments', () {
      const t = '/// Cash. kind: pay_in | pay_out\nclass CashMovements extends Table {}\n'
          '/// status: completed | voided | held (parked)\nclass Sales extends Table {}\n';
      expect(tableComment(t, 'CashMovements', 'kind'), {'pay_in', 'pay_out'});
      expect(tableComment(t, 'Sales', 'status'), {'completed', 'voided', 'held'});
    });
  });
}

String _ident(String v) {
  final ps = v.split(RegExp(r'[._]')).where((p) => p.isNotEmpty).toList();
  return ps.first + ps.skip(1).map((p) => p[0].toUpperCase() + p.substring(1)).join();
}
