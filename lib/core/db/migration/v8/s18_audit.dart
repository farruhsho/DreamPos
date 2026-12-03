// Migration step 18 «Аудит и конфликты» (DB §8.3 step 18, §5.10.1, §5.10.7;
// E5_SCHEMA_FREEZE §2.2, §2.12, Р-15, Р-30, Р-32, Р-38; SA ПР-110, ПР-126;
// E5 G2b) and the subscription rows of the organization (DB §5.11; SUB §1.9,
// ПР-СУБ-14; Р-6):
//
//  * ONE rebuild of `audit_log` in its final shape, skipped when `seq` is
//    already gone (a level re-run): every v7 row keeps its order, action,
//    user, entity and text; id `UUIDv5('audit_legacy:{device_id}:{seq}')`,
//    `legacy_seq = seq`, `device_id` = `sync_state.device_id` or `local`,
//    severity from the v7 journal's highlight rule, partition by the action
//    (`org` or the main branch), the hash chain started anew per
//    (device, partition) in `seq` order (Р-30);
//  * ONE rebuild of `sync_conflicts` (TEXT id `UUIDv5('conflict_legacy:
//    {device_id}:{id}')`, `resolved` -> `status`); the `migration_v8` and
//    `device_register_shared` rows a build of an earlier migration level
//    wrote get their SA ПР-110 ids;
//  * the conflicts the steps before it recorded (P6, M2, M3) are written in
//    the v8 shape with their SA ПР-110 ids (Р-38);
//  * the local `comp` license (Р-6) and the measured usage.
// The audit rows of the migration itself are written by M12 ([m12AuditRows],
// Р-32).
import 'dart:convert';

import '../../../ids/conflict_id.dart';
import '../../../registries/audit_codes.g.dart';
import '../../../registries/conflict_kinds.g.dart';
import '../../audit_chain.dart';
import '../legacy_v7/legacy_sql.dart';
import 'ddl.dart';
import 'migration_v8.dart';

/// `_v7_audit` (M0): the order and actions of the v7 journal.
const s18AuditSnapshot = M0Snapshot('_v7_audit', {
  'audit_log': ['seq', 'action'],
}, 'SELECT seq, action FROM audit_log');

/// `_v7_conflicts` (M0): the v7 conflicts and their state.
const s18ConflictsSnapshot = M0Snapshot('_v7_conflicts', {
  'sync_conflicts': ['id', 'kind', 'resolved'],
}, 'SELECT id, kind, resolved FROM sync_conflicts');

/// The actions the v7 journal highlighted (`auditIsWarning`,
/// lib/modules/m16_staff/domain/staff_logic.dart, frozen at v7): severity
/// `warning` of the migrated rows, `info` for the others (DB §5.10.1).
const v7WarningAuditActions = <String>{
  AuditCodes.authFail,
  AuditCodes.saleVoid,
  LegacyAuditCodes.discountOverride,
  LegacyAuditCodes.discountApprove,
  AuditCodes.authApproveFail,
  AuditCodes.userRole,
  AuditCodes.userDeactivate,
  AuditCodes.timeEdit,
  AuditCodes.timeDelete,
  AuditCodes.stockAdjust,
  AuditCodes.stockWriteoff,
  AuditCodes.posPriceEdit,
  AuditCodes.productBulkPrice,
  AuditCodes.backupRestoreApplied,
};

/// `local_trial` license «without end» (Р-6): 9999-12-31T23:59:59Z.
const kLicenseNoEnd = 253402300799;

/// Conflict kinds that only the migration writes: rows of an earlier level
/// keep their SA ПР-110 id through the rebuild.
const _migrationKinds = {ConflictKinds.migrationV8, ConflictKinds.deviceRegisterShared};

/// `{key}` of a conflict the migration writes (SA ПР-110, registry rule):
/// `migration_v8` -> `<check>:<device>` (the check, or the reason of the
/// step); `device_register_shared` -> the register.
String migrationConflictKey(String kind, String? entityId, Map<String, Object?> details, String deviceId) =>
    kind == ConflictKinds.migrationV8
    ? conflictKey(kind, check: '${details['check'] ?? details['reason'] ?? 'migration'}', deviceId: deviceId)
    : conflictKey(kind, row: entityId ?? '');

Future<void> step18AuditConflicts(V8Run run) async {
  final db = run.db;
  final c = run.ctx;
  final dev = c.deviceId ?? auditLocalDevice;

  // ---------------------------------------------------------------- audit_log
  if ((await legacyColumnNames(db, 'audit_log')).contains('seq')) {
    await db.exec('DROP TABLE IF EXISTS audit_log_v8');
    await db.exec(v8AuditLogDdl);
    final chains = <String, (int, String)>{};
    var after = -1;
    const page = 300;
    while (true) {
      final rows = await db.select(
        'SELECT seq, at, user_id, action, entity, entity_id, details FROM audit_log WHERE seq > ? ORDER BY seq LIMIT ?',
        [after, page],
      );
      if (rows.isEmpty) break;
      final values = <Object?>[];
      for (final r in rows) {
        final seq = (r['seq']! as num).toInt();
        final action = '${r['action']}';
        final branch = auditActionOfBranch(action) ? c.branch : null;
        final chainKey = '$dev|${branch ?? ''}';
        final prev = chains[chainKey];
        final row = <String, Object?>{
          'id': legacyAuditId(dev, seq),
          'at': r['at'],
          'branch_id': branch,
          'register_id': null,
          'device_id': dev,
          'device_code': c.deviceCode,
          'session_id': null,
          'app_version': auditLegacyAppVersion,
          'user_id': r['user_id'],
          'actor_type': r['user_id'] == null ? 'system' : 'user',
          'on_behalf_of': null,
          'support_session_id': null,
          'approved_by': null,
          'approval_request_id': null,
          'action': action,
          'severity': v7WarningAuditActions.contains(action) ? 'warning' : 'info',
          'entity': r['entity'],
          'entity_id': r['entity_id'],
          'doc_number': null,
          'reason': null,
          'amount_base': null,
          'details': r['details'],
          'data_json': null,
          'legacy_seq': seq,
          'chain_seq': prev == null ? 1 : prev.$1 + 1,
          'prev_hash': prev?.$2,
        };
        final hash = auditHash(row);
        row['hash'] = hash;
        row['created_at'] = r['at'];
        row['updated_at'] = r['at'];
        row['deleted_at'] = null;
        chains[chainKey] = (row['chain_seq']! as int, hash);
        for (final col in auditColumns) {
          values.add(row[col]);
        }
        after = seq;
      }
      final one = '(${List.filled(auditColumns.length, '?').join(', ')})';
      await db.exec(
        'INSERT INTO audit_log_v8 (${auditColumns.map((x) => '"$x"').join(', ')}) VALUES '
        '${List.filled(rows.length, one).join(', ')}',
        values,
      );
      if (rows.length < page) break;
    }
    await db.exec('DROP TABLE audit_log');
    await db.exec('ALTER TABLE audit_log_v8 RENAME TO audit_log');
  }
  for (final sql in v8AuditLogIndexes) {
    await db.exec(sql);
  }

  // ---------------------------------------------------------- sync_conflicts
  if ((await legacyColumnNames(db, 'sync_conflicts')).contains('resolved')) {
    await db.exec('DROP TABLE IF EXISTS sync_conflicts_v8');
    await db.exec(v8SyncConflictsDdl);
    for (final r in await db.select('SELECT * FROM sync_conflicts ORDER BY id')) {
      final kind = '${r['kind']}';
      final entityId = r['entity_id'] as String?;
      String id;
      if (_migrationKinds.contains(kind)) {
        final d = r['details'] == null ? const <String, Object?>{} : _map(r['details']);
        id = conflictId(kind, r['entity'] as String?, entityId, migrationConflictKey(kind, entityId, d, dev));
      } else {
        id = legacyConflictId(dev, (r['id']! as num).toInt());
      }
      await db.exec(
        'INSERT OR IGNORE INTO sync_conflicts_v8 (id, created_at, updated_at, deleted_at, at, detected_by_device, '
        'kind, entity, entity_id, details, status) VALUES (?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?)',
        [
          id, r['at'], r['at'], r['at'], dev, kind, r['entity'], entityId, r['details'], //
          r['resolved'] == 1 ? 'resolved' : 'open',
        ],
      );
    }
    await db.exec('DROP TABLE sync_conflicts');
    await db.exec('ALTER TABLE sync_conflicts_v8 RENAME TO sync_conflicts');
  }
  for (final sql in v8SyncConflictsIndexes) {
    await db.exec(sql);
  }
  await run.flushConflicts();

  // ------------------------------------------------------------ subscription
  await seedSubscription(db, org: c.org, nowS: c.nowS);
}

Map<String, Object?> _map(Object? json) {
  try {
    final m = jsonDecode('$json');
    return m is Map ? m.cast<String, Object?>() : const {};
  } on FormatException {
    return const {};
  }
}

/// The subscription rows of an organization (DB §5.11; Р-6, OQ-E5-04/05):
/// the local `comp` license «without end» (no restriction, no banner of
/// SYS-27) and the measured usage; `entitlement_holds` / `org_features`
/// stay empty. The migration (step 18) and OrgFactory write the same rows.
/// Idempotent: the license is written once; a counter changes only when its
/// value does.
Future<void> seedSubscription(LegacySql db, {required String org, required int nowS}) async {
  final claims = jsonEncode({'comp_reason': 'v7_pilot', 'plan': 'business', 'status': 'active', 'sub': org});
  await db.exec(
    'INSERT OR IGNORE INTO license_cache (key, org_id, source, signature_valid, claims_json, status, plan_code, '
    'features_json, limits_json, issued_at, valid_until, grace_until, fetched_at, server_time_high_water, rev, '
    "max_rev_seen, status_since, cancel_at_period_end, offline_business_days) VALUES ('current', ?, 'local_trial', "
    "0, ?, 'active', 'business', '{}', '{}', ?, ?, ?, ?, ?, 0, 0, ?, 0, 0)",
    [org, claims, nowS, kLicenseNoEnd, kLicenseNoEnd, nowS, nowS, nowS],
  );
  const metrics = {
    'branches': 'SELECT COUNT(*) FROM branches WHERE deleted_at IS NULL AND is_active = 1',
    'registers': 'SELECT COUNT(*) FROM registers WHERE deleted_at IS NULL AND is_active = 1',
    'users_active': 'SELECT COUNT(*) FROM users WHERE deleted_at IS NULL AND is_active = 1',
    'warehouses': "SELECT COUNT(*) FROM warehouses WHERE deleted_at IS NULL AND is_active = 1 AND type <> 'transit'",
    'skus': 'SELECT COUNT(*) FROM products WHERE deleted_at IS NULL',
    'devices_active': "SELECT COUNT(*) FROM devices WHERE deleted_at IS NULL AND status = 'active'",
  };
  for (final e in metrics.entries) {
    await db.exec(
      'INSERT INTO usage_counters (metric, value, limit_value, over_limit, measured_at, source) '
      "VALUES (?, (${e.value}), NULL, 0, ?, 'local') ON CONFLICT (metric) DO UPDATE SET value = excluded.value, "
      'measured_at = excluded.measured_at, source = excluded.source WHERE value IS NOT excluded.value',
      [e.key, nowS],
    );
  }
}

/// M12 (Р-32): the audit rows of this run in the v8 shape (UUID v7, real
/// time, the chain, no `legacy_seq`): `data.migration_v8` with the summary of
/// the report; `migration.role_unknown` per unknown v7 role and
/// `migration.roles_report` when this run moved the users (UR §10.4 п. 5).
Future<void> m12AuditRows(V8Run run, {required String appVersion}) async {
  final db = run.db;
  final report = run.report;
  final device = await AuditDevice.of(db);
  final at = DateTime.fromMillisecondsSinceEpoch(run.ctx.nowS * 1000, isUtc: true);
  Future<void> write(String action, {String? entity, String? entityId, Map<String, Object?>? data}) => appendAuditRow(
    db,
    newAuditRow(
      action: action,
      device: device,
      appVersion: appVersion,
      at: at,
      entity: entity,
      entityId: entityId,
      data: data,
      actorType: 'system',
    ),
  );

  for (final r in report.roles.where((r) => r.code == 'role_unknown')) {
    await write(
      AuditCodes.migrationRoleUnknown,
      entity: 'users',
      entityId: '${r.data['user_id']}',
      data: {'role': r.data['role'], 'mapped_to': 'cashier'},
    );
  }
  if (run.usersMigrated) {
    await write(
      AuditCodes.migrationRolesReport,
      data: {
        'users_on_templates': report.counts['users_on_templates'] ?? 0,
        'users_on_legacy_roles': report.counts['users_on_legacy_roles'] ?? 0,
        'role_unknown': report.roles.where((r) => r.code == 'role_unknown').length,
        'pin_duplicate': report.roles.where((r) => r.code == 'pin_duplicate').length,
      },
    );
  }
  await write(
    AuditCodes.dataMigrationV8,
    entity: 'import_jobs',
    data: {
      'from_version': report.fromVersion,
      'from_level': report.fromLevel,
      'to_level': run.level,
      'rehearsal': report.rehearsal,
      'counts': report.counts,
      'warnings': report.warnings.length,
      'v7_discrepancies': report.v7Discrepancies.length,
      'reconciliation': report.reconciliation.length,
      'dangling_nullified': report.danglingNullified.length,
      'conflicts': report.conflicts.length,
      'exempt_checks': report.exemptChecks.length,
      'audit_history_uploaded': false,
    },
  );
}

/// Findings of step 18 (M10, fatal): every v7 journal row is in the v8
/// journal with its order and action (`_v7_audit`), every v7 conflict with
/// its state (`_v7_conflicts`), and every hash chain verifies.
Future<List<(String entity, String id, Map<String, Object?> data)>> step18Findings(LegacySql db, String device) async {
  final out = <(String, String, Map<String, Object?>)>[];
  Future<bool> temp(String name) async =>
      (await db.select("SELECT 1 FROM sqlite_temp_master WHERE type = 'table' AND name = ?", [name])).isNotEmpty;
  if (await temp('_v7_audit')) {
    for (final r in await db.select(
      "SELECT s.seq AS seq FROM _v7_audit s LEFT JOIN audit_log a ON a.id = dp_uuid5('audit_legacy:' || ? || ':' "
      '|| s.seq) WHERE a.id IS NULL OR a.legacy_seq IS NOT s.seq OR a.action IS NOT s.action ORDER BY s.seq',
      [device],
    )) {
      out.add(('audit_log', '${r['seq']}', const {'legacy': 'missing_or_different'}));
    }
    final n = await db.select(
      'SELECT (SELECT COUNT(*) FROM _v7_audit) AS v7, '
      '(SELECT COUNT(*) FROM audit_log WHERE legacy_seq IS NOT NULL) AS v8',
    );
    if (n.first['v7'] != n.first['v8']) out.add(('audit_log', '', {'v7': n.first['v7'], 'v8': n.first['v8']}));
    // the order: chain_seq follows seq inside each chain
    final order = await db.select(
      'SELECT a.id AS id FROM audit_log a JOIN audit_log b ON b.device_id = a.device_id '
      "AND ifnull(b.branch_id, '') = ifnull(a.branch_id, '') AND b.chain_seq = a.chain_seq + 1 "
      'WHERE a.legacy_seq IS NOT NULL AND b.legacy_seq IS NOT NULL AND b.legacy_seq <= a.legacy_seq LIMIT 20',
    );
    for (final r in order) {
      out.add(('audit_log', '${r['id']}', const {'order': 'not_seq'}));
    }
  }
  if (await temp('_v7_conflicts')) {
    for (final r in await db.select(
      "SELECT s.id AS id FROM _v7_conflicts s LEFT JOIN sync_conflicts c ON c.id = dp_uuid5('conflict_legacy:' || ? "
      "|| ':' || s.id) WHERE s.kind NOT IN ('${_migrationKinds.join("', '")}') AND (c.id IS NULL "
      "OR c.kind IS NOT s.kind OR c.status IS NOT CASE s.resolved WHEN 1 THEN 'resolved' ELSE 'open' END)",
      [device],
    )) {
      out.add(('sync_conflicts', '${r['id']}', const {'legacy': 'missing_or_different'}));
    }
  }
  for (final f in await verifyAuditChains(db)) {
    out.add(('audit_log', f.rowId, {'chain': f.fault.name, 'device': f.deviceId, 'partition': f.partition}));
  }
  return out;
}
