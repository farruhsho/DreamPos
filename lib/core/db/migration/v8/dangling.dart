// P6 — references to missing rows (E5_SCHEMA_FREEZE §4 P6, Р-29; OQ-E5-29).
//
// For every foreign key of the v8 schema over the existing data — the FKs the
// file declares and those a v8 step gives to existing columns (registered
// in [v8AddedForeignKeys] by the group that adds them):
//  * a nullable reference to a missing row is set to NULL inside the
//    migration, with a `migration_v8` conflict and a report line;
//  * a required (NOT NULL) reference to a missing row stops the migration
//    before anything is written: the rows are listed in the rehearsal report
//    and on ONB-10; nothing is invented or deleted;
//  * a required reference that a later step carries over on purpose
//    ([keptDanglingReferences]) stays as it is and is reported (§6.1 class
//    О: inherited from v7).
import '../legacy_v7/legacy_sql.dart';

/// One foreign key: `table.column -> parent.parentColumn`.
final class ForeignKeyRef {
  const ForeignKeyRef(this.table, this.column, this.parent, {this.parentColumn = 'id', required this.notNull});

  final String table;
  final String column;
  final String parent;
  final String parentColumn;
  final bool notNull;

  String get name => '$table.$column';

  @override
  bool operator ==(Object other) =>
      other is ForeignKeyRef && other.table == table && other.column == column && other.parent == parent;

  @override
  int get hashCode => Object.hash(table, column, parent);
}

/// FKs that v8 rebuilds / ADD COLUMN steps give to columns that already hold
/// v7 data. The group that adds the FK registers it here; none at level 1
/// (the tenancy columns of `registers` are new and filled by M2). E5 G3: the
/// category tree (`categories.parent_id`, rebuilt in M4; v7 had no FK).
const v8AddedForeignKeys = <ForeignKeyRef>[
  ForeignKeyRef('categories', 'parent_id', 'categories', notNull: false),
  // E5 G5: the receipts of v7 had no FK to their supplier and order (rebuilt
  // in M6; DB §4.4 M6 «висячие … → NULL»); the order line stays a soft
  // reference (OQ-E5-88) but a dangling one is cleared the same way
  ForeignKeyRef('goods_receipts', 'supplier_id', 'suppliers', notNull: false),
  ForeignKeyRef('goods_receipts', 'order_id', 'purchase_orders', notNull: false),
  ForeignKeyRef('goods_receipt_items', 'order_item_id', 'purchase_order_items', notNull: false),
  // E5 G6: who closed a v7 shift had no FK (rebuilt in step 5; DB §5.2.1);
  // the register of a shift is required and mapped by step 5 itself
  ForeignKeyRef('shifts', 'closed_by', 'users', notNull: false),
];

/// Required references kept dangling on purpose: the step named in the value
/// carries the row over without its parent (Р-29: a cash operation of a
/// shift that no longer exists keeps its row; step 7 posts its money with
/// `shift_id = NULL`).
const keptDanglingReferences = <String, String>{'cash_movements.shift_id': 'step 7 (G6), R-29'};

/// A row whose reference points at a missing row.
final class DanglingRow {
  const DanglingRow(this.fk, this.rowId, this.value);

  final ForeignKeyRef fk;
  final String rowId;
  final String value;

  Map<String, Object?> toJson() =>
      {'table': fk.table, 'column': fk.column, 'parent': fk.parent, 'row_id': rowId, 'value': value};
}

/// Result of the P6 scan.
final class DanglingScan {
  DanglingScan(this.nullable, this.required, this.kept);

  /// Nullable references to missing rows: set to NULL by the migration.
  final List<DanglingRow> nullable;

  /// Required references to missing rows: the migration does not start.
  final List<DanglingRow> required;

  /// Required references kept on purpose ([keptDanglingReferences]).
  final List<DanglingRow> kept;
}

/// The FKs [db] declares (`PRAGMA foreign_key_list` of every table).
Future<List<ForeignKeyRef>> declaredForeignKeys(LegacySql db) async {
  final out = <ForeignKeyRef>[];
  final tables = await db.select(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name");
  for (final t in tables) {
    final table = t['name']! as String;
    final fks = await db.select('PRAGMA foreign_key_list("$table")');
    if (fks.isEmpty) continue;
    final info = {for (final c in await db.select('PRAGMA table_info("$table")')) c['name'] as String: c};
    for (final f in fks) {
      final column = f['from']! as String;
      out.add(ForeignKeyRef(table, column, f['table']! as String,
          parentColumn: (f['to'] as String?) ?? 'id', notNull: (info[column]?['notnull'] as int? ?? 0) == 1));
    }
  }
  return out;
}

/// The P6 scan over the declared FKs and [v8AddedForeignKeys] (read only).
Future<DanglingScan> scanDangling(LegacySql db, {List<ForeignKeyRef> added = v8AddedForeignKeys}) async {
  final existing = {
    for (final r in await db.select("SELECT name FROM sqlite_master WHERE type = 'table'")) r['name']! as String,
  };
  final fks = <ForeignKeyRef>{...await declaredForeignKeys(db), ...added};
  final nullable = <DanglingRow>[];
  final required = <DanglingRow>[];
  final kept = <DanglingRow>[];
  for (final fk in fks) {
    if (!existing.contains(fk.table)) continue;
    final parentExists = existing.contains(fk.parent);
    final cols = await legacyColumnNames(db, fk.table);
    if (!cols.contains(fk.column) || !cols.contains('id')) continue;
    final rows = await db.select(
        'SELECT c.id AS id, c."${fk.column}" AS v FROM "${fk.table}" c WHERE c."${fk.column}" IS NOT NULL'
        '${parentExists ? ' AND NOT EXISTS (SELECT 1 FROM "${fk.parent}" p WHERE p."${fk.parentColumn}" = c."${fk.column}")' : ''}'
        // no ORDER BY: walking the id index would read the table in random
        // order (the rows are sorted below)
        '');
    for (final r in rows) {
      final d = DanglingRow(fk, '${r['id']}', '${r['v']}');
      if (!fk.notNull) {
        nullable.add(d);
      } else if (keptDanglingReferences.containsKey(fk.name)) {
        kept.add(d);
      } else {
        required.add(d);
      }
    }
  }
  int cmp(DanglingRow a, DanglingRow b) =>
      '${a.fk.name}\u0000${a.rowId}'.compareTo('${b.fk.name}\u0000${b.rowId}');
  return DanglingScan(nullable..sort(cmp), required..sort(cmp), kept..sort(cmp));
}
