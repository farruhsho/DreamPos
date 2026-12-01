// Till picker items after the OptomStroy catalog (`product_card.dart`,
// `cart_line.dart`): the grid card, the list row, the add button and the
// stock line. A tap anywhere on an item adds the product (till speed); a
// right click or a long press asks the quantity first.
//
// The add button is drawn inside the item and the whole item is one tap
// target (one InkWell above the content), so the photo never hides the
// tap feedback and no control can take the scanner field's focus.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/design/design.dart';
import '../../../core/money.dart';
import '../../../core/widgets/product_photo.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m04_catalog/application/product_photo_store.dart';
import '../pos_providers.dart';

/// Stock state of an item (`dd-tile--low` / `--out`).
enum PosStockState { untracked, normal, low, out }

PosStockState posStockState(Product p) {
  if (!p.trackStock) return PosStockState.untracked;
  if (p.stockQty <= 0) return PosStockState.out;
  if (p.minStock > 0 && p.stockQty <= p.minStock) return PosStockState.low;
  return PosStockState.normal;
}

/// What the add button of an item shows and does.
enum PickerButtonState {
  /// An add of this product is running: a spinner, taps are ignored.
  busy,

  /// Already in the receipt: «В чеке · N — ещё +1» (+1, weight goods ask).
  inCart,

  /// Checkout would refuse it (no stock, negative stock not allowed): the
  /// button and the item are disabled. A scan still adds it, as before.
  unavailable,

  /// Weight goods: «Взвесить» asks the weight.
  addWeight,

  /// «Добавить».
  add,
}

/// The button state of [p]: mirrors the checkout stock rule
/// (`StockService` with `enforce`): tracked stock, the product does not
/// allow negative stock, the store setting `allow_negative_stock` is off
/// ([negativeAllowedGlobally]) and nothing is left.
PickerButtonState pickerButtonState(
  Product p,
  double inCartQty, {
  required bool negativeAllowedGlobally,
  required bool busy,
}) {
  if (busy) return PickerButtonState.busy;
  if (inCartQty > 0) return PickerButtonState.inCart;
  if (p.trackStock && !p.allowNegativeStock && !negativeAllowedGlobally && p.stockQty <= 0) {
    return PickerButtonState.unavailable;
  }
  if (Qty.isFractional(p.unit)) return PickerButtonState.addWeight;
  return PickerButtonState.add;
}

/// Price with the unit, for every unit as in OptomStroy («12 000 сум / кг»,
/// «42 000 сум / шт»).
String posPriceLabel(Product p, AppLocalizations l) =>
    p.unit.isEmpty ? Money.format(p.price) : '${Money.format(p.price)} / ${Qty.unitLabel(p.unit, l)}';

// Card anatomy (heights at text scale 1): border 1+1, padding 10 / 12,
// photo, 10, name 2 lines, 4, SKU, 8, stock line, 6, price, button 40.
const double _cardPadTop = 10;
const double _cardPadSide = DdSpace.s12;
const double _cardPadBottom = DdSpace.s12;
const double _gapPhoto = 10;
const double _gapSku = DdSpace.s4;
const double _gapStock = DdSpace.s8;
const double _gapPrice = DdSpace.s6;
const double _buttonHeight = 40;

double _lineExtra(TextStyle s, TextScaler scaler, [int lines = 1]) {
  final fs = s.fontSize ?? 14;
  final h = s.height ?? 1.2;
  return (scaler.scale(fs) - fs) * h * lines;
}

double _line(TextStyle s, TextScaler scaler) => scaler.scale(s.fontSize ?? 14) * (s.height ?? 1.2);

/// Height of a grid card: the token base (340, phone 310) plus what the
/// text lines grow by under [textScaler] (the button label scales down).
/// [width] is kept for the callers; the card height does not depend on it.
double productCardExtent(double width, {TextScaler textScaler = TextScaler.noScaling, bool phone = false}) {
  const t = DdType.standard;
  final base = phone ? DdSizesTokens.pickCardHeightPhone : DdSizesTokens.pickCardHeight;
  return base +
      _lineExtra(t.bodyStrong, textScaler, 2) +
      _lineExtra(t.caption, textScaler) +
      _lineExtra(t.label, textScaler) +
      _lineExtra(t.posPrice, textScaler);
}

/// Grid card (OptomStroy `ProductCard`): photo (scale-down, never cropped)
/// or the «Нет фото» plate, name (2 lines), SKU, stock line, price and the
/// full-width add button.
class ProductTile extends ConsumerStatefulWidget {
  const ProductTile({
    super.key,
    required this.product,
    required this.onTap,
    this.inCartQty = 0,
    this.onQty,
    this.busy = false,
    this.phone = false,
  });
  final Product product;
  final VoidCallback onTap;
  final double inCartQty;

  /// Right click / long press: ask the quantity, then add.
  final VoidCallback? onQty;
  final bool busy;
  final bool phone;

  @override
  ConsumerState<ProductTile> createState() => _ProductTileState();
}

class _ProductTileState extends ConsumerState<ProductTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final p = widget.product;
    final photo = ref.watch(productPhotosProvider.select((s) => s.imageOf(p.id)));
    final state = pickerButtonState(p, widget.inCartQty,
        negativeAllowedGlobally: ref.watch(posNegativeStockAllowedProvider), busy: widget.busy);
    final enabled = state != PickerButtonState.unavailable;
    final scaler = MediaQuery.textScalerOf(context);
    final nameStyle = dd.type.bodyStrong.copyWith(color: c.textPrimary);
    final sku = p.sku;

    final content = Padding(
      padding: const EdgeInsets.fromLTRB(_cardPadSide, _cardPadTop, _cardPadSide, _cardPadBottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: widget.phone ? DdSizesTokens.pickPhotoHeightPhone : DdSizesTokens.pickPhotoHeight,
            child: Stack(fit: StackFit.expand, children: [
              DdProductPhoto(
                image: photo,
                fit: BoxFit.scaleDown,
                background: Colors.transparent,
                placeholderColor: c.surface2,
                placeholderLabel: l.posNoPhoto,
                iconSize: DdSizesTokens.iconLg,
              ),
              if (p.isFavorite)
                PositionedDirectional(
                  top: 0,
                  end: 0,
                  child: DdIcon(DdIcons.star, size: DdSizesTokens.iconSm, color: c.warningText),
                ),
            ]),
          ),
          const SizedBox(height: _gapPhoto),
          SizedBox(
            height: _line(nameStyle, scaler) * 2,
            child: Tooltip(
              message: p.name,
              waitDuration: const Duration(milliseconds: 600),
              excludeFromSemantics: true,
              child: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: nameStyle),
            ),
          ),
          const SizedBox(height: _gapSku),
          // Never blank (OptomStroy «Артикул не указан»): the line keeps the
          // cards of a grid aligned without an empty band under the name.
          Text(
            sku == null || sku.trim().isEmpty ? l.posSkuMissing : l.posSku(sku),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: dd.type.caption.copyWith(color: c.textTertiary),
          ),
          const SizedBox(height: _gapStock),
          StockLine(product: p),
          const SizedBox(height: _gapPrice),
          _PriceLine(product: p),
          const Spacer(),
          PickerAddButton(state: state, product: p, inCartQty: widget.inCartQty),
        ],
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: DdRadius.borderLg,
          border: Border.all(color: _hover && enabled ? c.borderStrong : c.borderDefault),
          boxShadow: _hover && enabled ? dd.shadows.md : dd.shadows.xs,
        ),
        child: ClipRRect(
          borderRadius: DdRadius.borderLg,
          child: MergeSemantics(
            child: Stack(fit: StackFit.expand, children: [
              content,
              Positioned.fill(child: _TapLayer(enabled: enabled, onTap: widget.onTap, onQty: widget.onQty)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The tap feedback above an item (ink is painted on its Material, and the
/// photo would otherwise hide it). Never focusable: keyboard focus stays on
/// the scanner field.
class _TapLayer extends StatelessWidget {
  const _TapLayer({required this.enabled, required this.onTap, this.onQty});
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback? onQty;

  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: enabled ? onTap : null,
          onLongPress: enabled ? onQty : null,
          onSecondaryTap: enabled ? onQty : null,
          canRequestFocus: false,
        ),
      );
}

/// Stock of an item: icon + text, coloured by state.
class StockLine extends StatelessWidget {
  const StockLine({super.key, required this.product, this.short = false});
  final Product product;

  /// Table cell: only the quantity or «Нет».
  final bool short;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final p = product;
    final qty = Qty.format(p.stockQty, p.unit, l);
    final (DdIconData? icon, Color color, String text) = switch (posStockState(p)) {
      PosStockState.normal => (DdIcons.checkCircle, c.successText, short ? qty : l.posTileStock(qty)),
      PosStockState.low => (DdIcons.alertTriangle, c.warningText, short ? qty : l.posTileLow(qty)),
      PosStockState.out => (DdIcons.xCircle, c.textTertiary, short ? l.posOutShort : l.posTileOut),
      PosStockState.untracked => (null, c.textTertiary, l.posNoStockTracking),
    };
    return Row(children: [
      if (icon != null) ...[
        DdIcon(icon, size: DdSizesTokens.iconXs, color: color),
        const SizedBox(width: DdSpace.s6),
      ],
      Flexible(
        child: Text(text,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: dd.type.label.copyWith(color: color)),
      ),
    ]);
  }
}

/// «12 000 сум / кг», «42 000 сум / шт»: the price strong in the primary text colour, the unit
/// smaller; shrinks to fit instead of wrapping.
class _PriceLine extends StatelessWidget {
  const _PriceLine({required this.product, this.style});
  final Product product;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final p = product;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: Money.format(p.price), style: (style ?? dd.type.posPrice).copyWith(color: c.primaryText)),
          if (p.unit.isNotEmpty)
            TextSpan(
                text: ' / ${Qty.unitLabel(p.unit, l)}', style: dd.type.bodySm.copyWith(color: c.textTertiary)),
        ]),
        maxLines: 1,
      ),
    );
  }
}

/// The add button of an item (drawn only: the item's tap layer handles the
/// tap). [compact] is the short table/list label («Ещё · N», «Нет»).
class PickerAddButton extends StatelessWidget {
  const PickerAddButton({
    super.key,
    required this.state,
    required this.product,
    required this.inCartQty,
    this.compact = false,
    this.height = _buttonHeight,
  });
  final PickerButtonState state;
  final Product product;
  final double inCartQty;
  final bool compact;
  final double height;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final qty = Qty.format(inCartQty, product.unit, l);
    final weight = Qty.isFractional(product.unit);
    final (Color bg, Color border, Color fg) = switch (state) {
      PickerButtonState.inCart => (c.primarySubtle, c.primaryBorder, c.primaryText),
      PickerButtonState.unavailable => (c.surface2, c.surface2, c.textTertiary),
      _ => (c.primary, c.primary, c.onPrimary),
    };
    final String label = switch (state) {
      PickerButtonState.busy => '',
      PickerButtonState.inCart =>
        compact ? l.posMoreShort(qty) : (weight ? l.posInCartWeigh(qty) : l.posInCartMore(qty)),
      PickerButtonState.unavailable => compact ? l.posOutShort : l.posTileOut,
      PickerButtonState.addWeight => l.posWeigh,
      PickerButtonState.add => l.posAdd,
    };
    final DdIconData? icon = switch (state) {
      PickerButtonState.addWeight => DdIcons.scale,
      PickerButtonState.add => DdIcons.plus,
      _ => null,
    };
    final Widget child = state == PickerButtonState.busy
        ? SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[
                DdIcon(icon, size: DdSizesTokens.iconSm, color: fg),
                const SizedBox(width: DdSpace.s6),
              ],
              Text(label, maxLines: 1, style: dd.type.bodyStrong.copyWith(color: fg)),
            ]),
          );
    return Semantics(
      button: true,
      enabled: state != PickerButtonState.unavailable,
      child: Container(
        key: ValueKey('pick-add-${product.id}'),
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: DdRadius.borderMd,
          border: Border.all(color: border, width: state == PickerButtonState.inCart ? 1.5 : 1),
        ),
        child: child,
      ),
    );
  }
}

/// List row (OptomStroy list view): photo box, name with SKU, stock and
/// price columns, add button. [phone]: a 56 row with a 40 thumbnail and a
/// round «+».
class ProductListRow extends ConsumerStatefulWidget {
  const ProductListRow({
    super.key,
    required this.product,
    required this.onTap,
    this.inCartQty = 0,
    this.onQty,
    this.busy = false,
    this.phone = false,
  });
  final Product product;
  final VoidCallback onTap;
  final double inCartQty;
  final VoidCallback? onQty;
  final bool busy;
  final bool phone;

  /// Row height: desktop 76 (photo 60 + 2×8), phone `row-pos`.
  static double extent({required bool phone, TextScaler textScaler = TextScaler.noScaling}) {
    const t = DdType.standard;
    if (phone) {
      return DdSizesTokens.rowPos + _lineExtra(t.bodyStrong, textScaler) + _lineExtra(t.caption, textScaler);
    }
    return 76 + _lineExtra(t.heading3, textScaler) + _lineExtra(t.caption, textScaler);
  }

  @override
  ConsumerState<ProductListRow> createState() => _ProductListRowState();
}

class _ProductListRowState extends ConsumerState<ProductListRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final p = widget.product;
    final photo = ref.watch(productPhotosProvider.select((s) => s.imageOf(p.id)));
    final state = pickerButtonState(p, widget.inCartQty,
        negativeAllowedGlobally: ref.watch(posNegativeStockAllowedProvider), busy: widget.busy);
    final enabled = state != PickerButtonState.unavailable;
    final sku = p.sku;
    final skuText = sku == null || sku.isEmpty ? null : l.posSku(sku);

    final Widget row;
    if (widget.phone) {
      final inCart = state == PickerButtonState.inCart;
      row = Padding(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
        child: Row(children: [
          DdProductThumb(image: photo),
          const SizedBox(width: DdSpace.s12),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
              Row(children: [
                Flexible(child: StockLine(product: p, short: true)),
                const SizedBox(width: DdSpace.s8),
                Flexible(child: _PriceLine(product: p, style: dd.type.bodyStrong)),
              ]),
            ]),
          ),
          const SizedBox(width: DdSpace.s8),
          SizedBox(
            width: inCart ? null : DdSizesTokens.controlLg,
            child: inCart || state == PickerButtonState.unavailable
                ? PickerAddButton(
                    state: state, product: p, inCartQty: widget.inCartQty, compact: true, height: DdSizesTokens.controlLg)
                : _RoundPlus(state: state),
          ),
        ]),
      );
    } else {
      row = LayoutBuilder(builder: (context, box) {
        final narrow = box.maxWidth < 860;
        final stockW = narrow ? 120.0 : 150.0;
        final priceW = narrow ? 140.0 : 150.0;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s8),
          child: Row(children: [
            SizedBox(
              width: 72,
              height: 60,
              child: DdProductPhoto(
                image: photo,
                fit: BoxFit.scaleDown,
                background: Colors.transparent,
                placeholderColor: c.surface2,
                iconSize: DdSizesTokens.iconMd,
              ),
            ),
            const SizedBox(width: DdSpace.s16),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: dd.type.heading3.copyWith(color: c.textPrimary)),
                if (skuText != null)
                  Text(skuText,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: dd.type.caption.copyWith(color: c.textTertiary)),
                if (narrow) StockLine(product: p),
              ]),
            ),
            if (!narrow) ...[const SizedBox(width: DdSpace.s12), SizedBox(width: stockW, child: StockLine(product: p))],
            const SizedBox(width: DdSpace.s12),
            SizedBox(width: priceW, child: _PriceLine(product: p)),
            const SizedBox(width: DdSpace.s12),
            SizedBox(
              width: narrow ? 132 : 168,
              child: PickerAddButton(state: state, product: p, inCartQty: widget.inCartQty, compact: narrow),
            ),
          ]),
        );
      });
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          color: _hover && enabled ? c.surface2 : c.surface,
          borderRadius: DdRadius.borderLg,
          border: Border.all(color: _hover && enabled ? c.borderStrong : c.borderDefault),
        ),
        child: ClipRRect(
          borderRadius: DdRadius.borderLg,
          child: MergeSemantics(
            child: Stack(fit: StackFit.expand, children: [
              row,
              Positioned.fill(child: _TapLayer(enabled: enabled, onTap: widget.onTap, onQty: widget.onQty)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Round «+» of a phone row (the 56 touch target is the whole row).
class _RoundPlus extends StatelessWidget {
  const _RoundPlus({required this.state});
  final PickerButtonState state;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Container(
      width: DdSizesTokens.controlLg,
      height: DdSizesTokens.controlLg,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.primary, borderRadius: DdRadius.borderFull),
      child: state == PickerButtonState.busy
          ? SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary))
          : DdIcon(state == PickerButtonState.addWeight ? DdIcons.scale : DdIcons.plus,
              size: DdSizesTokens.iconMd, color: c.onPrimary),
    );
  }
}
