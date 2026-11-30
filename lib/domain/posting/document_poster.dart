// The posting engine (CANON §5 «один движок», MM §5.1, BL §0.4.2, SA §3.3).
//
// One command = one [PostingScope] (one transaction):
//   1. «already posted?»  [DocumentPoster.findExisting] — a repeat of the
//      same command returns the posted document: no guards, no writes, no
//      audit, no events (SA ПР-104, plan_engine §7);
//   2. guards             [GuardChain.requireAll] (permission → tariff →
//      period → register binding);
//   3. state + validation [DocumentPoster.load], [DocumentPoster.validate]
//      (same order and messages as the service it replaces);
//   4. numbers            [DocumentPoster.allocateNumbers];
//   5. plan (pure)        [DocumentPoster.plan] → rows, effects, audit, events;
//   6. apply              rows by the poster, effects by the journal writers,
//                         audit through [AuditWriter] — all in the transaction;
//   7. commit, then the events go to the [EventBus] (outermost scope only).
// Any exception rolls back everything: no row, no audit, no event.
import '../../core/db/database.dart';
import '../../core/ids/effect_key.dart';
import 'audit_writer.dart';
import 'command_context.dart';
import 'effects.dart';
import 'event_outbox.dart';
import 'flags.dart';
import 'posting_diagnostics.dart';
import 'posting_guard.dart';
import 'posting_plan.dart';
import 'posting_registry.dart';
import 'posting_scope.dart';

/// State of one command while it is being posted.
final class PostingRun {
  PostingRun._(this.db, this.ctx, this.scope, this.registry, this.stepAt);

  final AppDatabase db;
  final CommandContext ctx;
  final PostingScope scope;
  final PostingRegistry registry;

  /// The moment of this command, captured once (STK-4: the effect date is
  /// the step moment, never the document date).
  final DateTime stepAt;

  /// Events of the scope (dispatched after the outermost commit).
  EventOutbox get events => scope.events;

  /// Primary key of the row [e] writes on this database.
  String rowIdOf(Effect e) => switch (e.idPolicy) {
        RandomRowId() => newId(),
        LegacyRowId(:final kind, :final sourceId) => legacyEffectId(kind, sourceId),
        CommandRowId() => ctx.commandId ?? (throw StateError('$e: the command has no commandId')),
        EffectKeyRowId() => registry.postingEk && db.schemaVersion >= kPostingEkMinSchema
            ? e.key
            : throw StateError('$e: effect-key ids need build.posting_ek on schema v$kPostingEkMinSchema'),
      };
}

/// Posts one document type. Implemented by the owner module of the
/// document (lib/modules/mNN_*/domain), which also owns its tables.
abstract class DocumentPoster<C, S, R> {
  const DocumentPoster();

  /// Registry document type (table name).
  String get docType;

  /// The posted result of this command when it was already posted (same
  /// `commandId`), else null. Runs first in the transaction.
  Future<R?> findExisting(C cmd, PostingRun run) async => null;

  /// Permissions and the document the guards check.
  Future<GuardRequirement> requirement(C cmd, PostingRun run);

  /// Reads everything the command needs (no writes).
  Future<S> load(C cmd, PostingRun run);

  /// Business checks; throws `BusinessException`.
  Future<void> validate(C cmd, S state, PostingRun run) async {}

  /// Document numbers (`db.nextNumber`), at the point the legacy service
  /// takes them.
  Future<Map<String, int>> allocateNumbers(C cmd, S state, PostingRun run) async => const {};

  /// The plan: pure function of its arguments.
  PostingPlan plan(C cmd, S state, Map<String, int> numbers, PostingRun run);

  /// Writes one row of the document itself.
  Future<void> writeRow(RowWrite row, PostingRun run);

  /// The command's return value, read after the plan was applied.
  Future<R> result(C cmd, S state, PostingPlan plan, PostingRun run);
}

final class PostingEngine {
  PostingEngine(this.db, {PostingRegistry? registry}) : registry = registry ?? PostingRegistry.of(db) {
    assertPostingEkSupported(db.schemaVersion, enabled: this.registry.postingEk);
  }

  final AppDatabase db;
  final PostingRegistry registry;

  /// Posts [cmd] with [poster] (see the file comment for the steps).
  Future<R> post<C, S, R>(DocumentPoster<C, S, R> poster, C cmd, CommandContext ctx) =>
      PostingScope.run(db, (scope) async {
        final run = PostingRun._(db, ctx, scope, registry, ctx.now ?? DateTime.now());
        final existing = await poster.findExisting(cmd, run);
        if (existing != null) {
          PostingDiagnostics.replays++;
          return existing;
        }
        await registry.guards.requireAll(await poster.requirement(cmd, run), ctx);
        final state = await poster.load(cmd, run);
        await poster.validate(cmd, state, run);
        final numbers = await poster.allocateNumbers(cmd, state, run);
        final plan = poster.plan(cmd, state, numbers, run);
        await apply(plan, poster, run);
        return poster.result(cmd, state, plan, run);
      }, transaction: registry.transaction, bus: registry.bus);

  /// Runs a composite operation (several commands in one transaction, e.g.
  /// receiving a purchase order, completing a count with pending values, a
  /// warranty replacement) in one posting scope: postings inside it join
  /// its transaction, and their events are dispatched once, after it
  /// commits (posting_scope.dart: never under a bare `db.transaction`).
  Future<T> scope<T>(Future<T> Function() body) =>
      PostingScope.run(db, (_) => body(), transaction: registry.transaction, bus: registry.bus);

  /// Applies [plan] in its apply order and buffers its events. Must run
  /// inside the scope of [run].
  Future<void> apply(PostingPlan plan, DocumentPoster<Object?, Object?, Object?> poster, PostingRun run) async {
    plan.checkSchema(postingEk: registry.postingEk);
    // Debug/test builds: every effect key and event id of a plan is unique
    // (release builds skip the check; v7 row ids do not depend on keys).
    assert(() {
      final dups = plan.duplicateKeys();
      if (dups.isNotEmpty) throw StateError('${poster.docType}: duplicate effect keys / event ids in one plan: $dups');
      return true;
    }());
    final audit = AuditWriter(db);
    for (final step in plan.applyOrder) {
      switch (step) {
        case RowWrite():
          await poster.writeRow(step, run);
        case EffectStep(:final effect):
          await registry.writerFor(effect.journal).apply(effect, run);
        case AuditStep(:final record):
          await audit.record(record);
      }
    }
    run.events.addAll(plan.events);
  }
}
