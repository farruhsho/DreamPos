// Operations on the browser database that need the browser (restore,
// export). Native builds use files (DbLocation, BackupService) instead.
export 'web_db_ops_io.dart' if (dart.library.js_interop) 'web_db_ops_web.dart';
