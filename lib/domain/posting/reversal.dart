// Reversals (MM §5.2, BL §0.4.4, SA ПР-104, SYNC-7).
//
// v8: a reversal is an antipode document with the deterministic id
// `reversalId(table, originalId)` (two registers reversing one document
// offline write one row) whose effects mirror the stored effects of the
// original. A reversal is never reversed again («сторно сторно запрещено»):
// the original is restored by a new document. On v7 no antipode documents
// exist (receipt reversal and payment cancel are in place with the legacy
// effect ids, DB §1.8 p.4), so these rules are exercised by pure tests until
// the v8 writers land (E5).
import '../../core/ids/effect_key.dart' show reversalId;
import '../../core/registries/error_codes.g.dart';
import '../../l10n/l10n.dart';
import '../errors.dart';
import 'effects.dart';

/// `reverse_blocked`: the document is itself a reversal.
BusinessException reverseBlocked() =>
    BusinessException(L.current.errReverseBlocked, code: ErrorCodes.reverseBlocked);

/// `already_posted`: the command id belongs to a document posted by another
/// author or of another type (DB §5.0.4).
BusinessException alreadyPostedByOther() =>
    BusinessException(L.current.errAlreadyPosted, code: ErrorCodes.alreadyPosted);

/// Id of the antipode of [originalId] in [table]. [originalReversalOf] is the
/// original's `reversal_of` (v8 column): a reversal cannot be reversed.
String antipodeId(String table, String originalId, {required String? originalReversalOf}) {
  if (originalReversalOf != null) throw reverseBlocked();
  return reversalId(table, originalId);
}

/// The mirror effects of [original] (the stored effects of the document
/// being reversed), in the same order. Refuses when any of them is already a
/// mirror. [data] maps an original effect to the writer data of its mirror
/// (default: the same data; the writer negates it, MM §5.2 p.1).
List<Effect> mirrorEffects(Iterable<Effect> original, {Map<String, Object?> Function(Effect e)? data}) {
  final list = original.toList();
  if (list.any((e) => e.isMirror)) throw reverseBlocked();
  return [for (final e in list) e.mirror(data: data?.call(e))];
}
