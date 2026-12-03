// Warranty and notifications (DATABASE_SCHEMA part 2 §5.8, §5.9; M23, M18).
//
// Part of the drift schema (lib/core/db/tables.dart exports every section).
import 'package:drift/drift.dart';

import 'common.dart';

/// Warranty / service claims.
/// status: received | in_repair | replaced | refunded | rejected | returned_to_client
class WarrantyClaims extends Table with SyncColumns {
  IntColumn get number => integer()();
  /// Register code (`A`, `B`…) when sync is on, else null (D-025). Display: `docNo`.
  TextColumn get deviceCode => text().nullable()();
  TextColumn get saleItemId => text().nullable()();
  TextColumn get productId => text().nullable()();
  TextColumn get customerId => text().nullable()();
  TextColumn get serialNumber => text().nullable()();
  TextColumn get problem => text()();
  TextColumn get status => text().withDefault(const Constant('received'))();
  TextColumn get resolution => text().nullable()();
  TextColumn get userId => text().nullable()();
}

/// Customer support / tasks / internal notifications.
/// kind: low_stock | debt_due | birthday | shift | system | task
@DataClassName('AppNotification')
class Notifications extends Table with SyncColumns {
  TextColumn get kind => text()();
  TextColumn get title => text()();
  TextColumn get body => text().nullable()();
  TextColumn get refType => text().nullable()();
  TextColumn get refId => text().nullable()();
  BoolColumn get isRead => boolean().withDefault(const Constant(false))();
}
