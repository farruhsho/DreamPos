import 'package:web/web.dart' as web;

import 'user_agent.dart';

/// Browser implementation of the platform facts (see platform_info.dart).
abstract final class PlatformInfo {
  static String get _ua {
    try {
      return web.window.navigator.userAgent;
    } catch (_) {
      return '';
    }
  }

  static int get _touchPoints {
    try {
      return web.window.navigator.maxTouchPoints;
    } catch (_) {
      return 0;
    }
  }

  static bool get isPhoneBrowser => UserAgentInfo.parse(_ua, maxTouchPoints: _touchPoints).isMobile;

  static bool get isIosBrowser => UserAgentInfo.parse(_ua, maxTouchPoints: _touchPoints).isIos;

  static String osLabel() => 'web ${UserAgentInfo.parse(_ua, maxTouchPoints: _touchPoints).label}';
}
