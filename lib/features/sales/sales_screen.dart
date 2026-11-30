// Receipts history & returns.
//
// Tabs: «Чеки» (live list with filters, totals, lazy loading and
// master-detail) and «Возвраты». Deep link: /sales?receipt=<number> opens
// that receipt (used by the warranty module).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/doc_number.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../modules/m08_pos/domain/sale_service.dart';
import '../../l10n/l10n.dart';
import 'filter_menu.dart';
import 'sale_detail.dart';
import '../../modules/m09_returns/domain/sales_logic.dart';
import '../../modules/m08_pos/data/sales_queries.dart';
import 'sales_ui.dart';

class SalesScreen extends ConsumerStatefulWidget {
  const SalesScreen({super.key});

  @override
  ConsumerState<SalesScreen> createState() => _SalesScreenState();
}

/// A request to open a particular receipt.
class _Focus {
  _Focus(this.saleId, this.number);
  final String saleId;

  /// Display number («15» / «A-15»).
  final String number;
}

class _SalesScreenState extends ConsumerState<SalesScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  String? _handledLink;
  _Focus? _focus;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    String? receipt;
    try {
      receipt = GoRouterState.of(context).uri.queryParameters['receipt'];
    } catch (_) {
      receipt = null; // not under go_router (tests)
    }
    if (receipt == null) {
      _handledLink = null; // allow the same link to be opened again later
    } else if (receipt != _handledLink) {
      _handledLink = receipt;
      _openByNumber(receipt);
    }
  }

  Future<void> _openByNumber(String raw) async {
    final p = parseDocNo(raw);
    if (p == null) return;
    final sale = await findSaleByNumber(ref.read(databaseProvider), p.number, code: p.code);
    if (!mounted) return;
    if (sale == null) return showError(context, context.l10n.salesReceiptNoNotFound(docNo(p.number, p.code)));
    _tabs.index = 0;
    setState(() => _focus = _Focus(sale.id, docNo(sale.number, sale.deviceCode)));
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(settingsProvider); // keeps Money.currency in sync
    final l = context.l10n;
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    return Scaffold(
      backgroundColor: c.canvas,
      body: DdPage(
        header: DdPageHeader(title: l.salesTitle, subtitle: l.salesSubtitle),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // `dd-tabs`: text-only tabs over a full-width bottom rule
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.borderDefault)),
              ),
              child: TabBar(
                controller: _tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                dividerHeight: 0,
                labelStyle: t.bodyStrong,
                unselectedLabelStyle: t.bodyStrong,
                labelColor: c.textPrimary,
                unselectedLabelColor: c.textSecondary,
                indicatorColor: c.primary,
                indicatorSize: TabBarIndicatorSize.label,
                tabs: [
                  Tab(text: l.salesTitle),
                  Tab(text: l.salesTabReturns),
                ],
              ),
            ),
            const SizedBox(height: DdSpace.s16),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  _SalesTab(focus: _focus),
                  const _ReturnsTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ======================================================================= sales

class _SalesTab extends ConsumerStatefulWidget {
  const _SalesTab({this.focus});
  final _Focus? focus;

  @override
  ConsumerState<_SalesTab> createState() => _SalesTabState();
}

class _SalesTabState extends ConsumerState<_SalesTab> with AutomaticKeepAliveClientMixin {
  SalesFilter _filter = const SalesFilter();
  String? _selected;
  List<SaleRow>? _last;
  final _search = TextEditingController();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    if (widget.focus != null) _applyFocus(widget.focus!);
  }

  @override
  void didUpdateWidget(covariant _SalesTab old) {
    super.didUpdateWidget(old);
    // didUpdateWidget is followed by build, so no setState is needed here
    if (widget.focus != null && widget.focus != old.focus) _applyFocus(widget.focus!);
  }

  void _applyFocus(_Focus f) {
    _search.text = f.number;
    _filter = SalesFilter(period: Period.all, query: f.number);
    _selected = f.saleId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !context.isWide) _openNarrow(f.saleId);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _openNarrow(String id) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => SaleDetailPage(saleId: id)));

  void _select(String id) {
    if (context.isWide) {
      setState(() => _selected = id);
    } else {
      _openNarrow(id);
    }
  }

  SalesFilter _effective(Session s, String? shiftId) => s.can(Perm.viewAllShifts)
      ? _filter
      : SalesFilter(
          period: Period.all,
          status: _filter.status,
          method: _filter.method,
          shiftId: shiftId ?? '-',
          query: _filter.query,
          limit: _filter.limit,
        );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final session = ref.watch(sessionProvider);
    if (session == null) return const SizedBox.shrink();
    final shift = ref.watch(currentShiftProvider);
    final restricted = !session.can(Perm.viewAllShifts);
    if (restricted && shift.isLoading) return const LoadingView();
    final f = _effective(session, shift.value?.id);
    final async = ref.watch(salesListProvider(f));
    if (async.hasValue) _last = async.value;
    final totalsAsync = ref.watch(salesTotalsProvider(f.copyWith(limit: SalesFilter.pageSize)));
    final totals = totalsAsync.value;
    final wide = context.isWide;
    final l = context.l10n;

    final list = SalesTableCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _filters(
            session,
            restricted,
            note: !restricted
                ? null
                : shift.value == null
                ? l.salesNoShiftReceipts
                : l.salesShiftReceipts(docNo(shift.value!.number, shift.value!.deviceCode)),
          ),
          if (async.isLoading && _last != null) const LinearProgressIndicator(minHeight: 2),
          Expanded(child: _listBody(async, f)),
        ],
      ),
    );

    // a receipt hidden by the current search/filters must not linger in the
    // detail pane next to "nothing found"
    final shown = async.value ?? _last;
    final visible = _selected != null && (shown == null || shown.any((r) => r.sale.id == _selected));
    final content = !wide
        ? list
        : _MasterDetail(
            master: list,
            detail: !visible
                ? DdEmptyState(title: l.salesSelectReceipt, message: l.salesSelectReceiptHint)
                : SaleDetailView(key: ValueKey(_selected), saleId: _selected!),
          );
    final Widget? kpis;
    if (totals == null) {
      kpis = totalsAsync.isLoading && _last == null ? const _Kpis(count: 5, loading: true) : null;
    } else if (totals.count == 0) {
      kpis = null;
    } else {
      final paid = totals.count - totals.voided;
      kpis = _Kpis(
        count: 5,
        cards: [
          DdStatCard(
            label: l.salesReceiptsLabel,
            value: '${totals.count}',
            comparison: paid > 0 ? l.salesAvgCheck(Money.format(totals.gross ~/ paid)) : null,
          ),
          DdStatCard(
            label: l.salesSalesLabel,
            value: Money.format(totals.gross, withSymbol: false),
            unit: Money.currency.symbol,
          ),
          DdStatCard(
            label: l.salesTabReturns,
            value: totals.refunded > 0 ? '−${Money.format(totals.refunded, withSymbol: false)}' : '0',
            unit: Money.currency.symbol,
          ),
          DdStatCard(
            label: l.commonTotal,
            value: Money.format(totals.net, withSymbol: false),
            unit: Money.currency.symbol,
          ),
          DdStatCard(label: l.salesVoidedLabel, value: '${totals.voided}'),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (kpis != null) ...[kpis, const SizedBox(height: DdSpace.s16)],
        Expanded(child: content),
      ],
    );
  }

  Widget _listBody(AsyncValue<List<SaleRow>> async, SalesFilter f) {
    final l = context.l10n;
    final rows = async.value ?? _last;
    if (rows == null) {
      if (async.hasError) {
        return ErrorView(error: async.error!, onRetry: () => ref.invalidate(salesListProvider(f)));
      }
      return const LoadingView();
    }
    if (rows.isEmpty) {
      final filtered = _filter.hasFilters;
      final restricted = f.shiftId != null;
      final showAll = !filtered && !restricted && _filter.period != Period.all;
      return DdEmptyState(
        kind: filtered ? DdEmptyKind.noResults : DdEmptyKind.empty,
        title: l.salesNoReceipts,
        message: filtered
            ? l.salesNoReceiptsFiltered
            : restricted
            ? l.salesNoSalesInShift
            : l.salesNoSalesInPeriod,
        actionLabel: filtered
            ? l.salesResetFilters
            : showAll
            ? l.salesShowAllTime
            : null,
        onAction: filtered
            ? () => setState(() {
                _search.clear();
                _filter = SalesFilter(period: _filter.period, custom: _filter.custom);
              })
            : showAll
            ? () => setState(() => _filter = _filter.copyWith(period: Period.all))
            : null,
      );
    }
    final more = rows.length >= f.limit;
    return LayoutBuilder(
      builder: (context, box) {
        final cols = _saleCols(box.maxWidth);
        final list = ListView.builder(
          padding: EdgeInsets.zero,
          itemCount: rows.length + (more ? 1 : 0),
          itemBuilder: (_, i) {
            if (i == rows.length) {
              return _ShowMore(
                onPressed: () =>
                    setState(() => _filter = _filter.copyWith(limit: _filter.limit + SalesFilter.pageSize)),
              );
            }
            final r = rows[i];
            return _SaleRowView(
              row: r,
              cols: cols,
              selected: r.sale.id == _selected && context.isWide,
              onTap: () => _select(r.sale.id),
            );
          },
        );
        if (cols == null) return list;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SalesTableHeader(cols: cols, labels: _saleHeads(l, cols.length)),
            Expanded(child: list),
          ],
        );
      },
    );
  }

  Widget _filters(Session session, bool restricted, {String? note}) {
    final staff = ref.watch(staffProvider).value ?? const [];
    final l = context.l10n;
    final search = SearchField(
      dense: true,
      controller: _search,
      autofocus: context.isWide,
      hint: l.salesSearchHint,
      onChanged: (v) => setState(() => _filter = _filter.copyWith(query: v)),
    );
    return SalesFilterBar(
      search: search,
      note: note,
      chips: [
        if (!restricted)
          PeriodMenu(
            period: _filter.period,
            custom: _filter.custom,
            onChanged: (p, c) => setState(() => _filter = _filter.copyWith(period: p, custom: c)),
          ),
        FilterMenu<String>(
          label: l.commonStatus,
          value: _filter.status,
          options: [(null, l.commonAll), for (final s in saleStatuses) (s, saleStatusLabel(s, l))],
          onSelected: (v) => setState(() => _filter = _filter.copyWith(status: () => v)),
        ),
        FilterMenu<String>(
          label: l.commonPayment,
          value: _filter.method,
          options: [(null, l.salesAnyFem), for (final m in paymentMethods) (m, paymentMethodLabel(m, l))],
          onSelected: (v) => setState(() => _filter = _filter.copyWith(method: () => v)),
        ),
        if (!restricted && staff.isNotEmpty)
          FilterMenu<String>(
            label: l.commonCashier,
            value: _filter.cashierId,
            options: [(null, l.commonAll), for (final u in staff) (u.id, u.name)],
            onSelected: (v) => setState(() => _filter = _filter.copyWith(cashierId: () => v)),
          ),
      ],
    );
  }
}

// ======================================================================= layout

/// Table columns of the receipts list for a given width, or null for the
/// phone list (POS-60: Чек · время | Покупатель · кассир | Поз. | Сумма |
/// Оплата | Статус; the narrow table drops «Поз.» and «Оплата»).
List<SalesCol>? _saleCols(double w) {
  if (w < 560) return null;
  if (w >= 860) {
    return const [
      SalesCol(width: 140),
      SalesCol(),
      SalesCol(width: 48, numeric: true),
      SalesCol(width: 120, numeric: true),
      SalesCol(width: 140),
      SalesCol(width: 150),
    ];
  }
  return const [SalesCol(width: 130), SalesCol(), SalesCol(width: 112, numeric: true), SalesCol(width: 140)];
}

List<String> _saleHeads(AppLocalizations l, int n) => n == 6
    ? [
        l.salesColReceipt,
        l.salesColCustomer,
        l.salesColItems,
        l.salesColSum(Money.currency.symbol),
        l.commonPayment,
        l.commonStatus,
      ]
    : [l.salesColReceipt, l.salesColCustomer, l.salesColSum(Money.currency.symbol), l.commonStatus];

/// List card | detail pane. From 1100 px of content the pane is the
/// 480 px drawer of POS-61; below it the old 5:6 split.
class _MasterDetail extends StatelessWidget {
  const _MasterDetail({required this.master, required this.detail});
  final Widget master;
  final Widget detail;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final pane = Container(
      decoration: BoxDecoration(
        color: c.surfaceOverlay,
        borderRadius: DdRadius.borderLg,
        border: Border.all(color: c.borderDefault),
      ),
      child: ClipRRect(
        borderRadius: DdRadius.borderLg,
        child: Material(color: c.surfaceOverlay, child: detail),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final fixed = box.maxWidth >= 1100;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 5, child: master),
            const SizedBox(width: DdSpace.s16),
            if (fixed) SizedBox(width: DdSizesTokens.drawerWidth, child: pane) else Expanded(flex: 6, child: pane),
          ],
        );
      },
    );
  }
}

/// KPI row (`ps-kpis`): equal columns when there is room, otherwise a
/// horizontal strip of 180 px cards.
class _Kpis extends StatelessWidget {
  const _Kpis({required this.count, this.cards, this.loading = false});
  final int count;
  final List<Widget>? cards;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final items = cards ?? [for (var i = 0; i < count; i++) DdStatCard(label: '', value: '', loading: loading)];
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= 180.0 * items.length) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(width: DdSpace.s12),
                  Expanded(child: items[i]),
                ],
              ],
            ),
          );
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(width: DdSpace.s12),
                  SizedBox(width: 180, child: items[i]),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ShowMore extends StatelessWidget {
  const _ShowMore({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(DdSpace.s16),
    child: Center(
      child: SalesButton(
        label: context.l10n.salesShowMore,
        icon: DdIcons.chevronDown,
        size: DdButtonSize.sm,
        onPressed: onPressed,
      ),
    ),
  );
}

/// One receipt: a table row ([cols] set) or a two-line phone row.
class _SaleRowView extends StatelessWidget {
  const _SaleRowView({required this.row, required this.cols, required this.selected, required this.onTap});
  final SaleRow row;
  final List<SalesCol>? cols;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final l = context.l10n;
    final s = row.sale;
    final voided = s.status == 'voided';
    final now = DateTime.now();
    final sameDay = s.createdAt.year == now.year && s.createdAt.month == now.month && s.createdAt.day == now.day;
    final when = sameDay ? formatTime(s.createdAt) : formatDateTime(s.createdAt);
    final number = '№${docNo(s.number, s.deviceCode)}';
    final pill = DdStatusPill(label: saleStatusLabel(s.status, l), tone: saleStatusTone(s.status));
    final methods = row.methods.map((m) => paymentMethodLabel(m, l)).join(' + ');
    TextStyle amountStyle(TextStyle base) => base.copyWith(
      color: voided ? c.textTertiary : c.textPrimary,
      decoration: voided ? TextDecoration.lineThrough : null,
    );

    final cols = this.cols;
    if (cols == null) {
      return SalesRow(
        selected: selected,
        onTap: onTap,
        minHeight: 64,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(number, style: t.bodyStrong.copyWith(color: c.textPrimary)),
                        const SizedBox(width: DdSpace.s8),
                        Flexible(
                          child: Text(
                            when,
                            style: t.bodySm.copyWith(color: c.textTertiary),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: DdSpace.s2),
                    Text(
                      _meta([
                        ?row.customerName,
                        ?row.cashierName,
                        l.salesPositionsShort('${row.itemsCount}'),
                        if (methods.isNotEmpty) methods,
                      ]),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodySm.copyWith(color: c.textTertiary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: DdSpace.s12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(Money.format(s.total), style: amountStyle(t.numericStrong)),
                  if (s.status != 'completed') ...[const SizedBox(height: DdSpace.s4), pill],
                ],
              ),
            ],
          ),
        ),
      );
    }

    final full = cols.length == 6;
    return SalesRow(
      selected: selected,
      onTap: onTap,
      minHeight: 52,
      child: SalesTableLine(
        cols: cols,
        cells: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                number,
                style: t.bodyStrong.copyWith(color: c.textPrimary),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                when,
                style: t.caption.copyWith(color: c.textTertiary),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
          SalesCellText(row.customerName ?? l.salesNoCustomer, sub: row.cashierName),
          if (full) Text('${row.itemsCount}', style: t.numeric.copyWith(color: c.textPrimary)),
          Text(
            Money.format(s.total, withSymbol: false),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: amountStyle(t.numericStrong),
          ),
          if (full)
            Text(
              methods,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.body.copyWith(color: c.textSecondary),
            ),
          pill,
        ],
      ),
    );
  }
}

// ======================================================================= returns

class _ReturnsTab extends ConsumerStatefulWidget {
  const _ReturnsTab();
  @override
  ConsumerState<_ReturnsTab> createState() => _ReturnsTabState();
}

class _ReturnsTabState extends ConsumerState<_ReturnsTab> with AutomaticKeepAliveClientMixin {
  ReturnsFilter _filter = const ReturnsFilter();
  String? _selectedSale;
  String? _selectedReturn;
  List<ReturnRow>? _last;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final session = ref.watch(sessionProvider);
    if (session == null) return const SizedBox.shrink();
    final restricted = !session.can(Perm.viewAllShifts);
    final shift = ref.watch(currentShiftProvider);
    if (restricted && shift.isLoading) return const LoadingView();
    // users without "view all shifts" see only returns of the current shift
    final f = restricted ? _filter.copyWith(shiftId: () => shift.value?.id ?? '-', limit: _filter.limit) : _filter;
    final async = ref.watch(returnsListProvider(f));
    final totals = ref.watch(returnsTotalsProvider(f.copyWith(limit: SalesFilter.pageSize))).value;
    if (async.hasValue) _last = async.value;
    final rows = async.value ?? _last;
    final wide = context.isWide;
    final l = context.l10n;

    void open(ReturnRow r) {
      if (wide) {
        setState(() {
          _selectedSale = r.ret.saleId;
          _selectedReturn = r.ret.id;
        });
      } else {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SaleDetailPage(saleId: r.ret.saleId, focusReturnId: r.ret.id),
          ),
        );
      }
    }

    Widget body;
    if (rows == null) {
      body = async.hasError
          ? ErrorView(error: async.error!, onRetry: () => ref.invalidate(returnsListProvider(f)))
          : const LoadingView();
    } else if (rows.isEmpty) {
      final filtered = _filter.query.isNotEmpty || _filter.method != null;
      body = DdEmptyState(
        kind: filtered ? DdEmptyKind.noResults : DdEmptyKind.empty,
        title: l.salesNoReturns,
        message: filtered ? l.salesChangeSearch : l.salesNoReturnsHint,
      );
    } else {
      final more = rows.length >= f.limit;
      body = LayoutBuilder(
        builder: (context, box) {
          final cols = _returnCols(box.maxWidth);
          final list = ListView.builder(
            padding: EdgeInsets.zero,
            itemCount: rows.length + (more ? 1 : 0),
            itemBuilder: (_, i) {
              if (i == rows.length) {
                return _ShowMore(
                  onPressed: () =>
                      setState(() => _filter = _filter.copyWith(limit: _filter.limit + SalesFilter.pageSize)),
                );
              }
              final r = rows[i];
              return _ReturnRowView(
                row: r,
                cols: cols,
                selected: wide && r.ret.id == _selectedReturn,
                onTap: () => open(r),
              );
            },
          );
          if (cols == null) return list;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SalesTableHeader(
                cols: cols,
                labels: [
                  l.salesColReturn,
                  if (cols.length == 4) l.salesColMethodWhen,
                  l.salesColWho,
                  l.salesColSum(Money.currency.symbol),
                ],
              ),
              Expanded(child: list),
            ],
          );
        },
      );
    }

    final list = SalesTableCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SalesFilterBar(
            search: SearchField(
              dense: true,
              hint: l.salesReturnsSearchHint,
              onChanged: (v) => setState(() => _filter = _filter.copyWith(query: v)),
            ),
            note: !restricted
                ? null
                : shift.value == null
                ? l.salesNoShiftReturns
                : l.salesShiftReturns(docNo(shift.value!.number, shift.value!.deviceCode)),
            chips: [
              if (!restricted)
                PeriodMenu(
                  period: _filter.period,
                  custom: _filter.custom,
                  onChanged: (p, c) => setState(() => _filter = _filter.copyWith(period: p, custom: c)),
                ),
              FilterMenu<String>(
                label: l.salesMethodLabel,
                value: _filter.method,
                options: [
                  (null, l.salesAnyMasc),
                  for (final m in refundMethodOptions(hasCustomer: true)) (m, paymentMethodLabel(m, l)),
                ],
                onSelected: (v) => setState(() => _filter = _filter.copyWith(method: () => v)),
              ),
            ],
          ),
          if (async.isLoading && _last != null) const LinearProgressIndicator(minHeight: 2),
          Expanded(child: body),
        ],
      ),
    );

    final content = !wide
        ? list
        : _MasterDetail(
            master: list,
            detail: _selectedSale == null
                ? DdEmptyState(title: l.salesSelectReturn, message: l.salesSelectReturnHint)
                : SaleDetailView(
                    key: ValueKey(_selectedReturn),
                    saleId: _selectedSale!,
                    focusReturnId: _selectedReturn,
                  ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (totals != null && totals.count > 0) ...[
          LayoutBuilder(
            builder: (context, box) {
              final w = ((box.maxWidth - DdSpace.s12) / 2).clamp(0.0, 280.0);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: w,
                    child: DdStatCard(label: l.salesReturnsCountLabel, value: '${totals.count}'),
                  ),
                  const SizedBox(width: DdSpace.s12),
                  SizedBox(
                    width: w,
                    child: DdStatCard(
                      label: l.salesSumLabel,
                      value: '−${Money.format(totals.sum, withSymbol: false)}',
                      unit: Money.currency.symbol,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: DdSpace.s16),
        ],
        Expanded(child: content),
      ],
    );
  }
}

/// Returns table columns (POS-63): Возврат · основание | Способ · когда |
/// Кто · покупатель | Сумма; the narrow table drops «Способ · когда».
List<SalesCol>? _returnCols(double w) {
  if (w < 560) return null;
  if (w >= 860) {
    return const [SalesCol(width: 220), SalesCol(width: 180), SalesCol(), SalesCol(width: 120, numeric: true)];
  }
  return const [SalesCol(width: 200), SalesCol(), SalesCol(width: 112, numeric: true)];
}

class _ReturnRowView extends StatelessWidget {
  const _ReturnRowView({required this.row, required this.cols, required this.selected, required this.onTap});
  final ReturnRow row;
  final List<SalesCol>? cols;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final l = context.l10n;
    final r = row;
    final title = l.salesReturnTitle(docNo(r.ret.number, r.ret.deviceCode), r.saleNo);
    final method = paymentMethodLabel(r.ret.refundMethod, l);
    final reason = (r.ret.reason ?? '').isNotEmpty ? r.ret.reason! : null;
    final cols = this.cols;
    if (cols == null) {
      return SalesRow(
        selected: selected,
        onTap: onTap,
        minHeight: 64,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.bodyStrong.copyWith(color: c.textPrimary)),
                    const SizedBox(height: DdSpace.s2),
                    Text(
                      _meta([
                        formatDateTime(r.ret.createdAt),
                        method,
                        ?r.userName,
                        ?r.customerName,
                        l.salesPositionsShort('${r.itemsCount}'),
                        ?reason,
                      ]),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodySm.copyWith(color: c.textTertiary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: DdSpace.s12),
              Text('−${Money.format(r.ret.total)}', style: t.numericStrong.copyWith(color: c.textPrimary)),
            ],
          ),
        ),
      );
    }
    final full = cols.length == 4;
    return SalesRow(
      selected: selected,
      onTap: onTap,
      minHeight: 52,
      child: SalesTableLine(
        cols: cols,
        cells: [
          SalesCellText(
            title,
            sub: full ? null : _meta([method, formatDateTime(r.ret.createdAt)]),
            mainStyle: t.bodyStrong.copyWith(color: c.textPrimary),
          ),
          if (full) SalesCellText(method, sub: formatDateTime(r.ret.createdAt)),
          SalesCellText(
            r.userName ?? '—',
            sub: _meta([?r.customerName, l.salesPositionsShort('${r.itemsCount}'), ?reason]),
          ),
          Text(
            '−${Money.format(r.ret.total, withSymbol: false)}',
            maxLines: 1,
            style: t.numericStrong.copyWith(color: c.textPrimary),
          ),
        ],
      ),
    );
  }
}

/// Joins list-row details with " · ", keeping short values like "2 поз." and
/// each separator glued to the next value, so a wrapped line never starts
/// with a dot or splits a number from its unit.
String _meta(List<String> parts) => parts.map((p) => p.length <= 12 ? p.replaceAll(' ', ' ') : p).join(' · ');
