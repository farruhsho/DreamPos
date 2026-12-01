// docs/phase0/registries/role_templates.json against USER_ROLES_AND_PERMISSIONS
// §4 (E5 G2a): every cell of the role x permission matrix (§4.2-§4.7), the
// minimum PIN lengths of §4.1, the template sizes of §4.8, the ARB names and
// the 1.x migration roles of §10.4 / DB §4.2.
import 'dart:convert';
import 'dart:io';

import 'package:dreampos/core/access/role_model.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:flutter_test/flutter_test.dart';

const _dir = 'docs/phase0';

List<String> _doc(String name) => File('$_dir/$name').readAsStringSync().replaceAll('\r\n', '\n').split('\n');

const _codes = [
  'owner', 'admin', 'branch_manager', 'senior_cashier', 'cashier', 'sales_consultant', 'storekeeper', 'accountant', //
];

void main() {
  final reg = jsonDecode(File('$_dir/registries/role_templates.json').readAsStringSync()) as Map<String, dynamic>;
  final templates = {for (final t in (reg['templates'] as List).cast<Map<String, dynamic>>()) t['code'] as String: t};
  final limits = {for (final s in PermissionCatalog.all) s.key: s.limits};

  test('the templates are the eight of UR §4.1 with their minimum PIN length', () {
    expect(templates.keys, _codes);
    final ur = _doc('USER_ROLES_AND_PERMISSIONS.md');
    final start = ur.indexWhere((l) => l.startsWith('### 4.1 '));
    for (final l in ur.skip(start).takeWhile((l) => !l.startsWith('**Правила шаблонов'))) {
      final m = RegExp(r'^\| `([a-z_]+)` \|.*\| (\d) \|[^|]*\|$').firstMatch(l);
      if (m == null) continue;
      expect(templates[m[1]]!['pin_min_length'], int.parse(m[2]!), reason: m[1]);
    }
  });

  test('every cell of the matrix UR §4.2-§4.7 equals the registry (keys and default limits)', () {
    final ur = _doc('USER_ROLES_AND_PERMISSIONS.md');
    final from = ur.indexWhere((l) => l.startsWith('### 4.2 '));
    final to = ur.indexWhere((l) => l.startsWith('### 4.8 '));
    var cells = 0;
    for (final l in ur.sublist(from, to)) {
      if (!l.startsWith('| `')) continue;
      final parts = l.substring(1, l.length - 1).split('|').map((p) => p.trim()).toList();
      final key = RegExp(r'`([a-z0-9_.]+)`').firstMatch(parts.first)![1]!;
      expect(parts, hasLength(9), reason: key);
      for (final (i, code) in _codes.indexed) {
        final cell = parts[i + 1];
        final perms = (templates[code]!['permissions'] as Map).cast<String, Object?>();
        cells++;
        if (cell == '—' || cell == 'согл.') {
          expect(perms.containsKey(key), isFalse, reason: '$code $key «$cell»');
          continue;
        }
        expect(perms.containsKey(key), isTrue, reason: '$code $key «$cell»');
        final rest = cell.startsWith('ВЛ*') ? '' : cell.substring(1).trim();
        final level = RegExp(r'^≤Л(\d)$').firstMatch(rest);
        final pct = RegExp(r'^≤(\d+) %$').firstMatch(rest);
        final dec = RegExp(r'^снижение ≤(\d+) %(, повышение)?$').firstMatch(rest);
        final Object? want = level != null
            ? {limits[key]!.first: {'level': int.parse(level[1]!)}}
            : pct != null
                ? {'max_pct': int.parse(pct[1]!)}
                : dec != null
                    ? {'max_decrease_pct': int.parse(dec[1]!), 'allow_increase': dec[2] != null}
                    : null;
        expect(perms[key], want, reason: '$code $key «$cell»');
      }
    }
    expect(cells, 192 * 8);
  });

  test('template sizes of UR §4.8 and the generated code', () {
    const sizes = {
      'owner': 192, 'admin': 182, 'branch_manager': 140, 'senior_cashier': 64, 'cashier': 34, //
      'sales_consultant': 16, 'storekeeper': 29, 'accountant': 71,
    };
    for (final t in RoleTemplates.templates) {
      expect(t.permissions.length, sizes[t.code], reason: t.code);
      expect(t.permissions.keys.every(PermKeys.all.contains), isTrue);
    }
  });

  test('every name key is an ARB key of the four languages', () {
    for (final lang in ['ru', 'uz', 'ky', 'en']) {
      final arb = jsonDecode(File('lib/l10n/src/core/$lang.arb').readAsStringSync()) as Map<String, dynamic>;
      for (final t in RoleTemplates.templates) {
        expect(arb.containsKey(t.nameKey), isTrue, reason: '$lang ${t.nameKey}');
      }
      for (final l in RoleTemplates.legacy) {
        expect(arb.containsKey(l.nameKey), isTrue, reason: '$lang ${l.nameKey}');
      }
    }
  });

  test('the 1.x roles of UR §10.4: manager, cashier, storekeeper, each on its template', () {
    expect([for (final l in RoleTemplates.legacy) (l.v7Role, l.basedOnTemplate)],
        [('manager', 'branch_manager'), ('cashier', 'cashier'), ('storekeeper', 'storekeeper')]);
  });
}
