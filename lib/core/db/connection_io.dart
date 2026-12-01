import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'db_location.dart';
import 'sql_functions.dart';

/// The database file of this device and active store profile (drift's
/// shared isolate is named per profile: [DbLocation.driftName]).
QueryExecutor openAppConnection() => driftDatabase(
      name: DbLocation.driftName,
      native: const DriftNativeOptions(
          databasePath: DbLocation.dbPath, shareAcrossIsolates: true, setup: registerSqlFunctions),
    );
