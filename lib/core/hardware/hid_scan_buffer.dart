import 'dart:async';

/// Tells a keyboard-wedge (HID) barcode scanner from a person at the
/// keyboard by timing (PICKER_SPEC §7.5 п. 2, PW W39).
///
/// A scanner "types" the code a few milliseconds per character and ends it
/// with Enter; a person types much slower. Characters are held while they
/// keep coming less than [maxGap] apart: the first one waits at most
/// [maxGap] until it is clear who is typing. Enter while characters are
/// held, at least [minLength] of them, is a scan: [onScan] gets the code
/// and the held events are dropped. Anything else — the gap ran out, a
/// short burst ended with Enter, another key came, [flush] was called —
/// hands the held events back in order to [onHuman], which replays them.
///
/// The gap is measured by a timer restarted on every key event of the
/// burst ([add], and [touch] for key releases and modifiers). A timer that
/// fires late means the UI thread was busy and the next key may still be on
/// its way: on Windows the engine sends one key event at a time and waits
/// for the reply, and the timer's wake-up is fetched before queued keyboard
/// input. Then the buffer waits [retryGap] more (up to [maxRetries] times)
/// before deciding a person typed.
///
/// A slow Bluetooth scanner (§7.5 п. 9) is told by its prefix instead:
/// after [startPrefixed] every character is held, however slow, until Enter
/// (a scan) or a gap of [prefixGap] (a person after all: replayed).
class HidScanBuffer<E> {
  HidScanBuffer({
    required this.onScan,
    required this.onHuman,
    this.maxGap = const Duration(milliseconds: 30),
    this.minLength = 4,
    this.prefixGap = const Duration(milliseconds: 500),
    this.maxLength = 256,
    this.retryGap = const Duration(milliseconds: 15),
    this.maxRetries = 4,
    Duration Function()? clock,
  }) : _clock = clock ?? _monotonic();

  /// A scan was read: [code] is the characters before Enter.
  final void Function(String code) onScan;

  /// The held events were typed by a person: replay them, oldest first.
  final void Function(List<E> events) onHuman;

  /// `scan_hid_max_interval_ms` (PW W39); a change applies from the next
  /// key.
  Duration maxGap;

  /// `scan_min_length` (ПР‑ПДБ‑08).
  int minLength;

  /// The longest gap inside a burst that began with the scanner's prefix.
  Duration prefixGap;

  /// A burst longer than this without Enter is not a scan.
  final int maxLength;

  /// Extra wait after a timer that fired late (the thread was busy).
  final Duration retryGap;
  final int maxRetries;

  /// Real (monotonic) time, to tell a late timer.
  final Duration Function() _clock;

  static Duration Function() _monotonic() {
    final sw = Stopwatch()..start();
    return () => sw.elapsed;
  }

  /// How much later than due a timer may fire and still count as on time.
  static const _lateSlack = Duration(milliseconds: 5);

  final _events = <E>[];
  final _text = StringBuffer();
  Timer? _timer;
  Duration _armedAt = Duration.zero;
  Duration _armedFor = Duration.zero;
  int _retries = 0;
  bool _prefixed = false;

  /// Whether the last scan began with the scanner's prefix (not told by
  /// speed).
  bool lastScanPrefixed = false;

  /// Whether the last [enter] came after a fast burst shorter than
  /// [minLength] (replayed, not a scan).
  bool lastEnterShort = false;

  /// Whether characters are being held (or the prefix arrived and the
  /// characters are awaited).
  bool get holding => _events.isNotEmpty || _prefixed;

  /// The scanner's prefix arrived (§7.5 п. 9): characters a person typed
  /// before it are replayed first; then every character is held until
  /// Enter, a gap of [prefixGap] or [flush].
  void startPrefixed() {
    flush();
    _prefixed = true;
    _restart();
  }

  /// A printable [character] arrived with its key [event]. Returns true when
  /// it is held (the caller reports the key as handled), false when the
  /// caller must let it through: [canStart] false (a space never starts a
  /// code) with nothing held, or the burst is already too long.
  bool add(E event, String character, {bool canStart = true}) {
    if (_events.isEmpty && !canStart && !_prefixed) return false;
    if (_events.length >= maxLength) {
      flush();
      return false;
    }
    _events.add(event);
    _text.write(character);
    _restart();
    return true;
  }

  /// Another key event of the burst (a key release, Shift, Ctrl…): the gap
  /// starts again. Nothing happens when nothing is held.
  void touch() {
    if (holding) _restart();
  }

  /// Enter arrived. Returns true when it ends a scan (the caller consumes the
  /// Enter); false when nothing or too little was held (the held characters
  /// were replayed first, so the Enter follows them). After the prefix any
  /// non-empty code is a scan.
  bool enter() {
    final prefixed = _prefixed;
    lastEnterShort = !prefixed && _events.isNotEmpty && _text.length < minLength;
    if (_events.isEmpty) {
      _reset();
      return false;
    }
    if (!prefixed && _text.length < minLength) {
      flush();
      return false;
    }
    final code = _text.toString();
    _reset();
    lastScanPrefixed = prefixed;
    onScan(code);
    return true;
  }

  /// The held characters were typed by a person: replays them now.
  void flush() {
    if (_events.isEmpty) {
      _reset();
      return;
    }
    final events = List<E>.of(_events);
    _reset();
    onHuman(events);
  }

  /// Drops whatever is held without replaying it.
  void clear() => _reset();

  void _restart() {
    _retries = 0;
    _arm(_prefixed ? prefixGap : maxGap);
  }

  void _arm(Duration d) {
    _timer?.cancel();
    _armedAt = _clock();
    _armedFor = d;
    _timer = Timer(d, _expired);
  }

  void _expired() {
    final late = _clock() - _armedAt > _armedFor + _lateSlack;
    if (late && _retries < maxRetries) {
      _retries++;
      _arm(retryGap);
      return;
    }
    flush();
  }

  void _reset() {
    _timer?.cancel();
    _timer = null;
    _retries = 0;
    _prefixed = false;
    _events.clear();
    _text.clear();
  }

  void dispose() => _reset();
}
