import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';

import 'sql_functions.dart';
import 'web_db.dart';

/// The browser database `dreampos`: drift picks the best storage the
/// browser offers (OPFS with the COOP/COEP headers of firebase/
/// hosting_web.json, else IndexedDB). The worker `drift_worker.js` is
/// compiled from tool/web/drift_worker.dart, so the Unicode `like` /
/// `lower` / `upper` functions exist there too ([registerSqlFunctions]);
/// [registerSqlFunctions] is also the local setup when drift has to open the
/// database in the page itself.
QueryExecutor openAppConnection() => DatabaseConnection.delayed(Future(() async {
      final r = await WasmDatabase.open(
        databaseName: WebDb.name,
        sqlite3Uri: WebDb.sqlite3Uri,
        driftWorkerUri: WebDb.workerUri,
        initializeDatabase: WebDb.takeInitialBytes,
        localSetup: registerSqlFunctions,
      );
      WebDb.opened(r.chosenImplementation.name, {for (final f in r.missingFeatures) f.name});
      return r.resolvedExecutor;
    }));
