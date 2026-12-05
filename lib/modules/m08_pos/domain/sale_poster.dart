// Sale checkout through the posting engine (plan_engine §12.1; doc_type
// `sales`). Part of sale_service.dart: it shares the pricing helpers of
// [SaleService] (quote and checkout price a cart the same way).
//
// v7 fidelity (plan_engine §4.2): [SalePoster.load] reads and checks in the
// order the service always did, so every refusal keeps its text and its
// precedence; the plan lists the writes in today's order ([PlanOrder.asWritten]):
// the `discount.override` audit row (written while validating, before the
// header), header, lines, one stock movement per product (lines aggregated,
// enforced on the aggregate), payments cash · card · transfer · bonus · debt ·
// gift (each gift payment followed by its card), customer ledger rows and
// caches, `sale.discount` audit.
part of 'sale_service.dart';

/// A checkout command: the request and the moment of the sale.
final class CheckoutCommand {
  const CheckoutCommand(this.request, this.now);
  final CheckoutRequest request;
  final DateTime now;
}

/// One payment row of a sale.
final class CheckoutPayment {
  const CheckoutPayment(this.id, this.method, this.amount, {this.reference, this.card});
  final String id;
  final String method;
  final int amount;
  final String? reference;
  final GiftCard? card;
}

/// What [SalePoster.load] read and checked.
final class CheckoutState {
  const CheckoutState({
    required this.saleId,
    required this.itemIds,
    required this.products,
    required this.priced,
    required this.change,
    required this.payments,
    required this.customer,
    required this.debtPay,
    required this.bonusPay,
    required this.bonusEarned,
    required this.costTotal,
    required this.deviceCode,
    required this.discountOverridePct,
    this.discountOverrideBy,
    this.imei = const ImeiSalePlan([], {}, []),
  });
  final String saleId;
  final List<String> itemIds;
  final Map<String, Product> products;
  final PricingResult priced;
  final int change;
  final List<CheckoutPayment> payments;
  final Customer? customer;
  final int debtPay;
  final int bonusPay;
  final int bonusEarned;
  final int costTotal;
  final String? deviceCode;

  /// The manual discount % approved for this sale (audit row
  /// `discount.override`), null when none.
  final double? discountOverridePct;

  /// Who approved it: the approver of the `pos.discount.manual` grant this
  /// command consumed (PIN in the same command, §22 #1); never the cart's
  /// display-only `discountApprovedBy`.
  final String? discountOverrideBy;

  /// The phone (IMEI unit) of each line, checked ([checkImeiSale]).
  final ImeiSalePlan imei;
}

final class SalePoster extends DocumentPoster<CheckoutCommand, CheckoutState, CheckoutResult> {
  SalePoster(this.svc);
  final SaleService svc;

  PermissionGuard get guard => svc.guard;

  @override
  String get docType => DocTypes.sales;

  /// A repeat of the command (same command id = sale id) returns the sale it
  /// posted; a sale of another cashier under that id is `already_posted`.
  @override
  Future<CheckoutResult?> findExisting(CheckoutCommand cmd, PostingRun run) async {
    final id = run.ctx.commandId;
    if (id == null) return null;
    final sale = await (run.db.select(run.db.sales)..where((s) => s.id.equals(id))).getSingleOrNull();
    if (sale == null) return null;
    if (sale.cashierId != cmd.request.cashierId) throw alreadyPostedByOther();
    return CheckoutResult(sale, sale.changeDue);
  }

  @override
  Future<GuardRequirement> requirement(CheckoutCommand cmd, PostingRun run) async =>
      const GuardRequirement(docType: DocTypes.sales, permissions: [PermissionNeed(PermKeys.posSell)]);

  @override
  Future<CheckoutState> load(CheckoutCommand cmd, PostingRun run) async {
    final db = run.db;
    final r = cmd.request;
    final now = cmd.now;
    final c = run.ctx;
    for (final l in r.lines) {
      final base = l.basePrice;
      final editor = l.priceEditedBy;
      if (base == null || editor == null || l.unitPrice == base) continue;
      // OQ-P6 follow-up (OQ-E4-40): a price edited by another user who is
      // no longer signed in (parked/held cart, switch back by PIN) is not
      // re-checked: that user may since have been deactivated or demoted,
      // and the UI has no flow to re-approve the line, while v7 sold it at
      // the edited price. The edit itself was gated by the UI.
      if (editor != c.actor.userId && SessionSnapshots.roleOf(editor) == null) continue;
      final values = <String, Object>{
        if (l.unitPrice < base && base > 0) 'max_decrease_pct': (base - l.unitPrice) * 100 / base,
        'allow_increase': l.unitPrice > base,
      };
      final ec = c.withActor(Actor.user(editor));
      await guard.require(ec.withApprovalIds(svc._priceGrantIds(ec, values)), PermKeys.posPriceOverride,
          values: values, docType: DocTypes.sales);
    }
    // --- shift
    final requireShift = (await db.getSetting('require_shift')) != '0';
    if (requireShift) {
      if (r.shiftId == null) throw BusinessException(L.current.errOpenShiftToSell);
      final shift = await (db.select(db.shifts)..where((s) => s.id.equals(r.shiftId!))).getSingleOrNull();
      if (shift == null || shift.status != 'open') {
        throw BusinessException(L.current.errShiftClosedOpenNew);
      }
    }

    final products = await svc._loadProducts(r.lines.map((l) => l.productId));
    for (final l in r.lines) {
      final p = products[l.productId];
      if (p == null || p.deletedAt != null) {
        throw BusinessException(L.current.errProductNotFoundOrDeleted);
      }
    }
    // IMEIs: one phone per line, in stock; required for tracked products
    // of a phone shop.
    final imei = await checkImeiSale(
        db,
        [for (final l in r.lines) (productId: l.productId, qty: l.qty, imei: l.imei, skipped: l.imeiSkipped)],
        products: products,
        phoneShop: ImeiRules.phoneShopOn(db));
    final promos = await svc.activePromotions(r.now);
    final customerPct = await svc._customerPct(r.customerId);
    final roundingStep = await svc._roundingStep(r);
    final priced = svc._price(r, products, promos, customerPct, roundingStep: roundingStep);
    if (r.promoCode != null && r.promoCode!.trim().isNotEmpty && priced.promoCodeValid != true) {
      throw BusinessException(L.current.errPromoInvalid);
    }
    final total = priced.total;

    // --- manual discount limit (defense in depth; UI also checks).
    // Manual part = total discount with manual inputs − without them.
    // (both sides without cash rounding, which is not a manual discount)
    double? overridePct;
    String? overrideBy;
    final withManual = roundingStep > 0 ? svc._price(r, products, promos, customerPct) : priced;
    final automatic = svc._price(r, products, promos, customerPct, includeManual: false);
    final manualTotal = withManual.discountTotal - automatic.discountTotal;
    if (manualTotal > 0 && priced.subtotal > 0) {
      final pct = manualTotal * 100 / priced.subtotal;
      final approvedBy = await svc._requireManualDiscount(c, pct, manualTotal);
      // Only the approver of the grant this command consumed (§22 #14): the
      // cart's `discountApprovedBy` is display data and may be stale (the
      // discount lowered under the cashier's own limit, a parked cart).
      overrideBy = approvedBy;
      if (overrideBy != null) overridePct = pct;
    }

    // --- customer
    Customer? customer;
    if (r.customerId != null) {
      customer = await (db.select(db.customers)..where((c) => c.id.equals(r.customerId!))).getSingleOrNull();
      if (customer == null) throw BusinessException(L.current.commonCustomerNotFound);
    }

    // --- payments validation
    final byMethod = <String, int>{};
    for (final p in r.payments) {
      if (p.amount == 0) continue;
      byMethod[p.method] = (byMethod[p.method] ?? 0) + p.amount;
    }
    final nonCash = byMethod.entries.where((e) => e.key != 'cash').fold(0, (s, e) => s + e.value);
    final cashTendered = byMethod['cash'] ?? 0;
    if (nonCash > total) {
      throw BusinessException(L.current.errNonCashExceedsTotal);
    }
    final cashNeeded = total - nonCash;
    if (cashTendered < cashNeeded) {
      throw BusinessException(L.current.errInsufficientPayment(Money.format(cashNeeded - cashTendered)));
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
      final card =
          await (db.select(db.giftCards)..where((g) => g.code.equals(code) & g.deletedAt.isNull())).getSingleOrNull();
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

    // payments: store APPLIED amounts (cash minus change)
    final payments = <CheckoutPayment>[
      if (cashApplied > 0) CheckoutPayment(newId(), 'cash', cashApplied),
      for (final m in ['card', 'transfer', 'bonus', 'debt'])
        if ((byMethod[m] ?? 0) > 0) CheckoutPayment(newId(), m, byMethod[m]!),
      for (final e in giftCardsUsed.entries)
        CheckoutPayment(newId(), 'gift_card', e.value, reference: e.key.code, card: e.key),
    ];
    final bonusBase = total - bonusPay;
    return CheckoutState(
      saleId: run.ctx.commandId ?? newId(),
      itemIds: [for (final _ in r.lines) newId()],
      products: products,
      priced: priced,
      change: change,
      payments: payments,
      customer: customer,
      debtPay: debtPay,
      bonusPay: bonusPay,
      bonusEarned: (customer != null && loyalty.enabled && loyalty.earnPercent > 0)
          ? Money.percent(max(0, bonusBase), loyalty.earnPercent)
          : 0,
      costTotal: r.lines.fold<int>(0, (s, l) => s + (products[l.productId]!.costPrice * l.qty).round()),
      deviceCode: await db.deviceCode(),
      discountOverridePct: overridePct,
      discountOverrideBy: overrideBy,
      imei: imei,
    );
  }

  @override
  Future<Map<String, int>> allocateNumbers(CheckoutCommand cmd, CheckoutState state, PostingRun run) async =>
      {'sale': await run.db.nextNumber('sale')};

  @override
  PostingPlan plan(CheckoutCommand cmd, CheckoutState s, Map<String, int> numbers, PostingRun run) {
    final r = cmd.request;
    final now = cmd.now;
    final saleId = s.saleId;
    final priced = s.priced;
    final total = priced.total;
    final steps = <Object>[
      if (s.discountOverridePct != null)
        AuditStep(AuditRecord(LegacyAuditCodes.discountOverride,
            userId: s.discountOverrideBy,
            entity: 'cashier',
            entityId: r.cashierId,
            details: 'manual=${s.discountOverridePct!.toStringAsFixed(1)}%')),
      RowWrite('sales', saleId,
          values: SalesCompanion.insert(
            id: saleId,
            number: numbers['sale']!,
            deviceCode: Value(s.deviceCode),
            shiftId: Value(r.shiftId),
            registerId: Value(r.registerId),
            cashierId: Value(r.cashierId),
            sellerId: Value(r.sellerId ?? r.cashierId),
            customerId: Value(r.customerId),
            status: 'completed',
            subtotal: priced.subtotal,
            discountTotal: Value(priced.discountTotal),
            total: total,
            costTotal: Value(s.costTotal),
            vatTotal: Value(priced.vatTotal),
            paidTotal: Value(total),
            changeDue: Value(s.change),
            bonusEarned: Value(s.bonusEarned),
            promoCode: Value(r.promoCode?.trim().isEmpty ?? true ? null : r.promoCode!.trim()),
            note: Value(r.note),
            createdAt: Value(now),
            updatedAt: Value(now),
          )),
      for (var i = 0; i < r.lines.length; i++)
        RowWrite('sale_items', s.itemIds[i],
            phase: PlanPhase.lines,
            values: SaleItemsCompanion.insert(
              id: s.itemIds[i],
              saleId: saleId,
              productId: r.lines[i].productId,
              productName: s.products[r.lines[i].productId]!.name,
              qty: Qty.round(r.lines[i].qty),
              unitPrice: r.lines[i].unitPrice,
              unitCost: Value(s.products[r.lines[i].productId]!.costPrice),
              discount: Value(priced.byKey('$i')!.discount),
              total: priced.byKey('$i')!.total,
              vatPercent: Value(s.products[r.lines[i].productId]!.vatPercent),
              warrantyUntil: Value(s.products[r.lines[i].productId]!.warrantyMonths > 0
                  ? DateTime(now.year, now.month + s.products[r.lines[i].productId]!.warrantyMonths, now.day)
                  : null),
              createdAt: Value(now),
              updatedAt: Value(now),
            )),
      // One movement per product, the lines aggregated (the stock check is on
      // the aggregate); v8 key: the first line of the product.
      for (final e in _qtyByProduct(r.lines).entries)
        StockEffects.move(
          docType: DocTypes.sales,
          docId: saleId,
          kind: StockEffectKinds.stock,
          lineRef: e.value.$1,
          productId: e.key,
          delta: -e.value.$2,
          type: 'sale',
          refType: 'sale',
          refId: saleId,
          userId: r.cashierId,
          enforce: true,
          // IMEI events of the product's phones name this movement.
          id: s.imei.movementIds[e.key],
        ),
      // The phones of the IMEI lines leave stock with the movement (one
      // event per line; a phone from before IMEIs is registered first).
      for (var i = 0; i < r.lines.length; i++)
        if (s.imei.unitAt(i) case final u?) ...[
          if (u.draft != null)
            ImeiEffects.event(
              docType: DocTypes.legacyManual,
              docId: u.unitId,
              effectKind: StockEffectKinds.stock,
              lineRef: u.unitId,
              sub: 0,
              spec: legacyAddEvent(u, at: now, userId: r.cashierId),
            ),
          ImeiEffects.event(
            docType: DocTypes.sales,
            docId: saleId,
            effectKind: StockEffectKinds.stock,
            lineRef: i + 1,
            sub: 0,
            spec: ImeiEventSpec(
              serialUnitId: u.unitId,
              kind: ImeiEventKind.sale,
              qty: -1,
              docType: ImeiDocType.sales,
              docId: saleId,
              docLineId: s.itemIds[i],
              effectAt: now,
              movementId: s.imei.movementIds[r.lines[i].productId],
              userId: r.cashierId,
            ),
          ),
        ],
      for (var i = 0; i < s.payments.length; i++) ...[
        RowWrite('sale_payments', s.payments[i].id,
            phase: PlanPhase.lines,
            values: SalePaymentsCompanion.insert(
              id: s.payments[i].id,
              saleId: saleId,
              method: s.payments[i].method,
              amount: s.payments[i].amount,
              reference: Value(s.payments[i].reference),
              giftCardId: Value(s.payments[i].card?.id),
              createdAt: Value(now),
              updatedAt: Value(now),
            )),
        if (s.payments[i].card case final card?)
          GiftCardEffects.redeem(
            docType: DocTypes.sales,
            docId: saleId,
            lineRef: i + 1,
            giftCardId: card.id,
            values: GiftCardsCompanion(
                balance: Value(card.balance - s.payments[i].amount),
                status: Value(card.balance - s.payments[i].amount <= 0 ? 'used' : 'active'),
                updatedAt: Value(now)),
          ),
      ],
      ..._customerSteps(r, s, now),
      // «Без IMEI» at the till for a phone without units (ImeiRules).
      for (final i in s.imei.skipped)
        AuditRecord(AuditCodes.serialStatusChange,
            userId: r.cashierId,
            entity: 'product',
            entityId: r.lines[i].productId,
            details: 'imei_skipped; sale=$saleId'),
      // A phone from before IMEIs registered beyond the phones without an
      // IMEI (some left without an IMEI event: imeiRoomOf).
      for (final i in s.imei.overCount)
        AuditRecord(AuditCodes.serialStatusChange,
            userId: r.cashierId,
            entity: 'imei_unit',
            entityId: s.imei.units[i]!.unitId,
            details: 'imei=${s.imei.units[i]!.numbers.imei1}; registered_over_count; sale=$saleId'),
      if (priced.discountTotal > 0)
        AuditStep(AuditRecord(AuditCodes.saleDiscount,
            userId: r.cashierId,
            entity: 'sale',
            entityId: saleId,
            details: 'discount=${priced.discountTotal}; promos=${priced.appliedPromotions.join(", ")}')),
    ];
    return PostingPlan(
      order: PlanOrder.asWritten,
      steps: steps.map(planStep).toList(),
      events: [
        DomainEvent(EventNames.salePosted,
            docType: DocTypes.sales, docId: saleId, payload: {'total': total, 'lines': r.lines.length}),
        if (s.bonusPay > 0) DomainEvent(EventNames.bonusRedeemed, docType: DocTypes.sales, docId: saleId),
        if (s.bonusEarned > 0) DomainEvent(EventNames.bonusAccrued, docType: DocTypes.sales, docId: saleId),
        if (s.debtPay > 0) DomainEvent(EventNames.debtCreated, docType: DocTypes.sales, docId: saleId),
        if (s.payments.any((p) => p.card != null))
          DomainEvent(EventNames.giftCardRedeemed, docType: DocTypes.sales, docId: saleId),
        DomainEvent(EventNames.stockMoved, docType: DocTypes.sales, docId: saleId),
      ],
    );
  }

  /// Product → (first line number, total qty), in first-appearance order.
  static Map<String, (int, double)> _qtyByProduct(List<CheckoutLine> lines) {
    final out = <String, (int, double)>{};
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      final prev = out[l.productId];
      out[l.productId] = (prev?.$1 ?? i + 1, (prev?.$2 ?? 0) + l.qty);
    }
    return out;
  }

  /// Customer: debt, bonus spent, bonus earned (ledger rows), then the caches.
  List<Object> _customerSteps(CheckoutRequest r, CheckoutState s, DateTime now) {
    final customer = s.customer;
    if (customer == null) return const [];
    var debt = customer.debtBalance;
    var bonus = customer.bonusBalance;
    Effect ledger(String kind, int amount, int after, {DateTime? due}) => CustomerEffects.ledger(
          docType: DocTypes.sales,
          docId: s.saleId,
          kind: kind,
          row: CustomerLedgerCompanion(
            // id: given by the writer (RowIdPolicy)
            customerId: Value(customer.id),
            kind: Value(kind),
            amount: Value(amount),
            balanceAfter: Value(after),
            refType: const Value('sale'),
            refId: Value(s.saleId),
            userId: Value(r.cashierId),
            shiftId: Value(r.shiftId),
            dueDate: Value(due),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    final out = <Object>[];
    if (s.debtPay > 0) {
      debt += s.debtPay;
      out.add(ledger(CustomerLedgerKinds.debtSale, s.debtPay, debt, due: r.debtDueDate));
    }
    if (s.bonusPay > 0) {
      bonus -= s.bonusPay;
      out.add(ledger(CustomerLedgerKinds.bonusSpend, -s.bonusPay, bonus));
    }
    if (s.bonusEarned > 0) {
      bonus += s.bonusEarned;
      out.add(ledger(CustomerLedgerKinds.bonusEarn, s.bonusEarned, bonus));
    }
    out.add(CustomerEffects.caches(
      docType: DocTypes.sales,
      docId: s.saleId,
      customerId: customer.id,
      markDirty: true,
      values: CustomersCompanion(
          debtBalance: Value(debt),
          bonusBalance: Value(bonus),
          totalSpent: Value(customer.totalSpent + s.priced.total),
          visits: Value(customer.visits + 1),
          lastVisitAt: Value(now),
          updatedAt: Value(now)),
    ));
    return out;
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) => _writeSaleRow(run.db, row);

  @override
  Future<CheckoutResult> result(CheckoutCommand cmd, CheckoutState s, PostingPlan plan, PostingRun run) async {
    final sale = await (run.db.select(run.db.sales)..where((x) => x.id.equals(s.saleId))).getSingle();
    return CheckoutResult(sale, s.change);
  }
}

/// Writes a row of a sale document (M08 tables).
Future<void> _writeSaleRow(AppDatabase db, RowWrite row) async {
  final v = row.values;
  switch ((row.table, row.op)) {
    case ('sales', RowOp.insert):
      await db.into(db.sales).insert(v! as SalesCompanion);
    case ('sales', RowOp.update):
      await (db.update(db.sales)..where((s) => s.id.equals(row.id))).write(v! as SalesCompanion);
    case ('sale_items', RowOp.insert):
      await db.into(db.saleItems).insert(v! as SaleItemsCompanion);
    case ('sale_items', RowOp.update):
      await (db.update(db.saleItems)..where((t) => t.id.equals(row.id))).write(v! as SaleItemsCompanion);
    case ('sale_payments', RowOp.insert):
      await db.into(db.salePayments).insert(v! as SalePaymentsCompanion);
    default:
      throw StateError('$row: not a row of a sale');
  }
}
