import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../../core/providers.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../data/report_table.dart';

/// Card with a sortable table and an export menu (CSV / PDF / print).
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

  /// Extra widget between the title and the table (filters, legend).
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
    final t = Theme.of(context);
    final table = widget.table;
    final rows = _sorted;
    final visible = rows.take(_shown).toList();
    return SectionCard(
      title: table.title,
      trailing: ExportMenu(table: table),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?widget.header,
          if (table.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: DdSpace.s24),
              child: Center(
                child: Text(
                  widget.emptyText ?? context.l10n.repNoDataForPeriod,
                  style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, c) {
                // On phones a wide table would hide every number column behind a
                // horizontal scroll: show each row as a compact card instead.
                if (c.maxWidth < 560 && table.columns.length > 3) {
                  return _compactList(context, table, rows, visible);
                }
                // Tablets: tighter columns so wide tables fit; when they still do
                // not, an always-visible scrollbar shows that more columns exist.
                final narrow = c.maxWidth < 1100;
                return Scrollbar(
                  controller: _hScroll,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _hScroll,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: DdSpace.s8),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: c.maxWidth),
                      child: DataTable(
                        sortColumnIndex: _sort,
                        sortAscending: _asc,
                        headingRowHeight: 40,
                        dataRowMinHeight: 36,
                        dataRowMaxHeight: 44,
                        columnSpacing: narrow ? 10 : 20,
                        horizontalMargin: narrow ? 4 : 8,
                        headingTextStyle: t.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: t.colorScheme.onSurfaceVariant,
                        ),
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
                          for (final r in visible) DataRow(cells: [for (final c in r) _cell(c)]),
                          if (table.totals != null && _shown >= rows.length)
                            DataRow(
                              color: WidgetStatePropertyAll(
                                t.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                              ),
                              cells: [
                                for (final c in table.totals!)
                                  DataCell(
                                    Text(
                                      c.text,
                                      style: const TextStyle(fontWeight: FontWeight.w700),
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
            Padding(
              padding: const EdgeInsets.only(top: DdSpace.s8),
              child: Center(
                child: TextButton.icon(
                  onPressed: () => setState(() => _shown += 200),
                  icon: const Icon(Icons.expand_more),
                  label: Text(context.l10n.repShowMore('${visible.length}', '${rows.length}')),
                ),
              ),
            ),
        ],
      ),
    );
  }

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
    final t = Theme.of(context);
    final l = context.l10n;
    final primary = _primaryColumn(table, l);
    final muted = t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant);
    final sortLabel = _sort == null || _sort! >= table.columns.length
        ? l.repNoSort
        : table.columns[_sort!].title;

    Widget item(List<RCell> r, {bool total = false}) {
      final strong = TextStyle(fontWeight: total ? FontWeight.w700 : FontWeight.w600);
      return Container(
        color: total ? t.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5) : null,
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s8 + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    r.isEmpty ? '' : r[0].text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: strong,
                  ),
                ),
                if (primary != null && primary < r.length) ...[
                  const SizedBox(width: DdSpace.s8),
                  Text(
                    r[primary].text,
                    style: strong.copyWith(
                      color: r[primary].colorValue == null ? null : Color(r[primary].colorValue!),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: DdSpace.s4),
            Wrap(
              spacing: DdSpace.s12,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (var i = 1; i < r.length && i < table.columns.length; i++)
                  if (i != primary && r[i].text.isNotEmpty)
                    r[i].chipColor != null
                        ? StatusChip(r[i].text, color: Color(r[i].chipColor!))
                        : Text.rich(
                            TextSpan(
                              style: muted,
                              children: [
                                TextSpan(text: '${table.columns[i].title}: '),
                                TextSpan(
                                  text: r[i].text,
                                  style: TextStyle(
                                    color: r[i].colorValue == null
                                        ? t.colorScheme.onSurface
                                        : Color(r[i].colorValue!),
                                  ),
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
        Align(
          alignment: Alignment.centerLeft,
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
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.sort, size: 18, color: t.colorScheme.primary),
                  const SizedBox(width: DdSpace.s4),
                  Flexible(
                    child: Text(
                      l.repSortBy(sortLabel),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.primary),
                    ),
                  ),
                  if (_sort != null)
                    Icon(
                      _asc ? Icons.arrow_upward : Icons.arrow_downward,
                      size: 16,
                      color: t.colorScheme.primary,
                    ),
                ],
              ),
            ),
          ),
        ),
        const Divider(height: DdSpace.s8),
        for (var i = 0; i < visible.length; i++) ...[
          if (i > 0) const Divider(height: 1),
          item(visible[i]),
        ],
        if (table.totals != null && _shown >= rows.length) ...[
          const Divider(height: 1),
          item(table.totals!, total: true),
        ],
      ],
    );
  }

  DataCell _cell(RCell c) {
    if (c.chipColor != null) return DataCell(StatusChip(c.text, color: Color(c.chipColor!)));
    return DataCell(
      Text(c.text, style: c.colorValue == null ? null : TextStyle(color: Color(c.colorValue!))),
    );
  }
}

/// Export popup: copy CSV, save CSV, save PDF, print.
class ExportMenu extends ConsumerWidget {
  const ExportMenu({super.key, required this.table, this.compact = true});
  final RTable table;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final store = ref.watch(settingProvider('store_name'));
    return PopupMenuButton<String>(
      tooltip: l.commonExport,
      enabled: !table.isEmpty,
      icon: const Icon(Icons.ios_share),
      onSelected: (v) => _run(context, v, store),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'copy',
          child: ListTile(leading: const Icon(Icons.copy), title: Text(l.repCopyCsv), dense: true),
        ),
        PopupMenuItem(
          value: 'csv',
          child: ListTile(
            leading: const Icon(Icons.table_view),
            title: Text(l.repSaveCsv),
            dense: true,
          ),
        ),
        PopupMenuItem(
          value: 'pdf',
          child: ListTile(
            leading: const Icon(Icons.picture_as_pdf),
            title: Text(l.repSavePdf),
            dense: true,
          ),
        ),
        PopupMenuItem(
          value: 'print',
          child: ListTile(leading: const Icon(Icons.print), title: Text(l.commonPrint), dense: true),
        ),
      ],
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
  builder: (c) => AlertDialog(
    icon: const Icon(Icons.check_circle, color: AppColors.success),
    title: Text(c.l10n.repFileSaved),
    content: SelectableText(path),
    actions: [
      TextButton.icon(
        onPressed: () {
          Clipboard.setData(ClipboardData(text: path));
          Navigator.pop(c);
        },
        icon: const Icon(Icons.copy),
        label: Text(c.l10n.repCopyPath),
      ),
      FilledButton(autofocus: true, onPressed: () => Navigator.pop(c), child: Text(c.l10n.commonDone)),
    ],
  ),
);
