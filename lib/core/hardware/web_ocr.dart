// Invoice photo + OCR in the browser build (docs/WEB.md): the photo comes
// from `<input type=file capture>` / the file picker, is prepared on a
// canvas and read by the self-hosted tesseract.js. Native builds get the
// stubs of web/web_ocr_io.dart.
export 'web/web_ocr_io.dart' if (dart.library.js_interop) 'web/web_ocr_web.dart';
