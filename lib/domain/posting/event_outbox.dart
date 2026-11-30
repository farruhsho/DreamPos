// Domain events of a posting (MM §5.1 steps 7–9, §7.1 ПР-157, BL §0.4.9).
//
// v7 (no outbox_events table): events are buffered in the posting scope
// (lib/domain/posting/posting_scope.dart) inside the transaction and handed
// to the in-process [EventBus] after the outermost commit; a rollback drops
// them. Delivery is at-most-once and not persisted (OQ-E4-16). v8: an
// `outbox_events` row in the same transaction and a dispatcher with retries
// ([OutboxStore], TODO(E5)).
import 'dart:async';

import 'package:uuid/uuid.dart';

import '../../core/ids/effect_key.dart' show EffectKeyFormat;
import 'posting_diagnostics.dart';

const _uuid = Uuid();
final _namePattern = RegExp(r'^[a-z_]+(\.[a-z_]+)+$');

/// One domain event. [name] is an `EventNames` constant
/// (lib/core/events/event_names.dart, test/architecture/events_catalog_test).
final class DomainEvent {
  DomainEvent(this.name, {required this.docType, required this.docId, this.payload = const {}, this.step}) {
    if (!_namePattern.hasMatch(name)) throw ArgumentError.value(name, 'name', 'not an event name');
  }

  final String name;
  final String docType;
  final String docId;

  /// Ids and key amounts only, no personal data (MM §7.1).
  final Map<String, Object?> payload;

  /// Step of the document that emitted the event when it is not the posting
  /// itself: [reversalStep] for a void / reversal of the same document, which
  /// publishes the same event name (e.g. `stock.moved`) for the same
  /// document. Null = the posting (the MM §7.1 formula unchanged).
  final String? step;

  /// [step] of an in-place void / reversal (OQ-E4-42).
  static const String reversalStep = 'void';

  /// Deterministic id (MM §7.1): the dedupe key of the v8 outbox.
  /// A void / reversal step adds `:<step>`, so its events never share an id
  /// with the posting's (the v8 outbox would drop them as duplicates).
  String get id => _uuid.v5(
      EffectKeyFormat.namespace, step == null ? 'event:$docType:$docId:$name' : 'event:$docType:$docId:$name:$step');

  @override
  String toString() => step == null ? '$name($docType:$docId)' : '$name($docType:$docId:$step)';
}

/// The events of one posting scope, in the order they were added.
final class EventOutbox {
  final List<DomainEvent> _events = [];

  List<DomainEvent> get events => List.unmodifiable(_events);
  bool get isEmpty => _events.isEmpty;

  /// Buffers an event; it is dispatched after the outermost commit.
  void add(String name, {required String docType, required String docId, Map<String, Object?> payload = const {}}) =>
      _events.add(DomainEvent(name, docType: docType, docId: docId, payload: payload));

  void addEvent(DomainEvent e) => _events.add(e);
  void addAll(Iterable<DomainEvent> es) => _events.addAll(es);
  void clear() => _events.clear();
}

typedef EventSubscriber = FutureOr<void> Function(DomainEvent event);

/// In-process dispatcher of committed events (v7: no subscribers yet).
final class EventBus {
  final List<(String?, EventSubscriber)> _subs = [];

  /// Subscribes [handler] to [name], or to every event when [name] is null.
  /// Returns a function that removes the subscription.
  void Function() subscribe(EventSubscriber handler, {String? name}) {
    final entry = (name, handler);
    _subs.add(entry);
    return () => _subs.remove(entry);
  }

  /// Delivers [events] in order to the subscribers in registration order. A
  /// failing subscriber never undoes the document: its error is recorded in
  /// [PostingDiagnostics.subscriberFailures] and delivery continues.
  Future<void> dispatch(List<DomainEvent> events) async {
    for (final e in events) {
      for (final (name, handler) in List.of(_subs)) {
        if (name != null && name != e.name) continue;
        try {
          await handler(e);
        } catch (err, st) {
          PostingDiagnostics.subscriberFailures.add(SubscriberFailure(e.name, err, st));
        }
      }
    }
  }
}
