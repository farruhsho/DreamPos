// Warranty claim workflow rules (pure Dart).
import 'package:flutter/material.dart';

import '../../../core/design/design.dart';
import '../../../l10n/l10n.dart';

class WStatus {
  WStatus._();
  static const received = 'received';
  static const inRepair = 'in_repair';
  static const replaced = 'replaced';
  static const refunded = 'refunded';
  static const rejected = 'rejected';
  static const returnedToClient = 'returned_to_client';

  static const all = [received, inRepair, replaced, refunded, rejected, returnedToClient];
  static const open = [received, inRepair];
  static const resolved = [replaced, refunded, rejected];
}

/// received -> in_repair -> (replaced | refunded | rejected) -> returned_to_client
/// A claim may be decided straight from "received" (e.g. obvious defect).
const _transitions = <String, List<String>>{
  WStatus.received: [WStatus.inRepair, WStatus.replaced, WStatus.refunded, WStatus.rejected],
  WStatus.inRepair: [WStatus.replaced, WStatus.refunded, WStatus.rejected],
  WStatus.replaced: [WStatus.returnedToClient],
  WStatus.refunded: [WStatus.returnedToClient],
  WStatus.rejected: [WStatus.returnedToClient],
  WStatus.returnedToClient: [],
};

List<String> nextStatuses(String from) => _transitions[from] ?? const [];

bool canTransition(String from, String to) => nextStatuses(from).contains(to);

bool isClosed(String s) => s == WStatus.returnedToClient;

/// A resolution note is mandatory when the claim is decided.
bool resolutionRequired(String to) => WStatus.resolved.contains(to);

String warrantyStatusLabel(String s, [AppLocalizations? l]) {
  final t = l ?? L.current;
  return switch (s) {
    WStatus.received => t.warrantyStatusReceived,
    WStatus.inRepair => t.warrantyStatusInRepair,
    WStatus.replaced => t.warrantyStatusReplaced,
    WStatus.refunded => t.warrantyStatusRefunded,
    WStatus.rejected => t.warrantyStatusRejected,
    WStatus.returnedToClient => t.warrantyStatusReturned,
    _ => s,
  };
}

/// Label of the action button that moves a claim INTO [s].
String warrantyActionLabel(String s, [AppLocalizations? l]) {
  final t = l ?? L.current;
  return switch (s) {
    WStatus.inRepair => t.warrantyActionInRepair,
    WStatus.replaced => t.warrantyActionReplace,
    WStatus.refunded => t.warrantyActionRefund,
    WStatus.rejected => t.warrantyActionReject,
    WStatus.returnedToClient => t.warrantyActionReturn,
    _ => warrantyStatusLabel(s, t),
  };
}

/// Icon of the action that moves a claim INTO [s] (Lucide).
DdIconData warrantyActionIcon(String s) => switch (s) {
  WStatus.inRepair => DdIcons.wrench,
  WStatus.replaced => DdIcons.repeat,
  WStatus.refunded => DdIcons.undo,
  WStatus.rejected => DdIcons.x,
  WStatus.returnedToClient => DdIcons.userCheck,
  _ => DdIcons.circleDot,
};

/// Tone of a claim status pill (SRV-01): received neutral, in repair info,
/// replaced success, refunded warning, rejected danger, returned neutral.
DdTone warrantyStatusTone(String s) => switch (s) {
  WStatus.inRepair => DdTone.info,
  WStatus.replaced => DdTone.success,
  WStatus.refunded => DdTone.warning,
  WStatus.rejected => DdTone.danger,
  _ => DdTone.neutral,
};

/// Mark of a claim status pill; null = dot.
IconData? warrantyStatusMark(String s) => switch (s) {
  WStatus.inRepair => Icons.build_outlined, // lucide: wrench
  WStatus.replaced => Icons.repeat, // lucide: repeat
  WStatus.refunded => Icons.undo, // lucide: undo
  WStatus.rejected => Icons.close, // lucide: x
  WStatus.returnedToClient => Icons.lock_outline, // lucide: lock
  _ => null,
};

/// Status pill of a claim.
Widget warrantyStatusPill(String s, [AppLocalizations? l]) =>
    DdStatusPill(label: warrantyStatusLabel(s, l), tone: warrantyStatusTone(s), icon: warrantyStatusMark(s));

enum WarrantyState { none, active, expired }

/// Warranty state of a sold item at [now] (the whole last day counts).
WarrantyState warrantyState(DateTime? until, DateTime now) {
  if (until == null) return WarrantyState.none;
  final end = DateTime(until.year, until.month, until.day).add(const Duration(days: 1));
  return now.isBefore(end) ? WarrantyState.active : WarrantyState.expired;
}

/// Filter groups shown as chips in the list.
enum ClaimGroup {
  all(null),
  open(WStatus.open),
  inRepair([WStatus.inRepair]),
  resolved(WStatus.resolved),
  closed([WStatus.returnedToClient]);

  const ClaimGroup(this.statuses);
  final List<String>? statuses;

  String labelIn(AppLocalizations l) => switch (this) {
    ClaimGroup.all => l.commonAll,
    ClaimGroup.open => l.warrantyGroupOpen,
    ClaimGroup.inRepair => l.warrantyStatusInRepair,
    ClaimGroup.resolved => l.warrantyGroupResolved,
    ClaimGroup.closed => l.warrantyGroupClosed,
  };

  String get label => labelIn(L.current);
}
