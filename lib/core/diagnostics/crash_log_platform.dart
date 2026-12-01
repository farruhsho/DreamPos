// The crash log of this platform: `<dataDir>/logs/crash.log` natively, a
// localStorage ring in the browser (docs/WEB.md).
export 'crash_log_io.dart' if (dart.library.js_interop) 'crash_log_web.dart';
