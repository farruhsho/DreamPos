import 'package:dreampos/app/idle_lock.dart';
import 'package:dreampos/core/hardware/camera/scan_debouncer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ScanDebouncer (unseen for 1.5 s)', () {
    late DateTime now;
    late ScanDebouncer d;
    setUp(() {
      now = DateTime(2026, 12, 1, 10);
      d = ScanDebouncer(clock: () => now);
    });
    void wait(int ms) => now = now.add(Duration(milliseconds: ms));

    test('after a pause (qty dialog) the code still in view is not counted again', () {
      expect(d.accept('A'), isTrue);
      wait(10000); // camera stopped behind the «Кол-во…» dialog
      d.holdAll();
      wait(200);
      expect(d.accept('A'), isFalse);
      wait(1500);
      expect(d.accept('A'), isTrue, reason: 'out of view for the gap after the pause: a new scan');
    });

    test('a code held in view counts once', () {
      expect(d.accept('A'), isTrue);
      for (var i = 0; i < 40; i++) {
        wait(250); // 10 s of frames over the same box
        expect(d.accept('A'), isFalse);
      }
    });

    test('the same code counts again after 1.5 s out of view', () {
      expect(d.accept('A'), isTrue);
      wait(1400);
      expect(d.accept('A'), isFalse, reason: 'seen again before the gap: still the same sighting');
      wait(1500);
      expect(d.accept('A'), isTrue);
    });

    test('other codes pass at once', () {
      expect(d.accept('A'), isTrue);
      wait(100);
      expect(d.accept('B'), isTrue);
      wait(100);
      expect(d.accept('A'), isFalse);
      d.reset();
      expect(d.accept('A'), isTrue);
    });
  });

  group('IdleLockTimer', () {
    late DateTime now;
    setUp(() => now = DateTime(2026, 12, 1, 10));

    test('locks after 5 min in the background, not after 1 min', () {
      final t = IdleLockTimer(timeout: const Duration(minutes: 5), clock: () => now);
      t.backgrounded();
      now = now.add(const Duration(minutes: 1));
      expect(t.resumed(), isFalse);
      t.backgrounded();
      now = now.add(const Duration(minutes: 2));
      t.backgrounded(); // hide + pause: the first moment counts
      now = now.add(const Duration(minutes: 3));
      expect(t.resumed(), isTrue);
      expect(t.resumed(), isFalse, reason: 'a resume without a background phase never locks');
    });
  });
}
