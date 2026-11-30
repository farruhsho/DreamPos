import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../core/widgets/widgets.dart';
import '../stock/stock_ui.dart';
import '../../modules/m07_purchasing/application/purchasing_logic.dart';
import '../../l10n/l10n.dart';

String _pct(double v) => '${v > 0 ? '+' : ''}${v.toStringAsFixed(1).replaceAll('.', ',')}%';

const double _wPrice = 140;
const double _wChange = 140;
const double _wChevron = 40;

/// «Контроль закупочных цен» ↔ PUR-14: purchase cost history per product in
/// one list card (search, period, «Рост цены» switch, table rows that
/// expand into the receipt history).
class PriceControlTab extends ConsumerStatefulWidget {
  const PriceControlTab({super.key});
  @override
  ConsumerState<PriceControlTab> createState() => _PriceControlTabState();
}

class _PriceControlTabState extends ConsumerState<PriceControlTab> {
  String _q = '';
  bool _spikesOnly = false;
  int _days = 180;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final products = ref.watch(purProductMapProvider).value ?? const {};
    final filters = Wrap(
      spacing: DdSpace.s12,
      runSpacing: DdSpace.s8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 320,
          child: SearchField(hint: l.commonProduct, onChanged: (v) => setState(() => _q = v)),
        ),
        SegmentedButton<int>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: [
            ButtonSegment(value: 30, label: Text(l.purDaysShort('30'))),
            ButtonSegment(value: 90, label: Text(l.purDaysShort('90'))),
            ButtonSegment(value: 180, label: Text(l.purDaysShort('180'))),
            ButtonSegment(value: 365, label: Text(l.commonYear)),
          ],
          selected: {_days},
          onSelectionChanged: (v) => setState(() => _days = v.first),
        ),
        // dd-switch row «Рост цены > 10%».
        InkWell(
          onTap: () => setState(() => _spikesOnly = !_spikesOnly),
          borderRadius: DdRadius.borderMd,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DdSwitch(value: _spikesOnly, onChanged: (v) => setState(() => _spikesOnly = v)),
              const SizedBox(width: DdSpace.s4),
              Text(l.purPriceRiseFilter, style: t.body.copyWith(color: c.textPrimary)),
              const SizedBox(width: DdSpace.s8),
            ],
          ),
        ),
      ],
    );
    return DdListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DdFilterBar(child: filters),
          Expanded(
            child: AsyncView(
              value: ref.watch(purReceiptMovementsProvider(_days)),
              data: (moves) {
                final hist = buildPriceHistory(moves);
                final q = _q.toLowerCase();
                final entries =
                    hist.entries.where((e) {
                      final last = e.value.last;
                      if (_spikesOnly && !last.isSpike) return false;
                      final name = products[e.key]?.name ?? '';
                      return q.isEmpty || name.toLowerCase().contains(q);
                    }).toList()..sort((a, b) {
                      // Spikes first, then by largest last change.
                      final ca = a.value.last.changePercent ?? -1e9;
                      final cb = b.value.last.changePercent ?? -1e9;
                      return cb.compareTo(ca);
                    });
                final spikes = hist.values.where((v) => v.last.isSpike).length;
                if (hist.isEmpty) {
                  return DdEmptyState(title: l.purPricesEmpty, message: l.purPricesEmptyMessage);
                }
                return LayoutBuilder(
                  builder: (context, box) {
                    final wide = box.maxWidth >= 720;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // `dd-filterbar__summary`.
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
                          child: Text(
                            l.purPricesSummary('${hist.length}', '$spikes'),
                            style: t.bodySm.copyWith(color: spikes > 0 ? c.dangerText : c.textTertiary),
                          ),
                        ),
                        if (wide && entries.isNotEmpty)
                          DdTableHeadRow(
                            trailingWidth: _wChevron,
                            cells: [
                              DdHeadCell(l.purProductSupplier),
                              DdHeadCell(l.commonPrice, width: _wPrice, numeric: true),
                              DdHeadCell(l.purChangeLabel, width: _wChange, numeric: true),
                            ],
                          ),
                        Expanded(
                          child: entries.isEmpty
                              ? DdEmptyState(kind: DdEmptyKind.noResults, title: l.purNoProductsForFilter)
                              : ListView.builder(
                                  itemCount: entries.length,
                                  itemBuilder: (_, i) => _ProductHistory(
                                    product: products[entries[i].key],
                                    points: entries[i].value,
                                    wide: wide,
                                  ),
                                ),
                        ),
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

class _ProductHistory extends StatelessWidget {
  const _ProductHistory({required this.product, required this.points, required this.wide});
  final Product? product;
  final List<PricePoint> points;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final last = points.last;
    final prev = points.length > 1 ? points[points.length - 2] : null;
    final ch = last.changePercent;
    // `dd-delta`: rising cost is bad (danger), falling is good (success).
    final Widget change = ch == null
        ? Text('—', style: t.numeric.copyWith(color: c.textTertiary))
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              DdCostDelta(ch == 0 ? l.purNoChange : _pct(ch), up: ch > 0, flat: ch == 0),
              if (last.isSpike) Text(l.purPriceRiseChip, style: t.caption.copyWith(color: c.dangerText)),
            ],
          );
    final price = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(Money.format(last.unitCost), style: t.numericStrong.copyWith(color: c.textPrimary)),
        if (prev != null)
          Text(l.invWasPrice(Money.format(prev.unitCost)), style: t.caption.merge(t.numeric).copyWith(color: c.textTertiary)),
      ],
    );
    final sub = l.purLastReceipt(formatDate(last.at), '${points.length}') +
        (product != null ? l.purRetailSuffix(Money.format(product!.price)) : '');
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
      child: ExpansionTile(
        tilePadding: const EdgeInsetsDirectional.only(start: DdSpace.s16, end: DdSpace.s8),
        shape: const Border(),
        collapsedShape: const Border(),
        backgroundColor: c.surface,
        childrenPadding: EdgeInsets.zero,
        title: Text(
          product?.name ?? l.purDeletedProduct,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.bodyStrong.copyWith(color: c.textPrimary),
        ),
        subtitle: Text(sub, maxLines: wide ? 1 : 2, overflow: TextOverflow.ellipsis, style: t.bodySm.copyWith(color: c.textTertiary)),
        // Custom trailing keeps an expand chevron so the row reads as expandable.
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (wide) ...[
              SizedBox(width: _wPrice, child: Align(alignment: AlignmentDirectional.centerEnd, child: price)),
              const SizedBox(width: DdSpace.s12),
              SizedBox(width: _wChange, child: Align(alignment: AlignmentDirectional.centerEnd, child: change)),
            ] else
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(Money.format(last.unitCost), style: t.numericStrong.copyWith(color: c.textPrimary)),
                  if (ch != null) DdCostDelta(ch == 0 ? l.purNoChange : _pct(ch), up: ch > 0, flat: ch == 0),
                ],
              ),
            SizedBox(
              width: _wChevron,
              child: DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconSm, color: c.textTertiary),
            ),
          ],
        ),
        // Inline expansion: the receipts as a `surface2` `pu-list`.
        children: [
          Container(
            color: c.surface2,
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s4),
            child: Column(
              children: [
                for (final (i, p) in points.reversed.indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
                    decoration: BoxDecoration(
                      border: i == 0 ? null : Border(top: BorderSide(color: c.borderSubtle)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${formatDateTime(p.at)} · ${Qty.format(p.qty, product?.unit)}',
                            style: t.bodySm.merge(t.numeric).copyWith(color: c.textSecondary),
                          ),
                        ),
                        Text(Money.format(p.unitCost), style: t.numeric.copyWith(color: c.textPrimary)),
                        SizedBox(
                          width: 96,
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: p.changePercent == null
                                ? const SizedBox.shrink()
                                : DdCostDelta(
                                    _pct(p.changePercent!),
                                    up: p.changePercent! > 0,
                                    flat: p.changePercent == 0,
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
