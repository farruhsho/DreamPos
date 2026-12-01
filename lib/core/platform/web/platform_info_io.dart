import 'dart:io' show Platform;

/// Native implementation of the platform facts (see platform_info.dart).
abstract final class PlatformInfo {
  /// A phone or tablet browser (iOS / Android user agent). Always false in
  /// a native build.
  static bool get isPhoneBrowser => false;

  /// Safari / any browser on iPhone or iPad. Always false in a native build.
  static bool get isIosBrowser => false;

  /// Short operating system line for logs and «О программе».
  static String osLabel() {
    try {
      return '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
    } catch (_) {
      return 'unknown';
    }
  }
}
