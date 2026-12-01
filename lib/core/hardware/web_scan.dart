// Camera barcode scanning in the browser build (docs/WEB.md). Native builds
// use mobile_scanner directly and get the stubs of web/web_scan_io.dart.
export 'web/web_scan_io.dart' if (dart.library.js_interop) 'web/web_scan_web.dart';
