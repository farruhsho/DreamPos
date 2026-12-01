// Leaving the process (store switch restart, update install): the database
// close is bounded, so a close that never completes (seen after a PIN
// session on Windows) can no longer keep the app running.
import 'dart:async';

import 'package:dreampos/modules/m22_data/application/app_exit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a close that never completes gives up after the timeout', () async {
    final sw = Stopwatch()..start();
    await closeBounded(() => Completer<void>().future, timeout: const Duration(milliseconds: 100));
    expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('a failing close is swallowed; a quick close completes', () async {
    await closeBounded(() async => throw StateError('closed twice'));
    var closed = false;
    await closeBounded(() async => closed = true);
    expect(closed, isTrue);
    expect(restartCloseTimeout, const Duration(seconds: 3));
  });
}
