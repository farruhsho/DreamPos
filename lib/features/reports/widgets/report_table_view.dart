import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../../core/design/design.dart';
import '../../../core/providers.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m17_analytics/data/report_table.dart';

/// Card with a sortable table and an export menu (CSV / PDF / print).
///
/// Dream UI table card: head (title, period subtitle, «Экспорт»), optional
/// filter bar ([header]), `dd-table` (40 px `surface-2` header, 44 px rows,
/// numbers right-aligned with tabular figures, `surface-2` totals row),
/// `dd-pagination` footer. On phones the rows become list items.
class ReportTableCard extends StatefulWidget {
  const ReportTableCard({
    super.key,
    required this.table,
    this.initialSort,
    this.initialAscending = false,
    this.pageSize = 50,
    this.emptyText,
    this.header,
  });

  final RTable table;
  final int? initialSort;
  final bool initialAscending;
  final int pageSize;
  /// Defaults to «Нет данных за период» in the UI language.
  final String? emptyText;

  /// Extra widget between the title and the table (filters, legend). Drawn
  /// full width under a 1 px line; give it its own padding
  /// ([ReportFilterBar], [TableNote]).
  final Widget? header;

  @override
  State<ReportTableCard> createState() => _ReportTableCardState();
}

class _ReportTableCardState extends State<ReportTableCard> {
  late int? _sort = widget.initialSort;
  late bool _asc = widget.initialAscending;
  late int _shown = widget.pageSize;
  final _hScroll = ScrollController();

  @override
  void dispose() {
    _hScroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ReportTableCard old) {
    super.didUpdateWidget(old);
    // Columns can change (cost columns hidden, product/category switch):
    // never keep a sort index that no longer exists.
    final s = _sort;
    if (s != null && s >= widget.table.columns.length) {
      _sort = widget.initialSort != null && widget.initialSort! < widget.table.columns.length
          ? widget.initialSort
          : null;
      _asc = widget.initialAscending;
    }
  }

  List<List<RCell>> get _sorted {
    final rows = [...widget.table.rows];
    final i = _sort;
    if (i == null || i >= widget.table.columns.length) return rows;
    rows.sort((a, b) {
      final Comparable<dynamic> x = a[i].sort ?? a[i].text;
      final Comparable<dynamic> y = b[i].sort ?? b[i].text;
      final c = x.compareTo(y);
      return _asc ? c : -c;
    });
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final table = widget.table;
    final rows = _sorted;
    final visible = rows.take(_shown).toList();
    final topLine = BorderSide(color: c.borderSubtle);
    return DdCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DdCardHeader(
            title: table.title,
            subtitle: table.subtitle,
            trailing: ExportMenu(table: table),
            padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s16, DdSpace.s20, DdSpace.s12),
          ),
          if (widget.header != null)
            DecoratedBox(
              decoration: BoxDecoration(border: Border(top: topLine)),
              child: widget.header,
            ),
          if (table.isEmpty)
            DecoratedBox(
              decoration: BoxDecoration(border: Border(top: topLine)),
              child: Padding(
                padding: const EdgeInsets.all(DdSpace.s24),
                child: Center(
                  child: Text(
                    widget.emptyText ?? context.l10n.repNoDataForPeriod,
                    textAlign: TextAlign.center,
                    style: dd.type.bodySm.copyWith(color: c.textTertiary),
                  ),
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, box) {
                // On phones a wide table would hide every number column behind a
                // horizontal scroll: show each row as a list item instead.
                if (box.maxWidth < 560 && table.columns.length > 3) {
                  return _compactList(context, table, rows, visible);
                }
                // Tablets: tighter columns so wide tables fit; when they still do
                // not, an always-visible scrollbar shows that more columns exist.
                final narrow = box.maxWidth < 1100;
                return Scrollbar(
                  controller: _hScroll,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _hScroll,
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: box.maxWidth),
                      child: DataTable(
                        sortColumnIndex: _sort,
                        sortAscending: _asc,
                        headingRowHeight: DdSizesTokens.rowHeader,
                        headingRowColor: WidgetStatePropertyAll(c.surface2),
                        headingTextStyle: dd.type.tableHead.copyWith(color: c.textSecondary),
                        dataRowMinHeight: DdSizesTokens.rowComfortable,
                        dataRowMaxHeight:
                            _hasSub(visible) ? DdSizesTokens.rowPos : DdSizesTokens.rowComfortable,
                        columnSpacing: narrow ? DdSpace.s12 : DdSpace.s24,
                        horizontalMargin: narrow ? DdSpace.s12 : DdSpace.s20,
                        dividerThickness: 1,
                        border: TableBorder(top: topLine),
                        columns: [
                          for (var i = 0; i < table.columns.length; i++)
                            DataColumn(
                              label: Text(table.columns[i].title),
                              tooltip: table.columns[i].tooltip,
                              numeric: table.columns[i].numeric,
                              onSort: (col, asc) => setState(() {
                                if (_sort == col) {
                                  _asc = !_asc;
                                } else {
                                  _sort = col;
                                  _asc = !table.columns[col].numeric;
                                }
                              }),
                            ),
                        ],
                        rows: [
                          for (final r in visible)
                            DataRow(cells: [
                              for (var i = 0; i < r.length; i++)
                                _cell(context, r[i], i < table.columns.length && table.columns[i].numeric),
                            ]),
                          if (table.totals != null && _shown >= rows.length)
                            DataRow(
                              color: WidgetStatePropertyAll(c.surface2),
                              cells: [
                                for (var i = 0; i < table.totals!.length; i++)
                                  DataCell(
                                    Text(
                                      table.totals![i].text,
                                      style: (i < table.columns.length && table.columns[i].numeric
                                              ? dd.type.numericStrong
                                              : dd.type.bodyStrong)
                                          .copyWith(color: c.textPrimary),
                                    ),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          if (rows.length > _shown)
            // `dd-pagination`
            Container(
              decoration: BoxDecoration(border: Border(top: topLine)),
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
              alignment: AlignmentDirectional.centerEnd,
              child: DdButton(
                variant: DdButtonVariant.secondary,
                size: DdButtonSize.sm,
                icon: Icons.expand_more, // lucide: chevron-down
                label: context.l10n.repShowMore('${visible.length}', '${rows.length}'),
                onPressed: () => setState(() => _shown += 200),
              ),
            ),
        ],
      ),
    );
  }

  bool _hasSub(List<List<RCell>> rows) => rows.any((r) => r.any((c) => c.sub != null));

  void _sortBy(int col) => setState(() {
    if (_sort == col) {
      _asc = !_asc;
    } else {
      _sort = col;
      _asc = !widget.table.columns[col].numeric;
    }
  });

  /// Column shown as the row's headline value: the sorted one if numeric,
  /// otherwise the first numeric column.
  int? _primaryColumn(RTable table, AppLocalizations l) {
    final s = _sort;
    if (s != null && s > 0 && s < table.columns.length && table.columns[s].numeric) return s;
    // Otherwise the money column that matters most (not a receipt count).
    for (final key in [l.repNetRevenue, l.repColRevenue, l.commonTotal, l.repTabSales, l.commonAmount]
        .map((s) => s.toLowerCase())) {
      for (var i = 1; i < table.columns.length; i++) {
        final col = table.columns[i];
        if (col.numeric && col.title.toLowerCase().contains(key)) return i;
      }
    }
    for (var i = 1; i < table.columns.length; i++) {
      if (table.columns[i].numeric) return i;
    }
    return null;
  }

  Widget _compactList(
    BuildContext context,
    RTable table,
    List<List<RCell>> rows,
    List<List<RCell>> visible,
  ) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final primary = _primaryColumn(table, l);
    final muted = dd.type.caption.copyWith(color: c.textTertiary);
    final sortLabel = _sort == null || _sort! >= table.columns.length
        ? l.repNoSort
        : table.columns[_sort!].title;
    final line = BorderSide(color: c.borderSubtle);

    // `dd-list-item`: title, meta (secondary columns), trail (headline value)
    Widget item(List<RCell> r, {bool total = false}) {
      return Container(
        constraints: const BoxConstraints(minHeight: DdSizesTokens.rowPos),
        decoration: BoxDecoration(
          color: total ? c.surface2 : null,
          border: Border(top: line),
        ),
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    r.isEmpty ? '' : r[0].text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: (total ? dd.type.bodyStrong : dd.type.body).copyWith(color: c.textPrimary),
                  ),
                ),
                if (primary != null && primary < r.length) ...[
                  const SizedBox(width: DdSpace.s8),
                  Text(
                    r[primary].text,
                    style: dd.type.numericStrong
                        .copyWith(color: _textColor(context, r[primary]) ?? c.textPrimary),
                  ),
                ],
              ],
            ),
            const SizedBox(height: DdSpace.s4),
            Wrap(
              spacing: DdSpace.s12,
              runSpacing: DdSpace.s2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (r.isNotEmpty && r[0].sub != null) Text(r[0].sub!, style: muted),
                for (var i = 1; i < r.length && i < table.columns.length; i++)
                  if (i != primary && r[i].text.isNotEmpty)
                    _isChip(r[i])
                        ? DdBadge(label: r[i].text, tone: _chipTone(r[i]))
                        : Text.rich(
                            TextSpan(
                              style: muted,
                              children: [
                                TextSpan(text: '${table.columns[i].title}: '),
                                TextSpan(
                                  text: r[i].text,
                                  style: dd.type.caption.merge(dd.type.numeric).copyWith(
                                      color: _textColor(context, r[i]) ?? c.textSecondary),
                                ),
                              ],
                            ),
                          ),
              ],
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(border: Border(top: line)),
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
          alignment: AlignmentDirectional.centerStart,
          child: PopupMenuButton<int>(
            tooltip: l.commonSort,
            onSelected: _sortBy,
            itemBuilder: (_) => [
              for (var i = 0; i < table.columns.length; i++)
                CheckedPopupMenuItem(
                  value: i,
                  checked: _sort == i,
                  child: Text(table.columns[i].title),
                ),
            ],
            // 44px high: a comfortable thumb target on phones.
            child: Container(
              constraints: const BoxConstraints(minHeight: DdSizesTokens.touchMin),
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DdIcon(DdIcons.arrowUpDown, size: DdSizesTokens.iconSm, color: c.textSecondary),
                  const SizedBox(width: DdSpace.s6),
                  Flexible(
                    child: Text(
                      l.repSortBy(sortLabel),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: dd.type.label.copyWith(color: c.textPrimary),
                    ),
                  ),
                  if (_sort != null) ...[
                    const SizedBox(width: DdSpace.s4),
                    DdIcon(
                      _asc ? DdIcons.arrowUpRight : DdIcons.arrowDownRight,
                      size: DdSizesTokens.iconXs,
                      color: c.textTertiary,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        for (var i = 0; i < visible.length; i++) item(visible[i]),
        if (table.totals != null && _shown >= rows.length) item(table.totals!, total: true),
      ],
    );
  }

  bool _isChip(RCell c) => c.tone != null || c.chipColor != null;

  DdTone _chipTone(RCell c) =>
      c.tone ?? toneForColor(c.chipColor == null ? null : Color(c.chipColor!));

  /// `money-positive` / `money-negative` / null (default text colour).
  Color? _textColor(BuildContext context, RCell cell) {
    final c = context.dd.colors;
    final tone =
        cell.textTone ?? (cell.colorValue == null ? null : toneForColor(Color(cell.colorValue!)));
    return switch (tone) {
      null => null,
      DdTone.success => c.moneyPositive,
      DdTone.danger => c.moneyNegative,
      _ => tone.colors(c).text,
    };
  }

  DataCell _cell(BuildContext context, RCell cell, bool numeric) {
    final dd = context.dd;
    final c = dd.colors;
    if (_isChip(cell)) return DataCell(DdStatusPill(label: cell.text, tone: _chipTone(cell)));
    final style = (numeric ? dd.type.numeric : dd.type.body)
        .copyWith(color: _textColor(context, cell) ?? c.textPrimary);
    if (cell.sub == null) return DataCell(Text(cell.text, style: style));
    return DataCell(Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: numeric ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(cell.text, style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(cell.sub!,
            style: dd.type.caption.copyWith(color: c.textTertiary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis),
      ],
    ));
  }
}

/// `an-note`: 14 px info icon and a caption, under a table card head.
class TableNote extends StatelessWidget {
  const TableNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: DdIcon(DdIcons.info, size: DdSizesTokens.iconXs, color: c.textTertiary),
          ),
          const SizedBox(width: DdSpace.s6),
          Expanded(child: Text(text, style: dd.type.caption.copyWith(color: c.textTertiary))),
        ],
      ),
    );
  }
}

/// Export popup: copy CSV, save CSV, save PDF, print. The trigger looks like
/// a secondary sm button «Экспорт» (icon only on phones).
class ExportMenu extends ConsumerWidget {
  const ExportMenu({super.key, required this.table, this.compact = true});
  final RTable table;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final store = ref.watch(settingProvider('store_name'));
    final enabled = !table.isEmpty;
    final phone = MediaQuery.sizeOf(context).width < DdBreakpoints.tablet;
    final fg = enabled ? c.textPrimary : c.textDisabled;
    PopupMenuItem<String> item(String value, DdIconData icon, String text) => PopupMenuItem(
          value: value,
          height: DdSizesTokens.controlMd,
          child: Row(children: [
            DdIcon(icon, size: DdSizesTokens.iconSm, color: c.textSecondary),
            const SizedBox(width: DdSpace.s8),
            Flexible(child: Text(text, style: dd.type.bodySm.copyWith(color: c.textPrimary))),
          ]),
        );
    // `dd-btn--secondary dd-btn--sm` look; the popup button handles the tap.
    final trigger = Container(
      height: DdSizesTokens.controlSm,
      constraints: const BoxConstraints(minWidth: DdSizesTokens.controlSm),
      padding: EdgeInsets.symmetric(horizontal: phone ? 0 : DdSpace.s12),
      decoration: BoxDecoration(
        color: enabled ? c.surface : c.surface2,
        borderRadius: DdRadius.borderSm,
        border: Border.all(color: enabled ? c.borderDefault : c.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          DdIcon(DdIcons.download, size: DdSizesTokens.iconSm, color: fg),
          if (!phone) ...[
            const SizedBox(width: DdSpace.s6),
            Text(l.commonExport, style: dd.type.label.copyWith(color: fg)),
          ],
        ],
      ),
    );
    return PopupMenuButton<String>(
      tooltip: l.commonExport,
      enabled: enabled,
      onSelected: (v) => _run(context, v, store),
      itemBuilder: (_) => [
        item('copy', DdIcons.copy, l.repCopyCsv),
        item('csv', DdIcons.fileSpreadsheet, l.repSaveCsv),
        item('pdf', DdIcons.fileText, l.repSavePdf),
        item('print', DdIcons.printer, l.commonPrint),
      ],
      child: trigger,
    );
  }

  Future<void> _run(BuildContext context, String action, String? store) async {
    switch (action) {
      case 'copy':
        await runGuarded(
          context,
          () => Clipboard.setData(ClipboardData(text: table.toCsv())),
          success: context.l10n.repTableCopied,
        );
      case 'csv':
        String? path;
        final ok = await runGuarded(context, () async => path = await saveCsv(table));
        if (ok && context.mounted && path != null) await showSavedDialog(context, path!);
      case 'pdf':
        String? path;
        final ok = await runGuarded(
          context,
          () async => path = await savePdf(table, storeName: store),
        );
        if (ok && context.mounted && path != null) await showSavedDialog(context, path!);
      case 'print':
        await runGuarded(context, () async {
          final bytes = await table.toPdf(storeName: store);
          await Printing.layoutPdf(onLayout: (_) async => bytes, name: table.fileBaseName());
        });
    }
  }
}

Future<void> showSavedDialog(BuildContext context, String path) => showDialog<void>(
  context: context,
  builder: (c) {
    final dd = c.dd;
    return AlertDialog(
      icon: DdIcon(DdIcons.checkCircle, size: DdSizesTokens.iconLg, color: dd.colors.successText),
      title: Text(kIsWeb ? c.l10n.webFileDownloadedTitle : c.l10n.repFileSaved),
      content: SelectableText(
        kIsWeb ? c.l10n.webFileDownloaded(path) : path,
        style: (kIsWeb ? dd.type.body : dd.type.monoSm).copyWith(color: dd.colors.textSecondary),
      ),
      actions: [
        if (!kIsWeb)
          DdButton(
          variant: DdButtonVariant.ghost,
          onPressed: () {
            Clipboard.setData(ClipboardData(text: path));
            Navigator.pop(c);
          },
          label: c.l10n.repCopyPath,
        ),
        DdButton(autofocus: true, onPressed: () => Navigator.pop(c), label: c.l10n.commonDone),
      ],
    );
  },
);
