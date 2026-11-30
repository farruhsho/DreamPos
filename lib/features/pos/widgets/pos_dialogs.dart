// Small dialogs used by the POS screen: quantity, price, discount, manager
// approval, opening a shift, seller choice and the parked receipts list
// (POS-08, POS-11, POS-12, POS-13, POS-38, POS-18, POS-34).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../domain/posting/command_context.dart';
import '../../../core/design/design.dart';
import '../../../core/money.dart';
import '../../../core/permissions.dart';
import '../../../core/providers.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m08_pos/application/cart_controller.dart';
import '../../../modules/m08_pos/application/parked_carts.dart';
import '../pos_providers.dart';
import 'pos_ui.dart';
import '../../../modules/m03_access/application/providers.dart';
import '../../../modules/m14_shifts/application/providers.dart';

/// Footer buttons of the small till dialogs (`DdButtonSize.pos`).
Widget _cancelButton(BuildContext context, VoidCallback onPressed) => DdButton(
  label: context.l10n.commonCancel,
  variant: DdButtonVariant.secondary,
  size: DdButtonSize.pos,
  onPressed: onPressed,
);

Widget _primaryButton(String label, VoidCallback? onPressed, {bool loading = false}) => ConstrainedBox(
  constraints: const BoxConstraints(minWidth: 160),
  // block + IntrinsicWidth: the filled button itself takes the min width
  child: IntrinsicWidth(
    child: DdButton(label: label, size: DdButtonSize.pos, loading: loading, block: true, onPressed: onPressed),
  ),
);

List<Widget> _enterHint(BuildContext context, String label) =>
    posIsDesktop && !context.isCompact ? [PosKeyHint(keys: const ['Enter'], label: label)] : const [];

const _tab = [FontFeature.tabularFigures()];

// ------------------------------------------------------------------ quantity

/// Asks for an exact quantity (weight for kg). Returns null when cancelled.
Future<double?> askQty(BuildContext context, {required String title, required String unit, double? initial}) {
  return showDialog<double>(
    context: context,
    builder: (_) => _QtyDialog(title: title, unit: unit, initial: initial),
  );
}

/// Stateful so that the text controller is disposed with the dialog.
class _QtyDialog extends StatefulWidget {
  const _QtyDialog({required this.title, required this.unit, this.initial});
  final String title;
  final String unit;
  final double? initial;

  @override
  State<_QtyDialog> createState() => _QtyDialogState();
}

class _QtyDialogState extends State<_QtyDialog> {
  late final _ctl = TextEditingController(
      text: widget.initial == null ? '' : Qty.format(widget.initial!).replaceAll(' ', ''));
  final _key = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _ctl.selection = TextSelection(baseOffset: 0, extentOffset: _ctl.text.length);
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_key.currentState!.validate()) return;
    Navigator.pop(context, Qty.round(QtyField.parse(_ctl.text)!));
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.unit;
    final l = context.l10n;
    final dd = context.dd;
    final fractional = Qty.isFractional(unit);
    return PosAlertDialog(
      width: MediaQuery.sizeOf(context).width >= 900 ? 600 : DdSizesTokens.dialogSm,
      header: PosDialogHeader(
        icon: fractional ? DdIcons.scale : DdIcons.hash,
        title: widget.title,
        subtitle: fractional ? l.posQtyWeight : l.commonQty,
      ),
      body: Form(
        key: _key,
        child: DdTextField(
          controller: _ctl,
          label: fractional ? l.posQtyWeight : l.commonQty,
          suffixText: Qty.unitLabel(unit, l),
          helper: fractional ? l.posQtyExample : null,
          helperMaxLines: 2,
          errorMaxLines: 2,
          autofocus: true,
          textAlign: TextAlign.right,
          style: dd.type.posHeading.copyWith(color: dd.colors.textPrimary, fontFeatures: _tab),
          height: DdSizesTokens.controlPosLg,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          validator: (v) => validateQty(QtyField.parse(v ?? ''), unit, l),
          onSubmitted: (_) => _submit(),
        ),
      ),
      footer: PosDialogFooter(
        hints: _enterHint(context, l.posHintApply),
        actions: [
          _cancelButton(context, () => Navigator.pop(context)),
          _primaryButton(l.commonOk, _submit),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ price

Future<int?> askPrice(BuildContext context, CartLine line) {
  return showDialog<int>(context: context, builder: (_) => _PriceDialog(line: line));
}

class _PriceDialog extends StatefulWidget {
  const _PriceDialog({required this.line});
  final CartLine line;

  @override
  State<_PriceDialog> createState() => _PriceDialogState();
}

class _PriceDialogState extends State<_PriceDialog> {
  late final _ctl = TextEditingController(text: Money.toInput(widget.line.unitPrice));
  final _key = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _ctl.selection = TextSelection(baseOffset: 0, extentOffset: _ctl.text.length);
    _ctl.addListener(_onChanged);
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_key.currentState!.validate()) return;
    Navigator.pop(context, Money.parse(_ctl.text));
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final typed = _ctl.text.trim().isEmpty ? null : Money.parse(_ctl.text);
    final base = line.basePrice;
    final diff = typed == null ? 0 : typed - base;
    Widget? deviation;
    if (typed != null && diff != 0 && base > 0) {
      final pct = diff * 100 / base;
      final sign = diff < 0 ? '−' : '+';
      final tone = diff < 0 ? c.warningText : c.infoText;
      deviation = Row(children: [
        DdIcon(diff < 0 ? DdIcons.trendingDown : DdIcons.trendingUp, size: DdSizesTokens.iconSm, color: tone),
        const SizedBox(width: DdSpace.s8),
        Expanded(
          child: Text(
            l.posPriceDeviation(
              '$sign${pct.abs().toStringAsFixed(1).replaceAll('.', ',')}',
              '$sign${Money.format(diff.abs())}',
            ),
            style: dd.type.body.copyWith(color: tone, fontFeatures: _tab),
          ),
        ),
      ]);
    }
    return PosAlertDialog(
      header: PosDialogHeader(
        icon: DdIcons.tag,
        title: l.posSalePrice,
        subtitle: '${line.name} · ${Qty.format(line.qty, line.unit, l)}',
      ),
      body: Form(
        key: _key,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
              decoration: BoxDecoration(color: c.surface2, borderRadius: DdRadius.borderLg),
              child: Text(
                l.posListPrice(Money.format(base)),
                style: dd.type.body.copyWith(color: c.textSecondary, fontFeatures: _tab),
              ),
            ),
            const SizedBox(height: DdSpace.s20),
            MoneyField(
              label: l.posNewPrice,
              controller: _ctl,
              autofocus: true,
              required: true,
              onSubmitted: (_) => _submit(),
            ),
            if (deviation != null) ...[const SizedBox(height: DdSpace.s12), deviation],
            if (line.priceEdited) ...[
              const SizedBox(height: DdSpace.s12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: DdButton(
                  label: l.posRestoreListPrice,
                  variant: DdButtonVariant.ghost,
                  size: DdButtonSize.pos,
                  onPressed: () => Navigator.pop(context, base),
                ),
              ),
            ],
          ],
        ),
      ),
      footer: PosDialogFooter(
        hints: _enterHint(context, l.posHintApply),
        actions: [
          _cancelButton(context, () => Navigator.pop(context)),
          _primaryButton(l.commonApply, _submit),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ discount

class DiscountInput {
  const DiscountInput({this.amount = 0, this.percent = 0});
  final int amount;
  final double percent;
  bool get isZero => amount <= 0 && percent <= 0;
}

/// Manual discount entry, by percent or amount. [base] is the amount the
/// discount applies to (used to validate and show the result).
Future<DiscountInput?> askDiscount(
  BuildContext context, {
  required String title,
  required int base,
  required double limitPercent,
  int currentAmount = 0,
  double currentPercent = 0,
}) {
  return showDialog<DiscountInput>(
    context: context,
    builder: (_) => _DiscountDialog(
      title: title,
      base: base,
      limitPercent: limitPercent,
      currentAmount: currentAmount,
      currentPercent: currentPercent,
    ),
  );
}

class _DiscountDialog extends StatefulWidget {
  const _DiscountDialog({
    required this.title,
    required this.base,
    required this.limitPercent,
    required this.currentAmount,
    required this.currentPercent,
  });
  final String title;
  final int base;
  final double limitPercent;
  final int currentAmount;
  final double currentPercent;

  @override
  State<_DiscountDialog> createState() => _DiscountDialogState();
}

class _DiscountDialogState extends State<_DiscountDialog> {
  late bool _percent = widget.currentAmount <= 0;
  late final _ctl = TextEditingController(
    text: widget.currentPercent > 0
        ? _fmtPct(widget.currentPercent)
        : widget.currentAmount > 0
        ? Money.toInput(widget.currentAmount)
        : '',
  );
  final _key = GlobalKey<FormState>();

  /// 10 → "10", 12.5 → "12,5" (Russian decimal comma, no trailing zeros).
  static String _fmtPct(double p) => p == p.roundToDouble()
      ? p.toStringAsFixed(0)
      : p.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceAll('.', ',');

  double? get _pctValue => QtyField.parse(_ctl.text.isEmpty ? '0' : _ctl.text);
  int? get _amountValue => _ctl.text.trim().isEmpty ? 0 : Money.parse(_ctl.text);

  int get _discount {
    if (_percent) {
      final p = _pctValue ?? 0;
      return Money.percent(widget.base, p.clamp(0, 100).toDouble());
    }
    return _amountValue ?? 0;
  }

  double get _effectivePct => discountPercentOf(_discount, widget.base);

  String? _validate(String? v) {
    final l = context.l10n;
    if (_percent) {
      final p = QtyField.parse((v ?? '').isEmpty ? '0' : v!);
      if (p == null) return l.commonEnterNumber;
      if (p < 0) return l.commonCannotBeNegative;
      if (p > 100) return l.posNotMore100;
    } else {
      final a = (v ?? '').trim().isEmpty ? 0 : Money.parse(v!);
      if (a == null) return l.commonInvalidAmount;
      if (a < 0) return l.commonCannotBeNegative;
      if (a > widget.base) return l.posMoreThanAmount(Money.format(widget.base));
    }
    return null;
  }

  void _submit() {
    if (!_key.currentState!.validate()) return;
    Navigator.pop(
      context,
      _percent
          ? DiscountInput(percent: (_pctValue ?? 0).toDouble())
          : DiscountInput(amount: _amountValue ?? 0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final over = !withinDiscountLimit(_effectivePct, widget.limitPercent);
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final limitTone = over ? c.warningText : c.successText;
    return PosAlertDialog(
      header: PosDialogHeader(
        icon: DdIcons.percent,
        title: widget.title,
        subtitle: l.posAmountValue(Money.format(widget.base)),
      ),
      body: Form(
        key: _key,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // `dd-segmented--pos`
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: ButtonStyle(
                minimumSize: const WidgetStatePropertyAll(Size(0, DdSizesTokens.controlPos)),
                padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: DdSpace.s20)),
                shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: DdRadius.borderLg)),
                textStyle: WidgetStatePropertyAll(dd.type.posBody),
                side: WidgetStateProperty.resolveWith(
                  (s) => BorderSide(color: s.contains(WidgetState.selected) ? c.primary : c.borderStrong),
                ),
                backgroundColor: WidgetStateProperty.resolveWith(
                  (s) => s.contains(WidgetState.selected) ? c.primarySubtle : c.surface,
                ),
                foregroundColor: WidgetStateProperty.resolveWith(
                  (s) => s.contains(WidgetState.selected) ? c.primaryText : c.textPrimary,
                ),
              ),
              segments: [
                ButtonSegment(value: true, label: Text(l.posPercentSeg)),
                ButtonSegment(value: false, label: Text(l.commonAmount)),
              ],
              selected: {_percent},
              onSelectionChanged: (s) => setState(() {
                _percent = s.first;
                _ctl.clear();
              }),
            ),
            const SizedBox(height: DdSpace.s16),
            DdTextField(
              controller: _ctl,
              label: _percent ? l.posDiscountPct : l.posDiscountAmount,
              suffixText: _percent ? '%' : Money.currency.symbol,
              errorMaxLines: 2,
              autofocus: true,
              textAlign: TextAlign.right,
              style: dd.type.posHeading.copyWith(color: c.textPrimary, fontFeatures: _tab),
              height: DdSizesTokens.controlPosLg,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s]'))],
              validator: _validate,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: DdSpace.s16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DdIcon(over ? DdIcons.alertTriangle : DdIcons.checkCircle, size: DdSizesTokens.iconMd, color: limitTone),
                const SizedBox(width: DdSpace.s8),
                Expanded(
                  child: Text(
                    over
                        ? l.posOverLimit(_fmtPct(widget.limitPercent))
                        : l.posYourLimit(_fmtPct(widget.limitPercent)),
                    style: dd.type.bodyStrong.copyWith(color: limitTone),
                  ),
                ),
              ],
            ),
            const SizedBox(height: DdSpace.s16),
            Container(
              padding: const EdgeInsets.all(DdSpace.s16),
              decoration: BoxDecoration(color: c.surface2, borderRadius: DdRadius.borderLg),
              child: Text(
                l.posDiscountSummary(
                    Money.format(_discount), _fmtPct(_effectivePct), Money.format(widget.base - _discount)),
                style: dd.type.bodyStrong.copyWith(color: c.textPrimary, fontFeatures: _tab),
              ),
            ),
          ],
        ),
      ),
      footer: PosDialogFooter(
        hints: _enterHint(context, l.posHintApply),
        actions: [
          if (widget.currentAmount > 0 || widget.currentPercent > 0)
            DdButton(
              label: l.posRemoveDiscount,
              variant: DdButtonVariant.ghost,
              size: DdButtonSize.pos,
              onPressed: () => Navigator.pop(context, const DiscountInput()),
            ),
          _cancelButton(context, () => Navigator.pop(context)),
          _primaryButton(l.commonApply, _submit),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ approval

/// Pure approval rule (unit-tested): may [approver] authorise a manual
/// discount of [percent] requested by [cashier]? Returns an error or null.
String? approvalError(User approver, User cashier, double percent, [AppLocalizations? l]) {
  final t = l ?? L.current;
  final role = Role.parse(approver.role);
  if (!role.can(Perm.applyDiscount)) {
    return t.posApproverNoPerm(approver.name);
  }
  if (approver.maxDiscountPercent <= cashier.maxDiscountPercent) {
    return t.posApproverLimitNotHigher(approver.name);
  }
  if (!withinDiscountLimit(percent, approver.maxDiscountPercent)) {
    return t.posApproverLimit(
        approver.name, approver.maxDiscountPercent.toStringAsFixed(0), percent.toStringAsFixed(1));
  }
  return null;
}

/// Asks a manager/owner PIN to approve a discount over the cashier's limit.
/// Does NOT change the current session. Returns the approver or null.
Future<User?> askManagerApproval(
  BuildContext context, {
  required User cashier,
  required double percent,
  required String what,
}) {
  return showDialog<User>(
    context: context,
    builder: (_) => _ApprovalDialog(cashier: cashier, percent: percent, what: what),
  );
}

class _ApprovalDialog extends ConsumerStatefulWidget {
  const _ApprovalDialog({required this.cashier, required this.percent, required this.what});
  final User cashier;
  final double percent;
  final String what;

  @override
  ConsumerState<_ApprovalDialog> createState() => _ApprovalDialogState();
}

class _ApprovalDialogState extends ConsumerState<_ApprovalDialog> {
  String? _error;
  bool _busy = false;

  Future<void> _verify(String pin) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? err;
    final l = context.l10n;
    try {
      final u = await ref.read(authServiceProvider).verifyApprover(pin);
      err = u.id == widget.cashier.id
          ? l.posOtherPinNeeded
          : approvalError(u, widget.cashier, widget.percent, l);
      if (err == null) {
        if (mounted) Navigator.pop(context, u);
        return;
      }
    } catch (e) {
      err = errorText(e);
    }
    if (!mounted) return;
    setState(() {
      _error = err;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    return PosAlertDialog(
      header: PosDialogHeader(
        icon: DdIcons.shieldCheck,
        tone: DdTone.warning,
        title: l.posManagerApproval,
      ),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l.posApprovalMessage(widget.what, widget.percent.toStringAsFixed(1),
                widget.cashier.maxDiscountPercent.toStringAsFixed(0)),
            style: dd.type.body.copyWith(color: dd.colors.textSecondary),
          ),
          const SizedBox(height: DdSpace.s20),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: PinPad(onCompleted: _verify, error: _error, busy: _busy),
            ),
          ),
        ],
      ),
      footer: PosDialogFooter(actions: [_cancelButton(context, () => Navigator.pop(context))]),
    );
  }
}

// ------------------------------------------------------------------ shift

/// Opens a shift. Returns true when opened.
Future<bool> showOpenShiftDialog(BuildContext context) async {
  final r = await showDialog<bool>(context: context, builder: (_) => const _OpenShiftDialog());
  return r ?? false;
}

class _OpenShiftDialog extends ConsumerStatefulWidget {
  const _OpenShiftDialog();
  @override
  ConsumerState<_OpenShiftDialog> createState() => _OpenShiftDialogState();
}

class _OpenShiftDialogState extends ConsumerState<_OpenShiftDialog> {
  final _key = GlobalKey<FormState>();
  int _cash = 0;
  bool _busy = false;

  /// One id per dialog: a retry after an error finds the posted shift
  /// (plan_engine §7); the dialog closes after a success.
  final _commandId = newId();

  Future<void> _submit() async {
    if (_busy || !_key.currentState!.validate()) return;
    final s = ref.read(sessionProvider);
    if (s == null) return;
    setState(() => _busy = true);
    try {
      final db = ref.read(databaseProvider);
      final registerId = await resolveDeviceRegisterId(db);
      await ref
          .read(shiftServiceProvider)
          .open(
              userId: s.user.id,
              openingCash: _cash,
              registerId: registerId,
              ctx: CommandContext.of(s.user.id, registerId: registerId, commandId: _commandId));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        showError(context, e);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final user = ref.watch(sessionProvider)?.user.name;
    return PosAlertDialog(
      header: PosDialogHeader(
        icon: DdIcons.banknote,
        title: l.posOpenShift,
        subtitle: [?user, formatDateTime(DateTime.now())].join(' · '),
      ),
      body: Form(
        key: _key,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.posOpenShiftHint, style: dd.type.body.copyWith(color: dd.colors.textSecondary)),
            const SizedBox(height: DdSpace.s20),
            MoneyField(
              label: l.posOpeningCash,
              initial: 0,
              autofocus: true,
              helper: l.posOpeningCashHelper,
              onChanged: (v) => _cash = v ?? 0,
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      footer: PosDialogFooter(
        hints: _enterHint(context, l.posHintConfirm),
        actions: [
          _cancelButton(context, () => Navigator.pop(context, false)),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 224),
            child: IntrinsicWidth(
              child: DdButton(
                label: l.posOpenShift,
                size: DdButtonSize.pos,
                loading: _busy,
                block: true,
                onPressed: _busy ? null : _submit,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ seller

/// Returns '' to reset to "the cashier", a user id, or null when cancelled.
Future<String?> pickSeller(BuildContext context, {String? current}) {
  return showFormDialog<String>(
    context,
    title: context.l10n.posSellerConsultant,
    width: DdSizesTokens.dialogMd,
    child: Consumer(
      builder: (context, ref, _) {
        final users = ref.watch(posActiveUsersProvider);
        final c = context.dd.colors;
        return Padding(
          padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s12, DdSpace.s24, DdSpace.s24),
          child: SizedBox(
            height: 380,
            child: AsyncView(
              value: users,
              data: (list) => Container(
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: DdRadius.borderLg,
                  border: Border.all(color: c.borderDefault),
                ),
                clipBehavior: Clip.antiAlias,
                child: ListView(
                  children: [
                    _SellerRow(
                      name: context.l10n.posCashierDefault,
                      icon: DdIcons.user,
                      selected: current == null,
                      onTap: () => Navigator.pop(context, ''),
                    ),
                    for (final u in list)
                      _SellerRow(
                        name: u.name,
                        role: Role.parse(u.role).labelIn(context.l10n),
                        selected: u.id == current,
                        onTap: () => Navigator.pop(context, u.id),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Radio row of the seller list (`dd-list-item` + `dd-radio`).
class _SellerRow extends StatelessWidget {
  const _SellerRow({required this.name, required this.selected, required this.onTap, this.role, this.icon});
  final String name;
  final String? role;
  final DdIconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Material(
      color: selected ? c.primarySubtle : c.surface,
      child: InkWell(
        onTap: onTap,
        hoverColor: c.surface2,
        child: Container(
          constraints: BoxConstraints(minHeight: role == null ? DdSizesTokens.rowPos : DdSizesTokens.controlPosXl),
          padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s8, DdSpace.s16, DdSpace.s8),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: selected ? c.primary : Colors.transparent, width: 3),
              bottom: BorderSide(color: c.borderSubtle),
            ),
          ),
          child: Row(children: [
            Container(
              width: 20,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: selected ? c.primary : c.borderStrong, width: selected ? 6 : 1.5),
                color: c.surface,
              ),
            ),
            const SizedBox(width: DdSpace.s12),
            PosAvatar(name: name, icon: icon),
            const SizedBox(width: DdSpace.s12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: dd.type.posBodyStrong.copyWith(color: c.textPrimary)),
                if (role != null) Text(role!, style: dd.type.body.copyWith(color: c.textTertiary)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ parked

/// Shows parked receipts. Returns the chosen one (already removed from the
/// list) or null.
Future<ParkedCart?> showParkedList(BuildContext context) {
  return showFormDialog<ParkedCart>(
    context,
    title: context.l10n.posParkedReceipts,
    width: DdSizesTokens.dialogLg,
    child: const _ParkedList(),
  );
}

class _ParkedList extends ConsumerWidget {
  const _ParkedList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parked = ref.watch(parkedCartsProvider);
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(DdSpace.s24, 0, DdSpace.s24, DdSpace.s24),
      child: AsyncView(
        value: parked,
        data: (list) {
          if (list.isEmpty) {
            return SizedBox(
              height: 260,
              child: Center(
                child: SingleChildScrollView(
                  child: DdEmptyState(title: l.posNoParked, message: l.posNoParkedHint),
                ),
              ),
            );
          }
          final sorted = [...list]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: DdSpace.s12),
                child: Text(l.posParkedTapHint, style: dd.type.body.copyWith(color: c.textTertiary)),
              ),
              Flexible(
                child: Container(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: DdRadius.borderLg,
                    border: Border.all(color: c.borderDefault),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: sorted.length,
                    separatorBuilder: (_, _) => Divider(height: 1, thickness: 1, color: c.borderSubtle),
                    itemBuilder: (_, i) {
                      final p = sorted[i];
                      final n = p.cart.lines.length;
                      final names = p.cart.lines.map((l) => l.name).take(3).join(', ');
                      final more = n > 3 ? ' ${l.posAndMore('${n - 3}')}' : '';
                      final sub = dd.type.body.copyWith(color: c.textTertiary);
                      return InkWell(
                        autofocus: i == 0,
                        hoverColor: c.surface2,
                        onTap: () async {
                          final taken = await ref.read(parkedCartsProvider.notifier).take(p.id);
                          if (context.mounted) Navigator.pop(context, taken);
                        },
                        child: Container(
                          constraints: const BoxConstraints(minHeight: DdSizesTokens.controlPosXl),
                          padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s8, DdSpace.s8, DdSpace.s8),
                          child: Row(children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    p.note ?? p.cart.customerName ?? l.posReceiptFrom(formatTime(p.createdAt)),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: dd.type.posBodyStrong.copyWith(color: c.textPrimary),
                                  ),
                                  Text(
                                    [
                                      formatDateTime(p.createdAt),
                                      if (p.cashierName != null) p.cashierName!,
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: sub,
                                  ),
                                  Text('$names$more', maxLines: 1, overflow: TextOverflow.ellipsis, style: sub),
                                ],
                              ),
                            ),
                            const SizedBox(width: DdSpace.s12),
                            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                              Text(
                                Money.format(p.grossTotal, withSymbol: false),
                                style: dd.type.posBodyStrong.copyWith(color: c.textPrimary, fontFeatures: _tab),
                              ),
                              Text(l.posPositions('$n'), style: sub),
                            ]),
                            const SizedBox(width: DdSpace.s8),
                            PosIconButton(
                              icon: DdIcons.trash,
                              tooltip: l.posDeleteParked,
                              color: c.dangerText,
                              onPressed: () async {
                                final ok = await confirm(
                                  context,
                                  title: l.posDeleteParkedQ,
                                  message: l.posDeleteParkedMessage,
                                  ok: l.commonDelete,
                                  destructive: true,
                                );
                                if (ok) await ref.read(parkedCartsProvider.notifier).remove(p.id);
                              },
                            ),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
