// Till picker table view (OptomStroy «Компакт»): one surface box with a
// pinned header row (Артикул / Наименование / Наличие / Цена) and 56 px rows
// (`row-pos`: a touch till; OptomStroy uses 50). A tap on a row adds the
// product, a right click or a long press asks the quantity first.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/design/design.dart';
import '../../../l10n/l10n.dart';
import '../pos_providers.dart';
import 'product_tile.dart';

const double _colSku = 120;
const double _colStock = 150;
const double _colPrice = 150;
const double _colButton = 132;

/// Narrowest table box: the fixed columns, their four gaps, the row padding
/// and 120 px for the name. Below it the picker shows the list instead (the
/// chosen view is kept and comes back on a wider window).
const double kPickerTableMinWidth =
    _colSku + _colStock + _colPrice + _colButton + 4 * DdSpace.s12 + 2 * DdSpace.s16 + 120;

/// The table as slivers: the pinned header and the rows built by
/// [rowBuilder] (each a [ProductTableRow]); [findIndex] keeps rows by key.
class PickerTable extends StatelessWidget {
  const PickerTable({super.key, required this.count, required this.rowBuilder, this.findIndex});
  final int count;
  final Widget Function(BuildContext context, int index) rowBuilder;
  final int? Function(Key key)? findIndex;

  /// Height of a row at [textScaler].
  static double rowExtent(TextScaler textScaler) {
    const t = DdType.standard;
    final fs = t.bodyStrong.fontSize ?? 14;
    return DdSizesTokens.rowPos + (textScaler.scale(fs) - fs) * (t.bodyStrong.height ?? 1.4);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DdRadius.borderLg,
        border: Border.all(color: c.borderDefault),
      ),
      sliver: SliverMainAxisGroup(slivers: [
        SliverPersistentHeader(pinned: true, delegate: _HeaderDelegate(c.surface2)),
        SliverFixedExtentList(
          itemExtent: rowExtent(MediaQuery.textScalerOf(context)),
          delegate: SliverChildBuilderDelegate(
            rowBuilder,
            childCount: count,
            findChildIndexCallback: findIndex,
            addAutomaticKeepAlives: false,
          ),
        ),
      ]),
    );
  }
}

class _HeaderDelegate extends SliverPersistentHeaderDelegate {
  _HeaderDelegate(this.fill);
  final Color fill;

  @override
  double get minExtent => DdSizesTokens.rowHeader;
  @override
  double get maxExtent => DdSizesTokens.rowHeader;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final style = dd.type.tableHead.copyWith(color: c.textSecondary);
    Widget cell(String s, {double? width, TextAlign align = TextAlign.start}) {
      final t = Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: align, style: style);
      return width == null ? Expanded(child: t) : SizedBox(width: width, child: t);
    }

    return Container(
      key: const Key('pos-table-header'),
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(DdRadius.lg)),
        border: Border(bottom: BorderSide(color: c.borderDefault)),
      ),
      alignment: Alignment.centerLeft,
      child: Row(children: [
        cell(l.posColSku, width: _colSku),
        const SizedBox(width: DdSpace.s12),
        cell(l.posColName),
        const SizedBox(width: DdSpace.s12),
        cell(l.posColStock, width: _colStock),
        const SizedBox(width: DdSpace.s12),
        cell(l.posColPrice, width: _colPrice, align: TextAlign.end),
        const SizedBox(width: DdSpace.s12 + _colButton),
      ]),
    );
  }

  @override
  bool shouldRebuild(_HeaderDelegate old) => old.fill != fill;
}

/// One table row.
class ProductTableRow extends ConsumerStatefulWidget {
  const ProductTableRow({
    super.key,
    required this.product,
    required this.onTap,
    this.inCartQty = 0,
    this.onQty,
    this.busy = false,
  });
  final Product product;
  final VoidCallback onTap;
  final double inCartQty;
  final VoidCallback? onQty;
  final bool busy;

  @override
  ConsumerState<ProductTableRow> createState() => _ProductTableRowState();
}

class _ProductTableRowState extends ConsumerState<ProductTableRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final p = widget.product;
    final state = pickerButtonState(p, widget.inCartQty,
        negativeAllowedGlobally: ref.watch(posNegativeStockAllowedProvider), busy: widget.busy);
    final enabled = state != PickerButtonState.unavailable;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        color: _hover && enabled ? c.surface2 : Colors.transparent,
        child: InkWell(
          onTap: enabled ? widget.onTap : null,
          onLongPress: enabled ? widget.onQty : null,
          onSecondaryTap: enabled ? widget.onQty : null,
          canRequestFocus: false,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
            child: Row(children: [
              SizedBox(
                width: _colSku,
                child: Text(p.sku ?? '',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: dd.type.mono.copyWith(color: c.textSecondary)),
              ),
              const SizedBox(width: DdSpace.s12),
              Expanded(
                child: Text(p.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
              ),
              const SizedBox(width: DdSpace.s12),
              SizedBox(width: _colStock, child: StockLine(product: p, short: true)),
              const SizedBox(width: DdSpace.s12),
              SizedBox(
                width: _colPrice,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(posPriceLabel(p, context.l10n),
                      maxLines: 1, style: dd.type.numericStrong.copyWith(color: c.primaryText)),
                ),
              ),
              const SizedBox(width: DdSpace.s12),
              SizedBox(
                width: _colButton,
                child: PickerAddButton(
                    state: state, product: p, inCartQty: widget.inCartQty, compact: true, height: DdSizesTokens.controlMd),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
