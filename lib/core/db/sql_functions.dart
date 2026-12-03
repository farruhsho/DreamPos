import 'package:sqlite3/common.dart';

import '../ids/effect_key.dart';
import 'migration/v8/writeoff_reasons.g.dart';

/// Unicode-aware replacements for SQLite's ASCII-only `like`, `lower`,
/// `upper`. Registered on every connection (app and tests), so every LIKE in
/// the app is case-insensitive for Cyrillic/Uzbek text too:
/// `name LIKE '%молоко%'` now matches «Молоко».
///
/// Overriding `like` is the documented SQLite mechanism (the ICU extension
/// does the same). It disables the LIKE index optimisation, which never
/// applied to case-insensitive search anyway.
void registerSqlFunctions(CommonDatabase db) {
  db.createFunction(
    functionName: 'like',
    argumentCount: const AllowedArgumentCount(2),
    deterministic: true,
    function: (args) => _like(args[0], args[1], null),
  );
  db.createFunction(
    functionName: 'like',
    argumentCount: const AllowedArgumentCount(3),
    deterministic: true,
    function: (args) => _like(args[0], args[1], args[2]),
  );
  db.createFunction(
    functionName: 'lower',
    argumentCount: const AllowedArgumentCount(1),
    deterministic: true,
    function: (args) => args[0] is String ? (args[0] as String).toLowerCase() : args[0],
  );
  db.createFunction(
    functionName: 'upper',
    argumentCount: const AllowedArgumentCount(1),
    deterministic: true,
    function: (args) => args[0] is String ? (args[0] as String).toUpperCase() : args[0],
  );
  registerMigrationFunctions(db);
}

/// The SQL functions of the v7 -> v8 migration (DB §4.1 п. 8, §8.1 п. 3;
/// E5_SCHEMA_FREEZE §5). Deterministic, they read no clock, locale or
/// setting; used only in `INSERT … SELECT` of the migration, never in
/// triggers (ПР-D2-28):
///  * `dp_uuid5(text)` = [uuid5Of] (UUID v5 in the namespace of DB §1.1);
///  * `dp_norm(text)` = [normKey];
///  * `dp_effect_id(doc_type, doc_id, kind, line_ref)` = [effectKey].
/// NULL in -> NULL out.
void registerMigrationFunctions(CommonDatabase db) {
  db.createFunction(
    functionName: 'dp_uuid5',
    argumentCount: const AllowedArgumentCount(1),
    deterministic: true,
    function: (args) => args[0] == null ? null : uuid5Of('${args[0]}'),
  );
  db.createFunction(
    functionName: 'dp_norm',
    argumentCount: const AllowedArgumentCount(1),
    deterministic: true,
    function: (args) => args[0] == null ? null : normKey('${args[0]}'),
  );
  db.createFunction(
    functionName: 'dp_effect_id',
    argumentCount: const AllowedArgumentCount(4),
    deterministic: true,
    function: (args) {
      if (args.any((a) => a == null)) return null;
      final line = args[3];
      return effectKey('${args[0]}', '${args[1]}', '${args[2]}', line is int ? line : '$line');
    },
  );
  // the frozen table of every write-off reason text of v7 (E5 G4; E5_SCHEMA_FREEZE §5)
  db.createFunction(
    functionName: 'dp_writeoff_reason',
    argumentCount: const AllowedArgumentCount(1),
    deterministic: true,
    function: (args) => writeoffReasonCode(args[0] as String?),
  );
}

final _cache = <String, RegExp>{};

Object? _like(Object? pattern, Object? value, Object? escape) {
  if (pattern == null || value == null) return null;
  final p = pattern.toString();
  final v = value.toString();
  final esc = escape?.toString();
  final key = '${esc ?? ''}\u0000$p';
  var re = _cache[key];
  if (re == null) {
    if (_cache.length > 256) _cache.clear();
    re = _cache[key] = likeToRegExp(p, escape: esc);
  }
  return re.hasMatch(v) ? 1 : 0;
}

/// Converts a SQL LIKE pattern into an anchored, case-insensitive RegExp.
RegExp likeToRegExp(String pattern, {String? escape}) {
  final b = StringBuffer('^');
  for (var i = 0; i < pattern.length; i++) {
    final ch = pattern[i];
    if (escape != null && escape.isNotEmpty && ch == escape[0] && i + 1 < pattern.length) {
      b.write(RegExp.escape(pattern[++i]));
    } else if (ch == '%') {
      b.write('.*');
    } else if (ch == '_') {
      b.write('.');
    } else {
      b.write(RegExp.escape(ch));
    }
  }
  b.write(r'$');
  return RegExp(b.toString(), caseSensitive: false, unicode: true, dotAll: true);
}
