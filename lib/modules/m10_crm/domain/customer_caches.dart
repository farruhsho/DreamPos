// The cached balances and statistics of a customer card (`customers`
// debt_balance, bonus_balance, total_spent, visits, last_visit_at; D-005,
// lib/core/db/aggregates.dart). M10 owns the table (MM §3.1); the M12
// customer journal writer updates the caches through this one write site.

import '../../../core/db/database.dart';

/// Writes [values] to the customer [customerId] (one UPDATE, the columns
/// the caller sets — e.g. a sale void leaves `updated_at` as it was).
Future<void> writeCustomerCaches(AppDatabase db, String customerId, CustomersCompanion values) =>
    (db.update(db.customers)..where((t) => t.id.equals(customerId))).write(values);
