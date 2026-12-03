import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'hid_scan_buffer.dart';
import 'scan_config.dart';

/// Window-level hook for a keyboard-wedge (HID) barcode scanner
/// (PICKER_SPEC §7.5 п. 2): a scan is caught wherever the keyboard focus is,
/// so the cashier never has to click into a field first.
///
/// It is a [FocusManager] early key handler: it sees every key before the
/// focus tree and the platform text input do. While [active] answers true,
/// printable characters are held by a [HidScanBuffer]; a scan (fast burst +
/// Enter) goes to [onScan] and none of its keys reach the focused widget —
/// no character lands in a focused text field, its Enter does not activate a
/// focused tile or button. Characters a person typed are replayed, oldest
/// first: through the focus tree (shortcuts and key handlers such as
/// `+`/`−` on a receipt line act as before) and, when nothing there handles
/// the key and a text field has the focus, into that field as if typed
/// (its input formatters, length limit and onChanged apply).
///
/// Key releases and modifiers (Shift around upper-case letters) keep a
/// burst going; Ctrl+] inside a burst is the GS1 group separator of marking
/// codes (`\u001d` in the code). Other keys with Ctrl, Alt or Meta, key
/// repeats, IME composition and every key while [active] is false end the
/// burst (it is replayed) and pass untouched.
///
/// A slow Bluetooth scanner is told by its [prefix] instead of its speed
/// (§7.5 п. 9): the prefix key is consumed and the characters after it are
/// held, however slow, until Enter.
class HidScanListener {
  HidScanListener({
    required this.active,
    required this.onScan,
    Duration maxGap = const Duration(milliseconds: 30),
    int minLength = 4,
    this.prefix = HidScanPrefix.none,
  }) {
    _buffer = HidScanBuffer<_Held>(
      onScan: (code) => onScan(code),
      onHuman: _replay,
      maxGap: maxGap,
      minLength: minLength,
    );
  }

  /// Whether scans are caught right now (asked on every key).
  final bool Function() active;

  /// A scan was read.
  final void Function(String code) onScan;

  /// The key the scanner sends before every code (§7.5 п. 9).
  HidScanPrefix prefix;

  /// Applies this device's scanner settings (from the next key on).
  void configure(ScanConfig c) {
    prefix = c.prefix;
    _buffer
      ..maxGap = c.maxGap
      ..minLength = c.minLength;
  }

  /// Whether the last scan was told by the prefix (not by speed).
  bool get lastScanPrefixed => _buffer.lastScanPrefixed;

  /// Whether the last Enter came after a fast burst shorter than the
  /// shortest code (so it was let through, not taken as a scan).
  bool get lastEnterShort => _buffer.lastEnterShort;

  late final HidScanBuffer<_Held> _buffer;
  bool _replaying = false;

  FocusManager? _focusManager;

  /// Starts listening.
  void attach() {
    if (_focusManager != null) return;
    _focusManager = FocusManager.instance..addEarlyKeyEventHandler(_onKey);
    HardwareKeyboard.instance.addHandler(_onUnfocusedKey);
  }

  /// Stops listening; characters still held are dropped.
  void detach() {
    final fm = _focusManager;
    if (fm == null) return;
    fm.removeEarlyKeyEventHandler(_onKey);
    HardwareKeyboard.instance.removeHandler(_onUnfocusedKey);
    _focusManager = null;
    _buffer.clear();
  }

  static final _modifiers = <LogicalKeyboardKey>{
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.capsLock,
    LogicalKeyboardKey.numLock,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
    LogicalKeyboardKey.meta,
  };

  /// GS1 group separator (FNC1) inside marking codes.
  static const _gs = '\u001d';

  /// Ctrl+] — how a keyboard-wedge scanner types the group separator.
  static bool _isGroupSeparator(KeyEvent e) =>
      e.character == _gs ||
      _ctrlOnly &&
          (e.logicalKey == LogicalKeyboardKey.bracketRight || e.physicalKey == PhysicalKeyboardKey.bracketRight);

  /// The scanner's [prefix] key: STX comes as Ctrl+B (the physical key too:
  /// the letter differs on other layouts).
  bool _isPrefix(KeyEvent e) => switch (prefix) {
        HidScanPrefix.none => false,
        HidScanPrefix.stx => e.character == '\u0002' ||
            _ctrlOnly && (e.logicalKey == LogicalKeyboardKey.keyB || e.physicalKey == PhysicalKeyboardKey.keyB),
        HidScanPrefix.f7 => e.logicalKey == LogicalKeyboardKey.f7 && !_chordPressed,
      };

  static bool get _ctrlOnly {
    final hw = HardwareKeyboard.instance;
    return hw.isControlPressed && !hw.isAltPressed && !hw.isMetaPressed;
  }

  static bool _isEnter(LogicalKeyboardKey k) => k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter;

  static bool get _chordPressed {
    final hw = HardwareKeyboard.instance;
    return hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed;
  }

  /// The single printable character [e] types, or null.
  static String? _printable(KeyEvent e) {
    final ch = e.character;
    if (ch == null || ch.isEmpty || ch.runes.length != 1) return null;
    final r = ch.runes.first;
    if (r < 0x20 || r == 0x7f) return null;
    return ch;
  }

  /// [FocusManager] calls no early handler while nothing has the focus
  /// (e.g. before the first field got it): then the scan is caught here.
  bool _onUnfocusedKey(KeyEvent e) =>
      FocusManager.instance.primaryFocus == null && _onKey(e) == KeyEventResult.handled;

  KeyEventResult _onKey(KeyEvent e) {
    if (_replaying) return KeyEventResult.ignored;
    // Key releases and modifiers (Shift around an upper-case letter, Ctrl
    // before the group separator) belong to the burst: the gap restarts. On
    // Windows a key's release reaches the app before the next key is sent.
    if (e is KeyUpEvent || _modifiers.contains(e.logicalKey)) {
      _buffer.touch();
      return KeyEventResult.ignored;
    }
    // The scanner's prefix never reaches the focus tree or the browser,
    // with the hook on or off (on the web Ctrl+B would type «b» into the
    // sale-success window, F7 would open caret browsing); it starts a held
    // burst only while the hook is on.
    if (e is KeyDownEvent && _isPrefix(e)) {
      if (active() && !_composing()) {
        _buffer.startPrefixed();
      } else {
        _buffer.flush();
      }
      return KeyEventResult.handled;
    }
    if (e is! KeyDownEvent || !active() || _composing()) {
      _buffer.flush();
      return KeyEventResult.ignored;
    }
    if (_buffer.holding && _isGroupSeparator(e)) {
      return _buffer.add((event: e, char: _gs), _gs) ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (_chordPressed) {
      _buffer.flush();
      return KeyEventResult.ignored;
    }
    if (_isEnter(e.logicalKey)) {
      return _buffer.enter() ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    final ch = _printable(e);
    if (ch == null) {
      _buffer.flush();
      return KeyEventResult.ignored;
    }
    return _buffer.add((event: e, char: ch), ch, canStart: ch != ' ')
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  /// Replays a person's held keys. A held key had no Ctrl, Alt or Meta; if
  /// one is down by now, the key is typed as text only, so a shortcut
  /// (Ctrl+L, Ctrl+A, Alt+digit) does not fire for it.
  void _replay(List<_Held> held) {
    _replaying = true;
    try {
      for (final h in held) {
        if (h.char == _gs) continue;
        if (_chordPressed || !_dispatch(h.event)) _type(h.char);
      }
    } finally {
      _replaying = false;
    }
  }

  /// Offers [e] to the focus tree the way [FocusManager] does: from the
  /// primary focus up to the root, until a node handles it or stops it.
  /// True when handled.
  static bool _dispatch(KeyEvent e) {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null) return false;
    for (final node in [focus, ...focus.ancestors]) {
      switch (node.onKeyEvent?.call(node, e) ?? KeyEventResult.ignored) {
        case KeyEventResult.handled:
          return true;
        case KeyEventResult.skipRemainingHandlers:
          return false;
        case KeyEventResult.ignored:
          continue;
      }
    }
    return false;
  }

  /// The text field that has the keyboard focus, if any.
  static EditableTextState? _focusedField() {
    final node = FocusManager.instance.primaryFocus;
    final ctx = node?.context;
    if (ctx == null) return null;
    final state = ctx.findAncestorStateOfType<EditableTextState>();
    if (state == null || !state.mounted || state.widget.focusNode != node) return null;
    return state;
  }

  static bool _composing() => _focusedField()?.textEditingValue.composing.isValid ?? false;

  /// Types [ch] into the focused text field the way the platform would.
  static void _type(String ch) {
    final field = _focusedField();
    if (field == null || field.widget.readOnly) return;
    final v = field.textEditingValue;
    final sel = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
    field.userUpdateTextEditingValue(
      TextEditingValue(
        text: v.text.replaceRange(sel.start, sel.end, ch),
        selection: TextSelection.collapsed(offset: sel.start + ch.length),
      ),
      SelectionChangedCause.keyboard,
    );
  }
}

/// A held key and the character it typed.
typedef _Held = ({KeyEvent event, String char});

/// How the scanner hook treats a scan while the keyboard focus is inside
/// this part of the UI (PICKER_SPEC §7.5 пп. 3–4).
///
/// [HidScanZone.input]: a field that expects a code (a gift card, a
/// customer card, a promo code) gets the scan as its own typed input, as
/// before. [HidScanZone.block]: a window that does not expect a scan;
/// [title] names it in the «close it first» message.
class HidScanZone extends StatelessWidget {
  const HidScanZone.input({super.key, required this.child})
      : input = true,
        title = null;

  const HidScanZone.block({super.key, required this.child, this.title}) : input = false;

  /// Whether the focused field takes the scan as its input.
  final bool input;

  /// The window's name for the «close it first» message.
  final String? title;

  final Widget child;

  @override
  Widget build(BuildContext context) => child;

  /// The zone around the keyboard focus, if any.
  static HidScanZone? atFocus() =>
      FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<HidScanZone>();
}
