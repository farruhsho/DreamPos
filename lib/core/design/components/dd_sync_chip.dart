import 'package:flutter/material.dart';

import '../status/dd_sync_state.dart';
import '../status/dd_tone.dart';
import '../tokens/dd_tokens.g.dart';
import 'dd_focus_ring.dart';
import '../theme/dd_density.dart';
import '../theme/dd_theme.dart';

/// Connection / sync chip (UI §7.7 `dd-sync`, ПР-UI-28). Always a word, never
/// an icon alone. The word ([label]) comes from `syncStateLabel(l10n, …)`.
class DdSyncChip extends StatefulWidget {
  const DdSyncChip({
    super.key,
    required this.label,
    required this.tone,
    required this.icon,
    this.spinning = false,
    this.filled = true,
    this.bordered = false,
    this.onTap,
  });

  /// Chip for a [DdSyncState]: tone, icon, fill, border and spin from
  /// [DdSyncSpec].
  factory DdSyncChip.state(
    DdSyncState state, {
    Key? key,
    required String label,
    VoidCallback? onTap,
  }) {
    final DdSyncSpec spec = state.spec;
    return DdSyncChip(
      key: key,
      label: label,
      tone: spec.tone,
      icon: spec.icon,
      spinning: spec.spinning,
      filled: spec.filled,
      bordered: spec.bordered,
      onTap: onTap,
    );
  }

  final String label;
  final DdTone tone;
  final IconData icon;

  /// Icon rotates (sending); static under reduced motion.
  final bool spinning;

  /// `*-subtle` background; false = neutral chip with a tinted icon.
  final bool filled;

  /// Emphasised `*-border` frame.
  final bool bordered;

  /// Opens the SYS-08 popover (or SET-33 for conflicts).
  final VoidCallback? onTap;

  @override
  State<DdSyncChip> createState() => _DdSyncChipState();
}

class _DdSyncChipState extends State<DdSyncChip>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(DdSyncChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final bool reduced = context.dd.motion.isReduced;
    if (widget.spinning && !reduced) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdToneColors tc = widget.tone.colors(c);
    // `.dd-sync`: neutral states (synced) have no fill and no frame, only
    // `text-secondary` words and the tinted icon (UI §7.7).
    final Color bg = widget.filled ? tc.subtle : Colors.transparent;
    final Color border = widget.bordered
        ? tc.border
        : (widget.filled ? tc.subtle : Colors.transparent);
    final Color fg = widget.filled ? tc.text : c.textSecondary;
    // 28 in the back office; 44 in the till header (touch target).
    final double height = (context.dd.density == DdDensity.pos)
        ? DdSizesTokens.controlLg
        : 28;
    Widget chip = Container(
      height: height,
      padding: const EdgeInsetsDirectional.only(
        start: DdSpace.s8,
        end: DdSpace.s12,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: DdRadius.borderFull,
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          RotationTransition(
            turns: _spin,
            child: Icon(
              widget.icon,
              size: DdSizesTokens.iconSm,
              color: tc.text,
            ),
          ),
          const SizedBox(width: DdSpace.s6),
          Flexible(
            child: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.dd.type.caption.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
    if (widget.onTap != null) {
      chip = DdFocusRing(
        radius: DdRadius.borderFull,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            customBorder: const StadiumBorder(),
            overlayColor: const WidgetStatePropertyAll<Color>(
              Colors.transparent,
            ),
            child: chip,
          ),
        ),
      );
    }
    return Semantics(
      container: true,
      button: widget.onTap != null,
      label: widget.label,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: chip,
    );
  }
}
