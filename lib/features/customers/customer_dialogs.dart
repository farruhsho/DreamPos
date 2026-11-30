import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/doc_number.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../domain/posting/command_context.dart';
import '../../modules/m08_pos/domain/sale_service.dart' show paymentMethodLabel;
import '../../l10n/l10n.dart';
import 'crm_ui.dart';
import '../../modules/m10_crm/domain/customer_logic.dart';
import '../../modules/m10_crm/data/customer_repo.dart';
import 'debt_receipt_pdf.dart';
import '../../modules/m12_credit/application/providers.dart';

export 'debt_receipt_pdf.dart';

/// Methods accepted for a debt payment (labels: [paymentMethodLabel]).
const debtPaymentMethods = ['cash', 'card', 'transfer'];

/// Result of an accepted debt payment (for the receipt).
class DebtPaymentInfo {
  DebtPaymentInfo({
    required this.customerName,
    required this.amount,
    required this.method,
    required this.debtBefore,
    required this.cashier,
    required this.at,
  });
  final String customerName;
  final int amount;
  final String method;
  final int debtBefore;
  final String cashier;
  final DateTime at;
  int get debtAfter => debtBefore - amount;
}

/// Secondary caption line at the top of a dialog body (artboard subtitle).
Widget _subtitle(BuildContext context, String text) =>
    Text(text, style: context.dd.type.bodySm.copyWith(color: context.dd.colors.textTertiary));

// ------------------------------------------------------------------ pay debt

/// CRM-08: accept a debt payment.
Future<void> showPayDebtDialog(BuildContext context, Customer customer) async {
  final res = await showFormDialog<(DebtPaymentInfo, bool)>(
    context,
    title: context.l10n.custAcceptDebtPayment,
    width: DdSizesTokens.dialogMd,
    child: _PayDebtForm(customer: customer),
  );
  if (res == null || !context.mounted) return;
  showSuccess(context, context.l10n.custPaymentAccepted(Money.format(res.$1.amount)));
  if (res.$2) {
    final store = ProviderScope.containerOf(context).read(settingProvider('store_name')) ?? 'DreamPOS';
    await runGuarded(context, () => printDebtReceipt(res.$1, store: store));
  }
}

class _PayDebtForm extends ConsumerStatefulWidget {
  const _PayDebtForm({required this.customer});
  final Customer customer;
  @override
  ConsumerState<_PayDebtForm> createState() => _PayDebtFormState();
}

class _PayDebtFormState extends ConsumerState<_PayDebtForm> {
  /// Command id of this dialog (plan_engine §7): kept across retries, so a
  /// repeated press finds the document the first one posted.
  final _commandId = newId();
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String _method = 'cash';
  bool _print = true;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit(int debt) async {
    if (_busy || !_form.currentState!.validate()) return;
    final amount = Money.parse(_amount.text)!;
    final shift = ref.read(currentShiftProvider).value;
    final user = ref.read(sessionProvider)!.user;
    setState(() => _busy = true);
    try {
      await ref
          .read(customerServiceProvider)
          .payDebt(
            customerId: widget.customer.id,
            amount: amount,
            method: _method,
            userId: user.id,
            shiftId: shift?.id,
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
            ctx: CommandContext.of(user.id, commandId: _commandId),
          );
      // Best effort: the payment itself is already committed.
      try {
        await ref.read(customerRepoProvider).markBalanceChanged(widget.customer.id);
      } catch (_) {}
      if (!mounted) return;
      Navigator.pop(context, (
        DebtPaymentInfo(
          customerName: widget.customer.name,
          amount: amount,
          method: _method,
          debtBefore: debt,
          cashier: user.name,
          at: DateTime.now(),
        ),
        _print,
      ));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final col = dd.colors;
    final l = context.l10n;
    // Live debt: another cashier may have accepted a payment meanwhile.
    final live = ref.watch(customerProvider(widget.customer.id)).value ?? widget.customer;
    final debt = live.debtBalance;
    final overdue = ref.watch(overdueDebtsProvider).value?[live.id] ?? 0;
    final shift = ref.watch(currentShiftProvider).value;
    final noShiftForCash = _method == 'cash' && shift == null;

    Widget sumCell(String label, String value, {Color? color}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: dd.type.caption.copyWith(color: col.textTertiary)),
        const SizedBox(height: DdSpace.s2),
        Text(
          value,
          style: dd.type.posBodyStrong.copyWith(color: color ?? col.textPrimary, fontFeatures: crmTabular),
        ),
      ],
    );

    return Form(
      key: _form,
      child: CrmDialogBody(
        gap: DdSpace.s20,
        footer: [
          // phones: the header «×» closes; a second footer button would stack
          // and push the form below the fold at 360px
          if (MediaQuery.sizeOf(context).width >= DdBreakpoints.tablet)
            TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(l.commonCancel)),
          FilledButton.icon(
            onPressed: _busy || noShiftForCash || debt <= 0 ? null : () => _submit(debt),
            icon: _busy ? const CrmSpinner() : const DdIcon(DdIcons.check),
            label: Text(l.custAcceptPayment),
          ),
        ],
        children: [
          _subtitle(context, [live.name, ?live.phone].join(' · ')),
          // `crm-sumrow`: current debt and the overdue part.
          CrmInset(
            child: Wrap(
              spacing: DdSpace.s32,
              runSpacing: DdSpace.s12,
              children: [
                sumCell(l.commonDebt, Money.format(debt), color: col.dangerText),
                if (overdue > 0) sumCell(l.custSegOverdue, Money.format(overdue), color: col.dangerText),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MoneyField(
                label: l.custPayAmount,
                controller: _amount,
                autofocus: true,
                required: true,
                allowZero: false,
                validator: (v) => v != null && v > debt ? l.custNotMoreThanDebt(Money.format(debt)) : null,
                onSubmitted: (_) => _submit(debt),
              ),
              const SizedBox(height: DdSpace.s8),
              // quick fill (`dd-chip`): shows the sum it will fill in
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ActionChip(
                  avatar: const DdIcon(DdIcons.checkCheck, size: DdSizesTokens.iconSm),
                  label: Text(l.custFullAmountValue(Money.format(debt))),
                  onPressed: () => setState(() => _amount.text = Money.toInput(debt)),
                ),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CrmFieldLabel(l.commonPaymentMethod),
              // On phones (dialog content < 380px) three segments with icons do
              // not fit: drop the icons, keep one full-width control.
              LayoutBuilder(
                builder: (context, box) => SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      for (final m in debtPaymentMethods)
                        ButtonSegment(
                          value: m,
                          label: Text(paymentMethodLabel(m, l), maxLines: 1, softWrap: false),
                          icon: box.maxWidth < 380
                              ? null
                              : DdIcon(switch (m) {
                                  'cash' => DdIcons.banknote,
                                  'card' => DdIcons.card,
                                  _ => DdIcons.arrowLeftRight,
                                }, size: DdSizesTokens.iconSm),
                        ),
                    ],
                    selected: {_method},
                    onSelectionChanged: (s) => setState(() => _method = s.first),
                  ),
                ),
              ),
              if (noShiftForCash) ...[
                const SizedBox(height: DdSpace.s8),
                DdBanner(variant: DdBannerVariant.warning, message: l.custShiftClosedCash),
              ] else if (_method == 'cash' && shift != null) ...[
                const SizedBox(height: DdSpace.s6),
                Text(
                  l.custCashToShift(docNo(shift.number, shift.deviceCode)),
                  style: dd.type.bodySm.copyWith(color: col.textTertiary),
                ),
              ],
            ],
          ),
          DdTextField(
            label: l.commonComment,
            controller: _note,
            onSubmitted: (_) => _submit(debt),
          ),
          CrmCheckRow(value: _print, label: l.custPrintSlip, onChanged: (v) => setState(() => _print = v)),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ bonus

/// CRM-10: add or remove bonuses with a reason.
Future<bool> showBonusAdjustDialog(BuildContext context, Customer customer) async {
  final ok = await showFormDialog<bool>(
    context,
    title: context.l10n.custLedgerBonusAdjust,
    width: DdSizesTokens.dialogMd,
    child: _BonusForm(customer: customer),
  );
  return ok ?? false;
}

class _BonusForm extends ConsumerStatefulWidget {
  const _BonusForm({required this.customer});
  final Customer customer;
  @override
  ConsumerState<_BonusForm> createState() => _BonusFormState();
}

class _BonusFormState extends ConsumerState<_BonusForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  bool _add = true;
  bool _busy = false;

  /// One id per dialog: a retry after an error finds the posted correction
  /// (plan_engine §7); the dialog closes after a success.
  final _commandId = newId();

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit(int balance) async {
    if (_busy || !_form.currentState!.validate()) return;
    final amount = Money.parse(_amount.text)!;
    setState(() => _busy = true);
    final service = ref.read(customerServiceProvider);
    final repo = ref.read(customerRepoProvider);
    final userId = ref.read(sessionProvider)!.user.id;
    final ok = await runGuarded(
      context,
      () async {
        await service.adjustBonus(
          customerId: widget.customer.id,
          delta: _add ? amount : -amount,
          userId: userId,
          reason: _reason.text.trim(),
          ctx: CommandContext.of(userId, commandId: _commandId),
        );
        // adjustBonus neither sets updatedAt nor marks the row for sync.
        try {
          await repo.markBalanceChanged(widget.customer.id);
        } catch (_) {}
      },
      success: _add
          ? context.l10n.custBonusAdded(Money.format(amount))
          : context.l10n.custBonusRemoved(Money.format(amount)),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = ref.watch(customerProvider(widget.customer.id)).value ?? widget.customer;
    final balance = live.bonusBalance;
    final l = context.l10n;
    final col = context.dd.colors;
    final entered = Money.parse(_amount.text) ?? 0;
    final after = _add ? balance + entered : balance - entered;
    return Form(
      key: _form,
      child: CrmDialogBody(
        footer: [
          // phones: the header «×» closes; a second footer button would stack
          // and push the form below the fold at 360px
          if (MediaQuery.sizeOf(context).width >= DdBreakpoints.tablet)
            TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(l.commonCancel)),
          FilledButton.icon(
            onPressed: _busy ? null : () => _submit(balance),
            icon: _busy ? const CrmSpinner() : const DdIcon(DdIcons.check),
            label: Text(l.commonApply),
          ),
        ],
        children: [
          _subtitle(context, l.custBonusHeader(live.name, Money.format(balance))),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: true,
                  label: Text(l.custBonusAdd),
                  icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
                ),
                ButtonSegment(
                  value: false,
                  label: Text(l.custBonusRemove),
                  icon: const DdIcon(DdIcons.minus, size: DdSizesTokens.iconSm),
                ),
              ],
              selected: {_add},
              onSelectionChanged: (s) => setState(() => _add = s.first),
            ),
          ),
          MoneyField(
            label: l.custBonusAmount,
            controller: _amount,
            autofocus: true,
            required: true,
            allowZero: false,
            onChanged: (_) => setState(() {}),
            validator: (v) =>
                !_add && v != null && v > balance ? l.custBonusOnlyOnBalance(Money.format(balance)) : null,
            onSubmitted: (_) => _submit(balance),
          ),
          DdTextField(
            label: l.custReasonRequired,
            controller: _reason,
            hint: l.custReasonHint,
            validator: (v) => (v ?? '').trim().length < 3 ? l.custReasonError : null,
            onSubmitted: (_) => _submit(balance),
          ),
          // `crm-after-balance`: the balance before and after.
          CrmInset(
            child: Column(
              children: [
                CrmKv(label: l.commonBalance, value: Money.format(balance)),
                CrmKv(
                  label: _add ? l.custBonusAdd : l.custBonusRemove,
                  value: '${_add ? '+' : '−'}${Money.format(entered)}',
                  valueColor: _add ? col.successText : col.dangerText,
                ),
                CrmKv(
                  label: l.commonTotal,
                  value: Money.format(after),
                  total: true,
                  valueColor: after < 0 ? col.dangerText : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ reminder

/// CRM-09: an editable debt reminder to copy into a messenger.
Future<void> showDebtReminderDialog(BuildContext context, WidgetRef ref, Customer c) async {
  final store = ref.read(settingProvider('store_name')) ?? L.receipt.custOurStore;
  final storePhone = ref.read(settingProvider('store_phone'));
  final repo = ref.read(customerRepoProvider);
  final charges = await repo.debtCharges(customerId: c.id);
  final overdue = computeOverdue(charges, {c.id: c.debtBalance}, DateTime.now())[c.id] ?? 0;
  final text = debtReminderText(
    name: c.name,
    store: store,
    debt: c.debtBalance,
    overdue: overdue,
    dueDate: earliestUnpaidDue(charges, c.debtBalance),
    storePhone: storePhone,
  );
  if (!context.mounted) return;
  await showFormDialog<void>(
    context,
    title: context.l10n.custReminderTitle,
    width: DdSizesTokens.dialogMd,
    child: _ReminderForm(text: text, phone: c.phone),
  );
}

/// Owns its controller so it is disposed together with the dialog route
/// (disposing right after showDialog returns races the exit animation).
class _ReminderForm extends StatefulWidget {
  const _ReminderForm({required this.text, this.phone});
  final String text;
  final String? phone;
  @override
  State<_ReminderForm> createState() => _ReminderFormState();
}

class _ReminderFormState extends State<_ReminderForm> {
  late final _ctl = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _copyPhone(String phone) async {
    await Clipboard.setData(ClipboardData(text: phone));
    if (mounted) showSuccess(context, context.l10n.custPhoneCopied);
  }

  Future<void> _copyText() async {
    if (_ctl.text.trim().isEmpty) {
      showError(context, context.l10n.custReminderEmpty);
      return;
    }
    // Capture the messenger first: the dialog context is gone after pop.
    final messenger = ScaffoldMessenger.maybeOf(context);
    final copied = context.l10n.custReminderCopied;
    final dd = context.dd;
    await Clipboard.setData(ClipboardData(text: _ctl.text));
    if (!mounted) return;
    Navigator.pop(context);
    messenger?.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            DdIcon(DdIcons.checkCircle, size: DdSizesTokens.iconMd, color: dd.colors.successText),
            const SizedBox(width: DdSpace.s12),
            Expanded(
              child: Text(copied, style: dd.type.body.copyWith(color: dd.colors.textPrimary)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = widget.phone;
    final l = context.l10n;
    final dd = context.dd;
    final caption = dd.type.caption.copyWith(color: dd.colors.textTertiary, fontWeight: FontWeight.w400);
    return CrmDialogBody(
      gap: DdSpace.s12,
      footer: [
        if (phone != null)
          TextButton.icon(
            onPressed: () => _copyPhone(phone),
            icon: const DdIcon(DdIcons.phone),
            label: Text(l.custCopyPhone),
          ),
        FilledButton.icon(onPressed: _copyText, icon: const DdIcon(DdIcons.copy), label: Text(l.custCopyText)),
      ],
      children: [
        if (phone != null) _subtitle(context, l.custPhoneValue(phone)),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(controller: _ctl, minLines: 4, maxLines: 8, autofocus: true, onChanged: (_) => setState(() {})),
            const SizedBox(height: DdSpace.s6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(l.custReminderSendHint, style: caption)),
                const SizedBox(width: DdSpace.s12),
                Text('${_ctl.text.length}', style: caption.copyWith(fontFeatures: crmTabular)),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
