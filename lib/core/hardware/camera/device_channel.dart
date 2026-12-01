import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart';

/// Dart side of the app's own Android channel `uz.dreamdev.dreampos/device`
/// (android/app/src/main/kotlin/uz/dreamdev/dreampos/MainActivity.kt).
/// Every call is a no-op off Android and never throws.
class DeviceChannel {
  const DeviceChannel._();

  static const MethodChannel _ch = MethodChannel('uz.dreamdev.dreampos/device');

  static bool get isSupported => !kIsWeb && Platform.isAndroid;

  /// Short confirmation tone after an accepted camera scan.
  static Future<void> beep() async {
    if (!isSupported) return;
    try {
      await _ch.invokeMethod<void>('beep');
    } catch (e) {
      debugPrint('DeviceChannel.beep: $e');
    }
  }

  /// Opens the app's page in the system settings (camera permission denied
  /// permanently). False when it could not be opened.
  static Future<bool> openAppSettings() async {
    if (!isSupported) return false;
    try {
      return await _ch.invokeMethod<bool>('openAppSettings') ?? false;
    } catch (e) {
      debugPrint('DeviceChannel.openAppSettings: $e');
      return false;
    }
  }
}
