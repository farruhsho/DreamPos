// Registry <-> documents (DEVELOPMENT_ROADMAP §3.1 «тест сверки», layer a):
// docs/phase0/registries/*.json hold exactly what the source documents say.
// The extractors are ports of tool/doc_registry_check.py (the Э1 document
// checker) plus the tables that checker does not read. A failure names the
// document line, so the fix is: change the document, then the JSON, then
// run tool/gen_registries.dart.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _dir = 'docs/phase0';

List<String> doc(String name) => File('$_dir/$name').readAsStringSync().replaceAll('\r\n', '\n').split('\n');

Map<String, dynamic> reg(String name) =>
    jsonDecode(File('$_dir/registries/$name.json').readAsStringSync()) as Map<String, dynamic>;

/// Lines from the first match of [start] up to (not including) the first
/// later match of [stop], with 1-based line numbers.
List<(int, String)> section(List<String> lines, RegExp start, RegExp stop) {
  final out = <(int, String)>[];
  var on = false;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (!on && start.hasMatch(l)) {
      on = true;
    } else if (on && stop.hasMatch(l)) {
      break;
    }
    if (on) out.add((i + 1, l));
  }
  return out;
}

/// The lines under a heading that starts with [heading], up to the next
/// heading of the same or a higher level (or, for a bold «**…» anchor, the
/// next heading of any level).
List<(int, String)> under(List<String> lines, String heading) {
  final i = lines.indexWhere((l) => l.startsWith(heading));
  expect(i, greaterThanOrEqualTo(0), reason: 'heading "$heading" not found');
  final level = heading.startsWith('#') ? RegExp(r'^#+').firstMatch(heading)![0]!.length : 6;
  final out = <(int, String)>[];
  for (var j = i; j < lines.length; j++) {
    final m = RegExp(r'^(#+) ').firstMatch(lines[j]);
    if (j > i && m != null && m[1]!.length <= level) break;
    out.add((j + 1, lines[j]));
  }
  return out;
}

List<String> cells(String row) {
  var r = row.trim();
  if (r.startsWith('|')) r = r.substring(1);
  if (r.endsWith('|')) r = r.substring(0, r.length - 1);
  return [for (final c in r.split('|')) c.trim()];
}

final _bt = RegExp(r'`([^`\n]{1,200})`');
List<String> bt(String s) => [for (final m in _bt.allMatches(s)) m[1]!];

/// `finance.account_create/update/close` -> the three codes.
List<String> expandSlash(String tok) {
  final parts = tok.split('/');
  final first = parts.first;
  final cut = [first.lastIndexOf('.'), first.lastIndexOf('_')].reduce((a, b) => a > b ? a : b) + 1;
  final base = first.substring(0, cut);
  return [first, for (final p in parts.skip(1)) if (RegExp(r'^[a-z_]+$').hasMatch(p)) '$base$p'];
}

String statusOf(String text) {
  final m = RegExp(r'\[(ЕСТЬ|НОВОЕ|ЧАСТИЧНО)').firstMatch(text);
  return switch (m?[1]) { 'ЕСТЬ' => 'exists', 'ЧАСТИЧНО' => 'partial', _ => 'new' };
}

final _auditRe = RegExp(r'^[a-z_]+(\.[a-z_0-9]+)+$');
final _hy = RegExp('[-‐‑‒–]');

/// Compares two lists element by element and reports the first differences.
void same(List<Object?> actual, List<Object?> expected, String what) {
  final problems = <String>[];
  for (var i = 0; i < actual.length || i < expected.length; i++) {
    final a = i < actual.length ? actual[i] : null;
    final e = i < expected.length ? expected[i] : null;
    if (jsonEncode(a) != jsonEncode(e)) problems.add('#$i registry: ${jsonEncode(a)}\n     document: ${jsonEncode(e)}');
    if (problems.length >= 10) break;
  }
  expect(problems, isEmpty, reason: '$what differs from the documents:\n${problems.join('\n')}');
}

void main() {
  final ur = doc('USER_ROLES_AND_PERMISSIONS.md');
  final db = doc('DATABASE_SCHEMA.md');
  final bl = doc('BUSINESS_LOGIC.md');
  final fin = doc('FINANCIAL_LOGIC.md');
  final inv = doc('INVENTORY_LOGIC.md');

  group('permissions (UR §3)', () {
    final p = reg('permissions');
    const risk = {'Н': 'low', 'С': 'medium', 'В': 'high', 'К': 'critical'};
    const scope = {'B': 'branch', 'O': 'org', r'O\*': 'orgOnly', 'O/B': 'orgOrBranch'};
    const approval = {'—': 'none', 'Л': 'overLimit', 'П+Л': 'missingOrOverLimit'};
    final rows = <Map<String, Object?>>[];
    final rowProblems = <String>[];
    String? module;
    for (var i = 0; i < ur.length; i++) {
      final l = ur[i];
      final h = RegExp(r'^### 3\.\d+ (M\d\d)').firstMatch(l);
      if (h != null) module = h[1];
      if (l.startsWith('### 3.25 ')) module = null;
      final m = RegExp(r'^\|\s*(\d+)\s*\|\s*`([a-z][a-z0-9_.]*)`').firstMatch(l);
      if (m == null || module == null) continue;
      final cs = cells(l);
      if (cs.length != 9) {
        rowProblems.add('UR:${i + 1}: a catalog row has 9 columns, found ${cs.length}');
        continue;
      }
      final aud = cs[7];
      rows.add({
        'no': int.parse(m[1]!),
        'key': m[2],
        'module': module,
        'risk': risk[cs[3]],
        'scope': scope[cs[4]],
        'limits': bt(cs[5]),
        'approval': approval[cs[6].split(' ').first],
        'audit': aud.startsWith('✔') ? 'always' : (aud.startsWith('согл') ? 'onApproval' : 'none'),
        'audit_codes': [for (final t in bt(aud)) ...expandSlash(t).where(_auditRe.hasMatch)],
        'status': statusOf(cs[8]),
      });
    }
    rows.sort((a, b) => (a['no'] as int).compareTo(b['no'] as int));
    final perms = (p['permissions'] as List).cast<Map<String, dynamic>>();

    test('catalog rows 1-192 with their attributes', () {
      expect(rowProblems, isEmpty);
      expect(rows.length, 192);
      same([
        for (final x in perms) {for (final k in rows.first.keys) k: x[k]},
      ], rows, 'permissions.json catalog');
    });

    test('self.* keys (§3.25)', () {
      final self = [
        for (final (_, l) in section(ur, RegExp(r'^### 3\.25 '), RegExp(r'^### 3\.26 ')))
          if (RegExp(r'^\|\s*S\d+\s*\|').hasMatch(l))
            {'no': cells(l)[0], 'key': bt(cells(l)[1]).first, 'status': statusOf(cells(l).last)},
      ];
      same(p['self'] as List, self, 'permissions.json self');
    });

    test('dependencies (§3.26, permission-level rows)', () {
      final keys = {for (final x in perms) x['key'] as String};
      List<String> expand(String pat) => pat.endsWith('*')
          ? ([for (final k in keys) if (k.startsWith(pat.substring(0, pat.length - (pat.endsWith('.*') ? 1 : 1)))) k]..sort())
          : [pat];
      final requires = <String, List<String>>{};
      for (final (_, l) in section(ur, RegExp(r'^### 3\.26 '), RegExp(r'^### 3\.27 '))) {
        if (!l.startsWith('| `')) continue;
        final cs = cells(l);
        final lead = RegExp(r'^((?:`[a-z_.]+`\s*(?:\+\s*)?)+)').firstMatch(cs[1]);
        final rhs = lead == null ? <String>[] : bt(lead[1]!);
        for (final k in [for (final t in bt(cs[0])) ...expand(t)]) {
          for (final r in rhs) {
            if (!keys.contains(r)) continue;
            final list = requires.putIfAbsent(k, () => []);
            if (!list.contains(r)) list.add(r);
          }
        }
      }
      same([for (final x in perms) x['requires']], [for (final x in perms) requires[x['key']] ?? []],
          'permissions.json requires');
    });

    test('owner-only keys (§3.27)', () {
      final first = section(ur, RegExp(r'^### 3\.27 '), RegExp(r'^- \*\*Ни одним'));
      final keys = {for (final x in perms) x['key']};
      final owner = {for (final (_, l) in first) ...bt(l).where(keys.contains)};
      expect({for (final x in perms) if (x['owner_only'] == true) x['key']}, owner);
    });

    test('legacy Perm -> keys (§10.2)', () {
      final keys = {for (final x in perms) x['key']};
      final docKeys = <String>{};
      final docPerms = <String>{};
      for (final (_, l) in section(ur, RegExp(r'^### 10\.2 '), RegExp(r'^\*\*Замыкание'))) {
        if (!l.startsWith('| `')) continue;
        final cs = cells(l);
        if (cs[1] == 'Новые права') continue; // header row
        docPerms.addAll(bt(cs[0]));
        docKeys.addAll(bt(cs[1]).where(keys.contains));
      }
      final mapped = {
        for (final m in [...p['legacy_perm_map'] as List, ...p['legacy_perm_conditional'] as List])
          ...(m['keys'] as List).cast<String>(),
      };
      expect(mapped, docKeys, reason: 'union of keys of the UR §10.2 table');
      expect({for (final m in p['legacy_perm_map'] as List) m['perm']}, docPerms);
    });
  });

  group('audit codes (UR §12.3)', () {
    final a = reg('audit_codes');

    test('catalog codes, levels and statuses', () {
      final out = <Map<String, Object?>>[];
      final seen = <String>{};
      for (final (_, l) in section(ur, RegExp(r'^### 12\.3 '), RegExp(r'^### 12\.4 '))) {
        if (!RegExp(r'^\|\s*`[a-z]').hasMatch(l)) continue;
        final cs = cells(l);
        final codes = [for (final t in bt(cs[0])) ...expandSlash(t).where(_auditRe.hasMatch)];
        if (codes.isEmpty) continue;
        final lvl = cs.skip(1).firstWhere(
            (c) => RegExp(r'^(info|warning|critical)(\s*/\s*(info|warning|critical))*$').hasMatch(c),
            orElse: () => 'info');
        final levels = [for (final x in lvl.split('/')) x.trim()];
        for (var i = 0; i < codes.length; i++) {
          if (!seen.add(codes[i])) continue;
          out.add({'code': codes[i], 'level': levels[i < levels.length ? i : levels.length - 1], 'status': statusOf(cs.last)});
        }
      }
      same(a['codes'] as List, out, 'audit_codes.json codes');
    });

    test('stale synonyms («Правило кодов»)', () {
      final para = [for (final (_, l) in section(ur, RegExp(r'^\*\*Правило кодов'), RegExp(r'^\*\*Вход и сеансы'))) l]
          .join(' ');
      final m = RegExp(r'Синонимы.*?не используются\**:(.*?)Коды аудита не совпадают').firstMatch(para);
      expect(m, isNotNull);
      final pairs = <Map<String, String>>[];
      for (final x in RegExp(r'`([a-z_.]+)`(?:/`([a-z_.]+)`)?\s*→\s*`([a-z_.]+)`(?:/`([a-z_.]+)`)?').allMatches(m![1]!)) {
        pairs.add({'code': x[1]!, 'use': x[3]!});
        if (x[2] != null) pairs.add({'code': x[2]!, 'use': x[4] ?? x[3]!});
      }
      same(a['stale_synonyms'] as List, pairs, 'audit_codes.json stale_synonyms');
    });
  });

  group('conflict kinds (DB §5.10.7)', () {
    final c = reg('conflict_kinds');
    final rows = section(db, RegExp('Реестр видов конфликтов'), RegExp(r'^Добавление вида'));

    test('kinds and statuses', () {
      final out = [
        for (final (_, l) in rows)
          if (l.startsWith('| `') && cells(l)[1] != 'Смысл')
            for (final k in bt(cells(l)[0])) {'kind': k, 'status': statusOf(cells(l).last), 'key_doc': cells(l)[4]},
      ];
      same([
        for (final k in c['kinds'] as List) {'kind': (k as Map)['kind'], 'status': k['status'], 'key_doc': k['key_doc']},
      ], out, 'conflict_kinds.json kinds');
    });

    test('the {key} rule of each kind follows its «{key}» column (SA ПР-110, E5 G2b)', () {
      String rule(String doc) => doc.contains('константа `verify`')
          ? 'const:verify'
          : doc.contains('константа')
              ? 'const'
              : doc.contains('device_id:yyyymmdd')
                  ? 'device_day'
                  : doc == '`period`'
                      ? 'period'
                      : doc.contains('V<n>')
                          ? 'check_device'
                          : 'row';
      for (final k in c['kinds'] as List) {
        final m = k as Map;
        expect(m['key'], rule(m['key_doc'] as String), reason: '${m['kind']}');
      }
    });

    test('former names', () {
      final out = [
        for (final (_, l) in rows)
          if (l.startsWith('| `'))
            for (final m in RegExp(r'(?:прежнее|≙)\s+`([a-z_]+)`').allMatches(l)) {'kind': m[1], 'use': bt(cells(l)[0]).first},
      ];
      same(c['former_names'] as List, out, 'conflict_kinds.json former_names');
    });
  });

  group('error codes (BL ERR-Mxx-nnn rows)', () {
    final e = reg('error_codes');
    final overrides = (e['derived_key_overrides'] as Map).cast<String, String>();

    String derive(String arb) {
      final m = RegExp(r'^[a-z]+?Err([A-Z].*)$').firstMatch(arb) ??
          RegExp(r'^err([A-Z].*)$').firstMatch(arb) ??
          RegExp(r'^[a-z]+([A-Z].*)$').firstMatch(arb)!;
      final rest = m[1]!.split('/').first;
      return rest.replaceAllMapped(RegExp(r'(?<!^)([A-Z])'), (x) => '_${x[1]}').toLowerCase();
    }

    test('numbers, keys, synonyms, derived keys', () {
      final out = <Map<String, Object?>>[];
      final byNo = <String, Map<String, Object?>>{};
      for (final l in bl) {
        final m = RegExp(r'^\|\s*(ERR' + _hy.pattern + r'M\d+' + _hy.pattern + r'\d+)\s*\|([^|]*)\|').firstMatch(l);
        if (m == null) continue;
        final no = m[1]!.replaceAll(_hy, '-');
        final cell = m[2]!.trim();
        final snake = [for (final x in RegExp(r'`([a-z][a-z0-9_]*)`').allMatches(cell)) x[1]!];
        final rec = <String, Object?>{'no': no};
        if (snake.isNotEmpty) {
          final par = RegExp(r'\(([^)]*)\)').firstMatch(cell);
          final syns = par == null ? <String>[] : [for (final x in RegExp(r'`([a-z][a-z0-9_]*)`').allMatches(par[1]!)) x[1]!];
          rec['keys'] = [for (final k in snake) if (!syns.contains(k)) k];
          if (syns.isNotEmpty) rec['synonyms'] = syns;
        } else {
          final arbs = [for (final x in RegExp(r'`([a-z][A-Za-z0-9/]*)`').allMatches(cell)) x[1]!];
          if (arbs.isNotEmpty) {
            rec['keys'] = [overrides[no] ?? derive(arbs.first)];
            rec['key_source'] = 'derived';
            rec['arb'] = arbs.first.split('/').first;
          } else {
            rec['keys'] = <String>[];
            rec['unused'] = true;
          }
        }
        final prev = byNo[no];
        if (prev != null) {
          if (jsonEncode(prev['keys']) == jsonEncode(rec['keys'])) continue;
          rec['duplicate_of_number'] = true;
        }
        byNo.putIfAbsent(no, () => rec);
        out.add(rec);
      }
      expect(out.length, greaterThan(800));
      same(e['numbers'] as List, out, 'error_codes.json numbers');
    });

    test('known duplicate numbers are exactly the documented collisions (OQ-R1)', () {
      final dups = {for (final n in e['numbers'] as List) if (n['duplicate_of_number'] == true) n['no']};
      expect({for (final d in e['known_duplicate_numbers'] as List) d['no']}, dups);
    });

    test('legacy codes map to keys; DB §1.17 common codes are keys', () {
      final keys = {for (final n in e['numbers'] as List) ...(n['keys'] as List)};
      for (final k in ['doc_posted', 'effect_done', 'partition_scope', 'bad_enum', 'period_locked', 'no_permission',
        'approval_required', 'limit_exceeded']) {
        expect(keys, contains(k), reason: 'DB §1.17 names $k');
      }
      for (final l in e['legacy'] as List) {
        expect(keys, contains(l['key']));
      }
    });
  });

  group('GL (DB §5.6.1, FIN §3.3.3)', () {
    test('chart of accounts', () {
      const flag = {'С': 'system', 'Р': 'manual', 'Ст': 'article', 'группа': 'group'};
      final out = <Map<String, Object?>>[];
      String? group;
      for (final (_, l) in section(db, RegExp(r'^##### §5\.6\.1\.'), RegExp(r'^##### §5\.6\.2\.'))) {
        final m = RegExp(r'^\|\s*\**(\d{4})\**\s*\|').firstMatch(l);
        if (m == null) continue;
        final cs = cells(l);
        final flags = <String>[];
        for (var f in cs[4].split(',')) {
          f = f.trim().replaceAll('`', '');
          if (f.isEmpty) continue;
          flags.add(flag[f] ?? f);
        }
        final sub0 = cs[5].split(' ').first;
        final sub = {'finance_account', 'customer', 'supplier', 'employee', 'warehouse'}.contains(sub0) ? sub0 : 'none';
        final code = m[1]!;
        final rec = <String, Object?>{'code': code, 'class': cs[2], 'normal': cs[3], 'flags': flags, 'subledger': sub};
        if (flags.contains('group')) {
          group = code;
        } else if (group != null && code[0] == group[0]) {
          rec['parent'] = group;
        }
        // the cash-flow article of the column «ДДС» (E5 G6: seeded `cf_article`)
        final cf = RegExp(r'ДДС `(\w+)`').firstMatch(cs[5]);
        if (cf != null) rec['cf'] = cf[1];
        out.add(rec);
      }
      final g = reg('gl_accounts');
      same(g['accounts'] as List, out, 'gl_accounts.json accounts');
      final note = db.firstWhere((l) => l.startsWith('Счета с субучётом ('));
      final list = RegExp(r'\(([^)]*)\)').firstMatch(note)![1]!;
      final codes = [for (final a in out) a['code'] as String];
      final noManual = <String>[];
      for (final part in list.split(',')) {
        final r = part.trim().split(RegExp('[–-]'));
        if (r.length == 2) {
          noManual.addAll(codes.where((c) => c.compareTo(r[0]) >= 0 && c.compareTo(r[1]) <= 0));
        } else {
          noManual.add(r[0]);
        }
      }
      expect(g['no_manual_subledger'], noManual);
    });

    test('rule codes', () {
      final out = [
        for (final (_, l) in section(fin, RegExp(r'^#### 3\.3\.3 '), RegExp(r'^\*\*Код правила')))
          ...bt(l).where((t) => RegExp(r'^[a-z_]+\.[a-z_<>]+$').hasMatch(t)),
      ];
      expect([for (final r in reg('gl_rules')['rules'] as List) r['code']], out);
    });
  });

  group('effect kinds and keys', () {
    final ek = reg('effect_kinds');
    final journals = ek['journals'] as Map<String, dynamic>;
    List<String> kindsOf(String j) => ((journals[j] as Map)['kinds'] as List).cast<String>();
    final tables = [for (final d in ek['doc_types'] as List) d['table'] as String];

    test('document types: DB §5.0.3 registry, each one a DB table', () {
      final out = <String>[];
      for (final (_, l) in section(db, RegExp(r'^##### §5\.0\.3\.'), RegExp(r'^Без номера'))) {
        if (l.startsWith('| (часть 1)')) {
          out.addAll(bt(cells(l)[0]).where((t) => RegExp(r'^[a-z_]+s$').hasMatch(t)));
        } else if (l.startsWith('| `')) {
          out.add(bt(cells(l)[0]).first);
        }
      }
      expect(tables.toSet().containsAll(out), isTrue, reason: 'missing: ${out.toSet().difference(tables.toSet())}');
      final headed = {
        for (final l in db)
          if (l.startsWith('#####')) ...bt(l),
      };
      // A document type is a row of the §5.0.3 registry (some tables are defined only in DB Appendix B.1) or a
      // DB table heading; a base row is a DB table heading.
      final notTables = [
        ...tables.where((t) => !out.contains(t) && !headed.contains(t)),
        ...(ek['base_rows'] as List).cast<String>().where((t) => !headed.contains(t)),
      ];
      expect(notTables, isEmpty, reason: 'doc types without a DB table');
      final extra = tables.toSet().difference(out.toSet());
      for (final d in ek['doc_types'] as List) {
        if (extra.contains(d['table'])) expect(d['note'], isNotNull, reason: '${d['table']} is not in §5.0.3: explain why');
      }
    });

    test('money_movements kinds == DB §5.5.6 registry', () {
      final out = <String>[];
      final docType = <String, String?>{};
      var on = false;
      for (final (_, l) in under(db, '##### §5.5.6.')) {
        if (l.contains('Реестр видов (`kind`)')) on = true;
        if (on && l.startsWith('**Ключи')) break;
        if (on && l.startsWith('| `')) {
          final dt = bt(cells(l)[2]);
          for (final k in bt(cells(l)[0]).where((k) => !k.startsWith('void.'))) {
            out.add(k);
            docType[k] = dt.isEmpty ? null : dt.first;
          }
        }
      }
      expect(kindsOf('money_movements'), out);
      expect((journals['money_movements'] as Map)['doc_type_of'], docType);
    });

    test('customer_ledger kinds == DB «Знаки и виды по счетам» (turnover pending, OQ-R4)', () {
      final out = <String>[];
      final pending = <String>[];
      for (final (_, l) in section(db, RegExp(r'\*\*Знаки и виды по счетам'), RegExp(r'^\*\*Полный документированный'))) {
        if (!l.startsWith('| `')) continue;
        final target = l.startsWith('| `turnover`') ? pending : out;
        for (final c in cells(l).sublist(2, 4)) {
          for (final k in bt(c)) {
            if (RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(k) && !target.contains(k)) target.add(k);
          }
        }
      }
      expect(kindsOf('customer_ledger'), out);
      final reg = {for (final p in ek['pending'] as List) p['kind']};
      expect(reg.containsAll(pending), isTrue, reason: 'turnover kinds $pending are pending in the registry');
    });

    List<String> enumLine(String heading) {
      final l = under(db, heading).map((x) => x.$2).firstWhere((l) => l.startsWith('| `kind` | enum: базовые'));
      return [for (final k in bt(l.split('зеркальные').first)) if (k != 'kind' && RegExp(r'^[a-z_]+$').hasMatch(k)) k];
    }

    test('gift_card_ledger and employee_ledger kinds == their DB enums', () {
      expect(kindsOf('gift_card_ledger'), enumLine('##### §5.3.15.'));
      expect(kindsOf('employee_ledger'), enumLine('##### §5.7.3.'));
    });

    test('supplier_ledger column kinds == DB §3.5.8', () {
      final l = under(db, '##### 3.5.8 ').map((x) => x.$2).firstWhere((l) => l.startsWith('| `kind`'));
      final out = <String>[];
      for (final t in bt(l.split('(расход').first)) {
        for (var w in t.split(',')) {
          w = w.trim();
          if (RegExp(r'^[a-z_]+$').hasMatch(w) && w != 'kind' && !out.contains(w)) out.add(w);
        }
      }
      expect((journals['supplier_ledger'] as Map)['column_kinds'], out);
    });

    test('stock kinds and movement types are named in INV §1.4', () {
      final words = {
        for (final (_, l) in under(inv, '### 1.4 '))
          for (final t in bt(l)) ...t.split(RegExp(r'[\s,]+')),
      };
      final missing = [
        ...kindsOf('stock_movements'),
        ...((journals['stock_movements'] as Map)['types'] as List).cast<String>(),
      ].where((k) => !words.contains(k));
      expect(missing, isEmpty);
    });

    test('other key kinds and legacy kinds are cited by the documents', () {
      final all = [
        for (final f in Directory(_dir).listSync())
          if (f.path.endsWith('.md') && !f.path.endsWith('DESIGN_REVIEW.md')) File(f.path).readAsStringSync(),
      ].join('\n');
      final ek19 = {for (final (_, l) in under(db, '#### 1.9 ')) ...bt(l)};
      final missing = kindsOf('other').where((k) => !all.contains("'$k'") && !ek19.contains(k));
      expect(missing, isEmpty);
      final legacyNote = {for (final (_, l) in under(db, '##### §5.0.3.')) ...bt(l)};
      expect(legacyNote.containsAll((ek['legacy_kinds'] as List).cast<String>()), isTrue);
    });

    test("every effectKey('<doc_type>', _, '<kind>', ...) in the documents uses registry values", () {
      final docTypes = {...tables, ...(ek['base_rows'] as List).cast<String>(), ...(ek['legacy_doc_types'] as List).cast<String>()};
      final glRules = [for (final r in reg('gl_rules')['rules'] as List) 'gl.${r['code']}'];
      final kinds = {
        ...(ek['legacy_kinds'] as List).cast<String>(),
        for (final j in journals.keys)
          if ((journals[j] as Map).containsKey('kinds')) ...kindsOf(j),
        ...((journals['supplier_ledger'] as Map)['column_kinds'] as List).cast<String>(),
        ...glRules,
        for (final p in ek['pending'] as List) p['kind'] as String,
        for (final v in ek['doc_variants'] as List) v['kind'] as String,
      };
      final problems = <String>[];
      for (final f in Directory(_dir).listSync()) {
        final name = f.uri.pathSegments.last;
        if (!name.endsWith('.md') || name == 'DESIGN_REVIEW.md') continue;
        final lines = doc(name);
        for (var i = 0; i < lines.length; i++) {
          for (final m in RegExp(r"\b(?:effectKey|EK)\('([a-z_]+)'[^,]*,\s*[^,]+,\s*'([^']+)'").allMatches(lines[i])) {
            final dt = m[1]!, kind = m[2]!;
            if (RegExp(r'[<{|*]|\.$').hasMatch(kind)) continue; // a template
            final base = kind.startsWith('void.') ? kind.substring(5) : kind;
            if (!docTypes.contains(dt)) problems.add('$name:${i + 1}: doc_type $dt');
            if (!kinds.contains(base)) problems.add('$name:${i + 1}: kind $kind');
          }
        }
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  });

  group('statuses (DB §1.8 and table enums)', () {
    final s = reg('doc_statuses');

    test('generic lifecycle == the DB §1.8 state diagram', () {
      final states = <String>{};
      for (final (_, l) in section(db, RegExp(r'^#### 1\.8 '), RegExp(r'^1\. \*\*'))) {
        for (final m in RegExp(r'-->\s*([a-z_]+)').allMatches(l)) {
          states.add(m[1]!);
        }
      }
      expect((s['generic'] as List).toSet(), states);
    });

    test('v8 values are named in the table sections of DB', () {
      final problems = <String>[];
      for (final t in s['tables'] as List) {
        final anchor = t['anchor'] as Map<String, dynamic>?;
        if (anchor == null) continue;
        final words = {
          for (final (_, l) in under(doc(anchor['doc'] as String), anchor['heading'] as String))
            for (final x in bt(l)) ...x.split(RegExp(r'[\s,]+')),
        };
        for (final v in t['v8'] as List) {
          if (!words.contains(v)) problems.add('${t['table']}: $v not under ${anchor['heading']}');
        }
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  });
}
