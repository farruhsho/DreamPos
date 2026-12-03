// «Взаиморасчёты» with a supplier: ledger with running balance, period
// filter, payment cancellation, manual corrections and the reconciliation
// act (акт сверки) as PDF / CSV.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../domain/posting/command_context.dart';
import '../../modules/m06_stock/application/inventory_logic.dart' show goodsReceiptNumbersProvider;
import '../stock/stock_ui.dart';
import '../reports/widgets/report_table_view.dart' show showSavedDialog;
import '../../modules/m07_purchasing/application/purchasing_logic.dart';
import '../../modules/m07_purchasing/application/statement_pdf.dart';
import '../../l10n/l10n.dart';

/// Payment ids with a cancellation in flight (double-tap protection across
/// the ledger and the payments list).
final _cancelling = <String>{};

/// Asks for a mandatory reason and cancels [p]. The dialog stays open on a
/// service error and shows it. Returns true when the payment was cancelled.
Future<bool> cancelSupplierPaymentFlow(BuildContext context, WidgetRef ref, SupplierPayment p) async {
  if (_cancelling.contains(p.id)) return false;
  final canCash = ref.read(sessionProvider)?.can(Perm.cashInOut) ?? false;
  if (!supplierPaymentCancelAllowed(p, canCash: canCash)) {
    showError(context, noCashPermissionText);
    return false;
  }
  _cancelling.add(p.id);
  final l = context.l10n;
  try {
    final r = await showDialog<bool>(
      context: context,
      builder: (_) => ReasonActionDialog(
        title: l.purCancelPaymentTitle(Money.format(p.amount)),
        message:
            l.purCancelPaymentMessage(
              formatDateTime(p.createdAt),
              paymentMethodLabelsOf(l)[p.method] ?? p.method,
            ) +
            (p.method == 'cash' ? '\n${l.purCancelCashHint}' : ''),
        label: l.purCancelReasonLabel,
        ok: l.purCancelPayment,
        destructive: true,
        success: l.purPaymentCancelled(Money.format(p.amount)),
        action: (reason) => ref
            .read(purchasingRepoProvider)
            .cancelSupplierPayment(p.id, reason: reason, userId: ref.read(sessionProvider)?.user.id),
      ),
    );
    return r ?? false;
  } finally {
    _cancelling.remove(p.id);
  }
}

/// Confirmation dialog with a mandatory reason that runs [action] itself:
/// the button is disabled while it runs, errors are shown in the dialog.
class ReasonActionDialog extends StatefulWidget {
  const ReasonActionDialog({
    super.key,
    required this.title,
    required this.message,
    required this.label,
    required this.ok,
    required this.action,
    this.success,
    this.destructive = false,
  });
  final String title;
  final String message;
  final String label;
  final String ok;
  final String? success;
  final bool destructive;
  final Future<void> Function(String reason) action;

  @override
  State<ReasonActionDialog> createState() => _ReasonActionDialogState();
}

class _ReasonActionDialogState extends State<ReasonActionDialog> {
  final _key = GlobalKey<FormState>();
  final _reason = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_key.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.action(_reason.text.trim());
      if (!mounted) return;
      if (widget.success != null) showSuccess(context, widget.success!);
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final t = context.dd.type;
    return AlertDialog(
      icon: widget.destructive ? const DdIconTile(DdIcons.undo, tone: DdTone.danger, size: 48) : null,
      title: Text(widget.title, style: t.heading2.copyWith(color: c.textPrimary)),
      content: Form(
        key: _key,
        child: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(widget.message, style: t.body.copyWith(color: c.textSecondary)),
                const SizedBox(height: DdSpace.s16),
                DdTextField(
                  label: widget.label,
                  controller: _reason,
                  autofocus: true,
                  maxLength: 200,
                  validator: (v) => (v ?? '').trim().isEmpty ? context.l10n.purEnterReason : null,
                  onSubmitted: (_) => _submit(),
                  counterText: null,
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: DdSpace.s8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DdIcon(DdIcons.alertCircle, size: DdSizesTokens.iconSm, color: c.dangerText),
                        const SizedBox(width: DdSpace.s8),
                        Expanded(child: Text(_error!, style: t.bodyStrong.copyWith(color: c.dangerText))),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: Text(context.l10n.commonBack)),
        FilledButton(
          style: widget.destructive ? ddDangerFilledStyle(context) : null,
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox.square(dimension: DdSizesTokens.iconSm, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(widget.ok),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ adjust

/// Manual balance correction (owner/admin). Returns true when posted.
Future<bool> showSupplierAdjustDialog(BuildContext context, Supplier s) async {
  final r = await showFormDialog<bool>(
    context,
    title: context.l10n.purAdjustTitle,
    width: 480,
    child: _AdjustForm(s),
  );
  return r ?? false;
}

class _AdjustForm extends ConsumerStatefulWidget {
  const _AdjustForm(this.s);
  final Supplier s;
  @override
  ConsumerState<_AdjustForm> createState() => _AdjustFormState();
}

class _AdjustFormState extends ConsumerState<_AdjustForm> {
  final _key = GlobalKey<FormState>();
  final _reason = TextEditingController();
  int _sign = 1;
  int? _amount;
  bool _busy = false;
  /// Command id of this form (plan_engine §7): kept across retries, so a
  /// repeated press finds the document the first one posted.
  final _commandId = newId();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_key.currentState!.validate()) return;
    setState(() => _busy = true);
    final delta = _sign * _amount!;
    try {
      await ref
          .read(purchasingRepoProvider)
          .adjustSupplierBalance(
            widget.s.id,
            delta,
            reason: _reason.text.trim(),
            userId: ref.read(sessionProvider)?.user.id,
            ctx: CommandContext.of(ref.read(sessionProvider)?.user.id, commandId: _commandId),
          );
      if (!mounted) return;
      showSuccess(context, context.l10n.purAdjustDone('${delta > 0 ? '+' : '−'}${Money.format(delta.abs())}'));
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      showError(context, e);
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final live = ref.watch(purSupplierProvider(widget.s.id)).value ?? widget.s;
    final after = live.balance + _sign * (_amount ?? 0);
    String bal(int b) => b >= 0 ? l.purOurDebtLowerValue(Money.format(b)) : l.purAdvanceLowerValue(Money.format(-b));
    return Form(
      key: _key,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(DdSpace.s24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // PUR-11 header: warning tile, supplier name and the balance now.
            DdDialogHeading(
              icon: DdIcons.pencil,
              tone: DdTone.warning,
              title: live.name,
              subtitle: l.purNowValue(bal(live.balance)),
            ),
            const SizedBox(height: DdSpace.s16),
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: 1,
                  icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
                  label: Text(l.purIncreaseDebt),
                ),
                ButtonSegment(
                  value: -1,
                  icon: const DdIcon(DdIcons.minus, size: DdSizesTokens.iconSm),
                  label: Text(l.purDecreaseDebt),
                ),
              ],
              selected: {_sign},
              onSelectionChanged: (v) => setState(() => _sign = v.first),
            ),
            const SizedBox(height: DdSpace.s16),
            MoneyField(
              label: l.purAmountRequired,
              required: true,
              allowZero: false,
              autofocus: true,
              onChanged: (v) => setState(() => _amount = v),
            ),
            const SizedBox(height: DdSpace.s12),
            DdTextField(
              label: l.purReasonRequired,
              controller: _reason,
              maxLength: 200,
              hint: l.purAdjustReasonHint,
              validator: (v) => (v ?? '').trim().isEmpty ? l.purEnterAdjustReason : null,
              onSubmitted: (_) => _submit(),
              counterText: null,
            ),
            const SizedBox(height: DdSpace.s8),
            // `pu-sum`: the balance after the correction (live).
            DdSummaryBox(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
                child: Text(
                  l.purAfterAdjust(bal(after)),
                  style: t.bodyStrong.merge(t.numeric).copyWith(color: c.textPrimary),
                ),
              ),
            ),
            const SizedBox(height: DdSpace.s16),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.icon(
                onPressed: _busy ? null : _submit,
                icon: const DdIcon(DdIcons.check, size: DdSizesTokens.iconSm),
                label: Text(l.purPostAdjust),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ ledger view

/// «Взаиморасчёты» tab of the supplier page.
class SupplierLedgerView extends ConsumerStatefulWidget {
  const SupplierLedgerView({super.key, required this.supplierId});
  final String supplierId;
  @override
  ConsumerState<SupplierLedgerView> createState() => _SupplierLedgerViewState();
}

class _SupplierLedgerViewState extends ConsumerState<SupplierLedgerView> {
  LedgerPeriod _period = LedgerPeriod.all;
  DateTimeRange? _range;
  bool _exporting = false;

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
      initialDateRange: _range,
      helpText: context.l10n.purLedgerPeriodHelp,
    );
    if (r != null && mounted) {
      setState(() {
        _range = r;
        _period = LedgerPeriod.custom;
      });
    }
  }

  Future<void> _export(String action, StatementData d) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      switch (action) {
        case 'print':
          await runGuarded(context, () => printStatement(d));
        case 'share':
          await runGuarded(context, () => shareStatement(d));
        case 'csv':
          String? path;
          final ok = await runGuarded(context, () async => path = await saveStatementCsv(d));
          if (ok && mounted && path != null) await showSavedDialog(context, path!);
        case 'copy':
          await runGuarded(
            context,
            () => Clipboard.setData(ClipboardData(text: d.toCsv())),
            success: context.l10n.purActCopied,
          );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.supplierId;
    final l = context.l10n;
    final supplier = ref.watch(purSupplierProvider(id)).value;
    final numbers = ref.watch(goodsReceiptNumbersProvider).value ?? const <String, String>{};
    final payments = <String, SupplierPayment>{
      for (final p in ref.watch(purSupplierPaymentsProvider(id)).value ?? const <SupplierPayment>[]) p.id: p,
    };
    final canAdjust = ref.watch(sessionProvider)?.can(Perm.manageSettings) ?? false;
    final canCash = ref.watch(sessionProvider)?.can(Perm.cashInOut) ?? false;
    String op(SupplierLedgerEntry e) => supplierLedgerOperation(e, receiptNumbers: numbers, payments: payments);
    return AsyncView(
      value: ref.watch(purSupplierLedgerProvider(id)),
      onRetry: () => ref.invalidate(purSupplierLedgerProvider(id)),
      data: (entries) {
        final range = ledgerPeriodRange(_period, first: _range?.start, last: _range?.end);
        final st = SupplierStatement.of(entries, from: range.from, to: range.to);
        final data = supplier == null
            ? null
            : StatementData(
                supplier: supplier,
                statement: st,
                from: range.from,
                to: range.to,
                operation: op,
                settings: ref.watch(settingsProvider).value ?? const {},
              );
        final c = context.dd.colors;
        // Toolbar (`dd-filterbar`): period chips, then a ghost «Корректировка»
        // and the «Акт сверки» menu button.
        final buttons = Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s8,
          children: [
            if (canAdjust && supplier != null)
              TextButton.icon(
                onPressed: () => showSupplierAdjustDialog(context, supplier),
                icon: const DdIcon(DdIcons.pencil, size: DdSizesTokens.iconSm),
                label: Text(l.purLedgerAdjustment),
              ),
            MenuAnchor(
              builder: (context, ctl, _) => OutlinedButton.icon(
                onPressed: data == null || _exporting ? null : () => ctl.isOpen ? ctl.close() : ctl.open(),
                icon: _exporting
                    ? const SizedBox.square(
                        dimension: DdSizesTokens.iconSm,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const DdIcon(DdIcons.fileDown, size: DdSizesTokens.iconSm),
                label: Text(l.purActShort),
              ),
              menuChildren: [
                for (final (action, icon, text) in [
                  ('print', DdIcons.printer, l.purActPrint),
                  ('share', DdIcons.share, l.purActShare),
                  ('csv', DdIcons.fileSpreadsheet, l.purActSaveCsv),
                  ('copy', DdIcons.copy, l.purActCopyCsv),
                ])
                  MenuItemButton(
                    leadingIcon: DdIcon(icon, size: DdSizesTokens.iconSm),
                    onPressed: data == null ? null : () => _export(action, data),
                    child: Text(text),
                  ),
              ],
            ),
          ],
        );
        final header = <Widget>[
          _Totals(st: st),
          const SizedBox(height: DdSpace.s16),
          LayoutBuilder(
            builder: (context, box) {
              final bar = _PeriodBar(
                period: _period,
                range: _range,
                onSelect: (p) => p == LedgerPeriod.custom ? _pickRange() : setState(() => _period = p),
              );
              // The chips scroll sideways, so they share a line with the
              // buttons down to small widths.
              if (box.maxWidth < 520) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [bar, const SizedBox(height: DdSpace.s8), buttons],
                );
              }
              return Row(children: [Expanded(child: bar), const SizedBox(width: DdSpace.s12), buttons]);
            },
          ),
          const SizedBox(height: DdSpace.s12),
        ];
        if (entries.isEmpty || (st.rows.isEmpty && st.opening == 0)) {
          return ListView(
            children: [
              ...header,
              DdEmptyState(
                title: entries.isEmpty ? l.purLedgerEmpty : l.purLedgerEmptyPeriod,
                message: entries.isEmpty ? l.purLedgerEmptyMessage : l.purChooseAnotherPeriod,
              ),
            ],
          );
        }
        return LayoutBuilder(
          builder: (context, box) {
            // Table columns need ~860 px; narrower panes get two-line rows.
            final wide = box.maxWidth >= 860;
            // header + [column titles] + opening + rows + closing
            final lead = header.length + (wide ? 1 : 0);
            final count = lead + st.rows.length + 2;
            return ListView.builder(
              itemCount: count,
              itemBuilder: (context, i) {
                if (i < header.length) return header[i];
                if (wide && i == header.length) return const _ColumnTitles();
                final k = i - lead;
                if (k == 0) {
                  return _BalanceRow(label: l.purOpeningBalance, balance: st.opening, wide: wide);
                }
                if (k == st.rows.length + 1) {
                  return _BalanceRow(label: l.purClosingBalance, balance: st.closing, wide: wide, closing: true);
                }
                final e = st.rows[k - 1];
                final pay = e.kind == SupplierLedgerKind.payment && e.docId != null ? payments[e.docId] : null;
                final cp = cancellablePayment(e, payments);
                final cancellable = cp != null && supplierPaymentCancelAllowed(cp, canCash: canCash) ? cp : null;
                return _LedgerRow(
                  e: e,
                  operation: op(e),
                  wide: wide,
                  cancelled: pay?.cancelledAt != null,
                  onCancel: cancellable == null ? null : () => cancelSupplierPaymentFlow(context, ref, cancellable),
                  divider: c.borderSubtle,
                );
              },
            );
          },
        );
      },
    );
  }
}

class _PeriodBar extends StatelessWidget {
  const _PeriodBar({required this.period, required this.range, required this.onSelect});
  final LedgerPeriod period;
  final DateTimeRange? range;
  final ValueChanged<LedgerPeriod> onSelect;

  @override
  Widget build(BuildContext context) {
    final chips = [
      for (final p in LedgerPeriod.values)
        ddChoiceChip(
          context,
          icon: p == LedgerPeriod.custom ? DdIcons.calendar : null,
          label: p == LedgerPeriod.custom && period == LedgerPeriod.custom && range != null
              ? '${formatDate(range!.start)} – ${formatDate(range!.end)}'
              : p.labelIn(context.l10n),
          selected: period == p,
          onSelected: (_) => onSelect(p),
        ),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < chips.length; i++) ...[if (i > 0) const SizedBox(width: DdSpace.s8), chips[i]],
        ],
      ),
    );
  }
}

/// `pu-metrics`: opening / increase / decrease / closing in one strip.
/// Values are neutral; the closing foot says who owes.
class _Totals extends StatelessWidget {
  const _Totals({required this.st});
  final SupplierStatement st;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return DdMetricStrip(
      dense: true,
      metrics: [
        DdMetric(label: l.purOpeningShort, value: _signed(l, st.opening)),
        DdMetric(label: l.purIncrease, value: Money.format(st.increase)),
        DdMetric(label: l.purDecrease, value: Money.format(st.decrease)),
        DdMetric(
          label: l.purClosingShort,
          value: _signed(l, st.closing),
          // A negative closing already reads «… аванс»: no second hint.
          foot: st.closing > 0 ? l.purOurDebtLower : null,
        ),
      ],
    );
  }
}

/// Balance with a hint of direction: «аванс» for negative balances.
String _signed(AppLocalizations l, int b) => b < 0 ? l.purAdvanceSuffix(Money.format(-b)) : Money.format(b);

const _wDate = 120.0;
const _wMoney = 120.0;
const _wBalance = 140.0;
const _wAction = 40.0;

class _ColumnTitles extends StatelessWidget {
  const _ColumnTitles();
  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return DdTableHeadRow(
      trailingWidth: _wAction,
      cells: [
        DdHeadCell(l.commonDate, width: _wDate - DdSpace.s12),
        DdHeadCell(l.purOperation),
        DdHeadCell(l.purIncrease, width: _wMoney, numeric: true),
        DdHeadCell(l.purDecrease, width: _wMoney, numeric: true),
        DdHeadCell(l.commonBalance, width: _wBalance, numeric: true),
      ],
    );
  }
}

/// Opening / closing balance row (`pu-row-muted`, `surface2`).
class _BalanceRow extends StatelessWidget {
  const _BalanceRow({required this.label, required this.balance, required this.wide, this.closing = false});
  final String label;
  final int balance;
  final bool wide;
  final bool closing;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final t = context.dd.type;
    return Container(
      constraints: const BoxConstraints(minHeight: DdSizesTokens.rowComfortable),
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border(
          top: closing ? BorderSide(color: c.borderDefault) : BorderSide.none,
          bottom: BorderSide(color: c.borderSubtle),
        ),
      ),
      child: Row(
        children: [
          if (wide) const SizedBox(width: _wDate),
          Expanded(child: Text(label, style: t.body.copyWith(color: c.textSecondary))),
          Text(
            _signed(context.l10n, balance),
            style: t.numericStrong.copyWith(color: c.textPrimary),
            textAlign: TextAlign.right,
          ),
          if (wide) const SizedBox(width: _wAction),
        ],
      ),
    );
  }
}

/// Ledger row: date | icon tile + operation + note | increase | decrease |
/// balance | cancel action. Cancelled payments are struck through.
class _LedgerRow extends StatelessWidget {
  const _LedgerRow({
    required this.e,
    required this.operation,
    required this.wide,
    required this.cancelled,
    required this.divider,
    this.onCancel,
  });
  final SupplierLedgerEntry e;
  final String operation;
  final bool wide;
  final bool cancelled;
  final Color divider;
  final VoidCallback? onCancel;

  DdIconData get _icon => switch (e.kind) {
    SupplierLedgerKind.receipt => DdIcons.truck,
    SupplierLedgerKind.receiptReversal => DdIcons.undo2,
    SupplierLedgerKind.payment => DdIcons.wallet,
    SupplierLedgerKind.paymentCancel => DdIcons.undo,
    SupplierLedgerKind.adjustment => DdIcons.pencil,
    _ => DdIcons.fileText,
  };

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final muted = t.bodySm.copyWith(color: c.textTertiary);
    final inc = e.amount > 0 ? Money.format(e.amount) : '';
    final dec = e.amount < 0 ? Money.format(-e.amount) : '';
    // Receipt rows carry «Приход №N» as their note: do not repeat it.
    final note = e.note == null || e.note == operation ? null : e.note;
    final title = Wrap(
      spacing: DdSpace.s8,
      runSpacing: DdSpace.s2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(operation, style: t.bodyStrong.copyWith(color: c.textPrimary)),
        if (cancelled) DdBadge(label: l.purCancelledFem),
      ],
    );
    final action = onCancel == null
        ? const SizedBox(width: _wAction)
        : SizedBox(
            width: _wAction,
            child: IconButton(
              tooltip: l.purCancelPayment,
              visualDensity: VisualDensity.compact,
              onPressed: onCancel,
              icon: DdIcon(DdIcons.undo, size: DdSizesTokens.iconSm, color: c.dangerText),
            ),
          );
    final amountStyle = t.numeric.copyWith(
      color: cancelled ? c.textTertiary : c.textPrimary,
      decoration: cancelled ? TextDecoration.lineThrough : null,
    );
    final Widget body;
    if (wide) {
      Widget money(String v, double w, {bool strong = false}) => SizedBox(
        width: w,
        child: Text(
          v.isEmpty ? '—' : v,
          textAlign: TextAlign.right,
          style: v.isEmpty
              ? t.numeric.copyWith(color: c.textTertiary)
              : (strong ? t.numericStrong.copyWith(color: c.textPrimary) : amountStyle),
        ),
      );
      body = Row(
        children: [
          SizedBox(
            width: _wDate,
            child: Text(formatDateTime(e.createdAt), style: t.bodySm.merge(t.numeric).copyWith(color: c.textSecondary)),
          ),
          DdIconTile(_icon),
          const SizedBox(width: DdSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                if (note != null) Text(note, style: muted, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const SizedBox(width: DdSpace.s12),
          money(inc, _wMoney),
          const SizedBox(width: DdSpace.s12),
          money(dec, _wMoney),
          const SizedBox(width: DdSpace.s12),
          money(_signed(l, e.balanceAfter), _wBalance, strong: true),
          action,
        ],
      );
    } else {
      final amount = e.amount > 0 ? '+$inc' : '−$dec';
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DdIconTile(_icon),
          const SizedBox(width: DdSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                Text(
                  [formatDateTime(e.createdAt), ?note].join(' · '),
                  style: muted,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: DdSpace.s8),
          // Bounded so the operation keeps most of the width; the balance
          // caption wraps instead.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 136),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(amount, style: amountStyle.merge(t.numericStrong).copyWith(
                  color: cancelled ? c.textTertiary : c.textPrimary,
                  decoration: cancelled ? TextDecoration.lineThrough : null,
                )),
                Text(
                  l.purBalanceLower(_signed(l, e.balanceAfter)),
                  textAlign: TextAlign.end,
                  style: t.caption.copyWith(color: c.textTertiary),
                ),
              ],
            ),
          ),
          if (onCancel != null) action,
        ],
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: divider))),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
        child: body,
      ),
    );
  }
}
