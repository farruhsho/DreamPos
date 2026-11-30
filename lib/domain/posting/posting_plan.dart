// What a document does, as data (MM §5.1, BL §0.4.2, plan_engine §4, §6.3).
//
// A poster turns (command, loaded state, context) into a [PostingPlan]
// without writing anything; the engine applies its steps inside the
// transaction and dispatches its events after the commit.
import 'audit_writer.dart';
import 'effects.dart';
import 'event_outbox.dart';
import 'posting_registry.dart';

/// One step of a plan.
sealed class PlanStep {
  const PlanStep();
  PlanPhase get phase;
}

enum RowOp { insert, update }

/// A row of the document itself (header, lines, status), written by the
/// poster's own module ([DocumentPoster.writeRow]) — the table owner.
final class RowWrite extends PlanStep {
  const RowWrite(this.table, this.id, {this.op = RowOp.insert, this.values, this.phase = PlanPhase.header})
      : assert(phase == PlanPhase.header || phase == PlanPhase.lines || phase == PlanPhase.status);

  final String table;
  final String id;
  final RowOp op;

  /// The row (e.g. a drift companion), interpreted by the poster.
  final Object? values;

  @override
  final PlanPhase phase;

  @override
  String toString() => 'Row(${op.name} $table:$id)';
}

/// An effect on a journal, applied by the journal's [EffectWriter].
final class EffectStep extends PlanStep {
  const EffectStep(this.effect);
  final Effect effect;
  @override
  PlanPhase get phase => phaseOfJournal(effect.journal);
  @override
  String toString() => effect.toString();
}

/// An audit row, written in the transaction.
final class AuditStep extends PlanStep {
  const AuditStep(this.record);
  final AuditRecord record;
  @override
  PlanPhase get phase => PlanPhase.audit;
  @override
  String toString() => record.toString();
}

/// [o] as a plan step: an [Effect] becomes its [EffectStep], an
/// [AuditRecord] its [AuditStep]; a [PlanStep] passes through. Lets a poster
/// list its writes in one literal.
PlanStep planStep(Object o) => switch (o) {
      final PlanStep s => s,
      final Effect e => EffectStep(e),
      final AuditRecord a => AuditStep(a),
      _ => throw ArgumentError.value(o, 'step', 'not a plan step'),
    };

enum PlanOrder {
  /// MM §5.1 order: steps sorted (stably) by [PlanPhase].
  canonical,

  /// The order the poster listed: v7 posters reproduce today's write order
  /// row for row (plan_engine §4.2: the sync outbox and the audit sequence
  /// are part of the observable result); each deviation from the canonical
  /// order is documented in the poster.
  asWritten,
}

final class PostingPlan {
  PostingPlan({List<PlanStep> steps = const [], List<DomainEvent> events = const [], this.order = PlanOrder.canonical})
      : steps = List.unmodifiable(steps),
        events = List.unmodifiable(events);

  final List<PlanStep> steps;
  final List<DomainEvent> events;
  final PlanOrder order;

  Iterable<Effect> get effects => steps.whereType<EffectStep>().map((s) => s.effect);

  /// Steps in the order the engine applies them.
  List<PlanStep> get applyOrder {
    if (order == PlanOrder.asWritten) return steps;
    final indexed = [for (var i = 0; i < steps.length; i++) (i, steps[i])];
    indexed.sort((a, b) {
      final c = a.$2.phase.index.compareTo(b.$2.phase.index);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }

  /// Effect keys (non-cache effects) and event ids that occur more than once
  /// in this plan. DB §1.9: an effect key is unique per document, and an
  /// event id is the dedupe key of the v8 outbox (MM §7.1); a duplicate
  /// would be refused (`effect_done`) or dropped once keys become row ids.
  List<String> duplicateKeys() {
    final seen = <String>{};
    final dups = <String>[];
    for (final e in effects) {
      if (!e.isCache && !seen.add(e.key)) dups.add('$e');
    }
    for (final ev in events) {
      if (!seen.add(ev.id)) dups.add('$ev');
    }
    return dups;
  }

  /// Throws when the plan holds effects that need schema v8 while
  /// build.posting_ek is off ([postingEk]).
  void checkSchema({required bool postingEk}) {
    if (postingEk) return;
    for (final e in effects) {
      if (v8OnlyJournals.contains(e.journal) || e.idPolicy is EffectKeyRowId) {
        throw StateError('$e needs build.posting_ek (schema v8)');
      }
    }
  }
}
