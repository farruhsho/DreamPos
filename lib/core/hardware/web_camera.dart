// A photo from the phone camera in the browser build (docs/WEB.md): an
// `<input type=file accept=image/* capture=environment>` (Android Chrome,
// iPhone Safari open the camera). Used by the invoice photo (web OCR) and
// the product photo. Native builds get the stub of web/web_camera_io.dart.
export 'web/web_camera_io.dart' if (dart.library.js_interop) 'web/web_camera_web.dart';
