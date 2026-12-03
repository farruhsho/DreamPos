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
import 'dart:convert';

import '../../../access/role_model.dart';
import '../../../roles.dart';
import '../../../registries/permission_catalog.g.dart';
import '../../audit_chain.dart' show auditLocalDevice;
import '../../catalog_store.dart';
import '../../sync_tables.dart';
import '../legacy_v7/legacy_sql.dart';
import '../legacy_v7/legacy_verify.dart';
import 'context.dart';
import 'dangling.dart';
import 'm3_access.dart' show hasTempTable;
import 'm4_catalog.dart' show m4ProductsTable;
import 'm5_stock.dart';
import 'm6_purchasing.dart';
import 's1_money.dart';
import 's18_audit.dart';
import '../../../registries/conflict_kinds.g.dart';

/// [conflict]: a finding is a conflict of [MigrationCheck.conflictKind] and a
/// report line, never a failure (DB §8.5 «При нарушении: конфликт»).
enum CheckClass { fatal, classified, conflict }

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
  const MigrationCheck(this.id, this.cls, this.run, {this.nonLeaderExempt = false, this.minLevel = 1, this.conflictKind});

  final String id;
  final CheckClass cls;
  final Future<List<CheckFinding>> Function(CheckScope s) run;
  final bool nonLeaderExempt;

  /// Conflict kind of a [CheckClass.conflict] check.
  final String? conflictKind;

  /// Migration level that introduced the check (the test hook
  /// `V8MigrationInputs.untilLevel` runs the checks of a lower level only).
  final int minLevel;
}

/// The checks of this build, in order.
const v8Checks = <MigrationCheck>[
  MigrationCheck('I-M1', CheckClass.fatal, _iM1),
  MigrationCheck('I-M2', CheckClass.fatal, _iM2, minLevel: 4),
  MigrationCheck('I-M6', CheckClass.fatal, _iM6, minLevel: 4),
  MigrationCheck('I-M7', CheckClass.fatal, _iM7, minLevel: 4),
  MigrationCheck('I-M3', CheckClass.fatal, _iM3, minLevel: 5),
  MigrationCheck('I-M3a', CheckClass.fatal, _iM3a, minLevel: 5),
  MigrationCheck('I-M4', CheckClass.fatal, _iM4, minLevel: 5),
  MigrationCheck('I-M5', CheckClass.fatal, _iM5, minLevel: 5),
  MigrationCheck('V18', CheckClass.fatal, _v18, minLevel: 5),
  MigrationCheck('V20', CheckClass.fatal, _v20, minLevel: 5),
  MigrationCheck('I-M8', CheckClass.fatal, _iM8, minLevel: 6),
  MigrationCheck('I-M9', CheckClass.fatal, _iM9, minLevel: 6),
  MigrationCheck('V19', CheckClass.classified, _v19, minLevel: 6),
  MigrationCheck('V21', CheckClass.classified, _v21, minLevel: 6),
  MigrationCheck('I-S5', CheckClass.fatal, _iS5, minLevel: 7),
  MigrationCheck('I-S7', CheckClass.fatal, _iS7, minLevel: 7),
  MigrationCheck('V1', CheckClass.fatal, _v1, minLevel: 7),
  MigrationCheck('V13', CheckClass.fatal, _v13, minLevel: 7),
  MigrationCheck('V9', CheckClass.conflict, _v9,
      minLevel: 7, nonLeaderExempt: true, conflictKind: ConflictKinds.negativeAccount),
  MigrationCheck('I-M10', CheckClass.fatal, _iM10, minLevel: 2),
  MigrationCheck('I-M11', CheckClass.fatal, _iM11),
  MigrationCheck('I-M12', CheckClass.fatal, _iM12),
  MigrationCheck('I-M12', CheckClass.fatal, _iM12Requisites, minLevel: 7),
  MigrationCheck('I-M13', CheckClass.fatal, _iM13),
  MigrationCheck('I-S18', CheckClass.fatal, _iS18, minLevel: 3),
  MigrationCheck('V-v7', CheckClass.classified, verifyFindings),
];

// ------------------------------------------------------------ stock (E5 G4)

Future<List<CheckFinding>> _iM3(CheckScope s) => iM3(s.db);
Future<List<CheckFinding>> _iM3a(CheckScope s) => iM3a(s.db);
Future<List<CheckFinding>> _iM4(CheckScope s) => iM4(s.db);
Future<List<CheckFinding>> _iM5(CheckScope s) => iM5(s.db);
Future<List<CheckFinding>> _v18(CheckScope s) => v18(s.db);
Future<List<CheckFinding>> _v20(CheckScope s) => v20(s.db);

// ------------------------------------------------------------ money and shifts (E5 G6)

Future<List<CheckFinding>> _iS5(CheckScope s) => iS5(s.db);
Future<List<CheckFinding>> _iS7(CheckScope s) => iMoney(s.db);
Future<List<CheckFinding>> _v1(CheckScope s) => v1(s.db);
Future<List<CheckFinding>> _v9(CheckScope s) => v9Accounts(s.db);
Future<List<CheckFinding>> _v13(CheckScope s) => v13CashOp(s.db, s.ctx.deviceCode);
Future<List<CheckFinding>> _iM12Requisites(CheckScope s) => iM12Requisites(s.db);

// ------------------------------------------------------------ purchasing (E5 G5)

Future<List<CheckFinding>> _iM8(CheckScope s) => iM8(s.db);
Future<List<CheckFinding>> _iM9(CheckScope s) => iM9(s.db);
Future<List<CheckFinding>> _v19(CheckScope s) => v19(s.db);
Future<List<CheckFinding>> _v21(CheckScope s) => v21Orders(s.db);

/// Step 18 (E5 G2b): the v7 journal and conflicts are all there, in order,
/// with their state; every audit hash chain verifies (SA ПР-126).
Future<List<CheckFinding>> _iS18(CheckScope s) async => [
      for (final (entity, id, data) in await step18Findings(s.db, s.ctx.deviceId ?? auditLocalDevice))
        CheckFinding('I-S18', entity, id, data),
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
/// E5 G4: the stock part only while `products` has its v7 cache (after the
/// rebuild of M5 the stock cache is `stock_balances`, checked by V18).
Future<List<CheckFinding>> verifyFindings(CheckScope s) async => [
      for (final m in await legacyVerifyAll(s.db,
          stock: (await legacyColumnNames(s.db, 'products')).contains('stock_qty')))
        CheckFinding('V-v7', m.table, m.id, {'column': m.column, 'cached': m.cached, 'derived': m.derived}),
    ];

/// I-M10 (DB §4.6; UR §10.4; E5 G2a): every live user has a role; an active
/// owner stays an active owner; every PIN is in the table of the user's level
/// with the same verifier; every user keeps exactly the rights of the role
/// row of their v7 role and the v7 discount limits (`max_pct`).
Future<List<CheckFinding>> _iM10(CheckScope s) async {
  final db = s.db;
  final out = <CheckFinding>[];
  void add(String entity, String id, Map<String, Object?> data) => out.add(CheckFinding('I-M10', entity, id, data));

  for (final r in await db.select('SELECT u.id AS id FROM users u WHERE u.deleted_at IS NULL AND NOT EXISTS '
      '(SELECT 1 FROM user_roles ur WHERE ur.user_id = u.id AND ur.deleted_at IS NULL AND ur.revoked_at IS NULL) '
      'ORDER BY u.id')) {
    add('users', '${r['id']}', const {'roles': 0});
  }
  final ownerSql = 'SELECT COUNT(DISTINCT u.id) AS n FROM users u JOIN user_roles ur ON ur.user_id = u.id '
      "JOIN roles r ON r.id = ur.role_id WHERE r.template_code = 'owner' AND ur.deleted_at IS NULL "
      'AND ur.revoked_at IS NULL AND u.is_active = 1 AND u.deleted_at IS NULL';
  final owners = await _count(db, ownerSql);
  final snap = (await db.select("SELECT 1 FROM sqlite_temp_master WHERE type = 'table' AND name = '_v7_users'"))
      .isNotEmpty;
  if (!snap) return out;
  final v7Owners = await _count(
      db, "SELECT COUNT(*) FROM _v7_users WHERE role = 'owner' AND is_active = 1 AND deleted_at IS NULL");
  if (v7Owners > 0 && owners == 0) add('users', '', {'active_owners': 0});

  final branch = s.ctx.branch;
  for (final v in await db.select('SELECT * FROM _v7_users ORDER BY id')) {
    final id = '${v['id']}';
    final role = Role.parse('${v['role']}');
    final privileged = isPrivileged1x(role);
    // PIN: one live verifier in the main branch, in the table of the level
    final mine = await db.select(
        'SELECT pin_hash, pin_salt FROM ${privileged ? 'user_pin_credentials' : 'staff_pin_credentials'} '
        'WHERE user_id = ? AND branch_id = ?',
        [id, branch]);
    if (mine.length != 1 || mine.first['pin_hash'] != v['pin_hash'] || mine.first['pin_salt'] != v['pin_salt']) {
      add('users', id, {'pin': 'missing_or_different'});
    }
    final other = await db.select(
        'SELECT 1 FROM ${privileged ? 'staff_pin_credentials' : 'user_pin_credentials'} WHERE user_id = ?', [id]);
    if (other.isNotEmpty) add('users', id, const {'pin': 'other_table'});
    if (v['deleted_at'] != null) continue; // a deleted user's rows are deleted with it
    // rights: the keys of the user's live roles are those of the role row
    // of the v7 role (the v7 set, or the template of owner/admin)
    final keys = {
      for (final r in await db.select(
          'SELECT DISTINCT rp.permission_key AS k FROM user_roles ur JOIN roles ro ON ro.id = ur.role_id '
          'JOIN role_permissions rp ON rp.role_id = ro.id AND rp.deleted_at IS NULL '
          'WHERE ur.user_id = ? AND ur.deleted_at IS NULL AND ur.revoked_at IS NULL AND ro.deleted_at IS NULL',
          [id]))
        '${r['k']}',
    };
    final want = roleRowKeysOf1x(role);
    if (keys.length != want.length || !keys.containsAll(want)) {
      add('users', id, {'keys': keys.length, 'expected': want.length});
    }
    if (!keys.containsAll(legacyKeysOf(role).difference(PermKeys.self))) add('users', id, const {'keys': 'fewer_than_v7'});
    // the discount limits: override («все филиалы») -> roles (null = 100 %)
    final v7 = (v['max_discount_percent'] as num?)?.toDouble() ?? 0;
    for (final key in const [PermKeys.posDiscountManual, PermKeys.customersDiscountEdit]) {
      if (!keys.contains(key)) continue;
      final o = await db.select(
          "SELECT params_json AS p FROM user_permission_overrides WHERE user_id = ? AND permission_key = ? "
          "AND branch_id IS NULL AND effect = 'limit' AND deleted_at IS NULL",
          [id, key]);
      double? effective;
      if (o.isNotEmpty) effective = _pct(o.first['p']);
      effective ??= _pct(roleRowParamsOf1x(role, key)) ?? noLimitPct;
      if (effective != v7) add('users', id, {'limit': key, 'v8': effective, 'v7': v7});
    }
  }
  return out;
}

/// `max_pct` of a stored limit object (null when absent).
double? _pct(Object? json) {
  if (json == null) return null;
  final m = jsonDecode('$json');
  final v = m is Map ? m['max_pct'] : null;
  return v is num ? v.toDouble() : null;
}

// ------------------------------------------------------------ catalog (E5 G3)

/// I-M2 (DB §4.6): every product (deleted ones too) has its default variant
/// with the same id; one default variant per product.
Future<List<CheckFinding>> _iM2(CheckScope s) async => [
      for (final r in await s.db.select('SELECT p.id AS id, v.id AS v, v.is_default AS d, '
          '(SELECT COUNT(*) FROM product_variants o WHERE o.product_id = p.id AND o.is_default = 1) AS n '
          'FROM products p LEFT JOIN product_variants v ON v.id = p.id '
          'WHERE v.id IS NULL OR v.is_default <> 1 OR v.product_id <> p.id '
          'OR (SELECT COUNT(*) FROM product_variants o WHERE o.product_id = p.id AND o.is_default = 1) <> 1 '
          'ORDER BY p.id'))
        CheckFinding('I-M2', 'products', '${r['id']}', {'variant': r['v'], 'is_default': r['d'], 'defaults': r['n']}),
    ];

/// I-M6 (DB §4.6): every product of this run with a price has exactly one
/// migration row of the retail list with that price at `_v8_price_from`
/// (the wholesale list likewise); the current retail / wholesale price of a
/// live product = its v7 price; `price_list_current` = the rule of §3.3.11.
Future<List<CheckFinding>> _iM6(CheckScope s) async {
  final db = s.db;
  final out = <CheckFinding>[];
  if (await hasTempTable(db, '_v7_products') && await hasTempTable(db, '_v8_price_from')) {
    for (final (code, column, listId) in [
      (PriceListCodes.retail, 'price', CatalogIds.retailList(s.ctx.org)),
      (PriceListCodes.wholesale, 'wholesale_price', CatalogIds.wholesaleList(s.ctx.org)),
    ]) {
      for (final r in await db.select(
          'SELECT p.id AS id, p.$column AS price, f.valid_from AS vf, p.deleted_at AS del, '
          "(SELECT COUNT(*) FROM price_list_items i WHERE i.price_list_id = ? AND i.variant_id = p.id "
          "AND i.doc_type = 'migration') AS n, "
          "(SELECT COUNT(*) FROM price_list_items i WHERE i.price_list_id = ? AND i.variant_id = p.id "
          "AND i.doc_type = 'migration' AND i.price = p.$column AND i.valid_from = f.valid_from) AS ok, "
          "(SELECT c.price FROM price_list_current c WHERE c.price_list_id = ? AND c.variant_id = p.id "
          "AND c.unit_key = '' AND c.min_qty = 0) AS cur "
          'FROM _v7_products p JOIN $m4ProductsTable d ON d.id = p.id JOIN _v8_price_from f ON f.product_id = p.id '
          'ORDER BY p.id',
          [listId, listId, listId])) {
        final has = r['price'] != null;
        final n = (r['n']! as num).toInt(), ok = (r['ok']! as num).toInt();
        if (has ? (n != 1 || ok != 1) : n != 0) {
          out.add(CheckFinding('I-M6', 'products', '${r['id']}', {'list': code, 'rows': n, 'matching': ok}));
        }
        if (r['del'] == null && r['cur'] != r['price']) {
          out.add(CheckFinding('I-M6', 'products', '${r['id']}', {'list': code, 'current': r['cur'], 'v7': r['price']}));
        }
      }
    }
  }
  for (final m in await priceCurrentMismatches(db, nowS: s.ctx.nowS)) {
    out.add(CheckFinding('I-M6', 'price_list_current', m.key, {'cached': m.cached, 'derived': m.derived}));
  }
  return out;
}

/// I-M7 (DB §4.6): one barcode per non-empty v7 barcode of the products of
/// this run, with the same code; live codes are unique.
Future<List<CheckFinding>> _iM7(CheckScope s) async {
  final db = s.db;
  final out = <CheckFinding>[];
  if (await hasTempTable(db, '_v7_products')) {
    for (final r in await db.select(
        "SELECT p.id AS id, p.barcode AS code, (SELECT COUNT(*) FROM barcodes b WHERE b.variant_id = p.id "
        "AND b.source = 'migration') AS n, (SELECT COUNT(*) FROM barcodes b WHERE b.variant_id = p.id "
        "AND b.source = 'migration' AND b.code = p.barcode) AS ok FROM _v7_products p "
        'JOIN $m4ProductsTable d ON d.id = p.id ORDER BY p.id')) {
      final want = r['code'] != null && '${r['code']}'.trim().isNotEmpty ? 1 : 0;
      if ((r['n']! as num).toInt() != want || (r['ok']! as num).toInt() != want) {
        out.add(CheckFinding('I-M7', 'products', '${r['id']}', {'barcodes': r['n'], 'expected': want}));
      }
    }
  }
  for (final r in await db.select('SELECT code, COUNT(*) AS n FROM barcodes WHERE deleted_at IS NULL '
      'GROUP BY code HAVING COUNT(*) > 1 ORDER BY code')) {
    out.add(CheckFinding('I-M7', 'barcodes', '${r['code']}', {'live': r['n']}));
  }
  return out;
}
