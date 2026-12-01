// Canonical, id- and time-insensitive dump of a whole database and the diff
// of two dumps (plan_engine §13.3) — the comparison of the Э4 shadow mode:
// the legacy path and the posting engine run the same commands on two
// identically seeded databases, and `dumpDiff` must be empty.
//
// Rules:
//  * Seeded rows keep their ids ([keepIds]; the seed uses explicit ids).
//    Rows created by the commands get labels from their content:
//    `<table>#<ordinal>` in content order, references relabeled, iterated
//    to a fixpoint. A legacy effect id `effectId(kind, x)` of a known id x is
//    labeled `effect(kind,<label of x>)`; so is an effect key / reversal id
//    passed in [deterministicIds].
//  * UUIDs inside strings (audit details, notes) are relabeled.
//  * Timestamps compare by nullness only, unless listed in
//    [exactTimestamps] as `table.column`.
//  * audit_log is an ordered list (insertion order; since v8, E5 G2b, the
//    clock and the hash chain columns are dropped: they depend on UUID v7
//    ids and time);
//    sync_outbox a multiset of (entity, entity id label, op) — every write
//    of a synced table is a row there, so extra/missing writes show up.
//  * Doubles print with 6 decimals.
import 'package:drift/drift.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/ids/effect_key.dart' show LegacyEffectKinds;

final _uuidRe = RegExp(r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}');

/// Columns dropped from every dump: autoincrement sequence numbers, the
/// clocks of the sync bookkeeping and the outbox send state.
const _dropColumns = {
  'audit_log': {'at', 'chain_seq', 'prev_hash', 'hash'},
  'sync_outbox': {'seq', 'at', 'synced_at'},
  'sync_conflicts': {'id', 'at'},
  'sync_row_versions': {'version'},
};

/// Tables compared as an ordered list.
const _orderedTables = {'audit_log': 'rowid', 'sync_conflicts': 'rowid'};

/// Natural keys of tables without a text `id`.
const _naturalKeys = {
  'settings': ['key'],
  'counters': ['name'],
  'sync_state': ['key'],
  'sync_flags': ['id'],
  'sync_row_versions': ['entity', 'entity_id'],
};

/// One canonical row: [key] identifies it across two dumps (kept id or
/// natural key), null for a row created by the commands (compared by
/// content).
final class CanonRow {
  CanonRow(this.key, this.label, this.cols);
  final String? key;
  final String label;
  final Map<String, String> cols;

  String get content => [for (final e in cols.entries) '${e.key}=${e.value}'].join('; ');

  @override
  String toString() => '$label {$content}';
}

final class CanonicalDump {
  CanonicalDump(this.tables);

  /// Table name → rows (ordered tables in their order, others sorted).
  final Map<String, List<CanonRow>> tables;

  @override
  String toString() => [
        for (final e in tables.entries) ...['## ${e.key} (${e.value.length})', for (final r in e.value) '  $r']
      ].join('\n');
}

/// Every text id of every table of [db].
Future<Set<String>> allIds(AppDatabase db) async {
  final ids = <String>{};
  for (final t in db.allTables) {
    if (!t.$columns.any((c) => c.name == 'id' && c.type == DriftSqlType.string)) continue;
    final rows = await db.customSelect('SELECT id FROM "${t.actualTableName}"').get();
    ids.addAll(rows.map((r) => r.read<String>('id')));
  }
  return ids;
}

/// The canonical dump of [db]. See the file comment.
Future<CanonicalDump> canonicalDump(
  AppDatabase db, {
  Set<String> keepIds = const {},
  Set<String> exactTimestamps = const {},
  Map<String, String> deterministicIds = const {},
}) async {
  final raw = <String, List<Map<String, Object?>>>{};
  final types = <String, Map<String, Object>>{};
  final idTables = <String>{};
  for (final t in db.allTables) {
    final name = t.actualTableName;
    types[name] = {for (final c in t.$columns) c.name: c.type};
    final order = _orderedTables[name];
    final rows = await db.customSelect('SELECT * FROM "$name"${order == null ? '' : ' ORDER BY $order'}').get();
    raw[name] = [for (final r in rows) Map.of(r.data)];
    if (types[name]!['id'] == DriftSqlType.string) idTables.add(name);
  }
  final known = <String>{
    for (final n in idTables)
      for (final r in raw[n]!) r['id']! as String
  };
  // Legacy effect ids of known source ids.
  final legacy = <String, (String, String)>{};
  for (final x in known) {
    for (final k in LegacyEffectKinds.all) {
      legacy[effectId(k, x)] = (k, x);
    }
  }

  var labels = <String, String>{for (final id in keepIds) id: id};
  String canon(String table, String col, Object? v, Map<String, String> lb) {
    if (v == null) return 'null';
    final type = types[table]![col];
    if (type == DriftSqlType.dateTime && !exactTimestamps.contains('$table.$col')) return 'set';
    if (v is double) return v.toStringAsFixed(6);
    if (v is String) {
      return v.replaceAllMapped(_uuidRe, (m) {
        final id = m[0]!;
        if (lb.containsKey(id)) return lb[id]!;
        if (deterministicIds.containsKey(id)) return deterministicIds[id]!;
        return known.contains(id) || legacy.containsKey(id) ? '<?>' : '<uuid>';
      });
    }
    return '$v';
  }

  Map<String, String> colsOf(String table, Map<String, Object?> row, Map<String, String> lb) {
    final drop = _dropColumns[table] ?? const <String>{};
    final keys = row.keys.where((k) => !drop.contains(k) && !(k == 'id' && idTables.contains(table))).toList()..sort();
    return {for (final k in keys) k: canon(table, k, row[k], lb)};
  }

  // Fixpoint labeling of the rows the commands created.
  for (var round = 0; round < 12; round++) {
    final next = <String, String>{for (final id in keepIds) id: id};
    for (final n in idTables) {
      final fresh = [
        for (final r in raw[n]!)
          if (!keepIds.contains(r['id'])) r
      ];
      final keyed = [for (final r in fresh) (r['id']! as String, colsOf(n, r, labels).toString())]
        ..sort((a, b) => a.$2.compareTo(b.$2));
      for (var i = 0; i < keyed.length; i++) {
        next[keyed[i].$1] = '$n#$i';
      }
    }
    // Legacy effect ids: derived from their source's label.
    for (final n in idTables) {
      for (final r in raw[n]!) {
        final id = r['id']! as String;
        final l = legacy[id];
        if (l != null && !keepIds.contains(id)) next[id] = 'effect(${l.$1},${next[l.$2] ?? l.$2})';
      }
    }
    for (final e in deterministicIds.entries) {
      if (known.contains(e.key) && !keepIds.contains(e.key)) next[e.key] = e.value;
    }
    final stable = next.length == labels.length && next.entries.every((e) => labels[e.key] == e.value);
    labels = next;
    if (stable && round > 0) break;
  }

  final out = <String, List<CanonRow>>{};
  for (final n in raw.keys.toList()..sort()) {
    final rows = <CanonRow>[];
    final ordered = _orderedTables.containsKey(n);
    for (var i = 0; i < raw[n]!.length; i++) {
      final r = raw[n]!;
      final row = r[i];
      final cols = colsOf(n, row, labels);
      if (idTables.contains(n)) {
        final id = row['id']! as String;
        rows.add(CanonRow(keepIds.contains(id) ? id : null, labels[id] ?? '<?>', cols));
      } else if (ordered) {
        rows.add(CanonRow('#$i', '#$i', cols));
      } else {
        final nk = _naturalKeys[n];
        final key = nk?.map((c) => cols[c] ?? canon(n, c, row[c], labels)).join('|');
        rows.add(CanonRow(key, key ?? n, cols));
      }
    }
    if (!ordered) rows.sort((a, b) => '${a.label} ${a.content}'.compareTo('${b.label} ${b.content}'));
    out[n] = rows;
  }
  return CanonicalDump(out);
}

/// All differences between [a] (legacy) and [b] (engine), grouped by table.
final class DumpDiff {
  DumpDiff(this.lines);
  final List<String> lines;
  bool get isEmpty => lines.isEmpty;
  @override
  String toString() => isEmpty ? '(no differences)' : lines.join('\n');
}

DumpDiff dumpDiff(CanonicalDump a, CanonicalDump b, {String left = 'legacy', String right = 'engine'}) {
  final out = <String>[];
  final names = {...a.tables.keys, ...b.tables.keys}.toList()..sort();
  for (final n in names) {
    final ra = a.tables[n] ?? const <CanonRow>[];
    final rb = b.tables[n] ?? const <CanonRow>[];
    final lines = <String>[];
    if (_orderedTables.containsKey(n)) {
      for (var i = 0; i < ra.length || i < rb.length; i++) {
        final x = i < ra.length ? ra[i].content : null;
        final y = i < rb.length ? rb[i].content : null;
        if (x != y) lines.add('  [$i] $left: ${x ?? '(none)'}\n  [$i] $right: ${y ?? '(none)'}');
      }
    } else {
      // Rows with a stable key: compare column by column.
      final ka = {for (final r in ra) if (r.key != null) r.key!: r};
      final kb = {for (final r in rb) if (r.key != null) r.key!: r};
      for (final k in {...ka.keys, ...kb.keys}.toList()..sort()) {
        final x = ka[k], y = kb[k];
        if (x == null) {
          lines.add('  extra in $right: $y');
        } else if (y == null) {
          lines.add('  missing in $right: $x');
        } else {
          for (final c in {...x.cols.keys, ...y.cols.keys}) {
            if (x.cols[c] != y.cols[c]) lines.add('  changed $k.$c: ${x.cols[c]} -> ${y.cols[c]}');
          }
        }
      }
      // New rows: multiset of label + content.
      final ma = <String, int>{}, mb = <String, int>{};
      for (final r in ra.where((r) => r.key == null)) {
        ma.update(r.toString(), (v) => v + 1, ifAbsent: () => 1);
      }
      for (final r in rb.where((r) => r.key == null)) {
        mb.update(r.toString(), (v) => v + 1, ifAbsent: () => 1);
      }
      for (final s in {...ma.keys, ...mb.keys}.toList()..sort()) {
        final d = (ma[s] ?? 0) - (mb[s] ?? 0);
        if (d > 0) lines.add('  missing in $right (x$d): $s');
        if (d < 0) lines.add('  extra in $right (x${-d}): $s');
      }
    }
    if (lines.isNotEmpty) out.addAll(['$n:', ...lines]);
  }
  return DumpDiff(out);
}
