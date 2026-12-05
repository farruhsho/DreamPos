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

  /// Two low tones for a refused barcode scan (PICKER_SPEC §7.5 п. 4) on
  /// Android and in the browser; nothing elsewhere (Windows: see
  /// `playScanRefusal`).
  static Future<void> refusalBeep() async {
    if (!kIsWeb && !isSupported) return;
    for (var i = 0; i < 2; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 230));
      if (kIsWeb) {
        await WebScan.beep(frequency: 330);
      } else {
        try {
          await _ch.invokeMethod<void>('beepLow');
        } catch (e) {
          debugPrint('DeviceChannel.refusalBeep: $e');
        }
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

  /// Photo by the system camera app (a printed invoice, a product photo);
  /// the path of the JPEG in the app cache, or null when cancelled. Throws a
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

  // ---------------------------------------------------- in-app update (R2)

  /// Android 8+: the user allowed DreamPOS to install apps («Install unknown
  /// apps»). False off Android.
  static Future<bool> canInstallPackages() async {
    if (!isSupported) return false;
    try {
      return await _ch.invokeMethod<bool>('canInstallPackages') ?? false;
    } catch (e) {
      debugPrint('DeviceChannel.canInstallPackages: $e');
      return false;
    }
  }

  /// Opens the system page «Install unknown apps» of DreamPOS. False when it
  /// could not be opened.
  static Future<bool> openInstallPermissionSettings() async {
    if (!isSupported) return false;
    try {
      return await _ch.invokeMethod<bool>('openInstallSettings') ?? false;
    } catch (e) {
      debugPrint('DeviceChannel.openInstallPermissionSettings: $e');
      return false;
    }
  }

  /// Copies the file [entry] (a bare name, found in any folder of the zip)
  /// out of [zip] into [dest] (inside the app cache `updates/`). The path of
  /// [dest], or null when the zip has no such file. Throws a
  /// [PlatformException] on an unreadable zip or a refused path.
  static Future<String?> extractZipEntry(String zip, String entry, String dest) async {
    if (!isSupported) return null;
    return _ch.invokeMethod<String>('extractZipEntry', {'zip': zip, 'entry': entry, 'dest': dest});
  }

  /// Opens the system package installer for the APK at [path] (inside the
  /// app cache `updates/`, shared through the FileProvider). False when it
  /// could not be opened.
  static Future<bool> installApk(String path) async {
    if (!isSupported) return false;
    return await _ch.invokeMethod<bool>('installApk', {'path': path}) ?? false;
  }

  // ------------------------------------------------- store profiles (R5b)

  /// Restarts the app (a new process opens the store profile chosen in the
  /// registry). The process ends shortly after this returns true; false when
  /// the restart could not be scheduled.
  static Future<bool> restartApp() async {
    if (!isSupported) return false;
    try {
      return await _ch.invokeMethod<bool>('restartApp') ?? false;
    } catch (e) {
      debugPrint('DeviceChannel.restartApp: $e');
      return false;
    }
  }
}
