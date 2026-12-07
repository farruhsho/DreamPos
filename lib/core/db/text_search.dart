// Product text search helpers: the same rows as the Unicode `like`
// (sql_functions.dart), cheaper where that is provably so.
import 'package:drift/drift.dart';

final _digitsOnly = RegExp(r'^[0-9]+$');

/// [q] is only ASCII digits (a typed barcode or code). Letter case cannot
/// matter for it, so `x LIKE '%q%'` finds exactly the rows SQLite's own
/// substring test finds, without a call into Dart for every row (the
/// Unicode `like` costs about four times as much over 20,000 products).
bool digitsOnly(String q) => _digitsOnly.hasMatch(q);

/// `x LIKE '%q%'` for a [q] without wildcards: `instr(x, q) > 0` when [q] is
/// [digitsOnly] (NULL for a NULL [x], like `like`).
Expression<bool> likeContains(Expression<String> x, String q) => digitsOnly(q)
    ? FunctionCallExpression<int>('instr', [x, Variable.withString(q)]).isBiggerThanValue(0)
    : x.like('%$q%');

/// `x LIKE 'q%'`: `substr(x, 1, len) = q` when [q] is [digitsOnly] (a [q]
/// with `%` or `_` keeps them as wildcards, through `like`).
Expression<bool> likePrefix(Expression<String> x, String q) => digitsOnly(q)
    ? FunctionCallExpression<String>('substr', [x, const Constant(1), Constant(q.length)]).equals(q)
    : x.like('$q%');

/// `ORDER BY name` of a products search, in the order the name index
/// gives (name, then rowid), without reading the rows through that index.
/// With a search typed, SQLite walked ix_products_name to stop after the
/// first page — through every product when few match (a narrow search took
/// three times as long); now it reads the table once and sorts the
/// matches. The `+` keeps the index out of the ORDER BY.
List<OrderingTerm> nameOrderOfSearch(String table, {bool descending = false}) {
  final mode = descending ? OrderingMode.desc : OrderingMode.asc;
  return [
    OrderingTerm(expression: CustomExpression<String>('+"$table"."name"'), mode: mode),
    OrderingTerm(expression: CustomExpression<int>('"$table"."rowid"'), mode: mode),
  ];
}
