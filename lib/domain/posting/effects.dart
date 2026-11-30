// Effects as data (MM §5.1 step 4, BL §0.4.2, DB §1.8–§1.9).
//
// A poster describes what a document does as a list of [Effect]s; the owner
// module of each journal applies them through its [EffectWriter]
// (lib/domain/posting/posting_registry.dart). Every effect carries the parts
// of its v8 key (`effectKey(doc_type, doc_id, kind, line_ref[, sub])`) and the
// id policy of the row it writes on the current schema ([RowIdPolicy]).
import '../../core/ids/effect_key.dart';

/// Journals in the order the engine applies them (MM §5.1 step 4 and the
/// sequence diagram: stock → money → loyalty/gift → debt → … → GL).
enum EffectJournal {
  /// M06 `stock_movements` + `products.stock_qty`/`cost_price` caches.
  stock,

  /// M13 `money_movements` — v8 only (build.posting_ek).
  money,

  /// M11 gift card balance/status (v8: `gift_card_ledger`) and bonus.
  loyalty,

  /// M12 `customer_ledger` + `customers` caches.
  customer,

  /// M07 `supplier_ledger` + `suppliers.balance`.
  supplier,

  /// M16 employee accounts — v8 only.
  employee,

  /// Caches of other documents (sales.refunded_total, sale_items.returned_qty,
  /// purchase_order_items.received_qty …), written by the owner module.
  docCache,

  /// M15 `gl_entries` — v8 only, local derivative.
  gl,
}

/// Phases of a [PostingPlan] in canonical order (MM §5.1, BL §0.4.2 step 8):
/// header → lines → effects by journal → document caches → GL → status →
/// audit. Events are not a phase: they are dispatched after the commit.
enum PlanPhase { header, lines, stock, money, loyalty, customer, supplier, employee, docCache, gl, status, audit }

PlanPhase phaseOfJournal(EffectJournal j) => switch (j) {
      EffectJournal.stock => PlanPhase.stock,
      EffectJournal.money => PlanPhase.money,
      EffectJournal.loyalty => PlanPhase.loyalty,
      EffectJournal.customer => PlanPhase.customer,
      EffectJournal.supplier => PlanPhase.supplier,
      EffectJournal.employee => PlanPhase.employee,
      EffectJournal.docCache => PlanPhase.docCache,
      EffectJournal.gl => PlanPhase.gl,
    };

/// How the row of an effect gets its primary key on the current schema.
sealed class RowIdPolicy {
  const RowIdPolicy();
}

/// A random UUID v4 (`newId()`), what every v7 effect row uses today.
final class RandomRowId extends RowIdPolicy {
  const RandomRowId();
}

/// One of the four v5–v7 kinds `UUIDv5(ns, '<kind>:<sourceId>')`
/// (`legacyEffectId`, DB §5.0.3 «Совместимость»); kept for those kinds for
/// ever.
final class LegacyRowId extends RowIdPolicy {
  const LegacyRowId(this.kind, this.sourceId);
  final String kind;
  final String sourceId;
}

/// The command id ([CommandContext.commandId]): the single journal row of a
/// header-less v7 operation (debt payment, write-off), so a repeat of the
/// command finds it (plan_engine §7).
final class CommandRowId extends RowIdPolicy {
  const CommandRowId();
}

/// The v8 effect key of the effect. Only with build.posting_ek on schema ≥ 8.
final class EffectKeyRowId extends RowIdPolicy {
  const EffectKeyRowId();
}

/// Kind of a cache write of a journal's owner (D-005: `customers` debt/bonus/
/// stats, `sales.refunded_total`, `sale_items.returned_qty` …) that today's
/// v7 service writes as one statement after several journal rows. Not an
/// effect key kind: a cache write has no key (MM §5.1 step 4: v8 writers
/// update their caches with each keyed row, TODO(E5)).
const String cacheKind = 'cache';

/// One effect of a document on one journal.
final class Effect {
  const Effect({
    required this.journal,
    required this.docType,
    required this.docId,
    required this.kind,
    required this.lineRef,
    this.sub,
    this.idPolicy = const RandomRowId(),
    this.data = const {},
  });

  final EffectJournal journal;

  /// Registry document type (table name, DB §1.18 С-2).
  final String docType;
  final String docId;

  /// Registry effect kind, or its mirror `void.<kind>`.
  final String kind;

  /// `line_no` (0 = header effect) or the natural line id (DB §1.9).
  final Object lineRef;

  /// Unit/component/batch index or repeatable step id.
  final Object? sub;

  final RowIdPolicy idPolicy;

  /// What the writer needs (product, qty, amount, v7 `kind` column value …).
  /// Interpreted only by the writer of [journal].
  final Map<String, Object?> data;

  /// Deterministic v8 key (validated against the registry). A cache write
  /// ([isCache]) has none.
  String get key {
    if (isCache) throw StateError('$this: a cache write has no effect key');
    return effectKey(docType, docId, kind, lineRef, sub);
  }

  /// True for a cache write ([cacheKind]).
  bool get isCache => kind == cacheKind;

  /// True for a mirror effect (`void.<kind>`): the writer applies the exact
  /// negation of the original row (MM §5.2 p.1).
  bool get isMirror => isMirrorKind(kind);

  /// The mirror of this effect: same document, journal, line and sub, kind
  /// `void.<kind>` (MM §0.3, DB §1.18 С-3). A mirror has no mirror (BL
  /// §0.4.4) — [mirrorOf] throws.
  Effect mirror({Map<String, Object?>? data, RowIdPolicy? idPolicy}) => Effect(
        journal: journal,
        docType: docType,
        docId: docId,
        kind: mirrorOf(kind),
        lineRef: lineRef,
        sub: sub,
        idPolicy: idPolicy ?? this.idPolicy,
        data: data ?? this.data,
      );

  @override
  String toString() => 'Effect(${journal.name} $docType:$docId:$kind:$lineRef${sub == null ? '' : ':$sub'})';
}
