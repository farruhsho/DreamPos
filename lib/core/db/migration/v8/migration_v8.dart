// The v7 -> v8 migration step (DB §4, §8; E5_SCHEMA_FREEZE §4): ONE
// `if (from < 8)` step of `AppDatabase.onUpgrade`, run inside the outer
// transaction that also holds the frozen v7 chain, so any failure leaves a
// valid v7 file (Р-9, Р-10). The same idempotent step runs again on a v8 file
// of a lower migration level (level.dart).
//
// Pure Dart over [LegacySql] (raw SQL, no drift classes): the drift classes
// describe the final v8 shapes; the migration owns its DDL (ddl.dart), and
// test/core/db/migration_v8 proves the migrated schema equals onCreate
// (§6.2). It is the only writer of the file besides the posting engine,
// sync apply, restore and OrgFactory/DemoSeeder (D-030).
//
// Order (E5_SCHEMA_FREEZE §4): guards -> P2a (verify before) -> P6 scan ->
// M0 -> P6 (NULL) -> M1 -> M2 -> [M3 … step 22, later groups] -> M8 -> M9 ->
// M10 -> M11 -> M12. Leader-only steps (`leaderOnly`) are skipped on a
// connected file (Р-4).
import 'dart:collection';
import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../../app_version.g.dart';
import '../../../ids/conflict_id.dart';

import '../../../registries/conflict_kinds.g.dart';
import '../../../registries/error_codes.g.dart';
import '../../audit_chain.dart' show auditLocalDevice;
import '../../conflict_writer.dart';
import '../../sync_tables.dart';
import '../../tables/common.dart' show sqlNowMs;
import '../legacy_v7/legacy_sql.dart';
import 'checks.dart';
import 'context.dart';
import 'dangling.dart';
import 'ddl.dart';
import 'failure.dart';
import 'inputs.dart';
import 'level.dart';
import 'm3_access.dart';
import 'm4_catalog.dart';
import 'm5_stock.dart';
import 'm6_purchasing.dart';
import 'report.dart';
import 's1_money.dart';
import 's18_audit.dart';
import 'seed_names.dart';

/// State of one run, handed to every step.
final class V8Run {
  V8Run(this.db, this.inputs, this.ctx, this.report, this.fromVersion, this.dangling, this.verifyBefore);

  final LegacySql db;
  final V8MigrationInputs inputs;
  final V8Context ctx;
  final MigrationReport report;

  /// `user_version` before the run (8 = a level re-run).
  final int fromVersion;
  final DanglingScan dangling;

  /// Findings of the classified checks before the steps (P2a).
  final Map<String, List<CheckFinding>> verifyBefore;

  bool get firstMigration => fromVersion < kSchemaV8;

  /// The level this run writes (the test hook `untilLevel` or this build's).
  int get level => inputs.untilLevel ?? kV8MigrationLevel;

  /// M3 moved the users of v7 in this run (`migration.roles_report`, M12).
  bool usersMigrated = false;

  /// Conflicts recorded before step 18 rebuilt `sync_conflicts` (written by
  /// [flushConflicts] in the v8 shape, Р-38).
  final List<({String kind, String entity, String? entityId, String details, String key})> _pending = [];
  bool? _conflictsV8;

  Future<bool> _v8Conflicts() async =>
      _conflictsV8 ??= (await legacyColumnNames(db, 'sync_conflicts')).contains('status');

  /// `device_id` of the rows this device writes (`sync_state.device_id` or
  /// `local`; DB §8.3 step 18).
  String get deviceId => ctx.deviceId ?? auditLocalDevice;

  /// Writes a `migration_v8` conflict once (idempotent over level re-runs);
  /// its `{key}` is `<check>:<device>` (SA ПР-110, Р-38).
  Future<void> conflict(String entity, String entityId, Map<String, Object?> details) =>
      conflictOf(ConflictKinds.migrationV8, entity, entityId, details,
          key: migrationConflictKey(ConflictKinds.migrationV8, entityId, details, deviceId));

  /// Writes a conflict of [kind] once, with the SA ПР-110 id of [key]. Before
  /// step 18 the row waits for the v8 shape of `sync_conflicts`; a run that
  /// stops below level 3 (test hook `untilLevel`) writes the v7 shape.
  Future<void> conflictOf(String kind, String entity, String? entityId, Map<String, Object?> details,
      {required String key}) async {
    final json = _json(details);
    if (await _v8Conflicts()) {
      await writeConflict(db,
          kind: kind, entity: entity, entityId: entityId, key: key, details: json, atSeconds: ctx.nowS,
          deviceId: deviceId);
    } else if (level >= 3) {
      _pending.add((kind: kind, entity: entity, entityId: entityId, details: json, key: key));
    } else {
      await db.exec(
          'INSERT INTO sync_conflicts (kind, entity, entity_id, details, at) SELECT ?, ?, ?, ?, ? '
          'WHERE NOT EXISTS (SELECT 1 FROM sync_conflicts WHERE kind = ? AND entity IS ? AND entity_id IS ? '
          'AND details IS ?)',
          [kind, entity, entityId, json, ctx.nowS, kind, entity, entityId, json]);
    }
    report.conflicts.add(ReportItem(kind, {'entity': entity, 'entity_id': entityId}));
  }

  /// Writes the conflicts recorded before the rebuild of `sync_conflicts`.
  Future<void> flushConflicts() async {
    _conflictsV8 = null;
    if (!await _v8Conflicts()) return;
    for (final p in _pending) {
      await writeConflict(db,
          kind: p.kind, entity: p.entity, entityId: p.entityId, key: p.key, details: p.details,
          atSeconds: ctx.nowS, deviceId: deviceId);
    }
    _pending.clear();
  }
}

/// Migration level of each E5 group's steps and checks (level.dart).
const v8GroupLevels = {'G1b': 1, 'G2a': 2, 'G2b': 3, 'G3': 4, 'G4': 5, 'G5': 6, 'G6': 7};

/// One step of the migration.
final class V8Step {
  const V8Step(this.id, this.group, this.run, {this.leaderOnly = false});

  /// Id of E5_SCHEMA_FREEZE §4 (`M0`, `M2`, `step7` …); the `failAt` hook.
  final String id;

  /// E5 group that owns the step.
  final String group;
  final Future<void> Function(V8Run run) run;

  /// Aggregate step of the leader only (DB §8.4, Р-4).
  final bool leaderOnly;
}

/// The steps of this build, in E5_SCHEMA_FREEZE §4 order.
const v8Steps = <V8Step>[
  V8Step('M0', 'G1b', _m0),
  V8Step('P6', 'G1b', _p6),
  V8Step('M1', 'G1b', _m1),
  V8Step('M2', 'G1b', _m2),
  V8Step('M3', 'G2a', m3Access),
  V8Step('M4', 'G3', m4Catalog),
  V8Step('M5', 'G4', m5Stock),
  V8Step('M6', 'G5', m6Purchasing),
  // part 2 (DB §8.2): money and shifts (E5 G6)
  V8Step('step1', 'G6', step1Currencies),
  V8Step('step2', 'G6', step2GlAccounts),
  V8Step('step3', 'G6', step3FinanceAccounts),
  V8Step('step4', 'G6', step4PaymentMethods),
  V8Step('step5', 'G6', step5Shifts),
  V8Step('step7', 'G6', step7CashMovements),
  V8Step('step12', 'G6', step12SupplierPayments),
  // step 18 stands after steps 1-17 of E5_SCHEMA_FREEZE §4 (the groups G3-G8
  // insert theirs before it)
  V8Step('step18', 'G2b', step18AuditConflicts),
  V8Step('step20', 'G6', step20CashOpCounter),
  V8Step('M8', 'G1b', _m8),
  V8Step('M9', 'G1b', _m9),
  V8Step('step23', 'G3', step23CatalogFts),
  V8Step('M10', 'G1b', _m10),
  V8Step('M11', 'G1b', _m11),
  V8Step('M12', 'G1b', _m12),
];

/// Runs the v8 step on [db] (inside the caller's transaction, triggers and
/// foreign keys off). Throws [MigrationFailure]; the caller rolls back.
Future<MigrationReport> runV8Migration(LegacySql db, V8MigrationInputs inputs, {required int fromVersion}) async {
  final fk = await db.select('PRAGMA foreign_keys');
  if ((fk.first.values.first as num?)?.toInt() != 0) {
    throw MigrationFailure(ErrorCodes.migrationFkEnabled, const {'step': 'guard'});
  }
  final fromLevel = fromVersion >= kSchemaV8 ? await readV8Level(db) : null;
  final report = MigrationReport(
      fromVersion: fromVersion, fromLevel: fromLevel, toLevel: kV8MigrationLevel, rehearsal: inputs.rehearsal);
  try {
    var sw = Stopwatch()..start();
    final ctx = await V8Context.resolve(db, inputs, report);
    final pending = await db.select('SELECT COUNT(*) AS n FROM sync_outbox WHERE synced_at IS NULL');
    report.counts['unsent_changes'] = (pending.first['n'] as num).toInt();

    report.steps.add(StepTiming('P5', sw.elapsed));
    // P6 scan (read only), then P2a: the classified checks before any step
    // (DB §8.1 п. 5).
    sw = Stopwatch()..start();
    final dangling = await scanDangling(db);
    report.steps.add(StepTiming('P6scan', sw.elapsed));
    sw = Stopwatch()..start();
    final before = <String, List<CheckFinding>>{};
    final scope = CheckScope(db, ctx, dangling);
    for (final c in v8Checks.where((c) => c.cls == CheckClass.classified)) {
      before[c.id] = await c.run(scope);
    }
    report.steps.add(StepTiming('P2a', sw.elapsed));
    if (fromVersion < kSchemaV8) {
      for (final f in before.values.expand((x) => x)) {
        report.v7Discrepancies.add(ReportItem('v7_mismatch', f.toJson()));
      }
    }
    // P6: a required reference to a missing row stops the migration here,
    // before anything is written (Р-29).
    for (final d in dangling.required) {
      report.danglingRequired.add(ReportItem('dangling_required', d.toJson()));
    }
    if (dangling.required.isNotEmpty) {
      throw MigrationFailure(ErrorCodes.migrationDanglingRequired, {
        'step': 'P6',
        'rows': dangling.required.length,
        for (final (i, d) in dangling.required.take(20).indexed) 'row$i': '${d.fk.name} ${d.rowId} -> ${d.fk.parent}',
      });
    }

    final run = V8Run(db, inputs, ctx, report, fromVersion, dangling, before);
    for (final step in v8Steps) {
      if ((v8GroupLevels[step.group] ?? kV8MigrationLevel) > (inputs.untilLevel ?? kV8MigrationLevel)) continue;
      if (step.leaderOnly && !ctx.leader) {
        report.steps.add(StepTiming(step.id, Duration.zero, skipped: true));
        continue;
      }
      final sw = Stopwatch()..start();
      try {
        await step.run(run);
        await inputs.afterStep[step.id]?.call(db);
      } on MigrationFailure {
        rethrow;
      } catch (e) {
        throw MigrationFailure(ErrorCodes.migrationFailed, {'step': step.id, 'error': e.runtimeType.toString()}, e);
      }
      if (step.id != 'M12') report.steps.add(StepTiming(step.id, sw.elapsed));
      if (inputs.failAt == step.id) {
        throw MigrationFailure(ErrorCodes.migrationFailed, {'step': step.id, 'error': 'failAt (test)'});
      }
    }
  } on MigrationFailure catch (f) {
    report
      ..failureCode = f.code
      ..failureDetails = f.details;
    inputs.onReport?.call(report);
    rethrow;
  }
  inputs.onReport?.call(report);
  return report;
}

/// Canonical JSON (sorted keys): equal details give equal text.
String _json(Map<String, Object?> m) => jsonEncode(SplayTreeMap<String, Object?>.of(m));

// ------------------------------------------------------------------ M0

/// A temporary snapshot of v7 data (DB §4.4 M0). Taken only while the
/// columns it reads exist (a level re-run after a rebuild skips it).
final class M0Snapshot {
  const M0Snapshot(this.name, this.columns, this.select);

  final String name;
  final Map<String, List<String>> columns;
  final String select;
}

/// Snapshots of this build (the groups add theirs: `_v7_products`,
/// `_v7_users`, `_v7_stats` …).
const v8Snapshots = <M0Snapshot>[
  M0Snapshot('_v7_settings', {
    'settings': ['key', 'value']
  }, 'SELECT key, value FROM settings'),
  M0Snapshot('_v8_pending', {
    'sync_outbox': ['entity', 'entity_id', 'op', 'at', 'synced_at']
  }, "SELECT entity, entity_id, MAX(CASE WHEN op = 'upsert' THEN at END) AS upsert_at "
      'FROM sync_outbox WHERE synced_at IS NULL GROUP BY entity, entity_id'),
  m3UsersSnapshot,
  m4ProductsSnapshot,
  m5StatsSnapshot,
  m5MovIdsSnapshot,
  m5WarrantySnapshot,
  m6StatsSnapshot,
  m6SuppliersSnapshot,
  m6ReceiptItemsSnapshot,
  s5ShiftsSnapshot,
  s18AuditSnapshot,
  s18ConflictsSnapshot,
];

/// Temporary tables the steps create besides the snapshots (dropped in M12).
const v8TempTables = <String>[
  '_v8_price_from', m4ProductsTable, m5ProductsTable, m5AddedTable, '_v8_opening', m6LinesTable, s5ShiftRegisterTable, //
];

/// Temporary indexes on v7 columns for the heavy steps (dropped in M12).
const v8TempIndexes = <(String name, String table, String sql)>[];

/// Rows recorded in `v8_legacy_rows` on the first migration (Р-27): table
/// and condition; the groups of the tables add them (G6-G7b).
const v8LegacyRowSources = <(String table, String where)>[];

Future<bool> _hasColumns(LegacySql db, Map<String, List<String>> columns) async {
  for (final e in columns.entries) {
    final have = await legacyColumnNames(db, e.key);
    if (!e.value.every(have.contains)) return false;
  }
  return true;
}

Future<void> _m0(V8Run run) async {
  final db = run.db;
  await db.exec('INSERT OR IGNORE INTO sync_flags (id, applying) VALUES (1, 0)');
  await db.exec('UPDATE sync_flags SET applying = 1 WHERE id = 1');
  for (final s in v8Snapshots) {
    await db.exec('DROP TABLE IF EXISTS temp.${s.name}');
    if (await _hasColumns(db, s.columns)) await db.exec('CREATE TEMP TABLE ${s.name} AS ${s.select}');
  }
  for (final (name, table, sql) in v8TempIndexes) {
    if ((await legacyColumnNames(db, table)).isNotEmpty) {
      await db.exec('DROP INDEX IF EXISTS $name');
      await db.exec(sql);
    }
  }
  await db.exec(v8LegacyRowsDdl);
  if (run.firstMigration) {
    for (final (table, where) in v8LegacyRowSources) {
      await db.exec("INSERT OR IGNORE INTO v8_legacy_rows (table_name, row_id) SELECT '$table', id FROM $table WHERE $where");
    }
  }
}

// ------------------------------------------------------------------ P6

Future<void> _p6(V8Run run) async {
  for (final d in run.dangling.nullable) {
    await run.db.exec('UPDATE "${d.fk.table}" SET "${d.fk.column}" = NULL WHERE id = ?', [d.rowId]);
    await run.conflict(d.fk.table, d.rowId,
        {'reason': 'dangling_reference', 'column': d.fk.column, 'parent': d.fk.parent, 'value': d.value});
    run.report.danglingNullified.add(ReportItem('dangling_nullified', d.toJson()));
  }
  for (final d in run.dangling.kept) {
    await run.conflict(d.fk.table, d.rowId, {
      'reason': 'dangling_kept',
      'column': d.fk.column,
      'parent': d.fk.parent,
      'value': d.value,
      'step': keptDanglingReferences[d.fk.name],
    });
    run.report.reconciliation.add(ReportItem('dangling_kept', d.toJson()));
  }
}

// ------------------------------------------------------------------ M1

Future<void> _m1(V8Run run) async {
  final db = run.db;
  // the DDL of each level (a run of a lower level, test hook `untilLevel`,
  // leaves the file as the build of that level did)
  final catalog = run.level >= 4;
  final stock = run.level >= 5;
  final purchasing = run.level >= 6;
  final money = run.level >= 7;
  for (final sql in [
    ...v8NewTables.values,
    if (catalog) ...v8CatalogTables.values,
    if (stock) ...v8StockTables.values,
    if (purchasing) ...v8PurchasingTables.values,
    if (money) ...v8FinanceTables.values,
  ]) {
    await db.exec(sql);
  }
  for (final e in [
    ...v8AddedColumns.entries,
    if (catalog) ...v8CatalogAddedColumns.entries,
    if (purchasing) ...v8PurchasingAddedColumns.entries,
    if (money) ...v8MoneyAddedColumns.entries,
  ]) {
    final have = await legacyColumnNames(db, e.key);
    for (final c in e.value.entries) {
      if (!have.contains(c.key)) await db.exec('ALTER TABLE "${e.key}" ADD COLUMN "${c.key}" ${c.value}');
    }
  }
  for (final sql in [
    ...v8Indexes,
    if (catalog) ...v8CatalogIndexes,
    if (stock) ...v8StockIndexes,
    if (purchasing) ...v8PurchasingIndexes,
    if (money) ...v8FinanceIndexes,
  ]) {
    await db.exec(sql);
  }
}

// ------------------------------------------------------------------ M2

/// Taxpayer number of v7 (`store_tax_id`) when it is 9-14 digits.
final _tin = RegExp(r'^\d{9,14}$');

Future<void> _m2(V8Run run) async {
  final db = run.db;
  final c = run.ctx;
  final names = seedNamesFor(c.locale);
  Future<String?> setting(String key) async {
    final r = await db.select('SELECT value FROM settings WHERE key = ?', [key]);
    final v = r.isEmpty ? null : '${r.first['value']}'.trim();
    return v == null || v.isEmpty ? null : v;
  }

  final storeName = await setting('store_name');
  final phone = await setting('store_phone');
  final address = await setting('store_address');
  final rawTin = await setting('store_tax_id');
  final vat = double.tryParse((await setting('default_vat_percent') ?? '').replaceAll(',', '.')) ?? 0;
  String? tin;
  if (rawTin != null) {
    final digits = rawTin.replaceAll(RegExp(r'\s'), '');
    if (_tin.hasMatch(digits)) {
      tin = digits;
    } else {
      run.report.warnings.add(const ReportItem('tin_invalid'));
    }
  }
  final regime = run.inputs.decisions.taxRegime ?? (vat > 0 ? 'vat_general' : 'turnover_tax');
  final ts = c.seedTs;

  await db.exec(
      'INSERT OR IGNORE INTO organizations (id, created_at, updated_at, name, country_code, base_currency_code, '
      'business_profile, default_locale, timezone, environment, is_demo, phone, primary_owner_user_id, pin_key_epoch) '
      "VALUES (?, ?, ?, ?, ?, ?, 'general', ?, ?, ?, ?, ?, ?, 1)",
      [
        c.org, ts, ts, storeName ?? seedOrgName, c.country, c.currency, c.locale, c.timezone, c.env, //
        // the primary owner is set by M3 from `user_roles` (E5 G2a)
        c.isDemo ? 1 : 0, phone, null,
      ]);
  await db.exec(
      'INSERT OR IGNORE INTO legal_entities (id, created_at, updated_at, name, kind, tin, tax_regime, '
      'turnover_tax_percent, turnover_tax_base, tax_period, vat_payer, is_default, is_active) '
      "VALUES (?, ?, ?, ?, 'llc', ?, ?, ?, 'net_revenue', 'month', ?, 1, 1)",
      [c.legalEntity, ts, ts, storeName ?? seedOrgName, tin, regime, regime == 'turnover_tax' ? 4.0 : null, vat > 0 ? 1 : 0]);
  await db.exec(
      'INSERT OR IGNORE INTO branches (id, created_at, updated_at, legal_entity_id, name, code, kind, receipt_name, '
      "address, phone, timezone, default_warehouse_id, sort_order, is_active) VALUES (?, ?, ?, ?, ?, 'MAIN', 'store', "
      '?, ?, ?, ?, ?, 0, 1)',
      [c.branch, ts, ts, c.legalEntity, names.branch, storeName, address, phone, c.timezone, c.wh]);
  await db.exec(
      'INSERT OR IGNORE INTO warehouses (id, created_at, updated_at, branch_id, code, name, type, is_sellable, '
      "sort_order, is_active) VALUES (?, ?, ?, ?, 'MAIN', ?, 'sales_floor', 1, 0, 1)",
      [c.wh, ts, ts, c.branch, names.salesFloor]);
  await db.exec(
      'INSERT OR IGNORE INTO warehouses (id, created_at, updated_at, branch_id, code, name, type, is_sellable, '
      "sort_order, is_active) VALUES (?, ?, ?, NULL, 'TRANSIT', ?, 'transit', 0, 1, 1)",
      [c.transit, ts, ts, names.transit]);

  // Registers: the main branch and its sales floor; a default register when
  // the file has none (the v7 setup wizard creates none, DB §4.2).
  await db.exec('UPDATE registers SET branch_id = ?, warehouse_id = ? WHERE branch_id IS NULL', [c.branch, c.wh]);
  await db.exec(
      'UPDATE registers SET warehouse_id = ? WHERE warehouse_id IS NULL AND branch_id = ?', [c.wh, c.branch]);
  await db.exec(
      "INSERT INTO registers (id, created_at, updated_at, name, is_active, branch_id, warehouse_id, fiscal_mode) "
      "SELECT ?, ?, ?, ?, 1, ?, ?, 'none' WHERE NOT EXISTS (SELECT 1 FROM registers)",
      [c.defaultRegister, ts, ts, names.register, c.branch, c.wh]);
  final code = c.deviceCode;
  if (c.thisRegister != null && code != null && RegExp(r'^[A-Z]{1,3}$').hasMatch(code)) {
    await db.exec(
        'UPDATE registers SET code = ? WHERE id = ? AND code IS NULL '
        'AND NOT EXISTS (SELECT 1 FROM registers WHERE code = ?)',
        [code, c.thisRegister, code]);
  }

  // This device (its own row, real time: Р-28).
  if (c.deviceId != null && code != null) {
    await db.exec(
        'INSERT OR IGNORE INTO devices (id, created_at, updated_at, code, name, kind, platform, register_id, branch_id, '
        "status, app_version, schema_version, bound_at, wipe_on_revoke) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, 8, ?, 0)",
        [
          c.deviceId, c.nowS, c.nowS, code, run.inputs.deviceName, //
          c.thisRegister == null ? 'backoffice' : 'pos', _platform(run.inputs.platform), c.thisRegister, c.branch,
          run.inputs.appVersion, c.nowS,
        ]);
  }
  // A register v7 let several devices pick (SharedPreferences, no check):
  // information conflict, resolved by sync (DB §3.1.6).
  if (c.thisRegister != null && code != null) {
    final others = await db.select(
        'SELECT DISTINCT device_code AS d FROM shifts WHERE register_id = ? AND device_code IS NOT NULL '
        'AND device_code <> ? ORDER BY device_code',
        [c.thisRegister, code]);
    if (others.isNotEmpty) {
      await run.conflictOf(ConflictKinds.deviceRegisterShared, 'registers', c.thisRegister,
          {'device_codes': [for (final r in others) '${r['d']}']},
          key: conflictKey(ConflictKinds.deviceRegisterShared, row: c.thisRegister));
    }
  }

  // Device-local keys -> device_settings (DB §3.1.7, §4.4 M2).
  final where = [
    "key IN (${v7LocalSettingKeys.map((k) => "'$k'").join(', ')})",
    for (final p in localSettingPrefixes) "substr(key, 1, ${p.length}) = '$p'",
  ].join(' OR ');
  await db.exec('INSERT OR REPLACE INTO device_settings (key, value, updated_at) '
      'SELECT key, value, ${c.nowS} FROM settings WHERE $where');
  await db.exec("INSERT OR REPLACE INTO device_settings (key, value, updated_at) VALUES ('org_id', ?, ?)", [c.org, c.nowS]);
  if (c.thisRegister != null) {
    await db.exec("INSERT OR REPLACE INTO device_settings (key, value, updated_at) VALUES ('register_id', ?, ?)",
        [c.thisRegister, c.nowS]);
  }
  await db.exec('DELETE FROM settings WHERE $where');
  // The store_*, currency_* and demo_mode keys leave `settings` after step 1
  // (currencies, E5 G6: s1_money.dart).

  final b = run.inputs.preV8Backup;
  if (b != null && !c.rehearsal) {
    await db.exec(
        'INSERT OR IGNORE INTO backups (id, kind, path, size_bytes, sha256, schema_version, app_version, created_at) '
        "VALUES (?, 'pre_migration', ?, ?, ?, ?, ?, ?)",
        [
          uuid5ForPath(b.path), b.path, b.sizeBytes, b.sha256, run.fromVersion, run.inputs.appVersion, //
          b.createdAt.millisecondsSinceEpoch ~/ 1000,
        ]);
  }
}

String _platform(String? p) => const {'windows', 'android', 'ios', 'macos', 'linux'}.contains(p) ? p! : 'windows';

/// Id of the `backups` row of a copy (one row per file path).
String uuid5ForPath(String path) => const Uuid().v5(Namespace.url.value, 'dreampos-backup:$path');

// ------------------------------------------------------------------ M8

/// v7 indexes v8 replaces (DB §4.4 M8) with the migration level that drops
/// them; the groups that change the tables add them (`ix_stock_mov_type` …).
/// E5 G3: the barcode and SKU live in `barcodes` / `product_variants`
/// (their indexes come with the tables in M1). E5 G4: `ix_stock_mov_type`
/// and `ix_stock_mov_product` go with the v7 table in the rebuild of M5,
/// which creates the v8 indexes (`ix_stock_mov_type` by `effect_date`).
const v8DroppedIndexes = <(String name, int level)>[('ux_products_barcode', 4), ('ix_products_sku', 4)];

/// Numbered tables whose `ix_<t>_code_number` becomes the unique
/// `ux_<t>_number` when the file has no duplicate numbers (DB §4.4 M8), with
/// the migration level that converts them; the groups of the tables add
/// them (E5 G5: receipts, orders, counts).
const v8UniqueNumberTables = <(String table, int level)>[
  ('goods_receipts', 6),
  ('purchase_orders', 6),
  ('inventory_counts', 6),
];

Future<void> _m8(V8Run run) async {
  final db = run.db;
  for (final (name, level) in v8DroppedIndexes) {
    if (run.level >= level) await db.exec('DROP INDEX IF EXISTS $name');
  }
  for (final (t, level) in v8UniqueNumberTables) {
    if (run.level < level) continue;
    final dup = await db.select(
        "SELECT ifnull(device_code, '') AS c, number AS n FROM $t GROUP BY ifnull(device_code, ''), number "
        'HAVING COUNT(*) > 1 LIMIT 1');
    if (dup.isEmpty) {
      await db.exec('DROP INDEX IF EXISTS ix_${t}_code_number');
      await db.exec("CREATE UNIQUE INDEX IF NOT EXISTS ux_${t}_number ON $t(ifnull(device_code, ''), number)");
    } else {
      // the plain index stays (a rebuild of the table dropped it: again)
      await db.exec("CREATE INDEX IF NOT EXISTS ix_${t}_code_number ON $t(ifnull(device_code, ''), number)");
      final code = '${dup.first['c']}', number = '${dup.first['n']}';
      await run.conflictOf(ConflictKinds.uniqueNumber, t, null, {'device_code': code, 'number': dup.first['n']},
          key: conflictKey(ConflictKinds.uniqueNumber, row: '$code:$number'));
    }
  }
}

// ------------------------------------------------------------------ M9

/// The change-capture triggers of the v8 lists (DB §4.4 M9, §4.7 п. 3).
Future<void> installV8SyncTriggers(LegacySql db) async {
  await db.exec('INSERT OR IGNORE INTO sync_flags (id, applying) VALUES (1, 0)');
  // tables of a later level do not exist in a run of a lower level (test
  // hook `untilLevel`): no triggers for them
  final existing = {
    for (final r in await db.select("SELECT name FROM sqlite_master WHERE type = 'table'")) r['name']! as String,
  };
  final columns = <String, List<String>>{
    for (final t in syncedTables)
      if (statColumns.containsKey(t) && existing.contains(t)) t: [...await legacyColumnNames(db, t)],
  };
  // `audit_log` / `sync_conflicts` are synced in their v8 shape only (a run
  // that stops below level 3 keeps the v7 shapes, E5 G2b)
  final auditV8 = (await legacyColumnNames(db, 'audit_log')).contains('chain_seq');
  final skip = {
    for (final t in syncedTables)
      if (!existing.contains(t)) t,
    if (!auditV8) 'audit_log',
    if (!(await legacyColumnNames(db, 'sync_conflicts')).contains('status')) 'sync_conflicts',
  };
  for (final sql in syncTriggerStatements(columns, skip: skip)) {
    await db.exec(sql);
  }
  if (auditV8) {
    for (final sql in auditImmutabilityStatements()) {
      await db.exec(sql);
    }
  }
}

Future<void> _m9(V8Run run) => installV8SyncTriggers(run.db);

// ------------------------------------------------------------------ M10

/// Cache recomputations of the migration (DB §4.4 M10); the groups register
/// theirs (stock balances, supplier balances …). None at level 1: the v7
/// caches are kept as they are (a v7 discrepancy is reported, not fixed).
const v8Recompute = <(int level, Future<void> Function(V8Run run))>[
  (4, m4RecomputePrices),
  // the balances of the money accounts from their movements (E5 G6)
  (7, recomputeFinanceBalances),
];

Future<void> _m10(V8Run run) async {
  for (final (level, r) in v8Recompute) {
    if (run.level >= level) await r(run);
  }
  final scope = CheckScope(run.db, run.ctx, run.dangling);
  for (final check in v8Checks) {
    if (check.minLevel > (run.inputs.untilLevel ?? kV8MigrationLevel)) continue;
    if (check.nonLeaderExempt && !run.ctx.leader) {
      run.report.exemptChecks.add(check.id);
      continue;
    }
    final found = await check.run(scope);
    final fatal = <CheckFinding>[];
    if (check.cls == CheckClass.conflict) {
      // a finding is a conflict of its kind and a report line (DB §8.5 V9)
      for (final f in found) {
        await run.conflictOf(check.conflictKind!, f.entity, f.entityId, {'check': f.check, ...f.data},
            key: conflictKey(check.conflictKind!, row: f.entityId));
        run.report.reconciliation.add(ReportItem(check.conflictKind!, f.toJson()));
      }
      continue;
    }
    if (check.cls == CheckClass.fatal) {
      fatal.addAll(found);
    } else {
      final inherited = {for (final f in run.verifyBefore[check.id] ?? const <CheckFinding>[]) f.key};
      for (final f in found) {
        if (inherited.contains(f.key)) {
          await run.conflict(f.entity, f.entityId, {'reason': 'inherited_v7', 'check': f.check, ...f.data});
          run.report.reconciliation.add(ReportItem('inherited_v7', f.toJson()));
        } else {
          fatal.add(f);
        }
      }
    }
    if (fatal.isNotEmpty) {
      throw MigrationFailure(ErrorCodes.migrationCheckFailed, {
        'step': 'M10',
        'check': check.id,
        'findings': fatal.length,
        for (final (i, f) in fatal.take(20).indexed) 'finding$i': '${f.entity} ${f.entityId} ${f.data}',
      });
    }
  }
}

// ------------------------------------------------------------------ M11

/// Organization rows that carry the v7 settings keys (DB §4.4 M11 (2)).
const _settingsSources = <String, List<String>>{
  'organizations': ['store_name', 'store_phone', 'currency_code', 'demo_mode'],
  'branches': ['store_name', 'store_address', 'store_phone'],
  'legal_entities': ['store_name', 'store_tax_id', 'default_vat_percent'],
};

Future<void> _m11(V8Run run) async {
  final db = run.db;
  final c = run.ctx;
  final out = <(String, String)>[];
  // (1) this device's own rows.
  if (c.deviceId != null && c.deviceCode != null) out.add(('devices', c.deviceId!));
  if (c.thisRegister != null) out.add(('registers', c.thisRegister!));
  // (2) rows derived from unsent v7 changes.
  final pending = await db.select("SELECT 1 FROM sqlite_temp_master WHERE type = 'table' AND name = '_v8_pending'");
  if (pending.isNotEmpty) {
    for (final e in _settingsSources.entries) {
      final keys = e.value.map((k) => "'$k'").join(', ');
      final hit = await db.select("SELECT 1 FROM _v8_pending WHERE entity = 'settings' AND entity_id IN ($keys) LIMIT 1");
      if (hit.isEmpty) continue;
      out.add((e.key, switch (e.key) { 'organizations' => c.org, 'branches' => c.branch, _ => c.legalEntity }));
    }
  }
  // users with unsent edits: role, PIN and limit rows + tombstones (G2a).
  if (run.level >= 2) out.addAll(await m11AccessRows(run));
  // products with unsent edits: variant, barcode, prices, supplier (G3)
  if (run.level >= 4) out.addAll(await m11CatalogRows(run));
  // counts, orders, receipts, payments with unsent edits (G5)
  if (run.level >= 6) out.addAll(await m11PurchasingRows(run));
  // money rows of unsent cash operations and supplier payments; the base
  // currency of an unsent currency edit (G6)
  if (run.level >= 7) out.addAll(await m11MoneyRows(run));
  for (final (entity, id) in out) {
    // once: a re-run of the level finds the row still unsent
    await db.exec(
        "INSERT INTO sync_outbox (entity, entity_id, op, at) SELECT ?, ?, 'upsert', $sqlNowMs WHERE NOT EXISTS "
        '(SELECT 1 FROM sync_outbox WHERE entity = ? AND entity_id = ? AND synced_at IS NULL)',
        [entity, id, entity, id]);
  }
  run.report.counts['outbox_added'] = out.length;
}

// ------------------------------------------------------------------ M12

Future<void> _m12(V8Run run) async {
  final db = run.db;
  final c = run.ctx;
  for (final s in v8Snapshots) {
    await db.exec('DROP TABLE IF EXISTS temp.${s.name}');
  }
  for (final t in v8TempTables) {
    await db.exec('DROP TABLE IF EXISTS temp.$t');
  }
  for (final (name, _, _) in v8TempIndexes) {
    await db.exec('DROP INDEX IF EXISTS $name');
  }
  // the audit rows of this run (Р-32), still under `applying`: what the
  // outbox gets is M11's decision (they go up with the full upload of E6)
  if (run.level >= 3) await m12AuditRows(run, appVersion: run.inputs.appVersion ?? kAppVersion);
  await db.exec('UPDATE sync_flags SET applying = 0 WHERE id = 1');
  if (c.connected) {
    await db.exec('INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)',
        [V8StateKeys.epoch, V8StateKeys.epochPending]);
  }
  final steps = v8Steps.length;
  await db.exec(
      'INSERT INTO import_jobs (id, direction, kind, source, options_json, status, rows_total, rows_ok, rows_failed, '
      "errors_json, created_at, started_at, finished_at) VALUES (?, 'internal', 'migration_report', 'app', ?, "
      "'completed', ?, ?, 0, ?, ?, ?, ?)",
      [const Uuid().v7(), _json(run.report.decisions), steps, steps, run.report.encode(), c.nowS, c.nowS, c.nowS]);
  await writeV8Level(db, level: run.inputs.untilLevel ?? kV8MigrationLevel);
  await db.exec('PRAGMA user_version = $kSchemaV8');
}
