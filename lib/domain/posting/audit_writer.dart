// Audit inside the posting transaction (MM §5.1 step 7; plan_engine §9).
//
// v7 storage: the local `audit_log` table through `AppDatabase.audit` (a
// lib/core/db helper, outside table ownership). Rows are written in plan
// order inside the transaction, so a rollback leaves no audit row. Codes are
// the registry's (lib/core/registries/audit_codes.g.dart) — the strings v7
// writes today, byte-identical.
import '../../core/db/database.dart';
import '../../core/registries/audit_codes.g.dart';

/// One audit row of a plan.
final class AuditRecord {
  const AuditRecord(this.code, {this.userId, this.entity, this.entityId, this.details});

  /// `AuditCodes.*` or a written `LegacyAuditCodes.*` value.
  final String code;
  final String? userId;
  final String? entity;
  final String? entityId;

  /// Shown on the audit screen as is (v7 writes Russian free text here).
  final String? details;

  @override
  String toString() => 'Audit($code $entity:$entityId)';
}

/// True when [code] may be written to the audit log.
bool isWritableAuditCode(String code) =>
    AuditCodes.all.contains(code) || LegacyAuditCodes.canonical.containsKey(code);

final class AuditWriter {
  const AuditWriter(this.db);
  final AppDatabase db;

  Future<void> record(AuditRecord r) {
    if (!isWritableAuditCode(r.code)) throw ArgumentError.value(r.code, 'code', 'not a registry audit code');
    return db.audit(r.code, userId: r.userId, entity: r.entity, entityId: r.entityId, details: r.details);
  }
}
