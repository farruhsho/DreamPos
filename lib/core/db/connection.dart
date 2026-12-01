// How the app database is opened (docs/WEB.md): a file through
// drift_flutter's native options on Windows / Android, the browser storage
// (sqlite3.wasm + our compiled drift worker) in the web build.
export 'connection_io.dart' if (dart.library.js_interop) 'connection_web.dart';
