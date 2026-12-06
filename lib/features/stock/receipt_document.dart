// Goods receipt document «Приход №N» ↔ STK-06: detail view (dialog on desktop,
// full-screen page on phones) with printing and reversal («сторно»).
// Public entry point for other modules: [showReceiptDocument].
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/db/doc_number_sql.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../modules/m06_stock/application/inventory_logic.dart';
import '../../modules/m06_stock/application/inventory_pdf.dart';
import '../../modules/m06_stock/application/imei_providers.dart' show imeiOfReceiptProvider;
import 'stock_ui.dart';
import '../../l10n/l10n.dart';

/// Opens the goods receipt document (dialog on desktop, full screen on phone).
Future<void> showReceiptDocument(BuildContext context, String receiptId) {
  if (context.isCompact) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(context.l10n.invReceiptDocTitle)),
          body: SafeArea(
            child: ReceiptDocumentView(receiptId: receiptId, fullPage: true),
          ),
        ),
      ),
    );
  }
  return showFormDialog<void>(
    context,
    title: context.l10n.invReceiptDocTitle,
    width: 960,
    child: ReceiptDocumentView(receiptId: receiptId),
  );
}

/// Success toast after posting a receipt, with an action opening the document
/// (toast-styled [SnackBar]: `surface-raised`, success icon, «Открыть»).
void showReceiptPosted(BuildContext context, PostedReceipt r, {String? details}) {
  final l = context.l10n;
  final dd = context.dd;
  final c = dd.colors;
  // a document posted just now carries this register's code
  final no = docNo(r.number, deviceCodeOf(ProviderScope.containerOf(context, listen: false).read(settingsProvider).value));
  final screenW = MediaQuery.sizeOf(context).width;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        width: (screenW - 2 * DdSpace.s16).clamp(0.0, 420.0),
        backgroundColor: c.surfaceRaised,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: DdRadius.borderMd,
          side: BorderSide(color: c.borderDefault),
        ),
        content: Row(
          children: [
            DdIcon(DdIcons.checkCircle, size: DdSizesTokens.iconMd, color: c.successText),
            const SizedBox(width: DdSpace.s12),
            Expanded(
              child: Text(
                details == null ? l.invReceiptPostedToast(no) : l.invReceiptPostedToastDetails(no, details),
                style: dd.type.body.copyWith(color: c.textPrimary),
              ),
            ),
          ],
        ),
        persist: false,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: l.commonOpen,
          textColor: c.primaryText,
          onPressed: () {
            if (context.mounted) showReceiptDocument(context, r.id);
          },
        ),
      ),
    );
}

/// Tone of a receipt status: posted → success, reversed → danger.
DdStatus receiptDdStatus(String status) =>
    status == ReceiptStatus.reversed ? DdStatus.reversed : DdStatus.posted;

/// Status pill «Проведён» / «Сторнирован» (`DdStatusPill`).
class ReceiptStatusChip extends StatelessWidget {
  const ReceiptStatusChip(this.status, {super.key});
  final String status;
  @override
  Widget build(BuildContext context) => DdStatusPill.status(
        receiptDdStatus(status),
        label: receiptStatusLabelsOf(context.l10n)[status] ?? status,
      );
}

/// Asks for a mandatory reversal reason. Returns null when cancelled.
Future<String?> askReceiptReversal(BuildContext context, GoodsReceipt r, {String? supplierName}) {
  return showDialog<String>(context: context, builder: (_) => _ReverseDialog(r, supplierName));
}

/// STK-06-receipt-reverse: `undo` tile on danger, consequences, reason, a
/// ghost Cancel and the danger «Сторнировать».
class _ReverseDialog extends StatefulWidget {
  const _ReverseDialog(this.r, this.supplierName);
  final GoodsReceipt r;
  final String? supplierName;
  @override
  State<_ReverseDialog> createState() => _ReverseDialogState();
}

class _ReverseDialogState extends State<_ReverseDialog> {
  final _key = GlobalKey<FormState>();
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    if (_key.currentState!.validate()) Navigator.pop(context, _reason.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final r = widget.r;
    return AlertDialog(
      icon: const DdIconTile(DdIcons.undo, tone: DdTone.danger, size: 48),
      title: Text(l.invReverseTitle(docNo(r.number, r.deviceCode)), style: t.heading2.copyWith(color: c.textPrimary)),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                [
                  l.invReverseInfo,
                  if (widget.supplierName != null && r.total != 0)
                    l.invReverseSupplierDebt(widget.supplierName!, Money.format(r.total)),
                ].join('\n\n'),
                style: t.body.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: DdSpace.s12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DdIcon(DdIcons.alertTriangle, size: DdSizesTokens.iconSm, color: c.dangerText),
                  const SizedBox(width: DdSpace.s8),
                  Expanded(child: Text(l.invReverseIrreversible, style: t.bodySm.copyWith(color: c.dangerText))),
                ],
              ),
              const SizedBox(height: DdSpace.s16),
              DdTextField(
                label: l.invReverseReasonLabel,
                controller: _reason,
                autofocus: true,
                maxLength: 200,
                validator: (v) => (v ?? '').trim().isEmpty ? l.invReverseReasonRequired : null,
                onSubmitted: (_) => _submit(),
                counterText: null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
        FilledButton(
          style: ddDangerFilledStyle(context),
          onPressed: _submit,
          child: Text(l.invReverse),
        ),
      ],
    );
  }
}

/// Body of the receipt document ↔ STK-06 (header with status, reversal
/// banner, metric strip, requisites, lines table, actions).
class ReceiptDocumentView extends ConsumerStatefulWidget {
  const ReceiptDocumentView({super.key, required this.receiptId, this.fullPage = false});
  final String receiptId;

  /// Fills a page (phones) instead of sizing to content inside a dialog.
  final bool fullPage;

  @override
  ConsumerState<ReceiptDocumentView> createState() => _ReceiptDocumentViewState();
}

class _ReceiptDocumentViewState extends ConsumerState<ReceiptDocumentView> {
  bool _asking = false; // reversal dialog open: ignore repeated taps
  bool _busy = false; // reversal running
  bool _printing = false;

  Widget _boxed(Widget child) =>
      widget.fullPage ? child : SizedBox(height: 260, child: child);

  @override
  Widget build(BuildContext context) {
    final id = widget.receiptId;
    final receipt = ref.watch(goodsReceiptProvider(id));
    return AsyncView(
      value: receipt,
      onRetry: () => ref.invalidate(goodsReceiptProvider(id)),
      data: (r) {
        if (r == null) {
          return _boxed(
            DdEmptyState(
              kind: DdEmptyKind.error,
              title: context.l10n.invDocNotFound,
              message: context.l10n.invDocNotFoundMessage,
            ),
          );
        }
        final items = ref.watch(goodsReceiptItemsProvider(id));
        return switch (items) {
          AsyncData(:final value) => _content(r, value),
          AsyncError(:final error) => _boxed(
            ErrorView(error: error, onRetry: () => ref.invalidate(goodsReceiptItemsProvider(id))),
          ),
          _ => _boxed(const LoadingView()),
        };
      },
    );
  }

  Widget _content(GoodsReceipt r, List<GoodsReceiptItem> items) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final products = ref.watch(goodsReceiptProductsProvider(r.id)).value ?? const <String, Product>{};
    final suppliers = ref.watch(invSupplierNamesProvider).value ?? const <String, String>{};
    final users = ref.watch(invUserNamesProvider).value ?? const <String, String>{};
    final orderNumber = r.orderId == null ? null : ref.watch(invOrderNumberProvider(r.orderId!)).value;
    final lines = receiptDocLines(items, products);
    // The IMEIs of the phones of each line (phone shops).
    final imeis = ref.watch(imeiOfReceiptProvider(r.id)).value ?? const <String, List<ImeiUnit>>{};
    final supplierName = r.supplierId == null ? null : suppliers[r.supplierId] ?? l.invDeletedSupplier;
    final author = r.userId == null ? null : users[r.userId];
    final reversedBy = r.reversedBy == null ? null : users[r.reversedBy];
    final reversed = r.status == ReceiptStatus.reversed;
    final canReverse = !reversed && (ref.watch(sessionProvider)?.can(Perm.stockOps) ?? false);
    final compact = context.isCompact;
    final source = orderNumber != null
        ? l.invOrderRef(docNo(orderNumber.number, orderNumber.code))
        : (r.orderId != null ? l.invOrder : l.invManualReceipt);

    // Header: «Приход №N» in heading-2 + status pill; date · author under it.
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: DdSpace.s12,
          runSpacing: DdSpace.s4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              l.invReceiptRef(docNo(r.number, r.deviceCode)),
              style: t.heading2.copyWith(
                color: c.textPrimary,
                decoration: reversed ? TextDecoration.lineThrough : null,
              ),
            ),
            ReceiptStatusChip(r.status),
          ],
        ),
        const SizedBox(height: DdSpace.s2),
        Text(
          [formatDateTime(r.createdAt), ?supplierName].join(' · '),
          style: t.bodySm.copyWith(color: c.textSecondary),
        ),
      ],
    );

    // STK-06-receipt-reversed: neutral banner with the reversal details.
    final reversalTitle = [
      l.invReceiptReversed,
      if (r.reversedAt != null) formatDateTime(r.reversedAt!),
      ?reversedBy,
    ].join(' · ');
    final reversal = reversed
        ? DdBanner(
            variant: DdBannerVariant.info,
            title: r.reverseReason != null ? reversalTitle : null,
            message: r.reverseReason != null ? l.invReasonLine(r.reverseReason!) : reversalTitle,
          )
        : null;

    final qtyTotal = lines.fold<double>(0, (s, l) => s + l.item.qty);
    final changed = lines.where((x) => x.priceChanged).length;
    final metrics = DdMetricStrip(
      dense: true,
      metrics: [
        DdMetric(
          label: l.commonAmount,
          value: Money.format(r.total),
          flex: 17,
          valueColor: reversed ? c.textTertiary : null,
        ),
        DdMetric(label: l.invPositionsHeader, value: '${lines.length}'),
        DdMetric(label: l.invUnitsLabel, value: Qty.format(qtyTotal)),
        if (changed > 0) DdMetric(label: l.invPriceChangedLabel, value: '$changed'),
      ],
    );

    // Реквизиты as a key/value list.
    final info = DdCard(
      title: l.invDocRequisites,
      padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s4, DdSpace.s20, DdSpace.s12),
      child: DdKvList(rows: [
        (l.commonDate, formatDateTime(r.createdAt)),
        (l.commonSupplier, supplierName ?? l.invNoSupplier),
        (l.invSupplierInvoice, r.supplierInvoice ?? ''),
        (l.invSource, source),
        if (author != null) (l.invAcceptedBy, author),
        if (r.note != null && r.note!.isNotEmpty) (l.commonComment, r.note!),
      ]),
    );

    final totals = Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border(top: BorderSide(color: c.borderDefault)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: DdSpace.s12,
        runSpacing: DdSpace.s4,
        children: [
          Text(
            l.invTotalsLine('${lines.length}', Qty.format(qtyTotal)),
            style: t.bodySm.copyWith(color: c.textSecondary),
          ),
          Text(
            l.invTotalLine(Money.format(r.total)),
            style: t.heading3.merge(t.numeric).copyWith(color: reversed ? c.textTertiary : c.textPrimary),
          ),
        ],
      ),
    );

    final linesCard = DdListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s12, DdSpace.s16, DdSpace.s12),
            child: Text(l.invPositionsTitle, style: t.heading3.copyWith(color: c.textPrimary)),
          ),
          if (lines.isEmpty)
            Padding(
              padding: const EdgeInsets.all(DdSpace.s16),
              child: Text(l.invNoLinesInDoc, style: t.body.copyWith(color: c.textTertiary)),
            )
          else
            LayoutBuilder(
              builder: (context, box) =>
                  box.maxWidth >= _linesTableMinWidth ? _LinesTable(lines, muted: reversed, imeis: imeis) : _LinesCards(lines, imeis: imeis),
            ),
          totals,
        ],
      ),
    );

    final gutter = compact ? DdSpace.s16 : DdSpace.s24;
    final body = ListView(
      shrinkWrap: !widget.fullPage,
      padding: EdgeInsets.fromLTRB(gutter, DdSpace.s16, gutter, DdSpace.s16),
      children: [
        header,
        if (reversal != null) ...[const SizedBox(height: DdSpace.s16), reversal],
        const SizedBox(height: DdSpace.s16),
        metrics,
        const SizedBox(height: DdSpace.s16),
        info,
        const SizedBox(height: DdSpace.s16),
        linesCard,
      ],
    );

    final printBtn = OutlinedButton.icon(
      onPressed: _printing
          ? null
          : () => _print(r, lines, supplierName: supplierName, order: orderNumber, author: author, reversedBy: reversedBy),
      icon: _printing
          ? const SizedBox.square(dimension: DdSizesTokens.iconSm, child: CircularProgressIndicator(strokeWidth: 2))
          : const DdIcon(DdIcons.printer, size: DdSizesTokens.iconSm),
      label: Text(l.commonPrint),
    );
    final reverseBtn = canReverse
        ? FilledButton.icon(
            style: ddDangerFilledStyle(context),
            onPressed: _busy || _asking ? null : () => _reverse(r, supplierName),
            icon: _busy
                ? SizedBox.square(
                    dimension: DdSizesTokens.iconSm,
                    child: CircularProgressIndicator(strokeWidth: 2, color: c.onDanger),
                  )
                : const DdIcon(DdIcons.undo, size: DdSizesTokens.iconSm),
            label: Text(l.invReverse),
          )
        : null;
    final actions = Padding(
      padding: EdgeInsets.fromLTRB(gutter, DdSpace.s12, gutter, DdSpace.s16),
      child: compact
          ? Row(
              children: [
                Expanded(child: printBtn),
                if (reverseBtn != null) ...[const SizedBox(width: DdSpace.s8), Expanded(child: reverseBtn)],
              ],
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                printBtn,
                if (reverseBtn != null) ...[const SizedBox(width: DdSpace.s8), reverseBtn],
              ],
            ),
    );

    return Column(
      mainAxisSize: widget.fullPage ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(fit: widget.fullPage ? FlexFit.tight : FlexFit.loose, child: body),
        Divider(height: 1, color: c.borderDefault),
        actions,
      ],
    );
  }

  Future<void> _print(
    GoodsReceipt r,
    List<ReceiptDocLine> lines, {
    String? supplierName,
    ParsedDocNo? order,
    String? author,
    String? reversedBy,
  }) async {
    if (_printing) return;
    setState(() => _printing = true);
    await runGuarded(
      context,
      () => printReceiptDocument(
        ref.read(databaseProvider),
        receipt: r,
        lines: lines,
        supplierName: supplierName,
        orderNumber: order?.number,
        orderCode: order?.code,
        authorName: author,
        reversedByName: reversedBy,
      ),
    );
    if (mounted) setState(() => _printing = false);
  }

  Future<void> _reverse(GoodsReceipt r, String? supplierName) async {
    if (_busy || _asking) return;
    setState(() => _asking = true);
    final reason = await askReceiptReversal(context, r, supplierName: supplierName);
    if (!mounted) return;
    setState(() {
      _asking = false;
      _busy = reason != null;
    });
    if (reason == null) return;
    await runGuarded(
      context,
      () => ref
          .read(inventoryRepoProvider)
          .reverseReceipt(r.id, reason: reason, userId: ref.read(sessionProvider)?.user.id),
      success: context.l10n.invReversedToast(docNo(r.number, r.deviceCode)),
    );
    if (mounted) setState(() => _busy = false);
  }
}

String _priceText(ReceiptDocLine l, AppLocalizations t) => l.priceChanged
    ? (l.item.oldPrice == null
          ? Money.format(l.item.newPrice!)
          : t.invPriceWas(Money.format(l.item.newPrice!), Money.format(l.item.oldPrice!)))
    : '—';

/// Fixed numeric columns of [_LinesTable] plus row padding take ~620 px;
/// below this width «Товар» would get under ~200 px and the cards layout is
/// used instead.
const _linesTableMinWidth = 820.0;

const double _wNo = 32;
const double _wQty = 100;
const double _wCost = 120;
const double _wSum = 130;
const double _wRetail = 160;

/// Read-only lines (`dd-table`): № | Товар | Кол-во | Цена | Сумма |
/// Розничная («было X» under a changed price).
class _LinesTable extends StatelessWidget {
  const _LinesTable(this.lines, {this.muted = false, this.imeis = const {}});
  final List<ReceiptDocLine> lines;

  /// Receipt line id → its phones (IMEI units).
  final Map<String, List<ImeiUnit>> imeis;

  /// Reversed document: amounts in `textTertiary`.
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DdTableHeadRow(
          leadingWidth: _wNo,
          cells: [
            DdHeadCell(l.commonProduct),
            DdHeadCell(l.invQtyShort, width: _wQty, numeric: true),
            DdHeadCell(l.invPurchasePrice, width: _wCost, numeric: true),
            DdHeadCell(l.commonAmount, width: _wSum, numeric: true),
            DdHeadCell(l.invNewRetailPrice, width: _wRetail, numeric: true),
          ],
        ),
        for (var i = 0; i < lines.length; i++)
          DdTableRow(
            divider: i < lines.length - 1,
            children: [
              SizedBox(
                width: _wNo,
                child: Text('${i + 1}', style: t.numeric.copyWith(color: c.textTertiary)),
              ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(lines[i].name,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: t.body.copyWith(color: c.textPrimary)),
                  if (imeis[lines[i].item.id] case final units?) _ImeiList(units),
                ]),
              ),
              DdNumCell(Qty.format(lines[i].item.qty, lines[i].unit), width: _wQty),
              DdNumCell(Money.format(lines[i].item.unitCost), width: _wCost, color: muted ? c.textTertiary : null),
              DdNumCell(Money.format(lines[i].total), width: _wSum, strong: true, color: muted ? c.textTertiary : null),
              // New price and «было …» on separate lines so big sums fit.
              DdNumCell(
                lines[i].priceChanged ? Money.format(lines[i].item.newPrice!) : null,
                width: _wRetail,
                sub: lines[i].priceChanged && lines[i].item.oldPrice != null
                    ? l.invWasPrice(Money.format(lines[i].item.oldPrice!))
                    : null,
              ),
            ],
          ),
      ],
    );
  }
}

/// Phone lines (`cp-item`): name, «qty × cost» and the total.
class _LinesCards extends StatelessWidget {
  const _LinesCards(this.lines, {this.imeis = const {}});
  final List<ReceiptDocLine> lines;
  final Map<String, List<ImeiUnit>> imeis;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final t = context.dd.type;
    final sub = t.bodySm.copyWith(color: c.textTertiary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < lines.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${i + 1}. ${lines[i].name}',
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodyStrong.copyWith(color: c.textPrimary)),
                const SizedBox(height: DdSpace.s2),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${Qty.format(lines[i].item.qty, lines[i].unit)} × ${Money.format(lines[i].item.unitCost)}',
                        style: sub,
                      ),
                    ),
                    Text(Money.format(lines[i].total), style: t.numericStrong.copyWith(color: c.textPrimary)),
                  ],
                ),
                if (lines[i].priceChanged) Text(context.l10n.invRetailPriceLine(_priceText(lines[i], context.l10n)), style: sub),
                if (imeis[lines[i].item.id] case final units?) _ImeiList(units),
              ],
            ),
          ),
      ],
    );
  }
}

/// The IMEIs of a line's phones (IMEI 2 after a slash).
class _ImeiList extends StatelessWidget {
  const _ImeiList(this.units);
  final List<ImeiUnit> units;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final t = context.dd.type;
    return Padding(
      padding: const EdgeInsets.only(top: DdSpace.s2),
      child: Text(
        [for (final u in units) u.serialNo2 == null ? u.serialNo : '${u.serialNo} / ${u.serialNo2}']
            .map((x) => context.l10n.imeiCartLine(x))
            .join('\n'),
        key: const ValueKey('receipt-doc-imeis'),
        style: t.monoSm.copyWith(color: c.textSecondary),
      ),
    );
  }
}
