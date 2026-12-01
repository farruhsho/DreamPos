// Scrubbing secrets out of a database FILE through a connection of its own
// (native build: package:sqlite3 FFI). The web build has no database files
// and never calls it; its file does not compile the FFI API.
export 'secret_scrub_file_io.dart' if (dart.library.js_interop) 'secret_scrub_file_web.dart';
