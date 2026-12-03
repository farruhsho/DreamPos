import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart';

import '../web_scan.dart';

/// Dart side of the app's own Android channel `uz.dreamdev.dreampos/device`
/// (android/app/src/main/kotlin/uz/dreamdev/dreampos/MainActivity.kt).
/// Every call is a no-op off Android (the web build beeps through WebAudio)
/// and never throws.
class DeviceChannel {
  const DeviceChannel._();

  static const MethodChannel _ch = MethodChannel('uz.dreamdev.dreampos/device');

  static bool get isSupported => !kIsWeb && Platform.isAndroid;

  /// Short confirmation tone after an accepted camera scan.
  static Future<void> beep() async {
    // The browser build beeps through WebAudio.
    if (kIsWeb) return WebScan.beep();
    if (!isSupported) return;
    try {
      await _ch.invokeMethod<void>('beep');
    } catch (e) {
      debugPrint('DeviceChannel.beep: $e');
    }
  }

  /// Two tones for a refused barcode scan (PICKER_SPEC §7.5 п. 4): low ones
  /// in the browser; on Android the confirmation tone twice (the native side
  /// has no other tone yet). Nothing elsewhere (Windows: SystemSound).
  static Future<void> refusalBeep() async {
    if (!kIsWeb && !isSupported) return;
    for (var i = 0; i < 2; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 160));
      if (kIsWeb) {
        await WebScan.beep(frequency: 440);
      } else {
        await beep();
      }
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

  /// Photo of a printed invoice by the system camera app; the path of the
  /// JPEG in the app cache, or null when cancelled. Throws a
  /// [PlatformException] (`CAMERA_DENIED`, `NO_CAMERA_APP`, `BUSY`).
  static Future<String?> takePhoto() async {
    if (!isSupported) return null;
    return _ch.invokeMethod<String>('takePhoto');
  }

  /// A photo whose capture the app did not see finish (the process was
  /// killed while the camera app was open), or null.
  static Future<String?> pendingPhoto() async {
    if (!isSupported) return null;
    try {
      return await _ch.invokeMethod<String>('pendingPhoto');
    } catch (e) {
      debugPrint('DeviceChannel.pendingPhoto: $e');
      return null;
    }
  }

  static Future<void> clearPendingPhoto() async {
    if (!isSupported) return;
    try {
      await _ch.invokeMethod<void>('clearPendingPhoto');
    } catch (e) {
      debugPrint('DeviceChannel.clearPendingPhoto: $e');
    }
  }

  /// Image prepared for OCR (EXIF + [rotate] degrees, ≤ 3200 px, gray PNG);
  /// the PNG path. Throws on an unreadable image.
  static Future<String> prepareImage(String path, {int rotate = 0}) async {
    final out = await _ch.invokeMethod<String>('prepareImage', {'path': path, 'rotate': rotate});
    if (out == null) throw PlatformException(code: 'FAILED', message: 'prepareImage');
    return out;
  }

  /// Copies the bundled tessdata out of the APK (first use) and returns the
  /// directory that holds `tessdata/`.
  static Future<String> copyTessdata() async {
    final out = await _ch.invokeMethod<String>('copyTessdata');
    if (out == null) throw PlatformException(code: 'FAILED', message: 'copyTessdata');
    return out;
  }
}
