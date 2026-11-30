import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import '../../l10n/l10n.dart';
import '../../modules/m09_returns/domain/sales_logic.dart';

class _Opt<T> {
  const _Opt(this.value);
  final T? value;
}

/// Compact dropdown "chip" used in filter bars: «Статус: Все ▾».
class FilterMenu<T> extends StatelessWidget {
  const FilterMenu({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onSelected,
    this.icon,
    this.valueLabel,
  });

  final String label;
  final T? value;

  /// (value, title); a null value means "all".
  final List<(T?, String)> options;
  final ValueChanged<T?> onSelected;
  final DdIconData? icon;

  /// Overrides the shown value text.
  final String? valueLabel;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType ty = context.dd.type;
    final current = valueLabel ?? options.firstWhere((o) => o.$1 == value, orElse: () => (null, options.first.$2)).$2;
    final active = value != null;
    final Color fg = active ? c.primaryText : c.textPrimary;
    // `dd-chip` (32 high, full radius) with a chevron; the active filter
    // is primary-subtle with a primary border.
    return PopupMenuButton<_Opt<T>>(
      tooltip: label,
      onSelected: (o) => onSelected(o.value),
      itemBuilder: (_) => [
        for (final o in options)
          CheckedPopupMenuItem<_Opt<T>>(value: _Opt(o.$1), checked: o.$1 == value, child: Text(o.$2)),
      ],
      child: Container(
        height: DdSizesTokens.controlSm,
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
        decoration: BoxDecoration(
          color: active ? c.primarySubtle : c.surface,
          borderRadius: DdRadius.borderFull,
          border: Border.all(color: active ? c.primary : c.borderDefault),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              DdIcon(icon!, size: DdSizesTokens.iconSm, color: active ? c.primaryText : c.textSecondary),
              const SizedBox(width: DdSpace.s6),
            ],
            Text('$label: ', style: ty.bodySm.copyWith(color: active ? c.primaryText : c.textSecondary)),
            Text(current, style: ty.bodySm.copyWith(color: fg, fontWeight: FontWeight.w500)),
            const SizedBox(width: DdSpace.s4),
            DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconXs, color: active ? c.primaryText : c.textTertiary),
          ],
        ),
      ),
    );
  }
}

/// Period selector with a custom date range option.
class PeriodMenu extends StatelessWidget {
  const PeriodMenu({super.key, required this.period, required this.custom, required this.onChanged});
  final Period period;
  final DateSpan? custom;
  final void Function(Period, DateSpan?) onChanged;

  @override
  Widget build(BuildContext context) => FilterMenu<Period>(
    label: context.l10n.commonPeriod,
    icon: DdIcons.calendar,
    value: period,
    valueLabel: periodTitle(period, custom, context.l10n),
    options: [for (final p in Period.values) (p, p.labelIn(context.l10n))],
    onSelected: (p) async {
      if (p == null) return;
      if (p != Period.custom) return onChanged(p, null);
      final now = DateTime.now();
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: DateTime(now.year, now.month, now.day),
        initialDateRange: custom?.from == null
            ? null
            : DateTimeRange(start: custom!.from!, end: custom!.to!.subtract(const Duration(days: 1))),
        helpText: context.l10n.salesPickPeriod,
        saveText: context.l10n.commonDone,
      );
      if (r == null) return;
      onChanged(
        Period.custom,
        DateSpan(
          DateTime(r.start.year, r.start.month, r.start.day),
          DateTime(r.end.year, r.end.month, r.end.day).add(const Duration(days: 1)),
        ),
      );
    },
  );
}
