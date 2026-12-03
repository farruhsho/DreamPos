// Payment dialog: big total, cash with live change and quick tenders, split
// payments (card / transfer / bonus / debt / gift card). Calls checkout.
import 'dart:math';

import 'package:drift/drift.dart' hide Column;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/money.dart';
import '../../../core/providers.dart';
import '../../../core/design/design.dart';
import '../../../core/widgets/widgets.dart';
import '../../../domain/posting/command_context.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m08_pos/domain/sale_service.dart';
import '../../../modules/m08_pos/application/cart_controller.dart';
import '../pos_providers.dart';
import '../../../modules/m08_pos/domain/tender.dart';
import '../../../app/approval_dialog.dart';
import 'pos_ui.dart';
import '../../../modules/m08_pos/application/providers.dart';

/// Pure payment math (unit-tested). Amounts in minor units.
class PaymentSplit {
  const PaymentSplit({
    required this.total,
    this.cash = 0,
    this.card = 0,
    this.transfer = 0,
    this.bonus = 0,
    this.debt = 0,
    this.gift = 0,
  });
  final int total;
  final int cash;
  final int card;
  final int transfer;
  final int bonus;
  final int debt;
  final int gift;

  int get nonCash => card + transfer + bonus + debt + gift;
  int get cashNeeded => max(0, total - nonCash);
  int get change => max(0, cash - cashNeeded);
  int get missing => max(0, cashNeeded - cash);
  bool get nonCashTooBig => nonCash > total;

  /// Error message to show, or null if the split can be submitted.
  String? get error => errorIn(L.current);

  String? errorIn(AppLocalizations l) {
    if (nonCashTooBig) {
      return l.posNonCashOver(Money.format(nonCash - total));
    }
    if (missing > 0) return l.posMissing(Money.format(missing));
    if (cashNeeded == 0 && cash > 0) return l.posCashNotNeeded;
    return null;
  }
}

/// Width of the "Всё" / "Проверить" buttons, so every method field lines up
/// (narrower on phones, where every pixel of the field counts).
double _trailingWidth(BuildContext context) => context.isCompact ? 84 : 96;

class PaymentDialog extends ConsumerStatefulWidget {
  const PaymentDialog({
    super.key,
    required this.cart,
    required this.total,
    required this.cashierId,
    this.shiftId,
    this.registerId,
    this.customer,
    this.cashTotal,
  });

  final CartState cart;
  /// Total for any payment that includes non-cash methods (no rounding).
  final int total;
  final String cashierId;
  final String? shiftId;
  /// Register bound to this device (Settings > Кассы), if any.
  final String? registerId;
  final Customer? customer;
  /// Total when the whole receipt is paid in cash: rounded down by the
  /// `cash_rounding` setting (D-015). Null = quote it when the dialog opens.
  final int? cashTotal;

  @override
  ConsumerState<PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends ConsumerState<PaymentDialog> {
  /// Command id of this dialog (plan_engine §7): kept across retries, so a
  /// repeated press finds the document the first one posted.
  final _commandId = newId();

  /// Grants POS-13 issued while this dialog was open (kept for a retry).
  final _grants = <String>[];
  late final _cash = TextEditingController(text: Money.toInput(widget.cashTotal ?? widget.total));
  final _card = TextEditingController();
  final _transfer = TextEditingController();
  final _transferRef = TextEditingController();
  final _bonus = TextEditingController();
  final _debt = TextEditingController();
  final _gift = TextEditingController();
  final _giftCode = TextEditingController();
  final _cashFocus = FocusNode();

  bool _cashTouched = false;
  bool _busy = false;
  String? _serverError;
  GiftCard? _giftCard;
  String? _giftError;
  bool _checkingGift = false;
  bool _showMore = false;
  // the split card (POS-21): scrolled into view when a method opens it
  final _splitKey = GlobalKey();

  void _openSplit() {
    setState(() => _showMore = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _splitKey.currentContext;
      if (!mounted || ctx == null) return;
      // the card is the last block of the column: show it with its padding
      final pos = Scrollable.maybeOf(ctx)?.position;
      if (pos != null && pos.pixels < pos.maxScrollExtent) pos.jumpTo(pos.maxScrollExtent);
    });
  }
  int? _quotedCashTotal;
  int _debtDays = 14;
  late DateTime _debtDue = _dueIn(14);

  static const debtDueChoices = [7, 14, 30];

  static DateTime _dueIn(int days) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + days);
  }

  @override
  void initState() {
    super.initState();
    _cash.selection = TextSelection(baseOffset: 0, extentOffset: _cash.text.length);
    for (final c in [_card, _transfer, _bonus, _debt, _gift]) {
      c.addListener(_onNonCashChanged);
    }
    _cash.addListener(() => setState(() => _serverError = null));
    if (widget.cashTotal == null) _loadCashTotal();
  }

  /// Quotes the cash-only total (cash rounding) when the caller did not.
  Future<void> _loadCashTotal() async {
    try {
      final q = await ref.read(saleServiceProvider).quote(widget.cart.toRequest(
          cashierId: widget.cashierId,
          applyCashRounding: true,
          payments: [PaymentInput('cash', widget.total)]));
      if (!mounted || q.total == widget.total) return;
      setState(() => _quotedCashTotal = q.total);
      // keep the prefilled cash in step with the (rounded) amount due
      if (!_cashTouched && _nonCash == 0) _cash.text = Money.toInput(q.total);
    } catch (_) {
      // no rounding preview: checkout still rounds consistently
    }
  }

  /// Amount due when everything is paid in cash (rounded down).
  int get _cashTotal => widget.cashTotal ?? _quotedCashTotal ?? widget.total;

  int get _nonCash => _v(_card) + _v(_transfer) + _v(_bonus) + _v(_debt) + _v(_gift);

  /// Rounding applies only while the receipt is paid in cash alone.
  bool get _cashOnly => _nonCash == 0;

  @override
  void dispose() {
    for (final c in [_cash, _card, _transfer, _transferRef, _bonus, _debt, _gift, _giftCode]) {
      c.dispose();
    }
    _cashFocus.dispose();
    super.dispose();
  }

  int _v(TextEditingController c) => c.text.trim().isEmpty ? 0 : (Money.parse(c.text) ?? 0);

  PaymentSplit get _split => PaymentSplit(
        total: _cashOnly ? _cashTotal : widget.total,
        cash: _v(_cash),
        card: _v(_card),
        transfer: _v(_transfer),
        bonus: _v(_bonus),
        debt: _v(_debt),
        gift: _v(_gift),
      );

  void _onNonCashChanged() {
    // While the cashier has not typed a cash amount, keep cash = remainder.
    if (!_cashTouched) {
      final need = _split.cashNeeded;
      final t = need == 0 ? '' : Money.toInput(need);
      if (_cash.text != t) _cash.text = t;
    }
    setState(() => _serverError = null);
  }

  void _setCash(int v) {
    _cashTouched = true;
    _cash.text = Money.toInput(v);
    _cashFocus.requestFocus();
    _cash.selection = TextSelection(baseOffset: 0, extentOffset: _cash.text.length);
  }

  void _setDebtDays(int days) => setState(() {
        _debtDays = days;
        _debtDue = _dueIn(days);
      });

  Future<void> _pickDebtDue() async {
    final today = _dueIn(0);
    final picked = await showDatePicker(
      context: context,
      initialDate: _debtDue,
      firstDate: today.add(const Duration(days: 1)),
      lastDate: today.add(const Duration(days: 730)),
      helpText: context.l10n.posDebtDue,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _debtDue = DateTime(picked.year, picked.month, picked.day);
      final days = _debtDue.difference(today).inDays;
      _debtDays = debtDueChoices.contains(days) ? days : 0;
    });
  }

  /// Due date of the debt part: quick chips (+7/14/30 days) and a calendar
  /// (POS-25-credit).
  Widget _debtDueRow(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    Widget chip(Widget label, bool selected, VoidCallback onTap, {Key? key, Widget? avatar, String? tooltip}) =>
        ChoiceChip(
          key: key,
          avatar: avatar,
          tooltip: tooltip,
          label: label,
          selected: selected,
          showCheckmark: false,
          onSelected: (_) => onTap(),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: const StadiumBorder(),
          side: BorderSide(color: selected ? c.primary : c.borderDefault),
          backgroundColor: c.surface,
          selectedColor: c.primarySubtle,
          surfaceTintColor: Colors.transparent,
          labelStyle: dd.type.body.copyWith(
            fontWeight: FontWeight.w500,
            color: selected ? c.primaryText : c.textPrimary,
          ),
        );
    return Padding(
      key: const Key('pay-debt-due'),
      padding: const EdgeInsets.only(top: DdSpace.s12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(l.posDebtDue, style: dd.type.label.copyWith(color: c.textSecondary)),
        const SizedBox(height: DdSpace.s6),
        Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final d in debtDueChoices)
              chip(Text(l.posDays('$d')), _debtDays == d, () => _setDebtDays(d)),
            ActionChip(
              key: const Key('pay-debt-date'),
              tooltip: l.posPickDate,
              avatar: DdIcon(DdIcons.calendar, size: DdSizesTokens.iconSm, color: c.textSecondary),
              label: Text(l.posUntil(formatDate(_debtDue))),
              onPressed: _pickDebtDue,
              shape: const StadiumBorder(),
              side: BorderSide(color: c.borderDefault),
              backgroundColor: c.surface,
              surfaceTintColor: Colors.transparent,
              labelStyle: dd.type.body.copyWith(fontWeight: FontWeight.w500, color: c.textPrimary),
            ),
          ],
        ),
      ]),
    );
  }

  /// Puts the whole remaining amount on a non-cash method.
  void _payAllBy(TextEditingController c, {int? cap}) {
    final others = _split.nonCash - _v(c);
    var amount = max(0, widget.total - others);
    if (cap != null) amount = min(amount, cap);
    _cashTouched = false;
    c.text = amount == 0 ? '' : Money.toInput(amount);
    _onNonCashChanged();
  }

  // ---- loyalty / debt limits
  bool get _loyaltyEnabled => ref.read(settingProvider('loyalty_enabled')) == '1';
  double get _maxRedeemPct =>
      double.tryParse(ref.read(settingProvider('loyalty_max_redeem_percent')) ?? '') ?? 100;
  int get _maxBonus {
    final c = widget.customer;
    if (c == null) return 0;
    return min(c.bonusBalance, Money.percent(widget.total, _maxRedeemPct));
  }

  int? get _debtAvailable {
    final c = widget.customer;
    if (c == null) return 0;
    if (c.debtLimit <= 0) return null; // no limit configured
    return max(0, c.debtLimit - c.debtBalance);
  }

  String? _validateExtras() {
    final s = _split;
    final l = context.l10n;
    if (s.bonus > 0 && s.bonus > _maxBonus) {
      return l.posBonusMax(Money.format(_maxBonus));
    }
    final avail = _debtAvailable;
    if (s.debt > 0 && avail != null && s.debt > avail) {
      return l.posCreditExceeded(Money.format(avail));
    }
    if (s.gift > 0) {
      if (_giftCard == null) return l.posCheckGiftCode;
      if (s.gift > _giftCard!.balance) {
        return l.posGiftOnly(Money.format(_giftCard!.balance));
      }
    }
    return null;
  }

  Future<void> _checkGift() async {
    final code = normalizeGiftCode(_giftCode.text);
    final l = context.l10n;
    if (code.isEmpty) {
      setState(() => _giftError = l.posEnterGiftCode);
      return;
    }
    setState(() {
      _checkingGift = true;
      _giftError = null;
      _giftCard = null;
    });
    try {
      final db = ref.read(databaseProvider);
      final card = await (db.select(db.giftCards)
            ..where((g) => g.code.equals(code) & g.deletedAt.isNull()))
          .getSingleOrNull();
      String? err;
      if (card == null) {
        err = l.posGiftNotFound;
      } else if (card.status != 'active') {
        err = l.posGiftInactive(card.status == 'used' ? l.posGiftUsed : card.status);
      } else if (card.expiresAt != null && DateTime.now().isAfter(card.expiresAt!)) {
        err = l.posGiftExpired(formatDate(card.expiresAt!));
      } else if (card.balance <= 0) {
        err = l.posGiftEmpty;
      }
      if (!mounted) return;
      setState(() {
        _giftError = err;
        _giftCard = err == null ? card : null;
      });
      if (err == null) _payAllBy(_gift, cap: card!.balance);
    } catch (e) {
      if (mounted) setState(() => _giftError = errorText(e));
    } finally {
      if (mounted) setState(() => _checkingGift = false);
    }
  }

  Future<void> _confirm() async {
    if (_busy) return;
    final s = _split;
    final err = s.errorIn(context.l10n) ?? _validateExtras();
    if (err != null) {
      setState(() => _serverError = err);
      return;
    }
    setState(() {
      _busy = true;
      _serverError = null;
    });
    final payments = <PaymentInput>[
      if (s.cash > 0) PaymentInput('cash', s.cash),
      if (s.card > 0) PaymentInput('card', s.card),
      if (s.transfer > 0)
        PaymentInput('transfer', s.transfer,
            reference: _transferRef.text.trim().isEmpty ? null : _transferRef.text.trim()),
      if (s.bonus > 0) PaymentInput('bonus', s.bonus),
      if (s.debt > 0) PaymentInput('debt', s.debt),
      if (s.gift > 0) PaymentInput('gift_card', s.gift, reference: _giftCard?.code),
    ];
    try {
      // The cart's discount grants, plus any a manager confirms now (POS-13:
      // a discount of a restored cart, a debt or price over the limit), in
      // the same command (§22 #1).
      final res = await runWithApproval<CheckoutResult>(
        context,
        ref,
        approvalIds: [...widget.cart.grantIds, ..._grants],
        registerId: widget.registerId,
        onGranted: _grants.addAll,
        run: (ids) => ref.read(saleServiceProvider).checkout(
            widget.cart.toRequest(
              cashierId: widget.cashierId,
              shiftId: widget.shiftId,
              registerId: widget.registerId,
              payments: payments,
              applyCashRounding: s.nonCash == 0,
              debtDueDate: s.debt > 0 ? _debtDue : null,
            ),
            ctx: CommandContext(Actor.user(widget.cashierId),
                registerId: widget.registerId, commandId: _commandId, approvalIds: ids)),
      );
      if (!mounted) return;
      if (res == null) {
        setState(() => _busy = false);
        return;
      }
      Navigator.pop(context, res);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _serverError = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final s = _split;
    final customer = widget.customer;
    final loyalty = customer != null && _loyaltyEnabled && customer.bonusBalance > 0;
    final hasNonCash = s.nonCash > 0;
    final l = context.l10n;
    final extrasError = _validateExtras();
    final canConfirm = s.errorIn(l) == null && extrasError == null && !_busy;
    final tenders =
        quickTenders(s.cashNeeded, Money.currency, notes: ref.watch(posBanknotesProvider));
    final rounding = hasNonCash ? 0 : widget.total - _cashTotal;
    // no keyboard hints on phones
    final compact = context.isCompact;
    final screen = MediaQuery.sizeOf(context);
    // POS-20: methods column + main column from 1100 px, one column below
    final twoCols = screen.width >= 1100;
    final keys = posIsDesktop && !compact;
    const tab = [FontFeature.tabularFigures()];
    final showSplit = _showMore || hasNonCash;

    // ---- payment methods (`dd-paymethod`)
    final methods = <Widget>[
      _PayMethod(
        icon: DdIcons.banknote,
        label: l.payCash,
        amount: s.cash > 0 ? Money.format(s.cash, withSymbol: false) : null,
        active: !hasNonCash,
        compact: !twoCols,
        onTap: () {
          _cashFocus.requestFocus();
          _cash.selection = TextSelection(baseOffset: 0, extentOffset: _cash.text.length);
        },
      ),
      _PayMethod(
        icon: DdIcons.card,
        label: l.posByCard,
        amount: s.card > 0 ? Money.format(s.card, withSymbol: false) : null,
        done: s.card > 0,
        compact: !twoCols,
        onTap: () {
          _payAllBy(_card);
          _openSplit();
          _cashFocus.requestFocus();
        },
      ),
      _PayMethod(
        icon: DdIcons.landmark,
        label: l.posByTransfer,
        amount: s.transfer > 0 ? Money.format(s.transfer, withSymbol: false) : null,
        done: s.transfer > 0,
        compact: !twoCols,
        onTap: () {
          _payAllBy(_transfer);
          _openSplit();
          _cashFocus.requestFocus();
        },
      ),
      if (loyalty)
        _PayMethod(
          icon: DdIcons.coins,
          label: l.payBonus,
          sub: twoCols ? Money.format(customer.bonusBalance) : null,
          amount: s.bonus > 0 ? Money.format(s.bonus, withSymbol: false) : null,
          done: s.bonus > 0,
          compact: !twoCols,
          onTap: _openSplit,
        ),
      _PayMethod(
        icon: DdIcons.notebook,
        label: l.payDebt,
        sub: customer == null && twoCols ? l.posSelectCustomerForDebt : null,
        amount: s.debt > 0 ? Money.format(s.debt, withSymbol: false) : null,
        done: s.debt > 0,
        compact: !twoCols,
        onTap: customer == null ? null : _openSplit,
      ),
      _PayMethod(
        icon: DdIcons.gift,
        label: l.payGiftCard,
        amount: s.gift > 0 ? Money.format(s.gift, withSymbol: false) : null,
        done: s.gift > 0,
        compact: !twoCols,
        onTap: _openSplit,
      ),
      _PayMethod(
        icon: DdIcons.split,
        label: l.posMixed,
        active: _showMore && !hasNonCash,
        compact: !twoCols,
        onTap: _openSplit,
      ),
    ];

    Widget methodRow({
      required DdIconData icon,
      required String label,
      required TextEditingController c,
      String? helper,
      int? cap,
      Widget? extra,
    }) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!compact) ...[
              Padding(
                padding: const EdgeInsets.only(top: DdSpace.s8),
                child: _IconTile(icon: icon),
              ),
              const SizedBox(width: DdSpace.s12),
            ],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                MoneyField(label: label, controller: c, onSubmitted: (_) => _confirm()),
                // own Text instead of the field's helper: it wraps on phones
                // instead of being cut off with an ellipsis
                if (helper != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(DdSpace.s4, DdSpace.s4, 0, 0),
                    child: Text(helper, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
                  ),
                ?extra,
              ]),
            ),
            const SizedBox(width: DdSpace.s8),
            // min width, grows for longer translated labels
            ConstrainedBox(
              constraints: BoxConstraints(minWidth: _trailingWidth(context)),
              child: IntrinsicWidth(
                child: DdButton(
                  label: l.posAll,
                  variant: DdButtonVariant.ghost,
                  size: DdButtonSize.pos,
                  block: true,
                  onPressed: () => _payAllBy(c, cap: cap),
                ),
              ),
            ),
          ]),
        );

    final rows = <Widget>[
      methodRow(icon: DdIcons.card, label: l.payCard, c: _card),
      methodRow(
        icon: DdIcons.landmark,
        label: l.payTransfer,
        c: _transfer,
        extra: _v(_transfer) > 0
            ? Padding(
                padding: const EdgeInsets.only(top: DdSpace.s8),
                child: DdTextField(
                  controller: _transferRef,
                  label: l.posTransferRef,
                ),
              )
            : null,
      ),
      if (loyalty)
        methodRow(
          icon: DdIcons.coins,
          label: l.payBonus,
          c: _bonus,
          cap: _maxBonus,
          helper: l.posBonusHelper(Money.format(customer.bonusBalance), Money.format(_maxBonus)),
        ),
      if (customer != null)
        methodRow(
          icon: DdIcons.notebook,
          label: l.payDebt,
          c: _debt,
          cap: _debtAvailable,
          helper: _debtAvailable == null
              ? l.posDebtNoLimit(Money.format(customer.debtBalance))
              : l.posDebtHelper(Money.format(customer.debtBalance), Money.format(customer.debtLimit),
                  Money.format(_debtAvailable!)),
          extra: s.debt > 0 ? _debtDueRow(context) : null,
        )
      else
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
          child: Row(children: [
            DdIcon(DdIcons.info, size: DdSizesTokens.iconSm, color: c.textTertiary),
            const SizedBox(width: DdSpace.s8),
            Expanded(
              child: Text(compact ? l.posSelectCustomerForDebt : l.posSelectCustomerForDebtF4,
                  style: dd.type.bodySm.copyWith(color: c.textTertiary)),
            ),
          ]),
        ),
      // ---- gift card
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // icon and button line up with the field under its label
          // (`dd-field__label` 18 + 6 gap)
          if (!compact) ...[
            const Padding(padding: EdgeInsets.only(top: DdSpace.s32), child: _IconTile(icon: DdIcons.gift)),
            const SizedBox(width: DdSpace.s12),
          ],
          Expanded(
            child: DdTextField(
              controller: _giftCode,
              label: l.posGiftCode,
              errorText: _giftError,
              helper: _giftCard == null
                  ? null
                  : l.posGiftBalance(Money.format(_giftCard!.balance)) +
                      (_giftCard!.expiresAt == null ? '' : ' · ${l.posUntil(formatDate(_giftCard!.expiresAt!))}'),
              onChanged: (_) {
                if (_giftCard != null || _giftError != null) {
                  setState(() {
                    _giftCard = null;
                    _giftError = null;
                    _gift.clear();
                  });
                }
              },
              onSubmitted: (_) => _checkGift(),
            ),
          ),
          const SizedBox(width: DdSpace.s8),
          // own width: the check label is wider than the "all" column
          Container(
            padding: const EdgeInsets.only(top: DdSpace.s24),
            constraints: BoxConstraints(minWidth: _trailingWidth(context)),
            child: IntrinsicWidth(
              child: DdButton(
                label: l.posCheck,
                variant: DdButtonVariant.secondary,
                size: DdButtonSize.pos,
                block: true,
                onPressed: _checkingGift ? null : _checkGift,
              ),
            ),
          ),
        ]),
      ),
      if (_giftCard != null)
        methodRow(icon: DdIcons.gift, label: l.posPayByGift, c: _gift, cap: _giftCard!.balance),
    ];

    // ---- main column
    final figure = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.posToPay, style: dd.type.posLabel.copyWith(color: c.textSecondary)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(Money.format(s.total, withSymbol: false),
                  key: const Key('pay-total'), style: dd.type.posTotal.copyWith(color: c.textPrimary)),
              const SizedBox(width: DdSpace.s6),
              Text(Money.currency.symbol, style: dd.type.posHeading.copyWith(color: c.textSecondary)),
            ],
          ),
        ),
      ],
    );
    final roundingText = rounding > 0
        ? Text(l.posRounding(Money.format(rounding)),
            key: const Key('pay-rounding'), style: dd.type.body.copyWith(color: c.textTertiary))
        : null;

    final main = <Widget>[
      if (compact) ...[
        figure,
        ?roundingText,
      ] else
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: figure),
          if (roundingText != null) ...[const SizedBox(width: DdSpace.s12), roundingText],
        ]),
      if (!twoCols) ...[
        const SizedBox(height: DdSpace.s16),
        Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: methods),
      ],
      SizedBox(height: compact ? DdSpace.s16 : DdSpace.s20),
      // ---- cash (`dd-input-group--pos dd-money`)
      PosFieldLabel(l.posCashReceived),
      TextFormField(
        key: const Key('pay-cash'),
        controller: _cash,
        focusNode: _cashFocus,
        autofocus: true,
        textAlign: TextAlign.right,
        style: dd.type.posHeading.copyWith(color: c.textPrimary, fontFeatures: tab),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s]'))],
        decoration: posInputDecoration(
          context,
          helper: hasNonCash ? l.posCashNeeded(Money.format(s.cashNeeded)) : null,
          prefix: Padding(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
            child: DdIcon(DdIcons.banknote, size: DdSizesTokens.iconLg, color: c.textSecondary),
          ),
          suffixText: Money.currency.symbol,
        ),
        onChanged: (_) {
          _cashTouched = true;
          setState(() {});
        },
        onFieldSubmitted: (_) => _confirm(),
      ),
      const SizedBox(height: DdSpace.s12),
      // Quick tenders (`ps-tenders`): the chip matching the typed cash is
      // shown as selected. Amounts go without the currency: the field
      // already shows it.
      Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: [
        _tender(context, key: const Key('pay-exact'), label: l.posNoChange,
            selected: s.cashNeeded > 0 && s.cash == s.cashNeeded, onTap: () => _setCash(s.cashNeeded)),
        for (final v in tenders)
          _tender(context, label: Money.format(v, withSymbol: false), selected: s.cash == v, onTap: () => _setCash(v)),
      ]),
      SizedBox(height: compact ? DdSpace.s16 : DdSpace.s20),
      // ---- change / missing
      _ChangeBox(split: s, wide: !compact),
      if (showSplit) ...[
        SizedBox(height: compact ? DdSpace.s16 : DdSpace.s20),
        if (hasNonCash && s.missing == 0 && !s.nonCashTooBig) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: DdStatusPill(label: l.posSplitComplete, tone: DdTone.success),
          ),
          const SizedBox(height: DdSpace.s8),
        ],
        // POS-21 `dd-card dd-list`: one card, rows split by border-subtle
        Container(
          key: _splitKey,
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: DdRadius.borderLg,
            border: Border.all(color: c.borderDefault),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: c.borderSubtle),
              rows[i],
            ],
          ]),
        ),
      ],
    ];

    final mainScroll = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        compact ? DdSpace.s16 : DdSpace.s24,
        compact ? DdSpace.s12 : DdSpace.s20,
        compact ? DdSpace.s16 : DdSpace.s24,
        compact ? DdSpace.s12 : DdSpace.s20,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: main),
    );

    final error = _serverError ?? extrasError;
    final errText = error == null
        ? null
        : Text(error, key: const Key('pay-error'), style: dd.type.bodyStrong.copyWith(color: c.dangerText));
    final confirm = SizedBox(
      height: DdSizesTokens.controlPosXl,
      child: FilledButton(
        key: const Key('pay-confirm'),
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(compact ? 0 : 360, DdSizesTokens.controlPosXl)),
          shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: DdRadius.borderXl)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: DdSpace.s24)),
          elevation: const WidgetStatePropertyAll(0),
          textStyle: WidgetStatePropertyAll(dd.type.posButton),
          backgroundColor: WidgetStateProperty.resolveWith((st) {
            if (st.contains(WidgetState.disabled)) return c.surface3;
            if (st.contains(WidgetState.pressed)) return c.primaryPressed;
            if (st.contains(WidgetState.hovered)) return c.primaryHover;
            return c.primary;
          }),
          foregroundColor: WidgetStateProperty.resolveWith(
            (st) => st.contains(WidgetState.disabled) ? c.textDisabled : c.onPrimary,
          ),
        ),
        onPressed: canConfirm ? _confirm : null,
        child: Row(mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
          if (_busy) ...[
            SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary)),
            const SizedBox(width: DdSpace.s12),
          ],
          // the two-column footer gives the button an unbounded width
          if (twoCols)
            Text(_busy ? l.posProcessing : l.posConfirmPay, maxLines: 1)
          else
            Flexible(
              fit: compact ? FlexFit.tight : FlexFit.loose,
              child: Text(_busy ? l.posProcessing : l.posConfirmPay, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          if (!_busy) ...[
            const SizedBox(width: DdSpace.s16),
            if (keys)
              PosKbd('Enter', inverse: true, color: canConfirm ? c.onPrimary : c.textDisabled)
            else
              const DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconLg),
          ],
        ]),
      ),
    );
    final footer = Container(
      padding: EdgeInsets.fromLTRB(
        compact ? DdSpace.s16 : DdSpace.s24,
        compact ? DdSpace.s12 : DdSpace.s16,
        compact ? DdSpace.s16 : DdSpace.s24,
        compact ? DdSpace.s12 : DdSpace.s16,
      ),
      decoration: BoxDecoration(color: c.surfaceRaised, border: Border(top: BorderSide(color: c.borderSubtle))),
      child: twoCols
          ? Row(children: [
              Expanded(
                child: errText ??
                    (keys
                        ? Wrap(spacing: DdSpace.s16, runSpacing: DdSpace.s4, children: [
                            PosKeyHint(keys: const ['Esc'], label: l.posHintClose),
                            PosKeyHint(keys: const ['Enter'], label: l.posHintConfirm),
                          ])
                        : const SizedBox.shrink()),
              ),
              const SizedBox(width: DdSpace.s16),
              confirm,
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (errText != null) Padding(padding: const EdgeInsets.only(bottom: DdSpace.s8), child: errText),
              confirm,
            ]),
    );

    // ---- header (`ps-dlg`)
    final header = PosDialogHeader(
      title: l.commonPayment,
      subtitle: l.posPositions('${widget.cart.lines.length}'),
      trailing: customer == null || compact
          ? null
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: Container(
                height: DdSizesTokens.controlLg,
                padding: const EdgeInsets.fromLTRB(DdSpace.s4, DdSpace.s4, DdSpace.s16, DdSpace.s4),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: DdRadius.borderFull,
                  border: Border.all(color: c.borderDefault),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  PosAvatar(name: customer.name, size: 34),
                  const SizedBox(width: DdSpace.s8),
                  Flexible(
                    child: Text(l.posCustomerValue(customer.name),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
                  ),
                ]),
              ),
            ),
      closeTooltip: l.posCloseEsc,
      onClose: _busy ? null : () => Navigator.pop(context),
    );

    final Widget body = twoCols
        ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              width: 288,
              decoration: BoxDecoration(
                color: c.surface2,
                border: Border(right: BorderSide(color: c.borderSubtle)),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(DdSpace.s16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var i = 0; i < methods.length; i++) ...[
                    if (i > 0) const SizedBox(height: DdSpace.s6),
                    methods[i],
                  ],
                ]),
              ),
            ),
            Expanded(child: mainScroll),
          ])
        : mainScroll;

    return PopScope(
      // never close while checkout runs: the sale could be recorded while the
      // cart stays filled, inviting a second (duplicate) sale.
      canPop: !_busy,
      child: Focus(
        // Enter confirms even when no text field has focus (e.g. after the
        // "Картой" button was used). Fields and buttons keep their own Enter.
        onKeyEvent: (node, e) {
          if (e is! KeyDownEvent) return KeyEventResult.ignored;
          if (e.logicalKey != LogicalKeyboardKey.enter && e.logicalKey != LogicalKeyboardKey.numpadEnter) {
            return KeyEventResult.ignored;
          }
          final f = FocusManager.instance.primaryFocus;
          if (f == null || f == node || f is FocusScopeNode) {
            if (canConfirm) _confirm();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        // Esc closes, as the footer hint and the close tooltip say
        // (release/1.0 7fa893f). The route is not barrier-dismissible, so
        // Flutter's own Esc (DismissIntent) is off: this action takes it.
        // A text field still sees DismissIntent first and only closes its
        // open context menu; PopScope keeps the dialog open during checkout.
        child: Actions(
          actions: <Type, Action<Intent>>{
            DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) {
              if (!_busy) Navigator.maybePop(context);
              return null;
            }),
          },
          // Own scope: a click outside a field (Windows unfocuses to the
          // nearest scope) leaves the focus inside this dialog, so Esc and
          // Enter still reach it.
          child: FocusScope(
            child: Dialog(
              insetPadding: compact ? EdgeInsets.zero : const EdgeInsets.all(DdSpace.s16),
              backgroundColor: c.surfaceRaised,
              surfaceTintColor: Colors.transparent,
              shape: compact
                  ? const RoundedRectangleBorder()
                  : const RoundedRectangleBorder(borderRadius: DdRadius.borderXl),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: twoCols ? 1040 : (compact ? double.infinity : DdSizesTokens.dialogMd),
                  maxHeight: compact ? double.infinity : screen.height * 0.95,
                ),
                child: Column(
                  mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    Flexible(fit: compact ? FlexFit.tight : FlexFit.loose, child: body),
                    footer,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Quick tender (`ps-tenders` item): still a [ChoiceChip] whose label is
  /// exactly the amount text.
  Widget _tender(BuildContext context,
      {Key? key, required String label, required bool selected, required VoidCallback onTap}) {
    final dd = context.dd;
    final c = dd.colors;
    return ChoiceChip(
      key: key,
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onTap(),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s16),
      shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderLg),
      side: BorderSide(color: selected ? c.primary : c.borderDefault, width: selected ? 2 : 1),
      backgroundColor: c.surface,
      selectedColor: c.primarySubtle,
      surfaceTintColor: Colors.transparent,
      labelStyle: dd.type.posBodyStrong.copyWith(
        color: selected ? c.primaryText : c.textPrimary,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// 40 px icon tile of a payment row (`dd-paymethod__icon`).
class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon, this.fg, this.bg});
  final DdIconData icon;
  final Color? fg;
  final Color? bg;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Container(
      width: DdSizesTokens.avatarLg,
      height: DdSizesTokens.avatarLg,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg ?? c.surface2, borderRadius: DdRadius.borderMd),
      child: DdIcon(icon, size: DdSizesTokens.iconLg, color: fg ?? c.textSecondary),
    );
  }
}

/// Payment method button (`dd-paymethod`): icon tile, label, optional small
/// line and amount. Active: primary; done (has an amount): success.
class _PayMethod extends StatelessWidget {
  const _PayMethod({
    required this.icon,
    required this.label,
    required this.onTap,
    this.sub,
    this.amount,
    this.active = false,
    this.done = false,
    this.compact = false,
  });

  final DdIconData icon;
  final String label;
  final String? sub;
  final String? amount;
  final bool active;
  final bool done;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final enabled = onTap != null;
    final border = !enabled
        ? c.borderSubtle
        : active
        ? c.primary
        : done
        ? c.successBorder
        : c.borderDefault;
    final bg = !enabled
        ? c.surface2
        : active
        ? c.primarySubtle
        : c.surface;
    final (Color tileBg, Color tileFg) = !enabled
        ? (c.surface3, c.textDisabled)
        : active
        ? (c.primary, c.onPrimary)
        : done
        ? (c.successSubtle, c.successText)
        : (c.surface2, c.textSecondary);
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: DdRadius.borderLg,
        side: BorderSide(color: border, width: active ? 2 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        canRequestFocus: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DdSizesTokens.touchPos),
          child: Padding(
            padding: EdgeInsets.fromLTRB(DdSpace.s8, DdSpace.s6, compact ? DdSpace.s16 : DdSpace.s12, DdSpace.s6),
            child: Row(mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max, children: [
              _IconTile(icon: icon, fg: tileFg, bg: tileBg),
              const SizedBox(width: DdSpace.s12),
              Flexible(
                fit: compact ? FlexFit.loose : FlexFit.tight,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label,
                      style: dd.type.posBody.copyWith(
                          fontWeight: FontWeight.w500, color: enabled ? c.textPrimary : c.textDisabled)),
                  if (sub != null)
                    Text(sub!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: dd.type.caption.copyWith(color: enabled ? c.textTertiary : c.textDisabled)),
                ]),
              ),
              if (amount != null) ...[
                const SizedBox(width: DdSpace.s8),
                Text(amount!,
                    style: dd.type.posBodyStrong
                        .copyWith(color: c.textPrimary, fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

class _ChangeBox extends StatelessWidget {
  const _ChangeBox({required this.split, this.wide = true});
  final PaymentSplit split;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final missing = split.missing > 0 || split.nonCashTooBig;
    // `ps-change` (success) / `ps-short` (warning)
    final (Color bg, Color border, Color fg, Color value) = missing
        ? (c.warningSubtle, c.warningBorder, c.warningText, c.textPrimary)
        : (c.successSubtle, c.successBorder, c.successText, c.moneyPositive);
    final label = split.nonCashTooBig
        ? l.posNonCashOverpay
        : missing
            ? l.posMissingLabel
            : l.commonChange;
    final amount = split.nonCashTooBig
        ? split.nonCash - split.total
        : missing
            ? split.missing
            : split.change;
    const tab = [FontFeature.tabularFigures()];
    Widget kv(String k, int v) => Row(mainAxisSize: MainAxisSize.min, children: [
          Text(k, style: dd.type.body.copyWith(color: c.textSecondary)),
          const SizedBox(width: DdSpace.s12),
          Text(Money.format(v), style: dd.type.body.copyWith(color: c.textPrimary, fontFeatures: tab)),
        ]);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: DdRadius.borderLg,
        border: Border.all(color: border),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: dd.type.posLabel.copyWith(color: fg)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(Money.format(amount),
                  key: const Key('pay-change'), style: dd.type.posTotal.copyWith(color: value)),
            ),
          ]),
        ),
        if (wide && split.cashNeeded > 0)
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            kv(l.posReceivedLabel, split.cash),
            kv(l.posToPay, split.cashNeeded),
          ]),
      ]),
    );
  }
}
