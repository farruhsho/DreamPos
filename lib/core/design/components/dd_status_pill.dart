import 'package:flutter/material.dart';

import '../status/dd_status.dart';
import '../status/dd_tone.dart';
import '../tokens/dd_tokens.g.dart';
import '../theme/dd_theme.dart';

/// Status word with a dot or a 14 px icon, never colour alone (UI §7.5,
/// §7.10). The row background never changes with status.
///
/// The word comes in as [label] (from `statusLabel(l10n, status)`); the
/// tone and mark come from [DdStatusSpec] or are passed directly.
class DdStatusPill extends StatelessWidget {
  const DdStatusPill({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
  });

  /// Pill for a dictionary status: tone and mark from [DdStatus.spec].
  /// [dense] forces dot + word (dense tables).
  factory DdStatusPill.status(
    DdStatus status, {
    Key? key,
    required String label,
    bool dense = false,
  }) {
    final DdStatusSpec spec = status.spec;
    return DdStatusPill(
      key: key,
      label: label,
      tone: spec.tone,
      icon: dense || spec.mark == DdStatusMark.dot ? null : spec.icon,
    );
  }

  final String label;
  final DdTone tone;

  /// `null` draws a 6 px dot instead.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final DdToneColors tc = tone.colors(context.dd.colors);
    return Semantics(
      container: true,
      label: label,
      excludeSemantics: true,
      child: Container(
        // `.dd-pill`: 24 high, padding 8 start / 12 end.
        constraints: const BoxConstraints(minHeight: 24),
        padding: const EdgeInsetsDirectional.fromSTEB(
          DdSpace.s8,
          DdSpace.s2,
          DdSpace.s12,
          DdSpace.s2,
        ),
        decoration: BoxDecoration(
          color: tc.subtle,
          border: Border.all(color: tc.border),
          borderRadius: DdRadius.borderFull,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null)
              Icon(icon, size: DdSizesTokens.iconXs, color: tc.text)
            else
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: tc.text,
                  shape: BoxShape.circle,
                ),
              ),
            const SizedBox(width: DdSpace.s6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.dd.type.caption.copyWith(color: tc.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
