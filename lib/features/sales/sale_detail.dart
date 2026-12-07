// Receipt detail: header, items, payments, returns + actions
// (reprint, text preview, return, void).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/db/database.dart';
import '../../core/doc_number.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../modules/m08_pos/application/receipt.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/product_hooks.dart';
import '../../core/widgets/widgets.dart';
import '../../modules/m06_stock/application/imei_providers.dart' show imeiOfSaleProvider;
import '../../modules/m08_pos/domain/sale_service.dart';
import '../../l10n/l10n.dart';
import '../../modules/m09_returns/application/return_slip.dart';
import 'return_wizard.dart';
import '../../modules/m09_returns/domain/sales_logic.dart';
import '../../modules/m08_pos/data/sales_queries.dart';
import 'sales_ui.dart';
import '../../modules/m08_pos/application/providers.dart';
import '../../app/approval_dialog.dart';
import '../../domain/posting/command_context.dart';
import '../../app/routes.dart' show AppRoutes;

part 'void_dialog.dart';

/// Full-page detail for narrow screens.
class SaleDetailPage extends StatelessWidget {
  const SaleDetailPage({super.key, required this.saleId, this.focusReturnId});
  final String saleId;

  /// Opened from the returns list: that return is shown first and highlighted.
  final String? focusReturnId;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.dd.colors.surface,
    appBar: AppBar(title: Text(focusReturnId == null ? context.l10n.commonReceipt : context.l10n.commonReturn)),
    body: SaleDetailView(saleId: saleId, focusReturnId: focusReturnId),
  );
}

class SaleDetailView extends ConsumerWidget {
  const SaleDetailView({super.key, required this.saleId, this.focusReturnId});
  final String saleId;
  final String? focusReturnId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(saleDetailProvider(saleId));
    return AsyncView<SaleDetail?>(
      value: async,
      onRetry: () => ref.invalidate(saleDetailProvider(saleId)),
      data: (d) => d == null
          ? DdEmptyState(kind: DdEmptyKind.error, title: context.l10n.salesReceiptNotFound)
          : _DetailBody(d: d, focusReturnId: focusReturnId),
    );
  }
}

class _DetailBody extends ConsumerWidget {
  const _DetailBody({required this.d, this.focusReturnId});
  final SaleDetail d;
  final String? focusReturnId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = d.sale;
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final l = context.l10n;
    final session = ref.watch(sessionProvider);
    final shift = ref.watch(currentShiftProvider).value;
    // §22 #14 (ROADMAP §7.1 row 14): every seller sees «Возврат» and
    // «Аннулировать»; without the key the command ends in POS-13 (a
    // manager's PIN in the same command).
    final canSell = session?.can(Perm.sell) ?? false;
    // The phone (IMEI) of each IMEI line.
    final imeis = ref.watch(imeiOfSaleProvider(s.id)).value ?? const {};
    final canRefund = session?.can(Perm.refund) ?? false;
    final canVoid = session?.can(Perm.voidSale) ?? false;
    final voidBlock = voidBlockReason(s, shift);
    final returnBlock = !canReturnStatus(s.status)
        ? (s.status == 'voided' ? l.salesReceiptVoided : l.salesAllReturned)
        : !d.hasReturnable
        ? l.salesAllReturned
        : null;

    Widget gated(Widget b, String? reason) => reason == null ? b : Tooltip(message: reason, child: b);
    final returnBtn = canRefund || canSell
        ? gated(
            SalesButton(
              variant: SalesButtonVariant.primary,
              icon: DdIcons.undo,
              label: l.commonReturn,
              onPressed: returnBlock == null ? () => _startReturn(context, ref) : null,
            ),
            returnBlock ?? (canRefund ? null : l.salesNeedManagerPin),
          )
        : null;
    final copyBtn = SalesButton(
      icon: DdIcons.printer,
      label: l.salesReceiptCopy,
      onPressed: () => runGuarded(context, () => printReceipt(ref.read(databaseProvider), s.id, copy: true)),
    );
    final textBtn = SalesButton(
      icon: DdIcons.fileText,
      label: l.salesReceiptText,
      onPressed: () => _preview(context, ref),
    );
    // A phone without a receipt printer: the copy as a PDF in the share sheet.
    final shareBtn = receiptShareSupported
        ? SalesButton(
            key: const Key('sale-share'),
            icon: DdIcons.share,
            label: l.salesReceiptShare,
            onPressed: () =>
                runGuarded(context, () => ref.read(receiptSharerProvider)(ref.read(databaseProvider), s.id, copy: true)),
          )
        : null;
    final voidBtn = canVoid || canSell
        ? gated(
            SalesButton(
              variant: SalesButtonVariant.dangerSecondary,
              icon: DdIcons.ban,
              label: l.salesVoid,
              onPressed: voidBlock == null ? () => _void(context, ref) : null,
            ),
            voidBlock ?? (canVoid ? null : l.salesNeedManagerPin),
          )
        : null;

    // opened from the returns list: the selected return goes right under
    // the header instead of below the fold
    final returnsFirst = focusReturnId != null && d.returns.any((r) => r.ret.id == focusReturnId);
    final returns = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SalesSectionLabel(l.salesReturnsSection('${d.returns.length}')),
        const SizedBox(height: DdSpace.s8),
        for (final r in d.returns) _ReturnBlock(r: r, units: d.units, focused: r.ret.id == focusReturnId),
      ],
    );

    // ---------------- header (`dd-drawer__header`)
    final header = Container(
      padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s16, DdSpace.s16, DdSpace.s16),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: DdSpace.s8,
            runSpacing: DdSpace.s4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(l.salesReceiptNo(docNo(s.number, s.deviceCode)), style: t.heading2.copyWith(color: c.textPrimary)),
              DdStatusPill(label: saleStatusLabel(s.status, l), tone: saleStatusTone(s.status)),
            ],
          ),
          const SizedBox(height: DdSpace.s2),
          Text(
            [
              formatDateTime(s.createdAt),
              if (d.shift != null) l.salesShiftNo(docNo(d.shift!.number, d.shift!.deviceCode)),
            ].join(' · '),
            style: t.body.copyWith(color: c.textTertiary),
          ),
        ],
      ),
    );

    // ---------------- body (`dd-drawer__body`)
    final body = ListView(
      padding: const EdgeInsets.all(DdSpace.s20),
      children: [
        if (s.status == 'voided' && s.voidReason != null) ...[
          DdBanner(variant: DdBannerVariant.danger, message: l.salesVoidedReason(s.voidReason!)),
          const SizedBox(height: DdSpace.s20),
        ],
        if (returnsFirst) ...[returns, const SizedBox(height: DdSpace.s20)],
        // ---------------- people (`dd-dl`)
        SalesSectionLabel(l.salesParticipants),
        const SizedBox(height: DdSpace.s8),
        _dl(context, l.commonCashier, d.cashierName ?? '—'),
        if (d.sellerName != null && s.sellerId != s.cashierId) _dl(context, l.salesSeller, d.sellerName!),
        _dl(context, l.commonCustomer, d.customer?.name ?? l.salesNoCustomer),
        // own row: a phone number must never break across lines
        if ((d.customer?.phone ?? '').isNotEmpty)
          _dl(context, l.commonPhone, d.customer!.phone!.replaceAll(' ', ' ')),
        if (s.promoCode != null) _dl(context, l.salesPromoCode, s.promoCode!),
        if ((s.note ?? '').isNotEmpty) _dl(context, l.commonNote, s.note!),
        const SizedBox(height: DdSpace.s20),
        // ---------------- items (`ps-divide`)
        SalesSectionLabel(l.salesItemsSection('${d.items.length}')),
        const SizedBox(height: DdSpace.s4),
        for (final it in d.items)
          Container(
            padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
            decoration: it == d.items.last
                ? null
                : BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
            child: _ItemRow(item: it, unit: d.unitOf(it), imei: imeis[it.id]),
          ),
        const SizedBox(height: DdSpace.s16),
        // ---------------- totals & payments
        Container(
          padding: const EdgeInsets.all(DdSpace.s16),
          decoration: BoxDecoration(
            color: c.surface2,
            borderRadius: DdRadius.borderLg,
            border: Border.all(color: c.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (s.discountTotal > 0) ...[
                SalesKv(l.salesSubtotal, Money.format(s.subtotal)),
                SalesKv(l.commonDiscount, '−${Money.format(s.discountTotal)}'),
              ],
              if (s.vatTotal > 0) SalesKv(l.salesVatIncluded, Money.format(s.vatTotal)),
              for (final p in d.payments)
                SalesKv(
                  paymentMethodLabel(p.method, l) + (p.reference == null ? '' : ' (${p.reference})'),
                  Money.format(p.method == 'cash' ? p.amount + s.changeDue : p.amount),
                ),
              if (s.changeDue > 0) SalesKv(l.commonChange, Money.format(s.changeDue)),
              if (s.bonusEarned > 0)
                SalesKv(l.salesBonusEarned, '+${Money.format(s.bonusEarned)}', color: c.moneyPositive),
              if (s.refundedTotal > 0 && s.status != 'voided')
                SalesKv(
                  l.salesRefunded,
                  '−${Money.format(s.refundedTotal)}',
                  color: c.moneyNegative,
                  strong: true,
                ),
              SalesKv(l.commonTotal, Money.format(s.total), total: true),
            ],
          ),
        ),
        if (d.returns.isNotEmpty && !returnsFirst) ...[const SizedBox(height: DdSpace.s20), returns],
      ],
    );

    // ---------------- footer (`dd-drawer__footer`)
    final footer = Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s12),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        child: _ActionFooter(
          row: [?voidBtn, copyBtn, ?shareBtn, textBtn, ?returnBtn],
          grid: [?returnBtn, copyBtn, ?shareBtn, textBtn, ?voidBtn],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Expanded(child: body),
        footer,
      ],
    );
  }

  Future<void> _startReturn(BuildContext context, WidgetRef ref) async {
    final ret = await showReturnWizard(context, d);
    if (ret == null || !context.mounted) return;
    await showReturnDone(context, ref, ret, docNo(d.sale.number, d.sale.deviceCode));
  }

  Future<void> _preview(BuildContext context, WidgetRef ref) async {
    try {
      final data = await ReceiptData.load(ref.read(databaseProvider), d.sale.id, copy: true);
      final text = data.toText();
      if (!context.mounted) return;
      final l = context.l10n;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s24),
          title: Text(l.salesReceiptNo(docNo(d.sale.number, d.sale.deviceCode))),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              // the fixed-width receipt is scaled down on narrow phones
              // instead of wrapping its columns
              child: Container(
                padding: const EdgeInsets.all(DdSpace.s16),
                decoration: BoxDecoration(
                  // `dd-receipt` follows the theme's surface like any card
                  color: c.dd.colors.surface,
                  borderRadius: DdRadius.borderMd,
                  border: Border.all(color: c.dd.colors.borderDefault),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topCenter,
                  child: SelectableText(text, style: c.dd.type.receipt.copyWith(color: c.dd.colors.textPrimary)),
                ),
              ),
            ),
          ),
          actions: [
            SalesButton(
              variant: SalesButtonVariant.ghost,
              icon: DdIcons.copy,
              label: l.salesCopy,
              onPressed: () {
                Clipboard.setData(ClipboardData(text: text));
                showSuccess(c, l.salesReceiptTextCopied);
              },
            ),
            SalesButton(
              variant: SalesButtonVariant.primary,
              label: l.commonClose,
              onPressed: () => Navigator.pop(c),
            ),
          ],
        ),
      );
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  /// POS-48: what the void gives back, a reason, then the void (through
  /// POS-13 when the user lacks `pos.void`).
  Future<void> _void(BuildContext context, WidgetRef ref) async {
    final l = context.l10n;
    final done = await showVoidDialog(context, d);
    if (done && context.mounted) showSuccess(context, l.salesVoidDone(docNo(d.sale.number, d.sale.deviceCode)));
  }
}

/// Success dialog after a return: summary, print slip, warranty hint.
/// [saleNo]: display number of the sale («15» / «A-15»).
Future<void> showReturnDone(BuildContext context, WidgetRef ref, Return ret, String saleNo) {
  final db = ref.read(databaseProvider);
  final l = context.l10n;
  return showDialog<void>(
    context: context,
    builder: (c) {
      final DdColors col = c.dd.colors;
      final DdType t = c.dd.type;
      return AlertDialog(
        icon: const SalesIconDisc(icon: DdIcons.checkCircle, tone: DdTone.success),
        title: Text(l.salesReturnDoneTitle(docNo(ret.number, ret.deviceCode))),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: DdSizesTokens.dialogMd),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l.salesBySaleNo(saleNo),
                textAlign: TextAlign.center,
                style: t.body.copyWith(color: col.textTertiary),
              ),
              const SizedBox(height: DdSpace.s16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s16),
                decoration: BoxDecoration(
                  color: col.surface2,
                  borderRadius: DdRadius.borderLg,
                  border: Border.all(color: col.borderDefault),
                ),
                child: Column(
                  children: [
                    Text(
                      refundMethodHint(ret.refundMethod, l),
                      textAlign: TextAlign.center,
                      style: t.label.copyWith(color: col.textSecondary),
                    ),
                    const SizedBox(height: DdSpace.s4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(Money.format(ret.total), style: t.kpi.copyWith(color: col.textPrimary)),
                    ),
                  ],
                ),
              ),
              if (!ret.restock) ...[
                const SizedBox(height: DdSpace.s12),
                Text(
                  l.salesNotRestockedHint,
                  textAlign: TextAlign.center,
                  style: t.body.copyWith(color: col.textSecondary),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (!ret.restock)
            SalesButton(
              variant: SalesButtonVariant.ghost,
              label: l.salesWarrantyClaim,
              onPressed: () {
                Navigator.pop(c);
                context.go(AppRoutes.warrantyReceipt(saleNo));
              },
            ),
          SalesButton(
            icon: DdIcons.printer,
            label: l.salesReturnSlip,
            onPressed: () => runGuarded(c, () => printReturnSlip(db, ret.id)),
          ),
          SalesButton(
            variant: SalesButtonVariant.primary,
            autofocus: true,
            label: l.commonDone,
            onPressed: () => Navigator.pop(c),
          ),
        ],
      );
    },
  );
}

/// `dd-dl` row: term (40 %, label, text-tertiary) and description.
Widget _dl(BuildContext context, String term, String desc) {
  final DdColors c = context.dd.colors;
  final DdType t = context.dd.type;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: DdSpace.s4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(term, style: t.label.copyWith(color: c.textTertiary)),
        ),
        const SizedBox(width: DdSpace.s16),
        Expanded(
          flex: 3,
          child: Text(desc, style: t.body.copyWith(color: c.textPrimary)),
        ),
      ],
    ),
  );
}

class _ItemRow extends ConsumerWidget {
  const _ItemRow({required this.item, required this.unit, this.imei});
  final SaleItem item;
  final String unit;

  /// The phone sold on this line (IMEI line).
  final ImeiUnit? imei;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final l = context.l10n;
    final it = item;
    final hooks = ref.watch(imeiHooksProvider);
    final u = imei;
    final muted = t.bodySm.copyWith(color: c.textTertiary);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(it.productName, style: t.bodyStrong.copyWith(color: c.textPrimary)),
              const SizedBox(height: DdSpace.s2),
              Text(
                [
                  '${Qty.format(it.qty, unit, l)} × ${Money.format(it.unitPrice)}',
                  if (it.discount > 0) l.salesItemDiscount(Money.format(it.discount)),
                  if (it.warrantyUntil != null) l.salesItemWarranty(formatDate(it.warrantyUntil!)),
                ].join(' · '),
                style: muted.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              if (u != null)
                InkWell(
                  key: ValueKey('sale-imei-${it.id}'),
                  onTap: hooks == null ? null : () => hooks.openCard(context, u.id),
                  child: Text(
                    [l.imeiCartLine(u.serialNo), if (u.serialNo2 != null) l.imeiSecondOf(u.serialNo2!)].join(' · '),
                    style: t.monoSm.copyWith(
                      color: hooks == null ? c.textSecondary : c.primaryText,
                      decoration: hooks == null ? null : TextDecoration.underline,
                      decorationColor: c.primaryText,
                    ),
                  ),
                ),
              if (it.returnedQty > 0)
                Text(
                  l.salesReturnedQty(Qty.format(it.returnedQty, unit, l)),
                  style: muted.copyWith(color: c.dangerText, fontWeight: FontWeight.w600),
                ),
            ],
          ),
        ),
        const SizedBox(width: DdSpace.s12),
        Text(Money.format(it.total, withSymbol: false), style: t.numericStrong.copyWith(color: c.textPrimary)),
      ],
    );
  }
}

class _ReturnBlock extends StatelessWidget {
  const _ReturnBlock({required this.r, required this.units, this.focused = false});
  final ReturnWithItems r;
  final Map<String, String> units;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final l = context.l10n;
    final muted = t.bodySm.copyWith(color: c.textTertiary);
    return Container(
      margin: const EdgeInsets.only(bottom: DdSpace.s8),
      padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s12, DdSpace.s16, DdSpace.s8),
      decoration: BoxDecoration(
        color: focused ? c.dangerSubtle : c.surface,
        borderRadius: DdRadius.borderLg,
        border: Border.all(color: focused ? c.dangerBorder : c.borderDefault),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  l.salesReturnHeader(docNo(r.ret.number, r.ret.deviceCode), formatDateTime(r.ret.createdAt)),
                  style: t.bodyStrong.copyWith(color: c.textPrimary),
                ),
              ),
              const SizedBox(width: DdSpace.s12),
              Text('−${Money.format(r.ret.total)}', style: t.numericStrong.copyWith(color: c.moneyNegative)),
            ],
          ),
          const SizedBox(height: DdSpace.s2),
          Text(
            [
              paymentMethodLabel(r.ret.refundMethod, l),
              if (r.userName != null) r.userName!,
              r.ret.restock ? l.salesToStock : l.salesNoRestock,
            ].join(' · '),
            style: muted,
          ),
          if ((r.ret.reason ?? '').isNotEmpty) Text(l.salesReasonValue(r.ret.reason!), style: muted),
          const SizedBox(height: DdSpace.s4),
          for (final (ri, name) in r.items)
            Container(
              padding: const EdgeInsets.symmetric(vertical: DdSpace.s6),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
              child: Row(
                children: [
                  Expanded(child: Text(name, style: t.body.copyWith(color: c.textPrimary))),
                  const SizedBox(width: DdSpace.s12),
                  Text(
                    '${Qty.format(ri.qty, units[ri.productId])} = ${Money.format(ri.amount, withSymbol: false)}',
                    style: t.numeric.copyWith(color: c.textSecondary),
                  ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: Consumer(
              builder: (context, ref, _) => SalesButton(
                variant: SalesButtonVariant.ghost,
                size: DdButtonSize.sm,
                icon: DdIcons.printer,
                label: l.salesReturnSlip,
                onPressed: () => runGuarded(context, () => printReturnSlip(ref.read(databaseProvider), r.ret.id)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Detail actions (`dd-drawer__footer`): one right-aligned row when they
/// fit, otherwise an even two-column grid of full-width buttons.
class _ActionFooter extends StatelessWidget {
  const _ActionFooter({required this.row, required this.grid});

  /// Order in the single row (void · copy · text · return).
  final List<Widget> row;

  /// Order in the grid (return first).
  final List<Widget> grid;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      if (c.maxWidth >= 600 || row.length < 3) {
        return Wrap(
          alignment: WrapAlignment.end,
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s8,
          children: row,
        );
      }
      return Column(
        children: [
          for (var i = 0; i < grid.length; i += 2) ...[
            if (i > 0) const SizedBox(height: DdSpace.s8),
            Row(
              children: [
                Expanded(child: _Block(child: grid[i])),
                const SizedBox(width: DdSpace.s8),
                Expanded(child: i + 1 < grid.length ? _Block(child: grid[i + 1]) : const SizedBox.shrink()),
              ],
            ),
          ],
        ],
      );
    },
  );
}

/// Stretches a button to the grid cell width.
class _Block extends StatelessWidget {
  const _Block({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(width: double.infinity, child: child);
}
