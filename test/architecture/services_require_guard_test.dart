// UR §11.2 p.1 (test-linter "services_require_guard"): every command of the
// domain services listed in test/architecture/guarded_commands.json calls
// PermissionGuard.require with its keys, and no other public method of those
// services writes to the database without being listed. A command posted
// through the posting engine (E4) calls `PostingEngine(...).post` with its
// poster, whose `requirement` names its keys for the engine's guard chain
// and whose listed members check the value-dependent keys.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const commandsPath = 'test/architecture/guarded_commands.json';

/// Members of [className] in [source]: name -> text of the member (signature
/// and body). A member starts at a line indented by exactly two spaces that is
/// not a comment or a closing brace.
Map<String, String> classMembers(String source, String className) {
  final lines = const LineSplitter().convert(source);
  final start = lines.indexWhere((l) => RegExp('^(?:final |abstract )?class $className\\b').hasMatch(l));
  if (start < 0) return const {};
  var end = lines.indexWhere((l) => l.startsWith('}'), start + 1);
  if (end < 0) end = lines.length;
  final out = <String, String>{};
  String? name;
  final buf = StringBuffer();
  void flush() {
    if (name != null) out[name] = buf.toString();
    buf.clear();
  }

  final memberStart = RegExp(r'^  [^ /}]');
  final methodName = RegExp(r'^  (?:static )?(?:[\w<>?, ]+\s)?(_?\w+)\s*\(');
  for (var i = start + 1; i < end; i++) {
    final l = lines[i];
    if (memberStart.hasMatch(l)) {
      flush();
      name = methodName.firstMatch(l)?.group(1) ?? '<field:${l.trim()}>';
    }
    if (name != null) buf.writeln(l);
  }
  flush();
  return out;
}

final _write = RegExp(r'\b(?:into|update|delete|deleteWhere|customStatement|customUpdate|customInsert)\(|\.write\(|\baudit\(');

bool isPublicFutureMethod(String text) =>
    RegExp(r'^  Future<').hasMatch(text) && !RegExp(r'^  Future<[^\n]*\s_\w+\(').hasMatch(text);

void main() {
  final root = Directory.current.path;
  final spec = jsonDecode(File('$root/$commandsPath').readAsStringSync()) as Map<String, Object?>;
  final services = (spec['services'] as List).cast<Map<String, Object?>>();
  final posters = ((spec['posters'] as List?) ?? const []).cast<Map<String, Object?>>();

  test('scanner splits a class into members', () {
    const src = '''
class S {
  S(this.db);
  final Db db;

  /// doc
  Future<void> a({
    required String x,
  }) async {
    await db.into(t).insert(x);
  }

  Future<int> _b() async => 1;
}
''';
    final m = classMembers(src, 'S');
    expect(m.keys, containsAll(['a', '_b']));
    expect(_write.hasMatch(m['a']!), isTrue);
    expect(isPublicFutureMethod(m['a']!), isTrue);
    expect(isPublicFutureMethod(m['_b']!), isFalse);
  });

  for (final p in posters) {
    final file = p['file'] as String;
    final cls = p['class'] as String;
    test('$cls: the engine checks its keys; value-dependent keys are checked where listed', () {
      final members = classMembers(File('$root/$file').readAsStringSync(), cls);
      expect(members, isNotEmpty, reason: '$cls not found in $file');
      final problems = <String>[];
      final req = members['requirement'];
      if (req == null || !req.contains('PermissionNeed')) {
        problems.add('requirement: missing or names no PermissionNeed');
      } else {
        for (final k in (p['requirement'] as List).cast<String>()) {
          if (!req.contains('PermKeys.$k')) problems.add('requirement: does not name PermKeys.$k');
        }
      }
      for (final e in (p['checks'] as Map).cast<String, List<dynamic>>().entries) {
        final body = members[e.key];
        if (body == null || !RegExp(r'guard\.require(All)?\(').hasMatch(body)) {
          problems.add('${e.key}: missing or does not call guard.require(...)');
          continue;
        }
        for (final k in e.value.cast<String>()) {
          if (!body.contains('PermKeys.$k')) problems.add('${e.key}: does not require PermKeys.$k');
        }
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  }

  for (final s in services) {
    final file = s['file'] as String;
    final cls = s['class'] as String;
    test('$cls: every command calls the guard with its keys; no unlisted mutating method', () {
      final members = classMembers(File('$root/$file').readAsStringSync(), cls);
      expect(members, isNotEmpty, reason: '$cls not found in $file');
      final commands = (s['commands'] as Map).cast<String, List<dynamic>>();
      final helpers = ((s['helpers'] as Map?) ?? const {}).cast<String, List<dynamic>>();
      final posted = ((s['posted'] as Map?) ?? const {}).cast<String, String>();
      final listed = {
        ...commands.keys,
        ...helpers.keys,
        ...posted.keys,
        ...(s['ports'] as List).cast<String>(),
        ...(s['reads'] as List).cast<String>(),
      };
      final problems = <String>[];
      for (final e in posted.entries) {
        final body = members[e.key];
        if (body == null) {
          problems.add('${e.key}: listed in $commandsPath but not found in $cls');
        } else if (!body.contains('PostingEngine(') || !body.contains('.post(') || !body.contains(e.value)) {
          problems.add('${e.key}: does not post through PostingEngine(...).post with ${e.value}');
        } else if (_write.hasMatch(body)) {
          problems.add('${e.key}: posted through the engine but writes itself');
        }
      }
      for (final e in {...commands, ...helpers}.entries) {
        final body = members[e.key];
        if (body == null) {
          problems.add('${e.key}: listed in $commandsPath but not found in $cls');
          continue;
        }
        if (commands.containsKey(e.key) && !RegExp(r'guard\.(?:require|requireKey)\(').hasMatch(body)) {
          problems.add('${e.key}: does not call guard.require(...)');
        }
        for (final k in e.value.cast<String>()) {
          if (!body.contains('PermKeys.$k')) problems.add('${e.key}: does not require PermKeys.$k');
        }
      }
      for (final e in members.entries) {
        if (listed.contains(e.key) || !isPublicFutureMethod(e.value)) continue;
        if (_write.hasMatch(e.value)) {
          problems.add('${e.key}: a public method that writes but is not listed in $commandsPath '
              '(add it to "commands" with guard.require, or to "ports" when it only runs inside other commands)');
        }
      }
      for (final r in (s['reads'] as List).cast<String>()) {
        final body = members[r];
        if (body != null && _write.hasMatch(body)) problems.add('$r: listed as a read but writes');
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  }
}
