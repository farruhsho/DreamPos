import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/bootstrap.dart';
import 'app/migration_blocked_screen.dart';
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
    final boot = await bootstrap();
    if (boot.block == DbBlock.newer) {
      runApp(NewerDatabaseApp(uiLocale: boot.uiLocale, fileSchema: boot.newerSchema!, fileLabel: boot.fileSchema));
      return;
    }
    if (boot.blocked) {
      runApp(MigrationBlockedApp(uiLocale: boot.uiLocale, boot: boot));
      return;
    }
    runApp(ProviderScope(overrides: boot.overrides, child: const DreamPosApp()));
  }, (error, stack) {
    final l = log;
    if (l != null) {
      l.recordZone(error, stack);
    } else {
      debugPrint('Uncaught before the crash log: $error\n$stack');
    }
  });
}
