// Connection / sync state of the device (UI §7.7 `dd-sync`, §9.9 till strip,
// ПР-UI-28, OFF-8 / ST-10 / ST-11). One spec for the TopBar chip, the
// SYS-08 popover and the POS strip.
//
// The words come from lib/l10n/status_labels.dart (`syncStateLabel`); the
// queue count N is in documents, not sync_outbox rows.
import 'package:flutter/material.dart';

import 'dd_tone.dart';

/// The ten connection states of ПР-UI-28 (UI §7.7 table, same order).
enum DdSyncState {
  synced('synced'),
  pending('pending'),
  sending('sending'),
  offline('offline'),
  longOffline('long_offline'),
  licenseGrace('license_grace'),
  licenseRestricted('license_restricted'),
  error('error'),
  stopped('stopped'),
  conflict('conflict');

  const DdSyncState(this.code);

  /// Snake-case name used in specs and CSS (`dd-sync--long-offline`).
  final String code;

  /// The POS offline strip appears only after this long offline (§9.9).
  static const Duration offlineStripDelay = Duration(seconds: 60);

  /// No successful exchange for this long = [longOffline] (§7.7).
  static const Duration longOfflineThreshold = Duration(hours: 24);

  /// Display priority when several conditions hold (§7.7): a higher value
  /// wins. license_restricted > stopped > error > license_grace >
  /// long_offline > offline > conflict > sending > pending > synced.
  int get priority => switch (this) {
    DdSyncState.licenseRestricted => 9,
    DdSyncState.stopped => 8,
    DdSyncState.error => 7,
    DdSyncState.licenseGrace => 6,
    DdSyncState.longOffline => 5,
    DdSyncState.offline => 4,
    DdSyncState.conflict => 3,
    DdSyncState.sending => 2,
    DdSyncState.pending => 1,
    DdSyncState.synced => 0,
  };

  /// The one state the indicator shows for the active [conditions]
  /// ([synced] when none).
  static DdSyncState resolve(Iterable<DdSyncState> conditions) {
    var best = DdSyncState.synced;
    for (final s in conditions) {
      if (s.priority > best.priority) best = s;
    }
    return best;
  }

  /// Offline flavour by the time since the last successful exchange.
  static DdSyncState offlineFor(Duration sinceLastSuccess) =>
      sinceLastSuccess >= longOfflineThreshold ? longOffline : offline;

  /// Tone, icon and strip behaviour of this state.
  DdSyncSpec get spec => DdSyncSpec.of(this);
}

/// The till strip variant a state produces (§9.9; `dd-banner--strip`).
enum DdSyncStrip {
  /// Chip only (synced, pending, sending, error, stopped, conflict).
  none,

  /// `--offline` inverse strip, after [DdSyncState.offlineStripDelay];
  /// collapsible.
  offline,

  /// Warning strip with `triangle-alert`; not collapsible.
  longOffline,

  /// Warning strip with `clock`; not collapsible.
  licenseGrace,

  /// Warning strip with `lock`; not collapsible.
  licenseRestricted,
}

/// Look of a [DdSyncState] (UI §7.7 table).
///
/// [icon] is a Material stand-in until the Lucide set is bundled; [lucide]
/// keeps the canonical name.
@immutable
class DdSyncSpec {
  const DdSyncSpec({
    required this.tone,
    required this.icon,
    required this.lucide,
    this.filled = true,
    this.bordered = false,
    this.spinning = false,
    this.strip = DdSyncStrip.none,
  });

  /// Tone of the chip (and of the icon when not [filled]).
  final DdTone tone;

  /// TODO(lucide): replace with Lucide glyphs.
  final IconData icon;
  final String lucide;

  /// `*-subtle` chip background. False for synced: neutral text, only the
  /// icon is tinted (`success-text`).
  final bool filled;

  /// Emphasised `*-border` frame (long_offline, license_restricted).
  final bool bordered;

  /// Icon rotates (sending); static under reduced motion.
  final bool spinning;

  /// Till strip variant; [DdSyncStrip.none] = chip only.
  final DdSyncStrip strip;

  /// Whether the till shows a strip for this state.
  bool get showsPosStrip => strip != DdSyncStrip.none;

  /// Only the plain offline strip can be collapsed (§9.9).
  bool get stripCollapsible => strip == DdSyncStrip.offline;

  /// Whether the strip is visible after being offline for [offlineFor]
  /// (the offline strip waits [DdSyncState.offlineStripDelay]).
  bool showsStripAfter(Duration offlineFor) => switch (strip) {
    DdSyncStrip.none => false,
    DdSyncStrip.offline => offlineFor >= DdSyncState.offlineStripDelay,
    DdSyncStrip.longOffline || DdSyncStrip.licenseGrace || DdSyncStrip.licenseRestricted => true,
  };

  /// Exhaustive: a new [DdSyncState] without a spec does not compile.
  static DdSyncSpec of(DdSyncState s) => switch (s) {
    DdSyncState.synced => const DdSyncSpec(
      tone: DdTone.success,
      icon: Icons.cloud_done_outlined,
      lucide: 'cloud-check',
      filled: false,
    ),
    DdSyncState.pending => const DdSyncSpec(tone: DdTone.info, icon: Icons.sync, lucide: 'refresh-cw'),
    DdSyncState.sending => const DdSyncSpec(tone: DdTone.info, icon: Icons.sync, lucide: 'refresh-cw', spinning: true),
    DdSyncState.offline => const DdSyncSpec(
      tone: DdTone.warning,
      icon: Icons.cloud_off_outlined,
      lucide: 'cloud-off',
      strip: DdSyncStrip.offline,
    ),
    DdSyncState.longOffline => const DdSyncSpec(
      tone: DdTone.warning,
      icon: Icons.warning_amber_rounded,
      lucide: 'triangle-alert',
      bordered: true,
      strip: DdSyncStrip.longOffline,
    ),
    DdSyncState.licenseGrace => const DdSyncSpec(
      tone: DdTone.warning,
      icon: Icons.schedule,
      lucide: 'clock',
      strip: DdSyncStrip.licenseGrace,
    ),
    DdSyncState.licenseRestricted => const DdSyncSpec(
      tone: DdTone.warning,
      icon: Icons.lock_outline,
      lucide: 'lock',
      bordered: true,
      strip: DdSyncStrip.licenseRestricted,
    ),
    DdSyncState.error => const DdSyncSpec(tone: DdTone.danger, icon: Icons.sync_problem, lucide: 'cloud-alert'),
    DdSyncState.stopped => const DdSyncSpec(
      tone: DdTone.warning,
      icon: Icons.pause_circle_outline,
      lucide: 'circle-pause',
    ),
    DdSyncState.conflict => const DdSyncSpec(
      tone: DdTone.danger,
      icon: Icons.warning_amber_rounded,
      lucide: 'triangle-alert',
    ),
  };

  @override
  bool operator ==(Object other) =>
      other is DdSyncSpec &&
      other.tone == tone &&
      other.icon == icon &&
      other.lucide == lucide &&
      other.filled == filled &&
      other.bordered == bordered &&
      other.spinning == spinning &&
      other.strip == strip;

  @override
  int get hashCode => Object.hash(tone, icon, lucide, filled, bordered, spinning, strip);
}
