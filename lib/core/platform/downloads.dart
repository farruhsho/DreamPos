// File outputs in the browser (docs/WEB.md): a CSV, PDF, backup or log is
// handed to the browser as a download. Native builds write files as before
// and never call this.
export 'web/downloads_io.dart' if (dart.library.js_interop) 'web/downloads_web.dart';
