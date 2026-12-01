// One running copy per store: the second taker of a data folder's lock waits,
// then reports it held; after the first releases, it is taken. A folder that
// cannot hold a lock file never stops the app.
import 'dart:io';

import 'package:dreampos/app/instance_lock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('held by another holder: waits, then «held»; free again after release', () async {
    final dir = await Directory.systemTemp.createTemp('dreampos_lock');
    addTearDown(() => dir.delete(recursive: true));
    final (first, r1) = await InstanceLock.acquire(dir, wait: Duration.zero);
    expect(r1, InstanceLockResult.acquired);
    final sw = Stopwatch()..start();
    final (second, r2) =
        await InstanceLock.acquire(dir, wait: const Duration(milliseconds: 300), step: const Duration(milliseconds: 50));
    expect(r2, InstanceLockResult.held);
    expect(second, isNull);
    expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(250), reason: 'it waited for the other copy');
    await first!.release();
    final (third, r3) = await InstanceLock.acquire(dir, wait: Duration.zero);
    expect(r3, InstanceLockResult.acquired);
    await third!.release();
  }, skip: Platform.isWindows ? false : 'Windows locks per handle; POSIX locks per process');

  test('a folder that does not exist: unavailable, never «held»', () async {
    final (lock, r) = await InstanceLock.acquire(Directory(p.join(Directory.systemTemp.path, 'no', 'such', 'dir')));
    expect(lock, isNull);
    expect(r, InstanceLockResult.unavailable);
  });

  testWidgets('«DreamPOS уже открыт» explains and exits', (tester) async {
    var exited = 0;
    await tester.pumpWidget(AlreadyRunningApp(uiLocale: 'ru', onExit: () => exited++));
    await tester.pumpAndSettle();
    expect(find.text('DreamPOS уже открыт'), findsOneWidget);
    await tester.tap(find.text('Выход'));
    expect(exited, 1);
  });
}
