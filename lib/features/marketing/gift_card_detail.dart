// Gift card detail: the card plus its sale document (D-023) with reprint and
// «Аннулировать продажу».
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/doc_number.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../modules/m11_marketing/application/gift_receipt.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import 'gift_cards_tab.dart' show giftStatusPill, printGiftCard;
import '../customers/crm_ui.dart';
import '../../modules/m11_marketing/application/gift_sales_logic.dart';
import '../../modules/m11_marketing/data/marketing_repo.dart';
import '../../modules/m11_marketing/application/providers.dart';

Future<void> showGiftCardDetail(BuildContext context, String giftCardId) => showFormDialog<void>(
  context,
  title: context.l10n.commonGiftCard,
  width: DdSizesTokens.dialogMd,
  child: GiftCardDetail(giftCardId: giftCardId),
);

/// Gift card sale status pill (LOY-08): completed = success with a check,
/// voided = neutral with a ban mark.
Widget giftSaleStatusPill(String status, [AppLocalizations? l]) => status == GiftSaleStatus.voided
    ? DdStatusPill(
        label: giftSaleStatusLabel(status, l),
        tone: DdTone.neutral,
        icon: Icons.block, // lucide: ban
      )
    : DdStatusPill(
        label: giftSaleStatusLabel(status, l),
        tone: DdTone.success,
        icon: Icons.check, // lucide: check
      );

String giftPaymentsText(List<GiftCardSalePayment> pays, [AppLocalizations? l]) {
  final methods = giftPaymentMethodsIn(l ?? L.current);
  return pays.map((p) => '${methods[p.method] ?? p.method} ${Money.format(p.amount)}').join(' + ');
}

class GiftCardDetail extends ConsumerStatefulWidget {
  const GiftCardDetail({super.key, required this.giftCardId});
  final String giftCardId;

  @override
  ConsumerState<GiftCardDetail> createState() => _GiftCardDetailState();
}

class _GiftCardDetailState extends ConsumerState<GiftCardDetail> {
  bool _busy = false;

  Future<void> _guard(Future<void> Function() job) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reprint(GiftCardSale sale) =>
      _guard(() => runGuarded(context, () => printGiftReceipt(ref.read(databaseProvider), sale.id, copy: true)));

  Future<void> _printBlank(GiftCard g) => _guard(
    () => runGuarded(context, () => printGiftCard(g, store: ref.read(settingProvider('store_name')) ?? 'DreamPOS')),
  );

  Future<void> _void(GiftSaleRow row) => _guard(() async {
    final sale = row.sale;
    final l = context.l10n;
    final reason = await promptText(
      context,
      title: l.mktVoidSaleTitle(docNo(sale.number, sale.deviceCode)),
      label: l.mktReasonRequired,
    );
    if (reason == null || !mounted) return;
    final ok = await confirm(
      context,
      title: l.mktVoidSaleQuestion(docNo(sale.number, sale.deviceCode)),
      message: l.mktVoidSaleMessage(row.code, Money.format(sale.amount), giftPaymentsText(row.payments, l)),
      ok: l.mktVoid,
      destructive: true,
    );
    if (!ok || !mounted) return;
    final shift = ref.read(currentShiftProvider).value;
    await runGuarded(
      context,
      () => ref
          .read(giftCardServiceProvider)
          .voidSale(sale.id, reason: reason, userId: ref.read(sessionProvider)!.user.id, shiftId: shift?.id),
      success: l.mktSaleVoided(docNo(sale.number, sale.deviceCode)),
    );
  });

  @override
  Widget build(BuildContext context) {
    final cardAsync = ref.watch(giftCardByIdProvider(widget.giftCardId));
    return AsyncView<GiftCard?>(
      value: cardAsync,
      onRetry: () => ref.invalidate(giftCardByIdProvider(widget.giftCardId)),
      data: (g) {
        final l = context.l10n;
        if (g == null) {
          return CrmEmpty(icon: DdIcons.searchX, title: l.errGiftNotFound);
        }
        return CrmDialogBody(
          children: [
            _CardHeader(card: g, onPrintBlank: _busy ? null : () => _printBlank(g)),
            _saleSection(g),
          ],
        );
      },
    );
  }

  Widget _saleSection(GiftCard g) {
    final async = ref.watch(giftSaleRowByCardProvider(g.id));
    final l = context.l10n;
    final dd = context.dd;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CrmSectionTitle(l.mktSaleDocument),
        const SizedBox(height: DdSpace.s8),
        async.when(
          loading: () => const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DdSkeleton.text(width: 220),
              SizedBox(height: DdSpace.s8),
              DdSkeleton.text(width: 160),
              SizedBox(height: DdSpace.s8),
              DdSkeleton.text(width: 180),
            ],
          ),
          error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(giftSaleRowByCardProvider(g.id))),
          data: (row) {
            if (row == null) {
              return Text(l.mktNoSaleDocument, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary));
            }
            return _SaleDocument(row: row, busy: _busy, onPrint: () => _reprint(row.sale), onVoid: () => _void(row));
          },
        ),
      ],
    );
  }
}

/// LOY-09 head: code + status, facts, copy; then the balance box.
class _CardHeader extends ConsumerWidget {
  const _CardHeader({required this.card, required this.onPrintBlank});
  final GiftCard card;
  final VoidCallback? onPrintBlank;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final g = card;
    final st = giftStatusOf(g, DateTime.now());
    final names = ref.watch(customerNamesProvider).value ?? const <String, String>{};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Flexible(
              child: SelectableText(
                groupGiftCode(g.code),
                maxLines: 1,
                style: dd.type.heading2.copyWith(fontFamily: dd.type.mono.fontFamily, color: c.textPrimary),
              ),
            ),
            const SizedBox(width: DdSpace.s4),
            IconButton(
              tooltip: l.mktCopyCode,
              icon: const DdIcon(DdIcons.copy, size: DdSizesTokens.iconSm),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: g.code));
                showSuccess(context, l.mktCodeCopied);
              },
            ),
            const Spacer(),
            giftStatusPill(st, l),
          ],
        ),
        Text(
          [
            l.mktFaceValueLowerAmount(Money.format(g.initialAmount)),
            g.expiresAt == null ? l.coreGiftNoExpiry : l.mktUntil(formatDate(g.expiresAt!)),
            if (g.customerId != null) names[g.customerId] ?? l.mktCustomerLower,
          ].join(' · '),
          style: dd.type.bodySm.copyWith(color: c.textTertiary),
        ),
        const SizedBox(height: DdSpace.s16),
        // `crm-gc`: balance of the certificate.
        CrmInset(
          radius: DdRadius.borderLg,
          padding: const EdgeInsets.all(DdSpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.commonBalance, style: dd.type.label.copyWith(color: c.textSecondary)),
              const SizedBox(height: DdSpace.s4),
              Text.rich(
                TextSpan(
                  text: Money.format(g.balance),
                  children: [
                    TextSpan(
                      text: '  ${l.mktOfAmount(Money.format(g.initialAmount))}',
                      style: dd.type.bodySm.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
                style: dd.type.display.copyWith(color: c.textPrimary, fontFeatures: crmTabular),
              ),
              const SizedBox(height: DdSpace.s8),
              CrmBar(
                value: g.initialAmount <= 0 ? 0 : g.balance / g.initialAmount,
                height: 8,
                color: st == GiftStatus.active ? c.successText : c.textTertiary,
              ),
              const SizedBox(height: DdSpace.s12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  onPressed: onPrintBlank,
                  icon: const DdIcon(DdIcons.printer, size: DdSizesTokens.iconSm),
                  label: Text(l.mktBlank),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The sale document (`dd-dl`), void state and the reprint / void actions.
class _SaleDocument extends ConsumerWidget {
  const _SaleDocument({required this.row, required this.busy, required this.onPrint, required this.onVoid});
  final GiftSaleRow row;
  final bool busy;
  final VoidCallback onPrint;
  final VoidCallback onVoid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final s = row.sale;
    final voided = s.status == GiftSaleStatus.voided;

    // Why «Аннулировать продажу» is disabled (tooltip), null when allowed.
    String? blocked;
    var checking = false;
    if (!voided) {
      final session = ref.watch(sessionProvider);
      final shift = ref.watch(currentShiftProvider).value;
      final reason = ref.watch(giftSaleVoidBlockReasonProvider(s.id));
      if (session == null || !session.can(Perm.voidSale)) {
        blocked = l.mktNoVoidRight;
      } else if (shift == null) {
        blocked = l.mktOpenShiftToVoid;
      } else if (reason.isLoading) {
        blocked = l.mktChecking;
        checking = true;
      } else if (reason.hasError) {
        blocked = errorText(reason.error!);
      } else {
        blocked = reason.value;
      }
    }

    Widget value(String v, {bool numeric = false}) =>
        Text(v, style: (numeric ? dd.type.numeric : dd.type.body).copyWith(color: c.textPrimary));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CrmDl(
          rows: [
            (
              l.commonDocument,
              Wrap(
                spacing: DdSpace.s8,
                runSpacing: DdSpace.s4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    l.mktSaleNumber(docNo(s.number, s.deviceCode)),
                    style: dd.type.bodyStrong.copyWith(color: c.textPrimary),
                  ),
                  giftSaleStatusPill(s.status, l),
                ],
              ),
            ),
            (l.commonDate, value(formatDateTime(s.createdAt), numeric: true)),
            (l.commonCashier, value(row.cashierName ?? '—')),
            (l.commonAmount, value(Money.format(s.amount), numeric: true)),
            for (final p in row.payments)
              (
                giftPaymentMethodsIn(l)[p.method] ?? p.method,
                value([Money.format(p.amount), if (p.reference != null) '№ ${p.reference}'].join(' · '), numeric: true),
              ),
            if (s.changeDue > 0) (l.commonChange, value(Money.format(s.changeDue), numeric: true)),
            if (s.note != null && s.note!.isNotEmpty) (l.commonComment, value(s.note!)),
          ],
        ),
        if (voided) ...[
          const SizedBox(height: DdSpace.s12),
          DdBanner(
            variant: DdBannerVariant.danger,
            icon: Icons.block, // lucide: ban
            message:
                '${l.mktVoidedAt(s.voidedAt == null ? '' : formatDateTime(s.voidedAt!))}'
                '${s.voidReason == null ? '' : ' · ${s.voidReason}'}',
          ),
        ],
        if (!voided && blocked != null && !checking) ...[
          const SizedBox(height: DdSpace.s12),
          DdBanner(message: blocked),
        ],
        const SizedBox(height: DdSpace.s16),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s8,
          children: [
            OutlinedButton.icon(
              key: const Key('gift-sale-reprint'),
              onPressed: busy ? null : onPrint,
              icon: const DdIcon(DdIcons.printer),
              label: Text(l.commonPrint),
            ),
            if (!voided)
              Tooltip(
                message: blocked ?? l.mktVoidTooltip,
                child: OutlinedButton.icon(
                  key: const Key('gift-sale-void'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.dangerText,
                    side: BorderSide(color: busy || blocked != null ? c.borderDefault : c.dangerBorder),
                  ),
                  onPressed: busy || blocked != null ? null : onVoid,
                  icon: const DdIcon(DdIcons.ban),
                  label: Text(l.mktVoidSale),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
