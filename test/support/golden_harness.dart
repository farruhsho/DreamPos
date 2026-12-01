// Golden comparison of the posting engine (E5 G1a; replaces the Э4 shadow
// mode, plan_engine §13.2): the Э4 shadow scenarios ran each command through
// the frozen pre-engine services and the engine and compared the canonical
// dumps. Before those legacy services were deleted (their TODO(E5)), the
// legacy side of every step was recorded as a business-fact projection
// (fact_projection.dart) in test/posting/golden_v7/<scenario>.json: the
// outcome of the step and the facts it changed. Now the scenario runs through
// today's services only; after every step the outcome and the change of the
// facts must equal the golden step. The report lists every difference of every
// step, not only the first.
//
// E5 G4: both sides are compared through [v8LayoutFacts] — the facts of the
// v7 table layout that v8 does not have by design are left out of both:
//  * `outbox.products.stat` / `outbox.products.upsert`: v7 kept the stock,
//    the cost and the prices in `products` columns (stat columns, DB §4.7
//    п. 2); in v8 the stock is the local `stock_balances` cache and the prices
//    are price register rows, so a sale or a receipt does not touch the
//    product row (stock and price themselves are compared in `product.<id>`);
//  * `product.<id>.cost_price`: v7 kept a moving average rounded at every
//    receipt; v8 values the stock by exact sums (ПР-ИЛ-01/02, DB §3.4.1) and
//    shows round(value / qty) or, without stock, the last receipt cost
//    (OQ-E5-75) — the value semantics are checked by the stock tests
//    (test/modules/m06_stock/stock_v8_test.dart, the property tests' I-1).
// E5 G5: the counters of the v8 document series (`writeoff`,
// `inventory_spot`, `supplier_payment`) and the row count of `counters`; the
// antipode of a reversal and the spot count of a manual correction are not
// v7 documents (fact_projection.dart leaves them out of rows, docs, outbox).
// E5 G6: the counter `cash_op` of the numbered cash operations and the
// register rows the seeds create for the shifts (v8 FK).
// Golden and engine deltas are recomputed from the normalised states, so a
// step whose only v7 change was such a fact shows no change on either side.
import 'dart:convert';
import 'dart:io';

import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/domain/errors.dart';

import '../helpers.dart' show memoryDb;
import 'fact_projection.dart';

/// One command of a scenario.
final class GoldenStep {
  GoldenStep(this.name, this.run, {this.describe});

  final String name;
  final Future<Object?> Function(AppDatabase db) run;

  /// Canonical text of a successful result (must not contain random ids);
  /// null: only success/failure is compared.
  final String Function(Object? value)? describe;
}

/// Result of a step (the text format of the recorded goldens).
final class Outcome {
  Outcome.ok(this.value) : error = null;
  Outcome.failed(Object e)
      : value = null,
        error = e is BusinessException
            ? '${e.runtimeType}(code: ${e.code}, message: ${e.message})'
            : '${e.runtimeType}: $e';
  final String? value;
  final String? error;

  bool get ok => error == null;

  @override
  String toString() => error == null ? 'ok(${value ?? ''})' : 'error $error';
}

final class GoldenStepReport {
  GoldenStepReport(this.index, this.name, this.outcome, this.expectedOutcome, this.factDiffs);
  final int index;
  final String name;
  final Outcome outcome;
  final String expectedOutcome;
  final List<String> factDiffs;

  bool get isClean => '$outcome' == expectedOutcome && factDiffs.isEmpty;

  @override
  String toString() => [
        'step $index «$name»:',
        if ('$outcome' != expectedOutcome) '  outcome: golden $expectedOutcome | engine $outcome',
        ...factDiffs.map((l) => '  $l'),
      ].join('\n');
}

final class GoldenReport {
  GoldenReport(this.seedDiffs, this.steps);
  final List<String> seedDiffs;
  final List<GoldenStepReport> steps;
  bool get isClean => seedDiffs.isEmpty && steps.every((s) => s.isClean);

  @override
  String toString() => isClean
      ? 'golden: ${steps.length} step(s), no differences'
      : [
          if (seedDiffs.isNotEmpty) 'seed:\n  ${seedDiffs.join('\n  ')}',
          ...steps.where((s) => !s.isClean),
        ].join('\n');
}

/// The recorded golden [name] (test/posting/golden_v7/NAME.json).
Map<String, Object?> readGolden(String name) =>
    (jsonDecode(File('test/posting/golden_v7/$name.json').readAsStringSync()) as Map).cast();

List<String> _diff(Map<String, Object?> expected, Map<String, Object?> actual) => [
      for (final k in ({...expected.keys, ...actual.keys}.toList()..sort()))
        if (factsJson(expected[k]) != factsJson(actual[k]))
          '$k: golden ${factsJson(expected.containsKey(k) ? expected[k] : '(unchanged)')} | engine '
              '${factsJson(actual.containsKey(k) ? actual[k] : '(unchanged)')}',
    ];

/// [facts] without the v7 layout facts v8 does not have (see the header).
Map<String, Object?> v8LayoutFacts(Map<String, Object?> facts) => {
      for (final e in facts.entries)
        if (e.key != 'outbox.products.stat' && e.key != 'outbox.products.upsert' && !_v8Counters.contains(e.key))
          e.key: _v8Value(e.key, e.value),
    };

/// E5 G5: the counter series of the v8 documents (a manual write-off is a
/// `write_offs` document, a manual correction a spot count, a supplier
/// payment is numbered) and the row count of `counters` they change.
const _v8Counters = {
  'rows.counters', 'counter.writeoff', 'counter.inventory_spot', 'counter.supplier_payment', //
  // E5 G6: cash operations are numbered (counter `cash_op`); a shift needs
  // its register row (`shifts.register_id` NN FK), so the seeds that opened
  // v7 shifts on made-up register ids create those rows
  'counter.cash_op', 'rows.registers', 'outbox.registers.upsert',
};

Object? _v8Value(String key, Object? value) {
  if (!key.startsWith('product.') || value is! Map) return value;
  return {...value.cast<String, Object?>()}..remove('cost_price');
}

/// [state] with a recorded [delta] applied ([removedFact] removes the key).
Map<String, Object?> applyFactDelta(Map<String, Object?> state, Map<String, Object?> delta) => {
      for (final e in state.entries)
        if (!delta.containsKey(e.key)) e.key: e.value,
      for (final e in delta.entries)
        if (e.value != removedFact) e.key: e.value,
    };

/// Runs [steps] on a database seeded by [seed] and compares every step with
/// the golden [golden]: the step names, the outcomes and the fact changes.
Future<GoldenReport> runGolden({
  required String golden,
  required Future<void> Function(AppDatabase db) seed,
  required List<GoldenStep> steps,
  AppDatabase Function() open = memoryDb,
}) async {
  final g = readGolden(golden);
  final recorded = [for (final s in g['steps']! as List) (s as Map).cast<String, Object?>()];
  if (recorded.length != steps.length) {
    throw StateError('golden $golden has ${recorded.length} steps, the scenario ${steps.length}');
  }
  final db = open();
  try {
    await seed(db);
    var facts = await factProjection(db);
    var goldenState = jsonDecode(factsJson((g['seed']! as Map).cast<String, Object?>())) as Map<String, Object?>;
    final seedDiffs = _diff(jsonDecode(factsJson(v8LayoutFacts(goldenState))) as Map<String, Object?>,
        jsonDecode(factsJson(v8LayoutFacts(facts))) as Map<String, Object?>);
    final reports = <GoldenStepReport>[];
    for (var i = 0; i < steps.length; i++) {
      final s = steps[i];
      if (recorded[i]['name'] != s.name) {
        throw StateError('step $i is «${s.name}», the golden has «${recorded[i]['name']}»');
      }
      Outcome o;
      try {
        final v = await s.run(db);
        o = Outcome.ok(s.describe?.call(v));
      } catch (e) {
        o = Outcome.failed(e);
      }
      final next = await factProjection(db);
      final delta = jsonDecode(factsJson(factDelta(v8LayoutFacts(facts), v8LayoutFacts(next)))) as Map<String, Object?>;
      facts = next;
      final goldenNext = applyFactDelta(goldenState, (recorded[i]['facts']! as Map).cast<String, Object?>());
      final goldenDelta =
          jsonDecode(factsJson(factDelta(v8LayoutFacts(goldenState), v8LayoutFacts(goldenNext)))) as Map<String, Object?>;
      goldenState = goldenNext;
      reports.add(GoldenStepReport(i, s.name, o, recorded[i]['outcome']! as String, _diff(goldenDelta, delta)));
    }
    return GoldenReport(seedDiffs, reports);
  } finally {
    await db.close();
  }
}
