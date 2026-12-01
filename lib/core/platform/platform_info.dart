// Facts about the platform the app runs on that `dart:io` `Platform` cannot
// give in a browser (docs/WEB.md). Native builds answer from `Platform`,
// the web build from `navigator.userAgent`.
export 'web/platform_info_io.dart' if (dart.library.js_interop) 'web/platform_info_web.dart';
