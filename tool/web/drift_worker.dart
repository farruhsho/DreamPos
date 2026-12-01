// drift web worker of the browser build (docs/WEB.md), compiled by
// tool/build_web.dart into web/drift_worker.js:
//
//   dart compile js -O4 tool/web/drift_worker.dart -o web/drift_worker.js
//
// Compiled from source (not the prebuilt drift_worker.js of the drift
// release) so every database the worker opens gets our Unicode `like` /
// `lower` / `upper` (sql_functions.dart): Cyrillic search («молоко» finds
// «Молоко») works in the browser as on Windows, and the worker protocol
// always matches the drift version in pubspec.lock.
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:drift/wasm.dart';

void main() => WasmDatabase.workerMainForOpen(setupAllDatabases: registerSqlFunctions);
