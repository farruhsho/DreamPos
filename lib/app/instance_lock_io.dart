import 'dart:io';

import 'package:flutter/widgets.dart' show runApp;

import '../core/db/db_location.dart';
import 'instance_lock.dart';

/// Held for the life of the process (see instance_lock.dart).
// ignore: unused_element
InstanceLock? _instanceLock;

/// Desktop: takes the lock of the active store's data folder. When another
/// copy keeps it, shows «DreamPOS уже открыт» and returns false (the caller
/// stops). Android has one process per app and never locks.
Future<bool> holdAppInstance(Future<String> Function() uiLocale) async {
  if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) return true;
  final (lock, result) = await InstanceLock.acquire(await DbLocation.profileDir());
  _instanceLock = lock;
  if (result != InstanceLockResult.held) return true;
  runApp(AlreadyRunningApp(uiLocale: await uiLocale()));
  return false;
}
