// Payment dialog: big total with an always-visible "left to allocate" box,
// cash with live change and quick tenders, and one row per method (card /
// transfer / bonus / debt / gift card) with its own amount and a "rest"
// button, so a receipt is split in any order. The debt row picks the
// customer itself. Calls checkout.
import 'dart:math';

import 'package:drift/drift.dart' hide Column;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/hardware/hid_scan_listener.dart';
import '../../../core/money.dart';
import '../../../core/providers.dart';
import '../../../core/design/design.dart';
import '../../../core/widgets/pickers.dart';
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
import '../../../modules/m22_data/application/subscription_providers.dart';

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

  /// Amount of one method: `cash`, `card`, `transfer`, `bonus`, `debt`, `gift`.
  int amountOf(String method) => switch (method) {
        'cash' => cash,
        'card' => card,
        'transfer' => transfer,
        'bonus' => bonus,
        'debt' => debt,
        'gift' => gift,
        _ => 0,
      };

  /// What is left for a non-cash [method]: the total minus every other
  /// non-cash amount except [autoOther] (an amount the cashier did not type,
  /// which gives way), minus the cash when the cashier typed it
  /// ([cashTyped]); then capped by [cap]. Never below 0.
  int restFor(String method, {required bool cashTyped, String? autoOther, int? cap}) {
    final auto = autoOther == null || autoOther == method ? 0 : amountOf(autoOther);
    final others = nonCash - amountOf(method) - auto;
    final int open = max(0, total - others);
    int rest = open - (cashTyped ? min(cash, open) : 0);
    if (cap != null) rest = min(rest, cap);
    return max(0, rest);
  }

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

/// Width of the "Остаток" / "Проверить" buttons, so every method field lines
/// up (narrower on phones, where every pixel of the field counts).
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
    this.onCustomerChanged,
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

  /// Called when the cashier picks a customer inside the dialog (debt row,
  /// F4): the caller attaches it to the cart exactly as F4 on the POS does.
  final ValueChanged<Customer>? onCustomerChanged;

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
  final _giftCodeFocus = FocusNode();

  static const _nonCashMethods = ['card', 'transfer', 'bonus', 'debt', 'gift'];
  late final Map<String, TextEditingController> _ctl = {
    'card': _card,
    'transfer': _transfer,
    'bonus': _bonus,
    'debt': _debt,
    'gift': _gift,
  };
  final _focus = {for (final m in _nonCashMethods) m: FocusNode()};
  final _rowKeys = {for (final m in _nonCashMethods) m: GlobalKey()};
  final _lastText = <String, String>{};

  /// Alt + physical digit (layout independent): payment method.
  static final _altKeys = <PhysicalKeyboardKey, String>{
    PhysicalKeyboardKey.digit1: 'cash',
    PhysicalKeyboardKey.digit2: 'card',
    PhysicalKeyboardKey.digit4: 'transfer',
    PhysicalKeyboardKey.digit5: 'bonus',
    PhysicalKeyboardKey.digit6: 'gift',
    PhysicalKeyboardKey.digit7: 'debt',
  };

  // what the dialog charges; a customer picked here re-quotes them
  late CartState _cart = widget.cart;
  late int _total = widget.total;
  late int? _cashTotalKnown = widget.cashTotal;
  late Customer? _customer = widget.customer;
  bool _requoting = false;
  /// Bumped by every re-quote: a late answer of an older quote is dropped.
  int _quoteGen = 0;
  String? _totalNote;

  /// Cash the cashier has not typed follows the rest (the base auto amount).
  bool _cashTouched = false;

  /// The non-cash method filled by "Остаток", its tile or Alt and not typed
  /// into since: its amount gives way to what the cashier types elsewhere.
  String? _auto;

  /// True while the dialog itself writes amounts (no listener reaction).
  bool _syncing = false;
  bool _busy = false;
  String? _serverError;
  GiftCard? _giftCard;
  String? _giftError;
  bool _checkingGift = false;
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
    for (final m in _nonCashMethods) {
      _lastText[m] = '';
      _ctl[m]!.addListener(() => _onFieldChanged(m));
    }
    _cash.addListener(() => setState(() => _serverError = null));
    if (widget.cashTotal == null) _loadCashTotal();
  }

  /// Quotes the cash-only total (cash rounding) when the caller did not.
  Future<void> _loadCashTotal() async {
    final gen = _quoteGen;
    try {
      final q = await ref.read(saleServiceProvider).quote(_cart.toRequest(
          cashierId: widget.cashierId,
          applyCashRounding: true,
          payments: [PaymentInput('cash', _total)]));
      if (!mounted || gen != _quoteGen) return;
      setState(() => _cashTotalKnown = q.total);
      // keep the prefilled cash in step with the (rounded) amount due
      _recompute();
    } catch (_) {
      // no rounding preview: checkout still rounds consistently
    }
  }

  /// Amount due when everything is paid in cash (rounded down).
  int get _cashTotal => _cashTotalKnown ?? _total;

  int get _nonCash => _v(_card) + _v(_transfer) + _v(_bonus) + _v(_debt) + _v(_gift);

  /// Rounding applies only while the receipt is paid in cash alone.
  bool get _cashOnly => _nonCash == 0;

  @override
  void dispose() {
    for (final c in [_cash, _card, _transfer, _transferRef, _bonus, _debt, _gift, _giftCode]) {
      c.dispose();
    }
    _cashFocus.dispose();
    _giftCodeFocus.dispose();
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  int _v(TextEditingController c) => c.text.trim().isEmpty ? 0 : (Money.parse(c.text) ?? 0);

  PaymentSplit _splitWith(int total) => PaymentSplit(
        total: total,
        cash: _v(_cash),
        card: _v(_card),
        transfer: _v(_transfer),
        bonus: _v(_bonus),
        debt: _v(_debt),
        gift: _v(_gift),
      );

  PaymentSplit get _split => _splitWith(_cashOnly ? _cashTotal : _total);

  /// The split against the exact total (non-cash amounts are never rounded).
  PaymentSplit get _exact => _splitWith(_total);

  void _setAmount(TextEditingController c, int v) {
    if (v == 0) {
      if (c.text.isNotEmpty) c.text = '';
    } else if (_v(c) != v) {
      // method fields group digits as typed ("500 000"): a filled amount
      // looks the same; the cash field stays plain as before
      c.text = identical(c, _cash) ? Money.toInput(v) : Money.groupInput(Money.toInput(v));
    }
  }

  void _onFieldChanged(String m) {
    final t = _ctl[m]!.text;
    if (t == _lastText[m]) return; // caret / selection only
    _lastText[m] = t;
    if (_syncing) return;
    // typed by the cashier: this amount is fixed from now on
    if (_auto == m) _auto = null;
    _recompute();
  }

  /// Keeps the auto amounts in step: the [_auto] method takes the rest, then
  /// untouched cash takes what is still missing.
  void _recompute({bool rewriteCash = true}) {
    if (_syncing || !mounted) return;
    _syncing = true;
    try {
      final a = _auto;
      if (a != null) {
        _setAmount(_ctl[a]!, _exact.restFor(a, cashTyped: _cashTouched, cap: _capFor(a)));
      }
      if (!_cashTouched && rewriteCash) _setAmount(_cash, _split.cashNeeded);
    } finally {
      _syncing = false;
    }
    setState(() => _serverError = null);
  }

  int? _capFor(String m) => switch (m) {
        'bonus' => _maxBonus,
        'debt' => _debtAvailable,
        'gift' => _giftCard?.balance ?? 0,
        _ => null,
      };

  /// Puts the remaining amount (not the whole total) on [m].
  void _fillRest(String m) {
    if (_busy) return;
    if (m == 'cash') return _toCash();
    final prev = _auto;
    var rest = _exact.restFor(m, cashTyped: _cashTouched, autoOther: prev, cap: _capFor(m));
    // one tap on an empty method while the typed cash already covers the
    // receipt: the whole sum moves to that method (as before). With cash
    // rounding the typed cash may cover only the rounded cash-only total
    // ("Без сдачи"): the rest is then just the rounding gap, and it still
    // counts as covered when no other non-cash amount stays.
    final othersStay = _nonCash - _v(_ctl[m]!) - (prev != null && prev != m ? _v(_ctl[prev]!) : 0);
    final cashCovers = rest == 0 || (othersStay == 0 && _v(_cash) >= _cashTotal);
    if (cashCovers && _v(_ctl[m]!) == 0 && _cashTouched && _v(_cash) > 0) {
      _cashTouched = false;
      rest = _exact.restFor(m, cashTyped: false, autoOther: prev, cap: _capFor(m));
    }
    _syncing = true;
    try {
      if (prev != null && prev != m) _ctl[prev]!.clear();
      _setAmount(_ctl[m]!, rest);
    } finally {
      _syncing = false;
    }
    _auto = rest > 0 ? m : null;
    _recompute();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (posIsDesktop) {
        // Enter in the field confirms; typing replaces the amount
        final c = _ctl[m]!;
        _focus[m]!.requestFocus();
        c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
      } else {
        // no soft keyboard for a one-tap payment
        _cashFocus.requestFocus();
      }
      _showRow(m);
    });
  }

  void _showRow(String m) {
    final ctx = _rowKeys[m]?.currentContext;
    if (ctx != null) Scrollable.ensureVisible(ctx, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
  }

  /// Cash takes the whole rest again: the auto method is cleared.
  void _toCash() {
    final a = _auto;
    _syncing = true;
    try {
      if (a != null) _ctl[a]!.clear();
    } finally {
      _syncing = false;
    }
    _auto = null;
    _cashTouched = false;
    _recompute();
    _cashFocus.requestFocus();
    _cash.selection = TextSelection(baseOffset: 0, extentOffset: _cash.text.length);
  }

  void _setCash(int v) {
    _cashTouched = true;
    _cash.text = Money.toInput(v);
    _cashFocus.requestFocus();
    _cash.selection = TextSelection(baseOffset: 0, extentOffset: _cash.text.length);
    _recompute();
  }

  void _focusGift() {
    if (_giftCard != null) return _fillRest('gift');
    _giftCodeFocus.requestFocus();
    final ctx = _giftCodeKey.currentContext;
    if (ctx != null) Scrollable.ensureVisible(ctx, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
  }

  final _giftCodeKey = GlobalKey();

  /// A method chosen by its tile or Alt + digit.
  void _method(String m) {
    if (_busy) return;
    switch (m) {
      case 'cash':
        _toCash();
      case 'debt':
        if (!_creditOn) return;
        if (_customer == null) {
          _pickCustomer(forDebt: true);
        } else {
          _fillRest('debt');
        }
      case 'bonus':
        if (_loyalty) _fillRest('bonus');
      case 'gift':
        _focusGift();
      default:
        _fillRest(m);
    }
  }

  // ---- customer picked inside the dialog

  /// Picks (or changes) the customer: the receipt is re-quoted with the
  /// customer's discount and handed back to the POS cart as with F4.
  /// [forDebt]: the rest goes to debt afterwards (debt row, tile, Alt+7).
  Future<void> _pickCustomer({bool forDebt = false}) async {
    if (_busy || _requoting) return;
    final c = await pickCustomer(context);
    if (c == null || !mounted) return;
    final l = context.l10n;
    final gen = ++_quoteGen;
    final cart = _cart.copyWith(customerId: c.id, customerName: c.name);
    setState(() {
      _requoting = true;
      _serverError = null;
    });
    try {
      final svc = ref.read(saleServiceProvider);
      final q = await svc.quote(cart.toRequest(cashierId: widget.cashierId));
      if (!mounted || gen != _quoteGen) return;
      if (cart.promoCode != null && q.promoCodeValid != true) {
        setState(() {
          _requoting = false;
          _serverError = l.posPromoInvalid(cart.promoCode!);
        });
        return;
      }
      final cq = await svc.quote(cart.toRequest(
          cashierId: widget.cashierId,
          applyCashRounding: true,
          payments: [PaymentInput('cash', q.total)]));
      if (!mounted || gen != _quoteGen) return;
      final changed = c.id != _customer?.id;
      final old = _total;
      if (changed) {
        _syncing = true;
        try {
          _debt.clear();
          _bonus.clear();
        } finally {
          _syncing = false;
        }
        if (_auto == 'debt' || _auto == 'bonus') _auto = null;
      }
      setState(() {
        _cart = cart;
        _customer = c;
        _total = q.total;
        _cashTotalKnown = cq.total;
        _requoting = false;
        if (q.total != old) {
          _totalNote = l.posPayTotalRecalculated(Money.format(old), Money.format(q.total));
        }
      });
      widget.onCustomerChanged?.call(c);
      if (forDebt) {
        _fillRest('debt');
      } else {
        _recompute();
      }
    } catch (e) {
      if (mounted && gen == _quoteGen) {
        setState(() {
          _requoting = false;
          _serverError = errorText(e);
        });
      }
    }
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

  // ---- loyalty / debt limits
  bool get _loyaltyEnabled =>
      ref.read(settingProvider('loyalty_enabled')) == '1' && ref.read(subscriptionProvider).feature(SubFeature.crmLoyalty);

  /// Platform-plus R3: sale on credit is in the store's tariff.
  bool get _creditOn => ref.read(subscriptionProvider).feature(SubFeature.credit);
  bool get _loyalty {
    final c = _customer;
    return c != null && _loyaltyEnabled && c.bonusBalance > 0;
  }

  double get _maxRedeemPct =>
      double.tryParse(ref.read(settingProvider('loyalty_max_redeem_percent')) ?? '') ?? 100;
  int get _maxBonus {
    final c = _customer;
    if (c == null) return 0;
    return min(c.bonusBalance, Money.percent(_total, _maxRedeemPct));
  }

  /// Checkout refuses debt to a customer without a limit when the setting
  /// `debt_requires_limit` is on (errNoCredit): mirrored here.
  bool get _debtNeedsLimit {
    final c = _customer;
    return c != null && c.debtLimit <= 0 && ref.read(settingProvider('debt_requires_limit')) == '1';
  }

  int? get _debtAvailable {
    final c = _customer;
    if (c == null) return 0;
    if (_debtNeedsLimit) return 0;
    if (c.debtLimit <= 0) return null; // no limit configured
    return max(0, c.debtLimit - c.debtBalance);
  }

  String? _validateExtras() {
    final s = _split;
    final l = context.l10n;
    if (s.bonus > 0 && s.bonus > _maxBonus) {
      return l.posBonusMax(Money.format(_maxBonus));
    }
    if (s.debt > 0 && _debtNeedsLimit) return l.errNoCredit;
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
      if (err == null) _fillRest('gift');
    } catch (e) {
      if (mounted) setState(() => _giftError = errorText(e));
    } finally {
      if (mounted) setState(() => _checkingGift = false);
    }
  }

  Future<void> _confirm() async {
    if (_busy || _requoting) return;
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
        approvalIds: [..._cart.grantIds, ..._grants],
        registerId: widget.registerId,
        onGranted: _grants.addAll,
        run: (ids) => ref.read(saleServiceProvider).checkout(
            _cart.toRequest(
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
    // rebuild when the debt / loyalty settings arrive
    ref.watch(settingProvider('debt_requires_limit'));
    ref.watch(settingProvider('loyalty_enabled'));
    final s = _split;
    final customer = _customer;
    final loyalty = _loyalty;
    // R3: sale on credit outside the tariff: no debt method at all.
    ref.watch(subscriptionProvider);
    final credit = _creditOn;
    final hasNonCash = s.nonCash > 0;
    final l = context.l10n;
    final extrasError = _validateExtras();
    final canConfirm = s.errorIn(l) == null && extrasError == null && !_busy && !_requoting;
    final canPick = !_busy && !_requoting;
    final tenders =
        quickTenders(s.cashNeeded, Money.currency, notes: ref.watch(posBanknotesProvider));
    final rounding = hasNonCash ? 0 : _total - _cashTotal;
    // no keyboard hints on phones
    final compact = context.isCompact;
    final screen = MediaQuery.sizeOf(context);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    // POS-20: methods column + main column from 1100 px, one column below
    final twoCols = screen.width >= 1100;
    final keys = posIsDesktop && !compact;
    const tab = [FontFeature.tabularFigures()];
    String? amountText(int v) => v > 0 ? Money.format(v, withSymbol: false) : null;

    // ---- payment methods (`dd-paymethod`): tiles on wide screens, a chip
    // bar above the cash field below 1100 px
    final methods = <Widget>[
      _PayMethod(
        key: const Key('pay-method-cash'),
        icon: DdIcons.banknote,
        label: l.payCash,
        amount: amountText(s.cash),
        active: !hasNonCash,
        compact: !twoCols,
        kbd: keys && twoCols ? 'Alt+1' : null,
        onTap: _toCash,
      ),
      _PayMethod(
        key: const Key('pay-method-card'),
        icon: DdIcons.card,
        label: l.payCard,
        amount: amountText(s.card),
        done: s.card > 0,
        compact: !twoCols,
        kbd: keys && twoCols ? 'Alt+2' : null,
        onTap: () => _fillRest('card'),
      ),
      _PayMethod(
        key: const Key('pay-method-transfer'),
        icon: DdIcons.landmark,
        label: l.payTransfer,
        amount: amountText(s.transfer),
        done: s.transfer > 0,
        compact: !twoCols,
        kbd: keys && twoCols ? 'Alt+4' : null,
        onTap: () => _fillRest('transfer'),
      ),
      if (loyalty)
        _PayMethod(
          key: const Key('pay-method-bonus'),
          icon: DdIcons.coins,
          label: l.payBonus,
          sub: twoCols ? Money.format(customer!.bonusBalance) : null,
          amount: amountText(s.bonus),
          done: s.bonus > 0,
          compact: !twoCols,
          kbd: keys && twoCols ? 'Alt+5' : null,
          onTap: () => _fillRest('bonus'),
        ),
      if (credit)
      _PayMethod(
        key: const Key('pay-method-debt'),
        icon: DdIcons.notebook,
        label: l.payDebt,
        sub: customer == null && twoCols ? l.posPayPickCustomer : null,
        amount: amountText(s.debt),
        done: s.debt > 0,
        compact: !twoCols,
        kbd: keys && twoCols ? 'Alt+7' : null,
        onTap: canPick ? () => _method('debt') : null,
      ),
      _PayMethod(
        key: const Key('pay-method-gift'),
        icon: DdIcons.gift,
        label: l.payGiftCard,
        amount: amountText(s.gift),
        done: s.gift > 0,
        compact: !twoCols,
        kbd: keys && twoCols ? 'Alt+6' : null,
        onTap: _focusGift,
      ),
    ];

    Widget restButton(String m) {
      final selected = _auto == m;
      return ConstrainedBox(
        // min width, grows for longer translated labels
        constraints: BoxConstraints(minWidth: _trailingWidth(context)),
        child: IntrinsicWidth(
          child: DdButton(
            key: Key('pay-rest-$m'),
            label: l.posPayRest,
            tooltip: l.posPayRestTooltip,
            variant: selected ? DdButtonVariant.secondary : DdButtonVariant.ghost,
            ddIcon: selected ? DdIcons.check : null,
            size: DdButtonSize.pos,
            block: true,
            onPressed: _busy ? null : () => _fillRest(m),
          ),
        ),
      );
    }

    Widget tile(DdIconData icon, VoidCallback? onTap) => Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            canRequestFocus: false,
            borderRadius: DdRadius.borderMd,
            child: _IconTile(icon: icon),
          ),
        );

    Widget methodRow({
      required String method,
      required DdIconData icon,
      required String label,
      String? helper,
      Widget? header,
      Widget? extra,
    }) =>
        KeyedSubtree(
          key: _rowKeys[method],
          child: Padding(
            key: Key('pay-row-$method'),
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (header != null) ...[header, const SizedBox(height: DdSpace.s12)],
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (!compact) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: DdSpace.s8),
                    child: tile(icon, _busy ? null : () => _fillRest(method)),
                  ),
                  const SizedBox(width: DdSpace.s12),
                ],
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    MoneyField(
                      key: Key('pay-field-$method'),
                      label: label,
                      controller: _ctl[method],
                      focusNode: _focus[method],
                      onSubmitted: (_) => _confirm(),
                    ),
                    // own Text instead of the field's helper: it wraps on
                    // phones instead of being cut off with an ellipsis
                    if (helper != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(DdSpace.s4, DdSpace.s4, 0, 0),
                        child: Text(helper, style: dd.type.bodySm.copyWith(color: c.textTertiary)),
                      ),
                    ?extra,
                  ]),
                ),
                const SizedBox(width: DdSpace.s8),
                restButton(method),
              ]),
            ]),
          ),
        );

    // ---- debt row: the customer is chosen right here
    Widget debtRow() {
      if (customer == null) {
        return KeyedSubtree(
          key: _rowKeys['debt'],
          child: Padding(
            key: const Key('pay-row-debt'),
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (!compact) ...[
                tile(DdIcons.notebook, canPick ? () => _pickCustomer(forDebt: true) : null),
                const SizedBox(width: DdSpace.s12),
              ],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(l.payDebt, style: dd.type.label.copyWith(color: c.textSecondary)),
                  const SizedBox(height: DdSpace.s4),
                  Row(children: [
                    DdIcon(DdIcons.info, size: DdSizesTokens.iconSm, color: c.textTertiary),
                    const SizedBox(width: DdSpace.s8),
                    Expanded(
                      child: Text(l.posPayDebtNeedsCustomer,
                          style: dd.type.bodySm.copyWith(color: c.textTertiary)),
                    ),
                  ]),
                  const SizedBox(height: DdSpace.s8),
                  DdButton(
                    key: const Key('pay-debt-pick-customer'),
                    label: l.posPayPickCustomer,
                    ddIcon: DdIcons.userPlus,
                    variant: DdButtonVariant.secondary,
                    size: DdButtonSize.pos,
                    block: true,
                    hotkey: keys ? 'F4' : null,
                    loading: _requoting,
                    onPressed: canPick ? () => _pickCustomer(forDebt: true) : null,
                  ),
                ]),
              ),
            ]),
          ),
        );
      }
      final avail = _debtAvailable;
      final header = Row(children: [
        PosAvatar(name: customer.name, size: 34),
        const SizedBox(width: DdSpace.s8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(customer.name,
                key: const Key('pay-debt-customer'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
            if (customer.phone != null)
              Text(customer.phone!, style: dd.type.bodySm.copyWith(color: c.textTertiary)),
          ]),
        ),
        if (_requoting) ...[
          SizedBox(
            width: DdSizesTokens.iconSm,
            height: DdSizesTokens.iconSm,
            child: CircularProgressIndicator(strokeWidth: 2, color: c.textSecondary),
          ),
          const SizedBox(width: DdSpace.s8),
        ],
        DdButton(
          key: const Key('pay-debt-change-customer'),
          label: l.posPayChangeCustomer,
          variant: DdButtonVariant.ghost,
          tooltip: keys ? '${l.posPayPickCustomer} (F4)' : null,
          onPressed: canPick ? () => _pickCustomer(forDebt: s.debt > 0 || _auto == 'debt') : null,
        ),
      ]);
      final info = _debtNeedsLimit
          ? Text(l.errNoCredit, style: dd.type.bodySm.copyWith(color: c.dangerText))
          : Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s6, children: [
              DdStatusPill(
                label: '${l.posPayDebtNow}: ${Money.format(customer.debtBalance)}',
                tone: customer.debtBalance > 0 ? DdTone.warning : DdTone.neutral,
              ),
              if (avail == null)
                DdStatusPill(label: l.posPayDebtNoLimitShort, tone: DdTone.neutral)
              else ...[
                DdStatusPill(label: '${l.posPayDebtLimit}: ${Money.format(customer.debtLimit)}', tone: DdTone.neutral),
                DdStatusPill(
                  key: const Key('pay-debt-available'),
                  label: '${l.posPayDebtAvailable}: ${Money.format(avail)}',
                  tone: avail > 0 ? DdTone.success : DdTone.danger,
                ),
              ],
            ]);
      return methodRow(
        method: 'debt',
        icon: DdIcons.notebook,
        label: l.payDebt,
        // chips under the customer at full row width (not squeezed left of
        // the "Остаток" button): "Доступно" stays readable on phones
        header: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          header,
          const SizedBox(height: DdSpace.s8),
          info,
        ]),
        extra: s.debt > 0 ? _debtDueRow(context) : null,
      );
    }

    // POS-21 `dd-card dd-list`: every method has its own row
    final rows = <Widget>[
      methodRow(method: 'card', icon: DdIcons.card, label: l.payCard),
      methodRow(
        method: 'transfer',
        icon: DdIcons.landmark,
        label: l.payTransfer,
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
          method: 'bonus',
          icon: DdIcons.coins,
          label: l.payBonus,
          helper: l.posBonusHelper(Money.format(customer!.bonusBalance), Money.format(_maxBonus)),
        ),
      if (credit) debtRow(),
      // ---- gift card
      Padding(
        key: _giftCodeKey,
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // icon and button line up with the field under its label
          // (`dd-field__label` 18 + 6 gap)
          if (!compact) ...[
            const Padding(padding: EdgeInsets.only(top: DdSpace.s32), child: _IconTile(icon: DdIcons.gift)),
            const SizedBox(width: DdSpace.s12),
          ],
          Expanded(
            // the certificate's code may be scanned straight into it
            child: HidScanZone.input(
              child: DdTextField(
              controller: _giftCode,
              focusNode: _giftCodeFocus,
              label: l.posGiftCode,
              errorText: _giftError,
              helper: _giftCard == null
                  ? null
                  : l.posGiftBalance(Money.format(_giftCard!.balance)) +
                      (_giftCard!.expiresAt == null ? '' : ' · ${l.posUntil(formatDate(_giftCard!.expiresAt!))}'),
              onChanged: (_) {
                if (_giftCard != null || _giftError != null) {
                  _gift.clear();
                  setState(() {
                    _giftCard = null;
                    _giftError = null;
                  });
                }
              },
              onSubmitted: (_) => _checkGift(),
            ),
            ),
          ),
          const SizedBox(width: DdSpace.s8),
          // own width: the check label is wider than the "rest" column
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
      if (_giftCard != null) methodRow(method: 'gift', icon: DdIcons.gift, label: l.posPayByGift),
    ];

    // ---- pinned top: the figure and the "left to allocate" box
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
    final noteText = _totalNote == null
        ? null
        : Text(_totalNote!, key: const Key('pay-total-note'), style: dd.type.bodySm.copyWith(color: c.textSecondary));
    // phones with the soft keyboard open: only the compact box stays
    final showFigure = !(compact && keyboardOpen);
    final hPad = compact ? DdSpace.s16 : DdSpace.s24;

    final top = Padding(
      padding: EdgeInsets.fromLTRB(hPad, compact ? DdSpace.s12 : DdSpace.s20, hPad, compact ? DdSpace.s8 : DdSpace.s12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (showFigure) ...[
          if (compact) ...[
            figure,
            ?roundingText,
          ] else
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(child: figure),
              if (roundingText != null) ...[const SizedBox(width: DdSpace.s12), roundingText],
            ]),
          if (noteText != null) Padding(padding: const EdgeInsets.only(top: DdSpace.s4), child: noteText),
          SizedBox(height: compact ? DdSpace.s8 : DdSpace.s12),
        ],
        _RemainingBox(split: s, wide: !compact),
      ]),
    );

    // ---- scrolled part
    final main = <Widget>[
      if (!twoCols) ...[
        Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: methods),
        SizedBox(height: compact ? DdSpace.s16 : DdSpace.s20),
      ],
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
        onChanged: (v) {
          // an emptied field follows the rest again (the text stays as typed)
          _cashTouched = v.trim().isNotEmpty;
          _recompute(rewriteCash: false);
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
      Container(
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
    ];

    final mainScroll = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(hPad, compact ? DdSpace.s4 : DdSpace.s8, hPad, compact ? DdSpace.s12 : DdSpace.s20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: main),
    );
    final mainColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [top, Flexible(child: mainScroll)],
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
                            PosKeyHint(keys: const ['F4'], label: l.posHintCustomer),
                            PosKeyHint(keys: const ['Alt', '1…7'], label: l.posHintMethod),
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
      subtitle: l.posPositions('${_cart.lines.length}'),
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
            Expanded(child: mainColumn),
          ])
        : mainColumn;

    // The payment does not expect a scan: the till refuses it (§7.5 п. 4),
    // so a code never lands in the cash field and its Enter never pays.
    return HidScanZone.block(
      title: l.commonPayment,
      child: PopScope(
      // never close while checkout runs: the sale could be recorded while the
      // cart stays filled, inviting a second (duplicate) sale.
      canPop: !_busy,
      child: Focus(
        onKeyEvent: (node, e) {
          if (e is! KeyDownEvent) return KeyEventResult.ignored;
          final hk = HardwareKeyboard.instance;
          final plainAlt = hk.isAltPressed && !hk.isControlPressed && !hk.isMetaPressed;
          // F4: pick the customer (Alt+F4 stays with the window)
          if (e.logicalKey == LogicalKeyboardKey.f4 && !hk.isAltPressed && !hk.isControlPressed && !hk.isMetaPressed) {
            _pickCustomer();
            return KeyEventResult.handled;
          }
          // Esc closes, as the footer hint and the close tooltip say (the
          // route is not barrier-dismissible, so Flutter's own Esc is off);
          // PopScope still keeps the dialog open while checkout runs
          if (e.logicalKey == LogicalKeyboardKey.escape && !hk.isAltPressed && !hk.isControlPressed && !hk.isMetaPressed) {
            if (!_busy) Navigator.maybePop(context);
            return KeyEventResult.handled;
          }
          // Alt + digit (physical, any layout; not AltGr = Ctrl+Alt): a method
          if (plainAlt) {
            final m = _altKeys[e.physicalKey];
            if (m != null) {
              _method(m);
              return KeyEventResult.handled;
            }
          }
          // Enter confirms even when no text field has focus (e.g. after a
          // method tile was used). Fields and buttons keep their own Enter.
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
/// line, amount and key hint. Active: primary; done (has an amount): success.
class _PayMethod extends StatelessWidget {
  const _PayMethod({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.sub,
    this.amount,
    this.active = false,
    this.done = false,
    this.compact = false,
    this.kbd,
  });

  final DdIconData icon;
  final String label;
  final String? sub;
  final String? amount;
  final bool active;
  final bool done;
  final bool compact;
  final String? kbd;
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
              if (kbd != null && amount == null) ...[
                const SizedBox(width: DdSpace.s8),
                PosKbd(kbd!),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// Always-visible state of the split (`ps-change` / `ps-short`): what is
/// still to allocate, the change, an overpay on non-cash, or "all set".
class _RemainingBox extends StatelessWidget {
  const _RemainingBox({required this.split, this.wide = true});
  final PaymentSplit split;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final warn = split.missing > 0 || split.nonCashTooBig;
    final (Color bg, Color border, Color fg, Color value) = warn
        ? (c.warningSubtle, c.warningBorder, c.warningText, c.textPrimary)
        : (c.successSubtle, c.successBorder, c.successText, c.moneyPositive);
    final String label;
    final int amount;
    if (split.nonCashTooBig) {
      label = l.posNonCashOverpay;
      amount = split.nonCash - split.total;
    } else if (split.missing > 0) {
      label = l.posPayRemaining;
      amount = split.missing;
    } else if (split.change > 0) {
      label = l.commonChange;
      amount = split.change;
    } else {
      label = split.nonCash > 0 ? l.posSplitComplete : l.commonChange;
      amount = 0;
    }
    const tab = [FontFeature.tabularFigures()];
    Widget kv(String k, int v, {Key? key}) => Row(mainAxisSize: MainAxisSize.min, children: [
          Text(k, style: dd.type.body.copyWith(color: c.textSecondary)),
          const SizedBox(width: DdSpace.s12),
          Text(Money.format(v), key: key, style: dd.type.body.copyWith(color: c.textPrimary, fontFeatures: tab)),
        ]);
    const remainingKey = Key('pay-remaining');
    final valueText = Text(Money.format(amount),
        key: const Key('pay-change'),
        style: (wide ? dd.type.posTotal : dd.type.posHeading).copyWith(color: value, fontFeatures: tab));
    if (!wide) {
      // phones: one line plus the small "left to allocate" caption
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
        decoration: BoxDecoration(color: bg, borderRadius: DdRadius.borderLg, border: Border.all(color: border)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: dd.type.posLabel.copyWith(color: fg)),
              // the headline already says "left to allocate": the caption
              // then shows what is entered so far instead of repeating it
              if (split.missing > 0 && !split.nonCashTooBig)
                Text(l.posPayAllocated(Money.format(split.cash + split.nonCash)),
                    key: const Key('pay-entered'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: dd.type.bodySm.copyWith(color: c.textSecondary))
              else
                Text('${l.posPayRemaining}: ${Money.format(split.missing)}',
                    key: remainingKey,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: dd.type.bodySm.copyWith(color: c.textSecondary)),
            ]),
          ),
          const SizedBox(width: DdSpace.s8),
          FittedBox(fit: BoxFit.scaleDown, child: valueText),
        ]),
      );
    }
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
              child: valueText,
            ),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          kv(l.posReceivedLabel, split.cash),
          if (split.nonCash > 0) kv(l.posPayNonCash, split.nonCash),
          kv(l.posPayRemaining, split.missing, key: remainingKey),
        ]),
      ]),
    );
  }
}
