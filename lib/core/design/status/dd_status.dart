// Document status dictionary (UI §7.10 "Документ" rows, ПР-UI-12, XDOC-22,
// ST-14). Codes are the closed DATABASE_SCHEMA §1.8 enum values of the
// document `status` column; an unrecognised code (a newer build, §1.13)
// parses to [DdStatus.unknown] and shows a neutral «unknown» pill.
//
// No words here: lib/core/design does not know AppLocalizations. The label
// comes from lib/l10n/status_labels.dart (`statusLabel(l, s)`).
//
// Other §7.10 domains (receipt, parked cart, transfer, serial unit,
// subscription, sync conflict, approval, invoice, fiscal, shift) get their
// own enums later; sync states are DdSyncState (dd_sync_state.dart).
import 'package:flutter/material.dart';

import 'dd_tone.dart';

/// How a status is marked next to its word (UI §7.10 "Метка").
enum DdStatusMark {
  /// A 6 px dot in the tone colour (`dd-pill__dot`); dense tables.
  dot,

  /// A 14 px icon (`dd-pill .dd-icon`).
  icon,
}

/// Document status (DATABASE_SCHEMA §1.8 state machine).
enum DdStatus {
  draft('draft'),
  pendingApproval('pending_approval'),
  rejected('rejected'),
  cancelled('cancelled'),
  posted('posted'),
  reversed('reversed'),
  voided('voided'),

  /// Not a database value: any code this build does not know.
  unknown('unknown');

  const DdStatus(this.code);

  /// The database enum value (`documents.status`).
  final String code;

  /// Parses a database value; anything unrecognised (including the literal
  /// 'unknown', null-like or empty input) is [DdStatus.unknown].
  static DdStatus fromCode(String? code) {
    for (final s in values) {
      if (s != unknown && s.code == code) return s;
    }
    return unknown;
  }

  /// Tone and mark of this status.
  DdStatusSpec get spec => DdStatusSpec.of(this);
}

/// Tone and mark of a status (UI §7.10).
///
/// [icon] is a Material stand-in until the Lucide set is bundled (UI §6);
/// [lucide] keeps the canonical Lucide name for that switch.
@immutable
class DdStatusSpec {
  const DdStatusSpec({required this.tone, required this.mark, required this.icon, required this.lucide});

  final DdTone tone;
  final DdStatusMark mark;

  /// Icon for [DdStatusMark.icon] (TODO(lucide): replace with Lucide glyphs).
  final IconData icon;

  /// Canonical Lucide icon name from UI §7.10.
  final String lucide;

  /// Exhaustive: a new [DdStatus] value without a spec does not compile.
  static DdStatusSpec of(DdStatus s) => switch (s) {
    DdStatus.draft => const DdStatusSpec(
      tone: DdTone.neutral,
      mark: DdStatusMark.icon,
      icon: Icons.radio_button_unchecked,
      lucide: 'circle-dashed',
    ),
    DdStatus.pendingApproval => const DdStatusSpec(
      tone: DdTone.warning,
      mark: DdStatusMark.icon,
      icon: Icons.hourglass_empty,
      lucide: 'hourglass',
    ),
    DdStatus.rejected => const DdStatusSpec(
      tone: DdTone.danger,
      mark: DdStatusMark.icon,
      icon: Icons.close,
      lucide: 'x',
    ),
    DdStatus.cancelled => const DdStatusSpec(
      tone: DdTone.neutral,
      mark: DdStatusMark.icon,
      icon: Icons.cancel_outlined,
      lucide: 'circle-x',
    ),
    DdStatus.posted => const DdStatusSpec(
      tone: DdTone.success,
      mark: DdStatusMark.icon,
      icon: Icons.check,
      lucide: 'check',
    ),
    DdStatus.reversed => const DdStatusSpec(
      tone: DdTone.danger,
      mark: DdStatusMark.icon,
      icon: Icons.undo,
      lucide: 'undo-2',
    ),
    DdStatus.voided => const DdStatusSpec(
      tone: DdTone.neutral,
      mark: DdStatusMark.icon,
      icon: Icons.block,
      lucide: 'ban',
    ),
    DdStatus.unknown => const DdStatusSpec(
      tone: DdTone.neutral,
      mark: DdStatusMark.icon,
      icon: Icons.help_outline,
      lucide: 'circle-help',
    ),
  };

  @override
  bool operator ==(Object other) =>
      other is DdStatusSpec && other.tone == tone && other.mark == mark && other.icon == icon && other.lucide == lucide;

  @override
  int get hashCode => Object.hash(tone, mark, icon, lucide);
}
