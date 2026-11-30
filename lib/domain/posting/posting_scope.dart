// One posting transaction (MM §5.1 steps 3–9, plan_engine §4.3).
//
// [PostingScope.run] opens the transaction; a posting started inside an
// active scope of the same database joins it as a nested transaction
// (drift savepoint) and hands its events to the parent only when it
// succeeds. Events are dispatched once, after the outermost scope commits;
// a rollback anywhere drops the events of the rolled-back part.
//
// A composite operation that wraps several postings must open the outer
// transaction with [PostingScope.run], not with a bare `db.transaction`:
// drift has no public probe for an enclosing transaction, so a scope under a
// bare transaction would dispatch when its savepoint is released, before the
// real commit. Composite callers move onto PostingScope with their document
// type (plan_engine §13.4).
import 'dart:async';

import '../../core/db/database.dart';
import 'event_outbox.dart';

/// Runs [body] in a database transaction (e.g. M03
/// `PermissionGuard.transaction`, which also restores approval grants
/// consumed by a transaction that failed).
typedef TransactionRunner = Future<T> Function<T>(Future<T> Function() body);

final class PostingScope {
  PostingScope._(this.db, this.parent);

  final AppDatabase db;

  /// The enclosing scope, null for the outermost one.
  final PostingScope? parent;

  /// Events added inside this scope (and merged from finished children).
  final EventOutbox events = EventOutbox();

  bool get isOutermost => parent == null;

  static final Object _key = Object();

  /// The active scope of [db], or null outside any posting.
  static PostingScope? current(AppDatabase db) {
    final s = Zone.current[_key];
    for (var p = s is PostingScope ? s : null; p != null; p = p.parent) {
      if (identical(p.db, db)) return p;
    }
    return null;
  }

  /// Runs [body] in a transaction opened by [transaction] (default:
  /// `db.transaction`). When the outermost scope commits, its events go to
  /// [bus]; a nested scope passes them to its parent instead.
  static Future<T> run<T>(
    AppDatabase db,
    Future<T> Function(PostingScope scope) body, {
    TransactionRunner? transaction,
    EventBus? bus,
  }) async {
    final parent = current(db);
    final scope = PostingScope._(db, parent);
    final tx = transaction ?? db.transaction;
    final result = await runZoned(() => tx(() => body(scope)), zoneValues: {_key: scope});
    if (parent != null) {
      parent.events.addAll(scope.events.events);
    } else if (bus != null && !scope.events.isEmpty) {
      await bus.dispatch(scope.events.events);
    }
    return result;
  }
}
