// Effect keys (DEVELOPMENT_ROADMAP §3.1 row 1; DATABASE_SCHEMA §1.1, §1.8,
// §1.9, §1.18, §5.0.3; SYSTEM_ARCHITECTURE ПР-104):
//
//   effectKey  = UUIDv5(ns, '<doc_type>:<doc_id>:<kind>:<line_ref>[:<sub>]')
//   reversalId = UUIDv5(ns, 'reversal:<table>:<id>')
//   legacy     = UUIDv5(ns, '<kind>:<source_id>')      (4 kinds of v5-v7 only)
//
// The namespace, document types and kinds come from the generated registry
// (lib/core/registries/effect_kinds.g.dart). Pure functions: on schema v7
// only the legacy form is written (database.dart effectId); writers of the
// new keys run behind build.posting_ek (DEVELOPMENT_ROADMAP §5.3).
import 'package:uuid/uuid.dart';

import '../registries/effect_kinds.g.dart';

export '../registries/effect_kinds.g.dart';

const _uuid = Uuid();

/// True for a mirror (reversing) kind `void.<kind>`.
bool isMirrorKind(String kind) => kind.startsWith(EffectKeyFormat.mirrorPrefix);

/// The mirror of a base [kind] (DB §1.18 С-3). A mirror has no mirror: a
/// reversed or voided document is never reversed again (BL §0.4.4).
String mirrorOf(String kind) {
  if (isMirrorKind(kind)) throw ArgumentError.value(kind, 'kind', 'a mirror kind has no mirror');
  return '${EffectKeyFormat.mirrorPrefix}$kind';
}

/// True when [docType] may stand first in an effect key: a document table of
/// DB §5.0.3, a base row of a document-less effect or a legacy source.
bool isKnownDocType(String docType) =>
    DocTypes.documents.contains(docType) ||
    DocTypes.baseRows.contains(docType) ||
    DocTypes.legacySources.contains(docType);

/// True when [kind] (or the base kind of a mirror) is a registry effect kind
/// (any journal, GL rules included; `gl.wo.<reason>` per write-off reason).
bool isKnownEffectKind(String kind) {
  final base = isMirrorKind(kind) ? kind.substring(EffectKeyFormat.mirrorPrefix.length) : kind;
  if (isMirrorKind(base)) return false; // void.void.* does not exist
  if (EffectKinds.all.contains(base)) return true;
  return RegExp(r'^gl\.wo\.[a-z][a-z0-9_]*$').hasMatch(base);
}

/// Deterministic id of an effect row (UUID v5). [lineRef] is the `line_no` of
/// the line (0 = header effect), the row id for documents whose lines several
/// devices append, or one of the documented special forms; [sub] is the unit,
/// component or batch index (0..n-1) or a repeatable step id (BL §0.4.2a).
String effectKey(String docType, String docId, String kind, Object lineRef, [Object? sub]) {
  if (!isKnownDocType(docType)) throw ArgumentError.value(docType, 'docType', 'not a registry document type');
  if (!isKnownEffectKind(kind)) throw ArgumentError.value(kind, 'kind', 'not a registry effect kind');
  if (docId.isEmpty) throw ArgumentError.value(docId, 'docId', 'empty');
  if (lineRef is int ? lineRef < 0 : (lineRef is! String || lineRef.isEmpty)) {
    throw ArgumentError.value(lineRef, 'lineRef', 'a line number >= 0 or a non-empty string');
  }
  final name = sub == null ? '$docType:$docId:$kind:$lineRef' : '$docType:$docId:$kind:$lineRef:$sub';
  return _uuid.v5(EffectKeyFormat.namespace, name);
}

/// Id of the antipode (reversal document) of [id] in [table] (SA ПР-104,
/// DB ПР-БД1-07): two registers that reverse one document offline get one row.
String reversalId(String table, String id) {
  if (!DocTypes.documents.contains(table)) throw ArgumentError.value(table, 'table', 'not a registry document type');
  return _uuid.v5(EffectKeyFormat.namespace, '${EffectKeyFormat.reversalPrefix}:$table:$id');
}

/// The v5-v7 effect id `UUIDv5(ns, '<kind>:<sourceId>')` of the four legacy
/// kinds (same value as database.dart effectId). Never used for new effects.
String legacyEffectId(String kind, String sourceId) {
  if (!LegacyEffectKinds.all.contains(kind)) throw ArgumentError.value(kind, 'kind', 'not a legacy effect kind');
  return _uuid.v5(EffectKeyFormat.namespace, '$kind:$sourceId');
}

/// Normalization of natural keys (DB §1.1 `norm()`): trim, runs of white
/// space collapsed to one space, upper case (Dart `toUpperCase`). The SQL
/// function `dp_norm` is this function.
String normKey(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();

/// Natural-key id (DB §1.1): `UUIDv5(ns, '<entity>:<part>:<part>…')`, an empty
/// or null part written as `*`. [entity] is a short name of DB §3 (`pin`,
/// `batch`, `user_role`, `branch_setting` …) that is never a table name, a
/// legacy effect kind, `v8` or `reversal` (the key shapes of DB §1.1 cannot
/// collide).
String naturalId(String entity, List<Object?> parts) {
  if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(entity)) throw ArgumentError.value(entity, 'entity', 'not a key entity');
  if (parts.isEmpty) throw ArgumentError.value(parts, 'parts', 'empty');
  final key = [entity, for (final p in parts) (p == null || '$p'.isEmpty) ? '*' : '$p'].join(':');
  return _uuid.v5(EffectKeyFormat.namespace, key);
}

/// Id of a row the v7 -> v8 migration (or a new organization, with the same
/// formula) creates (DB §1.1 «Миграционный», §4.2):
/// `UUIDv5(ns, 'v8:<key>')`, e.g. `v8MigrationId('branch:main:$orgId')`.
String v8MigrationId(String key) {
  if (key.isEmpty) throw ArgumentError.value(key, 'key', 'empty');
  return _uuid.v5(EffectKeyFormat.namespace, 'v8:$key');
}

/// `UUIDv5(ns, name)` of any key string: the SQL function `dp_uuid5`.
String uuid5Of(String name) => _uuid.v5(EffectKeyFormat.namespace, name);
