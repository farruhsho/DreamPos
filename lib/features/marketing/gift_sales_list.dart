// «Продажи сертификатов»: gift card sale documents (D-023) with period and
// status filters. Tap a row to open the card detail (reprint / void).
import '../../core/doc_number.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../customers/crm_ui.dart';
import 'gift_card_detail.dart';
import '../../modules/m11_marketing/application/gift_sales_logic.dart';

enum GiftSalesPeriod {
  today,
  week,
  month,
  all;

  String labelIn(AppLocalizations l) => switch (this) {
    GiftSalesPeriod.today => l.commonToday,
    GiftSalesPeriod.week => l.mktPeriod7Days,
    GiftSalesPeriod.month => l.mktPeriod30Days,
    GiftSalesPeriod.all => l.mktPeriodAllTime,
  };

  String get label => labelIn(L.current);

  /// Start of the period (inclusive) relative to [now]; null = no bound.
  DateTime? from(DateTime now) {
    final day = DateTime(now.year, now.month, now.day);
    return switch (this) {
      GiftSalesPeriod.today => day,
      GiftSalesPeriod.week => day.subtract(const Duration(days: 6)),
      GiftSalesPeriod.month => day.subtract(const Duration(days: 29)),
      GiftSalesPeriod.all => null,
    };
  }
}

class GiftSalesList extends ConsumerStatefulWidget {
  const GiftSalesList({super.key, this.clock = DateTime.now});

  /// Source of "now" (tests move it across midnight).
  final DateTime Function() clock;
  @override
  ConsumerState<GiftSalesList> createState() => _GiftSalesListState();
}

class _GiftSalesListState extends ConsumerState<GiftSalesList> {
  GiftSalesPeriod _period = GiftSalesPeriod.month;
  String? _status;

  /// Kept in state: a filter rebuilt from DateTime.now() on every build
  /// would re-create the provider each frame. It is tied to the calendar day
  /// it was made on and rebuilt when the day changes (a screen left open
  /// overnight must not show yesterday under «Сегодня»).
  late GiftSalesFilter _filter;
  late DateTime _filterDay;
  Timer? _midnight;

  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  GiftSalesFilter _makeFilter() {
    final now = widget.clock();
    _filterDay = _dayOf(now);
    _scheduleMidnight(now);
    return GiftSalesFilter(from: _period.from(now), status: _status);
  }

  void _scheduleMidnight(DateTime now) {
    _midnight?.cancel();
    final next = DateTime(now.year, now.month, now.day + 1);
    // +1 s: land safely on the new day
    _midnight = Timer(next.difference(now) + const Duration(seconds: 1), () {
      if (mounted) setState(() {}); // build() notices the new day
    });
  }

  @override
  void initState() {
    super.initState();
    _filter = _makeFilter();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    super.dispose();
  }

  void _set({GiftSalesPeriod? period, String? status, bool clearStatus = false}) {
    setState(() {
      _period = period ?? _period;
      if (clearStatus) {
        _status = null;
      } else if (status != null) {
        _status = status;
      }
      _filter = _makeFilter();
    });
  }

  @override
  Widget build(BuildContext context) {
    // the timer may be late (app suspended): any rebuild re-checks the day
    if (_dayOf(widget.clock()) != _filterDay) _filter = _makeFilter();
    final async = ref.watch(giftSalesProvider(_filter));
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final rows = async.value;
    String? summary;
    if (rows != null && rows.isNotEmpty) {
      final completed = rows.where((r) => r.sale.status == GiftSaleStatus.completed);
      final total = completed.fold<int>(0, (s, r) => s + r.sale.amount);
      final voided = rows.length - completed.length;
      summary = [
        l.commonDocumentsCount(rows.length),
        l.mktCompletedFor(Money.format(total)),
        if (voided > 0) l.mktVoidedCount('$voided'),
      ].join(' · ');
    }
    return LayoutBuilder(
      builder: (context, box) {
        final table = box.maxWidth >= 900;
        final chips = <Widget>[
          for (final p in GiftSalesPeriod.values)
            ChoiceChip(
              label: Text(p.labelIn(l)),
              selected: _period == p,
              onSelected: (_) => _set(period: p),
            ),
          Container(width: 1, height: DdSizesTokens.iconMd, color: c.borderDefault),
          ChoiceChip(label: Text(l.commonAll), selected: _status == null, onSelected: (_) => _set(clearStatus: true)),
          for (final e in giftSaleStatusLabelsIn(l).entries)
            ChoiceChip(
              label: Text(e.value),
              selected: _status == e.key,
              onSelected: (_) => _set(status: e.key),
            ),
        ];
        final cols = [
          CrmCol(l.commonDocument, flex: 2),
          CrmCol(l.commonCashier, flex: 2),
          CrmCol(l.mktColCards, flex: 3),
          CrmCol(l.commonCustomer, flex: 2),
          CrmCol(l.commonPayment, flex: 3),
          CrmCol(l.commonAmount, flex: 2, numeric: true),
          CrmCol(l.commonStatus, flex: 2),
        ];
        return CrmListCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Wrap, not a horizontal list: on a phone every filter stays visible.
              CrmFilterBar(summary: table ? summary : null, children: chips),
              if (!table && summary != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s8, DdSpace.s16, DdSpace.s4),
                  child: Text(summary, style: dd.type.bodySm.copyWith(color: c.textTertiary)),
                ),
              Expanded(
                child: AsyncView<List<GiftSaleRow>>(
                  value: async,
                  onRetry: () => ref.invalidate(giftSalesProvider(_filter)),
                  data: (rows) {
                    if (rows.isEmpty) {
                      return SingleChildScrollView(
                        child: CrmEmpty(
                          icon: DdIcons.receiptText,
                          title: l.mktGiftSalesEmptyTitle,
                          message: l.mktGiftSalesEmptyMessage,
                        ),
                      );
                    }
                    if (!table) {
                      return ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (_, i) => _SaleRow(
                          row: rows[i],
                          last: i == rows.length - 1,
                          onTap: () => showGiftCardDetail(context, rows[i].sale.giftCardId),
                        ),
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        CrmTableHead(cols: cols),
                        Expanded(
                          child: ListView.builder(
                            itemCount: rows.length,
                            itemBuilder: (_, i) => _saleTableRow(context, cols, rows[i], i == rows.length - 1),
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
      },
    );
  }

  Widget _saleTableRow(BuildContext context, List<CrmCol> cols, GiftSaleRow r, bool last) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final s = r.sale;
    final voided = s.status == GiftSaleStatus.voided;
    return CrmTableRow(
      cols: cols,
      divider: !last,
      onTap: () => showGiftCardDetail(context, s.giftCardId),
      cells: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('№${docNo(s.number, s.deviceCode)}', style: dd.type.mono.copyWith(color: c.primaryText)),
            Text(
              formatDateTime(s.createdAt),
              style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400),
            ),
          ],
        ),
        r.cashierName == null ? const CrmDash() : CrmCellText(r.cashierName!),
        Text(
          r.code,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: dd.type.mono.copyWith(color: c.textPrimary),
        ),
        r.customerName == null ? const CrmDash() : CrmCellText(r.customerName!),
        Text(
          giftPaymentsText(r.payments, l),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: dd.type.bodySm.copyWith(color: c.textSecondary, fontFeatures: crmTabular),
        ),
        CrmCellText(
          Money.format(s.amount),
          numeric: true,
          strong: true,
          style: voided ? TextStyle(decoration: TextDecoration.lineThrough, color: c.textTertiary) : null,
        ),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            giftSaleStatusPill(s.status, l),
            if (voided && s.voidReason != null)
              Text(
                l.mktReasonLower(s.voidReason!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400),
              ),
          ],
        ),
      ],
    );
  }
}

/// Phone row (LOY-08 list): number + code, amount; date, cashier, customer;
/// status pill and payments.
class _SaleRow extends StatelessWidget {
  const _SaleRow({required this.row, required this.onTap, required this.last});
  final GiftSaleRow row;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final s = row.sale;
    final voided = s.status == GiftSaleStatus.voided;
    final meta = dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400);
    return CrmRow(
      onTap: onTap,
      divider: !last,
      title: Row(
        children: [
          Text('№${docNo(s.number, s.deviceCode)}', style: dd.type.mono.copyWith(color: c.primaryText)),
          const SizedBox(width: DdSpace.s8),
          Expanded(
            child: Text(
              row.code,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: dd.type.mono.copyWith(color: c.textSecondary),
            ),
          ),
        ],
      ),
      meta: [
        [
          formatDateTime(s.createdAt),
          ?row.cashierName,
          ?row.customerName,
          if (voided && s.voidReason != null) l.mktReasonLower(s.voidReason!),
        ].join(' · '),
      ],
      metaWidget: Wrap(
        spacing: DdSpace.s8,
        runSpacing: DdSpace.s4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          giftSaleStatusPill(s.status, l),
          Text(giftPaymentsText(row.payments, l), style: meta, maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
      ),
      trailing: Text(
        Money.format(s.amount),
        style: dd.type.numericStrong.copyWith(
          decoration: voided ? TextDecoration.lineThrough : null,
          color: voided ? c.textTertiary : c.textPrimary,
        ),
      ),
    );
  }
}
