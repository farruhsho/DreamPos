// Return wizard: pick items/qty, see the exact refund, choose refund method,
// restock toggle, reason. Calls SaleService.returnItems.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/doc_number.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../domain/posting/command_context.dart';
import '../../modules/m06_stock/application/imei_providers.dart' show imeiOfSaleProvider;
import '../../modules/m08_pos/domain/sale_service.dart';
import '../../l10n/l10n.dart';
import '../../modules/m09_returns/domain/sales_logic.dart';
import '../../modules/m08_pos/data/sales_queries.dart';
import '../../core/permissions.dart';
import '../../modules/m14_shifts/application/providers.dart';
import '../../app/approval_dialog.dart';
import 'sales_ui.dart';
import '../../modules/m08_pos/application/providers.dart';

/// Opens the wizard (dialog on wide screens, full-screen page on phones).
/// Returns the created [Return] or null if cancelled.
Future<Return?> showReturnWizard(BuildContext context, SaleDetail detail) {
  final title = context.l10n.salesReturnWizardTitle(docNo(detail.sale.number, detail.sale.deviceCode));
  if (context.isCompact) {
    return Navigator.of(context).push<Return>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: ReturnWizard(detail: detail),
        ),
      ),
    );
  }
  return showFormDialog<Return>(
    context,
    title: title,
    // two columns (items | summary and settings, POS-45) from 1100 px
    width: MediaQuery.sizeOf(context).width >= 1100 ? 960 : 780,
    child: ReturnWizard(detail: detail),
  );
}

class ReturnWizard extends ConsumerStatefulWidget {
  const ReturnWizard({super.key, required this.detail, this.now});
  final SaleDetail detail;

  /// For tests.
  final DateTime? now;

  @override
  ConsumerState<ReturnWizard> createState() => _ReturnWizardState();
}

class _ReturnWizardState extends ConsumerState<ReturnWizard> {
  /// Command id of this dialog (plan_engine §7): kept across retries, so a
  /// repeated press finds the document the first one posted.
  final _commandId = newId();
  late final List<SaleItem> _items = widget.detail.items.where((i) => availableToReturn(i) > 1e-9).toList();
  late final Map<String, TextEditingController> _ctl = {
    for (final i in _items)
      i.id: TextEditingController(text: _items.length == 1 ? Qty.format(availableToReturn(i)) : '0'),
  };
  late final List<Return> _earlier = [for (final r in widget.detail.returns) r.ret];
  late String _method = defaultRefundMethod(widget.detail.payments,
      hasCustomer: widget.detail.customer != null, returns: _earlier, total: previewRefund(_items, _selection));

  /// Grants POS-13 issued while this wizard is open (kept for a retry).
  final _grants = <String>[];

  /// Cash expected in the drawer of the current shift (D-010), loaded once
  /// per shift; null until known.
  int? _drawerCash;
  String? _drawerShiftId;

  Future<void> _loadDrawer(String shiftId) async {
    _drawerShiftId = shiftId;
    try {
      final r = await ref.read(shiftServiceProvider).report(shiftId);
      if (mounted && _drawerShiftId == shiftId) setState(() => _drawerCash = r.expectedCash);
    } catch (_) {
      // unknown: the return itself checks the drawer (§22 #2(d))
    }
  }

  /// Why [method] cannot refund [total] now (POS-45), or null.
  String? _blocked(String method, int total, Shift? shift, AppLocalizations l) {
    final d = widget.detail;
    switch (method) {
      case 'cash':
        if (shift == null) return l.salesNoShiftNoCash;
        final cash = _drawerCash;
        if (cash != null && total > cash) {
          final show = ref.read(sessionProvider)?.can(Perm.openCloseShift) ?? false;
          return show ? l.salesRefundCashShortAmount(Money.format(cash < 0 ? 0 : cash)) : l.salesRefundCashShort;
        }
      case 'debt':
        final debt = d.customer?.debtBalance ?? 0;
        if (total > (debt < 0 ? 0 : debt)) return l.salesRefundDebtOver(Money.format(debt < 0 ? 0 : debt));
    }
    return null;
  }
  bool _restock = true;
  final _reason = TextEditingController();
  bool _busy = false;
  bool _triedSubmit = false;

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    _reason.dispose();
    super.dispose();
  }

  double? _parse(String s) => QtyField.parse(s.isEmpty ? '0' : s);

  /// Validation message for a line or null.
  String? _lineError(SaleItem it) {
    final q = _parse(_ctl[it.id]!.text);
    final l = context.l10n;
    if (q == null || q < 0) return l.commonEnterNumber;
    final avail = availableToReturn(it);
    if (q > avail + 1e-9) return l.salesNotMore(Qty.format(avail));
    if (!Qty.isFractional(widget.detail.unitOf(it)) && q != q.roundToDouble()) return l.salesIntegerOnly;
    return null;
  }

  Map<String, double> get _selection => {
    for (final it in _items)
      if (_lineError(it) == null && (_parse(_ctl[it.id]!.text) ?? 0) > 0) it.id: Qty.round(_parse(_ctl[it.id]!.text)!),
  };

  void _setQty(SaleItem it, double q) {
    final avail = availableToReturn(it);
    final v = q.clamp(0, avail).toDouble();
    setState(() => _ctl[it.id]!.text = Qty.format(v));
  }

  void _all() {
    for (final it in _items) {
      _ctl[it.id]!.text = Qty.format(availableToReturn(it));
    }
    setState(() {});
  }

  void _none() {
    for (final it in _items) {
      _ctl[it.id]!.text = '0';
    }
    setState(() {});
  }

  Future<void> _submit() async {
    if (_busy) return; // Enter / Ctrl+Enter / double click while confirming or saving
    setState(() => _triedSubmit = true);
    final d = widget.detail;
    final l = context.l10n;
    final sel = _selection;
    final hasErrors = _items.any((i) => _lineError(i) != null);
    if (hasErrors) return showError(context, l.salesCheckQty);
    if (sel.isEmpty) return showError(context, l.salesSelectItems);
    if (_reason.text.trim().isEmpty) return showError(context, l.salesEnterReason);
    final shift = ref.read(currentShiftProvider).value;
    if (_method == 'cash' && shift == null) {
      return showError(context, l.salesOpenShiftForCash);
    }
    final total = previewRefund(_items, sel);
    final blocked = _blocked(_method, total, shift, l);
    if (blocked != null) return showError(context, blocked);
    setState(() => _busy = true);
    final ok = await confirm(
      context,
      title: l.salesConfirmReturnTitle,
      message: l.salesConfirmReturnMessage(
        paymentMethodLabel(_method, l),
        Money.format(total),
        '${sel.length}',
        _restock ? l.salesRestockYes : l.salesRestockNo,
      ),
      ok: l.salesDoReturn,
    );
    if (!mounted) return;
    if (!ok) {
      setState(() => _busy = false);
      return;
    }
    try {
      final session = ref.read(sessionProvider)!;
      // The same command id across attempts; a cashier without the key (or
      // over the limit, or another method) gets POS-13: one manager PIN for
      // every basis, then the return is posted with the grants (§22 #14).
      final ret = await runWithApproval<Return>(
        context,
        ref,
        approvalIds: [..._grants],
        onGranted: _grants.addAll,
        run: (ids) => ref
            .read(saleServiceProvider)
            .returnItems(
              saleId: d.sale.id,
              lines: [for (final e in sel.entries) ReturnLineInput(e.key, e.value)],
              refundMethod: _method,
              userId: session.user.id,
              shiftId: shift?.id,
              reason: _reason.text.trim(),
              restock: _restock,
              ctx: CommandContext(Actor.user(session.user.id), commandId: _commandId, approvalIds: ids),
            ),
      );
      if (!mounted) return;
      if (ret == null) {
        setState(() => _busy = false);
        return;
      }
      Navigator.of(context).pop(ret);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.detail;
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final l = context.l10n;
    final now = widget.now ?? DateTime.now();
    final expired = returnPeriodExpired(d.sale, ref.watch(settingProvider('return_days')), now);
    final shift = ref.watch(currentShiftProvider).value;
    final sel = _selection;
    final total = previewRefund(_items, sel);
    final fully = d.items.every((i) => (availableToReturn(i) - (sel[i.id] ?? 0)).abs() < 1e-9);
    final claw = d.customer == null ? 0 : previewBonusClawback(d.sale, total, fully: fully);
    // POS-45: the methods in a stable order, with what each may refund
    // without an approval (§22 #2(a)); gift card only when one card paid.
    final byMethod = {
      for (final o in refundOptions(d.payments, _earlier, hasCustomer: d.customer != null, total: total)) o.method: o,
    };
    final options = [
      for (final m in refundMethodOptions(hasCustomer: d.customer != null, payments: d.payments))
        if (byMethod.containsKey(m)) byMethod[m]!,
    ];
    final canRefund = ref.watch(sessionProvider)?.can(Perm.refund) ?? false;
    if (shift != null && shift.id != _drawerShiftId) _loadDrawer(shift.id);
    // the gift card drops out when the amount grows over what it paid
    if (!byMethod.containsKey(_method) && options.isNotEmpty) _method = options.first.method;
    final methodBlock = _blocked(_method, total, shift, l);
    final cashBlocked = methodBlock != null;

    if (_items.isEmpty) {
      return DdEmptyState(title: l.salesAllReturned);
    }

    Widget sectionTitle(String text) => Text(text, style: t.heading3.copyWith(color: c.textPrimary));

    final totalFigure = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        Money.format(total),
        key: const Key('return-total'),
        style: t.kpi.copyWith(color: c.textPrimary),
      ),
    );

    // ---------------- items (left column)
    final items = <Widget>[
      if (expired != null) ...[
        DdBanner(
          variant: DdBannerVariant.danger,
          message: l.salesReturnExpiredBanner(expired, formatDate(d.sale.createdAt)),
        ),
        const SizedBox(height: DdSpace.s12),
      ],
      if (d.payments.isNotEmpty) ...[
        Text(
          l.salesPaidList(
            d.payments.map((p) => '${paymentMethodLabel(p.method, l)} ${Money.format(p.amount)}').join(', '),
          ),
          style: t.body.copyWith(color: c.textTertiary),
        ),
        const SizedBox(height: DdSpace.s12),
      ],
      Row(
        children: [
          Expanded(child: sectionTitle(l.salesWhatToReturn)),
          Flexible(
            flex: 2,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: DdSpace.s8,
              runSpacing: DdSpace.s4,
              children: [
                SalesButton(
                  variant: SalesButtonVariant.ghost,
                  size: DdButtonSize.sm,
                  label: l.commonReset,
                  onPressed: _none,
                ),
                SalesButton(size: DdButtonSize.sm, label: l.salesReturnAll, onPressed: _all),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: DdSpace.s8),
      DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final it in _items) _line(it)],
        ),
      ),
    ];

    // ---------------- settings (right column / below the items)
    final settings = <Widget>[
      Text(l.salesHowToRefund, style: t.bodyStrong.copyWith(color: c.textPrimary)),
      const SizedBox(height: DdSpace.s8),
      for (final o in options) ...[
        _MethodOption(
          key: Key('refund-${o.method}'),
          label: paymentMethodLabel(o.method, l),
          detail: [
            if (o.refundable > 0) l.salesRefundableAmount(Money.format(o.refundable)),
            if (o.needsApproval && !canRefund) l.salesRefundWithPin,
          ].join(' · '),
          blocked: _blocked(o.method, total, shift, l) != null,
          selected: _method == o.method,
          onTap: () => setState(() => _method = o.method),
        ),
        const SizedBox(height: DdSpace.s6),
      ],
      Text(
        methodBlock ?? refundMethodHint(_method, l),
        key: const Key('refund-hint'),
        style: t.bodySm.copyWith(color: cashBlocked ? c.dangerText : c.textTertiary),
      ),
      if (!canRefund) ...[
        const SizedBox(height: DdSpace.s8),
        DdBanner(variant: DdBannerVariant.info, message: l.salesReturnPinNext),
      ],
      const SizedBox(height: DdSpace.s12),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _restock,
        onChanged: (v) => setState(() => _restock = v),
        title: Text(l.salesRestockTitle, style: t.bodyStrong.copyWith(color: c.textPrimary)),
        subtitle: Text(
          _restock ? l.salesRestockOn : l.salesRestockOff,
          style: t.bodySm.copyWith(color: c.textTertiary),
        ),
      ),
      const SizedBox(height: DdSpace.s12),
      Text(l.commonReason, style: t.bodyStrong.copyWith(color: c.textPrimary)),
      const SizedBox(height: DdSpace.s8),
      Wrap(
        spacing: DdSpace.s8,
        runSpacing: DdSpace.s8,
        children: [
          for (final (i, r) in quickReturnReasons(l).indexed)
            ActionChip(
              label: Text(r),
              labelStyle: t.body.copyWith(color: c.textPrimary),
              side: BorderSide(color: c.borderDefault),
              backgroundColor: c.surface,
              onPressed: () => setState(() {
                _reason.text = i == quickReasonOther ? '' : r;
                if (i == quickReasonDefect) _restock = false;
              }),
            ),
        ],
      ),
      const SizedBox(height: DdSpace.s12),
      DdTextField(
        controller: _reason,
        label: l.salesReasonLabel,
        errorText: _triedSubmit && _reason.text.trim().isEmpty ? l.salesReasonRequired : null,
        textInputAction: TextInputAction.done,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _busy || expired != null ? null : _submit(),
      ),
      if (claw > 0) ...[
        const SizedBox(height: DdSpace.s12),
        DdBanner(variant: DdBannerVariant.info, message: l.salesBonusClawback(Money.format(claw))),
      ],
    ];

    SalesButton submit({bool block = false}) => SalesButton(
      variant: SalesButtonVariant.primary,
      size: DdButtonSize.lg,
      icon: DdIcons.undo,
      block: block,
      loading: _busy,
      label: l.salesDoReturn,
      onPressed: _busy || expired != null || sel.isEmpty || cashBlocked ? null : _submit,
    );

    Widget footer({required bool withTotal}) => Container(
      padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s12, DdSpace.s24, DdSpace.s16),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
      child: LayoutBuilder(
        builder: (context, box) {
          final figure = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l.salesToRefund, style: t.label.copyWith(color: c.textSecondary)),
              // Scales down instead of wrapping next to a long button label (uz/ky).
              totalFigure,
            ],
          );
          // phone: the amount above a full-width button
          if (withTotal && box.maxWidth < 440) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [figure, const SizedBox(height: DdSpace.s8), submit(block: true)],
            );
          }
          return Row(
            children: [
              Expanded(child: withTotal ? figure : const SizedBox.shrink()),
              const SizedBox(width: DdSpace.s12),
              submit(),
            ],
          );
        },
      ),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
          if (!_busy && expired == null) _submit();
        },
      },
      child: LayoutBuilder(
        builder: (context, box) {
          final twoCols = box.maxWidth >= 860;
          if (!twoCols) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s24, DdSpace.s16),
                    shrinkWrap: true,
                    children: [
                      ...items,
                      const SizedBox(height: DdSpace.s20),
                      ...settings,
                    ],
                  ),
                ),
                footer(withTotal: true),
              ],
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s20, DdSpace.s16),
                        shrinkWrap: true,
                        children: items,
                      ),
                    ),
                    SizedBox(
                      width: 380,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(0, DdSpace.s8, DdSpace.s24, DdSpace.s16),
                        child: Container(
                          padding: const EdgeInsets.all(DdSpace.s20),
                          decoration: BoxDecoration(
                            color: c.surface2,
                            borderRadius: DdRadius.borderLg,
                            border: Border.all(color: c.borderSubtle),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(l.salesToRefund, style: t.label.copyWith(color: c.textSecondary)),
                              totalFigure,
                              const SizedBox(height: DdSpace.s16),
                              ...settings,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              footer(withTotal: false),
            ],
          );
        },
      ),
    );
  }

  Widget _line(SaleItem it) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final l = context.l10n;
    final unit = widget.detail.unitOf(it);
    final avail = availableToReturn(it);
    final err = _lineError(it);
    final q = err == null ? (_parse(_ctl[it.id]!.text) ?? 0) : 0.0;
    final refund = err == null ? previewLineRefund(it, q) : 0;
    const step = 1.0;
    // The phone of an IMEI line: the return picks which phone comes back.
    final imei = (ref.watch(imeiOfSaleProvider(it.saleId)).value ?? const {})[it.id];

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(it.productName, style: t.bodyStrong.copyWith(color: c.textPrimary)),
        if (imei != null)
          Text(
            [l.imeiCartLine(imei.serialNo), if (imei.serialNo2 != null) l.imeiSecondOf(imei.serialNo2!)].join(' · '),
            key: ValueKey('return-imei-${it.id}'),
            style: t.monoSm.copyWith(color: c.textSecondary),
          ),
        Text(
          [
            l.salesBought(Qty.format(it.qty, unit, l)),
            if (it.returnedQty > 0) l.salesReturnedQty(Qty.format(it.returnedQty, unit, l)),
            l.salesPaidAmount(Money.format(it.total)),
          ].join(' · '),
          style: t.bodySm.copyWith(color: c.textTertiary),
        ),
      ],
    );
    Widget stepButton(DdIconData icon, String tooltip, VoidCallback? onPressed) => SizedBox.square(
      dimension: DdSizesTokens.controlLg,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        icon: DdIcon(icon, size: DdSizesTokens.iconMd),
      ),
    );
    // `dd-qty`: bordered group «− value +»; the helper / error sit below it.
    final stepper = Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: DdRadius.borderLg,
            border: Border.all(color: err != null ? c.dangerText : c.borderStrong),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              stepButton(DdIcons.minus, l.salesLess, q <= 0 ? null : () => _setQty(it, q - step)),
              Container(
                width: 64,
                height: DdSizesTokens.controlLg,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border.symmetric(vertical: BorderSide(color: c.borderSubtle)),
                ),
                child: TextField(
                  key: Key('qty-${it.id}'),
                  controller: _ctl[it.id],
                  textAlign: TextAlign.center,
                  style: t.numericStrong.copyWith(color: c.textPrimary),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  decoration: const InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(horizontal: DdSpace.s4, vertical: DdSpace.s8),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              stepButton(DdIcons.plus, l.salesMore, q >= avail - 1e-9 ? null : () => _setQty(it, q + step)),
            ],
          ),
        ),
        const SizedBox(height: DdSpace.s2),
        SizedBox(
          width: DdSizesTokens.controlLg * 2 + 64,
          child: Text(
            err ?? l.salesOfQty(Qty.format(avail)),
            textAlign: TextAlign.center,
            maxLines: 2,
            style: t.caption.copyWith(color: err != null ? c.dangerText : c.textTertiary),
          ),
        ),
      ],
    );
    final amount = SizedBox(
      width: 110,
      child: Text(
        refund > 0 ? Money.format(refund) : '—',
        textAlign: TextAlign.right,
        style: t.numericStrong.copyWith(color: refund > 0 ? c.textPrimary : c.textTertiary),
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth < 520) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                info,
                const SizedBox(height: DdSpace.s8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [stepper, const Spacer(), Padding(padding: const EdgeInsets.only(top: DdSpace.s12), child: amount)],
                ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Padding(padding: const EdgeInsets.only(top: DdSpace.s4), child: info)),
              const SizedBox(width: DdSpace.s12),
              stepper,
              const SizedBox(width: DdSpace.s12),
              Padding(padding: const EdgeInsets.only(top: DdSpace.s12), child: amount),
            ],
          );
        },
      ),
    );
  }
}

/// Refund method as a radio card (`dd-list-item` + `dd-radio`).
class _MethodOption extends StatelessWidget {
  const _MethodOption({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.detail = '',
    this.blocked = false,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// What the method may refund, and whether it needs a manager PIN.
  final String detail;

  /// The method cannot refund this amount now (no cash, debt too small):
  /// still selectable, the reason shows under the list and the submit stays
  /// off.
  final bool blocked;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      child: Material(
        color: selected ? c.primarySubtle : c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: DdRadius.borderLg,
          side: BorderSide(color: selected ? c.primary : c.borderDefault),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: const RoundedRectangleBorder(borderRadius: DdRadius.borderLg),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
            child: Row(
              children: [
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.surface,
                    border: Border.all(color: selected ? c.primary : c.borderStrong, width: selected ? 6 : 1.5),
                  ),
                ),
                const SizedBox(width: DdSpace.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: t.bodyStrong.copyWith(
                            color: blocked ? c.textTertiary : (selected ? c.primaryText : c.textPrimary)),
                      ),
                      if (detail.isNotEmpty) Text(detail, style: t.caption.copyWith(color: c.textTertiary)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
