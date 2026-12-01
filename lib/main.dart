import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/app_hooks.dart';
import 'app/bootstrap.dart';
import 'app/newer_db_screen.dart';
import 'core/db/db_location.dart';
import 'core/diagnostics/crash_log.dart';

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
