/// In-memory diagnostics of the posting engine (no table on v7): guard
/// decisions recorded in report mode, failures of after-commit event
/// subscribers and idempotent repeats. Tests read and [reset] it.
abstract final class PostingDiagnostics {
  static final List<GuardReport> guardReports = [];
  static final List<SubscriberFailure> subscriberFailures = [];

  /// Commands answered from an already posted document (idempotent repeat).
  static int replays = 0;

  static void reset() {
    guardReports.clear();
    subscriberFailures.clear();
    replays = 0;
  }
}

/// A guard refusal that report mode let through.
final class GuardReport {
  const GuardReport({required this.guard, required this.docType, this.docId, required this.code, required this.message});
  final String guard;
  final String docType;
  final String? docId;
  final String? code;
  final String message;

  @override
  String toString() => '$guard $docType/$docId: $code $message';
}

/// An event subscriber that threw after the commit.
final class SubscriberFailure {
  const SubscriberFailure(this.eventName, this.error, this.stackTrace);
  final String eventName;
  final Object error;
  final StackTrace stackTrace;
}
