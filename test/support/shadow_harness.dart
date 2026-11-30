// Shadow comparison of Э4 (DEVELOPMENT_ROADMAP §7 «Э4» «Готово, когда»,
// plan_engine §13.2): the legacy path and the posting engine run the same
// scenario — a sequence of commands — on two identically seeded in-memory
// databases. After every step the outcomes (value or error type, code and
// message) and the canonical dumps (test/support/canonical_dump.dart) must
// be equal. The report lists every difference of every step, not only the
// first.
//
// Self-check: running the legacy path against itself must give a clean
// report (proves the dump ignores random ids and timestamps).
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/domain/errors.dart';

import '../helpers.dart' show memoryDb;
import 'canonical_dump.dart';

/// One command of a scenario, run on each side.
final class ShadowStep {
  ShadowStep(this.name, {required this.legacy, required this.engine, this.describe});

  /// The same command on both sides (legacy-vs-legacy self-check).
  ShadowStep.same(this.name, Future<Object?> Function(AppDatabase db) run, {this.describe})
      : legacy = run,
        engine = run;

  final String name;
  final Future<Object?> Function(AppDatabase db) legacy;
  final Future<Object?> Function(AppDatabase db) engine;

  /// Canonical text of a successful result (must not contain random ids);
  /// null: only success/failure is compared.
  final String Function(Object? value)? describe;
}

/// Result of one side of a step.
final class Outcome {
  Outcome.ok(this.value) : error = null;
  Outcome.failed(Object e)
      : value = null,
        error = e is BusinessException
            ? '${e.runtimeType}(code: ${e.code}, message: ${e.message})'
            : '${e.runtimeType}: $e';
  final String? value;
  final String? error;

  @override
  bool operator ==(Object other) => other is Outcome && other.value == value && other.error == error;
  @override
  int get hashCode => Object.hash(value, error);
  @override
  String toString() => error == null ? 'ok(${value ?? ''})' : 'error $error';
}

final class StepReport {
  StepReport(this.index, this.name, this.legacy, this.engine, this.diff);
  final int index;
  final String name;
  final Outcome legacy;
  final Outcome engine;
  final DumpDiff diff;
  bool get isClean => legacy == engine && diff.isEmpty;

  @override
  String toString() => [
        'step $index «$name»:',
        if (legacy != engine) '  outcome: legacy $legacy | engine $engine',
        if (!diff.isEmpty) ...diff.lines.map((l) => '  $l'),
      ].join('\n');
}

final class ShadowReport {
  ShadowReport(this.steps);
  final List<StepReport> steps;
  bool get isClean => steps.every((s) => s.isClean);
  Iterable<StepReport> get failures => steps.where((s) => !s.isClean);

  @override
  String toString() => isClean ? 'shadow: ${steps.length} step(s), no differences' : failures.join('\n');
}

/// Runs [steps] on two databases seeded by [seed] (which must use explicit
/// ids: the seeded ids of both databases must be equal).
Future<ShadowReport> runShadow({
  required Future<void> Function(AppDatabase db) seed,
  required List<ShadowStep> steps,
  Set<String> exactTimestamps = const {},
  AppDatabase Function() open = memoryDb,
}) async {
  // Two databases side by side by design (separate in-memory executors).
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final a = open(), b = open();
  try {
    await seed(a);
    await seed(b);
    final keep = await allIds(a);
    final keepB = await allIds(b);
    if (keep.length != keepB.length || !keep.containsAll(keepB)) {
      throw StateError('the seed is not deterministic: ${keep.difference(keepB)} / ${keepB.difference(keep)}');
    }
    final reports = <StepReport>[];
    for (var i = 0; i < steps.length; i++) {
      final s = steps[i];
      final oa = await _capture(() => s.legacy(a), s.describe);
      final ob = await _capture(() => s.engine(b), s.describe);
      final da = await canonicalDump(a, keepIds: keep, exactTimestamps: exactTimestamps);
      final db = await canonicalDump(b, keepIds: keep, exactTimestamps: exactTimestamps);
      reports.add(StepReport(i, s.name, oa, ob, dumpDiff(da, db)));
    }
    return ShadowReport(reports);
  } finally {
    await a.close();
    await b.close();
  }
}

Future<Outcome> _capture(Future<Object?> Function() run, String Function(Object?)? describe) async {
  try {
    final v = await run();
    return Outcome.ok(describe?.call(v));
  } catch (e) {
    return Outcome.failed(e);
  }
}
