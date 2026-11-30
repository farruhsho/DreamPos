import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart' show newId;
import '../../domain/posting/command_context.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m14_shifts/domain/shift_logic.dart';
import 'shift_widgets.dart';
import '../../modules/m14_shifts/application/providers.dart';

/// Lucide icon of a cash operation kind (POS-68 header actions).
DdIconData cashKindIcon(String k) => switch (k) {
  'pay_in' => DdIcons.arrowDownLeft,
  'pay_out' => DdIcons.arrowUpRight,
  'expense' => DdIcons.receiptText,
  'collection' => DdIcons.landmark,
  _ => DdIcons.banknote,
};

/// Tone of a cash operation kind (timeline dot): pay-in info, pay-out and
/// expense warning, collection success.
DdTone cashKindTone(String k) => switch (k) {
  'pay_in' => DdTone.info,
  'pay_out' || 'expense' => DdTone.warning,
  'collection' => DdTone.success,
  _ => DdTone.primary,
};

String cashKindHint(String k, [AppLocalizations? l]) {
  final t = l ?? L.current;
  return switch (k) {
    'pay_in' => t.shiftKindPayInHint,
    'pay_out' => t.shiftKindPayOutHint,
    'expense' => t.shiftKindExpenseHint,
    'collection' => t.shiftKindCollectionHint,
    _ => '',
  };
}

/// Records a cash movement for [shiftId]. Returns true on success.
Future<bool> showCashOperationDialog(
  BuildContext context, {
  required String shiftId,
  required String kind,
  required int cashInDrawer,
}) async {
  final r = await showFormDialog<bool>(
    context,
    title: cashKindLabel(kind, context.l10n),
    width: DdSizesTokens.dialogMd,
    child: _CashOpForm(shiftId: shiftId, kind: kind, cashInDrawer: cashInDrawer),
  );
  return r == true;
}

class _CashOpForm extends ConsumerStatefulWidget {
  const _CashOpForm({required this.shiftId, required this.kind, required this.cashInDrawer});
  final String shiftId;
  final String kind;
  final int cashInDrawer;

  @override
  ConsumerState<_CashOpForm> createState() => _CashOpFormState();
}

class _CashOpFormState extends ConsumerState<_CashOpForm> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  int? _amount;
  String? _category;
  bool _busy = false;

  /// One id per dialog: a retry after an error finds the posted movement
  /// (plan_engine §7); the dialog closes after a success.
  final _commandId = newId();

  bool get _isExpense => widget.kind == 'expense';
  bool get _isOut => widget.kind != 'pay_in';

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    if (_isExpense && _category == null) {
      showError(context, context.l10n.shiftPickExpenseCategory);
      return;
    }
    final session = ref.read(sessionProvider);
    if (session == null) return;
    setState(() => _busy = true);
    final reason = _reason.text.trim();
    final ok = await runGuarded(
      context,
      () => ref
          .read(shiftServiceProvider)
          .cashMovement(
            shiftId: widget.shiftId,
            kind: widget.kind,
            amount: _amount!,
            userId: session.user.id,
            reason: reason.isEmpty ? (_isExpense ? _category : null) : reason,
            expenseCategory: _isExpense ? _category : null,
            ctx: CommandContext.of(session.user.id, commandId: _commandId),
          ),
      success: '${cashKindLabel(widget.kind, context.l10n)}: ${Money.format(_amount!)}',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final l = context.l10n;
    final reasonRequired = widget.kind == 'pay_out' || (_isExpense && _category == otherExpenseCategory);
    return Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s24, DdSpace.s16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ShiftIconDisc(icon: cashKindIcon(widget.kind), tone: cashKindTone(widget.kind)),
                      const SizedBox(width: DdSpace.s12),
                      Expanded(
                        child: Text(cashKindHint(widget.kind, l), style: t.body.copyWith(color: c.textSecondary)),
                      ),
                    ],
                  ),
                  if (_isOut) ...[
                    const SizedBox(height: DdSpace.s12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
                      decoration: BoxDecoration(
                        color: c.surface2,
                        borderRadius: DdRadius.borderLg,
                        border: Border.all(color: c.borderSubtle),
                      ),
                      child: Text(
                        l.shiftCashInDrawerNow(Money.format(widget.cashInDrawer)),
                        style: t.bodyStrong.copyWith(
                          color: c.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: DdSpace.s20),
                  MoneyField(
                    key: const ValueKey('cash_amount'),
                    label: l.commonAmount,
                    required: true,
                    allowZero: false,
                    autofocus: true,
                    onChanged: (v) => _amount = v,
                    onSubmitted: (_) => _submit(),
                    validator: (v) {
                      if (v == null) return l.shiftEnterAmount;
                      if (_isOut && v > widget.cashInDrawer) {
                        return l.shiftOnlyInDrawer(Money.format(widget.cashInDrawer));
                      }
                      return null;
                    },
                  ),
                  if (_isExpense) ...[
                    const SizedBox(height: DdSpace.s20),
                    Text(l.shiftExpenseCategory, style: t.label.copyWith(color: c.textSecondary)),
                    const SizedBox(height: DdSpace.s8),
                    Wrap(
                      spacing: DdSpace.s8,
                      runSpacing: DdSpace.s8,
                      children: [
                        for (final cat in expenseCategories)
                          ChoiceChip(
                            label: Text(expenseCategoryLabel(cat, l)),
                            showCheckmark: false,
                            labelStyle: t.body.copyWith(
                              color: _category == cat ? c.primaryText : c.textPrimary,
                              fontWeight: _category == cat ? FontWeight.w600 : FontWeight.w400,
                            ),
                            side: BorderSide(color: _category == cat ? c.primary : c.borderDefault),
                            selected: _category == cat,
                            onSelected: (_) => setState(() => _category = cat),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: DdSpace.s20),
                  DdTextField(
                    controller: _reason,
                    label: reasonRequired ? l.shiftReasonRequired : l.commonComment,
                    hint: widget.kind == 'pay_out' ? l.shiftPayOutHint : null,
                    validator: (v) => reasonRequired && (v == null || v.trim().isEmpty) ? l.shiftEnterReason : null,
                    onSubmitted: (_) => _submit(),
                  ),
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s16, DdSpace.s24, DdSpace.s16),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
            child: OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: DdSpace.s8,
              overflowSpacing: DdSpace.s8,
              children: [
                ShiftButton(
                  variant: ShiftButtonVariant.ghost,
                  label: l.commonCancel,
                  onPressed: _busy ? null : () => Navigator.pop(context, false),
                ),
                ShiftButton(
                  key: const ValueKey('cash_submit'),
                  variant: ShiftButtonVariant.primary,
                  loading: _busy,
                  label: _busy ? l.shiftSaving : l.shiftPost,
                  onPressed: _submit,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
