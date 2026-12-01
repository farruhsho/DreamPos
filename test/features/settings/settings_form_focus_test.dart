// The settings form keeps its own focus scope (so Ctrl+S works after a click
// outside a text field), but Tab must still leave the form: past the last
// field it goes on to the controls around it, not back to the first field.
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/settings/settings_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Form extends ConsumerStatefulWidget {
  const _Form();
  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> with SettingsFormMixin<_Form> {
  @override
  List<String> get formKeys => const ['a', 'b'];

  @override
  Widget build(BuildContext context) => buildForm(title: 'Форма', children: [
        TextFormField(key: const Key('field-a'), controller: ctl('a')),
        TextFormField(key: const Key('field-b'), controller: ctl('b')),
      ]);
}

bool _focusedIn(Key key) {
  final c = FocusManager.instance.primaryFocus?.context;
  if (c == null) return false;
  var found = c.widget.key == key;
  c.visitAncestorElements((e) {
    if (e.widget.key == key) found = true;
    return !found;
  });
  return found;
}

void main() {
  testWidgets('Tab past the last field leaves the form; Shift+Tab past the first too', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [settingsProvider.overrideWith((ref) => Stream.value(const <String, String>{}))],
      child: MaterialApp(
        home: Scaffold(
          body: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextButton(key: const Key('before'), onPressed: () {}, child: const Text('before')),
            const Expanded(child: _Form()),
            TextButton(key: const Key('after'), onPressed: () {}, child: const Text('after')),
          ]),
        ),
      ),
    ));
    await tester.pump();

    await tester.tap(find.byKey(const Key('field-b')));
    await tester.pump();
    expect(_focusedIn(const Key('field-b')), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_focusedIn(const Key('field-a')), isFalse, reason: 'no wrap-around inside the form');
    expect(_focusedIn(const Key('after')), isTrue, reason: 'went on to the control after the form');

    await tester.tap(find.byKey(const Key('field-a')));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_focusedIn(const Key('field-b')), isFalse);
    expect(_focusedIn(const Key('before')), isTrue, reason: 'went back to the control before the form');
  });
}
