// The v8 audit journal (DB §5.10.1; SA ПР-126, §6 «Аудит»; E5_SCHEMA_FREEZE
// Р-15, Р-30, Р-32; E5 G2b): the rules shared by the writer
// (`AppDatabase.audit`, the migration's M12 rows), the migration of the v7
// history (step 18), the sync engine (first write wins, `audit_tamper`) and
// the chain verifier.
//
//  * Partition of a row (DB §1.11): `branch_<id>` for the actions of a branch
//    (sales, shifts, cash, stock, sign-in …), `org` for the others; it is
//    stored as `branch_id` (NULL = `org`).
//  * Hash chain per (`device_id`, partition): `chain_seq` 1, 2, …;
//    `prev_hash` = `hash` of the previous link (NULL for the first);
//    `hash` = SHA-256(prev_hash ‖ canonical JSON of the row without `hash`).
//    The canonical JSON is taken over the row with the personal data of
//    [auditPiiActions] removed ([redactAuditPii]): the copy uploaded after the
//    redaction (Р-15, E6) verifies with the same hash.
//  * Raw SQL over [LegacySql] only: the migration and the app share it.
import 'dart:collection';
import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:uuid/uuid.dart';

import '../registries/audit_codes.g.dart';
import 'migration/legacy_v7/legacy_sql.dart';

/// `device_id` of the rows of a device without a cloud identity (DB §8.3
/// step 18: `sync_state.device_id` or `local`).
const auditLocalDevice = 'local';

/// `app_version` of the rows that came from v7 (the v7 file does not say
/// which 1.x build wrote them).
const auditLegacyAppVersion = '1.x';

/// Columns the hash covers, in the stored names: every column but `hash` and
/// the compatibility columns of set S (`created_at` / `updated_at` /
/// `deleted_at` = `at` / `at` / NULL).
const auditHashedColumns = <String>[
  'id', 'at', 'branch_id', 'register_id', 'device_id', 'device_code', 'session_id', 'app_version', 'user_id', //
  'actor_type', 'on_behalf_of', 'support_session_id', 'approved_by', 'approval_request_id', 'action', 'severity',
  'entity', 'entity_id', 'doc_number', 'reason', 'amount_base', 'details', 'data_json', 'legacy_seq', 'chain_seq',
  'prev_hash',
];

/// Every stored column of `audit_log` (insert order).
const auditColumns = <String>[
  ...auditHashedColumns, 'hash', 'created_at', 'updated_at', 'deleted_at', //
];

/// Actions whose `details` / `data_json` carry personal data (names, phones
/// of customers and staff; DB §5.10.1 «Строки v7», UR :2224, Р-15).
const auditPiiActions = <String>{
  AuditCodes.customerCreate,
  AuditCodes.customerDelete,
  AuditCodes.authPinConflict,
  AuditCodes.userCreate,
};

/// The row without the personal data of [auditPiiActions] (`details` and
/// `data_json` emptied); other rows unchanged. Idempotent. The upload of the
/// v7 history (E6) sends this form.
Map<String, Object?> redactAuditPii(Map<String, Object?> row) {
  if (!auditPiiActions.contains(row['action'])) return row;
  return {...row, 'details': null, 'data_json': null};
}

/// Action prefixes of the branch partition; every other action is of `org`.
const auditBranchPrefixes = <String>[
  'auth.', 'approval.', 'batch.', 'cash.', 'device.', 'discount.', 'drawer.', 'fiscal.', 'hardware.', //
  'inventory.', 'marking.', 'order.', 'po.', 'pos.', 'receipt.', 'register.', 'repair.', 'reserve.', 'return.',
  'sale.', 'serial.', 'shift.', 'stock.', 'supplier_return.', 'time.', 'timesheet.', 'transfer.', 'warranty.',
  'writeoff.',
];

/// True when [action] is written to the partition of its branch.
bool auditActionOfBranch(String action) => auditBranchPrefixes.any(action.startsWith);

/// Partition name of a row (`org` or `branch_<id>`).
String auditPartitionOf(String? branchId) => branchId == null ? 'org' : 'branch_$branchId';

Object? _canon(Object? v) => switch (v) {
  DateTime d => d.millisecondsSinceEpoch ~/ 1000,
  bool b => b ? 1 : 0,
  double d when d == d.truncateToDouble() && d.abs() < 1e15 => d.toInt(),
  _ => v,
};

/// Canonical JSON of a row (sorted keys, [auditHashedColumns], personal data
/// of [auditPiiActions] removed).
String auditCanonicalJson(Map<String, Object?> row) {
  final r = redactAuditPii(row);
  final m = SplayTreeMap<String, Object?>();
  for (final c in auditHashedColumns) {
    m[c] = _canon(r[c]);
  }
  return jsonEncode(m);
}

/// `hash` of [row] (its `prev_hash` is part of the row).
String auditHash(Map<String, Object?> row) =>
    sha256.convert(utf8.encode('${row['prev_hash'] ?? ''}${auditCanonicalJson(row)}')).toString();

/// Canonical `data_json` of a new row: `{"a": {…}, "m": action}`.
String auditDataJson(String action, [Map<String, Object?>? args]) => jsonEncode(
  SplayTreeMap<String, Object?>.of({'a': SplayTreeMap<String, Object?>.of(args ?? const {}), 'm': action}),
);

/// Where this device writes: the cloud device id (else this installation's
/// `devices` row, else [auditLocalDevice]), its code and register, the
/// register's branch (else the main branch).
final class AuditDevice {
  const AuditDevice(this.deviceId, this.deviceCode, this.registerId, this.branchId);

  final String deviceId;
  final String? deviceCode;
  final String? registerId;
  final String? branchId;

  static Future<AuditDevice> of(LegacySql db) async {
    final r = (await db.select(
      "SELECT (SELECT value FROM sync_state WHERE key = 'device_id') AS cloud, "
      "(SELECT value FROM device_settings WHERE key = 'own_device_id') AS own, "
      "(SELECT value FROM device_settings WHERE key = 'register_id') AS reg, "
      "(SELECT value FROM device_settings WHERE key = 'device_code') AS code",
    )).first;
    String? s(Object? v) => v == null || '$v'.trim().isEmpty ? null : '$v'.trim();
    final reg = s(r['reg']);
    String? branch;
    if (reg != null) {
      final b = await db.select('SELECT branch_id FROM registers WHERE id = ?', [reg]);
      if (b.isNotEmpty) branch = s(b.first['branch_id']);
    }
    if (branch == null) {
      final b = await db.select(
        'SELECT id FROM branches WHERE deleted_at IS NULL ORDER BY sort_order, created_at, id LIMIT 1',
      );
      if (b.isNotEmpty) branch = s(b.first['id']);
    }
    var id = s(r['cloud']) ?? s(r['own']);
    if (id == null) {
      // A device without a cloud identity gets its own id now (the id its
      // `devices` row takes later, ensureOwnDevice): `local` is the device
      // of the v7 history only, the rows of several installations must never
      // share a chain (DB §5.10.1).
      id = const Uuid().v7();
      await db.exec(
        "INSERT INTO device_settings (key, value, updated_at) VALUES ('own_device_id', ?, CAST(strftime('%s', 'now') AS INTEGER))",
        [id],
      );
    }
    return AuditDevice(id, s(r['code']), reg, branch);
  }
}

/// Appends [row] (stored column names; `id`, `at` … without the chain
/// columns) as the next link of its chain and returns the stored row. Runs
/// inside the caller's transaction (ПР-126: the audit row and the business
/// change commit together).
Future<Map<String, Object?>> appendAuditRow(LegacySql db, Map<String, Object?> row) async {
  final last = await db.select(
    "SELECT chain_seq, hash FROM audit_log WHERE device_id = ? AND ifnull(branch_id, '') = ? "
    'ORDER BY chain_seq DESC, id DESC LIMIT 1',
    [row['device_id'], row['branch_id'] ?? ''],
  );
  final out = <String, Object?>{
    for (final c in auditHashedColumns) c: _canon(row[c]),
    'chain_seq': last.isEmpty ? 1 : (last.first['chain_seq']! as int) + 1,
    'prev_hash': last.isEmpty ? null : last.first['hash'],
  };
  out['hash'] = auditHash(out);
  out['created_at'] = out['at'];
  out['updated_at'] = out['at'];
  out['deleted_at'] = null;
  await db.exec(
    'INSERT INTO audit_log (${auditColumns.map((c) => '"$c"').join(', ')}) '
    'VALUES (${List.filled(auditColumns.length, '?').join(', ')})',
    [for (final c in auditColumns) out[c]],
  );
  return out;
}

/// A new v8 row (UUID v7, seconds) of [action] on [device].
Map<String, Object?> newAuditRow({
  required String action,
  required AuditDevice device,
  required String appVersion,
  required DateTime at,
  String? userId,
  String? entity,
  String? entityId,
  String? details,
  Map<String, Object?>? data,
  String? reason,
  String? approvedBy,
  String? approvalRequestId,
  int? amountBase,
  String? docNumber,
  String? actorType,
}) => {
  'id': const Uuid().v7(),
  'at': at.millisecondsSinceEpoch ~/ 1000,
  'branch_id': auditActionOfBranch(action) ? device.branchId : null,
  'register_id': device.registerId,
  'device_id': device.deviceId,
  'device_code': device.deviceCode,
  'session_id': null,
  'app_version': appVersion,
  'user_id': userId,
  'actor_type': actorType ?? (userId == null ? 'system' : 'user'),
  'on_behalf_of': null,
  'support_session_id': null,
  'approved_by': approvedBy,
  'approval_request_id': approvalRequestId,
  'action': action,
  'severity': AuditCodes.levels[action]?.name ?? 'info',
  'entity': entity,
  'entity_id': entityId,
  'doc_number': docNumber,
  'reason': reason,
  'amount_base': amountBase,
  'details': details,
  'data_json': auditDataJson(action, data),
  'legacy_seq': null,
};

/// What the chain verifier found.
enum AuditChainFault {
  /// `chain_seq` jumps over a missing link (a deleted row).
  gap,

  /// `prev_hash` is not the `hash` of the previous link.
  broken,

  /// `hash` is not the hash of the row (an edited row).
  tampered,
}

final class AuditChainFinding {
  const AuditChainFinding(this.fault, this.rowId, this.deviceId, this.partition, this.chainSeq);

  final AuditChainFault fault;
  final String rowId;
  final String deviceId;
  final String partition;
  final int chainSeq;

  @override
  String toString() => '${fault.name} $deviceId/$partition #$chainSeq $rowId';
}

/// Verifies the hash chains of `audit_log` (SA ПР-126; DB §5.10.1: a break of
/// `prev_hash`, a skipped `chain_seq`, a wrong `hash`). [anchored]: the first
/// link this file holds of each chain is accepted as its start (the device of
/// the owner holds the chains of other devices without their v7 prefix,
/// which is never uploaded); otherwise a chain must start at 1 with no
/// `prev_hash`. [devices] limits the check to the chains of these devices.
Future<List<AuditChainFinding>> verifyAuditChains(
  LegacySql db, {
  bool anchored = false,
  Set<String>? devices,
  int page = 2000,
}) async {
  final out = <AuditChainFinding>[];
  final filter = devices == null
      ? '1'
      : devices.isEmpty
      ? '0'
      : 'device_id IN (${List.filled(devices.length, '?').join(', ')})';
  String? dev, part, prevHash;
  int? prevSeq;
  // keyset pages over ix_audit_chain (device_id, ifnull(branch_id, ''), chain_seq), id
  var after = <Object?>['', '', -1, ''];
  while (true) {
    final rows = await db.select(
      "SELECT * FROM audit_log WHERE $filter AND (device_id, ifnull(branch_id, ''), chain_seq, id) > (?, ?, ?, ?) "
      "ORDER BY device_id, ifnull(branch_id, ''), chain_seq, id LIMIT ?",
      [...?devices, ...after, page],
    );
    for (final r in rows) {
      final d = '${r['device_id']}';
      final p = auditPartitionOf(r['branch_id'] as String?);
      final seq = (r['chain_seq']! as num).toInt();
      final id = '${r['id']}';
      final first = d != dev || p != part;
      if (first) {
        dev = d;
        part = p;
        if (!anchored && (seq != 1 || r['prev_hash'] != null)) {
          out.add(AuditChainFinding(seq != 1 ? AuditChainFault.gap : AuditChainFault.broken, id, d, p, seq));
        }
      } else {
        if (seq != prevSeq! + 1) out.add(AuditChainFinding(AuditChainFault.gap, id, d, p, seq));
        if (r['prev_hash'] != prevHash) out.add(AuditChainFinding(AuditChainFault.broken, id, d, p, seq));
      }
      if (auditHash(r) != r['hash']) out.add(AuditChainFinding(AuditChainFault.tampered, id, d, p, seq));
      prevSeq = seq;
      prevHash = r['hash'] as String?;
    }
    if (rows.length < page) break;
    final l = rows.last;
    after = [l['device_id'], l['branch_id'] ?? '', l['chain_seq'], l['id']];
  }
  return out;
}
