import 'web_scan_shared.dart';

export 'web_scan_shared.dart';

/// Browser camera scanner; native builds never use it.
abstract final class WebScan {
  static bool get cameraPresent => false;
  static bool get hasBarcodeDetector => false;
  static Future<WebScanEngine> prepare() async => WebScanEngine.none;
  static Future<void> beep({double frequency = 1760}) async {}
}
