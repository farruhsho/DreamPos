import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/doc_number.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m14_shifts/domain/shift_logic.dart';
import 'shift_providers.dart';
import 'shift_widgets.dart';
import 'z_report.dart';

class ShiftHistoryView extends ConsumerStatefulWidget {
  const ShiftHistoryView({super.key});

  @override
  ConsumerState<ShiftHistoryView> createState() => _ShiftHistoryViewState();
}

class _ShiftHistoryViewState extends ConsumerState<ShiftHistoryView> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final loc = context.l10n;
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final rows = ref.watch(shiftHistoryProvider);
    final users = ref.watch(shiftUsersProvider).value ?? const <String, User>{};
    final all = ref.watch(sessionProvider)?.can(Perm.viewAllShifts) ?? false;
    final period = ref.watch(historyPeriodProvider);

    // `dd-filterbar`: period chips + «только мои»
    final filters = Wrap(
      spacing: DdSpace.s8,
      runSpacing: DdSpace.s8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (d, label) in [
          (7, loc.commonDaysCount(7)),
          (30, loc.commonDaysCount(30)),
          (90, loc.commonDaysCount(90)),
          (null, loc.commonAll),
        ])
          ChoiceChip(
            label: Text(label),
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            labelStyle: t.bodySm.copyWith(
              color: period == d ? c.primaryText : c.textPrimary,
              fontWeight: FontWeight.w500,
            ),
            side: BorderSide(color: period == d ? c.primary : c.borderDefault),
            selected: period == d,
            onSelected: (_) => ref.read(historyPeriodProvider.notifier).set(d),
          ),
        if (!all)
          Padding(
            padding: const EdgeInsets.only(left: DdSpace.s8),
            child: DdStatusPill(label: loc.shiftOnlyMine, tone: DdTone.info),
          ),
      ],
    );

    return LayoutBuilder(
      builder: (context, box) {
        // Master-detail from tablet width up (the report reads fine at ~380px).
        final wide = box.maxWidth >= 840;
        final list = AsyncView(
          value: rows,
          onRetry: () => ref.invalidate(shiftHistoryProvider),
          data: (items) {
            if (items.isEmpty) {
              return FillScroll(
                child: DdEmptyState(title: loc.shiftHistoryEmptyTitle, message: loc.shiftHistoryEmptyMessage),
              );
            }
            // Card hugs its rows instead of a tall empty panel under a short list.
            return Align(
              alignment: Alignment.topCenter,
              child: Container(
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: DdRadius.borderLg,
                  border: Border.all(color: c.borderDefault),
                ),
                child: ClipRRect(
                  borderRadius: DdRadius.borderLg,
                  child: Material(
                    color: c.surface,
                    child: LayoutBuilder(
                      builder: (context, lb) {
                        final table = lb.maxWidth >= 600;
                        final listView = ListView.builder(
                          shrinkWrap: true,
                          itemCount: items.length,
                          itemBuilder: (context, i) => _HistoryTile(
                            row: items[i],
                            users: users,
                            table: table,
                            last: i == items.length - 1,
                            selected: wide && items[i].shift.id == _selected,
                            onTap: () {
                              if (wide) {
                                setState(() => _selected = items[i].shift.id);
                              } else {
                                showZReportDialog(context, items[i].shift.id);
                              }
                            },
                          ),
                        );
                        if (!table) return listView;
                        final head = t.tableHead.copyWith(color: c.textSecondary);
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _HistoryLine(
                              header: true,
                              cells: [
                                Text(loc.commonShift, style: head),
                                Text(loc.shiftColOpened, style: head),
                                Text(loc.shiftColSales(Money.currency.symbol), textAlign: TextAlign.right, style: head),
                                Text(loc.shiftDifference, textAlign: TextAlign.right, style: head),
                              ],
                            ),
                            Flexible(child: listView),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            );
          },
        );
        final left = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            filters,
            const SizedBox(height: DdSpace.s12),
            Expanded(child: list),
          ],
        );
        if (!wide) return left;
        final pane = Container(
          decoration: BoxDecoration(
            color: c.surfaceOverlay,
            borderRadius: DdRadius.borderLg,
            border: Border.all(color: c.borderDefault),
          ),
          padding: const EdgeInsets.all(DdSpace.s20),
          child: _selected == null
              ? DdEmptyState(title: loc.shiftPickShift, message: loc.shiftPickShiftMessage)
              : ZReportPanel(key: ValueKey(_selected), shiftId: _selected!),
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 5, child: left),
            const SizedBox(width: DdSpace.s16),
            if (box.maxWidth >= 1100)
              SizedBox(width: DdSizesTokens.drawerWidth, child: pane)
            else
              Expanded(flex: 4, child: pane),
          ],
        );
      },
    );
  }
}

/// Columns of the history table: Смена | Открыта · кто | Продажи | Расхождение.
class _HistoryLine extends StatelessWidget {
  const _HistoryLine({required this.cells, this.header = false});
  final List<Widget> cells;
  final bool header;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: 150, child: cells[0]),
          const SizedBox(width: DdSpace.s12),
          Expanded(child: cells[1]),
          const SizedBox(width: DdSpace.s12),
          SizedBox(width: 130, child: Align(alignment: Alignment.centerRight, child: cells[2])),
          const SizedBox(width: DdSpace.s12),
          SizedBox(width: 110, child: Align(alignment: Alignment.centerRight, child: cells[3])),
        ],
      ),
    );
    if (!header) return row;
    return Container(
      height: DdSizesTokens.rowHeader,
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border(bottom: BorderSide(color: c.borderDefault)),
      ),
      child: row,
    );
  }
}

class _HistoryTile extends StatefulWidget {
  const _HistoryTile({
    required this.row,
    required this.users,
    required this.selected,
    required this.onTap,
    required this.table,
    required this.last,
  });
  final ShiftHistoryRow row;
  final Map<String, User> users;
  final bool selected;
  final VoidCallback onTap;
  final bool table;
  final bool last;

  @override
  State<_HistoryTile> createState() => _HistoryTileState();
}

class _HistoryTileState extends State<_HistoryTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final l = context.l10n;
    final s = widget.row.shift;
    final users = widget.users;
    final open = s.status == 'open';
    final diff = widget.row.difference;
    final who = [
      users[s.openedBy]?.name ?? '—',
      if (s.closedBy != null && s.closedBy != s.openedBy) users[s.closedBy]?.name ?? '—',
    ].join(' → ');
    final when = s.closedAt == null
        ? '${formatDateTime(s.openedAt)} — ${l.shiftNow}'
        : '${formatDateTime(s.openedAt)} — ${formatSameDayTime(s.openedAt, s.closedAt!)}';
    final muted = t.bodySm.copyWith(color: c.textTertiary);
    final number = Text(
      l.shiftNumber(docNo(s.number, s.deviceCode)),
      overflow: TextOverflow.ellipsis,
      style: t.bodyStrong.copyWith(color: c.textPrimary),
    );
    final pill = DdStatusPill(label: l.shiftStatusOpen, tone: DdTone.success);
    final Widget diffText = diff == null
        ? Text('—', style: t.numeric.copyWith(color: c.textTertiary))
        : diff == 0
        ? Text('0', style: t.numeric.copyWith(color: c.textTertiary))
        : Text(
            '${diff < 0 ? '−' : '+'}${Money.format(diff.abs(), withSymbol: !widget.table)}',
            style: t.numericStrong.copyWith(color: diff < 0 ? c.dangerText : c.warningText),
          );

    final Widget content;
    if (widget.table) {
      content = _HistoryLine(
        cells: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [number, if (open) ...[const SizedBox(height: DdSpace.s2), pill]],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(when, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.body.copyWith(color: c.textPrimary)),
              Text(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                Money.format(widget.row.salesTotal, withSymbol: false),
                style: t.numericStrong.copyWith(color: c.textPrimary),
              ),
              Text(l.commonReceiptsCount(widget.row.salesCount), style: muted),
            ],
          ),
          diffText,
        ],
      );
    } else {
      content = Padding(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: DdSpace.s8,
                    runSpacing: DdSpace.s2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [number, if (open) pill],
                  ),
                  const SizedBox(height: DdSpace.s2),
                  Text('$when\n$who', maxLines: 3, overflow: TextOverflow.ellipsis, style: muted),
                ],
              ),
            ),
            const SizedBox(width: DdSpace.s12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(Money.format(widget.row.salesTotal), style: t.numericStrong.copyWith(color: c.textPrimary)),
                Text(l.commonReceiptsCount(widget.row.salesCount), style: muted),
                if (diff != null) diff == 0 ? Text(l.shiftNoDifference, style: muted) : diffText,
              ],
            ),
          ],
        ),
      );
    }
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        // Highlight the row, but keep text colours (a fully purple row reads like a link).
        color: widget.selected
            ? c.primarySubtle
            : _hover
            ? c.surface3
            : c.surface,
        child: InkWell(
          onTap: widget.onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: DdSizesTokens.rowPos),
            padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
            alignment: Alignment.centerLeft,
            decoration: widget.last
                ? null
                : BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// "12:30" if same day as [a], otherwise full date-time.
String formatSameDayTime(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day ? formatTime(b) : formatDateTime(b);
