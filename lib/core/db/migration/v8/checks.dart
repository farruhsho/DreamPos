// Checks of the v7 -> v8 migration (M10; DB §4.6, §8.5; E5_SCHEMA_FREEZE §6,
// §6.1, Р-35). Each check returns findings; the classifier decides:
//  * [CheckClass.fatal] — an error of the migration itself: the transaction
//    rolls back (MigrationFailure `migration_check_failed`);
//  * [CheckClass.classified] — compared with the same check before the
//    migration (P2a): a finding that was already there is inherited from v7
//    (class О: `migration_v8` conflict + the «Итог сверки» section of the
//    report); a new one is an error of the migration (fatal);
//  * [MigrationCheck.nonLeaderExempt] — not applied on a non-leader file
//    (Р-4), listed in the report instead.
// The groups of E5 register their checks in [v8Checks] (I-M1 … I-M14,
// V1 … V21); level 1 has I-M1, I-M11, I-M12 (local keys), I-M13 and the v7
// `verifyAll` classifier (replaced by `verifyAll` v8 in G9a).
import '../../sync_tables.dart';
import '../legacy_v7/legacy_sql.dart';
import '../legacy_v7/legacy_verify.dart';
import 'context.dart';
import 'dangling.dart';

enum CheckClass { fatal, classified }

/// One finding of a check. Findings are compared by [key] (and [data]) to
/// tell an inherited discrepancy from a new one.
final class CheckFinding {
  const CheckFinding(this.check, this.entity, this.entityId, this.data);

  final String check;
  final String entity;
  final String entityId;
  final Map<String, Object?> data;

  String get key => '$check|$entity|$entityId|${data.entries.map((e) => '${e.key}=${e.value}').join(',')}';

  Map<String, Object?> toJson() => {'check': check, 'entity': entity, 'entity_id': entityId, ...data};
}

/// What a check sees: the database, the context and what the run knew
/// before the steps (the P6 scan).
final class CheckScope {
  const CheckScope(this.db, this.ctx, this.dangling);

  final LegacySql db;
  final V8Context ctx;
  final DanglingScan dangling;
}

final class MigrationCheck {
  const MigrationCheck(this.id, this.cls, this.run, {this.nonLeaderExempt = false});

  final String id;
  final CheckClass cls;
  final Future<List<CheckFinding>> Function(CheckScope s) run;
  final bool nonLeaderExempt;
}

/// The checks of this build, in order.
const v8Checks = <MigrationCheck>[
  MigrationCheck('I-M1', CheckClass.fatal, _iM1),
  MigrationCheck('I-M11', CheckClass.fatal, _iM11),
  MigrationCheck('I-M12', CheckClass.fatal, _iM12),
  MigrationCheck('I-M13', CheckClass.fatal, _iM13),
  MigrationCheck('V-v7', CheckClass.classified, verifyFindings),
];

Future<int> _count(LegacySql db, String sql, [List<Object?> args = const []]) async =>
    ((await db.select(sql, args)).first.values.first as num?)?.toInt() ?? 0;

/// I-M1: one live organization, a legal entity, the main branch, one sales
/// floor of that branch and one transit warehouse.
Future<List<CheckFinding>> _iM1(CheckScope s) async {
  final db = s.db;
  final out = <CheckFinding>[];
  void need(bool ok, String what, Map<String, Object?> data) {
    if (!ok) out.add(CheckFinding('I-M1', what, '', data));
  }

  final orgs = await _count(db, 'SELECT COUNT(*) FROM organizations WHERE deleted_at IS NULL');
  need(orgs == 1, 'organizations', {'live': orgs});
  final le = await _count(db, 'SELECT COUNT(*) FROM legal_entities WHERE deleted_at IS NULL');
  need(le >= 1, 'legal_entities', {'live': le});
  final main = await _count(db, "SELECT COUNT(*) FROM branches WHERE id = ? AND code = 'MAIN' AND deleted_at IS NULL",
      [s.ctx.branch]);
  need(main == 1, 'branches', {'main': main});
  final floor = await _count(
      db,
      "SELECT COUNT(*) FROM warehouses WHERE branch_id = ? AND type = 'sales_floor' AND deleted_at IS NULL",
      [s.ctx.branch]);
  need(floor >= 1, 'warehouses', {'sales_floor': floor});
  final transit = await _count(
      db, "SELECT COUNT(*) FROM warehouses WHERE type = 'transit' AND branch_id IS NULL AND deleted_at IS NULL");
  need(transit == 1, 'warehouses', {'transit': transit});
  return out;
}

/// I-M11: every register has a branch and a warehouse of that branch.
Future<List<CheckFinding>> _iM11(CheckScope s) async => [
      for (final r in await s.db.select('SELECT r.id AS id FROM registers r '
          'LEFT JOIN warehouses w ON w.id = r.warehouse_id '
          'WHERE r.branch_id IS NULL OR r.warehouse_id IS NULL OR w.id IS NULL OR w.branch_id IS NOT r.branch_id'))
        CheckFinding('I-M11', 'registers', '${r['id']}', const {}),
    ];

/// I-M12 (device-local part): no device-local key left in `settings`; each
/// one the file had is in `device_settings` with the same value.
Future<List<CheckFinding>> _iM12(CheckScope s) async {
  final db = s.db;
  final out = <CheckFinding>[
    for (final r in await db.select('SELECT key FROM settings ORDER BY key'))
      if (isLocalSettingKey('${r['key']}')) CheckFinding('I-M12', 'settings', '${r['key']}', const {'left': true}),
  ];
  final snap = await db.select("SELECT 1 FROM sqlite_temp_master WHERE type = 'table' AND name = '_v7_settings'");
  if (snap.isNotEmpty) {
    for (final r in await db.select('SELECT s.key AS key FROM _v7_settings s '
        'LEFT JOIN device_settings d ON d.key = s.key WHERE d.key IS NULL OR d.value IS NOT s.value ORDER BY s.key')) {
      if (isV7LocalSettingKey('${r['key']}')) {
        out.add(CheckFinding('I-M12', 'device_settings', '${r['key']}', const {'moved': false}));
      }
    }
  }
  return out;
}

/// The keys the migration moves from `settings` to `device_settings` (DB
/// §4.4 M2: the v7 list and every device prefix).
bool isV7LocalSettingKey(String key) =>
    v7LocalSettingKeys.contains(key) || localSettingPrefixes.any(key.startsWith);

/// I-M13: `PRAGMA foreign_key_check` holds only the references kept on
/// purpose (they were dangling in v7 and are reported, Р-29), and
/// `PRAGMA quick_check` is ok.
Future<List<CheckFinding>> _iM13(CheckScope s) async {
  final db = s.db;
  final kept = {for (final d in s.dangling.kept) '${d.fk.table}|${d.rowId}'};
  final out = <CheckFinding>[];
  for (final r in await db.select('PRAGMA foreign_key_check')) {
    final table = '${r['table']}';
    final rowid = r['rowid'];
    final idRow = await db.select('SELECT id FROM "$table" WHERE rowid = ?', [rowid]);
    final id = idRow.isEmpty ? '$rowid' : '${idRow.first['id']}';
    if (kept.contains('$table|$id')) continue;
    out.add(CheckFinding('I-M13', table, id, {'parent': r['parent']}));
  }
  final qc = await db.select('PRAGMA quick_check');
  final ok = qc.length == 1 && qc.first.values.first == 'ok';
  if (!ok) out.add(CheckFinding('I-M13', 'quick_check', '', {'result': qc.map((r) => r.values.first).join('; ')}));
  return out;
}

/// The caches of the file against their ledgers: `verifyAll` of v7 while the
/// tables keep their v7 shape (E5 G9a replaces it with `verifyAll` v8).
Future<List<CheckFinding>> verifyFindings(CheckScope s) async => [
      for (final m in await legacyVerifyAll(s.db))
        CheckFinding('V-v7', m.table, m.id, {'column': m.column, 'cached': m.cached, 'derived': m.derived}),
    ];
