// Э4 property tests (DEVELOPMENT_ROADMAP §7 «Э4», test table «Э4 (на v7 —
// применимые I-1, I-3, I-4, I-6, I-9, I-11)»; plan_invariants §3–§6): random
// document scenarios over the whole v7 command alphabet, posted through
// DocumentPoster by the real services, with deliberate refusals, repeats and
// reversals. Each step checks I-3 (a repeat changes nothing), the atomicity
// of a refusal and that a deliberately bad command is refused; the end of
// each scenario runs the whole invariant registry (lib/core/db/invariants.dart).
//
// Environment (read at run time, no --dart-define needed):
//   DREAMPOS_PROP_SCENARIOS  scenarios of this run (default 500)
//   DREAMPOS_PROP_STEPS      commands per scenario (default 30)
//   DREAMPOS_PROP_SEED       base seed (default 20261201: PR runs are deterministic)
//   DREAMPOS_PROP_SHARD      k/n: run scenarios i with i % n == k - 1
//   DREAMPOS_PROP_ONLY       one scenario seed: run it alone and print its trace
//   DREAMPOS_PROP_NOTES=1    print every report-only finding with its seed
//
//   flutter test test/posting/posting_properties_test.dart
//   DREAMPOS_PROP_ONLY=123456 flutter test test/posting/posting_properties_test.dart
//
// Nightly (50 000 scenarios; no CI job yet, see plan_invariants §4): e.g. 8
// shards of a scheduled workflow, each
//   DREAMPOS_PROP_SCENARIOS=50000 DREAMPOS_PROP_SHARD=<k>/8 DREAMPOS_PROP_SEED=<run id> \
//     flutter test test/posting/posting_properties_test.dart
//
// A failure prints the reproduce line and the shrunk numbered trace. Add the
// seed to test/posting/posting_regression_test.dart (and a named test for a
// real defect) with the fix.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'property/scenario.dart';

int _env(String k, int d) => int.tryParse(Platform.environment[k] ?? '') ?? d;

void main() {
  final base = _env('DREAMPOS_PROP_SEED', 20261201);
  final scenarios = _env('DREAMPOS_PROP_SCENARIOS', 500);
  final steps = _env('DREAMPOS_PROP_STEPS', 30);
  final printNotes = Platform.environment['DREAMPOS_PROP_NOTES'] == '1';
  final only = int.tryParse(Platform.environment['DREAMPOS_PROP_ONLY'] ?? '');
  final shard = RegExp(r'^(\d+)/(\d+)$').firstMatch(Platform.environment['DREAMPOS_PROP_SHARD'] ?? '');
  final k = shard == null ? 0 : int.parse(shard[1]!) - 1;
  final n = shard == null ? 1 : int.parse(shard[2]!);

  test(
      only != null
          ? 'property scenario seed $only'
          : 'posting properties: $scenarios random scenarios × $steps commands (base seed $base${shard == null ? '' : ', shard ${k + 1}/$n'})',
      () async {
    final seeds = only != null
        ? [only]
        : [
            for (var i = 0; i < scenarios; i++)
              if (i % n == k) scenarioSeed(base, i)
          ];
    final watch = Stopwatch()..start();
    final stats = <String, (int, int)>{};
    final notes = <String, int>{};
    var stepsRun = 0;
    for (final seed in seeds) {
      final r = await runScenario(seed, steps: steps);
      stepsRun += r.log.length;
      for (final e in r.stats.entries) {
        final (a, b) = stats[e.key] ?? (0, 0);
        stats[e.key] = (a + e.value.$1, b + e.value.$2);
      }
      for (final v in r.notes) {
        notes.update(v.invariant, (x) => x + 1, ifAbsent: () => 1);
        // ignore: avoid_print
        if (printNotes) print('seed $seed note: $v');
      }
      if (only != null) {
        // ignore: avoid_print
        print(r.trace);
        for (final v in r.notes) {
          // ignore: avoid_print
          print('note: $v');
        }
      }
      if (r.failure != null) {
        final shrunk = await shrink(r, commandsOf(seed, steps));
        fail('PROPERTY FAIL ${r.failure!.kind} seed=$seed steps=$steps base=$base — rerun: '
            'DREAMPOS_PROP_ONLY=$seed DREAMPOS_PROP_STEPS=$steps flutter test test/posting/posting_properties_test.dart\n'
            '${r.failure}\n--- shrunk trace (${shrunk.log.length} steps) ---\n${shrunk.trace}\n'
            '--- shrunk failure ---\n${shrunk.failure}');
      }
    }
    final elapsed = watch.elapsedMilliseconds;
    final ok = stats.values.fold(0, (s, v) => s + v.$1);
    final refused = stats.values.fold(0, (s, v) => s + v.$2);
    final table = [
      for (final e in (stats.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
        '  ${e.key.padRight(18)} ok ${e.value.$1.toString().padLeft(6)}  refused ${e.value.$2.toString().padLeft(6)}'
    ].join('\n');
    // ignore: avoid_print
    print('posting properties: ${seeds.length} scenarios, $stepsRun steps ($ok ok, $refused refused) in ${elapsed}ms '
        '(${(seeds.length * 1000 / (elapsed == 0 ? 1 : elapsed)).toStringAsFixed(1)} scenarios/s)\n$table'
        '${notes.isEmpty ? '' : '\nreport-only findings: $notes'}');

    // The run did real work (cannot pass vacuously).
    if (only == null && seeds.length >= 100) {
      expect(ok, greaterThan(stepsRun * 0.4), reason: 'too few successful steps');
      expect(refused, greaterThan(stepsRun * 0.05), reason: 'too few refusals');
      for (final kind in const [
        'checkout', 'return', 'exchange', 'void', 'payDebt', 'adjustBonus', 'receipt', 'reverseReceipt', 'orderDraft',
        'receiveOrder', 'supplierPay', 'cancelSupplierPay', 'supplierAdjust', 'writeOff', 'setStock', 'countDraft',
        'completeCount', 'giftSell', 'giftVoid', 'cash.pay_in', 'cash.pay_out', 'cash.expense', 'cash.collection',
        'closeShift', 'openShift', 'repeat',
      ]) {
        expect(stats[kind]?.$1 ?? 0, greaterThan(0), reason: '$kind never succeeded');
      }
    }
  }, timeout: const Timeout(Duration(hours: 12)));
}
