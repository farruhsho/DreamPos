// Ids of sync conflicts and audit rows (DB §5.10.1, §5.10.7; SA ПР-110;
// E5_SCHEMA_FREEZE Р-38; E5 G2b):
//
//   conflict  = UUIDv5(ns, 'conflict:{kind}:{entity}:{entity_id}:{key}')
//   legacy    = UUIDv5(ns, 'conflict_legacy:{device_id}:{id}')   (v7 rows)
//   audit v7  = UUIDv5(ns, 'audit_legacy:{device_id}:{seq}')
//
// `{key}` follows the rule of the kind in the conflict-kind registry
// (docs/phase0/registries/conflict_kinds.json `key`): two registers that find
// the same conflict write the same row.
import 'package:uuid/uuid.dart';

import '../registries/conflict_kinds.g.dart';
import '../registries/effect_kinds.g.dart' show EffectKeyFormat;

const _uuid = Uuid();

String _v5(String name) => _uuid.v5(EffectKeyFormat.namespace, name);

/// The `{key}` of a conflict of [kind] by its registry rule: [row] for `row`
/// kinds (the trigger document, the losing row …), the kind / constant for
/// `const`, `device_id:yyyymmdd` of [deviceId] and [day] for `device_day`,
/// [period] for `period`, `<check>:device_id` for `check_device`.
String conflictKey(String kind, {String? row, String? deviceId, DateTime? day, String? period, String? check}) {
  final rule = ConflictKinds.keyRules[kind];
  if (rule == null) throw ArgumentError.value(kind, 'kind', 'not a registry conflict kind');
  String need(String? v, String what) {
    if (v == null || v.isEmpty) throw ArgumentError('conflict $kind: $what is required by its key rule $rule');
    return v;
  }

  if (rule == 'row') return need(row, 'row');
  if (rule == 'const') return kind;
  if (rule.startsWith('const:')) return rule.substring('const:'.length);
  if (rule == 'device_day') {
    final d = day ?? (throw ArgumentError('conflict $kind: day is required'));
    final ymd =
        '${d.year.toString().padLeft(4, '0')}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
    return '${need(deviceId, 'deviceId')}:$ymd';
  }
  if (rule == 'period') return need(period, 'period');
  return '${need(check, 'check')}:${need(deviceId, 'deviceId')}';
}

/// Id of a conflict (SA ПР-110).
String conflictId(String kind, String? entity, String? entityId, String key) =>
    _v5('conflict:$kind:${entity ?? ''}:${entityId ?? ''}:$key');

/// Id of a `sync_conflicts` row of v7 (integer [id]) on [deviceId].
String legacyConflictId(String deviceId, int id) => _v5('conflict_legacy:$deviceId:$id');

/// Id of an `audit_log` row of v7 (`seq` [seq]) on [deviceId].
String legacyAuditId(String deviceId, int seq) => _v5('audit_legacy:$deviceId:$seq');
