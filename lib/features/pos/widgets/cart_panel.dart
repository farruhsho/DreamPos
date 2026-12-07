// Right side of the till (or a full page on phones): customer, lines,
// totals with live pricing, promo code / order discount and the Pay button
// (POS-01-main `dd-pos__cart`, POS-01-empty, POS-17 customer chip).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/design/design.dart';
import '../../../core/money.dart';
import '../../../core/permissions.dart';
import '../../../core/providers.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m11_marketing/domain/pricing.dart';
import '../../../modules/m08_pos/application/cart_controller.dart';
import '../../../modules/m08_pos/application/parked_carts.dart';
import '../../../modules/m08_pos/application/receipt.dart' show receiptShareSupported;
import '../../../modules/m04_catalog/application/product_photo_store.dart';
import '../pos_actions.dart';
import '../pos_providers.dart';
import 'pos_ui.dart';

/// Narrowest park button that still fits its F8 hint on one line.
const double _kParkHintMinWidth = 176;

class CartPanel extends ConsumerWidget {
  const CartPanel({super.key, this.refocus, this.showHeader = true, this.onSold});
  final VoidCallback? refocus;
  final bool showHeader;
  final VoidCallback? onSold;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = PosActions(context, ref, refocus: refocus, onSold: onSold);
    final cart = ref.watch(cartProvider);
    final quote = ref.watch(cartQuoteProvider);
    final c = context.dd.colors;

    return Material(
      color: c.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showHeader) _CartHeader(actions: a),
          _CustomerBox(actions: a),
          Expanded(
            child: cart.isEmpty ? _EmptyCart(actions: a) : _Lines(actions: a, cart: cart, quote: quote.value),
          ),
          _Totals(actions: a, cart: cart, quote: quote),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ menu

/// Receipt actions menu (`dd-menu` rows, 56 high): pre-check, park, parked,
/// seller, gift card sale, clear. Shared by the cart header and the phone cart
/// page.
class PosCartMenu extends ConsumerWidget {
  const PosCartMenu({super.key, required this.actions, this.includeParked = true});
  final PosActions actions;
  final bool includeParked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    final canSellGift = ref.watch(sessionProvider)?.can(Perm.sell) ?? false;
    final l = context.l10n;
    final giftHint = giftSaleMenuHint(
      canSell: canSellGift,
      hasShift: ref.watch(currentShiftProvider).value != null,
      l: l,
    );
    final dd = context.dd;
    final c = dd.colors;
    final keys = posIsDesktop;

    Widget row(
      DdIconData icon,
      String label, {
      String? hotkey,
      String? sub,
      bool danger = false,
      bool enabled = true,
    }) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: DdSizesTokens.touchPos, minWidth: 240),
      child: Row(
        children: [
          DdIcon(
            icon,
            size: DdSizesTokens.iconMd,
            color: !enabled
                ? c.textDisabled
                : danger
                ? c.dangerText
                : c.textSecondary,
          ),
          const SizedBox(width: DdSpace.s12),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: dd.type.posBody.copyWith(color: enabled ? c.textPrimary : c.textDisabled)),
                if (sub != null) Text(sub, style: dd.type.caption.copyWith(color: c.textTertiary)),
              ],
            ),
          ),
          if (hotkey != null && keys) ...[const SizedBox(width: DdSpace.s16), PosKbd(hotkey)],
        ],
      ),
    );

    return PopupMenuButton<String>(
      tooltip: l.posCartActions,
      icon: const DdIcon(DdIcons.moreHorizontal, size: DdSizesTokens.iconLg),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(DdSizesTokens.touchPos),
        shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderLg),
        foregroundColor: c.textSecondary,
      ),
      onSelected: (v) => switch (v) {
        'precheck' => actions.preCheck(),
        'precheck-share' => actions.preCheck(share: true),
        'park' => actions.park(),
        'parked' => actions.showParked(),
        'seller' => actions.chooseSeller(),
        'clear' => actions.clearCart(),
        'gift' => actions.sellGiftCard(),
        _ => null,
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'precheck',
          enabled: cart.isNotEmpty,
          child: row(DdIcons.printer, l.posPreCheck, hotkey: 'Shift+F12', enabled: cart.isNotEmpty),
        ),
        if (receiptShareSupported)
          PopupMenuItem(
            value: 'precheck-share',
            enabled: cart.isNotEmpty,
            child: row(DdIcons.share, l.posSharePreCheck, enabled: cart.isNotEmpty),
          ),
        PopupMenuItem(
          value: 'park',
          enabled: cart.isNotEmpty,
          child: row(DdIcons.pause, l.posPark, hotkey: 'F8', enabled: cart.isNotEmpty),
        ),
        if (includeParked)
          PopupMenuItem(
            value: 'parked',
            child: row(DdIcons.clock, l.posParkedShort, hotkey: 'F9'),
          ),
        PopupMenuItem(value: 'seller', child: row(DdIcons.userCheck, l.posSeller)),
        PopupMenuItem(
          value: 'gift',
          enabled: canSellGift,
          child: row(DdIcons.gift, l.posSellGiftCard, sub: giftHint, enabled: canSellGift),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'clear',
          enabled: cart.isNotEmpty,
          child: row(DdIcons.trash, l.posClearCart, danger: true, enabled: cart.isNotEmpty),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ header

class _CartHeader extends ConsumerWidget {
  const _CartHeader({required this.actions});
  final PosActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    final parked = ref.watch(parkedCartsProvider).value?.length ?? 0;
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final users = ref.watch(posActiveUsersProvider).value ?? const <User>[];
    String? sellerName;
    for (final u in users) {
      if (u.id == cart.sellerId) sellerName = u.name;
    }
    final meta = dd.type.body.copyWith(color: c.textTertiary);
    return Container(
      padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s12, DdSpace.s12, DdSpace.s12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.borderSubtle)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(l.commonReceipt, style: dd.type.posHeading.copyWith(color: c.textPrimary)),
                Text(
                  cart.isEmpty ? l.posNewReceipt : '${l.posNewReceipt} · ${l.posPositions('${cart.lines.length}')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: meta,
                ),
                // the seller (consultant) is part of the meta line; tapping it
                // opens the seller choice as the old header button did
                Tooltip(
                  message: l.posSellerTooltip,
                  child: InkWell(
                    canRequestFocus: false,
                    borderRadius: DdRadius.borderXs,
                    onTap: actions.chooseSeller,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DdIcon(DdIcons.userCheck, size: DdSizesTokens.iconXs, color: c.textTertiary),
                        const SizedBox(width: DdSpace.s4),
                        Flexible(
                          child: Text(
                            sellerName == null ? l.posSeller : l.posSellerValue(sellerName),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: meta.copyWith(
                              decoration: TextDecoration.underline,
                              decorationStyle: TextDecorationStyle.dotted,
                              decorationColor: c.textTertiary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: DdSpace.s8),
          PosIconButton(
            key: const Key('pos-precheck'),
            icon: DdIcons.printer,
            tooltip: l.posPreCheckTooltip,
            onPressed: cart.isEmpty ? null : () => actions.preCheck(),
          ),
          PosIconButton(icon: DdIcons.clock, tooltip: l.posParkedTooltip, onPressed: actions.showParked, badge: parked),
          PosCartMenu(actions: actions),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ customer

class _CustomerBox extends ConsumerWidget {
  const _CustomerBox({required this.actions});
  final PosActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(cartProvider.select((c) => c.customerId));
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final compact = context.isCompact;
    Widget frame(Widget child) => Container(
      padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s12, DdSpace.s20, DdSpace.s12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.borderSubtle)),
      ),
      child: child,
    );
    if (id == null) {
      // `dd-customer-chip--empty`: full-width pill, dashed `border-strong`,
      // user-plus 16 and a `dd-kbd` F4 where a keyboard is likely.
      final kbd = posIsDesktop && !compact;
      return frame(
        CustomPaint(
          foregroundPainter: _DashedStadiumPainter(c.borderStrong),
          child: OutlinedButton(
            onPressed: actions.attachCustomer,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(DdSizesTokens.touchPos),
              shape: const StadiumBorder(),
              side: BorderSide.none,
              backgroundColor: c.surface,
              foregroundColor: c.textSecondary,
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20),
            ),
            child: Row(
              children: [
                DdIcon(DdIcons.userPlus, size: DdSizesTokens.iconSm, color: c.textSecondary),
                const SizedBox(width: DdSpace.s12),
                Expanded(
                  child: Text(
                    // keyboard hints only where a keyboard is likely (not on phones)
                    compact || kbd ? l.commonCustomer : l.posCustomerF4,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: dd.type.posBody.copyWith(color: c.textSecondary),
                  ),
                ),
                if (kbd) ...[const SizedBox(width: DdSpace.s8), const PosKbd('F4')],
              ],
            ),
          ),
        ),
      );
    }
    final cust = ref.watch(cartCustomerProvider).value;
    final loyalty = ref.watch(settingProvider('loyalty_enabled')) == '1';
    final name = cust?.name ?? ref.watch(cartProvider.select((s) => s.customerName)) ?? '…';
    final metaStyle = dd.type.posLabel.copyWith(color: c.textTertiary);
    final metaParts = <InlineSpan>[];
    void add(String text, [Color? color]) {
      if (metaParts.isNotEmpty) metaParts.add(const TextSpan(text: ' · '));
      metaParts.add(
        TextSpan(
          text: text,
          style: color == null ? null : TextStyle(color: color),
        ),
      );
    }

    if (cust != null) {
      if (cust.phone != null && cust.phone!.isNotEmpty) add(cust.phone!);
      if (cust.discountPercent > 0) add(l.posCustDiscount(cust.discountPercent.toStringAsFixed(0)));
      if (loyalty || cust.bonusBalance > 0) add(l.posCustBonus(Money.format(cust.bonusBalance)));
      if (cust.debtBalance > 0 || cust.debtLimit > 0) {
        add(
          l.posCustDebt(Money.format(cust.debtBalance)) +
              (cust.debtLimit > 0 ? ' / ${l.posCustDebtLimit(Money.format(cust.debtLimit))}' : ''),
          cust.debtBalance > 0 ? c.dangerText : null,
        );
      }
    }
    // `dd-customer-chip`: avatar, name, meta, round ×.
    return frame(
      Container(
        constraints: const BoxConstraints(minHeight: DdSizesTokens.touchPos),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: DdRadius.borderFull,
          border: Border.all(color: c.borderDefault),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            canRequestFocus: false,
            customBorder: const StadiumBorder(),
            hoverColor: c.surface2,
            onTap: actions.attachCustomer,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(DdSpace.s8, DdSpace.s6, DdSpace.s4, DdSpace.s6),
              child: Row(
                children: [
                  PosAvatar(name: name),
                  const SizedBox(width: DdSpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: dd.type.posBodyStrong.copyWith(color: c.textPrimary),
                        ),
                        if (metaParts.isNotEmpty)
                          Text.rich(
                            TextSpan(children: metaParts),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: metaStyle,
                          ),
                      ],
                    ),
                  ),
                  PosIconButton(
                    icon: DdIcons.x,
                    tooltip: l.posDetachCustomer,
                    onPressed: actions.detachCustomer,
                    size: DdSizesTokens.controlLg,
                    round: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ empty

class _EmptyCart extends ConsumerWidget {
  const _EmptyCart({required this.actions});
  final PosActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final parked = ref.watch(parkedCartsProvider).value?.length ?? 0;
    final keys = posIsDesktop && !context.isCompact;
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Padding(
            padding: const EdgeInsets.all(DdSpace.s24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: DdSizesTokens.emptyDisc,
                  height: DdSizesTokens.emptyDisc,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: c.surface3, shape: BoxShape.circle),
                  child: DdIcon(DdIcons.scan, size: DdSizesTokens.iconLg, color: c.textSecondary),
                ),
                const SizedBox(height: DdSpace.s16),
                Text(
                  l.posCartEmpty,
                  textAlign: TextAlign.center,
                  style: dd.type.heading3.copyWith(color: c.textPrimary),
                ),
                const SizedBox(height: DdSpace.s6),
                Text(
                  l.posCartEmptyHint,
                  textAlign: TextAlign.center,
                  style: dd.type.body.copyWith(color: c.textSecondary),
                ),
                if (keys) ...[
                  const SizedBox(height: DdSpace.s20),
                  PosKeyHint(keys: const ['F2'], label: l.posHintSearch),
                  if (parked > 0) ...[
                    const SizedBox(height: DdSpace.s8),
                    PosKeyHint(keys: const ['F9'], label: '${l.posHintParked}: $parked'),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ lines

class _Lines extends ConsumerStatefulWidget {
  const _Lines({required this.actions, required this.cart, required this.quote});
  final PosActions actions;
  final CartState cart;
  final PricingResult? quote;

  @override
  ConsumerState<_Lines> createState() => _LinesState();
}

class _LinesState extends ConsumerState<_Lines> {
  final _scroll = ScrollController();
  // only the selected line carries its controls: keep it on screen when the
  // selection moves or a line is added (a scan selects the new line)
  final _selectedKey = GlobalKey();
  double? _viewport;

  @override
  void didUpdateWidget(covariant _Lines old) {
    super.didUpdateWidget(old);
    final cart = widget.cart;
    if (cart.selectedKey != null &&
        (cart.selectedKey != old.cart.selectedKey || cart.lines.length != old.cart.lines.length)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(2));
    }
  }

  void _reveal(int tries) {
    if (!mounted || !_scroll.hasClients) return;
    final ro = _selectedKey.currentContext?.findRenderObject();
    if (ro != null) {
      ro.showOnScreen();
      return;
    }
    // the lazy list has not built the line yet: jump near it, then retry
    final lines = widget.cart.lines;
    final i = lines.indexWhere((l) => l.key == widget.cart.selectedKey);
    if (i < 0 || tries <= 0) return;
    final pos = _scroll.position;
    final target = i == lines.length - 1
        ? pos.maxScrollExtent
        : (pos.maxScrollExtent + pos.viewportDimension) * i / lines.length;
    pos.jumpTo(target.clamp(pos.minScrollExtent, pos.maxScrollExtent));
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(tries - 1));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cart = widget.cart;
    final quote = widget.quote;
    final actions = widget.actions;
    final products = ref.watch(cartProductsProvider).value ?? const <String, Product>{};
    final session = ref.watch(sessionProvider);
    final canEditPrice = session?.can(Perm.editPrices) ?? false;
    // without the right a cashier changes a price with a manager's PIN
    // (POS-13, ROADMAP §7.1 row 14)
    final priceWithPin = !canEditPrice && (session?.can(Perm.sell) ?? false);
    // quote lines are keyed by index, valid only for the same line count
    final priced = quote != null && quote.lines.length == cart.lines.length ? quote : null;
    // the list also shrinks when a customer chip or a promo row appears
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) {
        final v = n.metrics.viewportDimension;
        final shrunk = _viewport != null && v < _viewport! - 0.5;
        _viewport = v;
        if (shrunk && cart.selectedKey != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(1));
        }
        return false;
      },
      child: ListView.builder(
        controller: _scroll,
        padding: EdgeInsets.zero,
        itemCount: cart.lines.length,
        itemBuilder: (_, i) {
          final l = cart.lines[i];
          // a quote still computing for an older cart must not paint its
          // discounts onto a different line
          var pl = priced?.byKey('$i');
          if (pl != null &&
              (pl.line.productId != l.productId ||
                  pl.line.unitPrice != l.unitPrice ||
                  pl.line.qty != Qty.round(l.qty) ||
                  pl.manualDiscount > l.manualDiscount)) {
            pl = null;
          }
          final selected = l.key == cart.selectedKey;
          final tile = CartLineTile(
            key: ValueKey(l.key),
            line: l,
            priced: pl,
            product: products[l.productId],
            selected: selected,
            canEditPrice: canEditPrice,
            priceWithPin: priceWithPin,
            actions: actions,
          );
          return selected ? KeyedSubtree(key: _selectedKey, child: tile) : tile;
        },
      ),
    );
  }
}

/// One receipt line (`dd-cart-line`): name and total, a meta line
/// («qty × price · notes»), and the controls on the selected line.
class CartLineTile extends ConsumerWidget {
  const CartLineTile({
    super.key,
    required this.line,
    required this.priced,
    required this.product,
    required this.selected,
    required this.canEditPrice,
    this.priceWithPin = false,
    required this.actions,
  });

  final CartLine line;
  final PricedLine? priced;
  final Product? product;
  final bool selected;
  final bool canEditPrice;

  /// No `editPrices`, but the price can be changed with a manager's PIN
  /// (POS-13, ROADMAP §7.1 row 14).
  final bool priceWithPin;
  final PosActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final ctl = ref.read(cartProvider.notifier);
    final l = line;
    final total = priced?.total ?? (l.gross - l.manualDiscount);
    final discount = priced?.discount ?? l.manualDiscount;
    final p = product;
    final short = p != null && p.trackStock && !p.allowNegativeStock && l.qty > p.stockQty + 1e-9;
    final tr = context.l10n;
    final metaStyle = dd.type.posLabel.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400);

    final notes = <(String, Color, bool)>[
      if (priced != null && priced!.autoDiscount > 0)
        ('${priced!.autoReason ?? tr.posPromotion}: −${Money.format(priced!.autoDiscount)}', c.successText, false),
      if (l.hasManualDiscount)
        (
          '${tr.posManualDiscount}${l.discountPercent > 0 ? ' ${l.discountPercent.toStringAsFixed(l.discountPercent % 1 == 0 ? 0 : 1)}%' : ''}: '
              '−${Money.format(l.manualDiscount)}${l.discountApprovedBy != null ? ' ${tr.posApprovedMark}' : ''}',
          c.infoText,
          false,
        ),
      if (priced != null && priced!.orderDiscount > 0)
        (tr.posOrderDiscountLine(Money.format(priced!.orderDiscount)), c.textTertiary, false),
      if (short) (tr.posOnlyInStock(Qty.format(p.stockQty, p.unit, tr)), c.dangerText, true),
      // the phone's IMEI (one phone per line) or «Без IMEI»
      if (l.imei != null) (tr.imeiCartLine(l.imei!), c.textSecondary, false),
      if (l.imeiSkipped) (tr.imeiCartSkipped, c.warningText, false),
    ];

    final qtyText = Qty.format(l.qty, l.unit, tr);
    // «× price»: tap edits the price (with the permission)
    final price = Tooltip(
      message: canEditPrice
          ? tr.posEditPrice
          : priceWithPin
          ? tr.posPriceNeedsPin
          : tr.posNoPricePerm,
      child: InkWell(
        canRequestFocus: false,
        borderRadius: DdRadius.borderXs,
        onTap: canEditPrice || priceWithPin ? () => actions.editPrice(l) : null,
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: ' × ${Money.format(l.unitPrice, withSymbol: false)}'),
              if (l.priceEdited)
                TextSpan(
                  text: ' *',
                  style: TextStyle(color: c.warningText),
                ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: metaStyle.copyWith(
            color: l.priceEdited ? c.warningText : c.textTertiary,
            decoration: canEditPrice || priceWithPin ? TextDecoration.underline : null,
            decorationStyle: TextDecorationStyle.dotted,
            decorationColor: c.textTertiary,
          ),
        ),
      ),
    );

    return Material(
      color: selected ? c.primarySubtle : c.surface,
      child: InkWell(
        canRequestFocus: false,
        hoverColor: c.surface2,
        onTap: () => ctl.select(l.key),
        child: Container(
          constraints: const BoxConstraints(minHeight: DdSizesTokens.rowPos),
          padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s12, DdSpace.s20, DdSpace.s12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.borderSubtle)),
          ),
          // photo of the product on the left (OptomStroy cart line); the
          // stepper row of a selected line takes the full width below
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _LineThumb(productId: l.productId),
            const SizedBox(width: DdSpace.s12),
            Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      l.name,
                      maxLines: context.isCompact ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: dd.type.posBody.copyWith(fontWeight: FontWeight.w500, color: c.textPrimary),
                    ),
                  ),
                  const SizedBox(width: DdSpace.s12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        Money.format(total, withSymbol: false),
                        style: dd.type.posBodyStrong.copyWith(
                          color: c.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (discount > 0)
                        Text(
                          Money.format(l.gross, withSymbol: false),
                          style: dd.type.bodySm.copyWith(
                            decoration: TextDecoration.lineThrough,
                            decorationColor: c.textTertiary,
                            color: c.textTertiary,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: DdSpace.s2),
              // meta: «2 шт. × 4 000» (qty carries the test key when the
              // stepper is not shown)
              Row(
                children: [
                  if (!selected)
                    Text(qtyText, key: Key('qty-${l.productId}'), style: metaStyle)
                  else
                    Text(qtyText, style: metaStyle),
                  Flexible(child: price),
                ],
              ),
              for (final n in notes)
                Text(
                  n.$1,
                  style: metaStyle.copyWith(color: n.$2, fontWeight: n.$3 ? FontWeight.w600 : null),
                ),
            ],
          )),
          ]),
              if (selected) ...[
                const SizedBox(height: DdSpace.s8),
                Row(
                  children: [
                    // the stepper gives way (long weights) instead of overflowing
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: _QtyStepper(line: l, actions: actions, qtyText: qtyText),
                      ),
                    ),
                    const SizedBox(width: DdSpace.s8),
                    PosIconButton(
                      icon: DdIcons.percent,
                      tooltip: tr.posLineDiscount,
                      outline: true,
                      color: l.hasManualDiscount ? c.infoText : null,
                      onPressed: () => actions.lineDiscount(l),
                    ),
                    const SizedBox(width: DdSpace.s8),
                    PosIconButton(
                      icon: DdIcons.trash,
                      tooltip: tr.posRemoveLine,
                      outline: true,
                      color: c.dangerText,
                      onPressed: () => actions.removeLine(l),
                    ),
                  ],
                ),
              ],
          ]),
        ),
      ),
    );
  }
}

/// 48 px photo of a receipt line (decoded at its size); watches only this
/// product's photo.
class _LineThumb extends ConsumerWidget {
  const _LineThumb({required this.productId});
  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final image = ref.watch(productPhotosProvider.select((s) => s.photoOf(productId)));
    return DdProductThumb(key: Key('cart-thumb-$productId'), image: image, size: 48);
  }
}

/// `dd-qty--pos`: − value + in one bordered group (56 buttons).
class _QtyStepper extends ConsumerWidget {
  const _QtyStepper({required this.line, required this.actions, required this.qtyText});
  final CartLine line;
  final PosActions actions;
  final String qtyText;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final ctl = ref.read(cartProvider.notifier);
    final tr = context.l10n;
    final l = line;
    // A one-phone line (IMEI): the quantity stays 1.
    final locked = l.qtyLocked;
    final stepper = Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DdRadius.borderLg,
        border: Border.all(color: c.borderStrong),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StepButton(
            icon: DdIcons.minus,
            tooltip: tr.posLess,
            onPressed: !locked && l.qty > 1 ? () => ctl.changeQty(l.key, -1) : null,
          ),
          Flexible(
            child: InkWell(
            canRequestFocus: false,
            onTap: locked ? null : () => actions.editQty(l),
            child: Container(
              constraints: const BoxConstraints(minWidth: DdSizesTokens.controlPosLg),
              height: DdSizesTokens.touchPos,
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: c.borderSubtle),
                  right: BorderSide(color: c.borderSubtle),
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  qtyText,
                  key: Key('qty-${l.productId}'),
                  maxLines: 1,
                  style: dd.type.posHeading.copyWith(
                    color: c.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          )),
          _StepButton(
            icon: DdIcons.plus,
            tooltip: tr.posMore,
            onPressed: locked ? null : () => ctl.changeQty(l.key, 1),
          ),
        ],
      ),
    );
    return locked ? Tooltip(message: tr.imeiQtyLocked, child: stepper) : stepper;
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.tooltip, required this.onPressed});
  final DdIconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return ExcludeFocus(
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: DdIcon(icon, size: DdSizesTokens.iconLg),
        style: IconButton.styleFrom(
          fixedSize: const Size.square(DdSizesTokens.touchPos),
          minimumSize: const Size.square(DdSizesTokens.touchPos),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: const RoundedRectangleBorder(),
          foregroundColor: c.textPrimary,
          disabledForegroundColor: c.textDisabled,
          hoverColor: c.surface3,
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ totals

class _Totals extends ConsumerWidget {
  const _Totals({required this.actions, required this.cart, required this.quote});
  final PosActions actions;
  final CartState cart;
  final AsyncValue<PricingResult?> quote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final q = quote.value;
    final canSell = ref.watch(posCanSellProvider);
    final subtotal = q?.subtotal ?? cart.grossTotal;
    final discount = q?.discountTotal ?? 0;
    final total = q?.total ?? cart.grossTotal;
    final vat = q?.vatTotal ?? 0;
    // «В т. ч. НДС 12 %» when every taxed line has the same rate.
    final vatRates = {
      for (final pl in q?.lines ?? const <PricedLine>[])
        if (pl.vat > 0) pl.line.vatPercent,
    };
    final l = context.l10n;
    final compact = context.isCompact;
    final keys = posIsDesktop && !compact;
    const tab = [FontFeature.tabularFigures()];

    Widget row(String label, String value, {String? hint, bool muted = false}) {
      final base = muted ? dd.type.body : dd.type.posBody;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: base.copyWith(color: muted ? c.textTertiary : c.textSecondary)),
                if (hint != null) Text(hint, style: dd.type.bodySm.copyWith(color: c.textTertiary)),
              ],
            ),
          ),
          const SizedBox(width: DdSpace.s12),
          Text(
            value,
            style: base.copyWith(
              color: muted ? c.textTertiary : c.textPrimary,
              fontWeight: muted ? null : FontWeight.w500,
              fontFeatures: tab,
            ),
          ),
        ],
      );
    }

    // small `dd-chip` (32) for promo code / order discount
    Widget chip({
      required String label,
      Widget? avatar,
      VoidCallback? onPressed,
      VoidCallback? onDeleted,
      String? deleteTooltip,
    }) {
      final style = dd.type.bodySm.copyWith(fontWeight: FontWeight.w500, color: c.textPrimary);
      const pad = EdgeInsets.symmetric(horizontal: DdSpace.s8);
      const shape = StadiumBorder();
      final side = BorderSide(color: c.borderDefault);
      if (onDeleted == null) {
        return ActionChip(
          avatar: avatar,
          label: Text(label),
          onPressed: onPressed,
          labelStyle: style,
          padding: pad,
          shape: shape,
          side: side,
          backgroundColor: c.surface,
          surfaceTintColor: Colors.transparent,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
        );
      }
      return InputChip(
        avatar: avatar,
        label: Text(label),
        onPressed: onPressed,
        onDeleted: onDeleted,
        deleteButtonTooltipMessage: deleteTooltip,
        deleteIcon: DdIcon(DdIcons.x, size: DdSizesTokens.iconSm, color: c.textTertiary),
        labelStyle: style,
        padding: pad,
        shape: shape,
        side: side,
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      );
    }

    final promoValid = q?.promoCodeValid;
    final recalculating = quote.isLoading && q == null && cart.isNotEmpty;
    return Container(
      padding: EdgeInsets.fromLTRB(
        compact ? DdSpace.s16 : DdSpace.s20,
        DdSpace.s16,
        compact ? DdSpace.s16 : DdSpace.s20,
        compact ? DdSpace.s16 : DdSpace.s20,
      ),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border(top: BorderSide(color: c.borderDefault)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ---- adjustments
          Wrap(
            spacing: DdSpace.s8,
            runSpacing: DdSpace.s4,
            children: [
              if (cart.promoCode == null)
                chip(
                  avatar: DdIcon(DdIcons.ticket, size: DdSizesTokens.iconSm, color: c.textSecondary),
                  label: l.posPromoCode,
                  onPressed: cart.isEmpty ? null : actions.enterPromo,
                )
              else
                chip(
                  avatar: DdIcon(
                    promoValid == true
                        ? DdIcons.checkCircle
                        : promoValid == false
                        ? DdIcons.xCircle
                        : DdIcons.hourglass,
                    size: DdSizesTokens.iconSm,
                    color: promoValid == true
                        ? c.successText
                        : promoValid == false
                        ? c.dangerText
                        : c.textTertiary,
                  ),
                  label: promoValid == false ? l.posPromoInvalidChip(cart.promoCode!) : cart.promoCode!,
                  onPressed: actions.enterPromo,
                  onDeleted: () => ref.read(cartProvider.notifier).setPromoCode(null),
                  deleteTooltip: l.posRemovePromo,
                ),
              if (cart.hasOrderDiscount)
                chip(
                  avatar: DdIcon(DdIcons.percent, size: DdSizesTokens.iconSm, color: c.infoText),
                  label: cart.orderDiscountPercent > 0
                      ? l.posOrderDiscountValue(
                          '${cart.orderDiscountPercent.toStringAsFixed(cart.orderDiscountPercent % 1 == 0 ? 0 : 1)}%',
                        )
                      : l.posOrderDiscountValue(Money.format(cart.orderDiscountAmount)),
                  onPressed: actions.orderDiscount,
                  onDeleted: () => ref.read(cartProvider.notifier).setOrderDiscount(),
                  deleteTooltip: l.posRemoveDiscount,
                ),
            ],
          ),
          const SizedBox(height: DdSpace.s8),
          // `dd-totals__row`: «Товаров: N шт.» (piece goods by quantity,
          // weighed goods as one each) with the amount before discounts
          row(l.posItemsCount('${cart.unitCount.round()}'), Money.format(subtotal)),
          if (discount > 0) ...[
            const SizedBox(height: DdSpace.s6),
            row(
              l.commonDiscount,
              '−${Money.format(discount)}',
              hint: (q?.appliedPromotions.isNotEmpty ?? false) ? q!.appliedPromotions.join(', ') : null,
            ),
          ],
          if (vat > 0) ...[
            const SizedBox(height: DdSpace.s6),
            row(
              vatRates.length == 1 ? l.posVatIncludedRate(_fmtRate(vatRates.first)) : l.posVatIncluded,
              Money.format(vat),
              muted: true,
            ),
          ],
          // ---- due (`dd-totals__due`)
          Container(
            margin: const EdgeInsets.only(top: DdSpace.s8, bottom: DdSpace.s12),
            padding: const EdgeInsets.only(top: DdSpace.s12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.borderDefault)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(l.posToPay, style: dd.type.posHeading.copyWith(color: c.textPrimary)),
                const SizedBox(width: DdSpace.s12),
                Expanded(
                  child: recalculating
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                            const SizedBox(width: DdSpace.s8),
                            Flexible(
                              child: Text(
                                l.posRecalculating,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: dd.type.body.copyWith(color: c.textSecondary),
                              ),
                            ),
                          ],
                        )
                      : FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerEnd,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              if (quote.isLoading)
                                const Padding(
                                  padding: EdgeInsetsDirectional.only(end: DdSpace.s8),
                                  child: SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                ),
                              Text(
                                Money.format(total, withSymbol: false),
                                key: const Key('cart-total'),
                                style: dd.type.posTotal.copyWith(color: c.textPrimary),
                              ),
                              const SizedBox(width: DdSpace.s6),
                              Text(Money.currency.symbol, style: dd.type.posHeading.copyWith(color: c.textSecondary)),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
          if (quote.hasError)
            Padding(
              padding: const EdgeInsets.only(bottom: DdSpace.s8),
              child: Text(
                l.posDiscountCalcFailed(errorText(quote.error!)),
                style: dd.type.bodySm.copyWith(color: c.dangerText),
              ),
            ),
          // ---- secondary actions (`sh-cart-actions`)
          Row(
            children: [
              Expanded(
                // The F8 hint is dropped when the half-width button is too
                // narrow for label + hint (tablet-width cart), so the label
                // stays on one line; F8 itself keeps working.
                child: LayoutBuilder(
                  builder: (context, box) => DdButton(
                    label: l.posPark,
                    variant: DdButtonVariant.secondary,
                    size: DdButtonSize.pos,
                    hotkey: keys && box.maxWidth >= _kParkHintMinWidth ? 'F8' : null,
                    block: true,
                    onPressed: cart.isEmpty ? null : actions.park,
                  ),
                ),
              ),
              const SizedBox(width: DdSpace.s8),
              Expanded(
                child: DdButton(
                  ddIcon: DdIcons.percent,
                  label: l.posOrderDiscount,
                  variant: DdButtonVariant.secondary,
                  size: DdButtonSize.pos,
                  block: true,
                  onPressed: cart.isEmpty ? null : actions.orderDiscount,
                ),
              ),
            ],
          ),
          const SizedBox(height: DdSpace.s12),
          // ---- pay (`dd-pay`)
          Tooltip(
            message: !canSell
                ? l.posOpenShiftToSell
                : cart.isEmpty
                ? l.posAddProducts
                : l.posPayTooltip,
            child: SizedBox(
              height: DdSizesTokens.controlPosXl,
              child: FilledButton(
                key: const Key('pos-pay'),
                style: ButtonStyle(
                  shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: DdRadius.borderXl)),
                  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: DdSpace.s24)),
                  elevation: const WidgetStatePropertyAll(0),
                  textStyle: WidgetStatePropertyAll(dd.type.posButton),
                  backgroundColor: WidgetStateProperty.resolveWith((s) {
                    if (s.contains(WidgetState.disabled)) return c.surface3;
                    if (s.contains(WidgetState.pressed)) return c.primaryPressed;
                    if (s.contains(WidgetState.hovered)) return c.primaryHover;
                    return c.primary;
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith(
                    (s) => s.contains(WidgetState.disabled) ? c.textDisabled : c.onPrimary,
                  ),
                ),
                onPressed: cart.isEmpty || !canSell ? null : actions.pay,
                child: Row(
                  children: [
                    Expanded(child: Text(l.posPay, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    if (keys)
                      PosKbd('F12', inverse: true, color: cart.isEmpty || !canSell ? c.textDisabled : c.onPrimary)
                    else
                      const DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconLg),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// VAT rate without a needless fraction: 12 → «12», 12.5 → «12.5».
String _fmtRate(double v) => v % 1 == 0 ? v.toStringAsFixed(0) : '$v';

/// Dashed stadium outline of `dd-customer-chip--empty` (1 px, 4 on / 4 off).
class _DashedStadiumPainter extends CustomPainter {
  const _DashedStadiumPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.5);
    final path = Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += DdSpace.s8) {
        canvas.drawPath(m.extractPath(d, d + DdSpace.s4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedStadiumPainter old) => old.color != color;
}
