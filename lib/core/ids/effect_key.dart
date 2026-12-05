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

/// Natural-key id (DB §1.1): `UUIDv5(ns, '<entity>:<part>:<part>…')`, an empty
/// or null part written as `*`. [entity] is a short name of DB §3 (`serial`,
/// `pin`, `batch` …) that is never a table name, a legacy effect kind, `v8`
/// or `reversal` (the key shapes of DB §1.1 cannot collide). Byte-identical
/// to main's `naturalId` (lib/core/ids/effect_key.dart there): ids made on
/// 1.x carry over to v8 unchanged (IMEI units: `naturalId('serial',
/// [product_id, serial_key])`; test/core/imei/imei_ids_test.dart).
String naturalId(String entity, List<Object?> parts) {
  if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(entity)) throw ArgumentError.value(entity, 'entity', 'not a key entity');
  if (parts.isEmpty) throw ArgumentError.value(parts, 'parts', 'empty');
  final key = [entity, for (final p in parts) (p == null || '$p'.isEmpty) ? '*' : '$p'].join(':');
  return _uuid.v5(EffectKeyFormat.namespace, key);
}

/// `UUIDv5(ns, name)` of any key string (main: the SQL function `dp_uuid5`).
String uuid5Of(String name) => _uuid.v5(EffectKeyFormat.namespace, name);

/// Id of the IMEI unit [serialKey] of [productId] (1.x `imei_units`, v8
/// `serial_units`): main's `naturalId('serial', [product_id, serial_key])`.
String imeiUnitId(String productId, String serialKey) => naturalId('serial', [productId, serialKey]);

/// Id of the IMEI event [kind] of the unit [serialUnitId] on document line
/// [docLineId] of a [docType] document (1.x `imei_events`, v8
/// `serial_unit_events`):
/// `UUIDv5(ns, 'imei_event:<doc_type>:<doc_line_id>:<serial_unit_id>:<kind>')`.
/// One document posted on two registers offline gives one event. The
/// implicit facts of imei_state.dart, and the v8 import that writes them as
/// events (E5 Р‑41 п. 5), use the same formula.
String imeiEventId(String docType, String docLineId, String serialUnitId, String kind) =>
    uuid5Of('imei_event:$docType:$docLineId:$serialUnitId:$kind');
