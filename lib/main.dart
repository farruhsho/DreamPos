import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/app_hooks.dart';
import 'app/bootstrap.dart';
import 'app/instance_lock_platform.dart';
import 'app/newer_db_screen.dart';
import 'app/web_tab_screen.dart';
import 'core/diagnostics/crash_log.dart';
import 'core/db/db_location.dart';
import 'core/db/web_db.dart';
import 'core/diagnostics/crash_log_platform.dart';
import 'core/platform/web_runtime.dart';
import 'core/providers.dart' show UiLocaleNotifier;

Future<void> main() async {
  // ПР‑127 stage 1: uncaught errors of every zone go to the local crash log.
  CrashLog? log;
  await runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    log = (await createCrashLog())..install();
    // Store profiles (R5b): choose the store's data folder before anything
    // opens the database; any problem ⇒ the default (single-store) paths.
    // Web: always the default (one store per browser).
    await DbLocation.activateProfile();
    // One running copy per store: on desktop a copy started while another
    // keeps this store's data open waits for it, then explains and exits;
    // in the browser one tab holds DreamPOS (docs/WEB.md).
    if (kIsWeb) {
      if (!await _holdWebTab()) return;
    } else if (!await holdAppInstance(_uiLocale)) {
      return;
    }
    await _start();
  }, (error, stack) {
    final l = log;
    if (l != null) {
      l.recordZone(error, stack);
    } else {
      debugPrint('Uncaught before the crash log: $error\n$stack');
    }
  });
}

Bootstrap? _boot;

/// Web: bumped when another tab takes DreamPOS over ([_webTabLost]); a
/// start begun under an older value must not show the app (two active tabs
/// would run two sync loops with one register id).
var _tabGeneration = 0;

/// Web: «Открыть здесь» was tapped; further taps do nothing.
var _openingHere = false;

/// Web: the browser database did not open within this time (a blocked
/// worker, a broken download): an error screen replaces the blank page.
const _webStartTimeout = Duration(seconds: 90);

Future<void> _start() async {
  final Bootstrap boot;
  if (kIsWeb) {
    final generation = _tabGeneration;
    try {
      boot = await bootstrap().timeout(_webStartTimeout);
    } catch (e, st) {
      debugPrint('Web start failed: $e $st');
      if (generation != _tabGeneration) return; // the «taken» screen stays
      runApp(WebStartErrorApp(uiLocale: await _uiLocale(), details: '$e'));
      return;
    }
    if (generation != _tabGeneration) {
      // Another tab took over while this one was starting: never run the
      // app here, close the database this start opened.
      try {
        await boot.db?.close();
      } catch (_) {}
      return;
    }
    _boot = boot;
    if (WebDb.storageLost) WebRuntime.setLeaveGuard(() => true);
  } else {
    boot = _boot = await bootstrap();
  }
  if (boot.blocked) {
    runApp(NewerDatabaseApp(uiLocale: boot.uiLocale, fileSchema: boot.newerSchema!));
    return;
  }
  runApp(ProviderScope(overrides: [...boot.overrides, ...appHookOverrides], child: const DreamPosApp()));
}

Future<String> _uiLocale() async {
  try {
    return (await SharedPreferences.getInstance()).getString(UiLocaleNotifier.prefsKey) ?? 'ru';
  } catch (_) {
    return 'ru';
  }
}

/// Web build: storage that is not evicted, and one active tab per browser
/// (docs/WEB.md). False when another tab has DreamPOS open: this tab shows
/// «Открыть здесь» and starts only when the user takes over.
Future<bool> _holdWebTab() async {
  unawaited(WebRuntime.persistStorage());
  if (await WebRuntime.holdSingleTab(onLost: _webTabLost)) return true;
  runApp(WebTabBlockedApp(
    uiLocale: await _uiLocale(),
    taken: false,
    onOpenHere: () async {
      if (_openingHere) return;
      _openingHere = true;
      await WebRuntime.holdSingleTab(steal: true, onLost: _webTabLost);
      await _start();
    },
  ));
  return false;
}

/// Another tab took DreamPOS over: this one stops (the app tree and its
/// sync loop are disposed, the database is closed).
Future<void> _webTabLost() async {
  _tabGeneration++;
  final locale = await _uiLocale();
  runApp(WebTabBlockedApp(uiLocale: locale, taken: true, onOpenHere: WebRuntime.reload));
  final db = _boot?.db;
  _boot = null;
  try {
    await db?.close();
  } catch (_) {}
}
