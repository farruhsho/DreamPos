import 'package:dreampos/core/hardware/hid_scan_buffer.dart';
import 'package:flutter_test/flutter_test.dart';

/// Timing is the fake clock of [testWidgets]: `tester.pump(d)` moves it.
/// [realTime] is the buffer's "real" clock (to tell a late timer); it stands
/// still unless a test moves it, so timers always look on time.
void main() {
  late List<String> scans;
  late List<List<String>> human;
  late HidScanBuffer<String> b;
  var realTime = Duration.zero;

  void setUpBuffer() {
    scans = [];
    human = [];
    realTime = Duration.zero;
    b = HidScanBuffer<String>(onScan: scans.add, onHuman: human.add, clock: () => realTime);
  }

  /// Feeds [text] a character every [gapMs] ms; returns how many were held.
  Future<int> type(WidgetTester tester, String text, {int gapMs = 5}) async {
    var held = 0;
    for (var i = 0; i < text.length; i++) {
      if (i > 0) await tester.pump(Duration(milliseconds: gapMs));
      if (b.add(text[i], text[i])) held++;
    }
    return held;
  }

  testWidgets('fast characters + Enter: a scan, nothing replayed', (tester) async {
    setUpBuffer();
    expect(await type(tester, '4601234567890'), 13);
    await tester.pump(const Duration(milliseconds: 5));
    expect(b.enter(), isTrue);
    expect(scans, ['4601234567890']);
    expect(human, isEmpty);
    expect(b.holding, isFalse);
    await tester.pump(const Duration(milliseconds: 100));
    expect(human, isEmpty, reason: 'the timer was cancelled with the scan');
  });

  testWidgets('a person typing: each character is replayed after at most 30 ms', (tester) async {
    setUpBuffer();
    expect(b.add('1', '1'), isTrue);
    await tester.pump(const Duration(milliseconds: 29));
    expect(human, isEmpty, reason: 'still held: it may be the start of a scan');
    await tester.pump(const Duration(milliseconds: 1));
    expect(human, [
      ['1'],
    ]);
    await tester.pump(const Duration(milliseconds: 150));
    expect(b.add('2', '2'), isTrue);
    await tester.pump(const Duration(milliseconds: 30));
    expect(human.last, ['2']);
    expect(scans, isEmpty);
  });

  testWidgets('a short fast burst + Enter is not a scan: replayed before the Enter', (tester) async {
    setUpBuffer();
    await type(tester, '123');
    expect(b.enter(), isFalse);
    expect(human, [
      ['1', '2', '3'],
    ]);
    expect(scans, isEmpty);
  });

  testWidgets('Enter after the gap ran out is an ordinary Enter', (tester) async {
    setUpBuffer();
    await type(tester, '46012345', gapMs: 10);
    await tester.pump(const Duration(milliseconds: 31));
    expect(human.single.join(), '46012345');
    expect(b.enter(), isFalse);
    expect(scans, isEmpty);
  });

  testWidgets('a gap longer than 30 ms splits the burst: the head is human', (tester) async {
    setUpBuffer();
    await type(tester, '46');
    await tester.pump(const Duration(milliseconds: 40));
    expect(human.single, ['4', '6']);
    await type(tester, '01234567890');
    expect(b.enter(), isTrue);
    expect(scans, ['01234567890']);
  });

  testWidgets('a space never starts a code but may be inside one', (tester) async {
    setUpBuffer();
    expect(b.add(' ', ' ', canStart: false), isFalse);
    expect(b.holding, isFalse);
    expect(b.add('A', 'A'), isTrue);
    await tester.pump(const Duration(milliseconds: 3));
    expect(b.add(' ', ' ', canStart: false), isTrue);
    await type(tester, 'B12');
    expect(b.enter(), isTrue);
    expect(scans, ['A B12']);
  });

  testWidgets('flush replays at once; clear drops', (tester) async {
    setUpBuffer();
    await type(tester, 'ab');
    b.flush();
    expect(human.single, ['a', 'b']);
    await type(tester, 'cd');
    b.clear();
    await tester.pump(const Duration(milliseconds: 100));
    expect(human, hasLength(1));
    expect(scans, isEmpty);
  });

  testWidgets('key releases and modifiers keep the burst going (touch)', (tester) async {
    setUpBuffer();
    await type(tester, '46');
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      b.touch(); // the release of '6', Shift, …
    }
    await tester.pump(const Duration(milliseconds: 20));
    expect(human, isEmpty, reason: '80 ms after the last character, but 20 ms after the last key event');
    await type(tester, '01234567890');
    expect(b.enter(), isTrue);
    expect(scans, ['4601234567890']);
    b.touch();
    await tester.pump(const Duration(milliseconds: 100));
    expect(human, isEmpty, reason: 'touch with nothing held does nothing');
  });

  testWidgets('a timer that fires late (busy UI thread) waits a little more before deciding', (tester) async {
    setUpBuffer();
    await type(tester, '4601');
    // the UI thread was busy: the 30 ms timer runs 50 ms of real time later
    realTime += const Duration(milliseconds: 80);
    await tester.pump(const Duration(milliseconds: 30));
    expect(human, isEmpty, reason: 'the next key may still be queued behind the timer');
    // the queued keys arrive during the extra wait: still one scan
    await type(tester, '234567890');
    expect(b.enter(), isTrue);
    expect(scans, ['4601234567890']);

    // a person: the timer fires late, nothing comes during the extra waits
    await type(tester, '7');
    realTime += const Duration(milliseconds: 80);
    await tester.pump(const Duration(milliseconds: 30));
    expect(human, isEmpty);
    await tester.pump(const Duration(milliseconds: 15));
    expect(human.single, ['7'], reason: 'the extra wait fired on time: a person');
  });

  testWidgets('a late timer retries a bounded number of times', (tester) async {
    setUpBuffer();
    await type(tester, '9');
    for (var i = 0; i < 10 && human.isEmpty; i++) {
      realTime += const Duration(milliseconds: 100); // always late
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(human.single, ['9']);
  });

  testWidgets('a burst over maxLength is not held further', (tester) async {
    scans = [];
    human = [];
    b = HidScanBuffer<String>(onScan: scans.add, onHuman: human.add, maxLength: 4, clock: () => Duration.zero);
    expect(await type(tester, '1234'), 4);
    expect(b.add('5', '5'), isFalse);
    expect(human.single.join(), '1234');
    b.dispose();
  });

  // ----------------------------------------------- slow scanner prefix (§7.5 п. 9)

  testWidgets('after the prefix slow characters are held and Enter ends a scan', (tester) async {
    setUpBuffer();
    b.startPrefixed();
    expect(b.holding, isTrue, reason: 'awaiting the characters');
    expect(await type(tester, '4601 23', gapMs: 120), 7, reason: 'slow, and a space too');
    await tester.pump(const Duration(milliseconds: 120));
    expect(human, isEmpty);
    expect(b.enter(), isTrue);
    expect(scans, ['4601 23']);
    expect(b.lastScanPrefixed, isTrue);
    expect(b.holding, isFalse);

    // the next scan without the prefix is told by speed again
    await type(tester, '46012345');
    expect(b.enter(), isTrue);
    expect(b.lastScanPrefixed, isFalse);
  });

  testWidgets('after the prefix a short code is still a scan', (tester) async {
    setUpBuffer();
    b.startPrefixed();
    await type(tester, '12', gapMs: 100);
    expect(b.enter(), isTrue);
    expect(scans, ['12']);
  });

  testWidgets('the prefix with nothing after it: Enter passes, the gap ends the wait', (tester) async {
    setUpBuffer();
    b.startPrefixed();
    expect(b.enter(), isFalse);
    expect(b.holding, isFalse);

    b.startPrefixed();
    await tester.pump(const Duration(milliseconds: 500));
    expect(b.holding, isFalse);
    expect(human, isEmpty);
  });

  testWidgets('after the prefix a gap of prefixGap replays the characters', (tester) async {
    setUpBuffer();
    b.startPrefixed();
    await type(tester, '46', gapMs: 100);
    await tester.pump(const Duration(milliseconds: 499));
    expect(human, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(human.single, ['4', '6']);
    expect(b.holding, isFalse);
  });

  testWidgets('the prefix replays what a person typed before it', (tester) async {
    setUpBuffer();
    await type(tester, 'ab');
    b.startPrefixed();
    expect(human.single, ['a', 'b']);
    expect(b.holding, isTrue);
    b.clear();
  });

  testWidgets('maxGap and minLength apply from the next burst', (tester) async {
    setUpBuffer();
    b
      ..maxGap = const Duration(milliseconds: 60)
      ..minLength = 6;
    expect(await type(tester, '46012', gapMs: 50), 5);
    expect(b.enter(), isFalse, reason: 'shorter than 6');
    expect(human.single.join(), '46012');
    await type(tester, '460123', gapMs: 50);
    expect(b.enter(), isTrue);
    expect(scans, ['460123']);
  });
}
