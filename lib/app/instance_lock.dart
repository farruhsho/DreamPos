// One running copy per store (platform-plus R2/R5b): a second DreamPOS
// process must never open the same database (two sync schedulers under one
// device id, two tills numbering receipts with one code). A desktop process
// holds an exclusive lock on `dreampos.lock` in the open store's data folder
// for its whole life; the operating system releases it when the process
// ends, also when it is killed.
//
// A copy started while another one still holds the lock waits for it (the
// restart after a store switch and the relaunch after an update start the
// new copy while the old one is still closing), then — when the other copy
// keeps running — shows «DreamPOS уже открыт» and exits. A lock that cannot
// be used at all (no file, a file system without locks) never stops the app.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path/path.dart' as p;

import '../core/design/design.dart';
import '../core/theme.dart';
import '../l10n/l10n.dart';

/// The exclusive lock of one data folder.
class InstanceLock {
  InstanceLock._(this._file);
  final RandomAccessFile _file;

  static const fileName = 'dreampos.lock';

  /// OS error codes of «the region is locked by another process»: Windows
  /// ERROR_LOCK_VIOLATION / ERROR_SHARING_VIOLATION, POSIX EAGAIN (Linux
  /// 11, macOS 35) and EACCES.
  static const _heldCodes = {33, 32, 11, 35, 13};

  /// Takes the lock of [dir], waiting up to [wait] while another process
  /// holds it. Returns the lock, [InstanceLockResult.held] when another
  /// process kept it, or [InstanceLockResult.unavailable] when locking is
  /// not possible here (the caller then starts normally).
  static Future<(InstanceLock?, InstanceLockResult)> acquire(
    Directory dir, {
    Duration wait = const Duration(seconds: 20),
    Duration step = const Duration(milliseconds: 250),
  }) async {
    RandomAccessFile raf;
    try {
      raf = await File(p.join(dir.path, fileName)).open(mode: FileMode.append);
    } catch (e) {
      debugPrint('Instance lock not opened: $e');
      return (null, InstanceLockResult.unavailable);
    }
    final end = DateTime.now().add(wait);
    while (true) {
      try {
        await raf.lock(FileLock.exclusive);
        return (InstanceLock._(raf), InstanceLockResult.acquired);
      } on FileSystemException catch (e) {
        final code = e.osError?.errorCode;
        if (code == null || !_heldCodes.contains(code)) {
          debugPrint('Instance lock not taken: $e');
          await _closeQuietly(raf);
          return (null, InstanceLockResult.unavailable);
        }
        if (!DateTime.now().isBefore(end)) {
          await _closeQuietly(raf);
          return (null, InstanceLockResult.held);
        }
        await Future<void>.delayed(step);
      } catch (e) {
        debugPrint('Instance lock not taken: $e');
        await _closeQuietly(raf);
        return (null, InstanceLockResult.unavailable);
      }
    }
  }

  static Future<void> _closeQuietly(RandomAccessFile f) async {
    try {
      await f.close();
    } catch (_) {}
  }

  /// Releases the lock (tests; the app keeps it until the process ends).
  Future<void> release() async {
    try {
      await _file.unlock();
    } catch (_) {}
    await _closeQuietly(_file);
  }
}

enum InstanceLockResult { acquired, held, unavailable }

/// The whole app when another copy keeps this store's data open.
class AlreadyRunningApp extends StatelessWidget {
  const AlreadyRunningApp({super.key, required this.uiLocale, this.onExit});

  final String uiLocale;

  /// Replaces closing the process (tests).
  final VoidCallback? onExit;

  static Future<void> _exit() async {
    await SystemNavigator.pop();
    exit(0);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'DreamPOS',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        locale: Locale(AppLocalizations.supportedLocales.any((l) => l.languageCode == uiLocale) ? uiLocale : 'ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (context) {
            final l = context.l10n;
            return Scaffold(
              key: const ValueKey('already-running-screen'),
              backgroundColor: context.dd.colors.canvas,
              body: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(DdSpace.s24),
                    child: DdEmptyState(
                      kind: DdEmptyKind.error,
                      title: l.appAlreadyRunningTitle,
                      message: l.appAlreadyRunningMessage,
                      actionLabel: l.appNewerDbExit,
                      onAction: onExit ?? _exit,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
}
