// DreamPOS database schema (v8), one file per DATABASE_SCHEMA section under
// lib/core/db/tables/ (E5_SCHEMA_FREEZE §1 п. 5).
//
// Conventions (see DECISIONS.md):
//  * Every syncable row has a TEXT UUID primary key `id`, `createdAt`,
//    `updatedAt` and soft-delete `deletedAt` so that a future multi-terminal
//    sync (outbox -> server) never needs a schema rewrite.
//  * Money is stored as INTEGER minor units (e.g. tiyin / cents). Never double.
//  * Quantities are REAL rounded to 3 decimals (weighted goods are supported).
//  * Stock is a ledger (`stock_movements`); `products.stockQty` is a cache that
//    is updated in the same transaction as the movement.
//  * The drift classes describe the final v8 shape of each table only; the
//    v7 shapes live as frozen SQL in lib/core/db/migration/legacy_v7/.
export 'tables/access.dart';
export 'tables/billing.dart';
export 'tables/catalog.dart';
export 'tables/common.dart';
export 'tables/crm.dart';
export 'tables/data.dart';
export 'tables/finance.dart';
export 'tables/purchasing.dart';
export 'tables/sales.dart';
export 'tables/service.dart';
export 'tables/shifts.dart';
export 'tables/stock.dart';
export 'tables/tenancy.dart';
