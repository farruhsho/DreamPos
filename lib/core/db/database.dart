import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:uuid/uuid.dart';

import '../app_version.g.dart';
import '../registries/effect_kinds.g.dart';
import 'audit_chain.dart';
import 'catalog_store.dart' show fts5Available;
import 'migration/legacy_v7/legacy_sql.dart';
import 'migration/legacy_v7/legacy_steps.dart';
import 'migration/v8/ddl.dart';
import 'migration/v8/failure.dart';
import 'migration/v8/inputs.dart';
import 'migration/v8/level.dart';
import 'migration/v8/migration_v8.dart';
import 'migration/v8/report.dart';
import 'requisite_settings.dart';
import 'sync_tables.dart';
import 'db_location.dart';
import 'sql_functions.dart';
import 'tables.dart';

export 'migration/v8/failure.dart' show MigrationFailure, NewerSchemaException;
export 'migration/v8/inputs.dart';
export 'migration/v8/level.dart' show kV8MigrationLevel, kV8SeedTs, V8StateKeys;
export 'migration/v8/report.dart' show MigrationReport, ReportItem, StepTiming;
export 'product_model.dart';
export 'tables.dart';

part 'database.g.dart';

const _uuid = Uuid();

/// Id of a new row created by a person or a service: UUID v7 (DB §1.1,
/// ПР-БД1-01; rows of v1-v7 keep their v4 ids).
String newId() => _uuid.v7();

/// Namespace of [effectId] (a fixed random UUID; the effect key registry,
/// lib/core/registries/effect_kinds.g.dart, holds the same value).
const _effectNamespace = EffectKeyFormat.namespace;

/// Deterministic id (UUID v5) of a one-time effect row, e.g. the reversal
/// stock movement of one receipt line. Two registers that finalise the same
/// document offline (D-025) write rows with the SAME id, so after syncing the
/// effect exists once instead of twice (append-only rows: one wins LWW).
String effectId(String kind, String sourceId) => _uuid.v5(_effectNamespace, '$kind:$sourceId');

/// Migration v2 → v3 back-fill (frozen SQL since E5 G1a:
/// [legacyInsertOpeningSupplierEntries]): every supplier with a non-zero
/// cached balance gets an `opening` ledger row so that `suppliers.balance`
/// equals the last `balanceAfter`. Suppliers that already have ledger rows are
/// skipped, which makes the function safe to run twice. Returns the number of
/// rows inserted.
Future<int> insertOpeningSupplierEntries(AppDatabase db) =>
    legacyInsertOpeningSupplierEntries(DriftLegacySql(db));

/// [LegacySql] over a drift database (the frozen v7 code of
/// lib/core/db/migration/legacy_v7/ runs raw SQL only).
final class DriftLegacySql implements LegacySql {
  DriftLegacySql(this.db);
  final GeneratedDatabase db;

  @override
  Future<void> exec(String sql, [List<Object?> args = const []]) => db.customStatement(sql, args);

  @override
  Future<List<Map<String, Object?>>> select(String sql, [List<Object?> args = const []]) async => [
        for (final r in await db.customSelect(sql, variables: [for (final a in args) Variable(a)]).get()) r.data,
      ];
}

@DriftDatabase(tables: [
  Settings,
  Organizations,
  LegalEntities,
  Branches,
  Warehouses,
  Devices,
  BranchSettings,
  DeviceSettings,
  Users,
  Roles,
  RolePermissions,
  UserRoles,
  UserPinCredentials,
  StaffPinCredentials,
  UserPermissionOverrides,
  ApprovalRequests,
  ApprovalConsumptions,
  ApprovalDecisions,
  AccessRequests,
  WorkSessions,
  Registers,
  Categories,
  Brands,
  Units,
  Products,
  ProductVariants,
  Attributes,
  AttributeValues,
  AttributeValueSets,
  ProductAxes,
  VariantAttributeValues,
  ProductAttributeValues,
  UnitConversions,
  Barcodes,
  PriceLists,
  PriceListItems,
  PriceListCurrent,
  PriceRevaluations,
  PriceRevaluationItems,
  KitComponents,
  LabelTemplates,
  Batches,
  SerialUnits,
  StockMovements,
  StockBalances,
  StockBalanceSnapshots,
  StockNorms,
  MarkingCodes,
  MarkingCodeEvents,
  DocumentLineUnits,
  StockReservations,
  StockTransfers,
  StockTransferItems,
  DocumentSteps,
  Customers,
  CustomerLedger,
  Suppliers,
  ProductSuppliers,
  PurchaseOrders,
  PurchaseOrderItems,
  SupplierPayments,
  GoodsReceipts,
  GoodsReceiptItems,
  GoodsReceiptCosts,
  SupplierReturns,
  SupplierReturnItems,
  SupplierAdjustments,
  SupplierLedger,
  Currencies,
  ExchangeRates,
  GlAccounts,
  FinanceAccounts,
  PaymentMethods,
  PaymentMethodAccounts,
  Shifts,
  ShiftCashCounts,
  CashTransfers,
  CashMovements,
  ShiftHandovers,
  ShiftShortageAssignments,
  MoneyMovements,
  AccountAdjustments,
  RecurringExpenseTemplates,
  Expenses,
  Incomes,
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
  InventoryCountEntries,
  InventoryCountZones,
  WriteOffs,
  WriteOffItems,
  CostAdjustments,
  CostAdjustmentItems,
  WarrantyClaims,
  Notifications,
  AuditLog,
  SyncOutbox,
  Counters,
  SyncFlags,
  SyncState,
  SyncRowVersions,
  SyncConflicts,
  ImportJobs,
  Backups,
  V8LegacyRows,
  LicenseCache,
  UsageCounters,
  RemoteConfigCache,
  EntitlementHolds,
  OrgFeatures,
])
class AppDatabase extends _$AppDatabase {
  /// [v8]: what the v7 -> v8 migration needs from outside the file (the
  /// register binding, the org registry entry, the pre-v8 backup, the ONB-10
  /// decisions; lib/app/bootstrap.dart). Tests pass the inputs directly.
  /// Positional: Dart allows no optional positional and named parameters
  /// together, and `AppDatabase()` / `AppDatabase(executor)` stay valid.
  AppDatabase([QueryExecutor? executor, this.v8 = const V8MigrationInputs()])
      : super(executor ?? _openConnection());

  final V8MigrationInputs v8;

  /// Report of the v7 -> v8 migration run while this database opened (null
  /// when it opened without one).
  MigrationReport? lastMigrationReport;

  static QueryExecutor _openConnection() => driftDatabase(
        name: 'dreampos',
        native: const DriftNativeOptions(
            databasePath: DbLocation.dbPath, shareAcrossIsolates: true, setup: registerSqlFunctions),
      );

  /// v8 (E5): tenancy and the migration framework from G1b on; the level of
  /// the migration is [kV8MigrationLevel] (lib/core/db/migration/v8/level.dart).
  @override
  int get schemaVersion => 8;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          for (final sql in [
            ..._indexes, ..._syncIndexes, ...v8Indexes, ...v8UsersIndexes, ...v8AuditLogIndexes, //
            ...v8SyncConflictsIndexes, ...v8CategoriesIndexes, ...v8CatalogIndexes, ...v8StockIndexes, //
            ...v8StockMovementsIndexes, ...v8ProductsIndexes, ...v8PurchasingIndexes, //
            ...v8PurchasingRebuildIndexes, ...v8PurchasingAddedIndexes, //
            ...v8FinanceIndexes, ...v8ShiftsIndexes, ...v8MoneyAddedIndexes,
            // E5 G5: the receipts, orders and counts of a new file have
            // unique numbers at once (DB §1.10; M8 for a migrated file)
            for (final t in v8PurchasingUniqueNumberTables)
              "CREATE UNIQUE INDEX IF NOT EXISTS ux_${t}_number ON $t(ifnull(device_code, ''), number)",
          ]) {
            await customStatement(sql);
          }
          // the local search index of the catalog when the build has FTS5
          // (DB §3.3.16, Р-12; migration step 23)
          if (await fts5Available(DriftLegacySql(this))) await customStatement(v8CatalogFtsDdl);
          await _installSync();
          await writeV8Level(DriftLegacySql(this));
          await v8.onCreate?.call(DriftLegacySql(this));
        },
        onUpgrade: (m, from, to) async {
          // drift calls onUpgrade on a downgrade too and writes the version
          // only after beforeOpen: a newer file is refused before any write
          // (E5_SCHEMA_FREEZE Р-10).
          if (from > to) throw NewerSchemaException(from);
          if (from < kSchemaV8) {
            // ONE transaction (DB §4.1 п. 1, Р-9): the frozen v3-v7 chain of
            // a v2-v6 file, then the v8 step, whose M12 writes the level and
            // `PRAGMA user_version = 8` inside the same transaction (atomic
            // version, Р-10). Any failure rolls everything back: the file
            // stays a valid v7 (or older) file.
            final sql = DriftLegacySql(this);
            await transaction(() async {
              await runLegacyV7Steps(sql, from, inTransaction: (body) => body());
              lastMigrationReport = await runV8Migration(sql, v8, fromVersion: from);
            });
            await v8.afterCommit?.call();
          }
        },
        beforeOpen: (details) async {
          final sql = DriftLegacySql(this);
          // A file of a newer schema or migration level is never written
          // (Р-10, Р-25).
          final uv = (await customSelect('PRAGMA user_version').getSingle()).data.values.first as int;
          if (uv > schemaVersion) throw NewerSchemaException(uv);
          if (!details.wasCreated) {
            final level = await readV8Level(sql);
            if (level != null && level > kV8MigrationLevel) throw NewerSchemaException(uv, level: level);
            if (level == null || level < kV8MigrationLevel) {
              // A v8 file migrated by an earlier build of E5: a copy (reason
              // `migration`; the pre-v8 copy is never touched), then the same
              // idempotent v8 step (E5_SCHEMA_FREEZE §4 «Повторный запуск
              // уровня»). Foreign keys are still off here.
              await v8.backupBeforeLevelRerun?.call('migration');
              await transaction(() async {
                lastMigrationReport = await runV8Migration(sql, v8, fromVersion: kSchemaV8);
              });
            }
          }
          await customStatement('PRAGMA foreign_keys = ON');
          // Files created as v6 before these indexes existed get them here
          // (IF NOT EXISTS: a no-op afterwards).
          for (final sql in _syncIndexes) {
            await customStatement(sql);
          }
          await pruneUnconnectedOutbox();
          // WAL improves concurrent read/write when several isolates/screens
          // query while a sale is being written.
          if (executor.dialect == SqlDialect.sqlite) {
            await customStatement('PRAGMA journal_mode = WAL').catchError((_) {});
          }
        },
      );

  /// sync_flags row + change-capture triggers (idempotent; the same
  /// statements as migration step M9).
  Future<void> _installSync() => installV8SyncTriggers(DriftLegacySql(this));

  /// SQL columns of every synced table (for the change-capture triggers).
  Map<String, List<String>> get syncTableColumns => {
        for (final t in allTables)
          if (syncedTables.contains(t.actualTableName)) t.actualTableName: [for (final c in t.$columns) c.name],
      };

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

  static const _indexes = [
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
    'CREATE INDEX IF NOT EXISTS ix_ledger_kind ON customer_ledger(kind, customer_id, created_at)',
    'CREATE INDEX IF NOT EXISTS ix_returns_shift ON returns(shift_id)',
    'CREATE INDEX IF NOT EXISTS ix_return_items_return ON return_items(return_id)',
    'CREATE INDEX IF NOT EXISTS ix_sales_status_created ON sales(status, created_at)',
    'CREATE INDEX IF NOT EXISTS ix_audit_at ON audit_log(at)',
    // v3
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
    // E5 G4: cost adjustments (number 0 = the migration's opening document)
    'cost_adj': 'cost_adjustments',
    // E5 G5 (DB §4.7 п. 2 `numberedDocumentTables`)
    'writeoff': 'write_offs',
    'supplier_payment': 'supplier_payments',
    'supplier_return': 'supplier_returns',
    'supplier_adj': 'supplier_adjustments',
    // E5 G6: cash operations of a shift (DB §5.2.3)
    'cash_op': 'cash_movements',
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

  /// A setting. Device-local keys (scope `device` of
  /// docs/phase0/registries/settings_keys.json, [isLocalSettingKey]) live in
  /// `device_settings`, the others in the synced `settings` (DB §3.1.7). The
  /// requisites of v7 (store name, address, phone, taxpayer number,
  /// currency, demo flag) live in the organization rows since v8 (E5 G6,
  /// lib/core/db/requisite_settings.dart): read and written there under the
  /// same keys once the file has its organization.
  Future<String?> getSetting(String key) async {
    if (isLocalSettingKey(key)) {
      return (await (select(deviceSettings)..where((s) => s.key.equals(key))).getSingleOrNull())?.value;
    }
    if (isRequisiteSettingKey(key)) {
      final sql = DriftLegacySql(this);
      if (await hasOrganization(sql)) return readRequisite(sql, key);
    }
    final row = await (select(settings)..where((s) => s.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> setSetting(String key, String value) async {
    if (isLocalSettingKey(key)) {
      await into(deviceSettings).insertOnConflictUpdate(
          DeviceSettingsCompanion.insert(key: key, value: value, updatedAt: Value(DateTime.now())));
      return;
    }
    if (isRequisiteSettingKey(key)) {
      final sql = DriftLegacySql(this);
      if (await hasOrganization(sql)) {
        await transaction(() => writeRequisite(sql, key, value, nowS: DateTime.now().millisecondsSinceEpoch ~/ 1000));
        notifyUpdates({
          for (final t in <TableInfo>[organizations, branches, legalEntities, currencies]) TableUpdate.onTable(t, kind: UpdateKind.update),
        });
        return;
      }
    }
    await into(settings).insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));
  }

  /// Removes a setting from the table of its scope (a requisite is cleared in
  /// the organization rows).
  Future<void> deleteSetting(String key) async {
    if (isLocalSettingKey(key)) {
      await (delete(deviceSettings)..where((s) => s.key.equals(key))).go();
      return;
    }
    if (isRequisiteSettingKey(key) && await hasOrganization(DriftLegacySql(this))) {
      if (!key.startsWith('currency_')) await setSetting(key, '');
      return;
    }
    await (delete(settings)..where((s) => s.key.equals(key))).go();
  }

  /// `key, value` rows of every setting: the organization settings, this
  /// device's settings, then the requisites of the organization rows (they
  /// win over a stale key of the same name).
  static const _allSettingsSql =
      'SELECT key, value FROM settings UNION ALL SELECT key, value FROM device_settings UNION ALL $requisiteSettingsSql';

  Set<ResultSetImplementation<dynamic, dynamic>> get _settingsSources =>
      {settings, deviceSettings, organizations, branches, legalEntities, currencies, registers};

  /// The organization settings and this device's settings as one map
  /// (device-local keys never collide with organization keys).
  Stream<Map<String, String>> watchSettings() => customSelect(_allSettingsSql, readsFrom: _settingsSources)
      .watch()
      .map((rows) => {for (final r in rows) if (r.data['value'] != null) r.read<String>('key'): r.read<String>('value')});

  /// Every setting (organization + device) as one map.
  Future<Map<String, String>> allSettings() async => {
        for (final r in await customSelect(_allSettingsSql, readsFrom: _settingsSources).get())
          if (r.data['value'] != null) r.read<String>('key'): r.read<String>('value'),
      };

  /// Writes one row of the audit journal (DB §5.10.1; SA ПР-126; E5 G2b):
  /// a v8 row (UUID v7, seconds, this device and its register / branch,
  /// actor type, the 1.x action code, `data_json`, app version) linked into
  /// the hash chain of (device, partition) in one transaction with the
  /// caller's change. The signature of v7 is kept; the named extras fill the
  /// v8 columns.
  Future<void> audit(String action,
      {String? userId,
      String? entity,
      String? entityId,
      String? details,
      Map<String, Object?>? data,
      String? reason,
      String? approvedBy,
      int? amountBase,
      String? docNumber}) {
    final sql = DriftLegacySql(this);
    return transaction(() async {
      final device = await AuditDevice.of(sql);
      final row = await appendAuditRow(
          sql,
          newAuditRow(
            action: action,
            device: device,
            appVersion: kAppVersion,
            at: DateTime.now(),
            userId: userId,
            entity: entity,
            entityId: entityId,
            details: details,
            data: data,
            reason: reason,
            approvedBy: approvedBy,
            amountBase: amountBase,
            docNumber: docNumber,
          ));
      // an action taken while the sync engine applies a page (a user
      // deactivated on joining a store …) is still this device's row
      final f = await customSelect('SELECT applying FROM sync_flags WHERE id = 1').getSingleOrNull();
      if (f?.read<int>('applying') == 1) {
        await customStatement(
            "INSERT INTO sync_outbox (entity, entity_id, op, at) VALUES ('audit_log', ?, 'upsert', $sqlNowMs)",
            [row['id']]);
      }
      notifyUpdates({TableUpdate.onTable(auditLog, kind: UpdateKind.insert)});
    });
  }

  /// `device_id` this database writes its audit rows and conflicts with.
  Future<String> auditDeviceId() async => (await AuditDevice.of(DriftLegacySql(this))).deviceId;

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
        // an upsert: a REPLACE would also clear `purging_partition`
        await customStatement(
            'INSERT INTO sync_flags (id, applying) VALUES (1, 1) ON CONFLICT (id) DO UPDATE SET applying = 1');
        try {
          return await body();
        } finally {
          await customStatement('UPDATE sync_flags SET applying = ? WHERE id = 1', [prev]);
        }
      });
}
