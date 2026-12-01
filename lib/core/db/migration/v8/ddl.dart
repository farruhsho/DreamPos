// DDL of the v7 -> v8 migration (DB §3, §4.4 M1; E5_SCHEMA_FREEZE §4 step 1):
// the new tables in their final v8 shape, created WITH their indexes, and the
// columns v8 adds to existing v7 tables. The text equals what drift's
// `createAll` writes for the classes of lib/core/db/tables/ (onCreate);
// test/core/db/migration_v8/schema_equivalence_test.dart proves that a
// migrated file and a created file have the same schema (§6.2).
//
// Each E5 group appends its tables, columns and indexes; nothing here is
// ever edited once released (a later change is a v9+ migration).

/// `v8_legacy_rows` (Р-27): created first, in M0 (it records the v7 rows).
const v8LegacyRowsDdl =
    r'''CREATE TABLE IF NOT EXISTS "v8_legacy_rows" ("table_name" TEXT NOT NULL, "row_id" TEXT NOT NULL, PRIMARY KEY ("table_name", "row_id")) WITHOUT ROWID''';

/// New tables (name -> CREATE TABLE IF NOT EXISTS), parents first.
const v8NewTables = <String, String>{
  'organizations':
      r'''CREATE TABLE IF NOT EXISTS "organizations" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "name" TEXT NOT NULL, "country_code" TEXT NOT NULL DEFAULT 'UZ', "base_currency_code" TEXT NOT NULL, "business_profile" TEXT NOT NULL DEFAULT 'general', "default_locale" TEXT NOT NULL DEFAULT 'ru', "timezone" TEXT NOT NULL, "environment" TEXT NOT NULL DEFAULT 'production', "is_demo" INTEGER NOT NULL DEFAULT 0 CHECK ("is_demo" IN (0, 1)), "phone" TEXT NULL, "email" TEXT NULL, "logo_path" TEXT NULL, "onboarding_completed_at" INTEGER NULL, "primary_owner_user_id" TEXT NULL REFERENCES users (id), "pin_key_epoch" INTEGER NOT NULL DEFAULT 1, PRIMARY KEY ("id"))''',
  'legal_entities':
      r'''CREATE TABLE IF NOT EXISTS "legal_entities" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "name" TEXT NOT NULL, "short_name" TEXT NULL, "kind" TEXT NOT NULL DEFAULT 'llc', "tin" TEXT NULL, "tax_regime" TEXT NOT NULL DEFAULT 'vat_general', "turnover_tax_percent" REAL NULL, "sales_tax_cash_percent" REAL NULL, "sales_tax_noncash_percent" REAL NULL, "turnover_tax_base" TEXT NOT NULL DEFAULT 'net_revenue', "vat_turnover_base" TEXT NULL, "tax_period" TEXT NOT NULL DEFAULT 'month', "vat_payer" INTEGER NOT NULL DEFAULT 1 CHECK ("vat_payer" IN (0, 1)), "vat_registration_code" TEXT NULL, "legal_address" TEXT NULL, "bank_name" TEXT NULL, "bank_mfo" TEXT NULL, "bank_account" TEXT NULL, "director_name" TEXT NULL, "accountant_name" TEXT NULL, "esf_operator" TEXT NULL, "is_default" INTEGER NOT NULL DEFAULT 0 CHECK ("is_default" IN (0, 1)), "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), "inactive_reason" TEXT NULL, "tax_regime_confirmed_at" INTEGER NULL, PRIMARY KEY ("id"))''',
  'branches':
      r'''CREATE TABLE IF NOT EXISTS "branches" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "legal_entity_id" TEXT NOT NULL REFERENCES legal_entities (id), "name" TEXT NOT NULL, "code" TEXT NOT NULL, "kind" TEXT NOT NULL DEFAULT 'store', "receipt_name" TEXT NULL, "address" TEXT NULL, "phone" TEXT NULL, "timezone" TEXT NOT NULL, "default_warehouse_id" TEXT NULL, "sort_order" INTEGER NOT NULL DEFAULT 0, "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), "inactive_reason" TEXT NULL, PRIMARY KEY ("id"))''',
  'warehouses':
      r'''CREATE TABLE IF NOT EXISTS "warehouses" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "branch_id" TEXT NULL REFERENCES branches (id), "code" TEXT NOT NULL, "name" TEXT NOT NULL, "type" TEXT NOT NULL DEFAULT 'sales_floor', "is_sellable" INTEGER NOT NULL DEFAULT 1 CHECK ("is_sellable" IN (0, 1)), "allow_negative_stock" INTEGER NULL CHECK ("allow_negative_stock" IN (0, 1)), "address" TEXT NULL, "sort_order" INTEGER NOT NULL DEFAULT 0, "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), "inactive_reason" TEXT NULL, PRIMARY KEY ("id"))''',
  'devices':
      r'''CREATE TABLE IF NOT EXISTS "devices" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "code" TEXT NOT NULL, "name" TEXT NOT NULL, "kind" TEXT NOT NULL DEFAULT 'pos', "platform" TEXT NOT NULL, "register_id" TEXT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "status" TEXT NOT NULL DEFAULT 'active', "app_version" TEXT NULL, "schema_version" INTEGER NOT NULL DEFAULT 8, "bound_at" INTEGER NULL, "bound_by" TEXT NULL REFERENCES users (id), "retired_at" INTEGER NULL, "revoke_reason" TEXT NULL, "wipe_on_revoke" INTEGER NOT NULL DEFAULT 0 CHECK ("wipe_on_revoke" IN (0, 1)), PRIMARY KEY ("id"))''',
  'branch_settings':
      r'''CREATE TABLE IF NOT EXISTS "branch_settings" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "branch_id" TEXT NOT NULL REFERENCES branches (id), "key" TEXT NOT NULL, "value" TEXT NOT NULL, PRIMARY KEY ("id"))''',
  'device_settings':
      r'''CREATE TABLE IF NOT EXISTS "device_settings" ("key" TEXT NOT NULL, "value" TEXT NOT NULL, "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), PRIMARY KEY ("key"))''',
  'import_jobs':
      r'''CREATE TABLE IF NOT EXISTS "import_jobs" ("id" TEXT NOT NULL, "direction" TEXT NOT NULL, "kind" TEXT NOT NULL, "source" TEXT NOT NULL, "file_name" TEXT NULL, "file_sha256" TEXT NULL, "options_json" TEXT NULL, "status" TEXT NOT NULL, "rows_total" INTEGER NOT NULL DEFAULT 0, "rows_ok" INTEGER NOT NULL DEFAULT 0, "rows_failed" INTEGER NOT NULL DEFAULT 0, "errors_json" TEXT NULL, "result_doc_ids_json" TEXT NULL, "created_by" TEXT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "started_at" INTEGER NULL, "finished_at" INTEGER NULL, PRIMARY KEY ("id"))''',
  'backups':
      r'''CREATE TABLE IF NOT EXISTS "backups" ("id" TEXT NOT NULL, "kind" TEXT NOT NULL, "path" TEXT NOT NULL, "size_bytes" INTEGER NULL, "sha256" TEXT NULL, "schema_version" INTEGER NOT NULL, "app_version" TEXT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "created_by" TEXT NULL, "verified_at" INTEGER NULL, "cloud_uploaded_at" INTEGER NULL, "restored_at" INTEGER NULL, "deleted_at" INTEGER NULL, PRIMARY KEY ("id"))''',
  'v8_legacy_rows': v8LegacyRowsDdl,
};

/// Columns v8 adds to existing tables (ADD COLUMN when missing; DB §1.12
/// п. 2b: a column with REFERENCES gets the default NULL).
const v8AddedColumns = <String, Map<String, String>>{
  'registers': {
    'branch_id': 'TEXT NULL REFERENCES branches (id)',
    'code': 'TEXT NULL',
    'warehouse_id': 'TEXT NULL REFERENCES warehouses (id)',
    'cash_account_id': 'TEXT NULL',
    'fiscal_mode': "TEXT NOT NULL DEFAULT 'none'",
    'inactive_reason': 'TEXT NULL',
  },
};

/// Indexes of the v8 tables and columns (DB §1.12 п. 3, §3.1; IF NOT EXISTS).
const v8Indexes = <String>[
  // §3.1.1
  'CREATE INDEX IF NOT EXISTS ix_organizations_owner ON organizations(primary_owner_user_id)',
  // §3.1.2
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_legal_entities_tin ON legal_entities(tin) '
      'WHERE tin IS NOT NULL AND deleted_at IS NULL',
  // §3.1.3
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_branches_code ON branches(code) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_branches_legal_entity ON branches(legal_entity_id)',
  // §3.1.4
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_warehouses_code ON warehouses(code) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_warehouses_branch ON warehouses(branch_id)',
  // §3.1.5
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_registers_code ON registers(code) '
      'WHERE code IS NOT NULL AND deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_registers_branch ON registers(branch_id)',
  'CREATE INDEX IF NOT EXISTS ix_registers_warehouse ON registers(warehouse_id)',
  // §3.1.6
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_devices_code ON devices(code)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_devices_register_active ON devices(register_id) '
      "WHERE status = 'active' AND register_id IS NOT NULL AND deleted_at IS NULL",
  'CREATE INDEX IF NOT EXISTS ix_devices_branch ON devices(branch_id)',
  'CREATE INDEX IF NOT EXISTS ix_devices_bound_by ON devices(bound_by)',
  // §3.1.7
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_branch_settings_key ON branch_settings(branch_id, key) '
      'WHERE deleted_at IS NULL',
  // §5.10.9, §5.10.10
  'CREATE INDEX IF NOT EXISTS ix_import_jobs_kind ON import_jobs(kind, created_at)',
  'CREATE INDEX IF NOT EXISTS ix_backups_kind ON backups(kind, created_at)',
];
