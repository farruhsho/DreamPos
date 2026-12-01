// Pure-Dart reading of a browser user agent (unit-tested on the VM; the web
// build feeds it `navigator.userAgent`).

/// What the app needs to know about a browser.
class UserAgentInfo {
  const UserAgentInfo({required this.os, required this.browser, required this.isMobile});

  /// `iOS`, `Android`, `Windows`, `macOS`, `Linux` or `other`.
  final String os;

  /// `Edge`, `Chrome`, `Firefox`, `Safari` or `other`.
  final String browser;

  /// A phone or tablet (touch-first layout, idle lock).
  final bool isMobile;

  bool get isIos => os == 'iOS';

  /// Short line for diagnostics, e.g. `Chrome / Android`. No version
  /// numbers: the line is shown and logged, not used for decisions.
  String get label => '$browser / $os';

  /// [maxTouchPoints] tells an iPad (which reports a Mac user agent since
  /// iPadOS 13) from a Mac.
  static UserAgentInfo parse(String ua, {int maxTouchPoints = 0}) {
    final s = ua.toLowerCase();
    final String os;
    if (s.contains('iphone') || s.contains('ipad') || s.contains('ipod')) {
      os = 'iOS';
    } else if (s.contains('android')) {
      os = 'Android';
    } else if (s.contains('macintosh') || s.contains('mac os x')) {
      os = maxTouchPoints > 1 ? 'iOS' : 'macOS';
    } else if (s.contains('windows')) {
      os = 'Windows';
    } else if (s.contains('linux') || s.contains('cros')) {
      os = 'Linux';
    } else {
      os = 'other';
    }
    final String browser;
    if (s.contains('edg/') || s.contains('edga/') || s.contains('edgios/')) {
      browser = 'Edge';
    } else if (s.contains('firefox/') || s.contains('fxios/')) {
      browser = 'Firefox';
    } else if (s.contains('chrome/') || s.contains('crios/') || s.contains('chromium/')) {
      browser = 'Chrome';
    } else if (s.contains('safari/')) {
      browser = 'Safari';
    } else {
      browser = 'other';
    }
    return UserAgentInfo(os: os, browser: browser, isMobile: os == 'iOS' || os == 'Android');
  }
}
