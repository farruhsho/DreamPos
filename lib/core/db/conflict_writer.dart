// The one writer of `sync_conflicts` rows (DB §5.10.7, SA ПР-110; E5 G2b):
// the sync engine, the cache normalisation and the migration record a
// conflict with its deterministic id; an existing row of that id is kept
// (two registers that find one conflict write one row; a re-run writes
// nothing). Raw SQL over [LegacySql]: the migration uses it too.
import '../ids/conflict_id.dart';
import 'audit_chain.dart' show AuditDevice;
import 'migration/legacy_v7/legacy_sql.dart';
import 'tables/common.dart' show sqlNowMs;

/// `sync_conflicts.status` (DB §5.10.7; `statusRank`: open < acknowledged <
/// resolved = dismissed).
abstract final class ConflictStatus {
  static const open = 'open';
  static const acknowledged = 'acknowledged';
  static const resolved = 'resolved';
  static const dismissed = 'dismissed';

  static const all = [open, acknowledged, resolved, dismissed];

  /// Statuses of a conflict that still needs attention.
  static const active = {open, acknowledged};
}

/// Records a conflict; returns its id when the row was written now, null when
/// a row of that id already existed. [key] is the registry `{key}` of the
/// kind (`conflictKey`). With [enqueue], the row is also put in the outbox
/// when the change-capture triggers are suppressed (`sync_flags.applying`,
/// the sync engine applying a page): conflicts are synced rows.
Future<String?> writeConflict(
  LegacySql db, {
  required String kind,
  required String? entity,
  required String? entityId,
  required String key,
  String? details,
  required int atSeconds,
  String? deviceId,
  bool enqueue = false,
}) async {
  final id = conflictId(kind, entity, entityId, key);
  if ((await db.select('SELECT 1 FROM sync_conflicts WHERE id = ?', [id])).isNotEmpty) return null;
  final dev = deviceId ?? (await AuditDevice.of(db)).deviceId;
  await db.exec(
    'INSERT INTO sync_conflicts (id, created_at, updated_at, at, detected_by_device, kind, entity, entity_id, '
    "details, status) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'open')",
    [id, atSeconds, atSeconds, atSeconds, dev, kind, entity, entityId, details],
  );
  if (enqueue) {
    final f = await db.select('SELECT applying FROM sync_flags WHERE id = 1');
    if (f.isNotEmpty && f.first['applying'] == 1) {
      await db.exec(
        "INSERT INTO sync_outbox (entity, entity_id, op, at) VALUES ('sync_conflicts', ?, 'upsert', $sqlNowMs)",
        [id],
      );
    }
  }
  return id;
}
