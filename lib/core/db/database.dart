import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../registries/effect_kinds.g.dart';
import 'aggregates.dart';
import 'connection.dart';
import 'sync_tables.dart';
import 'tables.dart';

export 'tables.dart';

part 'database.g.dart';

const _uuid = Uuid();

/// The database was written by a newer DreamPOS (schema [fileSchema]); it
/// was not changed. Thrown by the migration; bootstrap shows the blocking
/// screen.
class NewerDatabaseException implements Exception {
  const NewerDatabaseException(this.fileSchema);
  final int fileSchema;

  static final _marker = RegExp(r'newer-database-schema:(\d+)');

  /// The exception in [error], also when it reached us as text through
  /// drift's worker protocol (DriftRemoteException); null otherwise.
  static NewerDatabaseException? find(Object error) {
    if (error is NewerDatabaseException) return error;
    final m = _marker.firstMatch(error.toString());
    return m == null ? null : NewerDatabaseException(int.parse(m[1]!));
  }

  @override
  String toString() => 'NewerDatabaseException(newer-database-schema:$fileSchema)';
}
String newId() => _uuid.v4();

/// Namespace of [effectId] (a fixed random UUID; the effect key registry,
/// lib/core/registries/effect_kinds.g.dart, holds the same value).
const _effectNamespace = EffectKeyFormat.namespace;

/// Deterministic id (UUID v5) of a one-time effect row, e.g. the reversal
/// stock movement of one receipt line. Two registers that finalise the same
/// document offline (D-025) write rows with the SAME id, so after syncing the
/// effect exists once instead of twice (append-only rows: one wins LWW).
String effectId(String kind, String sourceId) => _uuid.v5(_effectNamespace, '$kind:$sourceId');

/// Migration v2 → v3 back-fill: every supplier with a non-zero cached
/// balance gets an `opening` ledger row so that `suppliers.balance` equals the
/// last `balanceAfter`. Suppliers that already have ledger rows are skipped,
/// which makes the function safe to run twice. Returns the number of rows
/// inserted.
Future<int> insertOpeningSupplierEntries(AppDatabase db) async {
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

@DriftDatabase(tables: [
  Settings,
  Users,
  WorkSessions,
  Registers,
  Categories,
  Products,
  StockMovements,
  Customers,
  CustomerLedger,
  Suppliers,
  PurchaseOrders,
  PurchaseOrderItems,
  SupplierPayments,
  GoodsReceipts,
  GoodsReceiptItems,
  SupplierLedger,
  Shifts,
  CashMovements,
  Sales,
  SaleItems,
  SalePayments,
  Returns,
  ReturnItems,
  GiftCards,
  GiftCardSales,
  GiftCardSalePayments,
  Promotions,
  InventoryCounts,
  InventoryCountItems,
  WarrantyClaims,
  ImeiUnits,
  ImeiEvents,
  Notifications,
  AuditLog,
  SyncOutbox,
  Counters,
  SyncFlags,
  SyncState,
  SyncRowVersions,
  SyncConflicts,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  /// The app's database: the file next to the app data on Windows /
  /// Android, the browser storage in the web build (connection.dart).
  static QueryExecutor _openConnection() => openAppConnection();

  @override
  int get schemaVersion => 7;

  /// A transaction started inside another one is a nested transaction of
  /// that one, as in drift 2.35.1 (#3867). drift 2.31 made it a child of the
  /// database itself, so its table updates reached live queries when its
  /// savepoint was released, before the outer COMMIT; with the reader pool
  /// (connection_io.dart) the re-query read the old rows on a reader and was
  /// never told again (a goods receipt's stock, a currency change). Now
  /// they go out with the outermost commit, like the outer block's own
  /// writes. Outside a transaction nothing changes.
  @override
  Future<T> transaction<T>(Future<T> Function() action, {bool requireNew = false}) {
    // ignore: invalid_use_of_internal_member
    final engine = resolvedEngine;
    if (!identical(engine, this)) return engine.transaction(action, requireNew: requireNew);
    return super.transaction(action, requireNew: requireNew);
  }

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          for (final sql in [..._indexes, ...imeiIndexes]) {
            await customStatement(sql);
          }
          await _installSync();
        },
        onUpgrade: (m, from, to) async {
          // A database written by a NEWER build (bridge 1.9 item 1) is never
          // "upgraded" down: drift would set user_version to this build's
          // schema afterwards. Native builds already refuse such a file
          // before opening it (bootstrap); the web build cannot read the
          // version first and stops here (bootstrap shows the same screen).
          if (from > to) throw NewerDatabaseException(from);
          // The IMEI tables are synced tables: every `_installSync` below
          // creates their triggers, so they must exist first (a pre-v7 file
          // never had them; createAll runs only in onCreate).
          await transaction(() => _createImeiTables(m));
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
              await insertOpeningSupplierEntries(this);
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
              await SyncAggregates.normalize(this);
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
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          // Files created as v6 before these indexes existed get them here
          // (IF NOT EXISTS: a no-op afterwards).
          for (final sql in _syncIndexes) {
            await customStatement(sql);
          }
          // A v7 file written by 1.1.8 or older (or restored from its
          // backup; the web build's first open of staged bytes too): the
          // IMEI tables and ONLY their triggers. Schema version stays 7.
          await ensureImeiTables();
          await pruneUnconnectedOutbox();
          // Downgrade / restore: IMEI rows a 1.1.8 register marked as sent
          // without sending them go out again.
          await requeueUnsentImei();
          // WAL improves concurrent read/write when several isolates/screens
          // query while a sale is being written.
          if (executor.dialect == SqlDialect.sqlite) {
            await customStatement('PRAGMA journal_mode = WAL').catchError((_) {});
          }
        },
      );

  /// sync_flags row + change-capture triggers (idempotent).
  Future<void> _installSync() async {
    await customStatement('INSERT OR IGNORE INTO sync_flags (id, applying) VALUES (1, 0)');
    for (final sql in syncTriggerStatements(syncTableColumns)) {
      await customStatement(sql);
    }
  }

  /// IMEI tables and their indexes (CREATE … IF NOT EXISTS: idempotent),
  /// after the column of a development file is renamed
  /// ([renameDevImeiUnitColumn]).
  Future<void> _createImeiTables(Migrator m) async {
    await renameDevImeiUnitColumn();
    await m.createTable(imeiUnits);
    await m.createTable(imeiEvents);
    for (final sql in imeiIndexes) {
      await customStatement(sql);
    }
  }

  /// A development file of the IMEI branch written before the unit column
  /// of `imei_events` took its v8 name (`unit_id` → `serial_unit_id`, the
  /// 2.0 alignment of 2026-12-06: v8 copies the rows into
  /// `serial_unit_events` by column name). No build with `unit_id` was
  /// shipped or deployed, so a store's file never has it. CREATE TABLE IF
  /// NOT EXISTS would keep such a table, and every IMEI read and write would
  /// then fail; so the column is renamed in place: SQLite's RENAME COLUMN
  /// keeps the rows and rewrites the index on the column (the outbox
  /// triggers name no column of the table, and the push reads the payload
  /// keys from the row, so they carry the new name). Only when
  /// `imei_events` has `unit_id` and no `serial_unit_id`; no other table is
  /// touched. Returns true when it renamed.
  Future<bool> renameDevImeiUnitColumn() async {
    final cols = await _columnNames('imei_events');
    if (!cols.contains('unit_id') || cols.contains('serial_unit_id')) return false;
    await customStatement('ALTER TABLE imei_events RENAME COLUMN unit_id TO serial_unit_id');
    return true;
  }

  /// Makes sure the IMEI tables, their indexes and their change-capture
  /// triggers exist (a v7 file of 1.1.8 has none of them; schema version
  /// stays 7, so no onUpgrade runs for it). Only the `trg_sync_imei_*`
  /// triggers are touched — never the full trigger set on every open — and
  /// one already as expected is left alone. A development file with the
  /// old column name gets it renamed first ([renameDevImeiUnitColumn]).
  /// One transaction; idempotent.
  Future<void> ensureImeiTables() => transaction(() async {
        await _createImeiTables(createMigrator());
        await customStatement('INSERT OR IGNORE INTO sync_flags (id, applying) VALUES (1, 0)');
        final have = {
          for (final r in await customSelect("SELECT name, sql FROM sqlite_master WHERE type = 'trigger' "
                  "AND tbl_name IN ('imei_units', 'imei_events')")
              .get())
            r.read<String>('name'): r.readNullable<String>('sql'),
        };
        for (final t in syncTriggerDdl(syncTableColumns, tables: imeiTables, settings: false)) {
          if (have[t.name] == t.create) continue;
          await customStatement('DROP TRIGGER IF EXISTS ${t.name}');
          await customStatement(t.create);
        }
      });

  /// IMEI rows a register on 1.1.8 (a downgrade, or a backup of this build
  /// restored there) marked as sent without sending them: 1.1.8 marks the
  /// outbox entries of entities it does not know as synced, and this build's
  /// push records a version ≥ the entry's time for every entry it sends. So
  /// a row with no version at all, or with a sent entry newer than its
  /// version, and nothing pending, is queued again. Only on a database
  /// connected to a store (the outbox of another one is pruned; connecting
  /// queues every row). Returns the number of rows queued.
  Future<int> requeueUnsentImei() async {
    final connected = await customSelect(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'sync_state'")
        .get();
    if (connected.isEmpty) return 0;
    final store = await customSelect("SELECT 1 FROM sync_state WHERE key = 'store_id'").get();
    if (store.isEmpty) return 0;
    var n = 0;
    for (final t in imeiTables) {
      n += await customUpdate(
          'INSERT INTO sync_outbox (entity, entity_id, op, at) '
          "SELECT '$t', r.id, 'upsert', $sqlNowMs FROM $t r "
          "WHERE NOT EXISTS (SELECT 1 FROM sync_outbox o WHERE o.entity = '$t' AND o.entity_id = r.id "
          'AND o.synced_at IS NULL) '
          "AND (NOT EXISTS (SELECT 1 FROM sync_row_versions v WHERE v.entity = '$t' AND v.entity_id = r.id) "
          "OR EXISTS (SELECT 1 FROM sync_outbox o WHERE o.entity = '$t' AND o.entity_id = r.id "
          'AND o.synced_at IS NOT NULL AND o.at > COALESCE((SELECT v.version FROM sync_row_versions v '
          "WHERE v.entity_id = r.id AND v.entity = CASE WHEN o.op = 'stat' THEN '$t#s' ELSE '$t' END), -1))) "
          'ORDER BY r.created_at, r.rowid',
          updates: {syncOutbox},
          updateKind: UpdateKind.insert);
    }
    return n;
  }

  /// Plain (never UNIQUE: a pulled row hitting a unique index would be
  /// rejected for good) indexes of the IMEI tables: lookup by either IMEI
  /// and per product (duplicates are checked in Dart), a unit's history,
  /// the units of a document and of a document line.
  static const imeiIndexes = [
    'CREATE INDEX IF NOT EXISTS ix_imei_units_product_key ON imei_units(product_id, serial_key)',
    'CREATE INDEX IF NOT EXISTS ix_imei_units_key ON imei_units(serial_key)',
    'CREATE INDEX IF NOT EXISTS ix_imei_units_key2 ON imei_units(serial_key_2)',
    'CREATE INDEX IF NOT EXISTS ix_imei_events_unit ON imei_events(serial_unit_id, effect_at)',
    'CREATE INDEX IF NOT EXISTS ix_imei_events_doc ON imei_events(doc_type, doc_id)',
    'CREATE INDEX IF NOT EXISTS ix_imei_events_line ON imei_events(doc_line_id)',
  ];

  /// SQL columns of every synced table (for the change-capture triggers).
  Map<String, List<String>> get syncTableColumns => {
        for (final t in allTables)
          if (syncedTables.contains(t.actualTableName)) t.actualTableName: [for (final c in t.$columns) c.name],
      };

  /// UNIQUE(ifnull(device_code,''), number) indexes of numbered documents
  /// (v5; before: UNIQUE(number)). Names kept from v1/v4.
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

  /// v6 columns (idempotent: added only when missing) and their indexes.
  /// Also run by the v5 step, which already reads them.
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

  /// Indexes the sync engine relies on: outbox lookups per entity (push
  /// collapse, LWW pending checks), gift card redemptions by card id /
  /// legacy code (cache check of every card), return lines by sale line and
  /// receipt lines by order line (the returned / received quantity of every
  /// line in `SyncAggregates.verifyAll`, which the v5 upgrade runs over the
  /// whole store: without them it is quadratic).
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

  /// The triggers capture every write, also on a database that was never
  /// connected to a store; nothing would ever push or clean that outbox.
  /// It is not needed there: creating a store and joining one both enqueue
  /// every row. A database that was connected once keeps its outbox
  /// (changes made while disconnected are pushed after reconnecting).
  /// Returns the number of rows removed.
  Future<int> pruneUnconnectedOutbox() async {
    final hasState = await customSelect(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name IN ('sync_outbox', 'sync_state')")
        .get();
    if (hasState.length < 2) return 0;
    return customUpdate(
        "DELETE FROM sync_outbox WHERE synced_at IS NULL AND NOT EXISTS "
        "(SELECT 1 FROM sync_state WHERE key = 'store_id')",
        updates: {syncOutbox},
        updateKind: UpdateKind.delete);
  }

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

  // ---------------------------------------------------------------- helpers

  /// Counter name → numbered document table (with `number` + `device_code`).
  static const numberedDocumentTables = <String, String>{
    'sale': 'sales',
    'return': 'returns',
    'shift': 'shifts',
    'receipt': 'goods_receipts',
    'gift_sale': 'gift_card_sales',
    'po': 'purchase_orders',
    'inventory': 'inventory_counts',
    'warranty': 'warranty_claims',
  };

  /// Atomically increments and returns the next number for [name]
  /// (receipt numbers, shift numbers, PO numbers ...). Must be called inside
  /// a transaction when used for a document that is inserted in the same tx.
  ///
  /// With a device code (sync on, D-025) the number is also above every
  /// existing document of that code: the counters are local to the file,
  /// while documents with this code can come from elsewhere (a store created
  /// again after a disconnect, pulled history, a restored backup). Without a
  /// code nothing changes.
  Future<int> nextNumber(String name) async {
    final row = await (select(counters)..where((c) => c.name.equals(name)))
        .getSingleOrNull();
    var next = (row?.value ?? 0) + 1;
    final table = numberedDocumentTables[name];
    if (table != null) {
      final code = await deviceCode();
      if (code != null) {
        final m = await customSelect(
            "SELECT MAX(number) AS m FROM $table WHERE ifnull(device_code, '') = ?",
            variables: [Variable.withString(code)]).getSingle();
        final max = m.readNullable<int>('m') ?? 0;
        if (max >= next) next = max + 1;
      }
    }
    await into(counters).insertOnConflictUpdate(
        CountersCompanion.insert(name: name, value: next));
    return next;
  }

  Future<String?> getSetting(String key) async {
    final row = await (select(settings)..where((s) => s.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> setSetting(String key, String value) => into(settings)
      .insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));

  Stream<Map<String, String>> watchSettings() => select(settings)
      .watch()
      .map((rows) => {for (final r in rows) r.key: r.value});

  Future<void> audit(String action,
      {String? userId, String? entity, String? entityId, String? details}) {
    return into(auditLog).insert(AuditLogCompanion.insert(
      action: action,
      userId: Value(userId),
      entity: Value(entity),
      entityId: Value(entityId),
      details: Value(details),
    ));
  }

  /// The photo of product [productId] was saved / replaced (or, with
  /// [removed], removed) on this register. Photos are files, not rows, so no
  /// trigger sees them: the photo store calls this after the file was
  /// written, and the outbox entry is recorded like a trigger would
  /// ([productPhotoEntity], op `upsert` / `delete`). Like the triggers it
  /// writes nothing while the sync engine applies remote changes, and only
  /// for a product of the synced `products` table that is not deleted (a
  /// photo of a deleted or unknown product is never uploaded). The outbox of
  /// a database never connected to a store is pruned on open, as for rows.
  /// Notifies [productPhotoEntity] so the sync scheduler reacts like after a
  /// row write.
  Future<void> recordPhotoChange(String productId, {required bool removed}) async {
    final n = await customUpdate(
      'INSERT INTO sync_outbox (entity, entity_id, op, at) '
      'SELECT ?, ?, ?, $sqlNowMs WHERE $syncNotApplyingSql '
      'AND EXISTS (SELECT 1 FROM products WHERE id = ? AND deleted_at IS NULL)',
      variables: [
        Variable.withString(productPhotoEntity),
        Variable.withString(productId),
        Variable.withString(removed ? 'delete' : 'upsert'),
        Variable.withString(productId),
      ],
      updates: {syncOutbox},
      updateKind: UpdateKind.insert,
    );
    if (n > 0) notifyUpdates({const TableUpdate(productPhotoEntity)});
  }

  /// No-op since schema v5 (D-025): SQLite triggers on every synced table
  /// write `sync_outbox` themselves, including rows that callers never marked
  /// (sale items, payments, movements…). Calling it as well would only add
  /// duplicate outbox rows, and a hand-written `op: 'delete'` for a soft
  /// delete would be wrong (the row still exists and is sent as an upsert).
  /// Kept with the same signature so modules do not change.
  Future<void> markDirty(String entity, String entityId,
          {String op = 'upsert'}) =>
      Future.value();

  /// This register's document code (`A`, `B`…) or null when sync is off.
  /// New numbered documents copy it into `device_code`.
  Future<String?> deviceCode() async {
    final v = (await getSetting(deviceCodeSettingKey))?.trim();
    return v == null || v.isEmpty ? null : v;
  }

  /// Device-local setting (never synced: `sync_` prefix): '1' after a backup
  /// was restored into this file, until its next successful sync. A
  /// restored (or copied) file still carries the device code of the register
  /// it came from, so store barcodes generated before that sync could repeat
  /// codes that register gave out since: generation is refused meanwhile.
  static const restoredUnsyncedSettingKey = 'sync_restored_unsynced';

  /// Store barcodes may not be generated now: the file was restored from a
  /// backup and has a store's device code, but has not synced since.
  Future<bool> storeCodesNeedSync() async =>
      await getSetting(restoredUnsyncedSettingKey) == '1' && await deviceCode() != null;

  /// Device-local setting (never synced: `sync_` prefix): ids of open shifts
  /// this database keeps as its own although they carry an earlier code of
  /// it. Written when the database got a new code after a backup restore /
  /// copy (D-025): the shift with the drawer's cash stays this register's
  /// current shift instead of being orphaned.
  static const ownShiftsSettingKey = 'sync_own_shifts';

  /// Parses [ownShiftsSettingKey].
  static Set<String> parseOwnShifts(String? raw) =>
      {for (final s in (raw ?? '').split(',')) if (s.trim().isNotEmpty) s.trim()};

  /// The current open shift of this register: the latest open shift; with a
  /// device code, the latest open shift with this code or one of
  /// [ownShifts] (D-025). [registerId] narrows it further.
  SimpleSelectStatement<$ShiftsTable, Shift> currentShiftQuery(String? code, Set<String> ownShifts,
      {String? registerId}) {
    final q = select(shifts)..where((s) => s.status.equals('open'));
    if (code != null) {
      q.where((s) => ownShifts.isEmpty ? s.deviceCode.equals(code) : (s.deviceCode.equals(code) | s.id.isIn(ownShifts)));
    }
    if (registerId != null) q.where((s) => s.registerId.equals(registerId));
    q
      ..orderBy([(s) => OrderingTerm.desc(s.openedAt)])
      ..limit(1);
    return q;
  }

  /// Runs [body] in a transaction with the sync triggers suppressed
  /// (`sync_flags.applying = 1`), restoring the previous flag afterwards —
  /// also on error, when the whole transaction rolls back anyway. Used by the
  /// sync engine to apply remote changes and recompute caches without
  /// echoing them into the outbox.
  Future<T> withSyncSuppressed<T>(Future<T> Function() body) => transaction(() async {
        final prev = await customSelect('SELECT applying FROM sync_flags WHERE id = 1')
                .getSingleOrNull()
                .then((r) => r?.read<int>('applying')) ??
            0;
        await customStatement('INSERT OR REPLACE INTO sync_flags (id, applying) VALUES (1, 1)');
        try {
          return await body();
        } finally {
          await customStatement('UPDATE sync_flags SET applying = ? WHERE id = 1', [prev]);
        }
      });
}
