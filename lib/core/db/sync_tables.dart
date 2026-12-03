// Single source of truth for what is synchronised between registers (D-025,
// docs/specs/multi-register-sync.md §1, §4).
//
// Pure constants + SQL generators: no database import, so `database.dart` can
// use it from `onCreate` / the v5 upgrade.
import '../registries/settings_keys.g.dart';
import 'tables/common.dart' show sqlNowMs;

/// Every `SyncColumns` table whose rows are synchronised, parents before
/// children (FK-safe order for a first upload). Each gets AFTER INSERT /
/// UPDATE / DELETE triggers writing to `sync_outbox` (entity = table name,
/// entity_id = `id`).
///
/// v8 (DB §4.7 п. 1, E5 G1b): the tenancy tables come right after `users`
/// (`organizations.primary_owner_user_id` and `devices.bound_by` point at
/// users); the access tables after `devices` (E5 G2a; `work_sessions` points
/// at registers since v8). E5 G2b: the holds and module switches of the
/// subscription after `branch_settings` (DB §5.11.4, partition `org`); the
/// audit journal and the conflicts last (DB §5.12 п. 1: they point at rows of
/// every other table). E5 G3: the price lists before `branches` (their
/// `price_list_id`), the catalog in DB §4.7 п. 1 order after `categories`,
/// `product_suppliers` after `suppliers`. E5 G4: the stock tables in DB §4.7
/// п. 1 order (batches, serial units, marking codes and norms after the
/// product suppliers; transfers after the supplier ledger; cost
/// adjustments, line units, reservations, then the journals
/// `stock_movements` and `marking_code_events` after the documents). E5 G5:
/// the purchasing documents, the supplier journal, the counts (with the
/// counting journal and zones) and the write-offs in DB §4.7 п. 1 order.
/// E5 G6: the finance masters (currencies, rates, chart of accounts, money
/// accounts, payment methods) after the subscription rows (partition `org`,
/// they point at registers, branches, users); the shift documents (counts,
/// transfers, handovers, shortage assignments) around `shifts` /
/// `cash_movements`; the finance documents and the money journal after the
/// documents whose effects it holds.
const syncedTables = <String>[
  'users',
  'organizations',
  'legal_entities',
  'price_lists',
  'branches',
  'warehouses',
  'registers',
  'devices',
  'roles',
  'role_permissions',
  'user_roles',
  'user_permission_overrides',
  'user_pin_credentials',
  'staff_pin_credentials',
  'approval_requests',
  'approval_consumptions',
  'approval_decisions',
  'access_requests',
  'work_sessions',
  'branch_settings',
  'entitlement_holds',
  'org_features',
  'currencies',
  'exchange_rates',
  'gl_accounts',
  'finance_accounts',
  'payment_methods',
  'payment_method_accounts',
  'categories',
  'brands',
  'units',
  'products',
  'product_variants',
  'attributes',
  'attribute_values',
  'attribute_value_sets',
  'product_axes',
  'variant_attribute_values',
  'product_attribute_values',
  'unit_conversions',
  'barcodes',
  'price_list_items',
  'price_revaluations',
  'price_revaluation_items',
  'kit_components',
  'label_templates',
  'customers',
  'customer_ledger',
  'suppliers',
  'product_suppliers',
  'batches',
  'serial_units',
  'marking_codes',
  'stock_norms',
  'purchase_orders',
  'purchase_order_items',
  'goods_receipts',
  'goods_receipt_items',
  'goods_receipt_costs',
  'supplier_returns',
  'supplier_return_items',
  'supplier_payments',
  'supplier_adjustments',
  'supplier_ledger',
  'stock_transfers',
  'stock_transfer_items',
  'inventory_counts',
  'inventory_count_items',
  'inventory_count_entries',
  'inventory_count_zones',
  'write_offs',
  'write_off_items',
  'document_steps',
  'shifts',
  'shift_cash_counts',
  'cash_transfers',
  'cash_movements',
  'shift_handovers',
  'shift_shortage_assignments',
  'account_adjustments',
  'recurring_expense_templates',
  'expenses',
  'incomes',
  'sales',
  'sale_items',
  'sale_payments',
  'returns',
  'return_items',
  'gift_cards',
  'gift_card_sales',
  'gift_card_sale_payments',
  'promotions',
  'cost_adjustments',
  'cost_adjustment_items',
  'document_line_units',
  'stock_reservations',
  'stock_movements',
  'marking_code_events',
  'money_movements',
  'warranty_claims',
  'audit_log',
  'sync_conflicts',
];

/// The key/value settings table of the organization: synced too (entity
/// `settings`, entity_id = `key`). Since v8 it holds no device-local keys
/// (they live in `device_settings`, see [isLocalSettingKey]), so its triggers
/// have no key filter (DB §3.1.7, §4.7 п. 3).
const settingsTable = 'settings';

/// Tables that never leave the device (no triggers). `notifications` are
/// generated per device; the license cache, usage and platform config are
/// the device's own view of the subscription (DB §5.11.1-§5.11.3). Since v8
/// `audit_log` and `sync_conflicts` are synced (E5 G2b, SA ПР-110, ПР-126).
const localOnlyTables = <String>[
  'device_settings',
  'import_jobs',
  'backups',
  'v8_legacy_rows',
  'sync_outbox',
  'sync_flags',
  'sync_state',
  'sync_row_versions',
  'counters',
  'notifications',
  'license_cache',
  'usage_counters',
  'remote_config_cache',
  // the cache of the current prices (DB §3.3.12, E5 G3)
  'price_list_current',
  // the stock cache and the snapshots of other warehouses (DB §3.4.2-§3.4.3, E5 G4)
  'stock_balances',
  'stock_balance_snapshots',
];

/// Local virtual tables (not drift classes): the FTS5 search index of the
/// catalog, created only when the build has FTS5 (DB §3.3.16, Р-12).
const localVirtualTables = <String>['catalog_fts'];

/// Journals where the first insert wins for good (DB §1.9 п. 5, §5.12 п. 2,
/// SEC-7): an existing row is never updated or deleted by sync; a different
/// later copy of the same id, or a delete, is not applied and gives the
/// conflict `audit_tamper`.
const firstWriteWinsTables = <String>{'audit_log'};

/// Extra condition of the AFTER INSERT trigger of a synced table: the v7
/// history of `audit_log` (`legacy_seq`) never enters the outbox (Р-15,
/// OQ-E5-06; uploaded after the PII redaction in E6 by an owner decision).
const syncInsertWhen = <String, String>{'audit_log': 'NEW.legacy_seq IS NULL'};

/// Rows of a table that a full upload (`enqueueEverything`) leaves out.
const syncUploadWhere = <String, String>{'audit_log': 'legacy_seq IS NULL'};

/// Rows that are written once and never edited (ledgers, movements, document
/// lines, payments). They never conflict: the first insert wins and a later
/// identical upsert is a no-op. (`sale_items.returned_qty` is a cache, see
/// [cachedColumns], so sale items are append-only for sync purposes.)
const appendOnlyTables = <String>{
  'stock_movements',
  'customer_ledger',
  'supplier_ledger',
  'sale_items',
  'sale_payments',
  'return_items',
  'gift_card_sale_payments',
  'cash_movements',
  // E5 G5: `goods_receipt_items` left (a draft's lines are edited, `lines_rev`;
  // DB §3.5.6); the counting journal joined (random ids, DB §3.4.11)
  'inventory_count_entries',
  'approval_consumptions',
  // the price register (DB §3.3.11, §4.7 п. 2; E5 G3)
  'price_list_items',
  // journals of the stock (DB §3.4.7, Б.1; E5 G4)
  'marking_code_events',
  'document_steps',
  // the money journal (DB §5.5.6; E5 G6)
  'money_movements',
};

/// Cached (derived) columns per table, SQL names. A remote upsert of an
/// existing local row never takes these from the payload; after the batch
/// `SyncAggregates.recompute` derives them from the ledgers/documents
/// (`lib/core/sync/aggregates.dart`).
const cachedColumns = <String, Set<String>>{
  'org_features': {'entitled'},
  // Σ of the account's money movements (DB §5.5.3; E5 G6)
  'finance_accounts': {'balance'},
  // the status of a serial unit / marking code derived from its movements /
  // events (DB §3.4.6-§3.4.7, §4.7 п. 2; E5 G4)
  'serial_units': {'status', 'warehouse_id', 'last_doc_type', 'last_doc_id', 'last_moved_at'},
  'marking_codes': {'status', 'warehouse_id', 'last_event_at'},
  'customers': {'debt_balance', 'bonus_balance'},
  'suppliers': {'balance', 'balance_base'},
  'gift_cards': {'balance'},
  'purchase_orders': {'paid'},
  'purchase_order_items': {'received_qty'},
  // Σ of the line's counting entries (DB §3.4.11, E5 G5)
  'inventory_count_items': {'counted_qty'},
  'sales': {'refunded_total'},
  'sale_items': {'returned_qty'},
};

/// Columns written by bookkeeping (stock, balances, statistics) rather than
/// by a person editing the row, SQL names. A write that changes only these
/// (plus `updated_at`) is captured as outbox op `stat`, pushed as the row's
/// «stat part» and merged on its own last-writer-wins version, so a sale on
/// one register never re-sends that register's stale copy of the price,
/// debt limit or block flag the owner just changed on another one (spec §3).
/// Includes every [cachedColumns] column (those are recomputed, never
/// applied) plus statistics that cannot be derived (kept LWW).
///
/// `users`: a PIN login writes the last login time; the PIN verifiers keep
/// the wrong-PIN counters and locks (DB §3.2.5, §4.7 п. 2). As a user-part
/// write it would make the stale copy of the row on the login register beat
/// the owner's deactivation, PIN or role change made on another register.
const statColumns = <String, Set<String>>{
  'users': {'last_login_at'},
  'user_pin_credentials': {
    'failed_attempts', 'locked_until', 'lock_level', 'approve_failed_attempts', 'approve_locked_until', //
  },
  'staff_pin_credentials': {'failed_attempts', 'locked_until', 'lock_level'},
  'org_features': {'entitled'},
  'finance_accounts': {'balance'},
  'serial_units': {'status', 'warehouse_id', 'last_doc_type', 'last_doc_id', 'last_moved_at'},
  'marking_codes': {'status', 'warehouse_id', 'last_event_at', 'last_check_at', 'last_check_result', 'last_check_ref'},
  // DB §4.7 п. 2 (E5 G3): the receipt statistics of a variant / supplier link
  'product_variants': {'last_cost', 'last_receipt_at'},
  'product_suppliers': {'last_price', 'last_price_at'},
  'customers': {'debt_balance', 'bonus_balance', 'total_spent', 'visits', 'last_visit_at'},
  'suppliers': {'balance', 'balance_base'},
  'gift_cards': {'balance'},
  'purchase_orders': {'paid', 'received_at'},
  'purchase_order_items': {'received_qty'},
  'sales': {'refunded_total'},
  'sale_items': {'returned_qty'},
};

/// Status columns whose changes between the listed values are bookkeeping
/// (a stat change: returns, redemptions, receiving); a change to or from any
/// other value (void, block, cancel…) is a user change.
const statStatuses = <String, Set<String>>{
  'gift_cards': {'active', 'used'},
  'sales': {'completed', 'partially_returned', 'returned'},
  'purchase_orders': {'ordered', 'received'},
};

/// Values that, once a document has them on any register, win over every
/// other value of that row regardless of versions (a void, a reversal or a
/// count's stock correction is irreversible: its effect rows exist on every
/// register): table → (status value, columns that travel with it).
const stickyStatus = <String, ({String value, List<String> columns})>{
  'sales': (value: 'voided', columns: ['status', 'void_reason']),
  'gift_card_sales': (
    value: 'voided',
    columns: ['status', 'voided_at', 'voided_by', 'void_shift_id', 'void_reason'],
  ),
  'goods_receipts': (value: 'reversed', columns: ['status', 'reversed_at', 'reversed_by', 'reverse_reason']),
  'inventory_counts': (value: 'completed', columns: ['status', 'completed_at']),
  // E5 G5 (DB §3.5.9, §4.7 п. 2): a cancelled payment stays cancelled; the
  // reversed back office documents stay reversed
  'supplier_payments': (value: 'cancelled', columns: ['status', 'cancelled_at', 'cancel_reason', 'cancelled_by']),
  'write_offs': (value: 'reversed', columns: ['status']),
  'supplier_returns': (value: 'reversed', columns: ['status']),
  'supplier_adjustments': (value: 'reversed', columns: ['status']),
};

/// Status a document starts in and never returns to: table → status. A
/// remote edit made in that status never overrides a row that has left it,
/// and a remote change that has left it always overrides a local row still
/// in it (a draft purchase order edited on one register while another sent,
/// received or cancelled it, or an inventory count edited on one register
/// while another completed or cancelled it: the draft edit loses, D-025).
const initialStatus = <String, String>{
  'purchase_orders': 'draft',
  'inventory_counts': 'draft',
  // DB §4.7 п. 2 (E5 G5)
  'goods_receipts': 'draft',
};

/// Setting holding this register's device code (`A`, `B`… assigned by the
/// server at join). Null/absent when sync is off.
const deviceCodeSettingKey = 'device_code';

/// Device-local settings (never synced; table `device_settings` since v8):
/// the keys of scope `device` in docs/phase0/registries/settings_keys.json
/// (`register_id`, `device_code`, `setup_done`, `installed_at`,
/// `theme_mode`, `receipt_width_mm`, `auto_print_receipt`,
/// `auto_backup_daily`, `last_backup_at`, `org_id` …) and every key with a
/// [localSettingPrefixes] prefix.
final localSettingKeys = <String>[
  for (final e in SettingKeyRegistry.scopes.entries)
    if (e.value == SettingScope.device) e.key,
];

/// Prefixes of device-local setting keys: sync bookkeeping, UI, printer /
/// hardware and backup paths.
const localSettingPrefixes = SettingKeyRegistry.devicePrefixes;

/// True when the setting [key] stays on this device (`device_settings`).
bool isLocalSettingKey(String key) =>
    SettingKeyRegistry.scopes[key] == SettingScope.device || localSettingPrefixes.any(key.startsWith);

/// The v7 list of device-local keys (frozen: the v7 -> v8 migration moves
/// exactly these, and every [localSettingPrefixes] key, out of `settings`;
/// DB §4.4 M2).
const v7LocalSettingKeys = <String>[
  'register_id',
  deviceCodeSettingKey,
  'setup_done',
  'installed_at',
  'theme_mode',
  'receipt_width_mm',
  'auto_print_receipt',
  'auto_backup_daily',
  'last_backup_at',
];

String _q(String s) => "'${s.replaceAll("'", "''")}'";

/// Trigger guard: outbox writes are suppressed while `sync_flags.applying = 1`.
const _notApplying = 'COALESCE((SELECT applying FROM sync_flags WHERE id = 1), 0) = 0';

/// Names of every sync trigger (for tests / diagnostics).
List<String> syncTriggerNames() => [
      for (final t in [...syncedTables, settingsTable])
        for (final op in [
          'ins',
          'upd',
          if (statColumns.containsKey(t)) 'upds',
          'del',
        ])
          'trg_sync_${t}_$op',
      // the append-only guard of the journal (E5 G2b)
      ...auditImmutabilityTriggerNames,
    ];

/// `OLD.c IS NOT NEW.c` over the user (non-stat) columns of [table]: true
/// when a person-edited column changed. `updated_at` is ignored.
String _userChanged(String table, List<String> columns) {
  final stat = statColumns[table] ?? const <String>{};
  final status = statStatuses[table];
  final parts = <String>[
    // sorted: the trigger text must not depend on the physical column order
    // (a column added by ALTER TABLE goes last, drift declares it in place;
    // E5_SCHEMA_FREEZE §6.2)
    for (final c in [...columns]..sort())
      if (c != 'updated_at' && !stat.contains(c) && !(status != null && c == 'status')) 'OLD."$c" IS NOT NEW."$c"',
    if (status != null)
      '(OLD.status IS NOT NEW.status AND NOT (OLD.status IN (${status.map(_q).join(', ')}) '
          'AND NEW.status IN (${status.map(_q).join(', ')})))',
  ];
  return parts.isEmpty ? '0' : '(${parts.join(' OR ')})';
}

/// True when a stat column (or a stat-range status) changed.
String _statChanged(String table, List<String> columns) {
  // the stat columns the table has (a file of a lower migration level lacks
  // the later ones, e.g. `suppliers.balance_base` before E5 G5)
  final stat = (statColumns[table] ?? const <String>{}).where(columns.contains).toSet();
  final status = statStatuses[table];
  final parts = <String>[
    for (final c in [...stat]..sort()) 'OLD."$c" IS NOT NEW."$c"',
    if (status != null) 'OLD.status IS NOT NEW.status',
  ];
  return parts.isEmpty ? '0' : '(${parts.join(' OR ')})';
}

/// DDL that (re)creates every sync trigger. Idempotent: each trigger is
/// dropped first. Run in `onCreate` and in the v5/v6 upgrades (after
/// `sync_flags` and `sync_outbox` exist).
///
/// [columns] maps a synced table to its SQL columns (needed for the
/// user/stat split of the [statColumns] tables): an UPDATE that changes a
/// user column writes op `upsert`; one that changes a stat column, or nothing
/// but `updated_at`, writes op `stat` (both when both changed).
///
/// [skip]: synced tables still in their v7 shape (a migration run that stops
/// below the level of their rebuild) get no triggers.
List<String> syncTriggerStatements(Map<String, List<String>> columns, {Set<String> skip = const {}}) {
  final out = <String>[];
  void add(String table, String op, String event, String idExpr, String outOp, [String? extraWhen]) {
    final name = 'trg_sync_${table}_$op';
    final when = extraWhen == null ? _notApplying : '$_notApplying AND $extraWhen';
    out
      ..add('DROP TRIGGER IF EXISTS $name')
      ..add('CREATE TRIGGER $name AFTER $event ON $table WHEN $when BEGIN '
          'INSERT INTO sync_outbox (entity, entity_id, op, at) '
          "VALUES (${_q(table)}, $idExpr, '$outOp', $sqlNowMs); END");
  }

  for (final t in syncedTables) {
    if (skip.contains(t)) continue;
    add(t, 'ins', 'INSERT', 'NEW.id', 'upsert', syncInsertWhen[t]);
    if (statColumns.containsKey(t)) {
      final cols = columns[t];
      if (cols == null || cols.isEmpty) throw ArgumentError('columns of $t are required');
      final user = _userChanged(t, cols);
      add(t, 'upd', 'UPDATE', 'NEW.id', 'upsert', user);
      add(t, 'upds', 'UPDATE', 'NEW.id', 'stat', '(${_statChanged(t, cols)} OR NOT $user)');
    } else {
      add(t, 'upd', 'UPDATE', 'NEW.id', 'upsert');
    }
    add(t, 'del', 'DELETE', 'OLD.id', 'delete');
  }
  add(settingsTable, 'ins', 'INSERT', 'NEW.key', 'upsert');
  add(settingsTable, 'upd', 'UPDATE', 'NEW.key', 'upsert');
  add(settingsTable, 'del', 'DELETE', 'OLD.key', 'delete');
  return out;
}

/// Partition of an `audit_log` row in SQL (DB §1.11): `branch_<id>` or `org`.
String auditPartitionSql(String row) =>
    "CASE WHEN $row.branch_id IS NULL THEN 'org' ELSE 'branch_' || $row.branch_id END";

/// Names of the append-only guard triggers of `audit_log`.
const auditImmutabilityTriggerNames = ['trg_audit_log_no_update', 'trg_audit_log_no_delete'];

/// The append-only guard of `audit_log` (DB §5.10.1, SEC-7; E5 G2b, step M9):
/// no UPDATE ever; a DELETE only of a row of the partition this device is
/// purging (`sync_flags.purging_partition`, UR ПР-U09). Idempotent.
List<String> auditImmutabilityStatements() => [
      'DROP TRIGGER IF EXISTS trg_audit_log_no_update',
      'CREATE TRIGGER trg_audit_log_no_update BEFORE UPDATE ON audit_log '
          "BEGIN SELECT RAISE(ABORT, 'audit_log is append-only'); END",
      'DROP TRIGGER IF EXISTS trg_audit_log_no_delete',
      'CREATE TRIGGER trg_audit_log_no_delete BEFORE DELETE ON audit_log '
          'WHEN (SELECT purging_partition FROM sync_flags WHERE id = 1) IS NOT ${auditPartitionSql('OLD')} '
          "BEGIN SELECT RAISE(ABORT, 'audit_log is append-only'); END",
    ];
