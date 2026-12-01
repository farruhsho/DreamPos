// Screenshots of the Э0 g6 screens (skipped without SCREENSHOTS=1):
// SET‑45 «О программе» with an update available and the SYS‑32 strip, the
// crash log block, the clock-skew warning of the sync card and the
// «База создана более новой версией» screen (bridge 1.9 item 1).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:dreampos/app/newer_db_screen.dart';
import 'package:dreampos/core/diagnostics/crash_log.dart';
import 'package:dreampos/core/env/app_env.dart';
import 'package:dreampos/modules/m22_data/application/update_controller.dart';
import 'package:dreampos/modules/m22_data/application/updater.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/domain/update_manifest.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../design/support/load_dd_fonts.dart';
import '../../ux/harness.dart';

const _castUrl = 'https://updates.example.test/stable/appcast.json';

void main() {
  testWidgets('about, updates, crash log, clock skew', skip: !screenshotsEnabled, (tester) async {
    SharedPreferences.setMockInitialValues({});
    final tmp = Directory.systemTemp.createTempSync('dreampos_ux_release');
    addTearDown(() => tmp.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => tmp.path,
    );
    final installer = utf8.encode('installer ' * 100);
    final cast = utf8.encode(jsonEncode({
      'versions': [
        {
          'version': '1.5.0',
          'build': 150,
          'channel': 'stable',
          'url': 'https://updates.example.test/DreamPOS-1.5.0.exe',
          'sha256': sha256.convert(installer).toString(),
          'size': installer.length,
          'minVersion': '1.2.0',
          'notes': {'ru': 'Быстрее печать чеков, исправления возвратов'},
        },
      ],
    }));
    final log = CrashLog(Directory(p.join(tmp.path, 'logs')));
    log.record(StateError('layout overflow'), StackTrace.current);
    log.record(StateError('printer timeout'), StackTrace.current);
    final h = await UxHarness.start(tester, overrides: [
      appEnvProvider.overrideWithValue(const AppEnv(updateUrl: _castUrl)),
      updaterProvider.overrideWithValue(Updater(
        client: MockClient((r) async =>
            r.url.toString() == _castUrl ? http.Response.bytes(cast, 200) : http.Response.bytes(installer, 200)),
        current: SemVer.parse('1.0.0'),
        build: 1,
        tempDir: () async => Directory(p.join(tmp.path, 'updates'))..createSync(recursive: true),
      )),
      crashLogProvider.overrideWithValue(log),
    ]);
    await tester.runAsync(() async {
      for (final e in {
        SyncKeys.connected: '1',
        SyncKeys.storeId: 'store-1',
        SyncKeys.storeName: 'Магазин',
        SyncKeys.email: 'owner@example.test',
        SyncKeys.clockSkewMs: '-420000',
      }.entries) {
        await h.db.customStatement('INSERT OR REPLACE INTO sync_state(key, value) VALUES (?, ?)', [e.key, e.value]);
      }
    });
    await tester.runAsync(() => h.container.read(updateControllerProvider.notifier).check());
    final problems = <String>[];
    Future<void> shot(String name) async {
      final errs = await h.shot(name);
      if (errs.isNotEmpty) problems.add('${h.sizeName} $name: ${errs.first.split('\n').first}');
    }

    Future<void> open(String section) async {
      final f = find.byKey(ValueKey('nav-$section'));
      await tester.ensureVisible(f.first);
      await tester.tap(f.first);
      await h.settle();
    }

    for (final size in uxSizes.keys) {
      h.setSize(size);
      await h.settle();
      await h.go('/dashboard');
      await shot('sys32_update_required');
      await h.go('/settings');
      await open('about');
      await shot('settings_about_update');
      final crash = find.byKey(const ValueKey('about-crash-log'));
      await tester.ensureVisible(crash);
      await h.settle();
      await shot('settings_about_crash_log');
      if (size == 'phone') {
        Navigator.of(tester.element(crash)).pop();
        await h.settle();
      }
      await open('sync');
      await shot('settings_sync_clock_skew');
      if (size == 'phone') {
        Navigator.of(tester.element(find.byKey(const ValueKey('sync-status-card')))).pop();
        await h.settle();
      }
    }
    await h.finish();

    // Bridge 1.9 item 1: the whole app when the database is newer.
    await tester.runAsync(loadUxFonts);
    await tester.runAsync(loadDdFonts);
    final key = GlobalKey();
    final dir = Directory(Platform.environment['SCREENSHOTS_DIR'] ?? 'build/screens')..createSync(recursive: true);
    for (final e in uxSizes.entries) {
      tester.view.physicalSize = e.value;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(RepaintBoundary(key: key, child: const NewerDatabaseApp(uiLocale: 'ru', fileSchema: 8)));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File('${dir.path}/${e.key}_newer_db.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
      final err = tester.takeException();
      if (err != null) problems.add('${e.key} newer_db: $err');
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    // ignore: avoid_print
    print(problems.isEmpty ? 'RENDER OK' : 'RENDER PROBLEMS:\n${problems.join('\n')}');
  }, timeout: const Timeout(Duration(minutes: 10)));
}
