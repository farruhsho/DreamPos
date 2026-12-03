// The window-level scanner hook on its own (a bare app with a text field and
// a button): what is held, consumed or replayed, and how a person's keys
// come out. Key events never type text in widget tests: text in a field here
// was put there by the hook's replay.
import 'package:dreampos/core/hardware/hid_scan_listener.dart';
import 'package:dreampos/core/hardware/scan_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

LogicalKeyboardKey _keyFor(String ch) => switch (ch) {
      '-' => LogicalKeyboardKey.minus,
      '+' => LogicalKeyboardKey.numpadAdd,
      ' ' => LogicalKeyboardKey.space,
      _ => LogicalKeyboardKey(ch.toLowerCase().codeUnitAt(0)),
    };

class _Rig {
  _Rig(this.tester);
  final WidgetTester tester;
  final scans = <String>[];
  final field = TextEditingController();
  final fieldFocus = FocusNode(debugLabel: 'field');
  final buttonFocus = FocusNode(debugLabel: 'button');
  var pressed = 0;
  var ctrlL = 0;
  late final listener = HidScanListener(active: () => true, onScan: scans.add);

  Future<void> pump({List<TextInputFormatter>? formatters, int? maxLength, bool readOnly = false}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.keyL, control: true): () => ctrlL++},
          child: Column(children: [
            TextField(
              controller: field,
              focusNode: fieldFocus,
              inputFormatters: formatters,
              maxLength: maxLength,
              readOnly: readOnly,
            ),
            ElevatedButton(focusNode: buttonFocus, onPressed: () => pressed++, child: const Text('button')),
          ]),
        ),
      ),
    ));
    listener.attach();
    addTearDown(() {
      listener.detach();
      field.dispose();
      fieldFocus.dispose();
      buttonFocus.dispose();
    });
  }

  /// A scanner: no time between the keys. Upper-case letters come with
  /// Shift, as a real HID scanner sends them. Returns the handled flags.
  Future<List<bool>> scan(String code, {bool enter = true}) async {
    final handled = <bool>[];
    for (final ch in code.split('')) {
      final upper = ch != ch.toLowerCase();
      if (upper) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      handled.add(await tester.sendKeyDownEvent(_keyFor(ch), character: ch));
      await tester.sendKeyUpEvent(_keyFor(ch));
      if (upper) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
    if (enter) {
      handled.add(await tester.sendKeyDownEvent(LogicalKeyboardKey.enter));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    }
    return handled;
  }

  /// A person: 100 ms between the keys (the hook decides within 30 ms of
  /// fake time, at most 90 ms when its timer looks late against the real
  /// clock of a busy test machine).
  Future<void> type(String text) async {
    for (final ch in text.split('')) {
      await tester.sendKeyEvent(_keyFor(ch), character: ch);
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

void main() {
  testWidgets('nothing has the focus yet: a scan is still caught', (tester) async {
    final scans = <String>[];
    final listener = HidScanListener(active: () => true, onScan: scans.add);
    await tester.pumpWidget(const SizedBox());
    listener.attach();
    addTearDown(listener.detach);
    expect(FocusManager.instance.primaryFocus, isNull);
    final handled = <bool>[];
    for (final ch in '4780000000011'.split('')) {
      handled.add(await tester.sendKeyDownEvent(_keyFor(ch), character: ch));
      await tester.sendKeyUpEvent(_keyFor(ch));
    }
    handled.add(await tester.sendKeyDownEvent(LogicalKeyboardKey.enter));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    expect(handled, everyElement(isTrue));
    expect(scans, ['4780000000011']);
  });

  testWidgets('upper-case code with Shift between the characters is one scan; nothing reaches the field',
      (tester) async {
    final r = _Rig(tester);
    await r.pump();
    r.fieldFocus.requestFocus();
    await tester.pump();
    final handled = await r.scan('AB-1234');
    expect(handled, everyElement(isTrue));
    expect(r.scans, ['AB-1234']);
    await tester.pump(const Duration(milliseconds: 100));
    expect(r.field.text, isEmpty);
  });

  testWidgets('a space inside a code does not press the focused button; a person\'s space does', (tester) async {
    final r = _Rig(tester);
    await r.pump();
    r.buttonFocus.requestFocus();
    await tester.pump();
    await r.scan('AB 1234');
    await tester.pump(const Duration(milliseconds: 100));
    expect(r.scans, ['AB 1234']);
    expect(r.pressed, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(r.pressed, 1, reason: 'a space never starts a code: it passes at once');
  });

  testWidgets('Ctrl+] inside a GS1 marking code is the group separator, not the end of the burst',
      (tester) async {
    final r = _Rig(tester);
    await r.pump();
    r.fieldFocus.requestFocus();
    await tester.pump();
    await r.scan('0104780000000011' '21ABC+12', enter: false);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    expect(await tester.sendKeyDownEvent(LogicalKeyboardKey.bracketRight), isTrue);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.bracketRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await r.scan('91EE06');
    expect(r.scans, ['0104780000000011' '21ABC+12\u001d91EE06']);
    await tester.pump(const Duration(milliseconds: 100));
    expect(r.field.text, isEmpty);
  });

  testWidgets('a person: typing reaches the field through its formatters, length limit and selection',
      (tester) async {
    final r = _Rig(tester);
    await r.pump(formatters: [FilteringTextInputFormatter.digitsOnly], maxLength: 3);
    r.fieldFocus.requestFocus();
    await tester.pump();
    await r.type('a1b2c34');
    expect(r.field.text, '123');
    expect(r.scans, isEmpty);
    r.field.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
    await r.type('9');
    expect(r.field.text, '9', reason: 'a typed character replaces the selection');
    expect(r.field.selection, const TextSelection.collapsed(offset: 1));
  });

  testWidgets('a read-only field gets nothing', (tester) async {
    final r = _Rig(tester);
    await r.pump(readOnly: true);
    r.fieldFocus.requestFocus();
    await tester.pump();
    await r.type('12');
    expect(r.field.text, isEmpty);
  });

  testWidgets('a character typed just before Ctrl stays a character: Ctrl+L fires once, for the real L',
      (tester) async {
    final r = _Rig(tester);
    await r.pump();
    r.fieldFocus.requestFocus();
    await tester.pump();
    // 'l', then Ctrl within the 30 ms, then L: Ctrl+L
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL, character: 'l');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 100));
    expect(r.field.text, 'l');
    expect(r.ctrlL, 1);

    // the timer runs out while Ctrl is held: the character is still typed
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL, character: 'l');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(r.field.text, 'll');
    expect(r.ctrlL, 1);
  });

  testWidgets('a key repeat ends the burst at once; held keys come out first, in order', (tester) async {
    final r = _Rig(tester);
    await r.pump();
    r.fieldFocus.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.digit1, character: '1');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2, character: '2');
    expect(r.field.text, isEmpty, reason: 'held');
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.digit1, character: '1');
    expect(r.field.text, '12');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.digit1);
    expect(r.scans, isEmpty);
  });

  testWidgets('inactive: every key passes untouched', (tester) async {
    final scans = <String>[];
    final listener = HidScanListener(active: () => false, onScan: scans.add);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: TextField(autofocus: true))));
    listener.attach();
    addTearDown(listener.detach);
    await tester.pump();
    final handled = <bool>[];
    for (final ch in '47800011'.split('')) {
      handled.add(await tester.sendKeyEvent(_keyFor(ch), character: ch));
    }
    handled.add(await tester.sendKeyEvent(LogicalKeyboardKey.enter));
    expect(handled, everyElement(isFalse));
    expect(scans, isEmpty);
  });

  // ----------------------------------------------- slow scanner prefix (§7.5 п. 9)

  /// A slow Bluetooth scanner: [prefix] keys, then [code] 120 ms per
  /// character, then Enter. Returns the handled flags of the key-downs.
  Future<List<bool>> slowScan(WidgetTester tester, String code, Future<bool> Function() prefix) async {
    final handled = <bool>[await prefix()];
    for (final ch in code.split('')) {
      await tester.pump(const Duration(milliseconds: 120));
      handled.add(await tester.sendKeyDownEvent(_keyFor(ch), character: ch));
      await tester.sendKeyUpEvent(_keyFor(ch));
    }
    await tester.pump(const Duration(milliseconds: 120));
    handled.add(await tester.sendKeyDownEvent(LogicalKeyboardKey.enter));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    return handled;
  }

  Future<bool> ctrlB(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    final h = await tester.sendKeyDownEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    return h;
  }

  Future<bool> f7(WidgetTester tester) async {
    final h = await tester.sendKeyDownEvent(LogicalKeyboardKey.f7);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.f7);
    return h;
  }

  testWidgets('STX prefix (Ctrl+B): a slow scanner is one scan; nothing reaches the field', (tester) async {
    final r = _Rig(tester);
    await r.pump();
    r.listener.configure(const ScanConfig(prefix: HidScanPrefix.stx));
    r.fieldFocus.requestFocus();
    await tester.pump();
    final handled = await slowScan(tester, '4780000000011', () => ctrlB(tester));
    expect(handled, everyElement(isTrue));
    expect(r.scans, ['4780000000011']);
    expect(r.listener.lastScanPrefixed, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(r.field.text, isEmpty);

    // a fast scanner still works next to it, told by speed
    await r.scan('4780000000028');
    expect(r.scans.last, '4780000000028');
    expect(r.listener.lastScanPrefixed, isFalse);
  });

  testWidgets('F7 prefix: a slow scanner with the focus on a button; its Enter does not press it', (tester) async {
    final r = _Rig(tester);
    await r.pump();
    r.listener.prefix = HidScanPrefix.f7;
    r.buttonFocus.requestFocus();
    await tester.pump();
    expect(await slowScan(tester, 'AB 12', () => f7(tester)), everyElement(isTrue));
    expect(r.scans, ['AB 12']);
    expect(r.pressed, 0);
  });

  testWidgets('without a prefix set, Ctrl+B and F7 pass and slow characters are typing', (tester) async {
    final r = _Rig(tester);
    await r.pump();
    r.fieldFocus.requestFocus();
    await tester.pump();
    expect(await ctrlB(tester), isFalse);
    expect(await f7(tester), isFalse);
    await slowScan(tester, '4780', () async => false);
    expect(r.scans, isEmpty);
    expect(r.field.text, '4780');
  });

  testWidgets('the prefix and then a pause: the characters are typed after all', (tester) async {
    final r = _Rig(tester);
    await r.pump();
    r.listener.prefix = HidScanPrefix.f7;
    r.fieldFocus.requestFocus();
    await tester.pump();
    await f7(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1, character: '1');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2, character: '2');
    expect(r.field.text, isEmpty, reason: 'held after the prefix');
    await tester.pump(const Duration(milliseconds: 600));
    expect(r.field.text, '12');
    expect(r.scans, isEmpty);
  });

  testWidgets('the prefix key never passes, even while the hook is off (a code field, the sale-success window)',
      (tester) async {
    var on = false;
    final scans = <String>[];
    final listener = HidScanListener(active: () => on, onScan: scans.add, prefix: HidScanPrefix.stx);
    final field = TextEditingController();
    addTearDown(field.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: TextField(controller: field, autofocus: true))));
    listener.attach();
    addTearDown(listener.detach);
    await tester.pump();
    expect(await ctrlB(tester), isTrue, reason: 'consumed: the browser would type «b» for it');
    // the code itself goes on as typed input, as before
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.digit4, character: '4'), isFalse);
    listener.prefix = HidScanPrefix.f7;
    expect(await f7(tester), isTrue, reason: 'consumed: the browser would open caret browsing');
    expect(scans, isEmpty);

    on = true;
    expect(await f7(tester), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });
}
