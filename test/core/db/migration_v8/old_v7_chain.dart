// The v3–v7 upgrade chain of AppDatabase as it was at main @ 5a58850 (drift
// classes + SyncAggregates.normalize), copied verbatim for E5 G1a: the frozen
// SQL chain (lib/core/db/migration/legacy_v7/legacy_steps.dart) must give the
// same schema and the same data (legacy_chain_test.dart). Test-only; it goes
// away with the v7 drift classes (E5 G1b), after the equality was proven.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:dreampos/core/db/aggregates.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:dreampos/core/db/sync_tables.dart';

/// The v5 normalisation of v7 (the drift-class implementation).
Future<List<AggregateMismatch>> _oldNormalize(AppDatabase db) => SyncAggregates.normalize(db);

Future<int> _oldInsertOpeningSupplierEntries(AppDatabase db) async {
  final sups = await (db.select(db.suppliers)..where((s) => s.balance.equals(0).not())).get();
  var n = 0;
  for (final s in sups) {
    final has = await (db.select(db.supplierLedger)
          ..where((l) => l.supplierId.equals(s.id))
          ..limit(1))
        .getSingleOrNull();
    if (has != null) continue;
    final id = newId();
    await db.into(db.supplierLedger).insert(SupplierLedgerCompanion.insert(
          id: id,
          supplierId: s.id,
          kind: 'opening',
          amount: s.balance,
          balanceAfter: s.balance,
          note: const Value('Начальный остаток'),
        ));
    await db.markDirty('supplier_ledger', id);
    n++;
  }
  return n;
}

/// AppDatabase with the v7 drift-class onUpgrade.
class OldChainDatabase extends AppDatabase {
  OldChainDatabase(super.executor);

  static OldChainDatabase file(String path) => OldChainDatabase(NativeDatabase(File(path), setup: registerSqlFunctions));

  @override
  MigrationStrategy get migration {
    final base = super.migration;
    return MigrationStrategy(
      onCreate: base.onCreate,
        onUpgrade: (m, from, to) async {
          // v3: goods receipt documents + supplier ledger (D-021, D-022).
          // drift does not wrap onUpgrade in a transaction and sets
          // user_version only afterwards, so the step is both atomic (SQLite
          // DDL is transactional) and idempotent (a file left half-migrated by
          // an older build still upgrades: ADD COLUMN has no IF NOT EXISTS).
          if (from < 3) {
            await transaction(() async {
              await m.createTable(goodsReceipts);
              await m.createTable(goodsReceiptItems);
              await m.createTable(supplierLedger);
              final cols = await _columnNames('supplier_payments');
              if (!cols.contains(supplierPayments.cancelledAt.name)) {
                await m.addColumn(supplierPayments, supplierPayments.cancelledAt);
              }
              if (!cols.contains(supplierPayments.cancelReason.name)) {
                await m.addColumn(supplierPayments, supplierPayments.cancelReason);
              }
              await _oldInsertOpeningSupplierEntries(this);
            });
          }
          // v4: gift card sale documents (D-023). createTable is
          // CREATE TABLE IF NOT EXISTS, so a half-migrated file still
          // upgrades. No back-fill: older cards keep soldSaleId = null.
          if (from < 4) {
            await transaction(() async {
              await m.createTable(giftCardSales);
              await m.createTable(giftCardSalePayments);
            });
          }
          // v5: multi-register sync (D-025, docs/specs/multi-register-sync.md).
          // Idempotent like v3/v4: CREATE TABLE IF NOT EXISTS, columns added
          // only when missing, triggers dropped and re-created, the outbox
          // seconds → milliseconds conversion only touches values that are
          // still seconds, and normalisation only inserts the differences.
          if (from < 5) {
            await transaction(() async {
              await m.createTable(syncFlags);
              await m.createTable(syncState);
              await m.createTable(syncRowVersions);
              await m.createTable(syncConflicts);
              for (final (table, column) in <(TableInfo, GeneratedColumn)>[
                (sales, sales.deviceCode),
                (returns, returns.deviceCode),
                (shifts, shifts.deviceCode),
                (goodsReceipts, goodsReceipts.deviceCode),
                (giftCardSales, giftCardSales.deviceCode),
                (purchaseOrders, purchaseOrders.deviceCode),
                (inventoryCounts, inventoryCounts.deviceCode),
                (warrantyClaims, warrantyClaims.deviceCode),
              ]) {
                if (!(await _columnNames(table.actualTableName)).contains(column.name)) {
                  await m.addColumn(table, column);
                }
              }
              // sync_outbox.at: epoch seconds (drift DateTime) → milliseconds.
              await customStatement('UPDATE sync_outbox SET at = at * 1000 WHERE at < 100000000000');
              // Document numbers are unique per register code.
              for (final sql in _numberIndexes) {
                await customStatement('DROP INDEX IF EXISTS ${sql.name}');
                await customStatement(sql.ddl);
              }
              // The triggers and the normalisation below read the v6
              // columns (sale_payments.gift_card_id…): add them first, or a
              // real v2–v4 file fails here and never opens.
              await _addV6Columns(m);
              await _installSync();
              await _oldNormalize(this);
            });
          }
          // v6: sync review fixes (D-025). Gift card redemptions keep the card
          // id; draft purchase orders carry a line-set revision; the UPDATE
          // triggers split person edits (`upsert`) from bookkeeping (`stat`).
          // Idempotent: columns added only when missing, triggers re-created.
          if (from < 6) {
            await transaction(() async {
              await _addV6Columns(m);
              await _installSync();
            });
          }
          // v7: login bookkeeping of `users` (last_login_at, failed PIN
          // attempts, lock) is a stat part (`statColumns`), so a login on one
          // register never re-sends that register's stale PIN / role /
          // is_active over the owner's change on another (D-025). The
          // triggers are re-created; idempotent.
          if (from < 7) {
            await transaction(_installSync);
          }
          // v2: report/lookup indexes. All index DDL is IF NOT EXISTS, so
          // re-running the full list is the simplest correct migration.
          for (final sql in _indexes) {
            await customStatement(sql);
          }
        },
      beforeOpen: base.beforeOpen,
    );
  }

  Future<void> _installSync() async {
    await customStatement('INSERT OR IGNORE INTO sync_flags (id, applying) VALUES (1, 0)');
    for (final sql in syncTriggerStatements(syncTableColumns)) {
      await customStatement(sql);
    }
  }

  static const _numberIndexes = [
    (
      name: 'ux_sales_number',
      ddl: "CREATE UNIQUE INDEX IF NOT EXISTS ux_sales_number ON sales(ifnull(device_code, ''), number)",
    ),
    (
      name: 'ux_gift_sales_number',
      ddl: "CREATE UNIQUE INDEX IF NOT EXISTS ux_gift_sales_number ON gift_card_sales(ifnull(device_code, ''), number)",
    ),
  ];

  Future<void> _addV6Columns(Migrator m) async {
    for (final (table, column) in <(TableInfo, GeneratedColumn)>[
      (salePayments, salePayments.giftCardId),
      (purchaseOrders, purchaseOrders.linesRev),
      (purchaseOrderItems, purchaseOrderItems.linesRev),
    ]) {
      if (!(await _columnNames(table.actualTableName)).contains(column.name)) {
        await m.addColumn(table, column);
      }
    }
    for (final sql in _syncIndexes) {
      await customStatement(sql);
    }
  }

  static const _syncIndexes = [
    'CREATE INDEX IF NOT EXISTS ix_sync_outbox_entity ON sync_outbox(entity, entity_id, synced_at)',
    "CREATE INDEX IF NOT EXISTS ix_sale_payments_gift_card ON sale_payments(gift_card_id) WHERE method = 'gift_card'",
    "CREATE INDEX IF NOT EXISTS ix_sale_payments_gift_ref ON sale_payments(reference) WHERE method = 'gift_card'",
    'CREATE INDEX IF NOT EXISTS ix_return_items_sale_item ON return_items(sale_item_id)',
    'CREATE INDEX IF NOT EXISTS ix_goods_receipt_items_order_item ON goods_receipt_items(order_item_id)',
    // (register code, number) of every numbered document without a UNIQUE
    // index: the duplicate-number check of each pulled document.
    "CREATE INDEX IF NOT EXISTS ix_returns_code_number ON returns(ifnull(device_code, ''), number)",
    "CREATE INDEX IF NOT EXISTS ix_shifts_code_number ON shifts(ifnull(device_code, ''), number)",
    "CREATE INDEX IF NOT EXISTS ix_goods_receipts_code_number ON goods_receipts(ifnull(device_code, ''), number)",
    "CREATE INDEX IF NOT EXISTS ix_purchase_orders_code_number ON purchase_orders(ifnull(device_code, ''), number)",
    "CREATE INDEX IF NOT EXISTS ix_inventory_counts_code_number ON inventory_counts(ifnull(device_code, ''), number)",
    "CREATE INDEX IF NOT EXISTS ix_warranty_claims_code_number ON warranty_claims(ifnull(device_code, ''), number)",
  ];

  Future<Set<String>> _columnNames(String table) async {
    final rows = await customSelect('PRAGMA table_info($table)').get();
    return {for (final r in rows) r.read<String>('name')};
  }

  static const _indexes = [
    'CREATE UNIQUE INDEX IF NOT EXISTS ux_products_barcode ON products(barcode) WHERE barcode IS NOT NULL AND deleted_at IS NULL',
    'CREATE INDEX IF NOT EXISTS ix_products_name ON products(name)',
    'CREATE INDEX IF NOT EXISTS ix_products_sku ON products(sku)',
    'CREATE INDEX IF NOT EXISTS ix_products_category ON products(category_id)',
    'CREATE INDEX IF NOT EXISTS ix_stock_mov_product ON stock_movements(product_id, created_at)',
    'CREATE INDEX IF NOT EXISTS ix_sales_created ON sales(created_at)',
    'CREATE INDEX IF NOT EXISTS ix_sales_shift ON sales(shift_id)',
    'CREATE INDEX IF NOT EXISTS ix_sales_customer ON sales(customer_id)',
    "CREATE UNIQUE INDEX IF NOT EXISTS ux_sales_number ON sales(ifnull(device_code, ''), number)",
    'CREATE INDEX IF NOT EXISTS ix_sale_items_sale ON sale_items(sale_id)',
    'CREATE INDEX IF NOT EXISTS ix_sale_items_product ON sale_items(product_id)',
    'CREATE INDEX IF NOT EXISTS ix_sale_payments_sale ON sale_payments(sale_id)',
    'CREATE INDEX IF NOT EXISTS ix_customers_phone ON customers(phone)',
    'CREATE UNIQUE INDEX IF NOT EXISTS ux_customers_card ON customers(card_number) WHERE card_number IS NOT NULL AND deleted_at IS NULL',
    'CREATE INDEX IF NOT EXISTS ix_ledger_customer ON customer_ledger(customer_id, created_at)',
    'CREATE UNIQUE INDEX IF NOT EXISTS ux_gift_code ON gift_cards(code)',
    'CREATE INDEX IF NOT EXISTS ix_cash_mov_shift ON cash_movements(shift_id)',
    'CREATE INDEX IF NOT EXISTS ix_returns_sale ON returns(sale_id)',
    // v2
    'CREATE INDEX IF NOT EXISTS ix_stock_mov_type ON stock_movements(type, created_at)',
    'CREATE INDEX IF NOT EXISTS ix_ledger_kind ON customer_ledger(kind, customer_id, created_at)',
    'CREATE INDEX IF NOT EXISTS ix_returns_shift ON returns(shift_id)',
    'CREATE INDEX IF NOT EXISTS ix_return_items_return ON return_items(return_id)',
    'CREATE INDEX IF NOT EXISTS ix_sales_status_created ON sales(status, created_at)',
    'CREATE INDEX IF NOT EXISTS ix_audit_at ON audit_log(at)',
    // v3
    'CREATE INDEX IF NOT EXISTS ix_goods_receipts_created ON goods_receipts(created_at)',
    'CREATE INDEX IF NOT EXISTS ix_goods_receipts_supplier ON goods_receipts(supplier_id)',
    'CREATE INDEX IF NOT EXISTS ix_goods_receipts_order ON goods_receipts(order_id)',
    'CREATE INDEX IF NOT EXISTS ix_goods_receipt_items_receipt ON goods_receipt_items(receipt_id)',
    'CREATE INDEX IF NOT EXISTS ix_supplier_ledger_supplier ON supplier_ledger(supplier_id, created_at)',
    // v4
    'CREATE INDEX IF NOT EXISTS ix_gift_sales_shift ON gift_card_sales(shift_id)',
    'CREATE INDEX IF NOT EXISTS ix_gift_sales_void_shift ON gift_card_sales(void_shift_id)',
    'CREATE INDEX IF NOT EXISTS ix_gift_sales_created ON gift_card_sales(created_at)',
    'CREATE INDEX IF NOT EXISTS ix_gift_sales_card ON gift_card_sales(gift_card_id)',
    "CREATE UNIQUE INDEX IF NOT EXISTS ux_gift_sales_number ON gift_card_sales(ifnull(device_code, ''), number)",
    'CREATE INDEX IF NOT EXISTS ix_gift_sale_payments_sale ON gift_card_sale_payments(sale_id)',
  ];

}
