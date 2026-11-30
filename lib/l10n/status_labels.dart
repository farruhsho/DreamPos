// Status words for the Dream UI dictionaries (UI §7.10, §7.7, §9.9).
//
// lib/core/design has no l10n, so this app adapter maps DdStatus /
// DdSyncState to ARB getters with exhaustive switches: a new value without
// a translation does not compile. Components get the ready string (`label:`).
import '../core/design/status/dd_status.dart';
import '../core/design/status/dd_sync_state.dart';
import 'gen/app_localizations.dart';

/// The word of a document status («Проведён»).
String statusLabel(AppLocalizations l, DdStatus s) => switch (s) {
  DdStatus.draft => l.designStatusDraft,
  DdStatus.pendingApproval => l.designStatusPendingApproval,
  DdStatus.rejected => l.designStatusRejected,
  DdStatus.cancelled => l.designStatusCancelled,
  DdStatus.posted => l.designStatusPosted,
  DdStatus.reversed => l.designStatusReversed,
  DdStatus.voided => l.designStatusVoided,
  DdStatus.unknown => l.designStatusUnknown,
};

/// The text of the sync indicator (UI §7.7, exact texts).
///
/// [count] is the number of documents (pending, sending, offline, conflict);
/// for [DdSyncState.sending] a zero count means receiving («Получение»).
/// [date] is the formatted license end date for [DdSyncState.licenseGrace]
/// ('—' when missing).
String syncStateLabel(AppLocalizations l, DdSyncState s, {int count = 0, String? date}) => switch (s) {
  DdSyncState.synced => l.designSyncSynced,
  DdSyncState.pending => l.designSyncPending(count),
  DdSyncState.sending => count > 0 ? l.designSyncSending(count) : l.designSyncReceiving,
  DdSyncState.offline || DdSyncState.longOffline => l.designSyncOffline(count),
  DdSyncState.licenseGrace => l.designSyncLicenseGrace(date ?? '—'),
  DdSyncState.licenseRestricted => l.designSyncLicenseRestricted,
  DdSyncState.error => l.designSyncError,
  DdSyncState.stopped => l.designSyncStopped,
  DdSyncState.conflict => l.designSyncConflict(count),
};

/// The text of the till connection strip (UI §9.9), without its trailing
/// link/action (designSyncDetails / designSyncCheckConnection).
///
/// [time] is HH:MM of the first failed attempt (offline strip). Returns null
/// for [DdSyncStrip.none] and for the license strips, whose texts come from
/// SUBSCRIPTION_LOGIC with license dates.
String? syncStripLabel(AppLocalizations l, DdSyncStrip strip, {int count = 0, String time = ''}) => switch (strip) {
  DdSyncStrip.offline => l.designSyncStripOffline(time, count),
  DdSyncStrip.longOffline => l.designSyncStripLongOffline(count),
  DdSyncStrip.none || DdSyncStrip.licenseGrace || DdSyncStrip.licenseRestricted => null,
};
