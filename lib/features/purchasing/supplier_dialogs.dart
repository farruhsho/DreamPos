import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/doc_number.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../domain/posting/command_context.dart';
import '../stock/stock_ui.dart';
import '../../modules/m07_purchasing/application/purchasing_logic.dart';
import '../../l10n/l10n.dart';

/// Create/edit supplier. Returns the supplier id or null.
Future<String?> showSupplierForm(BuildContext context, {Supplier? supplier}) => showFormDialog<String>(
  context,
  title: supplier == null ? context.l10n.purNewSupplier : context.l10n.commonSupplier,
  width: 720,
  child: _SupplierForm(supplier),
);

class _SupplierForm extends ConsumerStatefulWidget {
  const _SupplierForm(this.s);
  final Supplier? s;
  @override
  ConsumerState<_SupplierForm> createState() => _SupplierFormState();
}

class _SupplierFormState extends ConsumerState<_SupplierForm> {
  final _key = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.s?.name);
  late final _phone = TextEditingController(text: widget.s?.phone);
  late final _contact = TextEditingController(text: widget.s?.contactPerson);
  late final _tax = TextEditingController(text: widget.s?.taxId);
  late final _address = TextEditingController(text: widget.s?.address);
  late final _note = TextEditingController(text: widget.s?.note);
  bool _busy = false;

  Future<void> _save() async {
    if (_busy || !_key.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final id = await ref
          .read(purchasingRepoProvider)
          .saveSupplier(
            SupplierInput(
              name: _name.text,
              phone: _phone.text,
              contactPerson: _contact.text,
              taxId: _tax.text,
              address: _address.text,
              note: _note.text,
            ),
            id: widget.s?.id,
            userId: ref.read(sessionProvider)?.user.id,
          );
      if (!mounted) return;
      showSuccess(context, widget.s == null ? context.l10n.purSupplierAdded : context.l10n.purChangesSaved);
      Navigator.pop(context, id);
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
    Widget f(
      TextEditingController ctl,
      String label, {
      bool autofocus = false,
      TextInputType? kb,
      String? Function(String?)? v,
      int lines = 1,
      bool mono = false,
    }) => DdTextField(
      label: label,
      controller: ctl,
      autofocus: autofocus,
      keyboardType: kb,
      maxLines: lines,
      mono: mono,
      validator: v,
      textInputAction: lines > 1 ? TextInputAction.newline : TextInputAction.next,
      onSubmitted: lines > 1 ? null : (_) => _save(),
    );
    final name = f(
      _name,
      l.purNameRequiredLabel,
      autofocus: true,
      v: (v) {
        final t = (v ?? '').trim();
        if (t.isEmpty) return l.purEnterSupplierName;
        if (t.length > 160) return l.purMax160Chars;
        return null;
      },
    );
    final tax = f(
      _tax,
      l.purTaxId,
      mono: true,
      kb: TextInputType.number,
      v: (v) {
        final t = (v ?? '').trim();
        if (t.isNotEmpty && !RegExp(r'^\d{9,14}$').hasMatch(t)) return l.purTaxIdInvalid;
        return null;
      },
    );
    final phone = f(
      _phone,
      l.commonPhone,
      kb: TextInputType.phone,
      v: (v) {
        final d = (v ?? '').replaceAll(RegExp(r'\D'), '');
        if ((v ?? '').trim().isNotEmpty && d.length < 7) return l.purCheckPhone;
        return null;
      },
    );
    final contact = f(_contact, l.purContactPerson);
    // PUR-08: a 2-column grid on wide dialogs (labels inside the fields).
    Widget pair(Widget a, Widget b) => LayoutBuilder(
      builder: (context, box) => box.maxWidth < 480
          ? Column(children: [a, const SizedBox(height: DdSpace.s16), b])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Expanded(flex: 3, child: a), const SizedBox(width: DdSpace.s16), Expanded(flex: 2, child: b)],
            ),
    );
    return Form(
      key: _key,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(DdSpace.s24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            pair(name, tax),
            const SizedBox(height: DdSpace.s16),
            pair(contact, phone),
            const SizedBox(height: DdSpace.s16),
            Divider(height: 1, color: c.borderSubtle),
            const SizedBox(height: DdSpace.s16),
            f(_address, l.commonAddress),
            const SizedBox(height: DdSpace.s16),
            f(_note, l.commonNote, lines: 3),
            const SizedBox(height: DdSpace.s20),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton(onPressed: _busy ? null : _save, child: Text(l.commonSave)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Supplier payment dialog. Returns true when a payment was recorded.
Future<bool> showSupplierPaymentDialog(BuildContext context, Supplier s, {PurchaseOrder? order, int? suggested}) async {
  final r = await showFormDialog<bool>(
    context,
    title: context.l10n.purPaymentTitle,
    width: 560,
    child: _PaymentForm(s, order: order, suggested: suggested),
  );
  return r ?? false;
}

class _PaymentForm extends ConsumerStatefulWidget {
  const _PaymentForm(this.s, {this.order, this.suggested});
  final Supplier s;
  final PurchaseOrder? order;
  final int? suggested;
  @override
  ConsumerState<_PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends ConsumerState<_PaymentForm> {
  /// Command id of this form (plan_engine §7): kept across retries, so a
  /// repeated press finds the document the first one posted.
  final _commandId = newId();
  final _key = GlobalKey<FormState>();
  late int? _amount = widget.suggested ?? (widget.s.balance > 0 ? widget.s.balance : null);
  String _method = 'transfer';
  final _note = TextEditingController();
  bool _busy = false;

  Future<void> _submit() async {
    if (_busy || !_key.currentState!.validate()) return;
    final l = context.l10n;
    final amount = _amount!;
    final shift = ref.read(currentShiftProvider).value;
    if (_method == 'cash' && shift == null) {
      showError(context, l.purCashNeedsShift);
      return;
    }
    final live = ref.read(purSupplierProvider(widget.s.id)).value ?? widget.s;
    var overpay = false;
    if (amount > live.balance) {
      overpay = await confirm(
        context,
        title: l.purOverpayTitle,
        message: l.purOverpayMessage(
          Money.format(live.balance),
          Money.format(amount),
          Money.format(amount - (live.balance > 0 ? live.balance : 0)),
        ),
        ok: l.purPayWithAdvance,
      );
      if (!overpay || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(purchasingRepoProvider)
          .paySupplier(
            supplierId: widget.s.id,
            amount: amount,
            method: _method,
            shiftId: shift?.id,
            orderId: widget.order?.id,
            userId: ref.read(sessionProvider)?.user.id,
            note: _note.text,
            allowOverpay: overpay,
            ctx: CommandContext.of(ref.read(sessionProvider)?.user.id, commandId: _commandId),
          );
      if (!mounted) return;
      showSuccess(context, l.purPaymentDone(Money.format(amount)));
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
    final shift = ref.watch(currentShiftProvider).value;
    final canCash = ref.watch(sessionProvider)?.can(Perm.cashInOut) ?? false;
    final debtLine = live.balance >= 0
        ? l.purOurDebtValue(Money.format(live.balance))
        : l.purAdvanceValue(Money.format(-live.balance));
    final after = live.balance - (_amount ?? 0);
    return Form(
      key: _key,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(DdSpace.s24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // PUR-10 header: wallet tile, supplier, order and the debt now.
            DdDialogHeading(
              icon: DdIcons.wallet,
              title: live.name,
              subtitle: [
                if (widget.order != null) l.purOrderNumber(docNo(widget.order!.number, widget.order!.deviceCode)),
                debtLine,
              ].join(' · '),
            ),
            const SizedBox(height: DdSpace.s20),
            MoneyField(
              label: l.purAmountRequired,
              initial: _amount,
              required: true,
              allowZero: false,
              autofocus: true,
              onChanged: (v) => setState(() => _amount = v),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: DdSpace.s6),
            Text(
              l.purDebtAfter(after >= 0 ? Money.format(after) : l.purAdvanceSuffix(Money.format(-after))),
              style: t.bodySm.merge(t.numeric).copyWith(color: c.textTertiary),
            ),
            const SizedBox(height: DdSpace.s16),
            Text(l.commonPaymentMethod, style: t.label.copyWith(color: c.textSecondary)),
            const SizedBox(height: DdSpace.s8),
            Wrap(
              spacing: DdSpace.s8,
              runSpacing: DdSpace.s8,
              children: [
                for (final e in paymentMethodLabelsOf(l).entries)
                  Tooltip(
                    message: e.key == 'cash' && !canCash ? l.purNoCashOutPermission : '',
                    child: ddChoiceChip(
                      context,
                      icon: e.key == 'cash' ? DdIcons.banknote : DdIcons.landmark,
                      label: e.value,
                      selected: _method == e.key,
                      onSelected: e.key != 'cash' || canCash ? (_) => setState(() => _method = e.key) : null,
                    ),
                  ),
              ],
            ),
            if (_method == 'cash')
              Padding(
                padding: const EdgeInsets.only(top: DdSpace.s8),
                child: Text(
                  shift == null
                      ? l.purShiftClosedNoCash
                      : l.purCashOutFromShift(docNo(shift.number, shift.deviceCode)),
                  style: t.bodySm.copyWith(color: shift == null ? c.dangerText : c.textSecondary),
                ),
              ),
            const SizedBox(height: DdSpace.s16),
            DdTextField(
              label: l.purPaymentCommentLabel,
              controller: _note,
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: DdSpace.s20),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.icon(
                onPressed: _busy ? null : _submit,
                icon: const DdIcon(DdIcons.wallet, size: DdSizesTokens.iconSm),
                label: Text(l.purPay),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
