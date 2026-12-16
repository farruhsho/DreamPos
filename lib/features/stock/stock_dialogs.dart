// Quick per-product dialogs used from the stock overview: receipt (STK-07),
// write-off (STK-16), manual correction (STK-17) and movement history
// (STK-03 compact table), plus the shared movement row and table.
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/product_hooks.dart';
import '../../core/widgets/widgets.dart';
import '../../domain/posting/command_context.dart';
import '../../modules/m06_stock/application/imei_providers.dart';
import '../../modules/m06_stock/application/inventory_logic.dart';
import '../../modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;
import 'imei_capture.dart';
import 'receipt_document.dart';
import 'stock_ui.dart';
import '../../l10n/l10n.dart';
import '../../modules/m06_stock/application/providers.dart';

String? _uid(WidgetRef ref) => ref.read(sessionProvider)?.user.id;

/// Stock pill of a product box: out → neutral, low → warning, negative →
/// danger; otherwise the current stock as text.
Widget _stockPill(BuildContext context, Product p) {
  final l = context.l10n;
  final c = context.dd.colors;
  final qty = Qty.format(p.stockQty, p.unit);
  if (isNegative(p)) return DdStatusPill(label: '${l.invFilterNegative} · $qty', tone: DdTone.danger);
  if (isOut(p)) return DdStatusPill(label: l.invFilterOut, tone: DdTone.neutral);
  if (isLow(p)) return DdStatusPill(label: '${l.invFilterLow} · $qty', tone: DdTone.warning);
  return Text(qty, style: context.dd.type.numericStrong.copyWith(color: c.textPrimary));
}

String _productSub(AppLocalizations l, Product p) => [
  if (p.sku != null) l.invSkuShort(p.sku!),
  ?p.barcode,
].join(' · ');

/// Quick receipt of one product (manual, no supplier debt).
Future<void> showQuickReceiptDialog(BuildContext context, Product p) =>
    showFormDialog<void>(context, title: context.l10n.invQuickReceiptTitle(p.name), width: 480, child: _QuickReceipt(p));

/// STK-07: product box with a stock pill, quantity and cost side by side,
/// a live summary and the post button.
class _QuickReceipt extends ConsumerStatefulWidget {
  const _QuickReceipt(this.p);
  final Product p;
  @override
  ConsumerState<_QuickReceipt> createState() => _QuickReceiptState();
}

class _QuickReceiptState extends ConsumerState<_QuickReceipt> {
  final _key = GlobalKey<FormState>();
  final _qty = TextEditingController();
  late int? _cost = widget.p.costPrice;
  bool _busy = false;
  /// Command id of this form (plan_engine §7): kept across retries, so a
  /// repeated press finds the document the first one posted.
  final _commandId = newId();

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_key.currentState!.validate()) return;
    setState(() => _busy = true);
    final q = QtyField.parse(_qty.text)!;
    // Phones of a phone shop: their IMEIs (or «Без IMEI», audited).
    final imei = await _askImeis(q);
    if (!mounted) return;
    if (imei == null) {
      setState(() => _busy = false);
      return;
    }
    PostedReceipt? posted;
    final ok = await runGuarded(
      context,
      () async => posted = await ref
          .read(inventoryRepoProvider)
          .postReceiptDoc(
            lines: [
              ReceiptLine(
                product: widget.p,
                qty: q,
                unitCost: _cost ?? widget.p.costPrice,
                imeis: imei.imeis,
                imeiSkipped: imei.skipped,
              ),
            ],
            userId: _uid(ref),
            ctx: CommandContext.of(_uid(ref), commandId: _commandId),
          ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      // Toast on the page behind the dialog so «Открыть» outlives it.
      final page = Navigator.of(context).context;
      Navigator.pop(context);
      if (posted != null && page.mounted) {
        showReceiptPosted(page, posted!, details: '${widget.p.name}: ${Qty.format(q, widget.p.unit)}');
      }
    }
  }

  /// The IMEIs of the [q] phones received (phone shops; nothing asked
  /// otherwise); null when cancelled or incomplete (told).
  Future<ImeiCaptureResult?> _askImeis(double q) async {
    final p = widget.p;
    final tracked = await ref.read(imeiLookupProvider).isTracked(p.id);
    if (!mounted) return null;
    final prompt = ImeiRules.atReceipt(
      phoneShop: ref.read(phoneShopProvider),
      tracked: tracked,
      looksLikePhone: ref.read(phoneNameReaderProvider)?.call(p.name) != null,
    );
    if (prompt == ImeiPrompt.none || q < 1 || q != q.roundToDouble()) return const ImeiCaptureResult([]);
    final l = context.l10n;
    final r = await showImeiCapture(
      context,
      productName: p.name,
      productId: p.id,
      total: q.round(),
      allowSkip: true,
      skipHint: l.imeiReceiptSkipHint,
      check: imeiStockCheck(ref, p.id),
    );
    if (r == null || !mounted) return null;
    if (!r.skipped && r.imeis.length != q.round() && (tracked || r.imeis.isNotEmpty)) {
      showError(context, l.errImeiCountMismatch(p.name, '${r.imeis.length}', Qty.format(q)));
      return null;
    }
    return r;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final p = widget.p;
    final canCost = ref.watch(sessionProvider)?.can(Perm.viewCost) ?? false;
    final qtyField = QtyField(controller: _qty, unit: p.unit, autofocus: true, onSubmitted: (_) => _save());
    final costField = MoneyField(
      label: l.invUnitCostRequired,
      initial: p.costPrice,
      required: true,
      onChanged: (v) => setState(() => _cost = v),
      onSubmitted: (_) => _save(),
    );
    return Form(
      key: _key,
      child: Padding(
        padding: const EdgeInsets.all(DdSpace.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DdProductBox(
              title: p.name,
              sub: [_productSub(l, p), l.invCurrentStock(Qty.format(p.stockQty, p.unit))]
                  .where((s) => s.isNotEmpty)
                  .join(' · '),
              trailing: _stockPill(context, p),
            ),
            const SizedBox(height: DdSpace.s16),
            if (canCost)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: qtyField),
                  const SizedBox(width: DdSpace.s12),
                  Expanded(child: costField),
                ],
              )
            else
              qtyField,
            const SizedBox(height: DdSpace.s16),
            // Live summary (presentational): receipt total and stock after.
            ListenableBuilder(
              listenable: _qty,
              builder: (context, _) {
                final q = QtyField.parse(_qty.text);
                final valid = q != null && q > 0;
                return DdSummaryBox(
                  child: DdKvList(
                    strongLast: !canCost,
                    rows: [
                      if (canCost)
                        (l.invQuickSum, valid ? Money.format(lineValue(q, _cost ?? p.costPrice)) : ''),
                      (l.invQuickAfter, valid ? Qty.format(p.stockQty + q, p.unit) : ''),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: DdSpace.s16),
            FilledButton.icon(
              onPressed: _busy ? null : _save,
              icon: const DdIcon(DdIcons.check, size: DdSizesTokens.iconSm),
              label: Text(l.invPostIn),
            ),
          ],
        ),
      ),
    );
  }
}

/// Write-off form ↔ STK-16; also embedded in the «Списание» tab.
class WriteOffForm extends ConsumerStatefulWidget {
  const WriteOffForm({super.key, this.product, this.onDone, this.pickProduct});
  final Product? product;
  final VoidCallback? onDone;

  /// Opens a product chooser; when null the product is fixed.
  final Future<Product?> Function()? pickProduct;

  @override
  ConsumerState<WriteOffForm> createState() => _WriteOffFormState();
}

class _WriteOffFormState extends ConsumerState<WriteOffForm> {
  final _key = GlobalKey<FormState>();
  final _qty = TextEditingController();
  final _comment = TextEditingController();
  late Product? _p = widget.product;
  /// Index into [writeOffReasonsOf]; the last reason is «Другое».
  int? _reason;
  bool _busy = false;
  /// Command id of this form (plan_engine §7): kept across retries until it
  /// posts, so a repeated press finds the document the first one posted.
  String _commandId = newId();

  /// Command id of each phone's write-off (IMEI unit id → id), kept across
  /// retries like [_commandId].
  final _phoneCommands = <String, String>{};

  @override
  void dispose() {
    _qty.dispose();
    _comment.dispose();
    super.dispose();
  }

  /// The phones written off, by IMEI (a phone shop's product with IMEIs):
  /// their units (each becomes «Списан»); empty when not asked or «Без
  /// IMEI» (the product's phones with IMEIs then show «Возможно, продан»);
  /// null when closed or incomplete (told).
  Future<List<String>?> _askPhones(Product p, double q) async {
    if (!ref.read(phoneShopProvider) || q < 1 || q != q.roundToDouble()) return const [];
    final lookup = ref.read(imeiLookupProvider);
    if (!await lookup.isTracked(p.id) || !mounted) return mounted ? const [] : null;
    final l = context.l10n;
    final r = await showImeiCapture(
      context,
      title: l.invWriteoff,
      productName: p.name,
      productId: p.id,
      total: q.round(),
      hint: l.imeiWriteoffHint,
      allowSkip: true,
      skipHint: l.imeiWriteoffSkipHint,
      check: imeiWriteoffCheck(ref, p.id),
      dualFromProduct: false,
    );
    if (r == null || !mounted) return null;
    if (r.skipped) return const [];
    if (r.imeis.length != q.round()) {
      showError(context, l.errImeiCountMismatch(p.name, '${r.imeis.length}', Qty.format(q)));
      return null;
    }
    final units = [
      for (final pair in r.imeis) (await lookup.find(pair.imei1)).firstWhere((h) => h.unit.productId == p.id).unit.id,
    ];
    // IMEI 1 and IMEI 2 of one phone scanned as two phones: one phone
    // would be written off twice (the dialog refuses it; never post it)
    if (units.toSet().length != units.length) {
      if (mounted) showError(context, l.errImeiCountMismatch(p.name, '${units.toSet().length}', Qty.format(q)));
      return null;
    }
    return units;
  }

  double? get _q => QtyField.parse(_qty.text);

  bool get _isOther => _reason == writeOffReasonsOf(L.current).length - 1;

  String? _reasonText(AppLocalizations l) => _reason == null ? null : writeOffReasonsOf(l)[_reason!];

  Future<void> _choose() async {
    final p = await widget.pickProduct?.call();
    if (p != null) setState(() => _p = p);
  }

  Future<void> _save() async {
    final p = _p;
    final l = context.l10n;
    if (_busy) return;
    if (p == null) {
      showError(context, l.invSelectProduct);
      return;
    }
    if (!_key.currentState!.validate()) return;
    if (_reason == null) {
      showError(context, l.invSpecifyWriteoffReason);
      return;
    }
    if (_isOther && _comment.text.trim().isEmpty) {
      showError(context, l.invDescribeReason);
      return;
    }
    final q = _q!;
    final phones = await _askPhones(p, q);
    if (phones == null || !mounted) return;
    final value = lineValue(q, p.costPrice);
    final ok = await confirm(
      context,
      title: l.invWriteoffConfirmTitle,
      message: l.invWriteoffConfirmMessage(p.name, Qty.format(q, p.unit), Money.format(value), _reasonText(l)!),
      ok: l.invWriteoffAction,
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final reason = [_reasonText(l)!, if (_comment.text.trim().isNotEmpty) _comment.text.trim()].join(': ');
    final done = await runGuarded(
      context,
      () async {
        if (phones.isEmpty) {
          await ref.read(stockServiceProvider).writeOff(
              productId: p.id,
              qty: q,
              reason: reason,
              userId: _uid(ref),
              ctx: CommandContext.of(_uid(ref), commandId: _commandId));
          return;
        }
        // one write-off per phone: the movement −1 and its IMEI event
        for (final unitId in phones) {
          await ref.read(imeiServiceProvider).writeOff(unitId,
              reason: reason,
              userId: _uid(ref),
              ctx: CommandContext.of(_uid(ref), commandId: _phoneCommands.putIfAbsent(unitId, newId)));
        }
      },
      success: l.invWrittenOff(Qty.format(q, p.unit), p.name),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (done) {
        // The next write-off of this form is a new command.
        _commandId = newId();
        _phoneCommands.clear();
        _qty.clear();
        _comment.clear();
        _reason = null;
        if (widget.pickProduct != null) _p = null;
      }
    });
    if (done) widget.onDone?.call();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final reasons = writeOffReasonsOf(l);
    final canCost = ref.watch(sessionProvider)?.can(Perm.viewCost) ?? false;
    // Live product (stock may change while the form is open).
    final live = _p == null ? null : ref.watch(invProductsByIdProvider(InvIds([_p!.id]))).value?[_p!.id] ?? _p;
    final q = _q;
    final picker = widget.pickProduct != null;
    return Form(
      key: _key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Product summary box: tap to choose when the product is not fixed.
          DdProductBox(
            title: live?.name ?? l.invChooseProduct,
            placeholder: live == null,
            sub: live == null
                ? null
                : canCost
                ? l.invStockLineWithCost(Qty.format(live.stockQty, live.unit), Money.format(live.costPrice))
                : l.invStockLine(Qty.format(live.stockQty, live.unit)),
            onTap: picker ? _choose : null,
            trailing: picker
                ? DdIcon(live == null ? DdIcons.search : DdIcons.chevronDown,
                    size: DdSizesTokens.iconSm, color: c.textTertiary)
                : null,
          ),
          const SizedBox(height: DdSpace.s16),
          QtyField(
            controller: _qty,
            unit: live?.unit,
            autofocus: widget.pickProduct == null,
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: DdSpace.s16),
          Text(l.commonReason, style: t.label.copyWith(color: c.textSecondary)),
          const SizedBox(height: DdSpace.s8),
          Wrap(
            spacing: DdSpace.s8,
            runSpacing: DdSpace.s8,
            children: [
              for (final (i, r) in reasons.indexed)
                ddChoiceChip(context, label: r, selected: _reason == i, onSelected: (_) => setState(() => _reason = i)),
            ],
          ),
          const SizedBox(height: DdSpace.s16),
          DdTextField(
            label: _isOther ? l.invCommentRequired : l.commonComment,
            controller: _comment,
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: DdSpace.s16),
          ListenableBuilder(
            listenable: _qty,
            builder: (_, _) {
              final v = (live != null && q != null && q > 0) ? lineValue(q, live.costPrice) : 0;
              final button = FilledButton.icon(
                style: ddDangerFilledStyle(context),
                onPressed: _busy ? null : _save,
                icon: const DdIcon(DdIcons.packageMinus, size: DdSizesTokens.iconSm),
                label: Text(l.invWriteoffAction),
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (canCost) ...[
                    // Summary box: value at cost of the write-off.
                    DdSummaryBox(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
                        child: Text(
                          l.invWriteoffSum(Money.format(v)),
                          style: t.bodyStrong.merge(t.numeric).copyWith(
                            color: v > 0 ? c.moneyNegative : c.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: DdSpace.s12),
                  ],
                  if (context.isCompact) button else Align(alignment: AlignmentDirectional.centerEnd, child: button),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

Future<void> showWriteOffDialog(BuildContext context, Product p) => showFormDialog<void>(
  context,
  title: context.l10n.invWriteoff,
  width: 520,
  child: Builder(
    builder: (c) => SingleChildScrollView(
      padding: const EdgeInsets.all(DdSpace.s24),
      child: WriteOffForm(product: p, onDone: () => Navigator.pop(c)),
    ),
  ),
);

/// Manual correction to an absolute quantity ↔ STK-17: product box,
/// «Было / Станет / Разница», reason and the count hint.
Future<void> showAdjustDialog(BuildContext context, WidgetRef ref, Product p) async {
  final key = GlobalKey<FormState>();
  final qty = TextEditingController(text: Qty.format(p.stockQty));
  final reason = TextEditingController();
  final l = context.l10n;
  var busy = false;
  // Command id of this dialog (plan_engine §7): kept across retries.
  final commandId = newId();
  Future<void> submit(BuildContext c) async {
    if (busy || !key.currentState!.validate()) return;
    final n = QtyField.parse(qty.text)!;
    if (Qty.round(n - p.stockQty) == 0) {
      showError(c, l.invStockUnchanged);
      return;
    }
    // A phone shop's phone with IMEIs: a lower stock does not say which
    // phone left (every phone with an IMEI turns «Возможно, продан»).
    if (n < p.stockQty && ref.read(phoneShopProvider) && await ref.read(imeiLookupProvider).isTracked(p.id)) {
      if (!c.mounted) return;
      final go = await confirm(c,
          title: l.imeiAdjustWarnTitle, message: l.imeiAdjustWarnMessage, ok: l.invAdjustTitle, cancel: l.commonCancel);
      if (!go) return;
    }
    if (!c.mounted) return;
    busy = true;
    final ok = await runGuarded(
      c,
      () => ref
          .read(stockServiceProvider)
          .setStock(
              productId: p.id,
              newQty: n,
              reason: reason.text.trim(),
              userId: ref.read(sessionProvider)?.user.id,
              ctx: CommandContext.of(ref.read(sessionProvider)?.user.id, commandId: commandId)),
      success: l.invStockCorrected,
    );
    busy = false;
    if (ok && c.mounted) Navigator.pop(c);
  }

  await showFormDialog<void>(
    context,
    title: l.invAdjustTitle,
    width: 560,
    child: Builder(
      builder: (c) {
        final dc = c.dd.colors;
        final t = c.dd.type;
        final was = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.invWasLabel, style: t.label.copyWith(color: dc.textSecondary)),
            const SizedBox(height: DdSpace.s6),
            Text(Qty.format(p.stockQty, p.unit), style: t.numericStrong.copyWith(color: dc.textPrimary)),
          ],
        );
        final diff = ListenableBuilder(
          listenable: qty,
          builder: (_, _) {
            final n = QtyField.parse(qty.text);
            final d = n == null ? null : Qty.round(n - p.stockQty);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(l.invDiff, style: t.label.copyWith(color: dc.textSecondary)),
                const SizedBox(height: DdSpace.s6),
                Text(
                  d == null ? '—' : '${d > 0 ? '+' : ''}${Qty.format(d, p.unit)}',
                  style: t.numericStrong.copyWith(
                    color: d == null || d == 0
                        ? dc.textTertiary
                        : d < 0
                        ? dc.moneyNegative
                        : dc.moneyPositive,
                  ),
                ),
              ],
            );
          },
        );
        return Form(
          key: key,
          child: Padding(
            padding: const EdgeInsets.all(DdSpace.s24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DdProductBox(
                  title: p.name,
                  sub: l.invBookStock(Qty.format(p.stockQty, p.unit)),
                ),
                const SizedBox(height: DdSpace.s16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 2, child: Padding(padding: const EdgeInsets.only(top: DdSpace.s4), child: was)),
                    const SizedBox(width: DdSpace.s12),
                    Expanded(
                      flex: 3,
                      child: QtyField(
                        controller: qty,
                        label: l.invActualStock,
                        unit: p.unit,
                        allowZero: true,
                        autofocus: true,
                        onSubmitted: (_) => submit(c),
                      ),
                    ),
                    const SizedBox(width: DdSpace.s12),
                    Expanded(flex: 2, child: Padding(padding: const EdgeInsets.only(top: DdSpace.s4), child: diff)),
                  ],
                ),
                const SizedBox(height: DdSpace.s16),
                DdTextField(
                  label: l.invReasonRequired,
                  controller: reason,
                  validator: (v) => (v ?? '').trim().isEmpty ? l.invSpecifyAdjustReason : null,
                  onSubmitted: (_) => submit(c),
                ),
                const SizedBox(height: DdSpace.s12),
                // `stk-check` hint row.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DdIcon(DdIcons.info, size: DdSizesTokens.iconSm, color: dc.infoText),
                    const SizedBox(width: DdSpace.s8),
                    Expanded(child: Text(l.invUseCountHint, style: t.bodySm.copyWith(color: dc.textSecondary))),
                  ],
                ),
                const SizedBox(height: DdSpace.s16),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FilledButton(onPressed: () => submit(c), child: Text(l.commonSave)),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Last movements of a product (STK-03 compact table).
Future<void> showProductHistoryDialog(BuildContext context, Product p) =>
    showFormDialog<void>(context, title: context.l10n.invHistoryTitle(p.name), width: 720, child: _ProductHistory(p));

final _productMovesProvider = StreamProvider.family<List<StockMovement>, String>((ref, id) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.stockMovements)
        ..where((m) => m.productId.equals(id))
        ..orderBy([(m) => OrderingTerm.desc(m.createdAt)])
        ..limit(200))
      .watch();
});

class _ProductHistory extends ConsumerWidget {
  const _ProductHistory(this.p);
  final Product p;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final numbers = ref.watch(goodsReceiptNumbersProvider).value ?? const <String, String>{};
    // Grows with the history up to 480px instead of always reserving it.
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 480),
      child: AsyncView(
        value: ref.watch(_productMovesProvider(p.id)),
        data: (list) {
          if (list.isEmpty) {
            return SizedBox(height: 240, child: DdEmptyState(title: context.l10n.invNoMovementsYet));
          }
          final rows = [
            for (final m in list) _refRow(context, numbers, m, p.unit),
          ];
          return LayoutBuilder(
            builder: (context, box) => box.maxWidth >= 600
                ? MovementTable(rows: rows, shrinkWrap: true)
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: rows.length,
                    itemBuilder: (context, i) => rows[i].tile(),
                  ),
          );
        },
      ),
    );
  }
}

/// Movement row with its source document («Приход №N») opening on tap.
MovementRow _refRow(BuildContext context, Map<String, String> numbers, StockMovement m, String unit) {
  final reference = movementReference(m, numbers);
  return MovementRow(
    m: m,
    unit: unit,
    reference: reference,
    onTap: reference == null ? null : () => showReceiptDocument(context, m.refId!),
  );
}

/// Colour of a movement quantity: inflow `moneyPositive`, outflow
/// `moneyNegative` (colour follows the sign in stock journals only).
Color movementQtyColor(DdColors c, double qty) =>
    qty > 0 ? c.moneyPositive : (qty < 0 ? c.moneyNegative : c.textTertiary);

/// Data of one movement line for [MovementTile] / [MovementTable].
class MovementRow {
  const MovementRow({
    required this.m,
    required this.unit,
    this.productName,
    this.userName,
    this.reference,
    this.onTap,
  });
  final StockMovement m;
  final String unit;
  final String? productName;
  final String? userName;
  final String? reference;
  final VoidCallback? onTap;

  MovementTile tile({bool showType = true}) => MovementTile(
    m: m,
    unit: unit,
    productName: productName,
    userName: userName,
    reference: reference,
    onTap: onTap,
    showType: showType,
  );
}

/// STK-03 compact table (rows 36): Дата | Тип | [Товар] | Документ |
/// Кол-во ± | [Себест. ед.] | Остаток после | [Сотрудник].
class MovementTable extends StatelessWidget {
  const MovementTable({
    super.key,
    required this.rows,
    this.showProduct = false,
    this.showUser = false,
    this.showCost = false,
    this.showType = true,
    this.showValue = false,
    this.showAfter = true,
    this.shrinkWrap = false,
    this.scrollable = true,
  });
  final List<MovementRow> rows;
  final bool showProduct;
  final bool showUser;
  final bool showCost;
  final bool showType;

  /// Value at cost of the movement (write-off journal).
  final bool showValue;
  final bool showAfter;
  final bool shrinkWrap;

  /// false: rows are laid out in a plain column (inside an outer scroll).
  final bool scrollable;

  static const double _wDate = 132;
  static const double _wType = 128;
  static const double _wQty = 100;
  static const double _wCost = 110;
  static const double _wAfter = 100;
  static const double _wUser = 120;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final sm = t.bodySm;
    Widget fixed(double w, Widget child) => Padding(
          padding: const EdgeInsetsDirectional.only(start: DdSpace.s12),
          child: SizedBox(width: w, child: child),
        );
    Widget row(BuildContext context, int i) {
      final r = rows[i];
      final m = r.m;
      final sign = m.qty > 0 ? '+' : '';
      final doc = r.reference;
      // The reason often repeats the document («Приход №N»): show it once.
      final reason = m.reason != null && m.reason!.isNotEmpty && m.reason != doc ? m.reason! : null;
      return DdTableRow(
        minHeight: DdSizesTokens.rowCompact,
        onTap: r.onTap,
        divider: i < rows.length - 1,
        children: [
          SizedBox(
            width: _wDate,
            child: Text(formatDateTime(m.createdAt),
                maxLines: 1, softWrap: false, style: sm.merge(t.numeric).copyWith(color: c.textSecondary)),
          ),
          if (showType)
            fixed(
              _wType,
              Text(movementLabel(m.type, l),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: t.body.copyWith(color: c.textPrimary)),
            ),
          if (showProduct)
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: DdSpace.s12),
                child: Text(r.productName ?? '',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: t.body.copyWith(color: c.textPrimary)),
              ),
            ),
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: DdSpace.s12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (doc != null)
                    // A tappable document reads as a link with an arrow.
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: doc),
                        if (r.onTap != null)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(start: DdSpace.s4),
                              child: DdIcon(DdIcons.arrowUpRight, size: DdSizesTokens.iconXs, color: c.primaryText),
                            ),
                          ),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodyStrong.copyWith(color: r.onTap != null ? c.primaryText : c.textPrimary),
                    ),
                  if (reason != null || doc == null)
                    Text(reason ?? '—',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: sm.copyWith(color: c.textTertiary)),
                ],
              ),
            ),
          ),
          DdNumCell('$sign${Qty.format(m.qty, r.unit)}', width: _wQty, color: movementQtyColor(c, m.qty)),
          if (showCost) DdNumCell(m.unitCost > 0 ? Money.format(m.unitCost) : null, width: _wCost),
          if (showValue) DdNumCell(Money.format(lineValue(m.qty.abs(), m.unitCost)), width: _wCost),
          if (showAfter) DdNumCell(Qty.format(m.qtyAfter, r.unit), width: _wAfter, strong: true),
          if (showUser)
            fixed(
              _wUser,
              Text(r.userName ?? '—',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: sm.copyWith(color: c.textSecondary)),
            ),
        ],
      );
    }

    final head = DdTableHeadRow(
      cells: [
        DdHeadCell(l.commonDate, width: _wDate - DdSpace.s12),
        if (showType) DdHeadCell(l.invType, width: _wType),
        if (showProduct) DdHeadCell(l.commonProduct, flex: 3),
        DdHeadCell(l.commonDocument, flex: 3),
        DdHeadCell(l.invQtyShort, width: _wQty, numeric: true),
        if (showCost) DdHeadCell(l.commonCost, width: _wCost, numeric: true),
        if (showValue) DdHeadCell(l.commonAmount, width: _wCost, numeric: true),
        if (showAfter) DdHeadCell(l.commonStock, width: _wAfter, numeric: true),
        if (showUser) DdHeadCell(l.commonEmployee, width: _wUser),
      ],
    );
    if (!scrollable) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [head, for (var i = 0; i < rows.length; i++) Builder(builder: (context) => row(context, i))],
      );
    }
    final list = ListView.builder(
      shrinkWrap: shrinkWrap,
      itemCount: rows.length,
      itemBuilder: row,
    );
    return Column(
      mainAxisSize: shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The date column has no start padding in rows: its header cell is
        // 12 px narrower (header cells pad their start by 12).
        head,
        if (shrinkWrap) Flexible(child: list) else Expanded(child: list),
      ],
    );
  }
}

/// One movement as a `cp-item` row: type (or product) with a meta line on
/// the left, the signed quantity and «остаток N» on the right.
class MovementTile extends StatelessWidget {
  const MovementTile({
    super.key,
    required this.m,
    required this.unit,
    this.productName,
    this.userName,
    this.showType = true,
    this.reference,
    this.onTap,
  });
  final StockMovement m;

  /// Source document, e.g. «Приход №12»; shown as a link when [onTap] is set.
  final String? reference;
  final VoidCallback? onTap;

  /// Hide the type label in single-type journals (e.g. write-offs).
  final bool showType;
  final String unit;
  final String? productName;
  final String? userName;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final sign = m.qty > 0 ? '+' : '';
    final details = [
      formatDateTime(m.createdAt),
      if (m.reason != null && m.reason!.isNotEmpty) m.reason!,
      if (m.unitCost > 0 && (m.type == 'receipt' || m.type == 'receipt_reversal')) l.invPriceDetail(Money.format(m.unitCost)),
      ?userName,
    ].join(' · ');
    final title = productName ?? (showType ? movementLabel(m.type, l) : formatDateTime(m.createdAt));
    final sub = t.bodySm.copyWith(color: c.textTertiary);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        child: Container(
          constraints: const BoxConstraints(minHeight: DdSizesTokens.rowPos),
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title,
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodyStrong.copyWith(color: c.textPrimary)),
                    Text.rich(
                      TextSpan(
                        children: [
                          if (showType && productName != null) TextSpan(text: '${movementLabel(m.type, l)} · '),
                          if (reference != null) ...[
                            TextSpan(
                              text: reference,
                              style: t.bodySm.copyWith(
                                color: onTap != null ? c.primaryText : c.textSecondary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const TextSpan(text: ' · '),
                          ],
                          TextSpan(text: details),
                        ],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: sub,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: DdSpace.s12),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('$sign${Qty.format(m.qty, unit)}',
                      style: t.numericStrong.copyWith(color: movementQtyColor(c, m.qty))),
                  Text(l.invStockAfter(Qty.format(m.qtyAfter, unit)), style: t.caption.copyWith(color: c.textTertiary)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
