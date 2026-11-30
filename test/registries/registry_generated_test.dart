// Registry <-> generated code (DEVELOPMENT_ROADMAP §3.1, layer b): the files
// in lib/core/registries/ are exactly what tool/gen_registries.dart makes
// from docs/phase0/registries/*.json (CI also runs it with --check), and the
// generator refuses inconsistent registries.
import 'dart:convert';
import 'dart:io';

import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/registries.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/gen_registries.dart' as gen;

Map<String, dynamic> _json(String name) =>
    jsonDecode(File('${gen.registriesDir}/$name.json').readAsStringSync()) as Map<String, dynamic>;

void main() {
  test('lib/core/registries/*.g.dart are up to date with docs/phase0/registries/*.json', () {
    final generated = gen.generateRegistries(gen.readRegistries());
    expect(gen.staleFiles(generated), isEmpty, reason: 'run: dart run tool/gen_registries.dart');
    final onDisk = [
      for (final f in Directory(gen.outputDir).listSync())
        if (f.path.endsWith('.g.dart')) f.path.replaceAll('\\', '/'),
    ]..sort();
    expect(onDisk, generated.keys.toList()..sort(), reason: 'a .g.dart file the generator does not make');
  });

  test('every registry file is read by the generator and documented in the README', () {
    final files = [
      for (final f in Directory(gen.registriesDir).listSync())
        if (f.path.endsWith('.json')) f.uri.pathSegments.last,
    ]..sort();
    expect(files, [...gen.registryFiles]..sort());
    final readme = File('${gen.registriesDir}/README.md').readAsStringSync();
    for (final f in files) {
      expect(readme.contains(f), isTrue, reason: 'README.md does not describe $f');
    }
  });

  test('generated constants equal the JSON values', () {
    final audit = _json('audit_codes');
    expect(AuditCodes.all, {for (final c in audit['codes'] as List) c['code']});
    expect(ConflictKinds.all, {for (final c in _json('conflict_kinds')['kinds'] as List) c['kind']});
    final perms = _json('permissions');
    expect(PermKeys.all, {for (final p in perms['permissions'] as List) p['key']});
    expect(PermissionCatalog.all.map((p) => p.key).toSet(), PermKeys.all);
    expect(PermKeys.self, {for (final p in perms['self'] as List) p['key']});
    final errs = _json('error_codes');
    expect(ErrorCodes.all, {for (final n in errs['numbers'] as List) ...(n['keys'] as List)});
    expect(ErrorNumbers.all.length, (errs['numbers'] as List).length);
    expect(GlRules.all.length + GlRules.templates.length, (_json('gl_rules')['rules'] as List).length);
    expect(GlAccounts.codes.length, (_json('gl_accounts')['accounts'] as List).length);
  });

  test('legacy Perm map names the 21 v7 Perm values (UR §10.2)', () {
    expect(LegacyPermMap.byPerm.keys.toSet(), {for (final p in Perm.values) p.name});
    for (final c in LegacyPermMap.conditional) {
      expect(c.allOf.every((p) => Perm.values.any((v) => v.name == p)), isTrue, reason: '$c');
    }
    for (final keys in [...LegacyPermMap.byPerm.values, for (final c in LegacyPermMap.conditional) c.keys]) {
      expect(PermKeys.all.containsAll(keys), isTrue, reason: '$keys');
    }
  });

  group('generator', () {
    Map<String, String> texts() => gen.readRegistries();

    Map<String, String> edit(String name, void Function(Map<String, dynamic>) f) {
      final t = texts();
      final j = jsonDecode(t[name]!) as Map<String, dynamic>;
      f(j);
      return {...t, name: jsonEncode(j)};
    }

    Matcher fails(String part) =>
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(part)));

    test('identifiers', () {
      expect(gen.identifier('gift_card.void_sale'), 'giftCardVoidSale');
      expect(gen.identifier('return.in.trueup'), 'returnInTrueup');
      expect(gen.identifier('no_permission'), 'noPermission');
      expect(() => gen.identifier('all'), throwsFormatException);
      expect(() => gen.identifier('1010'), throwsFormatException);
    });

    test('duplicate audit code', () {
      expect(
          () => gen.generateRegistries(edit('audit_codes', (j) => (j['codes'] as List).add({'code': 'auth.login', 'level': 'info', 'status': 'new'}))),
          fails('listed twice'));
    });

    test('legacy audit code must map to a catalog code', () {
      expect(
          () => gen.generateRegistries(edit('audit_codes', (j) => ((j['legacy'] as List).first as Map)['canonical'] = 'no.such')),
          fails('is not a catalog code'));
    });

    test('unknown permission in requires / legacy map / audit code', () {
      expect(
          () => gen.generateRegistries(edit('permissions', (j) => ((j['permissions'] as List).first as Map)['requires'] = ['no.such'])),
          fails('requires unknown key'));
      expect(
          () => gen.generateRegistries(edit('permissions', (j) => ((j['legacy_perm_map'] as List).first as Map)['keys'] = ['no.such'])),
          fails('unknown key'));
      expect(
          () => gen.generateRegistries(edit('permissions', (j) => ((j['permissions'] as List).first as Map)['audit_codes'] = ['no.such'])),
          fails('not in audit_codes.json'));
    });

    test('a new duplicate ERR number fails', () {
      expect(
          () => gen.generateRegistries(edit('error_codes', (j) => (j['numbers'] as List).add({'no': 'ERR-M08-001', 'keys': ['x_y']}))),
          fails('listed twice'));
    });

    test('mirror kinds are not listed as base kinds', () {
      expect(
          () => gen.generateRegistries(edit('effect_kinds',
              (j) => (((j['journals'] as Map)['customer_ledger'] as Map)['kinds'] as List).add('void.debt_sale'))),
          fails('mirror kind'));
    });

    test('non-ASCII values never reach generated code', () {
      expect(
          () => gen.generateRegistries(edit('conflict_kinds', (j) => (j['kinds'] as List).add({'kind': 'конфликт', 'status': 'new'}))),
          throwsFormatException);
    });
  });
}
