import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m16_staff/domain/staff_logic.dart';
import 'staff_providers.dart';
import 'staff_widgets.dart';

/// Columns of the wide audit table: time, who, action, details.
const _cols = [StaffCol(width: 136), StaffCol(flex: 3), StaffCol(flex: 4), StaffCol(flex: 7)];

/// Action journal (STF-19): one card with the filter bar; a compact table
/// from 840 px, list rows below.
class AuditTab extends ConsumerStatefulWidget {
  const AuditTab({super.key});

  @override
  ConsumerState<AuditTab> createState() => _AuditTabState();
}

class _AuditTabState extends ConsumerState<AuditTab> {
  String? _userId;
  String? _group;
  late DateTimeRange _range = _defaultRange();

  static DateTimeRange _defaultRange() {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    return DateTimeRange(start: today.subtract(const Duration(days: 6)), end: today);
  }

  AuditFilter get _filter => AuditFilter(
    userId: _userId,
    group: _group,
    from: _range.start,
    to: DateTime(_range.end.year, _range.end.month, _range.end.day + 1),
  );

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _range,
    );
    if (r != null) setState(() => _range = r);
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final users = ref.watch(staffUsersProvider).value ?? const <User>[];
    final byId = {for (final u in users) u.id: u};
    final entries = ref.watch(auditProvider(_filter));

    final rangeButton = OutlinedButton.icon(
      onPressed: _pickRange,
      icon: const DdIcon(DdIcons.calendar, size: DdSizesTokens.iconSm),
      label: Text(
        '${formatDate(_range.start)} — ${formatDate(_range.end)}',
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      ),
    );
    // Filter-bar selects (`dd-select--sm`): no visible label, as in the
    // canvas; the "all" item names the filter, the label is for screen
    // readers.
    final pickers = [
      Semantics(
        label: l.commonEmployee,
        child: DropdownButtonFormField<String?>(
          isExpanded: true,
          isDense: true,
          initialValue: _userId,
          decoration: const InputDecoration(isDense: true),
          items: [
            DropdownMenuItem(value: null, child: Text(l.staffAllEmployees)),
            for (final u in users)
              DropdownMenuItem(
                value: u.id,
                child: Text(u.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setState(() => _userId = v),
        ),
      ),
      Semantics(
        label: l.staffActionLabel,
        child: DropdownButtonFormField<String?>(
          isExpanded: true,
          isDense: true,
          initialValue: _group,
          decoration: const InputDecoration(isDense: true),
          items: [
            DropdownMenuItem(value: null, child: Text(l.staffAllActions)),
            for (final e in auditGroupsOf(l).entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) => setState(() => _group = v),
        ),
      ),
    ];
    // Phone: full-width period, then both pickers side by side.
    final filters = LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 600) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              rangeButton,
              const SizedBox(height: DdSpace.s8),
              Row(
                children: [
                  Expanded(child: pickers[0]),
                  const SizedBox(width: DdSpace.s8),
                  Expanded(child: pickers[1]),
                ],
              ),
            ],
          );
        }
        return Wrap(
          spacing: DdSpace.s12,
          runSpacing: DdSpace.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            rangeButton,
            for (final p in pickers) ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: p),
          ],
        );
      },
    );

    return StaffPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StaffFilterBar(child: filters),
          Expanded(
            child: AsyncView(
              value: entries,
              onRetry: () => ref.invalidate(auditProvider(_filter)),
              data: (list) {
                if (list.isEmpty) {
                  return FillScroll(
                    child: Center(
                      child: DdEmptyState(
                        kind: DdEmptyKind.noResults,
                        title: l.staffNoRecords,
                        message: l.staffNoRecordsHint,
                      ),
                    ),
                  );
                }
                String who(AuditEntry a) => a.userId == null ? l.staffSystem : (byId[a.userId]?.name ?? '—');
                String details(AuditEntry a) =>
                    (a.details ?? '').isEmpty ? '' : auditDetailsText(a.action, a.details, l);
                return LayoutBuilder(
                  builder: (context, box) {
                    final table = box.maxWidth >= staffTableMinWidth;
                    final caption = dd.type.caption.copyWith(color: c.textTertiary);
                    final rows = ListView.separated(
                      itemCount: list.length,
                      separatorBuilder: (_, _) => const StaffDivider(),
                      itemBuilder: (context, i) {
                        final a = list[i];
                        final warn = auditIsWarning(a.action);
                        final icon = DdIcon(
                          warn ? DdIcons.alertTriangle : _auditIcon(a.action),
                          size: DdSizesTokens.iconSm,
                          color: warn ? c.warningText : c.textTertiary,
                        );
                        final label = Text(auditLabel(a.action, l), style: dd.type.body.copyWith(color: c.textPrimary));
                        if (table) {
                          return StaffTableRow(
                            cols: _cols,
                            minHeight: DdSizesTokens.rowCompact,
                            cells: [
                              Text(formatDateTime(a.at), style: dd.type.numeric.copyWith(color: c.textSecondary)),
                              Text(
                                who(a),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: dd.type.body.copyWith(color: a.userId == null ? c.textTertiary : c.textPrimary),
                              ),
                              Row(
                                children: [
                                  icon,
                                  const SizedBox(width: DdSpace.s8),
                                  Flexible(child: label),
                                ],
                              ),
                              Text(
                                details(a),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: dd.type.bodySm.copyWith(color: c.textSecondary),
                              ),
                            ],
                          );
                        }
                        // Phone: `dd-list-item` with the date in the meta line.
                        final d = details(a);
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: DdSpace.s2),
                                child: icon,
                              ),
                              const SizedBox(width: DdSpace.s12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    label,
                                    Text(
                                      [formatDateTime(a.at), who(a), if (d.isNotEmpty) d].join(' · '),
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: caption,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (list.length >= auditLimit)
                          DdBanner(
                            strip: true,
                            variant: DdBannerVariant.warning,
                            message: l.staffAuditLimit('$auditLimit'),
                          ),
                        if (table) ...[
                          StaffTableRow(
                            header: true,
                            cols: _cols,
                            cells: [
                              StaffHeadText(l.commonTime),
                              StaffHeadText(l.commonEmployee),
                              StaffHeadText(l.staffActionLabel),
                              StaffHeadText(l.staffColDetails),
                            ],
                          ),
                          const StaffDivider(),
                        ],
                        Expanded(child: rows),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Per-group icon so the journal can be scanned by kind of action.
DdIconData _auditIcon(String action) {
  final group = action.split('.').first;
  return switch (group) {
    'auth' => DdIcons.logIn,
    'sale' => switch (action) {
      'sale.return' => DdIcons.undo2,
      'sale.discount' => DdIcons.percent,
      _ => DdIcons.receiptText,
    },
    'pos' => DdIcons.cart,
    'discount' => DdIcons.percent,
    'shift' => DdIcons.clock,
    'cash' => DdIcons.banknote,
    'stock' || 'inventory' => DdIcons.package,
    'user' => DdIcons.user,
    'time' => DdIcons.timer,
    'product' => DdIcons.tag,
    'debt' => DdIcons.wallet,
    'bonus' => DdIcons.gift,
    'customer' => DdIcons.users,
    'supplier' || 'po' => DdIcons.truck,
    'promotion' => DdIcons.megaphone,
    'settings' => DdIcons.settings,
    'backup' => DdIcons.archive,
    _ => DdIcons.history,
  };
}
