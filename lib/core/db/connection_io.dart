import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'db_location.dart';
import 'sql_functions.dart';

/// The database file of this device (unchanged native behaviour).
QueryExecutor openAppConnection() => driftDatabase(
      name: 'dreampos',
      native: const DriftNativeOptions(
          databasePath: DbLocation.dbPath, shareAcrossIsolates: true, setup: registerSqlFunctions),
    );
