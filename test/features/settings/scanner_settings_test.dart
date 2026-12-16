// «Сканер штрихкодов» in Settings › Кассы и устройства (SCR-SET-16,
// PICKER_SPEC §7.5 пп. 2, 9): the prefix of a slow Bluetooth scanner, the
// speed and the shortest code are kept on this device; «Проверить сканер»
// shows what a scan brought and how it was told.
import 'package:dreampos/core/hardware/scan_config.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/settings/sections/devices_section.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<(Fixture, ProviderContainer)> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final f = (await tester.runAsync(Fixture.create))!;
  final container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(f.db)]);
  container.read(sessionProvider.notifier).login(f.owner);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: const MaterialApp(home: Scaffold(body: DevicesSection())),
  ));
  await _settle(tester);
  return (f, container);
}

/// Frames for menus and dialogs (no pumpAndSettle: the section has a
/// looping progress indicator while the registers load).
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _close(WidgetTester tester, Fixture f, ProviderContainer container) async {
  await tester.pumpWidget(const SizedBox());
  container.dispose();
  await tester.pump(const Duration(seconds: 2));
  await tester.runAsync(() => f.db.close().timeout(const Duration(seconds: 5), onTimeout: () {}));
}

Future<void> _keys(WidgetTester tester, String text, {int gapMs = 0}) async {
  for (final ch in text.split('')) {
    if (gapMs > 0) await tester.pump(Duration(milliseconds: gapMs));
    final key = LogicalKeyboardKey(ch.toLowerCase().codeUnitAt(0));
    await tester.sendKeyDownEvent(key, character: ch);
    await tester.sendKeyUpEvent(key);
  }
  if (gapMs > 0) await tester.pump(Duration(milliseconds: gapMs));
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump();
}

Future<void> _pick(WidgetTester tester, String key, String item) async {
  await tester.tap(find.byKey(Key(key)));
  await _frames(tester);
  await tester.tap(find.text(item).last);
  await _frames(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the prefix, the speed and the shortest code are kept on this device', (tester) async {
    final (f, container) = await _pump(tester);
    final l = L.current;
    expect(container.read(scanConfigProvider), const ScanConfig());
    await tester.ensureVisible(find.byKey(const Key('scanner-prefix')));
    await _pick(tester, 'scanner-prefix', 'STX (Ctrl+B)');
    await _pick(tester, 'scanner-interval', l.settingsScanMs('50'));
    await _pick(tester, 'scanner-min-length', '6');
    expect(
      container.read(scanConfigProvider),
      const ScanConfig(prefix: HidScanPrefix.stx, maxIntervalMs: 50, minLength: 6),
    );
    final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
    expect(prefs.getString(ScanConfigNotifier.prefixKey), 'stx');
    expect(prefs.getInt(ScanConfigNotifier.intervalKey), 50);
    expect(prefs.getInt(ScanConfigNotifier.minLengthKey), 6);
    await _close(tester, f, container);
  });

  testWidgets('saved settings are read back; an unknown value falls back to the default', (tester) async {
    SharedPreferences.setMockInitialValues({
      ScanConfigNotifier.prefixKey: 'f7',
      ScanConfigNotifier.intervalKey: 999,
      ScanConfigNotifier.minLengthKey: 5,
    });
    final (f, container) = await _pump(tester);
    expect(container.read(scanConfigProvider), const ScanConfig(prefix: HidScanPrefix.f7, minLength: 5));
    await _close(tester, f, container);
  });

  testWidgets('«Проверить сканер»: a fast scan, a prefixed slow scan, slow typing', (tester) async {
    final (f, container) = await _pump(tester);
    final l = L.current;
    await tester.ensureVisible(find.byKey(const Key('scanner-check')));
    await tester.tap(find.byKey(const Key('scanner-check')));
    await _frames(tester);
    expect(find.text(l.settingsScanCheckPrompt), findsOneWidget);

    await _keys(tester, '4780000000011');
    expect(find.text(l.settingsScanCheckOk), findsOneWidget);
    expect(find.text('4780000000011'), findsOneWidget);
    expect(find.text('EAN-13 · ${l.settingsScanCheckLength('13')} · ${l.settingsScanCheckBySpeed}'), findsOneWidget);

    // a phone box: the IMEI and the S/N next to the product barcode are named
    await _keys(tester, '356938035643809');
    expect(find.text('${l.settingsScanCheckImei} · ${l.settingsScanCheckLength('15')} · ${l.settingsScanCheckBySpeed}'),
        findsOneWidget);
    await _keys(tester, 'R58W12ABCDE');
    expect(find.text('${l.settingsScanCheckSerial} · ${l.settingsScanCheckLength('11')} · ${l.settingsScanCheckBySpeed}'),
        findsOneWidget);

    // a person (or a slow scanner without its prefix)
    await _keys(tester, '4780', gapMs: 100);
    expect(find.text(l.settingsScanCheckOk), findsNothing);
    expect(find.text(l.settingsScanCheckSlow('4780')), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget, reason: 'the Enter did not close the window');

    await tester.tap(find.text(l.commonClose));
    await _frames(tester);

    // with the F7 prefix set, a slow scanner is recognised by it
    container.read(scanConfigProvider.notifier).set(const ScanConfig(prefix: HidScanPrefix.f7));
    await tester.pump();
    await tester.tap(find.byKey(const Key('scanner-check')));
    await _frames(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.f7);
    await _keys(tester, 'AB12', gapMs: 120);
    expect(find.text('AB12'), findsOneWidget);
    expect(find.text('${l.settingsScanCheckLength('4')} · ${l.settingsScanCheckByPrefix}'), findsOneWidget);
    await tester.tap(find.text(l.commonClose));
    await _frames(tester);
    await _close(tester, f, container);
  });

  testWidgets('«Проверить сканер»: a fast code shorter than the shortest code is told apart from slow typing; '
      'Enter on «Закрыть» after slow typing does not close the window; a marking code is named', (tester) async {
    final (f, container) = await _pump(tester);
    final l = L.current;
    await tester.ensureVisible(find.byKey(const Key('scanner-check')));
    await tester.tap(find.byKey(const Key('scanner-check')));
    await _frames(tester);

    await _keys(tester, '123');
    expect(find.text(l.settingsScanCheckShort('123', '4')), findsOneWidget);
    expect(find.text(l.settingsScanCheckSlow('123')), findsNothing);

    // the focus on «Закрыть», then slow typing and Enter
    Focus.of(tester.element(find.text(l.commonClose))).requestFocus();
    await tester.pump();
    await _keys(tester, '4780', gapMs: 100);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(l.settingsScanCheckSlow('4780')), findsOneWidget);

    // 01 + GTIN-14 + 21 (serial): a marking code; 01 + GTIN + 17 (expiry): not
    await _keys(tester, '0104780000000011' '21ABC12');
    expect(find.textContaining(l.settingsScanCheckMarking), findsOneWidget);
    await _keys(tester, '0104780000000011' '17261231');
    expect(find.textContaining(l.settingsScanCheckMarking), findsNothing);
    expect(find.textContaining(l.settingsScanCheckLength('24')), findsOneWidget);

    await tester.tap(find.text(l.commonClose));
    await _frames(tester);
    await _close(tester, f, container);
  });
}
