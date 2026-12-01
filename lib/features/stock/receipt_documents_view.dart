// «Документы» in the Приход tab ↔ STK-04: journal of goods receipt
// documents with period / supplier / status filters and search by number or
// invoice, in one list card (filter bar, table or phone list, footer).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/doc_number.dart';
import '../../core/money.dart';
import '../../core/widgets/widgets.dart';
import '../../modules/m06_stock/application/inventory_logic.dart';
import '../../modules/m07_purchasing/application/invoice_import.dart' show duplicateInvoiceReceiptIdsProvider;
import 'receipt_document.dart';
import 'stock_tab.dart' show InvChipBar;
import 'stock_ui.dart';
import '../../l10n/l10n.dart';

enum ReceiptPeriod {
  today,
  week,
  month,
  all,
  custom;

  String labelIn(AppLocalizations l) => switch (this) {
    ReceiptPeriod.today => l.commonToday,
    ReceiptPeriod.week => l.invDays7,
    ReceiptPeriod.month => l.invDays30,
    ReceiptPeriod.all => l.invAllTime,
    ReceiptPeriod.custom => l.invPeriodCustom,
  };

  String get label => labelIn(L.current);
}

/// Builds the list filter for a period (from inclusive, to exclusive).
ReceiptsFilter receiptsFilterFor({
  required ReceiptPeriod period,
  DateTimeRange? range,
  String? supplierId,
  String? status,
  String? search,
  DateTime? now,
}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final (from, to) = switch (period) {
    ReceiptPeriod.today => (today, null),
    ReceiptPeriod.week => (today.subtract(const Duration(days: 6)), null),
    ReceiptPeriod.month => (today.subtract(const Duration(days: 29)), null),
    ReceiptPeriod.all => (null, null),
    ReceiptPeriod.custom => (
      range?.start,
      range == null ? null : DateTime(range.end.year, range.end.month, range.end.day + 1),
    ),
  };
  final s = search?.trim() ?? '';
  return (from: from, to: to, supplierId: supplierId, status: status, search: s.isEmpty ? null : s);
}

class ReceiptDocumentsView extends ConsumerStatefulWidget {
  const ReceiptDocumentsView({super.key});
  @override
  ConsumerState<ReceiptDocumentsView> createState() => _ReceiptDocumentsViewState();
}

class _ReceiptDocumentsViewState extends ConsumerState<ReceiptDocumentsView> {
  ReceiptPeriod _period = ReceiptPeriod.month;
  DateTimeRange? _range;
  String? _supplierId;
  String? _status;
  String _search = '';

  ReceiptsFilter get _filter => receiptsFilterFor(
    period: _period,
    range: _range,
    supplierId: _supplierId,
    status: _status,
    search: _search,
  );

  bool get _filtered =>
      _supplierId != null || _status != null || _search.isNotEmpty || _period != ReceiptPeriod.all;

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
      initialDateRange: _range,
      helpText: context.l10n.invDocsPeriod,
    );
    if (r != null && mounted) {
      setState(() {
        _range = r;
        _period = ReceiptPeriod.custom;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final compact = context.isCompact;
    final suppliers = ref.watch(invSuppliersProvider).value ?? const <Supplier>[];
    final supplierNames = ref.watch(invSupplierNamesProvider).value ?? const <String, String>{};
    // G3: receipts that share supplier + invoice № with another one.
    final duplicates = ref.watch(duplicateInvoiceReceiptIdsProvider).value ?? const <String>{};
    final f = _filter;

    // Dense selects in the filter bar (`dd-select--sm`): no visible label,
    // as in the canvas filter bar; the label is the select's semantics label
    // and the "all" item names the filter.
    const InputDecoration dense = InputDecoration(
      isDense: true,
      contentPadding: EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s8),
    );
    final chevron = DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconSm, color: c.textTertiary);
    final search = SearchField(
      hint: compact ? l.invSearchShort : l.invSearchLong,
      onChanged: (v) => setState(() => _search = v),
    );
    final supplier = Semantics(
      label: l.commonSupplier,
      child: DropdownButtonFormField<String?>(
        key: ValueKey('rsup$_supplierId${suppliers.length}'),
        initialValue: suppliers.any((s) => s.id == _supplierId) ? _supplierId : null,
        isExpanded: true,
        isDense: true,
        icon: chevron,
        decoration: dense,
        items: [
          DropdownMenuItem(value: null, child: Text(l.invAllSuppliers)),
          for (final s in suppliers)
            DropdownMenuItem(
              value: s.id,
              child: Text(s.name, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => setState(() => _supplierId = v),
      ),
    );
    final status = Semantics(
      label: l.commonStatus,
      child: DropdownButtonFormField<String?>(
        initialValue: _status,
        isExpanded: true,
        isDense: true,
        icon: chevron,
        decoration: dense,
        items: [
          DropdownMenuItem(value: null, child: Text(l.invAllStatuses)),
          for (final e in receiptStatusLabelsOf(l).entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        onChanged: (v) => setState(() => _status = v),
      ),
    );
    final periods = [
      for (final p in ReceiptPeriod.values)
        ddChoiceChip(
          context,
          icon: p == ReceiptPeriod.custom ? DdIcons.calendar : null,
          label: p == ReceiptPeriod.custom && _range != null && _period == ReceiptPeriod.custom
              ? '${formatDate(_range!.start)} – ${formatDate(_range!.end)}'
              : p.labelIn(l),
          selected: _period == p,
          onSelected: (_) => p == ReceiptPeriod.custom ? _pickRange() : setState(() => _period = p),
        ),
    ];
    final filters = compact
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              search,
              const SizedBox(height: DdSpace.s8),
              Row(
                children: [
                  Expanded(flex: 3, child: supplier),
                  const SizedBox(width: DdSpace.s8),
                  Expanded(flex: 2, child: status),
                ],
              ),
              const SizedBox(height: DdSpace.s8),
              InvChipBar(children: periods),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(flex: 3, child: search),
                  const SizedBox(width: DdSpace.s12),
                  Expanded(flex: 3, child: supplier),
                  const SizedBox(width: DdSpace.s12),
                  Expanded(flex: 2, child: status),
                ],
              ),
              const SizedBox(height: DdSpace.s12),
              Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: periods),
            ],
          );

    return DdListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DdFilterBar(child: filters),
          Expanded(
            child: AsyncView(
              value: ref.watch(goodsReceiptsProvider(f)),
              onRetry: () => ref.invalidate(goodsReceiptsProvider(f)),
              data: (rows) {
                if (rows.isEmpty) {
                  return DdEmptyState(
                    kind: _filtered ? DdEmptyKind.noResults : DdEmptyKind.empty,
                    title: l.invNoDocs,
                    message: _filtered ? l.invChangeFiltersOrPeriod : l.invPostedAppearHere,
                  );
                }
                final posted = rows.where((r) => r.receipt.status == ReceiptStatus.posted);
                final sum = posted.fold<int>(0, (s, r) => s + r.receipt.total);
                final count = rows.length >= receiptsLimit
                    ? l.invDocsCountLimited('${rows.length}', '$receiptsLimit')
                    : l.invDocsCount('${rows.length}');
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) => box.maxWidth >= 820
                            ? _ReceiptsTable(rows: rows, suppliers: supplierNames, duplicates: duplicates)
                            : _ReceiptsCards(rows: rows, suppliers: supplierNames, duplicates: duplicates),
                      ),
                    ),
                    // `tfoot` / pagination line: count and the posted total.
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
                      decoration: BoxDecoration(
                        color: c.surface2,
                        border: Border(top: BorderSide(color: c.borderDefault)),
                      ),
                      child: Text(
                        '$count · ${l.invPostedFor(Money.format(sum))}',
                        style: t.bodySm.merge(t.numeric).copyWith(color: c.textSecondary),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

String _supplierOf(GoodsReceipt r, Map<String, String> names, AppLocalizations l) =>
    r.supplierId == null ? l.invNoSupplier : names[r.supplierId] ?? l.invDeletedSupplier;

String? _sourceOf(ReceiptListRow row, AppLocalizations l) =>
    row.orderNumber != null ? l.invOrderRef(row.orderNo!) : (row.receipt.orderId != null ? l.invOrder : null);

// Column widths of the STK-04 table.
const double _wLines = 80;
const double _wTotal = 140;
const double _wStatus = 132;
const double _wSource = 112;

class _ReceiptsTable extends StatelessWidget {
  const _ReceiptsTable({required this.rows, required this.suppliers, this.duplicates = const {}});
  final List<ReceiptListRow> rows;
  final Map<String, String> suppliers;
  final Set<String> duplicates;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    Widget fixed(double w, Widget child) => Padding(
          padding: const EdgeInsetsDirectional.only(start: DdSpace.s12),
          child: SizedBox(
            width: w,
            child: Align(alignment: AlignmentDirectional.centerStart, child: child),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DdTableHeadRow(
          cells: [
            DdHeadCell(l.invReceipt, flex: 2),
            DdHeadCell(l.commonSupplier, flex: 3),
            DdHeadCell(l.invPositionsHeader, width: _wLines, numeric: true),
            DdHeadCell(l.commonAmount, width: _wTotal, numeric: true),
            DdHeadCell(l.commonStatus, width: _wStatus),
            DdHeadCell(l.invSource, width: _wSource),
          ],
        ),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final row = rows[i];
              final r = row.receipt;
              final reversed = r.status == ReceiptStatus.reversed;
              final source = _sourceOf(row, l);
              return DdTableRow(
                key: ValueKey('receipt-row-${r.id}'),
                minHeight: DdSizesTokens.rowPos,
                onTap: () => showReceiptDocument(context, r.id),
                children: [
                  // Приход: № in the link colour + date.
                  Expanded(
                    flex: 2,
                    child: DdTitleCell(
                      l.invNumber(docNo(r.number, r.deviceCode)),
                      titleColor: c.primaryText,
                      sub: formatDateTime(r.createdAt),
                    ),
                  ),
                  // Поставщик + supplier invoice № under it.
                  Expanded(
                    flex: 3,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_supplierOf(r, suppliers, l),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.body.copyWith(color: c.textPrimary)),
                        if (r.supplierInvoice != null)
                          Text(r.supplierInvoice!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.monoSm.copyWith(color: c.textTertiary)),
                        if (duplicates.contains(r.id))
                          Text(l.invDupBadge,
                              key: ValueKey('receipt-dup-${r.id}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.bodySm.copyWith(color: c.warningText)),
                      ],
                    ),
                  ),
                  DdNumCell('${row.lineCount}', width: _wLines),
                  DdNumCell(
                    Money.format(r.total),
                    width: _wTotal,
                    strong: !reversed,
                    strike: reversed,
                    color: reversed ? c.textTertiary : null,
                  ),
                  fixed(_wStatus, ReceiptStatusChip(r.status)),
                  fixed(
                    _wSource,
                    Text(source ?? '—',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySm.copyWith(color: source == null ? c.textTertiary : c.textSecondary)),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Phone list (`cp-item`): «Приход №N» + status, meta lines, positions and
/// the amount on the right.
class _ReceiptsCards extends StatelessWidget {
  const _ReceiptsCards({required this.rows, required this.suppliers, this.duplicates = const {}});
  final List<ReceiptListRow> rows;
  final Map<String, String> suppliers;
  final Set<String> duplicates;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final sub = t.bodySm.copyWith(color: c.textTertiary);
    return ListView.builder(
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final row = rows[i];
        final r = row.receipt;
        final reversed = r.status == ReceiptStatus.reversed;
        final extra = [
          if (r.supplierInvoice != null) l.invInvoiceShort(r.supplierInvoice!),
          ?_sourceOf(row, l),
        ].join(' · ');
        return Material(
          key: ValueKey('receipt-row-${r.id}'),
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => showReceiptDocument(context, r.id),
            splashFactory: NoSplash.splashFactory,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.invReceiptRef(docNo(r.number, r.deviceCode)),
                          style: t.bodyStrong.copyWith(color: c.textPrimary),
                        ),
                      ),
                      ReceiptStatusChip(r.status),
                    ],
                  ),
                  const SizedBox(height: DdSpace.s2),
                  Text(
                    '${formatDateTime(r.createdAt)} · ${_supplierOf(r, suppliers, l)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: sub,
                  ),
                  if (extra.isNotEmpty) Text(extra, maxLines: 1, overflow: TextOverflow.ellipsis, style: sub),
                  if (duplicates.contains(r.id))
                    Text(l.invDupBadge,
                        key: ValueKey('receipt-dup-${r.id}'), style: t.bodySm.copyWith(color: c.warningText)),
                  const SizedBox(height: DdSpace.s4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.commonPositionsCount(row.lineCount),
                          style: t.bodySm.copyWith(color: c.textSecondary),
                        ),
                      ),
                      Text(
                        Money.format(r.total),
                        style: t.numericStrong.copyWith(
                          color: reversed ? c.textTertiary : c.textPrimary,
                          decoration: reversed ? TextDecoration.lineThrough : null,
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
    );
  }
}
