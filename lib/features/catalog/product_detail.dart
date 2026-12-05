import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/product_hooks.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m06_stock/application/imei_providers.dart'
    show imeiAvailabilityProvider, imeiTrackedProductsProvider, imeiUnitsInStockProvider;
import 'phone_specs_ui.dart';
import 'price_labels.dart';
import 'product_editor.dart';
import '../../modules/m04_catalog/domain/product_logic.dart';
import '../../modules/m04_catalog/domain/spec_card.dart';
import '../../modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;
import '../../app/subscription_ui.dart' show ensureNewDocumentsAllowed;
import 'product_ui.dart';
import 'product_widgets.dart';
import 'spec_card_dialog.dart';
import '../../modules/m04_catalog/data/products_repo.dart';

// ----------------------------------------------------------- shared actions

/// «Добавить вариант» (phone shops): the editor as a copy of [p]'s model
/// with the phone chips open on the memory, barcode / SKU / stock empty.
/// The new product's id, or null (cancelled, or no new products allowed).
Future<String?> addVariantAction(BuildContext context, WidgetRef ref, Product p) async {
  if (!ensureNewDocumentsAllowed(context, ref)) return null;
  return openProductEditor(context, copyOf: p, variant: true);
}

/// Archives / unarchives products (asks before archiving).
/// Returns true when the change was applied.
Future<bool> archiveProductsAction(BuildContext context, WidgetRef ref, Set<String> ids, bool active) async {
  final l = context.l10n;
  if (!active) {
    final ok = await confirm(context,
        title: ids.length == 1 ? l.prodArchiveOneQ : l.prodArchiveManyQ('${ids.length}'),
        message: l.prodArchiveMessage,
        ok: l.prodToArchive);
    if (!ok || !context.mounted) return false;
  }
  return runGuarded(
    context,
    () => ref.read(productsRepoProvider).setActive(ids, active, userId: ref.read(sessionProvider)?.user.id),
    success: active ? l.prodRestored : l.prodArchived,
  );
}

/// Deletes a product without history; otherwise offers to archive it.
/// Returns true only when the product was actually deleted.
Future<bool> deleteProductAction(BuildContext context, WidgetRef ref, Product p) async {
  final repo = ref.read(productsRepoProvider);
  final userId = ref.read(sessionProvider)?.user.id;
  final history = await repo.hasHistory(p.id);
  if (!context.mounted) return false;
  final l = context.l10n;
  if (history) {
    if (!p.isActive) {
      showError(context, l.prodCannotDeleteArchived);
      return false;
    }
    final ok = await confirm(context,
        title: l.prodCannotDeleteTitle,
        message: l.prodCannotDeleteMessage(p.name),
        ok: l.prodToArchive);
    if (!ok || !context.mounted) return false;
    await runGuarded(context, () => repo.setActive({p.id}, false, userId: userId),
        success: l.prodMovedToArchive);
    return false;
  }
  final ok = await confirm(context,
      title: l.prodDeleteQ(p.name),
      message: l.prodDeleteMessage,
      ok: l.commonDelete,
      destructive: true);
  if (!ok || !context.mounted) return false;
  return runGuarded(context, () => repo.deleteProduct(p.id, userId: userId), success: l.prodDeleted);
}

// -------------------------------------------------------------------- views

/// Full-screen detail (phones, CAT-02 phone).
class ProductDetailPage extends StatelessWidget {
  const ProductDetailPage({super.key, required this.productId});
  final String productId;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.l10n.commonProduct)),
        body: ProductDetailView(productId: productId, onDeleted: () => Navigator.of(context).maybePop()),
      );
}

/// Product card (CAT-02 drawer): header, mini stats, specs, movements and a
/// sticky footer with the label / edit actions.
class ProductDetailView extends ConsumerWidget {
  const ProductDetailView({super.key, required this.productId, this.onDeleted, this.onClose});
  final String productId;
  final VoidCallback? onDeleted;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session == null) return const SizedBox.shrink();
    final async = ref.watch(productByIdProvider(productId));
    return AsyncView<Product?>(
      value: async,
      onRetry: () => ref.invalidate(productByIdProvider(productId)),
      data: (p) {
        if (p == null || p.deletedAt != null) {
          return DdEmptyState(kind: DdEmptyKind.error, title: context.l10n.prodNotFoundOrDeleted);
        }
        return _Detail(product: p, session: session, onDeleted: onDeleted, onClose: onClose);
      },
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail({required this.product, required this.session, this.onDeleted, this.onClose});
  final Product product;
  final Session session;
  final VoidCallback? onDeleted;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = product;
    final dd = context.dd;
    final c = dd.colors;
    final canEdit = session.can(Perm.editProducts);
    final canCost = session.can(Perm.viewCost);
    final phoneShop = ref.watch(phoneShopProvider);
    final cats = ref.watch(productCategoriesProvider).value ?? const <Category>[];
    final cat = cats.where((c) => c.id == p.categoryId).firstOrNull;
    final suppliers = ref.watch(productSuppliersProvider).value ?? const <Supplier>[];
    final supplier = suppliers.where((s) => s.id == p.supplierId).firstOrNull;
    final stats = ref.watch(productStatsProvider(p.id));
    final moves = ref.watch(productMovementsProvider(p.id));
    final muted = dd.type.bodySm.copyWith(color: c.textTertiary);
    final l = context.l10n;
    final phone = MediaQuery.sizeOf(context).width < DdBreakpoints.tablet;

    Widget menuIcon(DdIconData i, {Color? color}) =>
        DdIcon(i, size: DdSizesTokens.iconMd, color: color ?? c.textSecondary);

    final menu = !canEdit
        ? null
        : MenuAnchor(
            builder: (context, ctl, _) => PIconBtn(
              icon: DdIcons.moreHorizontal,
              tooltip: l.commonMore,
              onPressed: () => ctl.isOpen ? ctl.close() : ctl.open(),
            ),
            menuChildren: [
              // Same model, other memory or colour → another barcode.
              if (phoneShop)
                MenuItemButton(
                  key: const ValueKey('product-add-variant'),
                  leadingIcon: menuIcon(DdIcons.copyPlus),
                  onPressed: () => addVariantAction(context, ref, p),
                  child: Text(l.prodAddVariant),
                ),
              MenuItemButton(
                leadingIcon: menuIcon(DdIcons.copy),
                onPressed: () => openProductEditor(context, copyOf: p),
                child: Text(l.prodDuplicate),
              ),
              MenuItemButton(
                leadingIcon: menuIcon(DdIcons.star, color: p.isFavorite ? c.warningText : null),
                onPressed: () => runGuarded(
                    context, () => ref.read(productsRepoProvider).setFavorite(p.id, !p.isFavorite),
                    success: p.isFavorite ? l.prodUnfavorited : l.prodFavorited),
                child: Text(p.isFavorite ? l.prodUnfavorite : l.prodFavorite),
              ),
              MenuItemButton(
                leadingIcon: menuIcon(p.isActive ? DdIcons.archive : DdIcons.undo2),
                onPressed: () => archiveProductsAction(context, ref, {p.id}, !p.isActive),
                child: Text(p.isActive ? l.prodToArchive : l.prodRestoreFromArchive),
              ),
              MenuItemButton(
                leadingIcon: menuIcon(DdIcons.trash, color: c.dangerText),
                onPressed: () async {
                  final done = await deleteProductAction(context, ref, p);
                  if (done) onDeleted?.call();
                },
                child: Text(l.commonDelete, style: TextStyle(color: c.dangerText)),
              ),
            ],
          );

    String? fmtQty(double q) => Qty.format(q, p.unit, l);
    final margin = marginPercent(p.price, p.costPrice);
    final s = stats.value;
    String? daysAgo(DateTime? d) {
      if (d == null) return l.prodNoReceiptsYet;
      final days = DateTime.now().difference(d).inDays;
      return days <= 0 ? l.prodToday : l.prodDaysAgo('$days');
    }

    final lvl = stockLevel(p);
    final header = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ProdThumb(size: DdSizesTokens.avatarXl, productId: p.id),
      const SizedBox(width: DdSpace.s16),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.name, style: dd.type.heading2.copyWith(color: c.textPrimary)),
          const SizedBox(height: DdSpace.s4),
          Row(children: [
            CategoryDot(color: cat?.color, size: 8),
            const SizedBox(width: DdSpace.s6),
            Flexible(
              child: Text(
                [if (p.sku != null) l.prodSkuShort(p.sku!), cat?.name ?? l.prodNoCategory].join(' · '),
                style: muted,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ]),
          const SizedBox(height: DdSpace.s8),
          Wrap(spacing: DdSpace.s6, runSpacing: DdSpace.s6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            p.isActive
                ? DdStatusPill(label: l.prodOnSale, tone: DdTone.success)
                : DdStatusPill(label: l.prodArchive, tone: DdTone.neutral),
            if (p.isFavorite) DdBadge(label: l.prodFavoriteChip, tone: DdTone.warning),
            if (!p.trackStock) DdBadge(label: l.prodNoStockTracking),
            DdBadge(label: '${l.commonVat} ${p.vatPercent == 0 ? l.prodNoVatLower : formatPercent(p.vatPercent)}'),
            if (p.warrantyMonths > 0)
              DdBadge(label: '${l.prodWarranty} ${l.prodMonthsShort('${p.warrantyMonths}')}'),
          ]),
        ]),
      ),
      ?menu,
      if (onClose != null) PIconBtn(icon: DdIcons.x, tooltip: l.commonClose, onPressed: onClose),
    ]);

    final statTiles = PStatGrid([
      PStat(
        l.commonPrice,
        Money.format(p.price),
        hint: p.wholesalePrice != null
            ? l.prodWholesaleShort(Money.format(p.wholesalePrice!))
            : l.prodPerUnit(Qty.unitLabel(p.unit, l)),
      ),
      if (canCost)
        PStat(l.commonCost, Money.format(p.costPrice),
            hint: l.prodMarginLower(formatPercent(margin)),
            valueColor: margin != null && margin < 0 ? c.moneyNegative : null),
      PStat(
        l.commonStock,
        p.trackStock ? fmtQty(p.stockQty)! : '—',
        hint: !p.trackStock
            ? l.prodUntrackedLower
            : p.minStock > 0
                ? l.prodMinShort(fmtQty(p.minStock)!)
                : l.prodMinNotSet,
        valueColor: switch (lvl) {
          StockLevel.negative => c.moneyNegative,
          StockLevel.low => c.warningText,
          StockLevel.out || StockLevel.untracked => c.textTertiary,
          StockLevel.ok => null,
        },
      ),
      PStat(l.prodSold, s == null ? '…' : fmtQty(s.soldQty)!,
          hint: s == null ? l.prodLast30Days : l.prodLast30DaysReceipts('${s.receipts}')),
      PStat(l.prodRevenue, s == null ? '…' : Money.format(s.revenue), hint: l.prodLast30Days),
      PStat(l.prodLastReceipt,
          s == null ? '…' : (s.lastReceiptAt == null ? '—' : formatDate(s.lastReceiptAt!)),
          hint: s == null ? ' ' : daysAgo(s.lastReceiptAt)),
    ]);

    // A phone named by the chips: its memory, RAM and colour first (read
    // from the name, as the price tag and the spec card do).
    final phoneSpec = phoneSpecParts(p.name, phoneSpecLabelSets(l), l);
    final phoneParts = phoneSpec?.parts ?? const <(String, String)>[];
    // «Магазин телефонов»: the IMEIs of this phone in stock, «Добавить IMEI».
    final imeiHooks = ref.watch(imeiHooksProvider);
    final tracked = ref.watch(imeiTrackedProductsProvider).value?.contains(p.id) ?? false;
    final showImei = phoneShop && imeiHooks != null && (tracked || phoneSpec != null);
    final specs = PKvList([
      for (final (k, v) in phoneParts) PKv(k, v),
      PKv(l.commonBarcode, p.barcode ?? '—', selectable: true, mono: p.barcode != null),
      PKv(l.commonSku, p.sku ?? '—', selectable: true, mono: p.sku != null),
      PKv(l.commonUnit, Qty.unitLabel(p.unit, l)),
      if (p.wholesalePrice != null) PKv(l.prodWholesalePrice, Money.format(p.wholesalePrice!)),
      PKv(l.commonVat, p.vatPercent == 0 ? l.prodNoVatLower : formatPercent(p.vatPercent)),
      if (p.trackStock) PKv(l.prodNegativeSale, p.allowNegativeStock ? l.prodAllowed : l.prodForbidden),
      PKv(l.prodWarranty, p.warrantyMonths == 0 ? l.prodNoneLower : l.prodMonthsShort('${p.warrantyMonths}')),
      PKv(l.commonSupplier, supplier?.name ?? '—'),
      PKv(l.prodUpdatedAt, formatDateTime(p.updatedAt)),
    ]);

    final movements = AsyncView<List<StockMovement>>(
      value: moves,
      data: (list) {
        if (list.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: DdSpace.s16),
            child: Text(l.prodNoMovements, style: muted, textAlign: TextAlign.center),
          );
        }
        return PMiniTable(
          columns: [
            PCol(l.commonDate, width: 96),
            PCol(l.prodColOperation, flex: 3),
            PCol(l.commonQty, flex: 2, numeric: true),
            PCol(l.commonStock, flex: 2, numeric: true),
          ],
          rows: [
            for (final m in list)
              [
                Text(formatDateTime(m.createdAt), style: dd.type.caption.copyWith(color: c.textTertiary)),
                Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(movementTypeLabel(m.type, l), style: dd.type.label.copyWith(color: c.textPrimary)),
                  if (m.reason != null && m.reason!.isNotEmpty)
                    Text(m.reason!,
                        style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                ]),
                Text('${m.qty > 0 ? '+' : ''}${fmtQty(m.qty)}',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                        fontWeight: FontWeight.w600, color: m.qty > 0 ? c.moneyPositive : c.textPrimary)),
                Text(fmtQty(m.qtyAfter)!,
                    textAlign: TextAlign.right,
                    style: TextStyle(color: m.qtyAfter < 0 ? c.moneyNegative : c.textSecondary)),
              ],
          ],
        );
      },
    );

    // «Печать характеристик» (the spec card): a button where it fits, an
    // icon with the same tooltip in a narrow drawer or on a phone.
    void printSpecs() => showSpecCardDialog(context, [p]);
    final footer = Container(
      padding: EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s12, DdSpace.s16, phone ? DdSpace.s16 : DdSpace.s12),
      decoration: BoxDecoration(color: c.surface, border: Border(top: BorderSide(color: c.borderDefault))),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(builder: (context, box) {
          // Labels where they fit (measured, so uz/ky labels never
          // overflow), icons with the same tooltips otherwise.
          final m = DdButtonMetrics.of(dd.sizes.controlDefault);
          double btn(String label) {
            final tp = TextPainter(
              text: TextSpan(text: label, style: m.textStyle(dd.type)),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: 1,
            )..layout();
            final w = tp.width;
            tp.dispose();
            return w + 2 * m.padding + m.icon + m.gap + DdSpace.s4;
          }

          const iconBtn = DdSizesTokens.controlMd;
          final edit = canEdit ? DdSpace.s8 + btn(l.commonEdit) : 0.0;
          final roomy = box.maxWidth >= btn(l.prodPriceLabel) + DdSpace.s8 + btn(l.prodSpecCardPrint) + edit;
          final narrow = box.maxWidth < btn(l.prodPriceLabel) + DdSpace.s8 + iconBtn + edit;
          void labels() => showPriceLabelsDialog(context, {p.id});
          return Row(children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (narrow)
                    PIconBtn(icon: DdIcons.printer, tooltip: l.prodPriceLabel, onPressed: labels)
                  else
                    // fits (measured above); only the spec button may give
                    // way, so the two do not split the room in halves
                    PBtn(
                      variant: DdButtonVariant.secondary,
                      icon: DdIcons.printer,
                      label: l.prodPriceLabel,
                      onPressed: labels,
                    ),
                  SizedBox(width: narrow ? DdSpace.s4 : DdSpace.s8),
                  if (roomy)
                    Flexible(
                      child: PBtn(
                        key: const ValueKey('product-spec-card'),
                        variant: DdButtonVariant.secondary,
                        icon: DdIcons.fileText,
                        label: l.prodSpecCardPrint,
                        onPressed: printSpecs,
                      ),
                    )
                  else
                    PIconBtn(
                      key: const ValueKey('product-spec-card'),
                      icon: DdIcons.fileText,
                      tooltip: l.prodSpecCardPrint,
                      onPressed: printSpecs,
                    ),
                ]),
              ),
            ),
            if (canEdit) ...[
              const SizedBox(width: DdSpace.s8),
              PBtn(
                icon: DdIcons.pencil,
                label: l.commonEdit,
                onPressed: () => openProductEditor(context, product: p),
              ),
            ],
          ]);
        }),
      ),
    );

    // The description: «Ключ: значение» lines as a table (as on the
    // printed card), the rest as text.
    final desc = parseSpecText(p.description);

    return ColoredBox(
      color: c.surface,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          // A plain scroll column (not a lazy ListView): the body is short
          // (header, stats, specs, at most 50 movements) and every section
          // stays built, as before the redesign.
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s20, DdSpace.s20, DdSpace.s24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              header,
              const SizedBox(height: DdSpace.s20),
              statTiles,
              const SizedBox(height: DdSpace.s24),
              PSecHead(l.prodSpecs),
              specs,
              if (desc.rows.isNotEmpty) ...[
                const SizedBox(height: DdSpace.s8),
                PKvList([for (final r in desc.rows) PKv(r.key, r.value)]),
              ],
              if (desc.notes.isNotEmpty) ...[
                const SizedBox(height: DdSpace.s8),
                Text(desc.notes.join('\n'), style: dd.type.body.copyWith(color: c.textSecondary)),
              ],
              if (showImei) ...[
                const SizedBox(height: DdSpace.s24),
                PSecHead(l.imeiSection),
                _ImeiSection(product: p, hooks: imeiHooks, canAdd: session.can(Perm.purchasing)),
              ],
              const SizedBox(height: DdSpace.s24),
              PSecHead(l.prodMovements, meta: l.prodLast50),
              movements,
            ]),
          ),
        ),
        footer,
      ]),
    );
  }
}

/// The IMEIs of a phone in stock (phone shops): the count against the stock,
/// the numbers (a tap opens the phone's card), «Добавить IMEI» for phones
/// already in stock without one (with the right to receive goods) and
/// «Узнать по IMEI».
class _ImeiSection extends ConsumerWidget {
  const _ImeiSection({required this.product, required this.hooks, required this.canAdd});
  final Product product;
  final ImeiHooks hooks;
  final bool canAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final p = product;
    final a = ref.watch(imeiAvailabilityProvider(p.id)).value;
    final units = ref.watch(imeiUnitsInStockProvider(p.id)).value ?? const [];
    final muted = dd.type.bodySm.copyWith(color: c.textTertiary);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        a == null ? '…' : l.imeiSectionCounts('${a.trackedInStock}', Qty.format(a.stock, p.unit, l)),
        key: const ValueKey('product-imei-counts'),
        style: dd.type.body.copyWith(color: c.textSecondary),
      ),
      if (a != null && a.uncertain) ...[
        // more phones with an IMEI «in stock» than the stock: some left on a
        // register without IMEIs (as on the phone's card)
        const SizedBox(height: DdSpace.s8),
        DdBanner(
          key: const ValueKey('product-imei-uncertain'),
          variant: DdBannerVariant.warning,
          title: l.imeiUncertainTitle,
          message: l.imeiUncertainMessage('${a.trackedInStock}', Qty.format(a.stock, p.unit, l)),
        ),
      ],
      const SizedBox(height: DdSpace.s4),
      if (units.isEmpty)
        Text(l.imeiNoUnitsYet, style: muted)
      else
        for (final u in units.take(20))
          InkWell(
            onTap: () => hooks.openCard(context, u.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: DdSpace.s6),
              child: Row(children: [
                Expanded(
                  child: Text([u.serialNo, ?u.serialNo2].join(' · '),
                      style: dd.type.mono.copyWith(color: c.textPrimary)),
                ),
                DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconSm, color: c.textTertiary),
              ]),
            ),
          ),
      const SizedBox(height: DdSpace.s8),
      Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: [
        if (canAdd)
          OutlinedButton.icon(
            key: const ValueKey('product-add-imei'),
            onPressed: () => hooks.addToStock(context, ref, p),
            icon: const DdIcon(DdIcons.scan, size: DdSizesTokens.iconSm),
            label: Text(l.imeiAddTitle),
          ),
        TextButton.icon(
          key: const ValueKey('product-imei-lookup'),
          onPressed: () => hooks.openLookup(context),
          icon: const DdIcon(DdIcons.search, size: DdSizesTokens.iconSm),
          label: Text(l.imeiLookupTitle),
        ),
      ]),
    ]);
  }
}
