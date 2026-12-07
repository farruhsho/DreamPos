import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/doc_number.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m06_stock/application/inventory_logic.dart';
import '../../modules/m07_purchasing/application/invoice_import.dart';
import '../../modules/m07_purchasing/domain/invoice/invoice_duplicates.dart';
import '../../modules/m07_purchasing/domain/invoice/receipt_draft.dart';
import 'invoice_review_page.dart';
import 'receipt_document.dart';
import 'stock_phone.dart';

/// Draft goods receipts (plan_final §5): the list (desktop «Черновики (N)»
/// segment of «Приход», phone tile), opening a draft, and the duplicate
/// invoice dialogs shared by the review page and the receipt form.

/// A draft the receipt form should load (set by «Открыть» / «Создать
/// черновик прихода»; the form takes it and clears it).
class ReceiptDraftToOpen extends Notifier<ReceiptDraft?> {
  @override
  ReceiptDraft? build() => null;

  void open(ReceiptDraft d) => state = d;

  ReceiptDraft? take() {
    final d = state;
    if (d != null) state = null;
    return d;
  }
}

final receiptDraftToOpenProvider = NotifierProvider<ReceiptDraftToOpen, ReceiptDraft?>(ReceiptDraftToOpen.new);

/// Opens [d]: in the review page while some line has no product (it cannot
/// be posted yet), else in the receipt form of «Склад».
Future<void> openReceiptDraft(BuildContext context, WidgetRef ref, ReceiptDraft d) async {
  // The full product map while a screen watches it (the drafts list does);
  // else the draft's own products, read now (deleted ones too, like the
  // map): stock screens no longer load every product.
  final loaded = ref.read(invProductMapProvider).value;
  final products =
      loaded ?? await watchProductsById(ref.read(databaseProvider), InvIds(d.lines.map((l) => l.productId))).first;
  if (!context.mounted) return;
  final unmatched = d.lines.any((l) => l.productId == null || !products.containsKey(l.productId));
  if (unmatched) {
    final review = await ref.read(invoiceImportServiceProvider).fromDraft(d);
    if (!context.mounted) return;
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => InvoiceReviewPage(review: review, draft: d)),
    );
    return;
  }
  openDraftInReceiptForm(context, ref, d);
}

/// Loads [d] into the receipt form and shows it (closes pushed pages).
void openDraftInReceiptForm(BuildContext context, WidgetRef ref, ReceiptDraft d) {
  ref.read(receiptDraftToOpenProvider.notifier).open(d);
  ref.read(stockPhoneSectionProvider.notifier).open(StockSection.receipt);
  final router = GoRouter.maybeOf(context);
  Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
  router?.go(AppRoutes.stockBalances);
}

/// Phone page «Черновики приходов».
class ReceiptDraftsPage extends StatelessWidget {
  const ReceiptDraftsPage({super.key});

  @override
  Widget build(BuildContext context) =>
      PageScaffold(title: context.l10n.invDraftsTitle, body: const ReceiptDraftsList());
}

/// Open drafts, newest first.
class ReceiptDraftsList extends ConsumerWidget {
  const ReceiptDraftsList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final drafts = ref.watch(openReceiptDraftsProvider);
    final suppliers = ref.watch(invSupplierNamesProvider).value ?? const <String, String>{};
    final users = ref.watch(invUserNamesProvider).value ?? const <String, String>{};
    final unsent = ref.watch(unsentDraftKeysProvider).value ?? const <String>{};
    final products = ref.watch(invProductMapProvider).value ?? const <String, Product>{};
    final canStock = ref.watch(sessionProvider)?.can(Perm.stockOps) ?? false;
    if (drafts.isEmpty) {
      return DdEmptyState(title: l.invDraftsEmpty, message: l.invDraftsEmptyHint);
    }
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: DdSpace.s16),
      itemCount: drafts.length,
      separatorBuilder: (_, _) => const SizedBox(height: DdSpace.s12),
      itemBuilder: (context, i) {
        final d = drafts[i];
        final unmatched = d.lines.where((x) => x.productId == null || !products.containsKey(x.productId)).length;
        final title = [
          suppliers[d.supplierId] ?? l.invNoSupplier,
          if (d.invoiceNo != null) l.invInvoiceShort(d.invoiceNo!),
        ].join(' · ');
        return DdCard(
          key: ValueKey('draft-${d.id}'),
          onTap: canStock ? () => openReceiptDraft(context, ref, d) : null,
          semanticLabel: title,
          padding: const EdgeInsets.all(DdSpace.s16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.bodyStrong.copyWith(color: c.textPrimary)),
                    const SizedBox(height: DdSpace.s4),
                    Text(
                      [
                        l.invPositionsLower('${d.lines.length}'),
                        Money.format(d.total),
                        if (d.createdBy != null) users[d.createdBy] ?? '',
                        if (d.updatedAt != null) formatDateTime(d.updatedAt!),
                      ].where((s) => s.isNotEmpty).join(' · '),
                      style: t.bodySm.copyWith(color: c.textSecondary),
                    ),
                    if (unmatched > 0 || unsent.contains(receiptDraftKey(d.id))) ...[
                      const SizedBox(height: DdSpace.s8),
                      Wrap(
                        spacing: DdSpace.s8,
                        runSpacing: DdSpace.s4,
                        children: [
                          if (unmatched > 0)
                            DdStatusPill(label: l.invDraftUnmatched('$unmatched'), tone: DdTone.warning),
                          if (unsent.contains(receiptDraftKey(d.id)))
                            DdStatusPill(label: l.invDraftUnsent, tone: DdTone.neutral),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (canStock)
                IconButton(
                  key: ValueKey('draft-discard-${d.id}'),
                  tooltip: l.invDraftDiscard,
                  onPressed: () => _discard(context, ref, d),
                  icon: DdIcon(DdIcons.trash, size: DdSizesTokens.iconSm, color: c.textSecondary),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _discard(BuildContext context, WidgetRef ref, ReceiptDraft d) async {
    final l = context.l10n;
    final ok = await confirm(context,
        title: l.invDraftDiscardTitle, message: l.invDraftDiscardMessage, ok: l.invDraftDiscard, destructive: true);
    if (!ok || !context.mounted) return;
    final uid = ref.read(sessionProvider)?.user.id;
    await runGuarded(context, () => ref.read(receiptDraftServiceProvider).discard(d.id, userId: uid));
  }
}

/// What to do about duplicate hits: null = stop; '' = go on; any other
/// text = go on with that override reason (posted duplicate, D1).
Future<String?> resolveInvoiceDuplicates(
  BuildContext context,
  WidgetRef ref,
  List<InvoiceDuplicate> hits, {
  required bool posting,
  String? initialReason,
}) async {
  if (hits.isEmpty) return '';
  final l = context.l10n;
  final blocking = hits.where((h) => h.blocking).toList();
  final lines = [for (final h in hits) duplicateText(l, h)];
  final firstReceipt = hits.where((h) => h.receiptId != null).firstOrNull;
  final firstDraft = hits.where((h) => h.draftId != null && h.receiptId == null).firstOrNull;
  final action = await showDialog<String>(
    context: context,
    barrierColor: context.dd.colors.scrim,
    builder: (c) {
      final dd = c.dd;
      return AlertDialog(
        insetPadding: const EdgeInsets.all(DdSpace.s16),
        icon: DdIcon(DdIcons.alertTriangle,
            size: DdSizesTokens.iconLg, color: blocking.isEmpty ? dd.colors.warningText : dd.colors.dangerText),
        title: Text(blocking.isEmpty ? l.invDupWarnTitle : l.invDupTitle,
            style: dd.type.heading2.copyWith(color: dd.colors.textPrimary)),
        content: SizedBox(
          width: DdSizesTokens.dialogSm - 2 * DdSpace.s24,
          child: Text(lines.join('\n\n'), style: dd.type.body.copyWith(color: dd.colors.textPrimary)),
        ),
        actionsOverflowDirection: VerticalDirection.up,
        actionsOverflowButtonSpacing: DdSpace.s8,
        actions: [
          TextButton(
            key: const ValueKey('dup-cancel'),
            onPressed: () => Navigator.pop(c),
            style: TextButton.styleFrom(foregroundColor: dd.colors.textPrimary),
            child: Text(l.commonCancel),
          ),
          if (firstReceipt != null)
            OutlinedButton(
              key: const ValueKey('dup-open-receipt'),
              onPressed: () => Navigator.pop(c, 'receipt'),
              child: Text(l.invDupOpenReceipt),
            ),
          if (firstDraft != null)
            OutlinedButton(
              key: const ValueKey('dup-open-draft'),
              onPressed: () => Navigator.pop(c, 'draft'),
              child: Text(l.invDupOpenDraft),
            ),
          FilledButton(
            key: const ValueKey('dup-continue'),
            style: blocking.isEmpty ? null : FilledButton.styleFrom(backgroundColor: dd.colors.danger),
            onPressed: () => Navigator.pop(c, 'go'),
            child: Text(blocking.isEmpty ? l.invDupContinue : (posting ? l.invDupPostAnyway : l.invDupSaveAnyway)),
          ),
        ],
      );
    },
  );
  if (!context.mounted) return null;
  switch (action) {
    case 'receipt':
      await showReceiptDocument(context, firstReceipt!.receiptId!);
      return null;
    case 'draft':
      final d = ref.read(receiptDraftsProvider).where((x) => x.id == firstDraft!.draftId).firstOrNull;
      if (d != null) await openReceiptDraft(context, ref, d);
      return null;
    case 'go':
      if (blocking.isEmpty) return '';
      final reason = await promptText(context,
          title: l.invDupOverrideTitle, label: l.invDupOverrideReason, initial: initialReason);
      return reason == null || reason.trim().isEmpty ? null : reason.trim();
  }
  return null;
}

/// One duplicate hit as a sentence.
String duplicateText(AppLocalizations l, InvoiceDuplicate h) {
  final no = h.invoiceNo ?? '—';
  final doc = h.receiptNumber == null ? '' : docNo(h.receiptNumber!, h.receiptDeviceCode);
  final at = h.at == null ? '' : formatDate(h.at!);
  return switch (h.kind) {
    DuplicateKind.posted => l.invDupPosted(no, doc, at),
    DuplicateKind.postedLongAgo => l.invDupPostedLongAgo(no, doc, at),
    DuplicateKind.reversed => l.invDupReversed(no, doc),
    DuplicateKind.draft => l.invDupDraft(no, at),
    DuplicateKind.sameAmount => h.receiptId != null ? l.invDupSameAmountReceipt(doc, at) : l.invDupSameAmountDraft(at),
    DuplicateKind.samePhoto => l.invDupSamePhoto(at),
  };
}
