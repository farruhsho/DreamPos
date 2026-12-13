import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:drift/drift.dart' show BooleanExpressionOperators;

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/hardware/camera/camera_scan.dart';
import '../../core/db/doc_number_sql.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/pickers.dart';
import '../../core/widgets/product_hooks.dart';
import '../../core/widgets/widgets.dart';
import '../../modules/m06_stock/application/imei_providers.dart' show ImeiPair, ImeiPrompt, ImeiRules, imeiTrackedProductsProvider;
import '../../modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;
import '../../modules/m07_purchasing/domain/receipt_service.dart' show ReceiptStatus;
import '../../modules/m06_stock/application/inventory_logic.dart' show receiptStatusLabels;
import '../stock/receipt_document.dart';
import '../stock/stock_ui.dart';
import '../../modules/m07_purchasing/application/po_pdf.dart';
import '../../modules/m07_purchasing/application/purchasing_logic.dart';
import 'supplier_dialogs.dart';
import '../../l10n/l10n.dart';
import '../../app/subscription_ui.dart' show SubFeature, ensureFeature, ensureNewDocumentsAllowed;

/// Tone of a (display) PO status: draft and cancelled neutral, ordered
/// info, partly received primary, received success.
DdTone poStatusTone(String s) => switch (s) {
  'ordered' => DdTone.info,
  poPartialStatus => DdTone.primary,
  'received' => DdTone.success,
  _ => DdTone.neutral,
};

/// Pill for a (display) status; pass [poDisplayStatus] for `ordered` orders.
Widget poStatusChip(String s) => DdStatusPill(label: poStatusLabels[s] ?? s, tone: poStatusTone(s));

/// Opens the order editor. Returns the saved order id.
Future<String?> showPoEditor(BuildContext context, {PurchaseOrder? order, String? supplierId}) =>
    showFormDialog<String>(
      context,
      title: order == null ? context.l10n.purNewPo : context.l10n.purOrderNumber(docNo(order.number, order.deviceCode)),
      width: 960,
      child: PoEditor(order: order, supplierId: supplierId),
    );

/// Opens an order: side panel on wide screens is handled by the caller,
/// on narrow screens this pushes a page.
void pushOrderPage(BuildContext context, String orderId) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(context.l10n.purPoShort)),
        body: Padding(
          padding: const EdgeInsets.all(DdSpace.s16),
          child: OrderDetail(orderId: orderId),
        ),
      ),
    ),
  );
}

// ------------------------------------------------------------------ list

/// «Заказы» ↔ PUR-01: search + «Заказ», then one list card with the status
/// chips (with counts) and the order rows; the order card on the right.
class OrdersTab extends ConsumerStatefulWidget {
  const OrdersTab({super.key});
  @override
  ConsumerState<OrdersTab> createState() => _OrdersTabState();
}

class _OrdersTabState extends ConsumerState<OrdersTab> {
  String? _status; // null = active (draft+ordered, incl. partly received); else a display status
  bool _all = false;
  String _q = '';
  String? _selected;

  Future<void> _create(bool wide) async {
    // R3: no new purchase orders once the subscription expired.
    if (!ensureNewDocumentsAllowed(context, ref)) return;
    if (!ensureFeature(context, ref, SubFeature.purchasing)) return;
    final id = await showPoEditor(context);
    if (id == null || !mounted) return;
    // After «Сохранить» / «Отправить поставщику» the cashier is back on the
    // list (owner report 2026-12-01): a narrow window no longer opens the
    // order page on top; the new order is selected for the wide layout.
    setState(() => _selected = id);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final names = ref.watch(purSupplierNamesProvider).value ?? const {};
    final partly = ref.watch(purPartlyReceivedOrderIdsProvider).value ?? const <String>{};
    final statusLabels = poStatusLabelsOf(l);
    String shownStatus(PurchaseOrder o) => poDisplayStatus(o.status, anyReceived: partly.contains(o.id));
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 1000;
        final list = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: SearchField(hint: l.purSearchOrder, onChanged: (v) => setState(() => _q = v)),
                ),
                const SizedBox(width: DdSpace.s8),
                FilledButton.icon(
                  onPressed: () => _create(wide),
                  icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
                  label: Text(l.purOrderButton),
                ),
              ],
            ),
            SizedBox(height: context.isCompact ? DdSpace.s12 : DdSpace.s16),
            Expanded(
              child: DdListCard(
                child: AsyncView(
                  value: ref.watch(purOrdersProvider),
                  onRetry: () => ref.invalidate(purOrdersProvider),
                  data: (orders) {
                    final q = _q.toLowerCase();
                    final shown = orders.where((o) {
                      if (!_all) {
                        if (_status == null && o.status != 'draft' && o.status != 'ordered') return false;
                        if (_status != null && shownStatus(o) != _status) return false;
                      }
                      if (q.isEmpty) return true;
                      return docNo(o.number, o.deviceCode).toLowerCase().contains(q) ||
                          docNoMatches(o.number, o.deviceCode, q) || (names[o.supplierId] ?? '').toLowerCase().contains(q);
                    }).toList();
                    // Counts per chip (presentational, from the loaded list).
                    final active = orders.where((o) => o.status == 'draft' || o.status == 'ordered').length;
                    int countOf(String s) => orders.where((o) => shownStatus(o) == s).length;
                    final chips = _ChipBar(
                      children: [
                        ddChoiceChip(
                          context,
                          label: l.purActive,
                          count: '$active',
                          selected: !_all && _status == null,
                          onSelected: (_) => setState(() {
                            _all = false;
                            _status = null;
                          }),
                        ),
                        for (final s in statusLabels.keys)
                          ddChoiceChip(
                            context,
                            label: statusLabels[s]!,
                            count: '${countOf(s)}',
                            selected: _status == s,
                            onSelected: (_) => setState(() {
                              _all = false;
                              _status = s;
                            }),
                          ),
                        ddChoiceChip(
                          context,
                          label: l.commonAll,
                          count: '${orders.length}',
                          selected: _all,
                          onSelected: (_) => setState(() {
                            _all = true;
                            _status = null;
                          }),
                        ),
                      ],
                    );
                    final Widget body;
                    if (orders.isEmpty) {
                      body = DdEmptyState(
                        title: l.purNoOrders,
                        message: l.purNoOrdersMessage,
                        actionLabel: l.purCreateOrder,
                        onAction: () => _create(wide),
                      );
                    } else if (shown.isEmpty) {
                      body = DdEmptyState(kind: DdEmptyKind.noResults, title: l.purNoOrdersForFilter);
                    } else {
                      body = ListView.builder(
                        itemCount: shown.length,
                        itemBuilder: (_, i) {
                          final o = shown[i];
                          final sel = wide && o.id == _selected;
                          return DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border(bottom: BorderSide(color: c.borderSubtle)),
                            ),
                            child: ListTile(
                              selected: sel,
                              contentPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s16),
                              minVerticalPadding: DdSpace.s8,
                              title: Text(
                                l.purOrderListTitle(docNo(o.number, o.deviceCode), names[o.supplierId] ?? '—'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.bodyStrong.copyWith(color: sel ? c.primaryText : c.textPrimary),
                              ),
                              subtitle: Text(
                                [
                                  formatDate(o.createdAt),
                                  Money.format(o.total),
                                  if (o.expectedAt != null && o.status == 'ordered') l.purExpectedOn(formatDate(o.expectedAt!)),
                                ].join(' · '),
                                style: t.bodySm.merge(t.numeric).copyWith(color: c.textTertiary),
                              ),
                              trailing: poStatusChip(shownStatus(o)),
                              onTap: () => wide ? setState(() => _selected = o.id) : pushOrderPage(context, o.id),
                            ),
                          );
                        },
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (orders.isNotEmpty) DdFilterBar(child: chips),
                        Expanded(child: body),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        );
        if (!wide) return list;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 400, child: list),
            const SizedBox(width: DdSpace.s24),
            Expanded(
              child: _selected == null
                  ? DdListCard(
                      child: DdEmptyState(
                        title: l.purSelectOrder,
                        message: l.purSelectOrderMessage,
                      ),
                    )
                  : OrderDetail(key: ValueKey(_selected), orderId: _selected!),
            ),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------------ detail

/// Order card ↔ PUR-03: header with the status pill and actions, the
/// progress stepper, the money strip, items and the receipts.
class OrderDetail extends ConsumerWidget {
  const OrderDetail({super.key, required this.orderId});
  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final canCost = ref.watch(sessionProvider)?.can(Perm.viewCost) ?? false;
    final products = ref.watch(purProductMapProvider).value ?? const {};
    return AsyncView(
      value: ref.watch(purOrderProvider(orderId)),
      data: (o) {
        if (o == null) return DdEmptyState(kind: DdEmptyKind.error, title: l.purOrderNotFound);
        final sup = ref.watch(purSupplierProvider(o.supplierId)).value;
        return AsyncView(
          value: ref.watch(purOrderItemsProvider(orderId)),
          data: (items) {
            final ordered = items.fold<int>(0, (s, i) => s + (i.qty * i.unitCost).round());
            // Actual value at invoice cost (receipts); falls back to the
            // ordered cost while the receipts stream is loading.
            final receivedEst =
                ref.watch(purOrderReceivedValueProvider(orderId)).value ??
                items.fold<int>(0, (s, i) => s + (i.receivedQty * i.unitCost).round());
            final shownStatus = poDisplayStatusOf(o, items);
            final hasRemaining = items.any((i) => remainingQty(i) > 0);
            final draft = o.status == 'draft';
            final canReceive = (o.status == 'ordered' || draft) && hasRemaining;
            const iconSm = DdSizesTokens.iconSm;
            final markOrdered = draft
                ? FilledButton.icon(
                    onPressed: () => runGuarded(
                      context,
                      () => ref
                          .read(purchasingRepoProvider)
                          .markOrdered(o.id, userId: ref.read(sessionProvider)?.user.id),
                      success: l.purOrderSent(docNo(o.number, o.deviceCode)),
                    ),
                    icon: const DdIcon(DdIcons.send, size: iconSm),
                    label: Text(l.purMarkOrdered),
                  )
                : null;
            // A draft's next step is «Отметить заказанным»; receiving stays
            // available but secondary, so only one filled button shows.
            final receive = !canReceive
                ? null
                : draft
                ? OutlinedButton.icon(
                    onPressed: () => showReceiveDialog(context, o),
                    icon: const DdIcon(DdIcons.truck, size: iconSm),
                    // Shares a phone row with «Изменить»: keep it one line.
                    label: Text(context.isCompact ? l.purReceiveShort : l.purReceiveGoods),
                  )
                : FilledButton.icon(
                    onPressed: () => showReceiveDialog(context, o),
                    icon: const DdIcon(DdIcons.truck, size: iconSm),
                    label: Text(l.purReceiveGoods),
                  );
            final primary = markOrdered ?? receive;
            final secondary = <Widget>[
              if (draft)
                OutlinedButton.icon(
                  onPressed: () => showPoEditor(context, order: o),
                  icon: const DdIcon(DdIcons.pencil, size: iconSm),
                  label: Text(l.commonEdit),
                ),
              if (receive != null && receive != primary) receive,
              if (sup != null && o.status != 'cancelled' && !draft)
                OutlinedButton.icon(
                  onPressed: () => showSupplierPaymentDialog(
                    context,
                    sup,
                    order: o,
                    suggested: receivedEst - o.paid > 0 ? receivedEst - o.paid : null,
                  ),
                  icon: const DdIcon(DdIcons.wallet, size: iconSm),
                  label: Text(l.purPay),
                ),
            ];
            final menu = PopupMenuButton<String>(
              tooltip: l.commonMore,
              icon: DdIcon(DdIcons.moreHorizontal, size: iconSm, color: c.textSecondary),
              onSelected: (a) async {
                final db = ref.read(databaseProvider);
                switch (a) {
                  case 'print':
                    await runGuarded(context, () => printPo(db, o));
                  case 'share':
                    await runGuarded(context, () => sharePo(db, o));
                  case 'cancel':
                    await _cancel(context, ref, o, items);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'print',
                  child: ListTile(leading: const DdIcon(DdIcons.printer), title: Text(l.commonPrint)),
                ),
                PopupMenuItem(
                  value: 'share',
                  child: ListTile(leading: const DdIcon(DdIcons.share), title: Text(l.purActShare)),
                ),
                if (o.status == 'draft' || o.status == 'ordered')
                  PopupMenuItem(
                    value: 'cancel',
                    child: ListTile(
                      leading: DdIcon(DdIcons.ban, color: c.dangerText),
                      title: Text(
                        items.any((i) => i.receivedQty > 0) ? l.purCloseWithoutRest : l.purCancelOrder,
                        style: t.body.copyWith(color: c.dangerText),
                      ),
                    ),
                  ),
              ],
            );
            // Phones: the primary action is a full-width button, secondary
            // actions share one row with the overflow menu.
            final Widget actionBar = context.isCompact
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (primary != null) ...[primary, const SizedBox(height: DdSpace.s8)],
                      Row(
                        children: [
                          for (var i = 0; i < secondary.length; i++) ...[
                            if (i > 0) const SizedBox(width: DdSpace.s8),
                            Expanded(child: secondary[i]),
                          ],
                          if (secondary.isEmpty) const Spacer(),
                          menu,
                        ],
                      ),
                    ],
                  )
                : Wrap(
                    spacing: DdSpace.s8,
                    runSpacing: DdSpace.s8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [...secondary.reversed, ?primary, menu],
                  );
            // `pu-title-row`: «Заказ №N» in heading-2 + status pill.
            final head = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: DdSpace.s12,
                  runSpacing: DdSpace.s4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(l.purOrderNumber(docNo(o.number, o.deviceCode)), style: t.heading2.copyWith(color: c.textPrimary)),
                    poStatusChip(shownStatus),
                  ],
                ),
                const SizedBox(height: DdSpace.s2),
                Text(sup?.name ?? '—', style: t.bodyStrong.copyWith(color: c.textPrimary)),
                Text(
                  [
                    l.purCreatedOn(formatDateTime(o.createdAt)),
                    if (o.expectedAt != null) l.purExpectedOn(formatDate(o.expectedAt!)),
                    if (o.receivedAt != null) l.purReceivedOn(formatDateTime(o.receivedAt!)),
                  ].join(' · '),
                  style: t.bodySm.copyWith(color: c.textSecondary),
                ),
              ],
            );
            final orderedQty = items.fold<double>(0, (s, i) => s + i.qty);
            final receivedQty = items.fold<double>(0, (s, i) => s + i.receivedQty);
            final debt = receivedEst - o.paid;
            // `pu-metrics`: ordered / received (bar) / paid (bar) / debt.
            final metrics = DdMetricStrip(
              dense: true,
              labelMaxLines: 2,
              metrics: [
                DdMetric(
                  label: l.purOrderAmount(Money.format(ordered)),
                  value: l.commonPositionsCount(items.length),
                ),
                DdMetric(
                  label: l.purReceivedAmount(Money.format(receivedEst)),
                  value: orderedQty <= 0 ? '—' : '${(receivedQty * 100 / orderedQty).round()}%',
                  progress: orderedQty <= 0 ? 0 : receivedQty / orderedQty,
                ),
                DdMetric(
                  label: l.purPaidAmount(Money.format(o.paid)),
                  value: receivedEst <= 0 ? '—' : '${(o.paid * 100 / receivedEst).round()}%',
                  progress: receivedEst <= 0 ? 0 : o.paid / receivedEst,
                ),
                DdMetric(
                  label: l.purOrderDebtLabel,
                  value: Money.format(debt > 0 ? debt : 0),
                  valueColor: debt > 0 ? c.moneyNegative : null,
                ),
              ],
            );
            return ListView(
              children: [
                head,
                const SizedBox(height: DdSpace.s16),
                actionBar,
                const SizedBox(height: DdSpace.s16),
                if (o.status != 'cancelled') ...[_Stepper(status: shownStatus), const SizedBox(height: DdSpace.s16)],
                if (canCost) ...[metrics, const SizedBox(height: DdSpace.s16)],
                if (o.note != null) ...[
                  DdBanner(message: o.note!),
                  const SizedBox(height: DdSpace.s16),
                ],
                _ItemsCard(items: items, products: products, canCost: canCost),
                if (!draft) ...[const SizedBox(height: DdSpace.s16), OrderReceipts(orderId: o.id, canCost: canCost)],
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref, PurchaseOrder o, List<PurchaseOrderItem> items) async {
    final partial = items.any((i) => i.receivedQty > 0);
    final l = context.l10n;
    final reason = await promptText(
      context,
      title: partial ? l.purCloseOrderTitle(docNo(o.number, o.deviceCode)) : l.purCancelOrderTitle(docNo(o.number, o.deviceCode)),
      label: l.commonReason,
      required: false,
    );
    if (reason == null || !context.mounted) return;
    await runGuarded(
      context,
      () => ref
          .read(purchasingRepoProvider)
          .cancelOrder(o.id, userId: ref.read(sessionProvider)?.user.id, reason: reason),
      success: partial ? l.purOrderClosed : l.purOrderCancelled,
    );
  }
}

/// `dd-stepper`: Создан → Отправлен поставщику → Приёмка → Получен
/// полностью, derived from the (display) status.
class _Stepper extends StatelessWidget {
  const _Stepper({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final reached = switch (status) {
      'draft' => 0,
      'ordered' => 1,
      poPartialStatus => 2,
      'received' => 4,
      _ => 0,
    };
    final steps = [l.purStepCreated, l.purStepSent, l.purStepReceiving, l.purStepReceived];
    Widget step(int i) {
      final done = i < reached || (i == 0);
      final current = i == reached && reached < 4;
      final color = done ? c.primary : (current ? c.primaryText : c.borderStrong);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done ? c.primary : c.surface,
              border: Border.all(color: color, width: 1.5),
            ),
            child: done
                ? DdIcon(DdIcons.check, size: DdSizesTokens.iconXs, color: c.onPrimary)
                : Text('${i + 1}', style: t.caption.copyWith(color: current ? c.primaryText : c.textTertiary)),
          ),
          const SizedBox(width: DdSpace.s8),
          Flexible(
            child: Text(
              steps[i],
              overflow: TextOverflow.ellipsis,
              style: (current ? t.bodyStrong : t.bodySm).copyWith(
                color: done || current ? c.textPrimary : c.textTertiary,
              ),
            ),
          ),
        ],
      );
    }

    return DdListCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
        child: Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var i = 0; i < steps.length; i++) ...[
              if (i > 0) DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconSm, color: c.textTertiary),
              step(i),
            ],
          ],
        ),
      ),
    );
  }
}

/// «Позиции» card: table on wide panes (Товар | Заказано | Получено (bar) |
/// Ждём | Цена | Сумма), two-line rows with a full-width bar on narrow ones.
class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.items, required this.products, required this.canCost});
  final List<PurchaseOrderItem> items;
  final Map<String, Product> products;
  final bool canCost;

  static const double _wQty = 96;
  static const double _wProg = 120;
  static const double _wMoney = 112;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    return DdListCard(
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 720;
          var total = 0;
          for (final it in items) {
            total += (it.qty * it.unitCost).round();
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s12, DdSpace.s16, DdSpace.s12),
                child: Text('${l.purItemsTitle} · ${items.length}', style: t.heading3.copyWith(color: c.textPrimary)),
              ),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(DdSpace.s16),
                  child: Text(l.purNoLinesAdded, style: t.bodySm.copyWith(color: c.textTertiary)),
                )
              else ...[
                if (wide)
                  DdTableHeadRow(
                    cells: [
                      DdHeadCell(l.commonProduct),
                      DdHeadCell(l.purOrderedLabel, width: _wQty, numeric: true),
                      DdHeadCell(l.purPoColReceived, width: _wProg),
                      DdHeadCell(l.purWaitingLabel, width: _wQty, numeric: true),
                      if (canCost) DdHeadCell(l.commonPrice, width: _wMoney, numeric: true),
                      if (canCost) DdHeadCell(l.commonAmount, width: _wMoney, numeric: true),
                    ],
                  ),
                for (var i = 0; i < items.length; i++)
                  _ItemRow(
                    it: items[i],
                    p: products[items[i].productId],
                    canCost: canCost,
                    wide: wide,
                    last: i == items.length - 1 && !(wide && canCost),
                  ),
                if (wide && canCost)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
                    color: c.surface2,
                    child: Row(
                      children: [
                        Expanded(child: Text(l.commonTotal, style: t.bodyStrong.copyWith(color: c.textSecondary))),
                        DdNumCell(Money.format(total), width: _wMoney, strong: true),
                      ],
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// «Приходы по заказу»: receipt documents of the order (№, дата, сумма,
/// статус); tap opens the receipt document.
class OrderReceipts extends ConsumerWidget {
  const OrderReceipts({super.key, required this.orderId, this.canCost = true});
  final String orderId;
  final bool canCost;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final async = ref.watch(purOrderReceiptsProvider(orderId));
    return SectionCard(
      title: l.purOrderReceipts,
      subtitle: switch (async) {
        AsyncData(:final value) when value.isNotEmpty => l.commonDocumentsCount(value.length),
        _ => null,
      },
      child: switch (async) {
        AsyncError(:final error) => ErrorView(
          error: error,
          onRetry: () => ref.invalidate(purOrderReceiptsProvider(orderId)),
        ),
        AsyncData(:final value) when value.isEmpty => Text(l.purNoReceiptsYet, style: t.bodySm.copyWith(color: c.textTertiary)),
        AsyncData(:final value) => Column(
          children: [
            for (var i = 0; i < value.length; i++) ...[
              if (i > 0) Divider(height: 1, color: c.borderSubtle),
              _ReceiptTile(r: value[i], canCost: canCost),
            ],
          ],
        ),
        _ => const Padding(padding: EdgeInsets.all(DdSpace.s12), child: LoadingView()),
      },
    );
  }
}

/// `pu-list` row: truck tile, «Приход №N» in the link colour, date · invoice,
/// amount and status.
class _ReceiptTile extends StatelessWidget {
  const _ReceiptTile({required this.r, required this.canCost});
  final GoodsReceipt r;
  final bool canCost;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final reversed = r.status == ReceiptStatus.reversed;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => showReceiptDocument(context, r.id),
        splashFactory: NoSplash.splashFactory,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
          child: Row(
            children: [
              DdIconTile(reversed ? DdIcons.undo2 : DdIcons.truck),
              const SizedBox(width: DdSpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.purReceiptNumber(docNo(r.number, r.deviceCode)),
                      style: t.bodyStrong.copyWith(
                        color: reversed ? c.textTertiary : c.primaryText,
                        decoration: reversed ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    Text(
                      [formatDateTime(r.createdAt), if (r.supplierInvoice != null) l.purInvoiceShort(r.supplierInvoice!)]
                          .join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodySm.copyWith(color: c.textTertiary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: DdSpace.s8),
              // Amount over the status: fits narrow panes.
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (canCost) ...[
                    Text(
                      Money.format(r.total),
                      style: t.numericStrong.copyWith(color: reversed ? c.textTertiary : c.textPrimary),
                    ),
                    const SizedBox(height: DdSpace.s2),
                  ],
                  DdStatusPill.status(
                    reversed ? DdStatus.reversed : DdStatus.posted,
                    label: receiptStatusLabels[r.status] ?? r.status,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.it, required this.p, required this.canCost, required this.wide, required this.last});
  final PurchaseOrderItem it;
  final Product? p;
  final bool canCost;
  final bool wide;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final unit = p?.unit ?? 'pcs';
    final rest = remainingQty(it);
    final progress = it.qty <= 0 ? 0.0 : (it.receivedQty / it.qty).clamp(0.0, 1.0);
    final bar = DdProgressBar(value: progress, color: progress >= 1 ? c.successText : c.primary);
    if (wide) {
      return DdTableRow(
        minHeight: DdSizesTokens.rowPos,
        divider: !last,
        children: [
          Expanded(
            child: DdTitleCell(p?.name ?? l.purDeletedProduct, sub: p?.sku == null ? null : l.invSkuShort(p!.sku!)),
          ),
          DdNumCell(Qty.format(it.qty, unit), width: _ItemsCard._wQty),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: DdSpace.s12),
            child: SizedBox(
              width: _ItemsCard._wProg,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  bar,
                  const SizedBox(height: DdSpace.s4),
                  Text(
                    '${Qty.format(it.receivedQty)} / ${Qty.format(it.qty, unit)}',
                    style: t.caption.merge(t.numeric).copyWith(color: c.textTertiary),
                  ),
                ],
              ),
            ),
          ),
          DdNumCell(
            rest > 0 ? Qty.format(rest, unit) : null,
            width: _ItemsCard._wQty,
            color: rest > 0 ? c.warningText : null,
          ),
          if (canCost) DdNumCell(Money.format(it.unitCost), width: _ItemsCard._wMoney),
          if (canCost) DdNumCell(Money.format((it.qty * it.unitCost).round()), width: _ItemsCard._wMoney, strong: true),
        ],
      );
    }
    // Narrow: name + progress line, amount on the right, full-width bar.
    return Container(
      padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s12, DdSpace.s16, DdSpace.s12),
      decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: c.borderSubtle))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p?.name ?? l.purDeletedProduct, style: t.bodyStrong.copyWith(color: c.textPrimary)),
                    const SizedBox(height: DdSpace.s2),
                    Text(
                      l.purItemProgress(Qty.format(it.qty, unit), Qty.format(it.receivedQty, unit)) +
                          (rest > 0 ? l.purItemRestSuffix(Qty.format(rest, unit)) : ''),
                      style: t.bodySm.copyWith(color: c.textTertiary),
                    ),
                  ],
                ),
              ),
              if (canCost) ...[
                const SizedBox(width: DdSpace.s12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      Money.format((it.qty * it.unitCost).round()),
                      style: t.numericStrong.copyWith(color: c.textPrimary),
                    ),
                    Text(
                      '× ${Money.format(it.unitCost)}',
                      style: t.caption.merge(t.numeric).copyWith(color: c.textTertiary),
                    ),
                  ],
                ),
              ],
            ],
          ),
          const SizedBox(height: DdSpace.s8),
          bar,
        ],
      ),
    );
  }
}

/// Status chips: wrapping on wide screens, one horizontally scrolling row on
/// phones so the order list starts right below the search.
class _ChipBar extends StatelessWidget {
  const _ChipBar({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (!context.isCompact) return Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: children);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: DdSpace.s8), children[i]],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ editor

class _EdLine {
  _EdLine(this.product, double qty, int cost)
    : qty = TextEditingController(text: Qty.format(qty)),
      cost = TextEditingController(text: Money.toInput(cost));
  final Product product;
  final TextEditingController qty;
  final TextEditingController cost;
  final key = UniqueKey();
  double? get q => QtyField.parse(qty.text);
  int? get c => Money.parse(cost.text);
  int get total => (q ?? 0) <= 0 || c == null ? 0 : ((q!) * c!).round();
  void dispose() {
    qty.dispose();
    cost.dispose();
  }
}

class PoEditor extends ConsumerStatefulWidget {
  const PoEditor({super.key, this.order, this.supplierId});
  final PurchaseOrder? order;
  final String? supplierId;
  @override
  ConsumerState<PoEditor> createState() => _PoEditorState();
}

class _PoEditorState extends ConsumerState<PoEditor> {
  final _key = GlobalKey<FormState>();
  final _lines = <_EdLine>[];
  final _scan = TextEditingController();
  final _scanFocus = FocusNode();
  late final _note = TextEditingController(text: widget.order?.note);
  late String? _supplierId = widget.order?.supplierId ?? widget.supplierId;
  late DateTime? _expected = widget.order?.expectedAt;
  bool _loading = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.order != null) _loadLines();
  }

  Future<void> _loadLines() async {
    setState(() => _loading = true);
    final db = ref.read(databaseProvider);
    final items = await (db.select(db.purchaseOrderItems)..where((i) => i.orderId.equals(widget.order!.id) & i.deletedAt.isNull())).get();
    final ps = await (db.select(db.products)..where((p) => p.id.isIn(items.map((i) => i.productId)))).get();
    final map = {for (final p in ps) p.id: p};
    if (!mounted) return;
    setState(() {
      for (final i in items) {
        final p = map[i.productId];
        if (p != null) _lines.add(_EdLine(p, i.qty, i.unitCost));
      }
      _loading = false;
    });
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _scan.dispose();
    _scanFocus.dispose();
    _note.dispose();
    super.dispose();
  }

  void _add(Product p) => setState(() {
    final ex = _lines.where((l) => l.product.id == p.id).firstOrNull;
    if (ex != null) {
      ex.qty.text = Qty.format((ex.q ?? 0) + 1);
    } else {
      _lines.add(_EdLine(p, 1, p.costPrice));
    }
  });

  Future<void> _onScan(String code) async {
    _scan.clear();
    if (code.trim().isEmpty) return;
    final p = await findByCode(ref.read(databaseProvider), code);
    if (!mounted) return;
    if (p == null) {
      showError(context, context.l10n.purProductNotFound(code.trim()));
    } else {
      _add(p);
    }
    _scanFocus.requestFocus();
  }

  /// Camera (continuous): the same +1 as a hardware scan.
  Future<ScanFeedback> _onCameraCode(String code) async {
    final loc = context.l10n;
    final p = await findByCode(ref.read(databaseProvider), code);
    if (!mounted || p == null) return ScanFeedback.unknown(loc.purProductNotFound(code.trim()));
    _add(p);
    final q = _lines.where((l) => l.product.id == p.id).firstOrNull?.q ?? 1;
    return ScanFeedback.ok('${p.name}: ${Qty.format(q, p.unit, loc)}');
  }

  Future<void> _save({bool send = false}) async {
    if (_busy) return;
    final loc = context.l10n;
    if (_supplierId == null) {
      showError(context, loc.purSelectSupplier);
      return;
    }
    if (_lines.isEmpty) {
      showError(context, loc.purAddOneProduct);
      return;
    }
    if (!_key.currentState!.validate()) return;
    setState(() => _busy = true);
    final repo = ref.read(purchasingRepoProvider);
    final uid = ref.read(sessionProvider)?.user.id;
    try {
      final id = await repo.saveDraftOrder(
        id: widget.order?.id,
        supplierId: _supplierId!,
        lines: [for (final l in _lines) PoLineInput(productId: l.product.id, qty: l.q!, unitCost: l.c!)],
        expectedAt: _expected,
        note: _note.text,
        userId: uid,
      );
      if (send) await repo.markOrdered(id, userId: uid);
      if (!mounted) return;
      showSuccess(context, send ? loc.purOrderSavedSent : loc.purDraftSaved);
      Navigator.pop(context, id);
    } catch (e) {
      if (!mounted) return;
      showError(context, e);
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final suppliers = ref.watch(purSuppliersProvider).value ?? const <Supplier>[];
    if (_loading) return const SizedBox(height: 200, child: LoadingView());
    final total = _lines.fold<int>(0, (s, l) => s + l.total);
    final units = _lines.fold<double>(0, (s, l) => s + (l.q ?? 0));
    final supField = DdField(
      label: loc.purSupplierRequired,
      child: DropdownButtonFormField<String>(
        // Re-create once the supplier stream arrives so a preset supplier shows.
        key: ValueKey('posup${suppliers.length}'),
        initialValue: suppliers.any((s) => s.id == _supplierId) ? _supplierId : null,
        isExpanded: true,
        icon: DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconSm, color: c.textTertiary),
        validator: (v) => v == null ? loc.purSelectSupplier : null,
        items: [
          for (final s in suppliers)
            DropdownMenuItem(
              value: s.id,
              child: Text(s.name, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => setState(() => _supplierId = v),
      ),
    );
    // Date as a `dd-select`-like field: value on the left, calendar icon.
    final dateBtn = OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
        foregroundColor: _expected == null ? c.textTertiary : c.textPrimary,
        shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderMd),
      ),
      onPressed: () async {
        final now = DateTime.now();
        final d = await showDatePicker(
          context: context,
          firstDate: DateTime(now.year - 1),
          lastDate: DateTime(now.year + 2),
          initialDate: _expected ?? now.add(const Duration(days: 3)),
        );
        if (d != null) setState(() => _expected = d);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              _expected == null ? loc.purDeliveryDate : loc.purDeliveryOn(formatDate(_expected!)),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: DdSpace.s8),
          DdIcon(DdIcons.calendar, size: DdSizesTokens.iconSm, color: c.textTertiary),
        ],
      ),
    );
    final noteField = DdTextField(
      label: loc.commonNote,
      controller: _note,
    );
    // Card «Поставщик и доставка» + aside «Итого» (`pu-split`).
    final supplierCard = DdCard(
      title: loc.purSupplierDelivery,
      padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s12, DdSpace.s16, DdSpace.s16),
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth < 520) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                supField,
                const SizedBox(height: DdSpace.s12),
                dateBtn,
                const SizedBox(height: DdSpace.s12),
                noteField,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: supField),
                  const SizedBox(width: DdSpace.s12),
                  Expanded(
                    flex: 2,
                    // Lines up with the supplier select below its label.
                    child: Padding(padding: const EdgeInsets.only(top: DdSpace.s24), child: dateBtn),
                  ),
                ],
              ),
              const SizedBox(height: DdSpace.s12),
              noteField,
            ],
          );
        },
      ),
    );
    final aside = DdCard(
      padding: const EdgeInsets.all(DdSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(loc.commonTotal, style: t.label.copyWith(color: c.textSecondary)),
          const SizedBox(height: DdSpace.s4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(Money.format(total), style: t.kpiSm.copyWith(color: c.textPrimary)),
          ),
          const SizedBox(height: DdSpace.s4),
          Text(
            '${loc.commonPositionsCount(_lines.length)} · ${Qty.format(units)}',
            style: t.bodySm.merge(t.numeric).copyWith(color: c.textTertiary),
          ),
        ],
      ),
    );
    final top = LayoutBuilder(
      builder: (context, box) => box.maxWidth >= 820
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: supplierCard),
                const SizedBox(width: DdSpace.s16),
                SizedBox(width: 240, child: aside),
              ],
            )
          : supplierCard,
    );
    final addRow = Row(
      children: [
        Expanded(
          child: DdTextField(
            controller: _scan,
            focusNode: _scanFocus,
            autofocus: widget.order == null && _supplierId != null,
            hint: loc.commonBarcode,
            semanticLabel: loc.commonBarcode,
            prefixIcon: DdIcon(DdIcons.scan, size: DdSizesTokens.iconSm, color: c.textTertiary),
            onSubmitted: _onScan,
          ),
        ),
        const SizedBox(width: DdSpace.s8),
        if (ref.watch(cameraScanSupportProvider)) ...[
          CameraScanButton(onScan: _onCameraCode, title: loc.commonProduct, expect: ScanExpect.product),
          const SizedBox(width: DdSpace.s8),
        ],
        OutlinedButton.icon(
          onPressed: () async {
            final p = await pickProduct(context, title: loc.purAddToOrder);
            if (p != null) _add(p);
          },
          icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
          label: Text(loc.commonProduct),
        ),
      ],
    );
    final totalText = Text(
      loc.purEditorTotal(Money.format(total), '${_lines.length}'),
      style: t.heading3.merge(t.numeric).copyWith(color: c.textPrimary),
    );
    return Form(
      key: _key,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s12, DdSpace.s24, DdSpace.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            top,
            const SizedBox(height: DdSpace.s16),
            addRow,
            const SizedBox(height: DdSpace.s12),
            Flexible(
              child: _lines.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(DdSpace.s24),
                      child: Text(
                        loc.purEditorEmptyHint,
                        textAlign: TextAlign.center,
                        style: t.bodySm.copyWith(color: c.textTertiary),
                      ),
                    )
                  : DdListCard(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: _lines.length,
                        itemBuilder: (_, i) {
                          final l = _lines[i];
                          final qty = DdTextField(
                            controller: l.qty,
                            label: loc.purPoColQty,
                            dense: true,
                            numeric: true,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            textAlign: TextAlign.end,
                            suffixText: Qty.unitLabel(l.product.unit),
                            onChanged: (_) => setState(() {}),
                            validator: (v) {
                              final q = QtyField.parse(v ?? '');
                              if (q == null || q <= 0) return loc.purQtyMoreThanZeroCap;
                              if (!Qty.isFractional(l.product.unit) && q != q.roundToDouble()) return loc.purQtyWholeCap;
                              return null;
                            },
                          );
                          final cost = DdTextField(
                            controller: l.cost,
                            label: loc.commonPrice,
                            dense: true,
                            numeric: true,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            textAlign: TextAlign.end,
                            suffixText: Money.currency.symbol,
                            onChanged: (_) => setState(() {}),
                            validator: (v) {
                              if ((v ?? '').trim().isEmpty) return loc.purEnterPrice;
                              final m = Money.parse(v!);
                              return m == null || m < 0 ? loc.purInvalid : null;
                            },
                          );
                          return _LineLayout(
                            key: l.key,
                            last: i == _lines.length - 1,
                            title: Text(
                              l.product.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: t.bodyStrong.copyWith(color: c.textPrimary),
                            ),
                            subtitle: Text(
                              loc.purStockValue(Qty.format(l.product.stockQty, l.product.unit)),
                              style: t.bodySm.copyWith(color: c.textTertiary),
                            ),
                            qty: qty,
                            cost: cost,
                            total: Text(Money.format(l.total), style: t.numericStrong.copyWith(color: c.textPrimary)),
                            trailing: IconButton(
                              tooltip: loc.purDeleteLine,
                              onPressed: () => setState(() {
                                _lines.remove(l);
                                l.dispose();
                              }),
                              icon: DdIcon(DdIcons.trash, size: DdSizesTokens.iconSm, color: c.textSecondary),
                            ),
                          );
                        },
                      ),
                    ),
            ),
            const SizedBox(height: DdSpace.s16),
            if (context.isCompact)
              // Phones: full-width buttons, primary first (closest to the total).
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  totalText,
                  const SizedBox(height: DdSpace.s8),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _save(send: true),
                    icon: const DdIcon(DdIcons.send, size: DdSizesTokens.iconSm),
                    label: Text(loc.purSaveAndSend),
                  ),
                  const SizedBox(height: DdSpace.s8),
                  OutlinedButton(onPressed: _busy ? null : () => _save(), child: Text(loc.purSaveDraft)),
                ],
              )
            else
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: DdSpace.s12,
                runSpacing: DdSpace.s8,
                children: [
                  totalText,
                  Wrap(
                    spacing: DdSpace.s8,
                    runSpacing: DdSpace.s8,
                    children: [
                      OutlinedButton(onPressed: _busy ? null : () => _save(), child: Text(loc.purSaveDraft)),
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _save(send: true),
                        icon: const DdIcon(DdIcons.send, size: DdSizesTokens.iconSm),
                        label: Text(loc.purSaveAndSend),
                      ),
                    ],
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ receive

Future<void> showReceiveDialog(BuildContext context, PurchaseOrder o) =>
    showFormDialog<void>(
      context,
      title: context.l10n.purReceiveTitle(docNo(o.number, o.deviceCode)),
      width: 968,
      child: _ReceiveForm(o),
    );

class _RecLine {
  _RecLine(this.item, this.product)
    : qty = TextEditingController(text: Qty.format(remainingQty(item))),
      cost = TextEditingController(text: Money.toInput(item.unitCost));
  final PurchaseOrderItem item;
  final Product? product;
  final TextEditingController qty;
  final TextEditingController cost;
  double get q => QtyField.parse(qty.text) ?? 0;
  int get c => Money.parse(cost.text) ?? 0;

  /// IMEIs scanned for the phones of this line (phone shops): one per unit.
  List<(String, String?)> imeis = const [];

  /// «Без IMEI» chosen for this line (audited with the receipt).
  bool imeiSkipped = false;

  /// Units the line needs IMEIs for (the quantity, whole).
  int get units => q <= 0 ? 0 : q.round();
}

class _ReceiveForm extends ConsumerStatefulWidget {
  const _ReceiveForm(this.o);
  final PurchaseOrder o;
  @override
  ConsumerState<_ReceiveForm> createState() => _ReceiveFormState();
}

class _ReceiveFormState extends ConsumerState<_ReceiveForm> {
  /// «IMEI: 3 из 5» / «Без IMEI» / «Сканировать IMEI» of line [i]: opens the
  /// scan dialog (as on the goods receipt).
  Widget _imeiButton(BuildContext context, int i, _RecLine line) {
    final l = context.l10n;
    final c = context.dd.colors;
    final missing = _imeiMissing(line);
    final done = line.imeis.length;
    final total = line.units;
    final complete = total > 0 && done == total;
    final label = line.imeiSkipped
        ? l.imeiLineSkipped
        : (done == 0 && !missing ? l.imeiLineScan : l.imeiLineProgress('$done', '$total'));
    final color = line.imeiSkipped
        ? c.textSecondary
        : complete
            ? c.successText
            : (missing ? c.warningText : c.primaryText);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        key: ValueKey('po-receive-imei-$i'),
        onPressed: line.q <= 0 ? null : () => _scanImeis(line),
        style: TextButton.styleFrom(
          foregroundColor: color,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s4),
        ),
        icon: DdIcon(complete ? DdIcons.checkCircle : DdIcons.scan, size: DdSizesTokens.iconSm, color: color),
        label: Text(label),
      ),
    );
  }

  final _key = GlobalKey<FormState>();
  List<_RecLine>? _lines;
  final _invoice = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = ref.read(databaseProvider);
    final items = await (db.select(db.purchaseOrderItems)..where((i) => i.orderId.equals(widget.o.id) & i.deletedAt.isNull())).get();
    final ps = await (db.select(db.products)..where((p) => p.id.isIn(items.map((i) => i.productId)))).get();
    final map = {for (final p in ps) p.id: p};
    if (!mounted) return;
    setState(
      () => _lines = [
        for (final i in items)
          if (remainingQty(i) > 0) _RecLine(i, map[i.productId]),
      ],
    );
  }

  @override
  void dispose() {
    for (final l in _lines ?? const <_RecLine>[]) {
      l.qty.dispose();
      l.cost.dispose();
    }
    _invoice.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ IMEI

  /// What the form asks about the IMEIs of [p] (phone shops only, as the
  /// goods receipt does).
  ImeiPrompt _imeiPrompt(Product? p) {
    if (p == null || ref.read(imeiHooksProvider) == null) return ImeiPrompt.none;
    return ImeiRules.atReceipt(
      phoneShop: ref.read(phoneShopProvider),
      tracked: (ref.read(imeiTrackedProductsProvider).value ?? const {}).contains(p.id),
      looksLikePhone: ref.read(phoneNameReaderProvider)?.call(p.name) != null,
    );
  }

  /// A received line whose IMEIs block the receipt: a tracked phone (the
  /// shop records its IMEIs) or a line scanned only partly, without «Без
  /// IMEI».
  bool _imeiMissing(_RecLine x) {
    if (x.q <= 0 || x.imeiSkipped || _imeiPrompt(x.product) == ImeiPrompt.none) return false;
    final required = (ref.read(imeiTrackedProductsProvider).value ?? const {}).contains(x.product!.id);
    return (required || x.imeis.isNotEmpty) && x.imeis.length != x.units;
  }

  /// «Сканировать IMEI» of [line]: the scan dialog for its quantity.
  Future<void> _scanImeis(_RecLine line) async {
    final hooks = ref.read(imeiHooksProvider);
    final p = line.product;
    if (hooks == null || p == null) return;
    final total = line.units < 1 ? 1 : line.units;
    final r = await hooks.askAtReceipt(context, ref, p,
        total: total,
        initial: line.imeis.take(total).toList(),
        taken: {
          for (final x in _lines ?? const <_RecLine>[])
            if (x != line)
              for (final (a, b) in x.imeis) ...[a, ?b],
        });
    if (r == null || !mounted) return;
    setState(() {
      line.imeiSkipped = r.skipped;
      line.imeis = r.skipped ? const [] : r.imeis;
    });
  }

  Future<void> _submit() async {
    final lines = _lines!;
    if (_busy || !_key.currentState!.validate()) return;
    final loc = context.l10n;
    final active = lines.where((l) => l.q > 0).toList();
    if (active.isEmpty) {
      showError(context, loc.purReceiveEnterQty);
      return;
    }
    // Phones: every IMEI scanned, or «Без IMEI» chosen for the line.
    final missing = active.where(_imeiMissing).toList();
    if (missing.isNotEmpty) {
      final scan = await confirm(
        context,
        title: loc.imeiPostMissingTitle,
        message: loc.imeiPostMissingMessage(missing.map((x) => x.product?.name ?? '—').join(', ')),
        ok: loc.imeiLineScan,
        cancel: loc.commonClose,
      );
      if (scan && mounted) await _scanImeis(missing.first);
      return;
    }
    final value = active.fold<int>(0, (s, l) => s + (l.q * l.c).round());
    final full = lines.every((l) => l.q >= remainingQty(l.item));
    final ok = await confirm(
      context,
      title: loc.purReceiveConfirmTitle,
      message:
          '${loc.purReceiveConfirmMessage('${active.length}', Money.format(value))}\n'
          '${full ? loc.purReceiveWillClose : loc.purReceiveStaysOpen}',
      ok: loc.purReceiveShort,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final r = await ref
          .read(purchasingRepoProvider)
          .receiveOrderDoc(
            widget.o.id,
            [
              for (final l in active)
                ReceiveLineInput(
                  itemId: l.item.id,
                  qty: l.q,
                  unitCost: l.c,
                  imeis: l.imeis.length == l.units ? [for (final (a, b) in l.imeis) ImeiPair(a, b)] : const [],
                  imeiSkipped: l.imeiSkipped,
                ),
            ],
            userId: ref.read(sessionProvider)?.user.id,
            supplierInvoice: _invoice.text,
          );
      if (!mounted) return;
      showSuccess(
        context,
        loc.purReceiptPosted(docNo(r.receipt.number, deviceCodeOf(ref.read(settingsProvider).value)), Money.format(r.result.value)) +
            (r.result.fullyReceived ? loc.purFullyReceivedSuffix : ''),
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      showError(context, e);
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final lines = _lines;
    if (lines == null) return const SizedBox(height: 200, child: LoadingView());
    if (lines.isEmpty) {
      return SizedBox(height: 240, child: DdEmptyState(title: loc.purAllReceived));
    }
    final sup = ref.watch(purSupplierProvider(widget.o.supplierId)).value;
    // IMEI prompts follow the store feature and the tracked products.
    ref.watch(phoneShopProvider);
    ref.watch(imeiTrackedProductsProvider);
    final value = lines.fold<int>(0, (s, l) => s + (l.q * l.c).round());
    final waiting = lines.fold<double>(0, (s, l) => s + remainingQty(l.item));
    final receiving = lines.fold<double>(0, (s, l) => s + l.q);
    return Form(
      key: _key,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s24, DdSpace.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // PUR-04 header line: truck tile + supplier.
            Row(
              children: [
                const DdIconTile(DdIcons.truck, tone: DdTone.primary),
                const SizedBox(width: DdSpace.s12),
                Expanded(
                  child: Text(
                    sup?.name ?? '—',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyStrong.copyWith(color: c.textPrimary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: DdSpace.s16),
            LayoutBuilder(
              builder: (context, box) {
                final invoice = DdTextField(
                  label: loc.purSupplierInvoiceNo,
                  controller: _invoice,
                  maxLength: 60,
                  mono: true,
                );
                // `pu-toolbar`: «Всё по заказу» (secondary) and «Обнулить» (ghost).
                final tools = Wrap(
                  spacing: DdSpace.s8,
                  runSpacing: DdSpace.s8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => setState(() {
                        for (final l in lines) {
                          l.qty.text = Qty.format(remainingQty(l.item));
                        }
                      }),
                      icon: const DdIcon(DdIcons.copy, size: DdSizesTokens.iconSm),
                      label: Text(loc.purAllAsOrdered),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        for (final l in lines) {
                          l.qty.text = '0';
                        }
                      }),
                      child: Text(loc.purZeroAll),
                    ),
                  ],
                );
                if (box.maxWidth < 620) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [invoice, const SizedBox(height: DdSpace.s8), tools],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox(width: 320, child: invoice),
                    const Spacer(),
                    tools,
                  ],
                );
              },
            ),
            const SizedBox(height: DdSpace.s16),
            Flexible(
              child: DdListCard(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final wide = box.maxWidth >= _LineLayout.tableWidth;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (wide)
                          DdTableHeadRow(
                            trailingWidth: DdSpace.s8,
                            cells: [
                              DdHeadCell(loc.commonProduct),
                              DdHeadCell(loc.purReceivedField, width: _LineLayout.wQty, numeric: true),
                              DdHeadCell(loc.purPurchasePrice, width: 160, numeric: true),
                              DdHeadCell(loc.commonAmount, width: _LineLayout.wTotal, numeric: true),
                            ],
                          ),
                        Flexible(
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: lines.length,
                            itemBuilder: (_, i) {
                              final l = lines[i];
                              final unit = l.product?.unit ?? 'pcs';
                              final rest = remainingQty(l.item);
                              final qty = DdTextField(
                                controller: l.qty,
                                label: loc.purReceivedField,
                                dense: true,
                                numeric: true,
                                autofocus: i == 0,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                textAlign: TextAlign.end,
                                suffixText: Qty.unitLabel(unit),
                                onChanged: (_) => setState(() {}),
                                onSubmitted: (_) => _submit(),
                                validator: (v) {
                                  final q = QtyField.parse(v ?? '');
                                  if (q == null || q < 0) return loc.purNumberGeZero;
                                  if (q > rest + 1e-9) return loc.purMaxQty(Qty.format(rest));
                                  if (!Qty.isFractional(unit) && q != q.roundToDouble()) return loc.purQtyWholeCap;
                                  return null;
                                },
                              );
                              final cost = DdTextField(
                                controller: l.cost,
                                label: loc.purPurchasePrice,
                                dense: true,
                                numeric: true,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                textAlign: TextAlign.end,
                                suffixText: Money.currency.symbol,
                                onChanged: (_) => setState(() {}),
                                validator: (v) {
                                  if ((v ?? '').trim().isEmpty) return loc.purEnterPrice;
                                  final m = Money.parse(v!);
                                  return m == null || m < 0 ? loc.purInvalid : null;
                                },
                              );
                              // «было X · +N %» when the price differs from the order.
                              final changed = l.c != l.item.unitCost && l.item.unitCost > 0;
                              final pct = changed ? (l.c - l.item.unitCost) * 100 / l.item.unitCost : 0.0;
                              return _LineLayout(
                                last: i == lines.length - 1,
                                title: Text(
                                  l.product?.name ?? '—',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.bodyStrong.copyWith(color: c.textPrimary),
                                ),
                                subtitle: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      [
                                        loc.purOrderedRest(Qty.format(l.item.qty, unit), Qty.format(rest, unit)),
                                        if (changed)
                                          '${loc.invWasPrice(Money.format(l.item.unitCost))} · '
                                              '${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(0)}%',
                                      ].join(' · '),
                                      style: t.bodySm.copyWith(color: changed ? c.warningText : c.textTertiary),
                                    ),
                                    if (_imeiPrompt(l.product) != ImeiPrompt.none) _imeiButton(context, i, l),
                                  ],
                                ),
                                qty: qty,
                                cost: cost,
                                costWidth: 160,
                                total: Text(
                                  Money.format((l.q * l.c).round()),
                                  style: t.numericStrong.copyWith(color: c.textPrimary),
                                ),
                              );
                            },
                          ),
                        ),
                        // `tfoot`: waiting / receiving quantities and the value.
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
                          decoration: BoxDecoration(
                            color: c.surface2,
                            border: Border(top: BorderSide(color: c.borderDefault)),
                          ),
                          child: Text(
                            '${loc.purWaitingLabel}: ${Qty.format(waiting)} · ${loc.purReceivedField}: ${Qty.format(receiving)}',
                            style: t.bodySm.merge(t.numeric).copyWith(color: c.textSecondary),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: DdSpace.s16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    loc.purToPost(Money.format(value)),
                    style: t.heading3.merge(t.numeric).copyWith(color: c.textPrimary),
                  ),
                ),
                FilledButton.icon(
                  onPressed: _busy ? null : _submit,
                  icon: const DdIcon(DdIcons.truck, size: DdSizesTokens.iconSm),
                  label: Text(loc.purReceiveShort),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared document-line layout for the PO editor and the receive dialog:
/// one aligned table row on wide dialogs (name | qty | cost | total |
/// action), a two-line block on phones so inputs never get squeezed.
class _LineLayout extends StatelessWidget {
  const _LineLayout({
    super.key,
    required this.title,
    required this.subtitle,
    required this.qty,
    required this.cost,
    required this.total,
    this.trailing,
    this.costWidth = 150,
    this.last = false,
  });
  final Widget title;
  final Widget subtitle;
  final Widget qty;
  final Widget cost;
  final Widget total;
  final Widget? trailing;
  final double costWidth;
  final bool last;

  static const double wQty = 130;
  static const double wTotal = 120;
  static const double tableWidth = 620;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final info = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, subtitle]);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
      decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: c.borderSubtle))),
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth >= tableWidth - 2 * DdSpace.s16) {
            return Row(
              children: [
                Expanded(child: info),
                const SizedBox(width: DdSpace.s12),
                SizedBox(width: wQty, child: qty),
                const SizedBox(width: DdSpace.s12),
                SizedBox(width: costWidth, child: cost),
                const SizedBox(width: DdSpace.s12),
                SizedBox(
                  width: wTotal,
                  child: Align(alignment: AlignmentDirectional.centerEnd, child: total),
                ),
                trailing ?? const SizedBox(width: DdSpace.s8),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: info),
                  ?trailing,
                ],
              ),
              const SizedBox(height: DdSpace.s8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: qty),
                  const SizedBox(width: DdSpace.s8),
                  Expanded(child: cost),
                ],
              ),
              const SizedBox(height: DdSpace.s4),
              Align(alignment: AlignmentDirectional.centerEnd, child: total),
            ],
          );
        },
      ),
    );
  }
}
