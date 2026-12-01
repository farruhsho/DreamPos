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
