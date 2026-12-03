// Login + setup wizard screenshots. Run: SCREENSHOTS=1 flutter test test/ux/auth_screens_test.dart
import 'package:dreampos/core/providers.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

void main() {
  testWidgets('login and setup screens', (tester) async {
    final h = await UxHarness.start(tester);
    for (final size in uxSizes.keys) {
      h.setSize(size);
      h.container.read(sessionProvider.notifier).logout();
      await h.settle(8);
      await h.shot('login');
    }
    // AUTH-12 tile mode (login_pin_only = 0), one employee locked (W01)
    await tester.runAsync(() => h.db.setSetting('login_pin_only', '0'));
    // (E5 G2a: the lock lives on the cashiers' PIN verifiers)
    await tester.runAsync(() => h.db.customStatement(
        'UPDATE staff_pin_credentials SET failed_attempts = 0, lock_level = 1, locked_until = ?',
        [DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch ~/ 1000]));
    await h.settle(8);
    for (final size in uxSizes.keys) {
      h.setSize(size);
      await h.settle(8);
      await h.shot('login_tiles');
    }
    await tester.runAsync(() => h.db.setSetting('login_pin_only', '1'));
    // setup wizard: pretend setup not done
    await tester.runAsync(() => h.db.setSetting('setup_done', '0'));
    h.container.invalidate(setupDoneProvider);
    await h.settle(8);
    for (final size in uxSizes.keys) {
      h.setSize(size);
      await h.settle();
      await h.shot('setup_step1');
    }
    await h.finish();
  }, skip: !screenshotsEnabled, timeout: const Timeout(Duration(minutes: 5)));
}
