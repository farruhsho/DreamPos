// POS-48 «Аннулировать чек» (canvas pos/POS-48-void.dc.html): what the
// void gives back (cash, card, bonus, debt, gift card, stock), a required
// reason, and the submit through POS-13 when the cashier lacks `pos.void`
// (ROADMAP §7.1 row 14: the manager's PIN in the same command).
part of 'sale_detail.dart';

/// Opens POS-48 for [detail]. Returns true when the receipt was voided.
Future<bool> showVoidDialog(BuildContext context, SaleDetail detail) async {
  final r = await showFormDialog<bool>(
    context,
    title: context.l10n.salesVoidPromptTitle(docNo(detail.sale.number, detail.sale.deviceCode)),
    width: DdSizesTokens.dialogMd,
    child: VoidSaleForm(detail: detail),
  );
  return r ?? false;
}

/// What a void of [d] gives back, one line each (POS-48 «Что произойдёт»).
List<String> voidConsequences(SaleDetail d, [AppLocalizations? loc]) {
  final l = loc ?? L.current;
  int paid(String m) => d.payments.where((p) => p.method == m).fold(0, (a, p) => a + p.amount);
  final cash = paid('cash');
  return [
    if (cash > 0) l.salesVoidGiveCash(Money.format(cash)),
    for (final m in const ['card', 'transfer'])
      if (paid(m) > 0) l.salesVoidRefundBy(paymentMethodLabel(m, l), Money.format(paid(m))),
    if (paid('bonus') > 0) l.salesVoidBonusBack(Money.format(paid('bonus'), withSymbol: false)),
    if (d.sale.bonusEarned > 0) l.salesVoidBonusEarnedBack(Money.format(d.sale.bonusEarned, withSymbol: false)),
    if (paid('debt') > 0) l.salesVoidDebtBack(Money.format(paid('debt'))),
    for (final p in d.payments)
      if (p.method == 'gift_card') l.salesVoidGiftBack(Money.format(p.amount), p.reference ?? ''),
    l.salesVoidStockBack('${d.items.length}'),
  ];
}

class VoidSaleForm extends ConsumerStatefulWidget {
  const VoidSaleForm({super.key, required this.detail});
  final SaleDetail detail;

  @override
  ConsumerState<VoidSaleForm> createState() => _VoidSaleFormState();
}

class _VoidSaleFormState extends ConsumerState<VoidSaleForm> {
  /// Index of the chosen quick reason (0 cashier error, 1 refused, 2 other).
  int? _reason;
  final _comment = TextEditingController();
  bool _busy = false;
  bool _tried = false;
  String? _error;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  List<String> _reasons(AppLocalizations l) => [l.salesReasonCashierError, l.salesVoidReasonRefused, l.salesReasonOther];

  /// The reason stored on the sale, or null while it is incomplete.
  String? _reasonText(AppLocalizations l) {
    final c = _comment.text.trim();
    final i = _reason;
    if (i == null) return c.isEmpty ? null : c;
    if (i == 2) return c.isEmpty ? null : c;
    return c.isEmpty ? _reasons(l)[i] : '${_reasons(l)[i]}: $c';
  }

  Future<void> _submit() async {
    if (_busy) return;
    final l = context.l10n;
    setState(() => _tried = true);
    final reason = _reasonText(l);
    if (reason == null) return;
    final d = widget.detail;
    final user = ref.read(sessionProvider)!.user;
    final shift = ref.read(currentShiftProvider).value;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final done = await runWithApproval<bool>(
        context,
        ref,
        run: (ids) async {
          await ref.read(saleServiceProvider).voidSale(d.sale.id,
              userId: user.id,
              reason: reason,
              shiftId: shift?.id,
              ctx: CommandContext(Actor.user(user.id), approvalIds: ids));
          return true;
        },
      );
      if (!mounted) return;
      if (done == true) {
        Navigator.of(context).pop(true);
        return;
      }
      setState(() => _busy = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.detail;
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final t = dd.type;
    final session = ref.watch(sessionProvider);
    final needsPin = !(session?.can(Perm.voidSale) ?? false);
    final s = d.sale;
    final otherNeedsComment = _reason == 2 && _comment.text.trim().isEmpty;

    Widget bullet(String text) => Padding(
          padding: const EdgeInsets.only(bottom: DdSpace.s6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: DdSpace.s2),
                child: DdIcon(DdIcons.check, size: DdSizesTokens.iconSm, color: c.textTertiary),
              ),
              const SizedBox(width: DdSpace.s8),
              Expanded(child: Text(text, style: t.body.copyWith(color: c.textPrimary))),
            ],
          ),
        );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _submit,
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s24, DdSpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    [
                      formatDateTime(s.createdAt),
                      if (d.shift != null) l.salesShiftNo(docNo(d.shift!.number, d.shift!.deviceCode)),
                      if (d.cashierName != null) d.cashierName!,
                    ].join(' · '),
                    style: t.body.copyWith(color: c.textTertiary),
                  ),
                  const SizedBox(height: DdSpace.s12),
                  Container(
                    padding: const EdgeInsets.all(DdSpace.s16),
                    decoration: BoxDecoration(
                      color: c.surface2,
                      borderRadius: DdRadius.borderLg,
                      border: Border.all(color: c.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(l.salesVoidSum, style: t.label.copyWith(color: c.textSecondary))),
                            Text(Money.format(s.total),
                                key: const Key('void-total'), style: t.heading3.copyWith(color: c.textPrimary)),
                          ],
                        ),
                        for (final p in d.payments)
                          Row(
                            children: [
                              Expanded(
                                child: Text(paymentMethodLabel(p.method, l),
                                    style: t.bodySm.copyWith(color: c.textTertiary)),
                              ),
                              Text(Money.format(p.amount), style: t.bodySm.copyWith(color: c.textTertiary)),
                            ],
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DdSpace.s16),
                  Text(l.salesVoidWhatHappens, style: t.bodyStrong.copyWith(color: c.textPrimary)),
                  const SizedBox(height: DdSpace.s8),
                  for (final line in voidConsequences(d, l)) bullet(line),
                  const SizedBox(height: DdSpace.s12),
                  Text(l.salesReasonRequiredLabel, style: t.bodyStrong.copyWith(color: c.textPrimary)),
                  const SizedBox(height: DdSpace.s8),
                  Wrap(
                    spacing: DdSpace.s8,
                    runSpacing: DdSpace.s8,
                    children: [
                      for (final (i, r) in _reasons(l).indexed)
                        ChoiceChip(
                          key: Key('void-reason-$i'),
                          label: Text(r),
                          labelStyle: t.body.copyWith(color: _reason == i ? c.primaryText : c.textPrimary),
                          selected: _reason == i,
                          selectedColor: c.primarySubtle,
                          backgroundColor: c.surface,
                          side: BorderSide(color: _reason == i ? c.primary : c.borderDefault),
                          showCheckmark: false,
                          onSelected: _busy ? null : (_) => setState(() => _reason = i),
                        ),
                    ],
                  ),
                  const SizedBox(height: DdSpace.s12),
                  DdTextField(
                    key: const Key('void-comment'),
                    controller: _comment,
                    label: _reason == 2 ? '${l.salesVoidComment} *' : l.salesVoidComment,
                    errorText: _tried && _reasonText(l) == null
                        ? (otherNeedsComment ? l.salesVoidCommentRequired : l.salesReasonRequired)
                        : null,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _submit(),
                  ),
                  if (needsPin) ...[
                    const SizedBox(height: DdSpace.s12),
                    DdBanner(variant: DdBannerVariant.info, message: l.salesVoidPinNext),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: DdSpace.s12),
                    DdBanner(key: const Key('void-error'), variant: DdBannerVariant.danger, message: _error!),
                  ],
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s12, DdSpace.s24, DdSpace.s16),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: DdSpace.s8,
              runSpacing: DdSpace.s8,
              children: [
                SalesButton(
                  label: l.salesVoidKeep,
                  onPressed: _busy ? null : () => Navigator.of(context).pop(false),
                ),
                DdButton(
                  key: const Key('void-submit'),
                  variant: DdButtonVariant.danger,
                  ddIcon: DdIcons.ban,
                  loading: _busy,
                  label: l.salesVoid,
                  onPressed: _busy ? null : _submit,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
