// Regression seeds of the Э4 property tests (posting_properties_test.dart):
// every scenario seed that once failed is kept here and runs on every PR,
// like the seeds of test/core/sync/sync_fuzz_regression_test.dart. A seed
// that exposed a real defect also gets a named test next to the service test.
//
// To add one: copy `seed` and `steps` from the PROPERTY FAIL line.
import 'package:flutter_test/flutter_test.dart';

import 'property/scenario.dart';

const regressionSeeds = <({int seed, int steps, String note})>[
  // Generator: a repeat resolved its target index against a longer list
  // and voided another sale (targets are now pinned on the first run).
  (seed: 1901301780, steps: 30, note: 'repeat of a close / void acts on the same document'),
  // A repeated write-off of an untracked product: only its audit row is
  // written, so the repeat cannot find it (OQ-E4-31; the stock screens list
  // tracked goods only, the generator skips untracked ones).
  (seed: 1901278023, steps: 30, note: 'write-off of an untracked product'),
  // A cash return / void into a closed shift changed the closed shift's
  // expected cash (I-2b; the screens pass the open shift only, OQ-E4-36).
  (seed: 1901365132, steps: 30, note: 'documents after a shift close'),
  (seed: 1901222590, steps: 30, note: 'cash return after a shift close'),
  // setStock to the stock it already had wrote nothing; a later repeat with
  // the same command id applied at the new stock (OQ-E4-37).
  (seed: 15370405, steps: 30, note: 'repeat of a no-op stock adjustment'),
  // A forced (zero-amount) supplier payment with no supplier: a noop is not
  // a success.
  (seed: 1901056291, steps: 30, note: 'noop of a forced command'),
];

void main() {
  for (final r in regressionSeeds) {
    test('posting property regression seed ${r.seed}: ${r.note}', () async {
      final res = await runScenario(r.seed, steps: r.steps);
      if (res.failure != null) {
        final shrunk = await shrink(res, commandsOf(r.seed, r.steps));
        fail('${res.failure}\n--- shrunk trace ---\n${shrunk.trace}\n${shrunk.failure}');
      }
    });
  }
}
