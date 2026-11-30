import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m17_analytics/data/period.dart';
import '../report_providers.dart';

/// Button showing the current period; opens a menu of presets and a
/// date-range picker for "Произвольный".
class PeriodButton extends ConsumerWidget {
  const PeriodButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final period = ref.watch(reportPeriodProvider);
    final compact = MediaQuery.sizeOf(context).width < DdBreakpoints.tablet;
    // `dd-period__presets`: a caption, then 32 px items; the active preset is
    // `primary-subtle` with a trailing check.
    Widget presetItem(PeriodPreset p) {
      final active = period.preset == p;
      return MenuItemButton(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(184, DdSizesTokens.controlSm)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: DdSpace.s8)),
          shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: DdRadius.borderSm)),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (active) return c.primarySubtle;
            if (states.contains(WidgetState.hovered) || states.contains(WidgetState.focused)) {
              return c.surface2;
            }
            return null;
          }),
          foregroundColor: WidgetStatePropertyAll(active ? c.primaryText : c.textPrimary),
          textStyle: WidgetStatePropertyAll(active ? dd.type.label : dd.type.bodySm),
        ),
        trailingIcon: active
            ? DdIcon(DdIcons.check, size: DdSizesTokens.iconSm, color: c.primaryText)
            : const SizedBox(width: DdSizesTokens.iconSm),
        onPressed: () async {
          if (p == PeriodPreset.custom) {
            await pickCustomPeriod(context, ref);
          } else {
            ref.read(reportPeriodProvider.notifier).preset(p);
          }
        },
        child: Padding(
          padding: const EdgeInsets.only(right: DdSpace.s16),
          child: Text(p == PeriodPreset.custom ? l.repPeriodCustomMenu : p.labelIn(l)),
        ),
      );
    }

    return MenuAnchor(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surfaceRaised),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(DdSpace.s8)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: DdRadius.borderLg, side: BorderSide(color: c.borderDefault)),
        ),
      ),
      builder: (context, ctl, _) => compact
          ? DdIconButton(
              key: const ValueKey('period-button'),
              outline: true,
              tooltip: l.repPeriodTooltip(period.labelIn(l)),
              icon: Icons.calendar_today_outlined, // lucide: calendar
              onPressed: () => ctl.isOpen ? ctl.close() : ctl.open(),
            )
          : DdButton(
              key: const ValueKey('period-button'),
              variant: DdButtonVariant.secondary,
              onPressed: () => ctl.isOpen ? ctl.close() : ctl.open(),
              icon: Icons.calendar_today_outlined, // lucide: calendar
              trailingIcon: Icons.expand_more, // lucide: chevron-down
              label: period.labelIn(l),
            ),
      menuChildren: [
        Padding(
          padding: const EdgeInsets.fromLTRB(DdSpace.s8, DdSpace.s4, DdSpace.s8, DdSpace.s4),
          child: Text(l.commonPeriod, style: dd.type.caption.copyWith(color: c.textTertiary)),
        ),
        for (final p in PeriodPreset.values) presetItem(p),
      ],
    );
  }
}

Future<void> pickCustomPeriod(BuildContext context, WidgetRef ref) async {
  final l = context.l10n;
  final cur = ref.read(reportPeriodProvider);
  final now = DateTime.now();
  final last = cur.end.subtract(const Duration(seconds: 1));
  final r = await showDateRangePicker(
    context: context,
    firstDate: DateTime(2015),
    lastDate: DateTime(now.year, now.month, now.day),
    initialDateRange: DateTimeRange(
      start: cur.start.isAfter(now) ? now : cur.start,
      end: last.isAfter(now) ? now : last,
    ),
    helpText: l.repPickPeriod,
    saveText: l.commonApply,
    cancelText: l.commonCancel,
    confirmText: l.commonApply,
    fieldStartLabelText: l.repFrom,
    fieldEndLabelText: l.repTo,
  );
  if (r != null) ref.read(reportPeriodProvider.notifier).set(ReportPeriod.days(r.start, r.end));
}
