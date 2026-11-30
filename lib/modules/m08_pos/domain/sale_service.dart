import 'dart:math';

import 'package:drift/drift.dart';

import '../../../core/db/database.dart';
import '../../../core/doc_number.dart';
import '../../../core/money.dart';
import '../../../l10n/l10n.dart';
import '../../../domain/errors.dart';
import '../../m11_marketing/domain/pricing.dart';
import '../../m06_stock/domain/stock_service.dart';
import '../../../core/registries/audit_codes.g.dart';
import '../../../core/registries/effect_kinds.g.dart' show DocTypes;
import '../../../core/registries/error_codes.g.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../../domain/posting/command_context.dart';
import '../../m03_access/domain/permission_guard.dart';

const paymentMethods = ['cash', 'card', 'transfer', 'bonus', 'debt', 'gift_card'];

/// Payment method name in [l] (default: UI language; pass the receipt
/// language on printed documents).
String paymentMethodLabel(String m, [AppLocalizations? l]) {
  final t = l ?? L.current;
  return switch (m) {
    'cash' => t.payCash,
    'card' => t.payCard,
    'transfer' => t.payTransfer,
    'bonus' => t.payBonus,
    'debt' => t.payDebt,
    'gift_card' => t.payGiftCard,
    _ => m,
  };
}

/// Gift card codes are stored uppercase without separators.
String normalizeGiftCode(String raw) =>
    raw.toUpperCase().replaceAll(RegExp(r'[\s\-_]'), '');

class CheckoutLine {
  CheckoutLine({
    required this.productId,
    required this.qty,
    required this.unitPrice,
    this.manualDiscount = 0,
    this.basePrice,
    this.priceEditedBy,
  });
  final String productId;
  final double qty;
  /// Price used at the till (may be edited by users with editPrices).
  final int unitPrice;
  final int manualDiscount;

  /// Catalogue price when the line was added (the cart's `basePrice`); null
  /// for callers that do not track it. Together with [priceEditedBy] it lets
  /// the service check `pos.price.override` of the user who edited the price
  /// (OQ-P6: compared with the cart's own base price, not with today's
  /// catalogue price, which sync may have changed meanwhile).
  final int? basePrice;

  /// User who edited [unitPrice] away from [basePrice] (null: not edited, or
  /// a cart saved before E4).
  final String? priceEditedBy;
}

class PaymentInput {
  PaymentInput(this.method, this.amount, {this.reference});
  final String method;
  /// For cash this is the TENDERED amount (change is computed).
  final int amount;
  final String? reference;
}

class CheckoutRequest {
  CheckoutRequest({
    required this.lines,
    required this.payments,
    required this.cashierId,
    this.shiftId,
    this.registerId,
    this.sellerId,
    this.customerId,
    this.promoCode,
    this.manualOrderDiscountPercent = 0,
    this.manualOrderDiscountAmount = 0,
    this.note,
    this.debtDueDate,
    this.now,
    this.discountApprovedBy,
    this.applyCashRounding = false,
  });

  final List<CheckoutLine> lines;
  final List<PaymentInput> payments;
  final String cashierId;
  final String? shiftId;
  final String? registerId;
  final String? sellerId;
  final String? customerId;
  final String? promoCode;
  final double manualOrderDiscountPercent;
  final int manualOrderDiscountAmount;
  final String? note;
  final DateTime? debtDueDate;
  final DateTime? now;
  /// User id of a manager who approved manual discounts above the cashier's
  /// limit (verified by PIN in the UI). The service re-checks the limit.
  final String? discountApprovedBy;
  /// Round the total down by setting `cash_rounding` (step in minor units).
  /// Honoured only when every payment is cash (D-015).
  final bool applyCashRounding;
}

class CheckoutResult {
  CheckoutResult(this.sale, this.changeDue);
  final Sale sale;
  final int changeDue;
}

class ReturnLineInput {
  ReturnLineInput(this.saleItemId, this.qty);
  final String saleItemId;
  final double qty;
}

/// Loyalty program settings (settings table):
///  loyalty_enabled=1, loyalty_earn_percent=2, loyalty_max_redeem_percent=50
class LoyaltyConfig {
  LoyaltyConfig({this.enabled = false, this.earnPercent = 0, this.maxRedeemPercent = 0});
  final bool enabled;
  final double earnPercent;
  final double maxRedeemPercent;

  static Future<LoyaltyConfig> load(AppDatabase db) async => LoyaltyConfig(
        enabled: await db.getSetting('loyalty_enabled') == '1',
        earnPercent: double.tryParse(await db.getSetting('loyalty_earn_percent') ?? '') ?? 0,
        maxRedeemPercent:
            double.tryParse(await db.getSetting('loyalty_max_redeem_percent') ?? '') ?? 100,
      );
}

class SaleService {
  SaleService(this.db, {PermissionGuard? guard})
      : stock = StockService(db),
        guard = guard ?? PermissionGuard.forDb(db);
  final AppDatabase db;
  final StockService stock;
  final PermissionGuard guard;

  /// Sum actually refunded for a sale line (all registers' returns).
  Future<int> _refundedOf(String saleItemId) async => (await db.customSelect(
          'SELECT COALESCE(SUM(amount), 0) AS s FROM return_items WHERE sale_item_id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(saleItemId)]).getSingle())
      .read<int>('s');

  Future<List<PromoRule>> activePromotions([DateTime? at]) async {
    final now = at ?? DateTime.now();
    final rows = await (db.select(db.promotions)
          ..where((p) => p.isActive.equals(true) & p.deletedAt.isNull()))
        .get();
    return [
      for (final p in rows)
        if ((p.startsAt == null || !now.isBefore(p.startsAt!)) &&
            (p.endsAt == null || now.isBefore(p.endsAt!)))
          PromoRule(
            id: p.id,
            name: p.name,
            type: p.type,
            value: p.value,
            targetId: p.targetId,
            code: p.code,
            minOrderTotal: p.minOrderTotal,
            buyQty: p.buyQty,
            getQty: p.getQty,
          )
    ];
  }

  /// Prices a cart exactly the way checkout will.
  Future<PricingResult> quote(CheckoutRequest r, {Map<String, Product>? productCache}) async {
    final products = productCache ?? await _loadProducts(r.lines.map((l) => l.productId));
    final promos = await activePromotions(r.now);
    final customerPct = await _customerPct(r.customerId);
    return _price(r, products, promos, customerPct, roundingStep: await _roundingStep(r));
  }

  Future<int> _roundingStep(CheckoutRequest r) async {
    if (!r.applyCashRounding) return 0;
    if (r.payments.any((p) => p.amount > 0 && p.method != 'cash')) return 0;
    return int.tryParse(await db.getSetting('cash_rounding') ?? '') ?? 0;
  }

  Future<double> _customerPct(String? customerId) async {
    if (customerId == null) return 0;
    final c = await (db.select(db.customers)..where((t) => t.id.equals(customerId)))
        .getSingleOrNull();
    return c?.discountPercent ?? 0;
  }

  PricingResult _price(CheckoutRequest r, Map<String, Product> products, List<PromoRule> promos,
      double customerPct, {bool includeManual = true, int roundingStep = 0}) {
    return PricingEngine.price(
      lines: [
        for (var i = 0; i < r.lines.length; i++)
          PricingLine(
            key: '$i',
            productId: r.lines[i].productId,
            categoryId: products[r.lines[i].productId]?.categoryId,
            qty: r.lines[i].qty,
            unitPrice: r.lines[i].unitPrice,
            vatPercent: products[r.lines[i].productId]?.vatPercent ?? 0,
            manualDiscount: includeManual ? r.lines[i].manualDiscount : 0,
          ),
      ],
      promotions: promos,
      customerDiscountPercent: customerPct,
      promoCode: r.promoCode,
      manualOrderDiscountPercent: includeManual ? r.manualOrderDiscountPercent : 0,
      manualOrderDiscountAmount: includeManual ? r.manualOrderDiscountAmount : 0,
      cashRoundingStep: roundingStep,
    );
  }

  Future<Map<String, Product>> _loadProducts(Iterable<String> ids) async {
    final list = await (db.select(db.products)..where((p) => p.id.isIn(ids.toSet())))
        .get();
    return {for (final p in list) p.id: p};
  }

  /// The single entry point that records a sale. Everything happens in one
  /// transaction: either the whole sale is stored or nothing is.
  ///
  /// Permissions (E4): `pos.sell`; a debt payment `pos.sell.debt`; an edited
  /// line price `pos.price.override` of its editor; a manual discount over
  /// the cashier's `pos.discount.manual.max_pct` needs an approval grant in
  /// [ctx] or the legacy [CheckoutRequest.discountApprovedBy], re-checked here.
  Future<CheckoutResult> checkout(CheckoutRequest r, {CommandContext? ctx}) async {
    if (r.lines.isEmpty) throw BusinessException(L.current.errCartEmpty);
    for (final l in r.lines) {
      if (l.qty <= 0 || l.qty.isNaN) {
        throw BusinessException(L.current.errQtyMustBePositive);
      }
      if (l.unitPrice < 0) throw BusinessException(L.current.errPriceNegative);
    }
    for (final p in r.payments) {
      if (p.amount < 0) throw BusinessException(L.current.errPaymentNegative);
      if (!paymentMethods.contains(p.method)) {
        throw BusinessException(L.current.errUnknownPaymentMethodNamed(p.method));
      }
    }
    final now = r.now ?? DateTime.now();
    final c = commandContext(ctx, r.cashierId, registerId: r.registerId, now: r.now);

    return guard.transaction(() async {
      await guard.require(c, PermKeys.posSell, docType: DocTypes.sales);
      for (final l in r.lines) {
        final base = l.basePrice;
        final editor = l.priceEditedBy;
        if (base == null || editor == null || l.unitPrice == base) continue;
        await guard.require(c.withActor(Actor.user(editor)), PermKeys.posPriceOverride,
            values: {
              if (l.unitPrice < base && base > 0) 'max_decrease_pct': (base - l.unitPrice) * 100 / base,
              'allow_increase': l.unitPrice > base,
            },
            docType: DocTypes.sales);
      }
      // --- shift
      final requireShift = (await db.getSetting('require_shift')) != '0';
      if (requireShift) {
        if (r.shiftId == null) throw BusinessException(L.current.errOpenShiftToSell);
        final shift = await (db.select(db.shifts)..where((s) => s.id.equals(r.shiftId!)))
            .getSingleOrNull();
        if (shift == null || shift.status != 'open') {
          throw BusinessException(L.current.errShiftClosedOpenNew);
        }
      }

      final products = await _loadProducts(r.lines.map((l) => l.productId));
      for (final l in r.lines) {
        final p = products[l.productId];
        if (p == null || p.deletedAt != null) {
          throw BusinessException(L.current.errProductNotFoundOrDeleted);
        }
      }
      final promos = await activePromotions(r.now);
      final customerPct = await _customerPct(r.customerId);
      final roundingStep = await _roundingStep(r);
      final priced = _price(r, products, promos, customerPct, roundingStep: roundingStep);
      if (r.promoCode != null && r.promoCode!.trim().isNotEmpty && priced.promoCodeValid != true) {
        throw BusinessException(L.current.errPromoInvalid);
      }
      final total = priced.total;

      // --- manual discount limit (defense in depth; UI also checks).
      // Manual part = total discount with manual inputs − without them.
      // (both sides without cash rounding, which is not a manual discount)
      final withManual = roundingStep > 0 ? _price(r, products, promos, customerPct) : priced;
      final automatic = _price(r, products, promos, customerPct, includeManual: false);
      final manualTotal = withManual.discountTotal - automatic.discountTotal;
      if (manualTotal > 0 && priced.subtotal > 0) {
        final pct = manualTotal * 100 / priced.subtotal;
        await _requireManualDiscount(c, r, pct, manualTotal);
        if (r.discountApprovedBy != null) {
          await db.audit(LegacyAuditCodes.discountOverride,
              userId: r.discountApprovedBy, entity: 'cashier', entityId: r.cashierId,
              details: 'manual=${pct.toStringAsFixed(1)}%');
        }
      }

      // --- customer
      Customer? customer;
      if (r.customerId != null) {
        customer = await (db.select(db.customers)..where((c) => c.id.equals(r.customerId!)))
            .getSingleOrNull();
        if (customer == null) throw BusinessException(L.current.commonCustomerNotFound);
      }

      // --- payments validation
      final byMethod = <String, int>{};
      for (final p in r.payments) {
        if (p.amount == 0) continue;
        byMethod[p.method] = (byMethod[p.method] ?? 0) + p.amount;
      }
      final nonCash = byMethod.entries
          .where((e) => e.key != 'cash')
          .fold(0, (s, e) => s + e.value);
      final cashTendered = byMethod['cash'] ?? 0;
      if (nonCash > total) {
        throw BusinessException(L.current.errNonCashExceedsTotal);
      }
      final cashNeeded = total - nonCash;
      if (cashTendered < cashNeeded) {
        throw BusinessException(
            L.current.errInsufficientPayment(Money.format(cashNeeded - cashTendered)));
      }
      final change = cashTendered - cashNeeded;
      final cashApplied = cashNeeded;

      final loyalty = await LoyaltyConfig.load(db);
      final bonusPay = byMethod['bonus'] ?? 0;
      if (bonusPay > 0) {
        if (customer == null) throw BusinessException(L.current.errBonusNeedsCustomer);
        if (!loyalty.enabled) throw BusinessException(L.current.errLoyaltyDisabled);
        if (bonusPay > customer.bonusBalance) {
          throw BusinessException(L.current.errInsufficientBonus(Money.format(customer.bonusBalance)));
        }
        final maxRedeem = Money.percent(total, loyalty.maxRedeemPercent);
        if (bonusPay > maxRedeem) {
          throw BusinessException(L.current.errBonusMaxRedeem(Money.format(maxRedeem)));
        }
      }
      final debtPay = byMethod['debt'] ?? 0;
      if (debtPay > 0) {
        await guard.require(c, PermKeys.posSellDebt, values: {'max_amount': debtPay}, docType: DocTypes.sales);
        if (customer == null) throw BusinessException(L.current.errDebtNeedsCustomer);
        if (customer.debtLimit > 0 && customer.debtBalance + debtPay > customer.debtLimit) {
          throw BusinessException(
              L.current.errCreditLimitExceeded(Money.format(customer.debtLimit), Money.format(customer.debtBalance)));
        }
        if (customer.debtLimit == 0 && (await db.getSetting('debt_requires_limit')) == '1') {
          throw BusinessException(L.current.errNoCredit);
        }
      }
      final giftPays = r.payments.where((p) => p.method == 'gift_card' && p.amount > 0).toList();
      final giftCardsUsed = <GiftCard, int>{};
      for (final gp in giftPays) {
        final code = normalizeGiftCode(gp.reference ?? '');
        final card = await (db.select(db.giftCards)
              ..where((g) => g.code.equals(code) & g.deletedAt.isNull()))
            .getSingleOrNull();
        if (card == null) throw BusinessException(L.current.errGiftCardNotFound(code));
        if (card.status != 'active') throw BusinessException(L.current.errGiftCardInactive(code));
        if (card.expiresAt != null && now.isAfter(card.expiresAt!)) {
          throw BusinessException(L.current.errGiftCardExpired(code));
        }
        if (card.balance < gp.amount) {
          throw BusinessException(L.current.errGiftCardInsufficient(code, Money.format(card.balance)));
        }
        giftCardsUsed[card] = gp.amount;
      }

      // --- create sale
      final saleId = newId();
      final number = await db.nextNumber('sale');
      final costTotal = r.lines.fold<int>(
          0, (s, l) => s + (products[l.productId]!.costPrice * l.qty).round());
      final bonusBase = total - bonusPay;
      final bonusEarned = (customer != null && loyalty.enabled && loyalty.earnPercent > 0)
          ? Money.percent(max(0, bonusBase), loyalty.earnPercent)
          : 0;

      await db.into(db.sales).insert(SalesCompanion.insert(
            id: saleId,
            number: number,
            deviceCode: Value(await db.deviceCode()),
            shiftId: Value(r.shiftId),
            registerId: Value(r.registerId),
            cashierId: Value(r.cashierId),
            sellerId: Value(r.sellerId ?? r.cashierId),
            customerId: Value(r.customerId),
            status: 'completed',
            subtotal: priced.subtotal,
            discountTotal: Value(priced.discountTotal),
            total: total,
            costTotal: Value(costTotal),
            vatTotal: Value(priced.vatTotal),
            paidTotal: Value(total),
            changeDue: Value(change),
            bonusEarned: Value(bonusEarned),
            promoCode: Value(r.promoCode?.trim().isEmpty ?? true ? null : r.promoCode!.trim()),
            note: Value(r.note),
            createdAt: Value(now),
            updatedAt: Value(now),
          ));

      for (var i = 0; i < r.lines.length; i++) {
        final l = r.lines[i];
        final p = products[l.productId]!;
        final pl = priced.byKey('$i')!;
        await db.into(db.saleItems).insert(SaleItemsCompanion.insert(
              id: newId(),
              saleId: saleId,
              productId: p.id,
              productName: p.name,
              qty: Qty.round(l.qty),
              unitPrice: l.unitPrice,
              unitCost: Value(p.costPrice),
              discount: Value(pl.discount),
              total: pl.total,
              vatPercent: Value(p.vatPercent),
              warrantyUntil: Value(p.warrantyMonths > 0
                  ? DateTime(now.year, now.month + p.warrantyMonths, now.day)
                  : null),
              createdAt: Value(now),
              updatedAt: Value(now),
            ));
      }
      // aggregate qty per product for the stock check
      final qtyByProduct = <String, double>{};
      for (final l in r.lines) {
        qtyByProduct[l.productId] = (qtyByProduct[l.productId] ?? 0) + l.qty;
      }
      for (final e in qtyByProduct.entries) {
        await stock.move(
          productId: e.key,
          delta: -e.value,
          type: 'sale',
          refType: 'sale',
          refId: saleId,
          userId: r.cashierId,
          enforce: true,
        );
      }

      // payments: store APPLIED amounts (cash minus change)
      Future<void> addPayment(String method, int amount, [String? ref, String? giftCardId]) =>
          db.into(db.salePayments).insert(SalePaymentsCompanion.insert(
                id: newId(),
                saleId: saleId,
                method: method,
                amount: amount,
                reference: Value(ref),
                giftCardId: Value(giftCardId),
                createdAt: Value(now),
                updatedAt: Value(now),
              ));
      if (cashApplied > 0) await addPayment('cash', cashApplied);
      for (final m in ['card', 'transfer', 'bonus', 'debt']) {
        if ((byMethod[m] ?? 0) > 0) await addPayment(m, byMethod[m]!);
      }
      for (final e in giftCardsUsed.entries) {
        await addPayment('gift_card', e.value, e.key.code, e.key.id);
        final newBal = e.key.balance - e.value;
        await (db.update(db.giftCards)..where((g) => g.id.equals(e.key.id))).write(
            GiftCardsCompanion(
                balance: Value(newBal),
                status: Value(newBal <= 0 ? 'used' : 'active'),
                updatedAt: Value(now)));
      }

      // customer: stats, debt, bonus
      if (customer != null) {
        var debt = customer.debtBalance;
        var bonus = customer.bonusBalance;
        Future<void> ledger(String kind, int amount, int after, {DateTime? due}) =>
            db.into(db.customerLedger).insert(CustomerLedgerCompanion.insert(
                  id: newId(),
                  customerId: customer!.id,
                  kind: kind,
                  amount: amount,
                  balanceAfter: after,
                  refType: const Value('sale'),
                  refId: Value(saleId),
                  userId: Value(r.cashierId),
                  shiftId: Value(r.shiftId),
                  dueDate: Value(due),
                  createdAt: Value(now),
                  updatedAt: Value(now),
                ));
        if (debtPay > 0) {
          debt += debtPay;
          await ledger('debt_sale', debtPay, debt, due: r.debtDueDate);
        }
        if (bonusPay > 0) {
          bonus -= bonusPay;
          await ledger('bonus_spend', -bonusPay, bonus);
        }
        if (bonusEarned > 0) {
          bonus += bonusEarned;
          await ledger('bonus_earn', bonusEarned, bonus);
        }
        await (db.update(db.customers)..where((c) => c.id.equals(customer!.id))).write(
            CustomersCompanion(
                debtBalance: Value(debt),
                bonusBalance: Value(bonus),
                totalSpent: Value(customer.totalSpent + total),
                visits: Value(customer.visits + 1),
                lastVisitAt: Value(now),
                updatedAt: Value(now)));
        await db.markDirty('customers', customer.id);
      }

      if (priced.discountTotal > 0) {
        await db.audit(AuditCodes.saleDiscount,
            userId: r.cashierId,
            entity: 'sale',
            entityId: saleId,
            details: 'discount=${priced.discountTotal}; promos=${priced.appliedPromotions.join(", ")}');
      }
      await db.markDirty('sales', saleId);
      final sale = await (db.select(db.sales)..where((s) => s.id.equals(saleId))).getSingle();
      return CheckoutResult(sale, change);
    });
  }

  /// Manual discount of [pct] % ([amount] minor units) by the actor of [c]
  /// (UR §6.2, canon §22 #1). Within the actor's own `max_pct` it passes;
  /// above it needs (a) an approval grant in [c] (PIN verified for this
  /// command, ApprovalService.verifyOnSite) or (b) the legacy
  /// `discountApprovedBy` id of the cart (OQ-P4: parked carts keep it across
  /// restarts), re-checked now: the approver exists, is active, holds
  /// `approvals.approve` and `pos.discount.manual`, covers [pct] and is not
  /// the actor. An approver who is the actor himself (a manager approved, then
  /// checked the cart out) is ignored and his own limit decides, as before E4.
  Future<void> _requireManualDiscount(CommandContext c, CheckoutRequest r, double pct, int amount) async {
    const key = PermKeys.posDiscountManual;
    final d = await guard.decide(c, key, values: {'max_pct': pct});
    if (d is Allowed) return;
    if (d is Denied || c.approvalIds.isNotEmpty) {
      await guard.require(c, key, values: {'max_pct': pct, 'manual_amount': amount}, docType: DocTypes.sales);
      return;
    }
    final approver = r.discountApprovedBy;
    if (approver != null && approver != r.cashierId) {
      await guard.requireApprover(c,
          approverId: approver,
          key: key,
          values: {'max_pct': pct},
          limitMessage: (a, v) => L.current
              .posApproverLimit(a.name, (v.limit as num).toStringAsFixed(0), pct.toStringAsFixed(1)));
      return;
    }
    final limit = d is NeedsApproval ? d.violation?.limit : null;
    throw BusinessException(
        L.current.errManualDiscountLimit(pct.toStringAsFixed(1), ((limit as num?) ?? 0).toStringAsFixed(0)),
        code: ErrorCodes.discountLimit);
  }

  /// Partial or full return. Refund amount per line is proportional to the
  /// line's paid total; the last unit returned takes the rounding remainder.
  Future<Return> returnItems({
    required String saleId,
    required List<ReturnLineInput> lines,
    required String refundMethod,
    required String userId,
    String? shiftId,
    String? reason,
    bool restock = true,
    DateTime? now,
    CommandContext? ctx,
  }) async {
    final at = now ?? DateTime.now();
    final wanted = lines.where((l) => l.qty > 0).toList();
    if (wanted.isEmpty) throw BusinessException(L.current.errSelectReturnItems);
    final c = commandContext(ctx, userId, now: now);
    return guard.transaction(() async {
      // Key first (UR §11.2 p.1); the amount limit and a grant are checked
      // below, once the refund total is known.
      await guard.requireKey(c, PermKeys.posReturnReceipt);
      final sale = await (db.select(db.sales)..where((s) => s.id.equals(saleId)))
          .getSingleOrNull();
      if (sale == null) throw BusinessException(L.current.errSaleNotFound);
      if (sale.status == 'voided' || sale.status == 'returned') {
        throw BusinessException(L.current.errFullyReturned);
      }
      final days = int.tryParse(await db.getSetting('return_days') ?? '') ?? 14;
      if (days > 0 && at.difference(sale.createdAt).inDays > days) {
        throw BusinessException(L.current.errReturnPeriodExpired('$days'));
      }
      final items = await (db.select(db.saleItems)..where((i) => i.saleId.equals(saleId))).get();
      final byId = {for (final i in items) i.id: i};

      final returnId = newId();
      var total = 0;
      final rows = <ReturnItemsCompanion>[];
      final restocks = <({String productId, double qty, int unitCost})>[];
      for (final l in wanted) {
        final it = byId[l.saleItemId];
        if (it == null) throw BusinessException(L.current.errLineNotInSale);
        final available = Qty.round(it.qty - it.returnedQty);
        if (l.qty > available + 1e-9) {
          throw BusinessException(L.current.errReturnQtyExceeded(it.productName, Qty.format(available)));
        }
        final isLast = (available - l.qty).abs() < 1e-9;
        // What was really refunded for this line so far (each earlier
        // partial return was rounded on its own): the cumulative amount is
        // round(total × returned / qty), so the sum never drifts and the last
        // unit returns exactly the rest of the line total.
        final alreadyRefunded = await _refundedOf(it.id);
        final cumulative = isLast ? it.total : (it.total * (it.returnedQty + l.qty) / it.qty).round();
        final amount = max(0, min(it.total - alreadyRefunded, cumulative - alreadyRefunded));
        total += amount;
        rows.add(ReturnItemsCompanion.insert(
          id: newId(),
          returnId: returnId,
          saleItemId: it.id,
          productId: it.productId,
          qty: l.qty,
          amount: amount,
          createdAt: Value(at),
          updatedAt: Value(at),
        ));
        restocks.add((productId: it.productId, qty: l.qty, unitCost: it.unitCost));
      }

      // validate refund method against what was paid
      final payments = await (db.select(db.salePayments)..where((p) => p.saleId.equals(saleId))).get();
      final paidBy = <String, int>{};
      for (final p in payments) {
        paidBy[p.method] = (paidBy[p.method] ?? 0) + p.amount;
      }

      // Permissions with the values (cumulative per sale, UR §2.5 p.6: every
      // earlier return of this sale counts) and the refund-method override.
      await guard.require(c, PermKeys.posReturnReceipt,
          values: {'max_amount': sale.refundedTotal + total}, docType: DocTypes.returns, docId: saleId);
      if (!paidBy.containsKey(refundMethod)) {
        await guard.require(c, PermKeys.posReturnMethodOverride, docType: DocTypes.returns, docId: saleId);
      }

      // Writes start here (the loop above only computed the lines).
      for (var i = 0; i < wanted.length; i++) {
        final l = wanted[i];
        final it = byId[l.saleItemId]!;
        await (db.update(db.saleItems)..where((t) => t.id.equals(it.id))).write(
            SaleItemsCompanion(returnedQty: Value(Qty.round(it.returnedQty + l.qty)), updatedAt: Value(at)));
        if (restock) {
          final r = restocks[i];
          await stock.move(
            productId: r.productId,
            delta: r.qty,
            type: 'return',
            refType: 'return',
            refId: returnId,
            userId: userId,
            unitCost: r.unitCost,
            reason: reason,
          );
        }
      }
      Customer? customer;
      if (sale.customerId != null) {
        customer = await (db.select(db.customers)..where((c) => c.id.equals(sale.customerId!)))
            .getSingleOrNull();
      }
      if (refundMethod == 'debt' || refundMethod == 'bonus') {
        if (customer == null) throw BusinessException(L.current.errSaleNoCustomer);
      }
      if (refundMethod == 'cash' || refundMethod == 'card' || refundMethod == 'transfer') {
        // money back out of the till requires an open shift
        if (refundMethod == 'cash' && shiftId == null) {
          throw BusinessException(L.current.errOpenShiftForCashRefund);
        }
      }

      final number = await db.nextNumber('return');
      await db.into(db.returns).insert(ReturnsCompanion.insert(
            id: returnId,
            number: number,
            deviceCode: Value(await db.deviceCode()),
            saleId: saleId,
            shiftId: Value(shiftId),
            userId: Value(userId),
            total: total,
            refundMethod: refundMethod,
            reason: Value(reason),
            restock: Value(restock),
            createdAt: Value(at),
            updatedAt: Value(at),
          ));
      for (final row in rows) {
        await db.into(db.returnItems).insert(row);
      }

      // sale status
      final refunded = sale.refundedTotal + total;
      final itemsAfter = await (db.select(db.saleItems)..where((i) => i.saleId.equals(saleId))).get();
      final fully = itemsAfter.every((i) => (i.qty - i.returnedQty).abs() < 1e-9);
      await (db.update(db.sales)..where((s) => s.id.equals(saleId))).write(SalesCompanion(
          refundedTotal: Value(refunded),
          status: Value(fully ? 'returned' : 'partially_returned'),
          updatedAt: Value(at)));

      // customer effects
      if (customer != null) {
        var debt = customer.debtBalance;
        var bonus = customer.bonusBalance;
        Future<void> ledger(String kind, int amount, int after) =>
            db.into(db.customerLedger).insert(CustomerLedgerCompanion.insert(
                  id: newId(),
                  customerId: customer!.id,
                  kind: kind,
                  amount: amount,
                  balanceAfter: after,
                  refType: const Value('return'),
                  refId: Value(returnId),
                  userId: Value(userId),
                  shiftId: Value(shiftId),
                  createdAt: Value(at),
                  updatedAt: Value(at),
                ));
        if (refundMethod == 'debt') {
          debt -= total;
          await ledger('debt_adjust', -total, debt);
        } else if (refundMethod == 'bonus') {
          bonus += total;
          await ledger('bonus_adjust', total, bonus);
        }
        // claw back bonus earned proportionally
        if (sale.bonusEarned > 0 && sale.total > 0) {
          final claw = fully
              ? sale.bonusEarned - (sale.bonusEarned * sale.refundedTotal / sale.total).round()
              : (sale.bonusEarned * total / sale.total).round();
          final c = min(claw, max(0, bonus));
          if (c > 0) {
            bonus -= c;
            await ledger('bonus_adjust', -c, bonus);
          }
        }
        await (db.update(db.customers)..where((c) => c.id.equals(customer!.id))).write(
            CustomersCompanion(
                debtBalance: Value(debt),
                bonusBalance: Value(bonus),
                totalSpent: Value(max(0, customer.totalSpent - total)),
                updatedAt: Value(at)));
      }

      await db.audit(AuditCodes.saleReturn,
          userId: userId, entity: 'sale', entityId: saleId,
          details: 'return #$number total=$total method=$refundMethod; $reason');
      await db.markDirty('returns', returnId);
      return (db.select(db.returns)..where((r) => r.id.equals(returnId))).getSingle();
    });
  }

  /// Cancels a whole sale (e.g. cashier mistake) by returning everything
  /// with the original payment split. Only allowed in the same open shift.
  Future<void> voidSale(String saleId,
      {required String userId, required String reason, String? shiftId, CommandContext? ctx}) async {
    if (reason.trim().isEmpty) throw BusinessException(L.current.errVoidReasonRequired);
    final c = commandContext(ctx, userId);
    await guard.transaction(() async {
      final sale = await (db.select(db.sales)..where((s) => s.id.equals(saleId))).getSingle();
      await guard.require(c, PermKeys.posVoid,
          values: {'max_amount': sale.total}, docType: DocTypes.sales, docId: saleId);
      if (sale.status != 'completed') {
        throw BusinessException(L.current.errVoidOnlyWithoutReturns);
      }
      if (sale.shiftId != null && sale.shiftId != shiftId) {
        throw BusinessException(L.current.errSaleOtherShift);
      }
      final items = await (db.select(db.saleItems)..where((i) => i.saleId.equals(saleId))).get();
      final payments = await (db.select(db.salePayments)..where((p) => p.saleId.equals(saleId))).get();
      for (final it in items) {
        await stock.move(
            productId: it.productId,
            delta: it.qty,
            type: 'return',
            refType: 'void',
            refId: saleId,
            userId: userId,
            reason: reason);
        await (db.update(db.saleItems)..where((t) => t.id.equals(it.id)))
            .write(SaleItemsCompanion(returnedQty: Value(it.qty)));
      }
      if (sale.customerId != null) {
        final c = await (db.select(db.customers)..where((t) => t.id.equals(sale.customerId!))).getSingle();
        var debt = c.debtBalance;
        var bonus = c.bonusBalance;
        for (final p in payments) {
          if (p.method == 'debt') debt -= p.amount;
          if (p.method == 'bonus') bonus += p.amount;
        }
        bonus = max(0, bonus - sale.bonusEarned);
        final note = 'Аннулирование чека №${docNo(sale.number, sale.deviceCode)}';
        await db.into(db.customerLedger).insert(CustomerLedgerCompanion.insert(
              id: newId(),
              customerId: c.id,
              kind: 'debt_adjust',
              amount: debt - c.debtBalance,
              balanceAfter: debt,
              refType: const Value('void'),
              refId: Value(saleId),
              userId: Value(userId),
              note: Value(note),
            ));
        // Bonus change of the void is a ledger row too, so bonusBalance ==
        // Σ bonus ledger amounts (D-025; before v5 it was cache-only).
        if (bonus != c.bonusBalance) {
          await db.into(db.customerLedger).insert(CustomerLedgerCompanion.insert(
                id: newId(),
                customerId: c.id,
                kind: 'bonus_adjust',
                amount: bonus - c.bonusBalance,
                balanceAfter: bonus,
                refType: const Value('void'),
                refId: Value(saleId),
                userId: Value(userId),
                note: Value(note),
              ));
        }
        await (db.update(db.customers)..where((t) => t.id.equals(c.id))).write(CustomersCompanion(
            debtBalance: Value(debt),
            bonusBalance: Value(bonus),
            totalSpent: Value(max(0, c.totalSpent - sale.total)),
            visits: Value(max(0, c.visits - 1))));
      }
      for (final p in payments.where((p) => p.method == 'gift_card' && p.reference != null)) {
        // By id: the code can change after a sync collision (D-025).
        final g = await (db.select(db.giftCards)
              ..where((t) => p.giftCardId != null ? t.id.equals(p.giftCardId!) : t.code.equals(p.reference!)))
            .getSingleOrNull();
        if (g != null) {
          // Same rule as SyncAggregates (D-025): a card whose own sale was
          // voided (possibly on another register) has balance 0 and stays
          // blocked; a blocked or expired card keeps its status (the owner's
          // block is not undone); otherwise the status follows the balance,
          // which after offline double spending can still be ≤ 0 («used»).
          final giftSaleVoided = await (db.select(db.giftCardSales)
                ..where((s) => s.giftCardId.equals(g.id) & s.status.equals('voided') & s.deletedAt.isNull())
                ..limit(1))
              .getSingleOrNull();
          final refunded = giftSaleVoided != null ? 0 : g.balance + p.amount;
          final status = giftSaleVoided != null
              ? 'blocked'
              : (g.status == 'active' || g.status == 'used')
                  ? (refunded <= 0 ? 'used' : 'active')
                  : g.status;
          await (db.update(db.giftCards)..where((t) => t.id.equals(g.id)))
              .write(GiftCardsCompanion(balance: Value(refunded), status: Value(status)));
        }
      }
      await (db.update(db.sales)..where((s) => s.id.equals(saleId))).write(SalesCompanion(
          status: const Value('voided'),
          voidReason: Value(reason),
          refundedTotal: Value(sale.total),
          updatedAt: Value(DateTime.now())));
      await db.audit(AuditCodes.saleVoid, userId: userId, entity: 'sale', entityId: saleId, details: reason);
    });
  }
}
