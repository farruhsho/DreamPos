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
  // §3.2.2-§3.2.7, App. Б.1 (E5 G2a)
  'roles':
      r'''CREATE TABLE IF NOT EXISTS "roles" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "name" TEXT NOT NULL, "name_key" TEXT NOT NULL, "description" TEXT NULL, "is_template" INTEGER NOT NULL DEFAULT 0 CHECK ("is_template" IN (0, 1)), "template_code" TEXT NULL, "based_on_template" TEXT NULL, "is_legacy" INTEGER NOT NULL DEFAULT 0 CHECK ("is_legacy" IN (0, 1)), "catalog_version" INTEGER NOT NULL DEFAULT 1, "sort_order" INTEGER NOT NULL DEFAULT 0, "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), PRIMARY KEY ("id"))''',
  'role_permissions':
      r'''CREATE TABLE IF NOT EXISTS "role_permissions" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "role_id" TEXT NOT NULL REFERENCES roles (id), "permission_key" TEXT NOT NULL, "params_json" TEXT NULL, PRIMARY KEY ("id"))''',
  'user_roles':
      r'''CREATE TABLE IF NOT EXISTS "user_roles" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "user_id" TEXT NOT NULL REFERENCES users (id), "role_id" TEXT NOT NULL REFERENCES roles (id), "branch_id" TEXT NULL REFERENCES branches (id), "valid_from" INTEGER NULL, "valid_to" INTEGER NULL, "granted_by" TEXT NULL REFERENCES users (id), "revoked_at" INTEGER NULL, "revoked_by" TEXT NULL REFERENCES users (id), "note" TEXT NULL, PRIMARY KEY ("id"))''',
  'user_pin_credentials':
      r'''CREATE TABLE IF NOT EXISTS "user_pin_credentials" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "user_id" TEXT NOT NULL REFERENCES users (id), "branch_id" TEXT NOT NULL REFERENCES branches (id), "pin_hash" TEXT NOT NULL, "pin_salt" TEXT NOT NULL, "pin_algo" TEXT NOT NULL DEFAULT 'pbkdf2_sha256_pepper_v1', "pin_iterations" INTEGER NOT NULL, "pin_key_epoch" INTEGER NOT NULL DEFAULT 1, "must_change" INTEGER NOT NULL DEFAULT 0 CHECK ("must_change" IN (0, 1)), "pin_set_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "failed_attempts" INTEGER NOT NULL DEFAULT 0, "locked_until" INTEGER NULL, "lock_level" INTEGER NOT NULL DEFAULT 0, "approve_failed_attempts" INTEGER NOT NULL DEFAULT 0, "approve_locked_until" INTEGER NULL, PRIMARY KEY ("id"))''',
  'staff_pin_credentials':
      r'''CREATE TABLE IF NOT EXISTS "staff_pin_credentials" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "user_id" TEXT NOT NULL REFERENCES users (id), "branch_id" TEXT NOT NULL REFERENCES branches (id), "pin_hash" TEXT NOT NULL, "pin_salt" TEXT NOT NULL, "pin_algo" TEXT NOT NULL DEFAULT 'pbkdf2_sha256_pepper_v1', "pin_iterations" INTEGER NOT NULL, "pin_key_epoch" INTEGER NOT NULL DEFAULT 1, "must_change" INTEGER NOT NULL DEFAULT 0 CHECK ("must_change" IN (0, 1)), "pin_set_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "failed_attempts" INTEGER NOT NULL DEFAULT 0, "locked_until" INTEGER NULL, "lock_level" INTEGER NOT NULL DEFAULT 0, PRIMARY KEY ("id"))''',
  'user_permission_overrides':
      r'''CREATE TABLE IF NOT EXISTS "user_permission_overrides" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "user_id" TEXT NOT NULL REFERENCES users (id), "permission_key" TEXT NOT NULL, "branch_id" TEXT NULL REFERENCES branches (id), "effect" TEXT NOT NULL DEFAULT 'limit', "params_json" TEXT NULL, "set_by" TEXT NULL REFERENCES users (id), PRIMARY KEY ("id"))''',
  'approval_requests':
      r'''CREATE TABLE IF NOT EXISTS "approval_requests" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "branch_id" TEXT NOT NULL REFERENCES branches (id), "register_id" TEXT NULL REFERENCES registers (id), "device_id" TEXT NOT NULL REFERENCES devices (id), "requested_by" TEXT NOT NULL REFERENCES users (id), "requested_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "permission_key" TEXT NOT NULL, "reason_code" TEXT NOT NULL, "requested_value" INTEGER NULL, "requested_pct" REAL NULL, "actor_limit_json" TEXT NULL, "doc_type" TEXT NOT NULL, "doc_id" TEXT NULL, "fingerprint" TEXT NOT NULL, "summary_json" TEXT NOT NULL, "channel" TEXT NOT NULL, "expires_at" INTEGER NULL, "status" TEXT NOT NULL DEFAULT 'pending', "decided_by" TEXT NULL REFERENCES users (id), "decided_at" INTEGER NULL, "decision_note" TEXT NULL, "decided_by_cloud_uid" TEXT NULL, "grant_expires_at" INTEGER NULL, "consumed_at" INTEGER NULL, "consumed_doc_type" TEXT NULL, "consumed_doc_id" TEXT NULL, PRIMARY KEY ("id"))''',
  'approval_consumptions':
      r'''CREATE TABLE IF NOT EXISTS "approval_consumptions" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "approval_request_id" TEXT NOT NULL REFERENCES approval_requests (id), "doc_type" TEXT NOT NULL, "doc_id" TEXT NOT NULL, "consumed_at" INTEGER NOT NULL, "device_id" TEXT NOT NULL, PRIMARY KEY ("id"))''',
  'approval_decisions':
      r'''CREATE TABLE IF NOT EXISTS "approval_decisions" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "approval_request_id" TEXT NOT NULL REFERENCES approval_requests (id), "decision" TEXT NOT NULL, "decided_by" TEXT NOT NULL REFERENCES users (id), "decided_at" INTEGER NOT NULL, "note" TEXT NULL, "grant_expires_at" INTEGER NULL, PRIMARY KEY ("id"))''',
  'access_requests':
      r'''CREATE TABLE IF NOT EXISTS "access_requests" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "requested_by" TEXT NOT NULL REFERENCES users (id), "kind" TEXT NOT NULL, "permission_key" TEXT NULL, "branch_id" TEXT NULL REFERENCES branches (id), "device_id" TEXT NULL REFERENCES devices (id), "comment" TEXT NULL, "route" TEXT NULL, "status" TEXT NOT NULL DEFAULT 'open', "resolved_by" TEXT NULL REFERENCES users (id), "resolved_at" INTEGER NULL, "decline_reason" TEXT NULL, "expires_at" INTEGER NULL, PRIMARY KEY ("id"))''',
  // §5.11 (E5 G2b)
  'license_cache':
      r'''CREATE TABLE IF NOT EXISTS "license_cache" ("key" TEXT NOT NULL DEFAULT 'current', "org_id" TEXT NOT NULL, "source" TEXT NOT NULL, "token" TEXT NULL, "kid" TEXT NULL, "signature_valid" INTEGER NOT NULL DEFAULT 0 CHECK ("signature_valid" IN (0, 1)), "claims_json" TEXT NOT NULL, "status" TEXT NOT NULL, "plan_code" TEXT NULL, "plan_version" INTEGER NULL, "features_json" TEXT NOT NULL, "limits_json" TEXT NOT NULL, "issued_at" INTEGER NOT NULL, "valid_until" INTEGER NOT NULL, "grace_until" INTEGER NOT NULL, "fetched_at" INTEGER NOT NULL, "server_time_high_water" INTEGER NOT NULL, "rev" INTEGER NOT NULL DEFAULT 0, "max_rev_seen" INTEGER NOT NULL DEFAULT 0, "status_since" INTEGER NULL, "status_until" INTEGER NULL, "paid_until" INTEGER NULL, "past_due_since" INTEGER NULL, "archive_after" INTEGER NULL, "grace_extension_until" INTEGER NULL, "dunning_paused_until" INTEGER NULL, "cancel_at_period_end" INTEGER NOT NULL DEFAULT 0 CHECK ("cancel_at_period_end" IN (0, 1)), "chain_json" TEXT NULL, "pending_change_json" TEXT NULL, "holds_grace_until" INTEGER NULL, "notice_pause_until" INTEGER NULL, "last_online_at" INTEGER NULL, "offline_business_days" INTEGER NOT NULL DEFAULT 0, "rollback_uptime_ms" INTEGER NULL, PRIMARY KEY ("key"))''',
  'usage_counters':
      r'''CREATE TABLE IF NOT EXISTS "usage_counters" ("metric" TEXT NOT NULL, "value" INTEGER NOT NULL, "limit_value" INTEGER NULL, "over_limit" INTEGER NOT NULL DEFAULT 0 CHECK ("over_limit" IN (0, 1)), "measured_at" INTEGER NULL, "source" TEXT NULL, PRIMARY KEY ("metric"))''',
  'remote_config_cache':
      r'''CREATE TABLE IF NOT EXISTS "remote_config_cache" ("key" TEXT NOT NULL, "value_json" TEXT NOT NULL, "updated_at" INTEGER NULL, "fetched_at" INTEGER NULL, "ttl_seconds" INTEGER NOT NULL DEFAULT 3600, PRIMARY KEY ("key"))''',
  'entitlement_holds':
      r'''CREATE TABLE IF NOT EXISTS "entitlement_holds" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "entity_type" TEXT NOT NULL, "entity_id" TEXT NOT NULL, "change_id" TEXT NOT NULL, "reason" TEXT NOT NULL, "selected_by" TEXT NOT NULL, "held_from" INTEGER NOT NULL, "released_at" INTEGER NULL, "released_reason" TEXT NULL, "user_id" TEXT NULL REFERENCES users (id), PRIMARY KEY ("id"))''',
  'org_features':
      r'''CREATE TABLE IF NOT EXISTS "org_features" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "feature_key" TEXT NOT NULL, "enabled" INTEGER NOT NULL DEFAULT 1 CHECK ("enabled" IN (0, 1)), "set_by" TEXT NULL REFERENCES users (id), "entitled" INTEGER NOT NULL DEFAULT 0 CHECK ("entitled" IN (0, 1)), PRIMARY KEY ("id"))''',
};

/// `users` in its final v8 shape (DB §3.2.1), created as `users_v8` by the
/// one rebuild of M3 (copy, drop, rename; DB §1.12 п. 2b).
const v8UsersDdl =
    r'''CREATE TABLE "users_v8" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "name" TEXT NOT NULL, "phone" TEXT NULL, "email" TEXT NULL, "cloud_uid" TEXT NULL, "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), "inactive_reason" TEXT NULL, "deactivated_at" INTEGER NULL, "invite_status" TEXT NOT NULL DEFAULT 'none', "home_branch_id" TEXT NULL REFERENCES branches (id), "pin_min_length" INTEGER NOT NULL DEFAULT 4, "sales_plan" INTEGER NOT NULL DEFAULT 0, "commission_percent" REAL NOT NULL DEFAULT 0.0, "last_login_at" INTEGER NULL, PRIMARY KEY ("id"))''';

/// Indexes of the rebuilt `users` (M3 after the rebuild; onCreate).
const v8UsersIndexes = <String>[
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_users_cloud_uid ON users(cloud_uid) '
      'WHERE cloud_uid IS NOT NULL AND deleted_at IS NULL',
  // DB §3.2.1 writes UNIQUE(lower(email)); `lower` is replaced on every
  // connection by the Unicode version of sql_functions.dart, which SQLite
  // refuses in a schema (and a connection without it could not write
  // `users`): the built-in NOCASE collation (ASCII e-mail addresses) instead.
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_users_email ON users(email COLLATE NOCASE) '
      'WHERE email IS NOT NULL AND deleted_at IS NULL',
];

/// `audit_log` in its final v8 shape (DB §5.10.1), created as `audit_log_v8`
/// by the one rebuild of step 18 (E5 G2b).
const v8AuditLogDdl =
    r'''CREATE TABLE "audit_log_v8" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "branch_id" TEXT NULL, "register_id" TEXT NULL, "device_id" TEXT NOT NULL, "device_code" TEXT NULL, "session_id" TEXT NULL, "app_version" TEXT NOT NULL, "user_id" TEXT NULL, "actor_type" TEXT NOT NULL DEFAULT 'user', "on_behalf_of" TEXT NULL REFERENCES users (id), "support_session_id" TEXT NULL, "approved_by" TEXT NULL, "approval_request_id" TEXT NULL, "action" TEXT NOT NULL, "severity" TEXT NOT NULL DEFAULT 'info', "entity" TEXT NULL, "entity_id" TEXT NULL, "doc_number" TEXT NULL, "reason" TEXT NULL, "amount_base" INTEGER NULL, "details" TEXT NULL, "data_json" TEXT NULL, "legacy_seq" INTEGER NULL, "chain_seq" INTEGER NOT NULL, "prev_hash" TEXT NULL, "hash" TEXT NOT NULL, PRIMARY KEY ("id"))''';

/// Indexes of the rebuilt `audit_log` (DB §5.10.1; step 18 and onCreate).
/// `ix_audit_at` keeps the v7 text (v2).
const v8AuditLogIndexes = <String>[
  'CREATE INDEX IF NOT EXISTS ix_audit_at ON audit_log(at)',
  'CREATE INDEX IF NOT EXISTS ix_audit_entity ON audit_log(entity, entity_id)',
  'CREATE INDEX IF NOT EXISTS ix_audit_user_at ON audit_log(user_id, at)',
  'CREATE INDEX IF NOT EXISTS ix_audit_on_behalf_at ON audit_log(on_behalf_of, at) WHERE on_behalf_of IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS ix_audit_action_at ON audit_log(action, at)',
  // DB writes UNIQUE: a restored copy of a file (and every standalone
  // installation before it has an id) forks a device chain, and a unique
  // index would refuse the fork's rows on every other register; the chain
  // verifier reports the fork as `audit_tamper` instead (OQ-E5-60)
  "CREATE INDEX IF NOT EXISTS ix_audit_chain ON audit_log(device_id, ifnull(branch_id, ''), chain_seq)",
];

/// `sync_conflicts` in its final v8 shape (DB §5.10.7), created as
/// `sync_conflicts_v8` by the one rebuild of step 18 (E5 G2b).
const v8SyncConflictsDdl =
    r'''CREATE TABLE "sync_conflicts_v8" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "detected_by_device" TEXT NULL, "kind" TEXT NOT NULL, "entity" TEXT NULL, "entity_id" TEXT NULL, "details" TEXT NULL, "status" TEXT NOT NULL DEFAULT 'open', "acknowledged_by" TEXT NULL, "acknowledged_at" INTEGER NULL, "resolved_by" TEXT NULL, "resolved_at" INTEGER NULL, "resolution_doc_type" TEXT NULL, "resolution_doc_id" TEXT NULL, PRIMARY KEY ("id"))''';

/// Indexes of the rebuilt `sync_conflicts`: the list of the sync screen and
/// the «not repeated while open» lookup of the sync engine.
const v8SyncConflictsIndexes = <String>[
  'CREATE INDEX IF NOT EXISTS ix_sync_conflicts_kind ON sync_conflicts(kind, entity_id, status)',
  'CREATE INDEX IF NOT EXISTS ix_sync_conflicts_at ON sync_conflicts(at)',
];

/// `categories` in its final v8 shape (DB §3.3.1), created as
/// `categories_v8` by the one rebuild of M4 (E5 G3): FK `parent_id`,
/// `is_active`, `non_returnable`, `ikpu_code_default`.
const v8CategoriesDdl =
    r'''CREATE TABLE "categories_v8" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "name" TEXT NOT NULL, "parent_id" TEXT NULL REFERENCES categories (id), "color" INTEGER NOT NULL DEFAULT 4283385573, "sort_order" INTEGER NOT NULL DEFAULT 0, "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), "non_returnable" INTEGER NOT NULL DEFAULT 0 CHECK ("non_returnable" IN (0, 1)), "ikpu_code_default" TEXT NULL, PRIMARY KEY ("id"))''';

/// Indexes of the rebuilt `categories` (M4 after the rebuild; onCreate).
const v8CategoriesIndexes = <String>[
  'CREATE INDEX IF NOT EXISTS ix_categories_parent ON categories(parent_id)',
];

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
  // §5.10.3 (E5 G2b)
  'sync_flags': {'purging_partition': 'TEXT NULL'},
  // §3.2.8 (E5 G2a)
  'work_sessions': {
    'branch_id': 'TEXT NULL REFERENCES branches (id)',
    'register_id': 'TEXT NULL REFERENCES registers (id)',
    'source': "TEXT NOT NULL DEFAULT 'manual'",
    'edited_by': 'TEXT NULL REFERENCES users (id)',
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
  // §3.2.2
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_roles_template ON roles(template_code) '
      'WHERE template_code IS NOT NULL AND deleted_at IS NULL',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_roles_name_key ON roles(name_key) WHERE is_active = 1 AND deleted_at IS NULL',
  // §3.2.3
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_role_permissions ON role_permissions(role_id, permission_key) '
      'WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_role_permissions_role ON role_permissions(role_id)',
  // §3.2.4
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_user_roles ON user_roles(user_id, role_id, ifnull(branch_id, '*')) "
      'WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_user_roles_user ON user_roles(user_id)',
  'CREATE INDEX IF NOT EXISTS ix_user_roles_branch ON user_roles(branch_id)',
  // §3.2.5
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_user_pin_credentials ON user_pin_credentials(user_id, branch_id) '
      'WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_user_pin_branch ON user_pin_credentials(branch_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_staff_pin_credentials ON staff_pin_credentials(user_id, branch_id) '
      'WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_staff_pin_branch ON staff_pin_credentials(branch_id)',
  // §3.2.6
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_user_permission_overrides ON user_permission_overrides(user_id, '
      "permission_key, ifnull(branch_id, '*')) WHERE deleted_at IS NULL",
  'CREATE INDEX IF NOT EXISTS ix_user_permission_overrides_user ON user_permission_overrides(user_id, branch_id)',
  // §3.2.7
  'CREATE INDEX IF NOT EXISTS ix_approval_requests_branch ON approval_requests(branch_id, status, expires_at)',
  'CREATE INDEX IF NOT EXISTS ix_approval_requests_requester ON approval_requests(requested_by, requested_at)',
  'CREATE INDEX IF NOT EXISTS ix_approval_requests_channel ON approval_requests(status, channel)',
  'CREATE INDEX IF NOT EXISTS ix_approval_requests_decider ON approval_requests(decided_by)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_approval_consumptions_request ON approval_consumptions(approval_request_id)',
  'CREATE INDEX IF NOT EXISTS ix_approval_consumptions_doc ON approval_consumptions(doc_type, doc_id)',
  'CREATE INDEX IF NOT EXISTS ix_approval_decisions_decider ON approval_decisions(decided_by, decided_at)',
  // App. Б.1 (OP-M03-20)
  'CREATE INDEX IF NOT EXISTS ix_access_requests_open ON access_requests(requested_by, status)',
  // §3.2.8
  'CREATE INDEX IF NOT EXISTS ix_work_sessions_user ON work_sessions(user_id, started_at)',
  'CREATE INDEX IF NOT EXISTS ix_work_sessions_branch ON work_sessions(branch_id, started_at)',
  // §5.11.4 (E5 G2b)
  'CREATE INDEX IF NOT EXISTS ix_entitlement_holds_entity ON entitlement_holds(entity_type, entity_id) '
      'WHERE released_at IS NULL AND deleted_at IS NULL',
];

// ------------------------------------------------------------ E5 G3 (level 4)

/// Catalog tables of DB §3.3 and `product_suppliers` (§3.5.2), parents first
/// (E5 G3, migration level 4: M1 creates them on a run of level ≥ 4).
const v8CatalogTables = <String, String>{
  'brands':
      r'''CREATE TABLE IF NOT EXISTS "brands" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "name" TEXT NOT NULL, "name_key" TEXT NOT NULL, "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), "note" TEXT NULL, PRIMARY KEY ("id"))''',
  'units':
      r'''CREATE TABLE IF NOT EXISTS "units" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "name" TEXT NOT NULL, "kind" TEXT NOT NULL DEFAULT 'count', "is_fractional" INTEGER NOT NULL DEFAULT 0 CHECK ("is_fractional" IN (0, 1)), "decimals" INTEGER NOT NULL DEFAULT 0, "base_unit_id" TEXT NULL REFERENCES units (id), "factor_to_base" REAL NULL, "fiscal_unit_code" TEXT NULL, "is_system" INTEGER NOT NULL DEFAULT 0 CHECK ("is_system" IN (0, 1)), "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), PRIMARY KEY ("id"))''',
  'product_variants':
      r'''CREATE TABLE IF NOT EXISTS "product_variants" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "product_id" TEXT NOT NULL REFERENCES products (id), "sku" TEXT NULL, "name_suffix" TEXT NULL, "combo_key" TEXT NOT NULL DEFAULT '', "is_default" INTEGER NOT NULL DEFAULT 0 CHECK ("is_default" IN (0, 1)), "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), "sort_order" INTEGER NOT NULL DEFAULT 0, "ikpu_code" TEXT NULL, "package_code" TEXT NULL, "plu_code" INTEGER NULL, "min_stock" REAL NOT NULL DEFAULT 0.0, "last_cost" INTEGER NOT NULL DEFAULT 0, "last_receipt_at" INTEGER NULL, "image_path" TEXT NULL, PRIMARY KEY ("id"))''',
  'attributes':
      r'''CREATE TABLE IF NOT EXISTS "attributes" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "code" TEXT NOT NULL, "name" TEXT NOT NULL, "kind" TEXT NOT NULL DEFAULT 'select', "unit_label" TEXT NULL, "is_variant_axis" INTEGER NOT NULL DEFAULT 1 CHECK ("is_variant_axis" IN (0, 1)), "sort_order" INTEGER NOT NULL DEFAULT 0, "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), PRIMARY KEY ("id"))''',
  'attribute_values':
      r'''CREATE TABLE IF NOT EXISTS "attribute_values" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "attribute_id" TEXT NOT NULL REFERENCES attributes (id), "value" TEXT NOT NULL, "value_key" TEXT NOT NULL, "color_hex" TEXT NULL, "sort_order" INTEGER NOT NULL DEFAULT 0, "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), PRIMARY KEY ("id"))''',
  'attribute_value_sets':
      r'''CREATE TABLE IF NOT EXISTS "attribute_value_sets" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "attribute_id" TEXT NOT NULL REFERENCES attributes (id), "name" TEXT NOT NULL, "value_ids_json" TEXT NOT NULL, "business_profile" TEXT NULL, "is_system" INTEGER NOT NULL DEFAULT 0 CHECK ("is_system" IN (0, 1)), PRIMARY KEY ("id"))''',
  'product_axes':
      r'''CREATE TABLE IF NOT EXISTS "product_axes" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "product_id" TEXT NOT NULL REFERENCES products (id), "attribute_id" TEXT NOT NULL REFERENCES attributes (id), "sort_order" INTEGER NOT NULL DEFAULT 0, PRIMARY KEY ("id"))''',
  'variant_attribute_values':
      r'''CREATE TABLE IF NOT EXISTS "variant_attribute_values" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "variant_id" TEXT NOT NULL REFERENCES product_variants (id), "attribute_id" TEXT NOT NULL REFERENCES attributes (id), "attribute_value_id" TEXT NOT NULL REFERENCES attribute_values (id), PRIMARY KEY ("id"))''',
  'product_attribute_values':
      r'''CREATE TABLE IF NOT EXISTS "product_attribute_values" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "product_id" TEXT NOT NULL REFERENCES products (id), "attribute_id" TEXT NOT NULL REFERENCES attributes (id), "attribute_value_id" TEXT NULL REFERENCES attribute_values (id), "value_text" TEXT NULL, "value_number" REAL NULL, PRIMARY KEY ("id"))''',
  'unit_conversions':
      r'''CREATE TABLE IF NOT EXISTS "unit_conversions" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "product_id" TEXT NOT NULL REFERENCES products (id), "variant_id" TEXT NULL REFERENCES product_variants (id), "unit_id" TEXT NOT NULL REFERENCES units (id), "factor" REAL NOT NULL, "is_purchase_default" INTEGER NOT NULL DEFAULT 0 CHECK ("is_purchase_default" IN (0, 1)), "is_sale_default" INTEGER NOT NULL DEFAULT 0 CHECK ("is_sale_default" IN (0, 1)), "sale_allowed" INTEGER NOT NULL DEFAULT 1 CHECK ("sale_allowed" IN (0, 1)), "purchase_allowed" INTEGER NOT NULL DEFAULT 1 CHECK ("purchase_allowed" IN (0, 1)), "package_code" TEXT NULL, PRIMARY KEY ("id"))''',
  'barcodes':
      r'''CREATE TABLE IF NOT EXISTS "barcodes" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "variant_id" TEXT NOT NULL REFERENCES product_variants (id), "code" TEXT NOT NULL, "symbology" TEXT NOT NULL DEFAULT 'ean13', "kind" TEXT NOT NULL DEFAULT 'manufacturer', "unit_conversion_id" TEXT NULL REFERENCES unit_conversions (id), "qty_factor" REAL NOT NULL DEFAULT 1.0, "is_primary" INTEGER NOT NULL DEFAULT 0 CHECK ("is_primary" IN (0, 1)), "source" TEXT NOT NULL DEFAULT 'manual', PRIMARY KEY ("id"))''',
  'price_lists':
      r'''CREATE TABLE IF NOT EXISTS "price_lists" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "code" TEXT NOT NULL, "name" TEXT NOT NULL, "kind" TEXT NOT NULL DEFAULT 'retail', "currency_code" TEXT NOT NULL, "includes_vat" INTEGER NOT NULL DEFAULT 1 CHECK ("includes_vat" IN (0, 1)), "base_price_list_id" TEXT NULL REFERENCES price_lists (id), "base_markup_percent" REAL NULL, "rounding_step" INTEGER NOT NULL DEFAULT 0, "rounding_mode" TEXT NOT NULL DEFAULT 'none', "is_default" INTEGER NOT NULL DEFAULT 0 CHECK ("is_default" IN (0, 1)), "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), "sort_order" INTEGER NOT NULL DEFAULT 0, "note" TEXT NULL, PRIMARY KEY ("id"))''',
  'price_list_items':
      r'''CREATE TABLE IF NOT EXISTS "price_list_items" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "price_list_id" TEXT NOT NULL REFERENCES price_lists (id), "variant_id" TEXT NOT NULL REFERENCES product_variants (id), "product_id" TEXT NOT NULL REFERENCES products (id), "unit_id" TEXT NULL REFERENCES units (id), "min_qty" REAL NOT NULL DEFAULT 0.0, "price" INTEGER NULL, "currency_code" TEXT NOT NULL, "valid_from" INTEGER NOT NULL, "doc_type" TEXT NULL, "doc_id" TEXT NULL, "doc_line_id" TEXT NULL, "line_no" INTEGER NULL, "effect_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "user_id" TEXT NULL, PRIMARY KEY ("id"))''',
  'price_list_current':
      r'''CREATE TABLE IF NOT EXISTS "price_list_current" ("price_list_id" TEXT NOT NULL, "variant_id" TEXT NOT NULL, "unit_key" TEXT NOT NULL DEFAULT '', "min_qty" REAL NOT NULL, "price" INTEGER NULL, "currency_code" TEXT NOT NULL, "valid_from" INTEGER NOT NULL, "price_list_item_id" TEXT NOT NULL, "next_valid_from" INTEGER NULL, "recomputed_at" INTEGER NOT NULL, PRIMARY KEY ("price_list_id", "variant_id", "unit_key", "min_qty"))''',
  'price_revaluations':
      r'''CREATE TABLE IF NOT EXISTS "price_revaluations" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "number" INTEGER NOT NULL, "device_code" TEXT NULL, "register_id" TEXT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "doc_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'draft', "posted_at" INTEGER NULL, "posted_by" TEXT NULL REFERENCES users (id), "created_by" TEXT NULL REFERENCES users (id), "reversal_of" TEXT NULL, "replaces_doc_id" TEXT NULL, "source_doc_type" TEXT NULL, "source_doc_id" TEXT NULL, "approval_request_id" TEXT NULL REFERENCES approval_requests (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "lines_rev" TEXT NULL, "note" TEXT NULL, "price_list_id" TEXT NULL REFERENCES price_lists (id), "effective_at" INTEGER NOT NULL, "reason_code" TEXT NOT NULL DEFAULT 'market', "labels_status" TEXT NOT NULL DEFAULT 'pending', PRIMARY KEY ("id"))''',
  'price_revaluation_items':
      r'''CREATE TABLE IF NOT EXISTS "price_revaluation_items" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "revaluation_id" TEXT NOT NULL REFERENCES price_revaluations (id), "line_no" INTEGER NOT NULL, "lines_rev" TEXT NULL, "price_list_id" TEXT NOT NULL REFERENCES price_lists (id), "variant_id" TEXT NOT NULL REFERENCES product_variants (id), "product_id" TEXT NOT NULL REFERENCES products (id), "unit_id" TEXT NULL REFERENCES units (id), "min_qty" REAL NOT NULL DEFAULT 0.0, "old_price" INTEGER NULL, "new_price" INTEGER NULL, "remove" INTEGER NOT NULL DEFAULT 0 CHECK ("remove" IN (0, 1)), "currency_code" TEXT NOT NULL, "change_percent" REAL NULL, "labels_qty" INTEGER NOT NULL DEFAULT 0, "note" TEXT NULL, PRIMARY KEY ("id"))''',
  'kit_components':
      r'''CREATE TABLE IF NOT EXISTS "kit_components" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "kit_variant_id" TEXT NOT NULL REFERENCES product_variants (id), "component_variant_id" TEXT NOT NULL REFERENCES product_variants (id), "qty" REAL NOT NULL, "price_share_percent" REAL NULL, "sort_order" INTEGER NOT NULL DEFAULT 0, PRIMARY KEY ("id"))''',
  'label_templates':
      r'''CREATE TABLE IF NOT EXISTS "label_templates" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "name" TEXT NOT NULL, "kind" TEXT NOT NULL DEFAULT 'price_tag', "output" TEXT NOT NULL DEFAULT 'pdf_a4', "width_mm" REAL NOT NULL, "height_mm" REAL NOT NULL, "grid_cols" INTEGER NULL, "grid_rows" INTEGER NULL, "gap_mm" REAL NULL, "dpi" INTEGER NULL, "layout_json" TEXT NOT NULL, "barcode_symbology" TEXT NULL, "is_system" INTEGER NOT NULL DEFAULT 0 CHECK ("is_system" IN (0, 1)), "is_default" INTEGER NOT NULL DEFAULT 0 CHECK ("is_default" IN (0, 1)), "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), PRIMARY KEY ("id"))''',
  'product_suppliers':
      r'''CREATE TABLE IF NOT EXISTS "product_suppliers" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "product_id" TEXT NOT NULL REFERENCES products (id), "variant_id" TEXT NULL REFERENCES product_variants (id), "supplier_id" TEXT NOT NULL REFERENCES suppliers (id), "supplier_sku" TEXT NULL, "supplier_item_name" TEXT NULL, "purchase_unit_id" TEXT NULL REFERENCES units (id), "pack_factor" REAL NOT NULL DEFAULT 1.0, "min_order_qty" REAL NULL, "lead_time_days" INTEGER NULL, "last_price" INTEGER NULL, "currency_code" TEXT NULL, "last_price_at" INTEGER NULL, "is_default" INTEGER NOT NULL DEFAULT 0 CHECK ("is_default" IN (0, 1)), "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), PRIMARY KEY ("id"))''',
};

/// Columns E5 G3 adds to existing tables (ADD COLUMN when missing).
const v8CatalogAddedColumns = <String, Map<String, String>>{
  // §3.3.4: ADD COLUMN only, the one rebuild of products is G4's
  'products': {
    'brand_id': 'TEXT NULL REFERENCES brands (id)',
    'type': "TEXT NOT NULL DEFAULT 'goods'",
    'vat_mode': "TEXT NOT NULL DEFAULT 'standard'",
    'tracking': "TEXT NOT NULL DEFAULT 'none'",
    'marking': "TEXT NOT NULL DEFAULT 'none'",
    'marking_group': 'TEXT NULL',
    'ikpu_code': 'TEXT NULL',
    'is_weighted': 'INTEGER NOT NULL DEFAULT 0 CHECK ("is_weighted" IN (0, 1))',
    'age_restricted': 'INTEGER NOT NULL DEFAULT 0 CHECK ("age_restricted" IN (0, 1))',
    'non_returnable': 'INTEGER NULL CHECK ("non_returnable" IN (0, 1))',
    'image_path': 'TEXT NULL',
  },
  // §3.1.3, §3.1.5 (Р-39)
  'branches': {'price_list_id': 'TEXT NULL REFERENCES price_lists (id)'},
  'registers': {'price_list_id': 'TEXT NULL REFERENCES price_lists (id)'},
};

/// Indexes of the catalog tables and columns (DB §3.3, §3.5.2, §1.12 п. 3).
const v8CatalogIndexes = <String>[
  'CREATE INDEX IF NOT EXISTS ix_branches_price_list ON branches(price_list_id)',
  'CREATE INDEX IF NOT EXISTS ix_registers_price_list ON registers(price_list_id)',
  'CREATE INDEX IF NOT EXISTS ix_products_brand ON products(brand_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_brands_name_key ON brands(name_key) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_units_base ON units(base_unit_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_product_variants_default ON product_variants(product_id) '
      'WHERE is_default = 1 AND deleted_at IS NULL',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_product_variants_combo ON product_variants(product_id, combo_key) '
      'WHERE deleted_at IS NULL',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_product_variants_sku ON product_variants(sku) '
      'WHERE sku IS NOT NULL AND deleted_at IS NULL',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_product_variants_plu ON product_variants(plu_code) '
      'WHERE plu_code IS NOT NULL AND deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_product_variants_product ON product_variants(product_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_attributes_code ON attributes(code) WHERE deleted_at IS NULL',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_attribute_values_key ON attribute_values(attribute_id, value_key) '
      'WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_attribute_values_attribute ON attribute_values(attribute_id)',
  'CREATE INDEX IF NOT EXISTS ix_attribute_value_sets_attribute ON attribute_value_sets(attribute_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_product_axes ON product_axes(product_id, attribute_id) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_product_axes_attribute ON product_axes(attribute_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_vav ON variant_attribute_values(variant_id, attribute_id) '
      'WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_vav_attribute ON variant_attribute_values(attribute_id)',
  'CREATE INDEX IF NOT EXISTS ix_vav_value ON variant_attribute_values(attribute_value_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_pav ON product_attribute_values(product_id, attribute_id) '
      'WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_pav_attribute ON product_attribute_values(attribute_id)',
  'CREATE INDEX IF NOT EXISTS ix_pav_value ON product_attribute_values(attribute_value_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_unit_conversions ON unit_conversions(product_id, ifnull(variant_id, ''), "
      'unit_id) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_unit_conversions_product ON unit_conversions(product_id)',
  'CREATE INDEX IF NOT EXISTS ix_unit_conversions_variant ON unit_conversions(variant_id)',
  'CREATE INDEX IF NOT EXISTS ix_unit_conversions_unit ON unit_conversions(unit_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_barcodes_code ON barcodes(code) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_barcodes_variant ON barcodes(variant_id)',
  'CREATE INDEX IF NOT EXISTS ix_barcodes_unit_conversion ON barcodes(unit_conversion_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_price_lists_code ON price_lists(code) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_price_lists_base ON price_lists(base_price_list_id)',
  'CREATE INDEX IF NOT EXISTS ix_price_list_items_lookup ON price_list_items(price_list_id, variant_id, unit_id, '
      'min_qty, valid_from)',
  'CREATE INDEX IF NOT EXISTS ix_price_list_items_doc ON price_list_items(doc_type, doc_id)',
  'CREATE INDEX IF NOT EXISTS ix_price_list_items_variant ON price_list_items(variant_id)',
  'CREATE INDEX IF NOT EXISTS ix_price_list_items_product ON price_list_items(product_id)',
  'CREATE INDEX IF NOT EXISTS ix_price_list_items_unit ON price_list_items(unit_id)',
  'CREATE INDEX IF NOT EXISTS ix_price_list_current_variant ON price_list_current(variant_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_price_revaluations_number ON price_revaluations(ifnull(device_code, ''), "
      'number)',
  'CREATE INDEX IF NOT EXISTS ix_price_revaluations_branch ON price_revaluations(branch_id, business_date)',
  'CREATE INDEX IF NOT EXISTS ix_price_revaluations_status ON price_revaluations(status)',
  'CREATE INDEX IF NOT EXISTS ix_price_revaluations_register ON price_revaluations(register_id)',
  'CREATE INDEX IF NOT EXISTS ix_price_revaluations_price_list ON price_revaluations(price_list_id)',
  'CREATE INDEX IF NOT EXISTS ix_price_revaluations_posted_by ON price_revaluations(posted_by)',
  'CREATE INDEX IF NOT EXISTS ix_price_revaluations_created_by ON price_revaluations(created_by)',
  'CREATE INDEX IF NOT EXISTS ix_price_revaluations_approval ON price_revaluations(approval_request_id)',
  'CREATE INDEX IF NOT EXISTS ix_price_revaluation_items_doc ON price_revaluation_items(revaluation_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_price_revaluation_items_line ON price_revaluation_items(revaluation_id, "
      "ifnull(lines_rev, ''), line_no) WHERE deleted_at IS NULL",
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_price_revaluation_items_key ON price_revaluation_items(revaluation_id, "
      "ifnull(lines_rev, ''), price_list_id, variant_id, ifnull(unit_id, ''), min_qty) WHERE deleted_at IS NULL",
  'CREATE INDEX IF NOT EXISTS ix_price_revaluation_items_variant ON price_revaluation_items(variant_id)',
  'CREATE INDEX IF NOT EXISTS ix_price_revaluation_items_product ON price_revaluation_items(product_id)',
  'CREATE INDEX IF NOT EXISTS ix_price_revaluation_items_list ON price_revaluation_items(price_list_id)',
  'CREATE INDEX IF NOT EXISTS ix_price_revaluation_items_unit ON price_revaluation_items(unit_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_kit_components ON kit_components(kit_variant_id, component_variant_id) '
      'WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_kit_components_component ON kit_components(component_variant_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_product_suppliers ON product_suppliers(product_id, ifnull(variant_id, ''), "
      'supplier_id) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_product_suppliers_supplier ON product_suppliers(supplier_id)',
  'CREATE INDEX IF NOT EXISTS ix_product_suppliers_variant ON product_suppliers(variant_id)',
  'CREATE INDEX IF NOT EXISTS ix_product_suppliers_unit ON product_suppliers(purchase_unit_id)',
];

// ------------------------------------------------------------------ E5 G4

/// The stock tables of DB §3.4 (+ App. Б.1 `document_steps`), parents first
/// (E5 G4; created in M1 with their indexes only on a level-5 run).
const v8StockTables = <String, String>{
  'stock_balances':
      r'''CREATE TABLE IF NOT EXISTS "stock_balances" ("warehouse_id" TEXT NOT NULL, "variant_id" TEXT NOT NULL, "batch_key" TEXT NOT NULL DEFAULT '', "product_id" TEXT NOT NULL, "qty_on_hand" REAL NOT NULL DEFAULT 0.0, "qty_reserved" REAL NOT NULL DEFAULT 0.0, "value" INTEGER NOT NULL DEFAULT 0, "avg_cost" INTEGER NOT NULL DEFAULT 0, "last_receipt_cost" INTEGER NULL, "last_movement_at" INTEGER NULL, "recomputed_at" INTEGER NOT NULL, PRIMARY KEY ("warehouse_id", "variant_id", "batch_key"))''',
  'stock_balance_snapshots':
      r'''CREATE TABLE IF NOT EXISTS "stock_balance_snapshots" ("warehouse_id" TEXT NOT NULL, "variant_id" TEXT NOT NULL, "qty_on_hand" REAL NOT NULL DEFAULT 0.0, "qty_reserved" REAL NOT NULL DEFAULT 0.0, "as_of" INTEGER NOT NULL, "fetched_at" INTEGER NOT NULL, PRIMARY KEY ("warehouse_id", "variant_id"))''',
  'batches':
      r'''CREATE TABLE IF NOT EXISTS "batches" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "variant_id" TEXT NOT NULL REFERENCES product_variants (id), "product_id" TEXT NOT NULL REFERENCES products (id), "batch_no" TEXT NOT NULL, "expiry_date" TEXT NULL, "manufactured_date" TEXT NULL, "unit_cost" INTEGER NOT NULL DEFAULT 0, "supplier_id" TEXT NULL REFERENCES suppliers (id), "first_receipt_doc_id" TEXT NULL, "status" TEXT NOT NULL DEFAULT 'active', "note" TEXT NULL, PRIMARY KEY ("id"))''',
  'serial_units':
      r'''CREATE TABLE IF NOT EXISTS "serial_units" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "product_id" TEXT NOT NULL REFERENCES products (id), "variant_id" TEXT NOT NULL REFERENCES product_variants (id), "serial_no" TEXT NOT NULL, "serial_no_2" TEXT NULL, "serial_no_prev" TEXT NULL, "serial_key" TEXT NOT NULL, "serial_key_2" TEXT NULL, "serial_key_prev" TEXT NULL, "serial_kind" TEXT NOT NULL DEFAULT 'serial', "unit_cost" INTEGER NOT NULL DEFAULT 0, "first_receipt_doc_id" TEXT NULL, "is_blocked" INTEGER NOT NULL DEFAULT 0 CHECK ("is_blocked" IN (0, 1)), "note" TEXT NULL, "status" TEXT NOT NULL DEFAULT 'unknown', "warehouse_id" TEXT NULL REFERENCES warehouses (id), "last_doc_type" TEXT NULL, "last_doc_id" TEXT NULL, "last_moved_at" INTEGER NULL, PRIMARY KEY ("id"))''',
  'stock_norms':
      r'''CREATE TABLE IF NOT EXISTS "stock_norms" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "warehouse_id" TEXT NOT NULL REFERENCES warehouses (id), "variant_id" TEXT NOT NULL REFERENCES product_variants (id), "min_qty" REAL NOT NULL DEFAULT 0.0, "max_qty" REAL NULL, "reorder_qty" REAL NULL, "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), PRIMARY KEY ("id"))''',
  'marking_codes':
      r'''CREATE TABLE IF NOT EXISTS "marking_codes" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "code_raw" TEXT NOT NULL, "gtin" TEXT NOT NULL, "serial" TEXT NOT NULL, "crypto_tail" TEXT NULL, "kind" TEXT NOT NULL DEFAULT 'unit', "parent_id" TEXT NULL REFERENCES marking_codes (id), "product_id" TEXT NULL REFERENCES products (id), "variant_id" TEXT NULL REFERENCES product_variants (id), "batch_id" TEXT NULL REFERENCES batches (id), "expiry_date" TEXT NULL, "status" TEXT NOT NULL DEFAULT 'unknown', "warehouse_id" TEXT NULL REFERENCES warehouses (id), "last_event_at" INTEGER NULL, "last_check_at" INTEGER NULL, "last_check_result" TEXT NULL, "last_check_ref" TEXT NULL, PRIMARY KEY ("id"))''',
  'marking_code_events':
      r'''CREATE TABLE IF NOT EXISTS "marking_code_events" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "doc_type" TEXT NOT NULL, "doc_id" TEXT NULL, "doc_line_id" TEXT NULL, "line_no" INTEGER NULL, "effect_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "marking_code_id" TEXT NOT NULL REFERENCES marking_codes (id), "event" TEXT NOT NULL, "reversed_event_id" TEXT NULL, "warehouse_id" TEXT NOT NULL REFERENCES warehouses (id), "branch_id" TEXT NULL REFERENCES branches (id), "external_ref" TEXT NULL, PRIMARY KEY ("id"))''',
  'document_line_units':
      r'''CREATE TABLE IF NOT EXISTS "document_line_units" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "doc_type" TEXT NOT NULL, "doc_id" TEXT NOT NULL, "doc_line_id" TEXT NOT NULL, "serial_unit_id" TEXT NULL REFERENCES serial_units (id), "marking_code_id" TEXT NULL REFERENCES marking_codes (id), "sort_order" INTEGER NOT NULL DEFAULT 0, "recv_state" TEXT NULL, PRIMARY KEY ("id"))''',
  'stock_reservations':
      r'''CREATE TABLE IF NOT EXISTS "stock_reservations" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "warehouse_id" TEXT NOT NULL REFERENCES warehouses (id), "branch_id" TEXT NULL REFERENCES branches (id), "variant_id" TEXT NOT NULL REFERENCES product_variants (id), "product_id" TEXT NOT NULL REFERENCES products (id), "batch_id" TEXT NULL REFERENCES batches (id), "serial_unit_id" TEXT NULL REFERENCES serial_units (id), "qty" REAL NOT NULL, "source_doc_type" TEXT NOT NULL, "source_doc_id" TEXT NULL, "source_line_id" TEXT NULL, "status" TEXT NOT NULL DEFAULT 'active', "expires_at" INTEGER NULL, "closed_at" INTEGER NULL, "closed_doc_type" TEXT NULL, "closed_doc_id" TEXT NULL, "reason" TEXT NULL, "user_id" TEXT NULL, PRIMARY KEY ("id"))''',
  'stock_transfers':
      r'''CREATE TABLE IF NOT EXISTS "stock_transfers" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "number" INTEGER NOT NULL, "device_code" TEXT NULL, "register_id" TEXT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "doc_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'draft', "posted_at" INTEGER NULL, "posted_by" TEXT NULL REFERENCES users (id), "created_by" TEXT NULL REFERENCES users (id), "reversal_of" TEXT NULL, "replaces_doc_id" TEXT NULL, "source_doc_type" TEXT NULL, "source_doc_id" TEXT NULL, "approval_request_id" TEXT NULL REFERENCES approval_requests (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "lines_rev" TEXT NULL, "note" TEXT NULL, "from_warehouse_id" TEXT NOT NULL REFERENCES warehouses (id), "to_warehouse_id" TEXT NOT NULL REFERENCES warehouses (id), "from_branch_id" TEXT NULL REFERENCES branches (id), "to_branch_id" TEXT NULL REFERENCES branches (id), "transit_warehouse_id" TEXT NOT NULL REFERENCES warehouses (id), "reserve_on_draft" INTEGER NOT NULL DEFAULT 0 CHECK ("reserve_on_draft" IN (0, 1)), "expected_at" INTEGER NULL, "shipped_at" INTEGER NULL, "shipped_by" TEXT NULL, "received_at" INTEGER NULL, "received_by" TEXT NULL, "discrepancy_status" TEXT NOT NULL DEFAULT 'none', "resolved_at" INTEGER NULL, "resolved_by" TEXT NULL, "total_cost" INTEGER NOT NULL DEFAULT 0, "carrier" TEXT NULL, PRIMARY KEY ("id"))''',
  'stock_transfer_items':
      r'''CREATE TABLE IF NOT EXISTS "stock_transfer_items" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "transfer_id" TEXT NOT NULL REFERENCES stock_transfers (id), "line_no" INTEGER NOT NULL, "lines_rev" TEXT NULL, "variant_id" TEXT NOT NULL REFERENCES product_variants (id), "product_id" TEXT NOT NULL REFERENCES products (id), "batch_id" TEXT NULL REFERENCES batches (id), "unit_id" TEXT NULL REFERENCES units (id), "unit_factor" REAL NOT NULL DEFAULT 1.0, "qty_requested" REAL NOT NULL, "qty_shipped" REAL NULL, "qty_received" REAL NULL, "qty_lost" REAL NOT NULL DEFAULT 0.0, "qty_returned" REAL NOT NULL DEFAULT 0.0, "qty_late_received" REAL NOT NULL DEFAULT 0.0, "unit_cost" INTEGER NOT NULL DEFAULT 0, "cost_amount" INTEGER NOT NULL DEFAULT 0, "note" TEXT NULL, "loss_resolution" TEXT NULL, "liable_user_id" TEXT NULL REFERENCES users (id), "discrepancy_note" TEXT NULL, PRIMARY KEY ("id"))''',
  'document_steps':
      r'''CREATE TABLE IF NOT EXISTS "document_steps" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "doc_type" TEXT NOT NULL, "doc_id" TEXT NOT NULL, "step" TEXT NOT NULL, "step_id" TEXT NOT NULL, "step_at" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "actor_id" TEXT NOT NULL REFERENCES users (id), "device_id" TEXT NOT NULL, "payload_json" TEXT NULL, PRIMARY KEY ("id"))''',
  'cost_adjustments':
      r'''CREATE TABLE IF NOT EXISTS "cost_adjustments" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "number" INTEGER NOT NULL, "device_code" TEXT NULL, "register_id" TEXT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "doc_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'draft', "posted_at" INTEGER NULL, "posted_by" TEXT NULL REFERENCES users (id), "created_by" TEXT NULL REFERENCES users (id), "reversal_of" TEXT NULL, "replaces_doc_id" TEXT NULL, "source_doc_type" TEXT NULL, "source_doc_id" TEXT NULL, "approval_request_id" TEXT NULL REFERENCES approval_requests (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "lines_rev" TEXT NULL, "note" TEXT NULL, "reason_code" TEXT NOT NULL DEFAULT 'manual', "supplier_id" TEXT NULL REFERENCES suppliers (id), "gross_amount" INTEGER NOT NULL DEFAULT 0, "vat_amount" INTEGER NOT NULL DEFAULT 0, "input_vat_mode" TEXT NOT NULL DEFAULT 'included_in_cost', "gross_base" INTEGER NOT NULL DEFAULT 0, "vat_base" INTEGER NOT NULL DEFAULT 0, "warehouse_id" TEXT NULL REFERENCES warehouses (id), "total_amount" INTEGER NOT NULL DEFAULT 0, PRIMARY KEY ("id"))''',
  'cost_adjustment_items':
      r'''CREATE TABLE IF NOT EXISTS "cost_adjustment_items" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "cost_adjustment_id" TEXT NOT NULL REFERENCES cost_adjustments (id), "line_no" INTEGER NOT NULL, "lines_rev" TEXT NULL, "warehouse_id" TEXT NOT NULL REFERENCES warehouses (id), "variant_id" TEXT NOT NULL REFERENCES product_variants (id), "product_id" TEXT NOT NULL REFERENCES products (id), "batch_id" TEXT NULL REFERENCES batches (id), "serial_unit_id" TEXT NULL REFERENCES serial_units (id), "qty_basis" REAL NOT NULL, "value_before" INTEGER NOT NULL, "target_unit_cost" INTEGER NULL, "amount" INTEGER NOT NULL, "expensed_amount" INTEGER NOT NULL DEFAULT 0, "note" TEXT NULL, PRIMARY KEY ("id"))''',
};

/// Indexes of [v8StockTables] (DB §3.4.2-§3.4.13).
const v8StockIndexes = <String>[
  'CREATE INDEX IF NOT EXISTS ix_stock_balances_variant ON stock_balances(variant_id)',
  'CREATE INDEX IF NOT EXISTS ix_stock_balances_product ON stock_balances(product_id)',
  'CREATE INDEX IF NOT EXISTS ix_batches_variant_expiry ON batches(variant_id, expiry_date)',
  'CREATE INDEX IF NOT EXISTS ix_batches_expiry ON batches(expiry_date)',
  'CREATE INDEX IF NOT EXISTS ix_batches_product ON batches(product_id)',
  'CREATE INDEX IF NOT EXISTS ix_batches_supplier ON batches(supplier_id)',
  'CREATE INDEX IF NOT EXISTS ix_serial_units_serial ON serial_units(product_id, serial_key)',
  'CREATE INDEX IF NOT EXISTS ix_serial_units_serial2 ON serial_units(product_id, serial_key_2) WHERE serial_key_2 IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS ix_serial_units_serial_prev ON serial_units(product_id, serial_key_prev) WHERE serial_key_prev IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS ix_serial_units_key ON serial_units(serial_key)',
  'CREATE INDEX IF NOT EXISTS ix_serial_units_variant_status ON serial_units(variant_id, status)',
  'CREATE INDEX IF NOT EXISTS ix_serial_units_warehouse ON serial_units(warehouse_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_stock_norms_key ON stock_norms(warehouse_id, variant_id) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_stock_norms_variant ON stock_norms(variant_id)',
  'CREATE INDEX IF NOT EXISTS ix_marking_codes_gtin ON marking_codes(gtin, serial)',
  'CREATE INDEX IF NOT EXISTS ix_marking_codes_parent ON marking_codes(parent_id)',
  'CREATE INDEX IF NOT EXISTS ix_marking_codes_variant ON marking_codes(variant_id)',
  'CREATE INDEX IF NOT EXISTS ix_marking_codes_product ON marking_codes(product_id)',
  'CREATE INDEX IF NOT EXISTS ix_marking_codes_batch ON marking_codes(batch_id)',
  'CREATE INDEX IF NOT EXISTS ix_marking_codes_warehouse ON marking_codes(warehouse_id)',
  'CREATE INDEX IF NOT EXISTS ix_mce_code ON marking_code_events(marking_code_id, effect_date)',
  'CREATE INDEX IF NOT EXISTS ix_mce_doc ON marking_code_events(doc_type, doc_id)',
  'CREATE INDEX IF NOT EXISTS ix_mce_warehouse ON marking_code_events(warehouse_id)',
  'CREATE INDEX IF NOT EXISTS ix_mce_branch ON marking_code_events(branch_id)',
  'CREATE INDEX IF NOT EXISTS ix_dlu_line ON document_line_units(doc_type, doc_line_id)',
  'CREATE INDEX IF NOT EXISTS ix_dlu_serial ON document_line_units(serial_unit_id)',
  'CREATE INDEX IF NOT EXISTS ix_dlu_mark ON document_line_units(marking_code_id)',
  "CREATE INDEX IF NOT EXISTS ix_reservations_active ON stock_reservations(warehouse_id, variant_id) WHERE status = 'active'",
  'CREATE INDEX IF NOT EXISTS ix_reservations_source ON stock_reservations(source_doc_type, source_doc_id)',
  'CREATE INDEX IF NOT EXISTS ix_reservations_variant ON stock_reservations(variant_id)',
  'CREATE INDEX IF NOT EXISTS ix_reservations_product ON stock_reservations(product_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_stock_transfers_number ON stock_transfers(ifnull(device_code, ''), number)",
  'CREATE INDEX IF NOT EXISTS ix_stock_transfers_status ON stock_transfers(status, doc_date)',
  'CREATE INDEX IF NOT EXISTS ix_stock_transfers_to ON stock_transfers(to_branch_id, status)',
  'CREATE INDEX IF NOT EXISTS ix_stock_transfers_from ON stock_transfers(from_warehouse_id)',
  'CREATE INDEX IF NOT EXISTS ix_stock_transfers_to_warehouse ON stock_transfers(to_warehouse_id)',
  'CREATE INDEX IF NOT EXISTS ix_stock_transfer_items_doc ON stock_transfer_items(transfer_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_stock_transfer_items_line ON stock_transfer_items(transfer_id, ifnull(lines_rev, ''), line_no) WHERE deleted_at IS NULL",
  'CREATE INDEX IF NOT EXISTS ix_stock_transfer_items_variant ON stock_transfer_items(variant_id)',
  'CREATE INDEX IF NOT EXISTS ix_document_steps_doc ON document_steps(doc_type, doc_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_cost_adjustments_number ON cost_adjustments(ifnull(device_code, ''), number)",
  'CREATE INDEX IF NOT EXISTS ix_cost_adjustments_branch_day ON cost_adjustments(branch_id, business_date)',
  'CREATE INDEX IF NOT EXISTS ix_cost_adjustments_status ON cost_adjustments(status)',
  'CREATE INDEX IF NOT EXISTS ix_cost_adjustment_items_doc ON cost_adjustment_items(cost_adjustment_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_cost_adjustment_items_line ON cost_adjustment_items(cost_adjustment_id, ifnull(lines_rev, ''), line_no) WHERE deleted_at IS NULL",
  'CREATE INDEX IF NOT EXISTS ix_cost_adjustment_items_variant ON cost_adjustment_items(variant_id)',
];

/// `stock_movements` in its final v8 shape (DB §3.4.1), created as
/// `stock_movements_v8` by the one rebuild of M5 (E5 G4).
const v8StockMovementsDdl =
    r'''CREATE TABLE "stock_movements_v8" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "doc_type" TEXT NOT NULL, "doc_id" TEXT NULL, "doc_line_id" TEXT NULL, "line_no" INTEGER NULL, "effect_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "type" TEXT NOT NULL, "warehouse_id" TEXT NOT NULL REFERENCES warehouses (id), "branch_id" TEXT NULL REFERENCES branches (id), "variant_id" TEXT NOT NULL REFERENCES product_variants (id), "product_id" TEXT NOT NULL REFERENCES products (id), "batch_id" TEXT NULL REFERENCES batches (id), "serial_unit_id" TEXT NULL REFERENCES serial_units (id), "qty" REAL NOT NULL, "qty_after" REAL NOT NULL, "unit_cost" INTEGER NOT NULL DEFAULT 0, "cost_amount" INTEGER NOT NULL DEFAULT 0, "cost_estimated" INTEGER NOT NULL DEFAULT 0 CHECK ("cost_estimated" IN (0, 1)), "reason_code" TEXT NULL, "reason" TEXT NULL, "user_id" TEXT NULL, PRIMARY KEY ("id"))''';

/// Indexes of the rebuilt `stock_movements` (M5 after the rebuild; onCreate):
/// `ix_stock_mov_type` now by `effect_date` (DB §4.4 M8).
const v8StockMovementsIndexes = <String>[
  'CREATE INDEX IF NOT EXISTS ix_stock_mov_product ON stock_movements(product_id, created_at)',
  'CREATE INDEX IF NOT EXISTS ix_stock_mov_type ON stock_movements(type, effect_date)',
  'CREATE INDEX IF NOT EXISTS ix_stock_mov_wh_variant ON stock_movements(warehouse_id, variant_id, effect_date)',
  'CREATE INDEX IF NOT EXISTS ix_stock_mov_doc ON stock_movements(doc_type, doc_id)',
  'CREATE INDEX IF NOT EXISTS ix_stock_mov_variant ON stock_movements(variant_id, effect_date)',
  'CREATE INDEX IF NOT EXISTS ix_stock_mov_batch ON stock_movements(batch_id) WHERE batch_id IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS ix_stock_mov_serial ON stock_movements(serial_unit_id) WHERE serial_unit_id IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS ix_stock_mov_branch_day ON stock_movements(branch_id, business_date)',
];

/// `products` in its final v8 shape (DB §3.3.4: without the eight v7
/// columns, FK `unit -> units`), created as `products_v8` by the one
/// rebuild of M5 (E5 G4, E5_SCHEMA_FREEZE «Правило пересборки»).
const v8ProductsDdl =
    r'''CREATE TABLE "products_v8" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "name" TEXT NOT NULL, "category_id" TEXT NULL REFERENCES categories (id), "unit" TEXT NOT NULL DEFAULT 'pcs' REFERENCES units (id), "vat_percent" REAL NOT NULL DEFAULT 0.0, "track_stock" INTEGER NOT NULL DEFAULT 1 CHECK ("track_stock" IN (0, 1)), "allow_negative_stock" INTEGER NOT NULL DEFAULT 0 CHECK ("allow_negative_stock" IN (0, 1)), "warranty_months" INTEGER NOT NULL DEFAULT 0, "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), "is_favorite" INTEGER NOT NULL DEFAULT 0 CHECK ("is_favorite" IN (0, 1)), "description" TEXT NULL, "brand_id" TEXT NULL REFERENCES brands (id), "type" TEXT NOT NULL DEFAULT 'goods', "vat_mode" TEXT NOT NULL DEFAULT 'standard', "tracking" TEXT NOT NULL DEFAULT 'none', "marking" TEXT NOT NULL DEFAULT 'none', "marking_group" TEXT NULL, "ikpu_code" TEXT NULL, "is_weighted" INTEGER NOT NULL DEFAULT 0 CHECK ("is_weighted" IN (0, 1)), "age_restricted" INTEGER NOT NULL DEFAULT 0 CHECK ("age_restricted" IN (0, 1)), "non_returnable" INTEGER NULL CHECK ("non_returnable" IN (0, 1)), "image_path" TEXT NULL, PRIMARY KEY ("id"))''';

/// Indexes of the rebuilt `products` (M5 after the rebuild; onCreate).
const v8ProductsIndexes = <String>[
  'CREATE INDEX IF NOT EXISTS ix_products_name ON products(name)',
  'CREATE INDEX IF NOT EXISTS ix_products_category ON products(category_id)',
  'CREATE INDEX IF NOT EXISTS ix_products_brand ON products(brand_id)',
  'CREATE INDEX IF NOT EXISTS ix_products_unit ON products(unit)',
];

/// `catalog_fts` (DB §3.3.16, §7.2; Р-12): the FTS5 index of the catalog by
/// variant, created only when the SQLite build has FTS5 (else the search
/// stays the LIKE of D-017). Local and derived: rebuilt from the catalog.
const v8CatalogFtsDdl = 'CREATE VIRTUAL TABLE IF NOT EXISTS catalog_fts USING fts5(variant_id UNINDEXED, '
    "product_id UNINDEXED, name, sku, codes, brand, category, translit, tokenize = \"unicode61 remove_diacritics 2 "
    "tokenchars '-_.'\")";

// ------------------------------------------------------------------ E5 G5

/// New tables of E5 G5 (DB §3.4.11, §3.4.12, §3.5.7, §3.5.10, App. Б.1), parents first.
const v8PurchasingTables = <String, String>{
  'goods_receipt_costs':
      r'''CREATE TABLE IF NOT EXISTS "goods_receipt_costs" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "receipt_id" TEXT NOT NULL REFERENCES goods_receipts (id), "line_no" INTEGER NOT NULL, "lines_rev" TEXT NULL, "kind" TEXT NOT NULL, "supplier_id" TEXT NULL REFERENCES suppliers (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "amount" INTEGER NOT NULL, "vat_percent" REAL NOT NULL DEFAULT 0.0, "vat_amount" INTEGER NOT NULL DEFAULT 0, "amount_base" INTEGER NOT NULL, "vat_base" INTEGER NOT NULL DEFAULT 0, "input_vat_mode" TEXT NOT NULL DEFAULT 'included_in_cost', "alloc_base" INTEGER NOT NULL, "allocation" TEXT NOT NULL DEFAULT 'value', "settlement" TEXT NOT NULL DEFAULT 'other_supplier', "carried_from_receipt_id" TEXT NULL REFERENCES goods_receipts (id), "supplier_invoice" TEXT NULL, "note" TEXT NULL, PRIMARY KEY ("id"))''',
  'supplier_returns':
      r'''CREATE TABLE IF NOT EXISTS "supplier_returns" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "number" INTEGER NOT NULL, "device_code" TEXT NULL, "register_id" TEXT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "doc_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'draft', "posted_at" INTEGER NULL, "posted_by" TEXT NULL REFERENCES users (id), "created_by" TEXT NULL REFERENCES users (id), "reversal_of" TEXT NULL, "replaces_doc_id" TEXT NULL, "source_doc_type" TEXT NULL, "source_doc_id" TEXT NULL, "approval_request_id" TEXT NULL REFERENCES approval_requests (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "lines_rev" TEXT NULL, "note" TEXT NULL, "supplier_id" TEXT NOT NULL REFERENCES suppliers (id), "warehouse_id" TEXT NOT NULL REFERENCES warehouses (id), "goods_receipt_id" TEXT NULL, "reason_code" TEXT NOT NULL DEFAULT 'defect', "supplier_doc_no" TEXT NULL, "total" INTEGER NOT NULL DEFAULT 0, "total_base" INTEGER NOT NULL DEFAULT 0, PRIMARY KEY ("id"))''',
  'supplier_return_items':
      r'''CREATE TABLE IF NOT EXISTS "supplier_return_items" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "supplier_return_id" TEXT NOT NULL REFERENCES supplier_returns (id), "line_no" INTEGER NOT NULL, "lines_rev" TEXT NULL, "variant_id" TEXT NOT NULL REFERENCES product_variants (id), "product_id" TEXT NOT NULL REFERENCES products (id), "receipt_item_id" TEXT NULL, "batch_id" TEXT NULL REFERENCES batches (id), "unit_id" TEXT NULL REFERENCES units (id), "unit_factor" REAL NOT NULL DEFAULT 1.0, "qty" REAL NOT NULL, "unit_cost" INTEGER NOT NULL DEFAULT 0, "price_doc" INTEGER NOT NULL, "vat_percent" REAL NOT NULL DEFAULT 0.0, "vat_amount" INTEGER NOT NULL DEFAULT 0, "total" INTEGER NOT NULL, "note" TEXT NULL, PRIMARY KEY ("id"))''',
  'supplier_adjustments':
      r'''CREATE TABLE IF NOT EXISTS "supplier_adjustments" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "number" INTEGER NOT NULL, "device_code" TEXT NULL, "register_id" TEXT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "doc_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'draft', "posted_at" INTEGER NULL, "posted_by" TEXT NULL REFERENCES users (id), "created_by" TEXT NULL REFERENCES users (id), "reversal_of" TEXT NULL, "replaces_doc_id" TEXT NULL, "source_doc_type" TEXT NULL, "source_doc_id" TEXT NULL, "approval_request_id" TEXT NULL REFERENCES approval_requests (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "lines_rev" TEXT NULL, "note" TEXT NULL, "supplier_id" TEXT NOT NULL REFERENCES suppliers (id), "amount" INTEGER NOT NULL, "amount_base" INTEGER NOT NULL, "reason" TEXT NOT NULL, PRIMARY KEY ("id"))''',
  'inventory_count_entries':
      r'''CREATE TABLE IF NOT EXISTS "inventory_count_entries" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "count_id" TEXT NOT NULL REFERENCES inventory_counts (id), "item_id" TEXT NOT NULL REFERENCES inventory_count_items (id), "qty" REAL NOT NULL, "zone" TEXT NULL, "device_code" TEXT NULL, "user_id" TEXT NULL, "book_qty_at_entry" REAL NOT NULL, PRIMARY KEY ("id"))''',
  'inventory_count_zones':
      r'''CREATE TABLE IF NOT EXISTS "inventory_count_zones" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "count_id" TEXT NOT NULL REFERENCES inventory_counts (id), "zone" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'open', "done_by" TEXT NULL, "done_at" INTEGER NULL, PRIMARY KEY ("id"))''',
  'write_offs':
      r'''CREATE TABLE IF NOT EXISTS "write_offs" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "number" INTEGER NOT NULL, "device_code" TEXT NULL, "register_id" TEXT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "doc_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'draft', "posted_at" INTEGER NULL, "posted_by" TEXT NULL REFERENCES users (id), "created_by" TEXT NULL REFERENCES users (id), "reversal_of" TEXT NULL, "replaces_doc_id" TEXT NULL, "source_doc_type" TEXT NULL, "source_doc_id" TEXT NULL, "approval_request_id" TEXT NULL REFERENCES approval_requests (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "lines_rev" TEXT NULL, "note" TEXT NULL, "warehouse_id" TEXT NOT NULL REFERENCES warehouses (id), "reason_code" TEXT NOT NULL, "liable_user_id" TEXT NULL REFERENCES users (id), "total_cost" INTEGER NOT NULL DEFAULT 0, PRIMARY KEY ("id"))''',
  'write_off_items':
      r'''CREATE TABLE IF NOT EXISTS "write_off_items" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "write_off_id" TEXT NOT NULL REFERENCES write_offs (id), "line_no" INTEGER NOT NULL, "lines_rev" TEXT NULL, "variant_id" TEXT NOT NULL REFERENCES product_variants (id), "product_id" TEXT NOT NULL REFERENCES products (id), "batch_id" TEXT NULL REFERENCES batches (id), "unit_id" TEXT NULL REFERENCES units (id), "unit_factor" REAL NOT NULL DEFAULT 1.0, "qty" REAL NOT NULL, "unit_cost" INTEGER NOT NULL DEFAULT 0, "cost_amount" INTEGER NOT NULL DEFAULT 0, "reason_code" TEXT NULL, "note" TEXT NULL, PRIMARY KEY ("id"))''',
};

/// `goods_receipts` in its final v8 shape, created as `goods_receipts_v8` by the one rebuild of M6 (E5 G5).
const v8GoodsReceiptsDdl =
    r'''CREATE TABLE "goods_receipts_v8" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "number" INTEGER NOT NULL, "device_code" TEXT NULL, "register_id" TEXT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "doc_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'draft', "posted_at" INTEGER NULL, "posted_by" TEXT NULL REFERENCES users (id), "created_by" TEXT NULL REFERENCES users (id), "reversal_of" TEXT NULL, "replaces_doc_id" TEXT NULL, "source_doc_type" TEXT NULL, "source_doc_id" TEXT NULL, "approval_request_id" TEXT NULL REFERENCES approval_requests (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "lines_rev" TEXT NULL, "note" TEXT NULL, "supplier_id" TEXT NULL REFERENCES suppliers (id), "receipt_kind" TEXT NOT NULL DEFAULT 'purchase', "order_id" TEXT NULL REFERENCES purchase_orders (id), "supplier_invoice" TEXT NULL, "total" INTEGER NOT NULL DEFAULT 0, "user_id" TEXT NULL, "reversed_at" INTEGER NULL, "reversed_by" TEXT NULL, "reverse_reason" TEXT NULL, "warehouse_id" TEXT NOT NULL REFERENCES warehouses (id), "vat_total" INTEGER NOT NULL DEFAULT 0, "input_vat_mode" TEXT NOT NULL DEFAULT 'included_in_cost', "total_base" INTEGER NOT NULL DEFAULT 0, "supplier_invoice_date" TEXT NULL, "due_date" TEXT NULL, "esf_id" TEXT NULL, "esf_number" TEXT NULL, "esf_date" TEXT NULL, PRIMARY KEY ("id"))''';

/// `goods_receipt_items` in its final v8 shape, created as `goods_receipt_items_v8` by the one rebuild of M6 (E5 G5).
const v8GoodsReceiptItemsDdl =
    r'''CREATE TABLE "goods_receipt_items_v8" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "receipt_id" TEXT NOT NULL REFERENCES goods_receipts (id), "product_id" TEXT NOT NULL REFERENCES products (id), "order_item_id" TEXT NULL, "qty" REAL NOT NULL, "unit_cost" INTEGER NOT NULL, "old_price" INTEGER NULL, "new_price" INTEGER NULL, "line_no" INTEGER NOT NULL, "lines_rev" TEXT NULL, "variant_id" TEXT NOT NULL REFERENCES product_variants (id), "unit_id" TEXT NULL REFERENCES units (id), "unit_factor" REAL NOT NULL DEFAULT 1.0, "unit_cost_doc" INTEGER NOT NULL, "vat_percent" REAL NOT NULL DEFAULT 0.0, "vat_amount" INTEGER NOT NULL DEFAULT 0, "total" INTEGER NOT NULL, "batch_no" TEXT NULL, "expiry_date" TEXT NULL, "manufactured_date" TEXT NULL, "total_base" INTEGER NOT NULL DEFAULT 0, "vat_base" INTEGER NOT NULL DEFAULT 0, "landed_cost_base" INTEGER NOT NULL DEFAULT 0, "batch_id" TEXT NULL REFERENCES batches (id), "price_list_id" TEXT NULL REFERENCES price_lists (id), PRIMARY KEY ("id"))''';

/// `supplier_ledger` in its final v8 shape, created as `supplier_ledger_v8` by the one rebuild of M6 (E5 G5).
const v8SupplierLedgerDdl =
    r'''CREATE TABLE "supplier_ledger_v8" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "supplier_id" TEXT NOT NULL REFERENCES suppliers (id), "kind" TEXT NOT NULL, "amount" INTEGER NOT NULL, "currency_code" TEXT NOT NULL, "amount_base" INTEGER NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "balance_after" INTEGER NOT NULL, "due_date" TEXT NULL, "branch_id" TEXT NULL, "doc_type" TEXT NOT NULL, "doc_id" TEXT NULL, "doc_line_id" TEXT NULL, "line_no" INTEGER NULL, "effect_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "user_id" TEXT NULL, "note" TEXT NULL, PRIMARY KEY ("id"))''';

/// Columns E5 G5 adds to existing v7 tables (ADD COLUMN in M1; DB §1.12 п. 2b).
const v8PurchasingAddedColumns = <String, Map<String, String>>{
  'suppliers': {
    'name_key': "TEXT NOT NULL DEFAULT ''",
    'legal_name': 'TEXT NULL',
    'email': 'TEXT NULL',
    'vat_payer': 'INTEGER NOT NULL DEFAULT 0 CHECK ("vat_payer" IN (0, 1))',
    'bank_name': 'TEXT NULL',
    'bank_mfo': 'TEXT NULL',
    'bank_account': 'TEXT NULL',
    'currency_code': 'TEXT NULL',
    'payment_terms_days': 'INTEGER NULL',
    'is_active': 'INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1))',
    'balance_base': 'INTEGER NOT NULL DEFAULT 0',
  },
  'purchase_orders': {
    'branch_id': 'TEXT NULL REFERENCES branches (id)',
    'warehouse_id': 'TEXT NULL REFERENCES warehouses (id)',
    'doc_date': 'INTEGER NULL',
    'business_date': 'TEXT NULL',
    'posted_at': 'INTEGER NULL',
    'posted_by': 'TEXT NULL REFERENCES users (id)',
    'approval_request_id': 'TEXT NULL REFERENCES approval_requests (id)',
    'currency_code': 'TEXT NULL',
    'rate_e9': 'INTEGER NOT NULL DEFAULT 1000000000',
    'vat_total': 'INTEGER NOT NULL DEFAULT 0',
    'total_base': 'INTEGER NOT NULL DEFAULT 0',
    'payment_terms_days': 'INTEGER NULL',
    'source': "TEXT NOT NULL DEFAULT 'manual'",
    'sent_at': 'INTEGER NULL',
    'closed_reason': 'TEXT NULL',
  },
  'purchase_order_items': {
    'line_no': 'INTEGER NOT NULL DEFAULT 0',
    'variant_id': 'TEXT NULL REFERENCES product_variants (id)',
    'unit_id': 'TEXT NULL REFERENCES units (id)',
    'unit_factor': 'REAL NOT NULL DEFAULT 1.0',
    'vat_percent': 'REAL NOT NULL DEFAULT 0.0',
    'total': 'INTEGER NOT NULL DEFAULT 0',
    'note': 'TEXT NULL',
  },
  'supplier_payments': {
    'number': 'INTEGER NULL',
    'device_code': 'TEXT NULL',
    'register_id': 'TEXT NULL REFERENCES registers (id)',
    'branch_id': 'TEXT NULL REFERENCES branches (id)',
    'doc_date': 'INTEGER NULL',
    'business_date': 'TEXT NULL',
    'posted_by': 'TEXT NULL REFERENCES users (id)',
    'status': "TEXT NOT NULL DEFAULT 'posted'",
    'cancelled_by': 'TEXT NULL',
    'account_id': 'TEXT NULL',
    'currency_code': 'TEXT NULL',
    'rate_e9': 'INTEGER NOT NULL DEFAULT 1000000000',
    'amount_base': 'INTEGER NOT NULL DEFAULT 0',
  },
  'inventory_counts': {
    'branch_id': 'TEXT NULL REFERENCES branches (id)',
    'warehouse_id': 'TEXT NULL REFERENCES warehouses (id)',
    'doc_date': 'INTEGER NULL',
    'business_date': 'TEXT NULL',
    'posted_by': 'TEXT NULL REFERENCES users (id)',
    'reversal_of': 'TEXT NULL',
    'approval_request_id': 'TEXT NULL REFERENCES approval_requests (id)',
    'scope': "TEXT NOT NULL DEFAULT 'full'",
    'scope_json': 'TEXT NULL',
    'is_blind': 'INTEGER NOT NULL DEFAULT 0 CHECK ("is_blind" IN (0, 1))',
    'started_at': 'INTEGER NULL',
    'liable_user_id': 'TEXT NULL REFERENCES users (id)',
    'liable_amount': 'INTEGER NOT NULL DEFAULT 0',
    'surplus_amount': 'INTEGER NOT NULL DEFAULT 0',
    'shortage_amount': 'INTEGER NOT NULL DEFAULT 0',
    'kind': "TEXT NOT NULL DEFAULT 'count'",
    'corrects_count_id': 'TEXT NULL REFERENCES inventory_counts (id)',
    'corrects_item_id': 'TEXT NULL',
  },
  'inventory_count_items': {
    'line_no': 'INTEGER NOT NULL DEFAULT 0',
    'variant_id': 'TEXT NULL REFERENCES product_variants (id)',
    'batch_id': 'TEXT NULL REFERENCES batches (id)',
    'book_qty_at_count': 'REAL NULL',
    'counted_at': 'INTEGER NULL',
    'diff_qty': 'REAL NULL',
    'diff_amount': 'INTEGER NULL',
    'recount_status': "TEXT NOT NULL DEFAULT 'none'",
    'recount_started_at': 'INTEGER NULL',
    'posted_counted_qty': 'REAL NULL',
    'note': 'TEXT NULL',
  },
};

/// Indexes of the new tables of E5 G5 (M1 with the tables; onCreate). The
/// new numbered tables have no v7 rows: their numbers are unique at once.
const v8PurchasingIndexes = <String>[
  'CREATE INDEX IF NOT EXISTS ix_goods_receipt_costs_receipt ON goods_receipt_costs(receipt_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_goods_receipt_costs_line ON goods_receipt_costs(receipt_id, ifnull(lines_rev, ''), "
      'line_no) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_goods_receipt_costs_supplier ON goods_receipt_costs(supplier_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_supplier_returns_number ON supplier_returns(ifnull(device_code, ''), number)",
  'CREATE INDEX IF NOT EXISTS ix_supplier_returns_branch_day ON supplier_returns(branch_id, business_date)',
  'CREATE INDEX IF NOT EXISTS ix_supplier_returns_supplier ON supplier_returns(supplier_id)',
  'CREATE INDEX IF NOT EXISTS ix_supplier_return_items_doc ON supplier_return_items(supplier_return_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_supplier_return_items_line ON supplier_return_items(supplier_return_id, "
      "ifnull(lines_rev, ''), line_no) WHERE deleted_at IS NULL",
  'CREATE INDEX IF NOT EXISTS ix_supplier_return_items_variant ON supplier_return_items(variant_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_supplier_adjustments_number ON supplier_adjustments(ifnull(device_code, ''), number)",
  'CREATE INDEX IF NOT EXISTS ix_supplier_adjustments_supplier ON supplier_adjustments(supplier_id)',
  'CREATE INDEX IF NOT EXISTS ix_ice_item ON inventory_count_entries(item_id, created_at)',
  'CREATE INDEX IF NOT EXISTS ix_ice_count ON inventory_count_entries(count_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_inventory_count_zones ON inventory_count_zones(count_id, zone)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_write_offs_number ON write_offs(ifnull(device_code, ''), number)",
  'CREATE INDEX IF NOT EXISTS ix_write_offs_branch_day ON write_offs(branch_id, business_date)',
  'CREATE INDEX IF NOT EXISTS ix_write_offs_warehouse ON write_offs(warehouse_id)',
  'CREATE INDEX IF NOT EXISTS ix_write_off_items_doc ON write_off_items(write_off_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_write_off_items_line ON write_off_items(write_off_id, ifnull(lines_rev, ''), "
      'line_no) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_write_off_items_variant ON write_off_items(variant_id)',
];

/// Indexes of the tables rebuilt by M6 (after each rebuild; onCreate). The
/// v7 index texts stay (`ix_goods_receipts_created` …);
/// `ix_supplier_ledger_supplier` now by `effect_date` (DB §3.5.8).
const v8PurchasingRebuildIndexes = <String>[
  'CREATE INDEX IF NOT EXISTS ix_goods_receipts_created ON goods_receipts(created_at)',
  'CREATE INDEX IF NOT EXISTS ix_goods_receipts_supplier ON goods_receipts(supplier_id)',
  'CREATE INDEX IF NOT EXISTS ix_goods_receipts_order ON goods_receipts(order_id)',
  'CREATE INDEX IF NOT EXISTS ix_goods_receipts_branch_day ON goods_receipts(branch_id, business_date)',
  'CREATE INDEX IF NOT EXISTS ix_goods_receipts_warehouse ON goods_receipts(warehouse_id)',
  'CREATE INDEX IF NOT EXISTS ix_goods_receipts_reversal ON goods_receipts(reversal_of) WHERE reversal_of IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS ix_goods_receipt_items_receipt ON goods_receipt_items(receipt_id)',
  'CREATE INDEX IF NOT EXISTS ix_gri_variant ON goods_receipt_items(variant_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_goods_receipt_items_line ON goods_receipt_items(receipt_id, ifnull(lines_rev, ''), "
      'line_no) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_supplier_ledger_supplier ON supplier_ledger(supplier_id, effect_date)',
  'CREATE INDEX IF NOT EXISTS ix_supplier_ledger_doc ON supplier_ledger(doc_type, doc_id)',
  "CREATE INDEX IF NOT EXISTS ix_supplier_ledger_due ON supplier_ledger(supplier_id, due_date) WHERE kind = 'receipt'",
];

/// Indexes on the columns E5 G5 adds (M6 after it fills them; onCreate).
/// `supplier_payments` numbers start with v8 (the v7 rows keep NULL): unique
/// at once.
const v8PurchasingAddedIndexes = <String>[
  'CREATE INDEX IF NOT EXISTS ix_suppliers_name_key ON suppliers(name_key)',
  'CREATE INDEX IF NOT EXISTS ix_suppliers_tax_id ON suppliers(tax_id)',
  'CREATE INDEX IF NOT EXISTS ix_purchase_orders_branch_day ON purchase_orders(branch_id, business_date)',
  'CREATE INDEX IF NOT EXISTS ix_purchase_orders_supplier ON purchase_orders(supplier_id)',
  'CREATE INDEX IF NOT EXISTS ix_purchase_order_items_order ON purchase_order_items(order_id)',
  'CREATE INDEX IF NOT EXISTS ix_purchase_order_items_variant ON purchase_order_items(variant_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_purchase_order_items_line ON purchase_order_items(order_id, "
      "ifnull(lines_rev, ''), line_no) WHERE deleted_at IS NULL",
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_supplier_payments_number ON supplier_payments(ifnull(device_code, ''), number) "
      'WHERE number IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS ix_supplier_payments_supplier ON supplier_payments(supplier_id)',
  'CREATE INDEX IF NOT EXISTS ix_supplier_payments_branch_day ON supplier_payments(branch_id, business_date)',
  'CREATE INDEX IF NOT EXISTS ix_inventory_counts_branch_day ON inventory_counts(branch_id, business_date)',
  'CREATE INDEX IF NOT EXISTS ix_inventory_count_items_count ON inventory_count_items(count_id)',
  'CREATE INDEX IF NOT EXISTS ix_inventory_count_items_variant ON inventory_count_items(variant_id)',
];

/// The numbered tables of v7 whose numbers become unique by M8 when the file
/// has no duplicate (DB §1.10, §4.4 M8); onCreate creates them unique.
const v8PurchasingUniqueNumberTables = <String>['goods_receipts', 'purchase_orders', 'inventory_counts'];

// ------------------------------------------------------------ E5 G6: money, shifts

/// New tables of E5 G6 (DB §5.2.2, §5.5, §5.6.1, Б.1), parents first.
const v8FinanceTables = <String, String>{
  'currencies':
      r'''CREATE TABLE IF NOT EXISTS "currencies" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "code" TEXT NOT NULL, "numeric_code" TEXT NULL, "name" TEXT NOT NULL, "symbol" TEXT NOT NULL, "decimals" INTEGER NOT NULL, "symbol_before" INTEGER NOT NULL DEFAULT 0 CHECK ("symbol_before" IN (0, 1)), "is_base" INTEGER NOT NULL DEFAULT 0 CHECK ("is_base" IN (0, 1)), "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), "cash_rounding_step" INTEGER NULL, "banknotes_json" TEXT NULL, "sort_order" INTEGER NOT NULL DEFAULT 0, PRIMARY KEY ("id"))''',
  'exchange_rates':
      r'''CREATE TABLE IF NOT EXISTS "exchange_rates" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "currency_code" TEXT NOT NULL, "base_currency_code" TEXT NOT NULL, "rate_type" TEXT NOT NULL DEFAULT 'official', "rate_date" TEXT NOT NULL, "valid_from" INTEGER NOT NULL, "rate_e9" INTEGER NOT NULL, "source" TEXT NOT NULL DEFAULT 'manual', "fetched_at" INTEGER NULL, "entered_by" TEXT NULL REFERENCES users (id), PRIMARY KEY ("id"))''',
  'gl_accounts':
      r'''CREATE TABLE IF NOT EXISTS "gl_accounts" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "code" TEXT NOT NULL, "name" TEXT NOT NULL, "name_key" TEXT NULL, "parent_code" TEXT NULL, "class" TEXT NOT NULL, "normal_balance" TEXT NOT NULL, "is_group" INTEGER NOT NULL DEFAULT 0 CHECK ("is_group" IN (0, 1)), "is_system" INTEGER NOT NULL DEFAULT 0 CHECK ("is_system" IN (0, 1)), "allow_manual" INTEGER NOT NULL DEFAULT 1 CHECK ("allow_manual" IN (0, 1)), "is_expense_category" INTEGER NOT NULL DEFAULT 0 CHECK ("is_expense_category" IN (0, 1)), "is_income_category" INTEGER NOT NULL DEFAULT 0 CHECK ("is_income_category" IN (0, 1)), "allow_in_expense" INTEGER NOT NULL DEFAULT 0 CHECK ("allow_in_expense" IN (0, 1)), "allow_in_income" INTEGER NOT NULL DEFAULT 0 CHECK ("allow_in_income" IN (0, 1)), "subledger" TEXT NOT NULL DEFAULT 'none', "cf_article" TEXT NULL, "pnl_line" TEXT NULL, "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), PRIMARY KEY ("id"))''',
  'finance_accounts':
      r'''CREATE TABLE IF NOT EXISTS "finance_accounts" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "name" TEXT NOT NULL, "type" TEXT NOT NULL, "currency_code" TEXT NOT NULL, "branch_id" TEXT NULL REFERENCES branches (id), "register_id" TEXT NULL REFERENCES registers (id), "legal_entity_id" TEXT NULL REFERENCES legal_entities (id), "employee_id" TEXT NULL REFERENCES users (id), "bank_name" TEXT NULL, "bank_account_no" TEXT NULL, "bank_mfo" TEXT NULL, "provider" TEXT NULL, "settlement_account_id" TEXT NULL REFERENCES finance_accounts (id), "default_fee_percent" REAL NOT NULL DEFAULT 0.0, "is_primary" INTEGER NOT NULL DEFAULT 0 CHECK ("is_primary" IN (0, 1)), "allow_negative" INTEGER NOT NULL DEFAULT 0 CHECK ("allow_negative" IN (0, 1)), "gl_account_id" TEXT NOT NULL REFERENCES gl_accounts (id), "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), "sort_order" INTEGER NOT NULL DEFAULT 0, "balance" INTEGER NOT NULL DEFAULT 0, PRIMARY KEY ("id"))''',
  'payment_methods':
      r'''CREATE TABLE IF NOT EXISTS "payment_methods" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "code" TEXT NOT NULL, "name" TEXT NOT NULL, "name_key" TEXT NULL, "type" TEXT NOT NULL, "currency_code" TEXT NULL, "account_mode" TEXT NOT NULL, "account_id" TEXT NULL, "fee_percent" REAL NOT NULL DEFAULT 0.0, "fee_fixed" INTEGER NOT NULL DEFAULT 0, "refund_fee_policy" TEXT NOT NULL DEFAULT 'keep', "fee_gl_account_id" TEXT NULL REFERENCES gl_accounts (id), "fiscal_payment_type" TEXT NOT NULL, "requires_customer" INTEGER NOT NULL DEFAULT 0 CHECK ("requires_customer" IN (0, 1)), "requires_reference" INTEGER NOT NULL DEFAULT 0 CHECK ("requires_reference" IN (0, 1)), "requires_online" INTEGER NOT NULL DEFAULT 0 CHECK ("requires_online" IN (0, 1)), "allow_change" INTEGER NOT NULL DEFAULT 0 CHECK ("allow_change" IN (0, 1)), "allow_refund" INTEGER NOT NULL DEFAULT 1 CHECK ("allow_refund" IN (0, 1)), "opens_drawer" INTEGER NOT NULL DEFAULT 0 CHECK ("opens_drawer" IN (0, 1)), "branch_ids_json" TEXT NULL, "is_system" INTEGER NOT NULL DEFAULT 0 CHECK ("is_system" IN (0, 1)), "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), "sort_order" INTEGER NOT NULL DEFAULT 0, PRIMARY KEY ("id"))''',
  'payment_method_accounts':
      r'''CREATE TABLE IF NOT EXISTS "payment_method_accounts" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "payment_method_id" TEXT NOT NULL REFERENCES payment_methods (id), "branch_id" TEXT NOT NULL REFERENCES branches (id), "account_id" TEXT NOT NULL, PRIMARY KEY ("id"))''',
  'cash_transfers':
      r'''CREATE TABLE IF NOT EXISTS "cash_transfers" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "number" INTEGER NOT NULL, "device_code" TEXT NULL, "register_id" TEXT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "doc_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'draft', "posted_at" INTEGER NULL, "posted_by" TEXT NULL REFERENCES users (id), "created_by" TEXT NULL REFERENCES users (id), "reversal_of" TEXT NULL, "replaces_doc_id" TEXT NULL, "source_doc_type" TEXT NULL, "source_doc_id" TEXT NULL, "approval_request_id" TEXT NULL REFERENCES approval_requests (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "lines_rev" TEXT NULL, "note" TEXT NULL, "kind" TEXT NOT NULL DEFAULT 'transfer', "from_account_id" TEXT NOT NULL, "to_account_id" TEXT NOT NULL, "amount_from" INTEGER NOT NULL, "fee_amount" INTEGER NOT NULL DEFAULT 0, "amount_to" INTEGER NOT NULL, "amount_received" INTEGER NULL, "fee_gl_account_id" TEXT NULL REFERENCES gl_accounts (id), "shift_id" TEXT NULL, "sent_at" INTEGER NULL, "sent_by" TEXT NULL REFERENCES users (id), "received_at" INTEGER NULL, "received_by" TEXT NULL REFERENCES users (id), "reference" TEXT NULL, PRIMARY KEY ("id"))''',
  'shift_cash_counts':
      r'''CREATE TABLE IF NOT EXISTS "shift_cash_counts" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "shift_id" TEXT NOT NULL REFERENCES shifts (id), "phase" TEXT NOT NULL, "line_no" INTEGER NOT NULL, "account_id" TEXT NOT NULL REFERENCES finance_accounts (id), "currency_code" TEXT NOT NULL, "expected" INTEGER NOT NULL, "counted" INTEGER NOT NULL, "difference" INTEGER NOT NULL, "denominations_json" TEXT NULL, "counted_by" TEXT NOT NULL REFERENCES users (id), PRIMARY KEY ("id"))''',
  'shift_handovers':
      r'''CREATE TABLE IF NOT EXISTS "shift_handovers" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "number" INTEGER NOT NULL, "device_code" TEXT NULL, "register_id" TEXT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "doc_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'draft', "posted_at" INTEGER NULL, "posted_by" TEXT NULL REFERENCES users (id), "created_by" TEXT NULL REFERENCES users (id), "reversal_of" TEXT NULL, "replaces_doc_id" TEXT NULL, "source_doc_type" TEXT NULL, "source_doc_id" TEXT NULL, "approval_request_id" TEXT NULL REFERENCES approval_requests (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "lines_rev" TEXT NULL, "note" TEXT NULL, "shift_id" TEXT NOT NULL REFERENCES shifts (id), "from_user_id" TEXT NOT NULL REFERENCES users (id), "to_user_id" TEXT NOT NULL REFERENCES users (id), "expected_cash" INTEGER NOT NULL, "counted_cash" INTEGER NOT NULL, "difference" INTEGER NOT NULL, "at" INTEGER NOT NULL, "denominations_json" TEXT NULL, PRIMARY KEY ("id"))''',
  'shift_shortage_assignments':
      r'''CREATE TABLE IF NOT EXISTS "shift_shortage_assignments" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "number" INTEGER NOT NULL, "device_code" TEXT NULL, "register_id" TEXT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "doc_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'draft', "posted_at" INTEGER NULL, "posted_by" TEXT NULL REFERENCES users (id), "created_by" TEXT NULL REFERENCES users (id), "reversal_of" TEXT NULL, "replaces_doc_id" TEXT NULL, "source_doc_type" TEXT NULL, "source_doc_id" TEXT NULL, "approval_request_id" TEXT NULL REFERENCES approval_requests (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "lines_rev" TEXT NULL, "note" TEXT NULL, "shift_id" TEXT NOT NULL REFERENCES shifts (id), "user_id" TEXT NOT NULL REFERENCES users (id), "amount" INTEGER NOT NULL, "reason" TEXT NOT NULL, "approved_by" TEXT NULL REFERENCES users (id), "source" TEXT NOT NULL, "source_line_no" INTEGER NOT NULL, "seq" INTEGER NOT NULL, PRIMARY KEY ("id"))''',
  'money_movements':
      r'''CREATE TABLE IF NOT EXISTS "money_movements" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "doc_type" TEXT NOT NULL, "doc_id" TEXT NULL, "doc_line_id" TEXT NULL, "line_no" INTEGER NULL, "effect_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "account_id" TEXT NOT NULL REFERENCES finance_accounts (id), "branch_id" TEXT NULL REFERENCES branches (id), "kind" TEXT NOT NULL, "amount" INTEGER NOT NULL, "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "amount_base" INTEGER NOT NULL, "cf_article" TEXT NOT NULL, "gl_account_id" TEXT NULL REFERENCES gl_accounts (id), "counterparty_type" TEXT NOT NULL DEFAULT 'none', "counterparty_id" TEXT NULL, "shift_id" TEXT NULL REFERENCES shifts (id), "register_id" TEXT NULL REFERENCES registers (id), "user_id" TEXT NULL REFERENCES users (id), "reconciled_at" INTEGER NULL, "statement_ref" TEXT NULL, "note" TEXT NULL, PRIMARY KEY ("id"))''',
  'account_adjustments':
      r'''CREATE TABLE IF NOT EXISTS "account_adjustments" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "number" INTEGER NOT NULL, "device_code" TEXT NULL, "register_id" TEXT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "doc_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'draft', "posted_at" INTEGER NULL, "posted_by" TEXT NULL REFERENCES users (id), "created_by" TEXT NULL REFERENCES users (id), "reversal_of" TEXT NULL, "replaces_doc_id" TEXT NULL, "source_doc_type" TEXT NULL, "source_doc_id" TEXT NULL, "approval_request_id" TEXT NULL REFERENCES approval_requests (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "lines_rev" TEXT NULL, "note" TEXT NULL, "kind" TEXT NOT NULL, "account_id" TEXT NOT NULL REFERENCES finance_accounts (id), "amount" INTEGER NOT NULL, "gl_account_id" TEXT NOT NULL REFERENCES gl_accounts (id), "reason" TEXT NOT NULL, PRIMARY KEY ("id"))''',
  'recurring_expense_templates':
      r'''CREATE TABLE IF NOT EXISTS "recurring_expense_templates" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "name" TEXT NOT NULL, "category_gl_account_id" TEXT NOT NULL REFERENCES gl_accounts (id), "amount" INTEGER NOT NULL, "currency_code" TEXT NOT NULL, "branch_id" TEXT NULL REFERENCES branches (id), "payment_account_id" TEXT NULL, "counterparty_type" TEXT NULL, "counterparty_id" TEXT NULL, "schedule_kind" TEXT NOT NULL DEFAULT 'monthly', "day_of_month" INTEGER NULL, "weekday" INTEGER NULL, "start_date" TEXT NOT NULL, "end_date" TEXT NULL, "next_run_date" TEXT NOT NULL, "mode" TEXT NOT NULL DEFAULT 'create_draft', "is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), PRIMARY KEY ("id"))''',
  'expenses':
      r'''CREATE TABLE IF NOT EXISTS "expenses" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "number" INTEGER NOT NULL, "device_code" TEXT NULL, "register_id" TEXT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "doc_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'draft', "posted_at" INTEGER NULL, "posted_by" TEXT NULL REFERENCES users (id), "created_by" TEXT NULL REFERENCES users (id), "reversal_of" TEXT NULL, "replaces_doc_id" TEXT NULL, "source_doc_type" TEXT NULL, "source_doc_id" TEXT NULL, "approval_request_id" TEXT NULL REFERENCES approval_requests (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "lines_rev" TEXT NULL, "note" TEXT NULL, "category_gl_account_id" TEXT NOT NULL REFERENCES gl_accounts (id), "accrual_date" TEXT NOT NULL, "amount" INTEGER NOT NULL, "amount_base" INTEGER NOT NULL, "vat_amount" INTEGER NOT NULL DEFAULT 0, "payment_account_id" TEXT NULL REFERENCES finance_accounts (id), "cost_branch_id" TEXT NULL REFERENCES branches (id), "counterparty_type" TEXT NOT NULL DEFAULT 'none', "counterparty_id" TEXT NULL, "counterparty_name" TEXT NULL, "template_id" TEXT NULL REFERENCES recurring_expense_templates (id), "period_ref" TEXT NULL, "attachment_ref" TEXT NULL, PRIMARY KEY ("id"))''',
  'incomes':
      r'''CREATE TABLE IF NOT EXISTS "incomes" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "number" INTEGER NOT NULL, "device_code" TEXT NULL, "register_id" TEXT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "doc_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'draft', "posted_at" INTEGER NULL, "posted_by" TEXT NULL REFERENCES users (id), "created_by" TEXT NULL REFERENCES users (id), "reversal_of" TEXT NULL, "replaces_doc_id" TEXT NULL, "source_doc_type" TEXT NULL, "source_doc_id" TEXT NULL, "approval_request_id" TEXT NULL REFERENCES approval_requests (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "lines_rev" TEXT NULL, "note" TEXT NULL, "category_gl_account_id" TEXT NOT NULL REFERENCES gl_accounts (id), "accrual_date" TEXT NOT NULL, "account_id" TEXT NOT NULL REFERENCES finance_accounts (id), "amount" INTEGER NOT NULL, "amount_base" INTEGER NOT NULL, "counterparty_type" TEXT NOT NULL DEFAULT 'none', "counterparty_id" TEXT NULL, "counterparty_name" TEXT NULL, "claim_doc_type" TEXT NULL, "claim_doc_id" TEXT NULL, PRIMARY KEY ("id"))''',
};

/// `shifts` in its v8 shape (ONE rebuild, migration step 5; DB §5.2.1).
const v8ShiftsDdl =
    r'''CREATE TABLE "shifts_v8" ("id" TEXT NOT NULL, "created_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "updated_at" INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "deleted_at" INTEGER NULL, "number" INTEGER NOT NULL, "device_code" TEXT NULL, "register_id" TEXT NOT NULL REFERENCES registers (id), "branch_id" TEXT NULL REFERENCES branches (id), "doc_date" INTEGER NOT NULL, "business_date" TEXT NOT NULL, "status" TEXT NOT NULL DEFAULT 'open', "posted_at" INTEGER NULL, "posted_by" TEXT NULL REFERENCES users (id), "created_by" TEXT NULL REFERENCES users (id), "reversal_of" TEXT NULL, "replaces_doc_id" TEXT NULL, "source_doc_type" TEXT NULL, "source_doc_id" TEXT NULL, "approval_request_id" TEXT NULL REFERENCES approval_requests (id), "currency_code" TEXT NOT NULL, "rate_e9" INTEGER NOT NULL DEFAULT 1000000000, "lines_rev" TEXT NULL, "note" TEXT NULL, "cash_account_id" TEXT NOT NULL REFERENCES finance_accounts (id), "opened_by" TEXT NOT NULL REFERENCES users (id), "closed_by" TEXT NULL REFERENCES users (id), "opened_at" INTEGER NOT NULL, "closed_at" INTEGER NULL, "opening_cash" INTEGER NOT NULL DEFAULT 0, "opening_expected" INTEGER NOT NULL DEFAULT 0, "opening_difference" INTEGER NOT NULL DEFAULT 0, "expected_cash" INTEGER NULL, "counted_cash" INTEGER NULL, "cash_difference" INTEGER NULL, "over_short_disposition" TEXT NOT NULL DEFAULT 'pnl', "over_short_employee_id" TEXT NULL REFERENCES users (id), "discrepancy_status" TEXT NOT NULL DEFAULT 'none', "discrepancy_approval_status" TEXT NOT NULL DEFAULT 'none', "discrepancy_approval_id" TEXT NULL, "blind_close" INTEGER NOT NULL DEFAULT 0 CHECK ("blind_close" IN (0, 1)), "collected_at_close" INTEGER NOT NULL DEFAULT 0, "fiscal_shift_no" TEXT NULL, "fiscal_z_status" TEXT NOT NULL DEFAULT 'not_required', "fiscal_z_at" INTEGER NULL, PRIMARY KEY ("id"))''';

/// Columns E5 G6 adds to `cash_movements` (set H, accounts; DB §5.2.3).
const v8MoneyAddedColumns = <String, Map<String, String>>{
  'cash_movements': {
    'number': 'INTEGER NULL',
    'device_code': 'TEXT NULL',
    'register_id': 'TEXT NULL REFERENCES registers (id)',
    'branch_id': 'TEXT NULL REFERENCES branches (id)',
    'doc_date': 'INTEGER NULL',
    'business_date': 'TEXT NULL',
    'status': "TEXT NOT NULL DEFAULT 'posted'",
    'posted_at': 'INTEGER NULL',
    'posted_by': 'TEXT NULL REFERENCES users (id)',
    'created_by': 'TEXT NULL REFERENCES users (id)',
    'reversal_of': 'TEXT NULL',
    'replaces_doc_id': 'TEXT NULL',
    'source_doc_type': 'TEXT NULL',
    'source_doc_id': 'TEXT NULL',
    'approval_request_id': 'TEXT NULL REFERENCES approval_requests (id)',
    'currency_code': 'TEXT NULL',
    'rate_e9': 'INTEGER NOT NULL DEFAULT 1000000000',
    'lines_rev': 'TEXT NULL',
    'note': 'TEXT NULL',
    'account_id': 'TEXT NULL REFERENCES finance_accounts (id)',
    'counter_account_id': 'TEXT NULL REFERENCES finance_accounts (id)',
    'transfer_id': 'TEXT NULL REFERENCES cash_transfers (id)',
    'gl_account_id': 'TEXT NULL REFERENCES gl_accounts (id)',
    'counterparty_type': "TEXT NOT NULL DEFAULT 'none'",
    'counterparty_id': 'TEXT NULL',
    'amount_base': 'INTEGER NOT NULL DEFAULT 0',
    'voided_at': 'INTEGER NULL',
    'voided_by': 'TEXT NULL REFERENCES users (id)',
    'void_reason': 'TEXT NULL',
  },
};

/// Indexes of the new tables of E5 G6 (M1; onCreate).
const v8FinanceIndexes = <String>[
  'CREATE INDEX IF NOT EXISTS ix_currencies_code ON currencies(code)',
  'CREATE INDEX IF NOT EXISTS ix_rates_lookup ON exchange_rates(currency_code, rate_type, valid_from DESC)',
  'CREATE INDEX IF NOT EXISTS ix_gl_accounts_code ON gl_accounts(code)',
  'CREATE INDEX IF NOT EXISTS ix_fa_register ON finance_accounts(register_id) WHERE register_id IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS ix_fa_branch ON finance_accounts(branch_id, type)',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_payment_methods_code ON payment_methods(code) WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_pma_branch ON payment_method_accounts(branch_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_cash_transfers_number ON cash_transfers(ifnull(device_code, ''), number)",
  'CREATE INDEX IF NOT EXISTS ix_cash_transfers_shift ON cash_transfers(shift_id) WHERE shift_id IS NOT NULL',
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_shift_cash_counts ON shift_cash_counts(shift_id, phase, currency_code)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_shift_handovers_number ON shift_handovers(ifnull(device_code, ''), number)",
  'CREATE INDEX IF NOT EXISTS ix_shift_handovers_shift ON shift_handovers(shift_id)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_shift_shortage_assignments_number ON shift_shortage_assignments("
      "ifnull(device_code, ''), number)",
  'CREATE UNIQUE INDEX IF NOT EXISTS ux_ssa_seq ON shift_shortage_assignments(shift_id, source, source_line_no, seq) '
      'WHERE reversal_of IS NULL',
  'CREATE INDEX IF NOT EXISTS ix_mm_account_date ON money_movements(account_id, effect_date)',
  'CREATE INDEX IF NOT EXISTS ix_mm_shift ON money_movements(shift_id) WHERE shift_id IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS ix_mm_doc ON money_movements(doc_type, doc_id)',
  'CREATE INDEX IF NOT EXISTS ix_mm_branch_bdate ON money_movements(branch_id, business_date)',
  'CREATE INDEX IF NOT EXISTS ix_mm_cf ON money_movements(cf_article, business_date)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_account_adjustments_number ON account_adjustments(ifnull(device_code, ''), number)",
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_expenses_number ON expenses(ifnull(device_code, ''), number)",
  'CREATE INDEX IF NOT EXISTS ix_expenses_branch_day ON expenses(branch_id, business_date)',
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_incomes_number ON incomes(ifnull(device_code, ''), number)",
  'CREATE INDEX IF NOT EXISTS ix_incomes_branch_day ON incomes(branch_id, business_date)',
];

/// Indexes of `shifts` after its rebuild (step 5; onCreate). The v7 index
/// `ix_shifts_code_number` stays (database.dart `_syncIndexes`): the shift
/// numbers stay non-unique as in v7 — duplicates are resolved by the sync
/// engine (`_resolveNumber`); the UNIQUE index of DB §5.2.1 waits for the
/// numbering review of G9a (OQ-E5-110).
const v8ShiftsIndexes = <String>[
  "CREATE INDEX IF NOT EXISTS ix_shifts_open ON shifts(register_id) WHERE status = 'open' AND deleted_at IS NULL",
  'CREATE INDEX IF NOT EXISTS ix_shifts_branch_date ON shifts(branch_id, opened_at)',
  "CREATE INDEX IF NOT EXISTS ix_shifts_code_number ON shifts(ifnull(device_code, ''), number)",
];

/// Indexes on the columns E5 G6 adds to `cash_movements` (step 7 after it
/// fills them; onCreate): numbers of the series `cash_op` are unique at once
/// (the migration numbers every v7 operation).
const v8MoneyAddedIndexes = <String>[
  "CREATE UNIQUE INDEX IF NOT EXISTS ux_cash_movements_number ON cash_movements(ifnull(device_code, ''), number) "
      'WHERE number IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS ix_cash_mov_account ON cash_movements(account_id)',
];
