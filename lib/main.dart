import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/app_hooks.dart';
import 'app/bootstrap.dart';
import 'app/instance_lock.dart';
import 'app/newer_db_screen.dart';
import 'core/db/db_location.dart';
import 'core/diagnostics/crash_log.dart';
import 'core/providers.dart' show UiLocaleNotifier;

/// Held for the life of the process (see app/instance_lock.dart).
// ignore: unused_element
InstanceLock? _instanceLock;

Future<void> main() async {
  // ПР‑127 stage 1: uncaught errors of every zone go to the local crash log.
  CrashLog? log;
  await runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    Directory? logs;
    try {
      logs = Directory('${(await DbLocation.dataDir()).path}${Platform.pathSeparator}logs');
    } catch (_) {}
    log = CrashLog(logs)..install();
    // Store profiles (R5b): choose the store's data folder before anything
    // opens the database; any problem ⇒ the default (single-store) paths.
    await DbLocation.activateProfile();
    // One running copy per store: a copy started while another keeps this
    // store's data open waits for it, then explains and exits.
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      final (lock, result) = await InstanceLock.acquire(await DbLocation.profileDir());
      _instanceLock = lock;
      if (result == InstanceLockResult.held) {
        String? locale;
        try {
          locale = (await SharedPreferences.getInstance()).getString(UiLocaleNotifier.prefsKey);
        } catch (_) {}
        runApp(AlreadyRunningApp(uiLocale: locale ?? 'ru'));
        return;
      }
    }
    final boot = await bootstrap();
    if (boot.blocked) {
      runApp(NewerDatabaseApp(uiLocale: boot.uiLocale, fileSchema: boot.newerSchema!));
      return;
    }
    runApp(ProviderScope(overrides: [...boot.overrides, ...appHookOverrides], child: const DreamPosApp()));
  }, (error, stack) {
    final l = log;
    if (l != null) {
      l.recordZone(error, stack);
    } else {
      debugPrint('Uncaught before the crash log: $error\n$stack');
    }
  });
}
