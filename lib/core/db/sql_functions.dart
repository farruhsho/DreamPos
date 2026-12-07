import 'package:sqlite3/common.dart';

/// Unicode-aware replacements for SQLite's ASCII-only `like`, `lower`,
/// `upper`. Registered on every connection (app and tests), so every LIKE in
/// the app is case-insensitive for Cyrillic/Uzbek text too:
/// `name LIKE '%молоко%'` now matches «Молоко».
///
/// Overriding `like` is the documented SQLite mechanism (the ICU extension
/// does the same). It disables the LIKE index optimisation, which never
/// applied to case-insensitive search anyway.
///
/// SQLite calls `like` once per row and LIKE term, so a search over 20,000
/// products makes tens of thousands of calls into Dart: the call itself is
/// kept cheap (the RegExp of the query's pattern is found by a string
/// compare, and it is the unanchored [likeMatcher], see there).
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
}

final _cache = <String, RegExp>{};

/// The patterns of the last calls: one query uses one to three patterns for
/// every row, so they are found here by a string compare, without building
/// a cache key per call.
final _recent = <({String pattern, String? escape, RegExp re})>[];
const _recentSize = 4;

RegExp _matcher(String pattern, String? escape) {
  for (final e in _recent) {
    if (e.pattern == pattern && e.escape == escape) return e.re;
  }
  final key = '${escape ?? ''}\u0000$pattern';
  var re = _cache[key];
  if (re == null) {
    if (_cache.length > 256) _cache.clear();
    re = _cache[key] = likeMatcher(pattern, escape: escape);
  }
  _recent.insert(0, (pattern: pattern, escape: escape, re: re));
  if (_recent.length > _recentSize) _recent.removeLast();
  return re;
}

Object? _like(Object? pattern, Object? value, Object? escape) {
  if (pattern == null || value == null) return null;
  final re = _matcher(pattern is String ? pattern : pattern.toString(), escape?.toString());
  return re.hasMatch(value is String ? value : value.toString()) ? 1 : 0;
}

/// Converts a SQL LIKE pattern into an anchored, case-insensitive RegExp.
RegExp likeToRegExp(String pattern, {String? escape}) {
  final b = StringBuffer('^');
  for (final t in _likeTokens(pattern, escape)) {
    b.write(t.regExp);
  }
  b.write(r'$');
  return RegExp(b.toString(), caseSensitive: false, unicode: true, dotAll: true);
}

/// A RegExp with exactly the matches of [likeToRegExp] (what `LIKE` means
/// here), faster to run: a leading `%` drops the `^.*` and a trailing `%` the
/// `.*$`. With `dotAll`, `^.*X` matches a string exactly when `X` matches
/// somewhere in it, and `X.*$` when `X` does; so `%молоко%` becomes the plain
/// search for `молоко` instead of a match of the whole name.
RegExp likeMatcher(String pattern, {String? escape}) {
  final tokens = _likeTokens(pattern, escape);
  final open = tokens.isNotEmpty && tokens.first.anyRun;
  if (open) tokens.removeAt(0);
  final openEnd = tokens.isNotEmpty && tokens.last.anyRun;
  if (openEnd) tokens.removeLast();
  final b = StringBuffer(open ? '' : '^');
  for (final t in tokens) {
    b.write(t.regExp);
  }
  // (`%` alone leaves `$`, which matches every string, like `^.*$`)
  if (!openEnd) b.write(r'$');
  return RegExp(b.toString(), caseSensitive: false, unicode: true, dotAll: true);
}

/// One element of a LIKE pattern: `%` ([anyRun]), `_` or a literal
/// character, with its RegExp text.
typedef _LikeToken = ({bool anyRun, String regExp});

List<_LikeToken> _likeTokens(String pattern, String? escape) {
  final out = <_LikeToken>[];
  for (var i = 0; i < pattern.length; i++) {
    final ch = pattern[i];
    if (escape != null && escape.isNotEmpty && ch == escape[0] && i + 1 < pattern.length) {
      out.add((anyRun: false, regExp: RegExp.escape(pattern[++i])));
    } else if (ch == '%') {
      out.add((anyRun: true, regExp: '.*'));
    } else if (ch == '_') {
      out.add((anyRun: false, regExp: '.'));
    } else {
      out.add((anyRun: false, regExp: RegExp.escape(ch)));
    }
  }
  return out;
}
