import 'package:flutter/material.dart';

import '../../core/design/design.dart';

/// Lets an empty/error state scroll instead of overflowing on short screens
/// (phones in landscape, tall filter bars).
class FillScroll extends StatelessWidget {
  const FillScroll({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: c.maxHeight.isFinite ? c.maxHeight : 0),
        child: child,
      ),
    ),
  );
}

/// Content width from which staff lists switch from list rows to table
/// columns (`dd-table`).
const double staffTableMinWidth = 840;

/// Dream UI card surface (`dd-card`, clipped, no shadow) that can fill its
/// parent (`dd-fill`), unlike [DdCard] which sizes to its content.
class StaffPanel extends StatelessWidget {
  const StaffPanel({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DdRadius.borderLg,
        border: Border.all(color: c.borderDefault),
      ),
      child: ClipRRect(
        borderRadius: DdRadius.borderLg,
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }
}

/// Filter bar at the top of a table card (`dd-filterbar`): padding 12/16,
/// bottom hairline.
class StaffFilterBar extends StatelessWidget {
  const StaffFilterBar({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.dd.colors.borderSubtle)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
      child: child,
    ),
  );
}

/// One table column: a fixed [width] or a [flex] share; [numeric] aligns
/// right.
class StaffCol {
  const StaffCol({this.flex = 1, this.width, this.numeric = false, this.center = false});
  final int flex;
  final double? width;
  final bool numeric;
  final bool center;

  Widget wrap(Widget child) {
    final aligned = Align(
      alignment: numeric
          ? AlignmentDirectional.centerEnd
          : (center ? Alignment.center : AlignmentDirectional.centerStart),
      child: child,
    );
    return width != null ? SizedBox(width: width, child: aligned) : Expanded(flex: flex, child: aligned);
  }
}

/// Table row laid out by [cols] (`dd-table` row / header): 12 px cell gap,
/// 16 px side padding.
class StaffTableRow extends StatelessWidget {
  const StaffTableRow({
    super.key,
    required this.cols,
    required this.cells,
    this.minHeight = DdSizesTokens.rowComfortable,
    this.onTap,
    this.header = false,
    this.background,
  });

  final List<StaffCol> cols;
  final List<Widget> cells;
  final double minHeight;
  final VoidCallback? onTap;
  final bool header;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    Widget row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: header ? DdSizesTokens.rowHeader : minHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s6),
        child: Row(
          children: [
            for (final (i, c) in cols.indexed) ...[
              if (i > 0) const SizedBox(width: DdSpace.s12),
              c.wrap(i < cells.length ? cells[i] : const SizedBox.shrink()),
            ],
          ],
        ),
      ),
    );
    if (header) {
      row = DefaultTextStyle.merge(
        style: dd.type.tableHead.copyWith(color: dd.colors.textSecondary),
        child: row,
      );
    }
    final bg = background ?? (header ? dd.colors.surface2 : null);
    if (bg != null) row = ColoredBox(color: bg, child: row);
    return onTap == null ? row : InkWell(onTap: onTap, child: row);
  }
}

/// Header cell text that keeps to one line.
class StaffHeadText extends StatelessWidget {
  const StaffHeadText(this.text, {super.key, this.align});
  final String text;
  final TextAlign? align;

  @override
  Widget build(BuildContext context) => Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: align);
}

/// Initials of a person name: first letters of the first two words.
String staffInitials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  final first = parts.first.characters.first;
  final second = parts.length > 1 ? parts[1].characters.first : '';
  return (first + second).toUpperCase();
}

/// `dd-avatar`: neutral circle with initials (24 sm, 32, 40 lg).
class StaffAvatar extends StatelessWidget {
  const StaffAvatar(this.name, {super.key, this.size = DdSizesTokens.avatarMd, this.muted = false});
  final String name;
  final double size;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: dd.colors.surface3, shape: BoxShape.circle),
      child: Text(
        size <= DdSizesTokens.avatarSm ? staffInitials(name).characters.first : staffInitials(name),
        style: dd.type.caption.copyWith(
          color: muted ? dd.colors.textDisabled : dd.colors.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// `stf-rank`: 24 px circle with a place number; first place on primary.
class StaffRank extends StatelessWidget {
  const StaffRank(this.rank, {super.key});
  final int rank;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final first = rank == 1;
    return Container(
      width: DdSizesTokens.avatarSm,
      height: DdSizesTokens.avatarSm,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: first ? dd.colors.primary : dd.colors.surface3, shape: BoxShape.circle),
      child: Text(
        '$rank',
        style: dd.type.caption.copyWith(
          color: first ? dd.colors.onPrimary : dd.colors.textSecondary,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// `stf-bar`: 6 px progress with the percent on the right.
class StaffProgress extends StatelessWidget {
  const StaffProgress({super.key, required this.value, required this.label, this.tone = DdTone.primary});
  final double value;
  final String label;
  final DdTone tone;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final color = switch (tone) {
      DdTone.success => dd.colors.successText,
      DdTone.warning => dd.colors.warningText,
      DdTone.danger => dd.colors.dangerText,
      _ => dd.colors.primary,
    };
    return Row(
      children: [
        Expanded(
          child: LinearProgressIndicator(
            value: value.clamp(0, 1).toDouble(),
            minHeight: DdSpace.s6,
            borderRadius: DdRadius.borderFull,
            color: color,
            backgroundColor: dd.colors.surface3,
          ),
        ),
        const SizedBox(width: DdSpace.s8),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: DdSpace.s40),
          child: Text(
            label,
            textAlign: TextAlign.end,
            style: dd.type.caption.copyWith(
              color: dd.colors.textPrimary,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

/// Popup menu row: 16 px icon and label (danger text for destructive items).
class StaffMenuRow extends StatelessWidget {
  const StaffMenuRow(this.icon, this.label, {super.key, this.danger = false});
  final DdIconData icon;
  final String label;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DdIcon(icon, size: DdSizesTokens.iconSm, color: danger ? c.dangerText : c.textSecondary),
        const SizedBox(width: DdSpace.s8),
        Flexible(
          child: Text(label, style: dd.type.body.copyWith(color: danger ? c.dangerText : c.textPrimary)),
        ),
      ],
    );
  }
}

/// Hairline between list rows.
class StaffDivider extends StatelessWidget {
  const StaffDivider({super.key});

  @override
  Widget build(BuildContext context) => Divider(height: 1, thickness: 1, color: context.dd.colors.borderSubtle);
}
