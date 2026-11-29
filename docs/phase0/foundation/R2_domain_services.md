# R2: DreamPOS domain services, formulas, RBAC and gaps (Phase Zero input)

Repo: `C:/project/dreampos/.claude/worktrees/dream-dev-phase-zero-125e21` (branch `claude/dream-dev-phase-zero-125e21`, schema v7).
Sources read in full: `lib/domain/errors.dart`, `lib/domain/pricing.dart`, `lib/domain/services/*.dart` (8 services), `lib/core/money.dart`, `lib/core/doc_number.dart`, `lib/core/permissions.dart`, `lib/core/security/pin.dart`, `lib/core/providers.dart`, plus the helpers they call in `lib/core/db/database.dart` and `lib/core/db/tables.dart`. I also checked the UI and report call sites that matter for "where is this enforced" (`lib/features/...`, `lib/core/sync/aggregates.dart`).

Legend: **IMPLEMENTED**, **PARTIAL**, **MISSING**. All `file:line` refs are against the current worktree. Error texts are the `en.arb` strings (the UI also has ru/uz/ky).

---

## 0. Key facts

- Each business operation is a single drift transaction in a service class (`SaleService`, `StockService`, `ReceiptService`, `SupplierLedgerService`, `ShiftService`, `CustomerService`, `GiftCardService`, `AuthService`). They are wired as plain Riverpod `Provider`s (`lib/core/providers.dart:28-40`).
- **No service checks permissions.** The only `Perm` reference in `lib/domain` is a comment (`supplier_service.dart:229`). RBAC is applied by the UI only: route guards (`lib/app/nav.dart:24-36`, `lib/app/router.dart:55`), button gating, and boolean flags the caller passes in (for example `ReceiptService.post(canEditPrices:)`).
- Money is an `int` in minor units. There is one store currency, held in a static global (`Money.currency`, `money.dart:49`, set from settings in `providers.dart:93-98`). There is no FX and no multi-currency.
- Stock is one number per product (`products.stock_qty`) plus a `stock_movements` ledger. There is no warehouse, branch or organization dimension anywhere in the services.
- Double-posting protection (deterministic `effectId`, UUID v5) covers only 4 one-time effects: receipt reversal lines and their supplier-ledger row, inventory-count lines, supplier-payment cancel, and the warranty replacement write-off. **Checkout, return, void, debt payment, gift-card sale and gift-card void have no idempotency key.**
- On returns, the refund method is **not validated** against how the sale was paid. A `paidBy` map is computed and then never used (`sale_service.dart:584-588`). Returns never restore a gift-card balance.
- The per-user PIN lockout is **dead code**. `failedPinAttempts` and `lockedUntil` are only ever reset, never set. The only real brute-force protection is a device-wide throttle based on the local audit log.
- There are no exchanges, installments/credit plans, serial/IMEI/batch/expiry tracking, or held (parked) sales in the DB. Parked carts live in SharedPreferences.

---

## 1. Cross-cutting infrastructure

| Item | Where | Behaviour |
|---|---|---|
| `BusinessException(message, {code})` | `errors.dart:3-9` | User-facing message built with `L.current`. Optional machine `code` used: `discount_limit`, `stock`, `effect_done`, `throttle`, `pin_conflict`, `bad_pin`, `shift`, `overpay`. |
| `newId()` | `database.dart:16` | UUID v4. |
| `effectId(kind, sourceId)` | `database.dart:25` | UUID v5 in a fixed namespace over `'$kind:$sourceId'`. The same id on every register gives the same row, so an effect applies once (append-only + LWW). |
| `nextNumber(name)` | `database.dart:380-398` | `counters` row +1. With a device code set, it is also bumped above `MAX(number)` of that code in the document table. Counter names used: `sale`, `return`, `shift`, `receipt`, `gift_sale` (others in features). |
| `docNo(number, code)` | `doc_number.dart:5-8` | Shown as `15` or `A-15`. `parseDocNo` (`:18-24`) accepts `15`, `№15`, `A-15`, `a15`, `AB-7`. |
| `audit(action, …)` | `database.dart:413-422` | Inserts into `audit_log(seq autoinc, at, user_id, action, entity, entity_id, details)`. It is **local-only and not synced**. `details` is free text, often Russian. |
| `markDirty()` | `database.dart:430-433` | **No-op since v5.** SQLite triggers write `sync_outbox`. |
| `deviceCode()` | `database.dart:436-439` | Register letter, or null when sync is off. |
| `currentShiftQuery(code, own, registerId)` | `database.dart:455-467` | Latest `status='open'` shift. With sync on, it is narrowed to this device code (or `sync_own_shifts`), and optionally to `registerId`. |
| `Money.percent(a, p)` | `money.dart:111` | `(a*p/100).round()`. Dart `round()` is half away from zero. |
| `Money.parse` | `money.dart:72-81` | `(double * factor).round()`. Parses via `double`, so float error is possible on huge values. |
| `Qty.round(q)` | `money.dart:117` | Rounds to 3 decimals. Fractional units: `kg`, `l`, `m` (`:145`). Units: `pcs, kg, g, l, m, pack`. |
| `CurrencyConfig` | `money.dart:8-44` | `code`, `symbol`, `decimals`, `symbolBefore`. Presets: UZS(0), TJS(2), KZT(0), KGS(2), RUB(2), USD(2). |

Settings keys the services read (all in the key/value `settings` table, global per DB):

| Key | Meaning |
|---|---|
| `require_shift` | `!='0'` means on. |
| `allow_negative_stock` | `'1'` allows it globally. |
| `return_days` | Default 14; 0 means no limit. |
| `debt_requires_limit` | `'1'` refuses debt for customers with limit 0. |
| `cash_rounding` | Step in minor units, or `none`. |
| `loyalty_enabled` | Loyalty on/off. |
| `loyalty_earn_percent` | Earn rate. |
| `loyalty_max_redeem_percent` | Default **100** when the key is missing (`sale_service.dart:120`). The setup wizard writes 50. |
| `currency_*` | Currency config. |

---

## 2. Pricing engine (`lib/domain/pricing.dart`): IMPLEMENTED (pure, unit-tested)

Inputs:
- `PricingLine{key, productId, categoryId, qty(double), unitPrice(int), vatPercent, manualDiscount(int), noDiscount}`
- `PromoRule{type ∈ percent_order|amount_order|percent_category|percent_product|buy_x_get_y|promo_code, value, targetId, code, minOrderTotal, buyQty, getQty}`

Algorithm, `PricingEngine.price` (`:117-264`):

1. **Line gross** = `round(unitPrice × qty)` (`:37`). The service does not round qty before pricing; it stores `Qty.round(qty)` later (`sale_service.dart:398`).
2. **Per-line automatic discount: best wins, no stacking** (`:128-174`). Candidates:
   - Customer discount: `_pct(gross, customer.discountPercent)` (`:145-147`).
   - `percent_product` (target = productId) and `percent_category` (target = categoryId): `_pct(gross, value)`.
   - `buy_x_get_y` (`:156-161`): `free = (qty ~/ (buy+get)) × get`; discount `= unitPrice × free`.
   - Then `best = min(best, gross)` (`:164`).
   - `_pct(a, p) = p<=0 ? 0 : min(a, round(a×p/100))` (`:266-267`).
3. **Manual line discount**: `min(max(0, manualDiscount), gross − best)` (`:165`). It is added on top of `best`.
4. **Order level, best single** of order promotions and promo code (`:178-213`):
   - The base for percent order discounts is `discountableNet` = Σ line totals of lines without `noDiscount` (`:183-185`).
   - `minOrderTotal` is compared with `netAfterLines` (net of all lines).
   - Promo code matching is case-insensitive. If net < min, `codeValid=false`.
   - Promo code value: `value > 100` means a fixed amount in minor units; `≤ 100` means percent (`:201-203`). `amount_order` is always fixed.
   - A promo code competes with automatic order promotions. A valid code can lose and add nothing: `promoCodeValid=true` but the code is not in `appliedPromotions`.
5. **Manual order discount** (`:215-219`):
   - Percent: `_pct(discountableNet − orderDiscount, pct)`, so it compounds after the order promotion.
   - Amount: added as is.
6. **Clamp**: `orderDiscount = min(orderDiscount, eligibleNet)`. `eligible` = discountable lines with `total > 0` (`:222-224`).
7. **Cash rounding (D-015)** (`:225-235`): with `step > 1`, `finalTotal = net − orderDiscount` and `r = finalTotal % step`. Rounding applies (DOWN) only if `r>0 && finalTotal ≥ step && orderDiscount + r ≤ eligibleNet`, and `r` is added to `orderDiscount`. `roundingDiscount` is returned but **not persisted** separately: in the DB it is part of `discount_total`.
8. **Allocation of order discount across lines** (`:236-256`): `share_i = floor(orderDiscount × total_i / eligibleNet)`. The remainder is handed out 1 minor unit at a time, round-robin, over lines sorted by current total descending (skipping lines with total 0). This makes every line total exact, which is the precondition for exact partial returns.
9. **Line totals**:
   - `PricedLine.total = gross − (auto + manual + orderShare)`.
   - **VAT extraction (prices VAT-inclusive)**: `vat = vatPercent<=0 ? 0 : round(total × v / (100+v))` per line (`:83-85`).
   - `PricingResult.vatTotal = Σ line vat`.

Dead code: `allocateProportionally()` (`:271-285`) is unused, and `noDiscount` is never set by `SaleService` (gift cards are no longer sold as sale lines since D-023).

---

## 3. SaleService (`lib/domain/services/sale_service.dart`)

Constants:
- `paymentMethods = cash, card, transfer, bonus, debt, gift_card` (`:13`).
- `normalizeGiftCode` uppercases and strips spaces, `-` and `_` (`:31-32`).
- `LoyaltyConfig.load` (`:116-121`).

### 3.1 `activePromotions(at)` (`:135-156`)
Reads `promotions` where `is_active` and not deleted, and `startsAt ≤ now < endsAt` (nulls are open-ended). There are no per-store, per-branch, per-customer-segment or usage-count limits.

### 3.2 `quote(r)` (`:159-164`)
Same pricing as checkout (products, active promos, customer %, rounding step). It is read-only.

### 3.3 `checkout(CheckoutRequest)` (`:211-507`): IMPLEMENTED, one transaction

**Pre-transaction validation** (`:212-224`):

| Condition | Error |
|---|---|
| No lines | `errCartEmpty` "The receipt is empty" |
| `qty <= 0` or NaN | `errQtyMustBePositive` |
| `unitPrice < 0` | `errPriceNegative` |
| Payment amount < 0 | `errPaymentNegative` |
| Method not in list | `errUnknownPaymentMethodNamed` |

**Inside the transaction:**

1. **Shift** (`:229-237`). If `require_shift != '0'`:
   - `shiftId == null` gives `errOpenShiftToSell`.
   - Shift missing or not `open` gives `errShiftClosedOpenNew`.
   - It is **not** checked that the shift belongs to this register.
2. **Products** (`:239-245`): any product missing or `deletedAt != null` gives `errProductNotFoundOrDeleted`. Not checked: `isActive` (archived goods can be sold through the API), integer qty for `pcs`, and `unitPrice` vs `products.price` (the price override is trusted; the UI audits `pos.price_edit`).
3. **Pricing** (`:246-253`). A promo code entered but `promoCodeValid != true` gives `errPromoInvalid`.
4. **Manual discount limit**, "defense in depth" (`:255-282`):
   - `manualTotal = discountTotal(with manual, without rounding) − discountTotal(without manual)`.
   - `pct = manualTotal × 100 / subtotal`. Note the base is **gross subtotal before automatic discounts**.
   - `limit = max(users[cashierId].maxDiscountPercent, users[discountApprovedBy].maxDiscountPercent)`.
   - `pct > limit + 0.01` gives `errManualDiscountLimit` (code `discount_limit`).
   - With an approver, the service writes audit **`discount.override`** (userId = approver, entity `cashier`, details `manual=x%`).
   - The approver is **not** checked for active/deleted/role/`applyDiscount`, and no PIN is checked. Those checks are UI-only (`approvalError`, `lib/features/pos/widgets/pos_dialogs.dart:355-369`).
5. **Customer** (`:285-290`): not found gives `commonCustomerNotFound`. `deletedAt` is not checked.
6. **Payments** (`:293-311`):
   - Group by method.
   - `nonCash` = Σ non-cash. `nonCash > total` gives `errNonCashExceedsTotal`.
   - `cashNeeded = total − nonCash`. `cashTendered < cashNeeded` gives `errInsufficientPayment(short)`.
   - `change = cashTendered − cashNeeded`. Cash is stored at its *applied* amount (`cashNeeded`).
7. **Bonus payment** (`:313-325`):

   | Condition | Error |
   |---|---|
   | No customer | `errBonusNeedsCustomer` |
   | Loyalty off | `errLoyaltyDisabled` |
   | `bonusPay > customer.bonusBalance` | `errInsufficientBonus` |
   | `bonusPay > Money.percent(total, maxRedeemPercent)` | `errBonusMaxRedeem` |

8. **Debt payment, the credit limit** (`:326-336`):

   | Condition | Error |
   |---|---|
   | No customer | `errDebtNeedsCustomer` |
   | `debtLimit > 0 && debtBalance + debtPay > debtLimit` | `errCreditLimitExceeded(limit, debt)` |
   | `debtLimit == 0 && setting debt_requires_limit == '1'` | `errNoCredit` |

   Otherwise, **limit 0 means unlimited credit.** The `tables.dart:121` comment says "0 = no credit", which contradicts this. The setup wizard does not set `debt_requires_limit` (`lib/features/auth/setup_screen.dart:62-67`), so by default credit is unlimited.
9. **Gift card payments** (`:337-353`). Per payment, the card is looked up by normalized code, not deleted:

   | Condition | Error |
   |---|---|
   | Card not found | `errGiftCardNotFound` |
   | `status != 'active'` | `errGiftCardInactive` |
   | `now > expiresAt` | `errGiftCardExpired` |
   | `balance < amount` | `errGiftCardInsufficient` |

   Latent bug: `giftCardsUsed` is a `Map<GiftCard,int>`, and drift data classes compare by value. The same card used twice overwrites the map entry: both amounts count toward `nonCash`, but only the last one is debited and recorded. The UI allows only one card per sale (`payment_dialog.dart:353`).
10. **Writes**:

    `sales` (`:356-387`):
    - `number = nextNumber('sale')`, `device_code`, `shift_id`, `register_id`, `cashier_id`.
    - `seller_id = sellerId ?? cashierId`, `customer_id`, `status='completed'`.
    - `subtotal`, `discount_total`, `total`, `vat_total`, `paid_total = total` (debt included), `change_due`, `bonus_earned`, `promo_code`, `note`.
    - `cost_total = Σ round(products.costPrice × qty)` per line (`:358-359`).

    `sale_items`, one per cart line (`:389-410`):
    - `product_name` snapshot, `qty = Qty.round`, `unit_price`, `unit_cost = products.costPrice`.
    - `discount` = auto + manual + orderShare, `total`, `vat_percent`.
    - `warranty_until = DateTime(y, m + warrantyMonths, d)`. Dart overflow normalization applies, so Jan 31 + 1 month gives Mar 3.

    `stock_movements` via `StockService.move`, **aggregated per product** (`:412-426`): `delta = −qty`, type/refType `sale`, `refId = saleId`, `enforce: true`.

    `sale_payments` (`:429-443`): cash (applied amount), card, transfer, bonus, debt. Then one row per gift card with `reference = code` and `gift_card_id`.

    `gift_cards` (`:444-452`): `balance −= amount`; `status = balance<=0 ? 'used' : 'active'`.

    Customer (`:455-494`):
    - `customer_ledger` rows: `debt_sale` (+debtPay, `due_date = debtDueDate`), `bonus_spend` (−bonusPay), `bonus_earn` (+earned).
    - Each row carries `ref_type='sale'`, `shift_id` and `balanceAfter`.
    - `customers`: `debt_balance`, `bonus_balance`, `total_spent += total`, `visits += 1`, `last_visit_at`.

    Audit **`sale.discount`** when `discountTotal > 0` (`:496-502`). This includes pure cash rounding.

**Bonus accrual formula** (`:360-363`): `bonusEarned = Money.percent(max(0, total − bonusPay), earnPercent)`. It applies only if there is a customer, loyalty is on and `earnPercent > 0`. Bonus is also earned on the debt-paid and gift-card-paid portions. 1 bonus = 1 minor unit. There is no expiry, no tiers, and no per-category earn.

### 3.4 `returnItems(saleId, lines, refundMethod, userId, shiftId, reason, restock=true)` (`:511-682`): IMPLEMENTED, with gaps

Validations:

| Condition | Error |
|---|---|
| No qty > 0 | `errSelectReturnItems` |
| Sale missing | `errSaleNotFound` |
| Status `voided` or `returned` | `errFullyReturned` |
| `return_days>0 && (now − sale.createdAt).inDays > days` | `errReturnPeriodExpired` (24h periods, not calendar days) |
| Line not in sale | `errLineNotInSale` |
| `qty > (qty − returnedQty) + 1e-9` | `errReturnQtyExceeded` |
| Refund `debt` or `bonus` without a customer | `errSaleNoCustomer` |
| Refund `cash` with `shiftId == null` | `errOpenShiftForCashRefund` |

Not validated:
- The shift being open, or belonging to this register.
- Drawer cash being sufficient.
- **`refundMethod` against the original payments, or even against a whitelist.**

**Refund proportion formula** (`:548-555`), per line:
- `isLast = |available − qty| < 1e-9`.
- `alreadyRefunded = Σ return_items.amount for the line, not deleted` (`_refundedOf`, `:130-133`; counts all registers' returns).
- `cumulative = isLast ? line.total : round(line.total × (returnedQty + qty) / line.qty)`.
- `amount = max(0, min(line.total − alreadyRefunded, cumulative − alreadyRefunded))`.

The sum over partial returns therefore equals `line.total` exactly. Because order discounts and rounding were already allocated into line totals, the refund is net of every discount.

Writes:
- `return_items(qty, amount)` and `sale_items.returned_qty += qty`.
- If `restock`: `StockService.move(+qty, type 'return', refType 'return', refId returnId, unitCost = sale_items.unit_cost)`. **WAC is not recalculated** (`move` only writes `stock_qty`). If `!restock`, there is no movement at all; no write-off document records the defective goods.
- `returns(number = nextNumber('return'), device_code, sale_id, shift_id, user_id, total, refund_method, reason, restock)`.
- `sales.refunded_total += total`; `status = 'returned'` if every line is fully returned, else `'partially_returned'` (`:624-630`).
- Customer (`:633-674`):
  - `refundMethod=='debt'`: `debt −= total`, ledger `debt_adjust` (−total). It can go **negative**, with no check.
  - `refundMethod=='bonus'`: `bonus += total`, ledger `bonus_adjust`.
  - **Bonus clawback** (`:658-667`):
    - Not fully returned: `claw = round(bonusEarned × refundTotal / sale.total)`.
    - Fully returned: `claw = bonusEarned − round(bonusEarned × refundedTotalBefore / sale.total)`.
    - Then `claw = min(claw, max(0, bonus))`. Bonuses already spent are never recovered (no negative balance).
  - `total_spent = max(0, total_spent − total)`. `visits` is unchanged.
- Audit **`sale.return`**, details `return #N total=… method=…; reason`.

Reversal coverage:

| Effect | Status | How |
|---|---|---|
| Stock | **IMPLEMENTED** | When restocked. |
| Money | **PARTIAL** | One refund method per return, not tied to the original payments. |
| Bonus | **PARTIAL** | Clawback clamped to the current balance. |
| Debt | **PARTIAL** | Reduced only if the user picks `debt`. A debt-paid sale can be refunded in cash. |
| Gift card | **MISSING** | Never restored on a return (`aggregates.dart:13`: "Returns never refund to a card"). |
| Cost/COGS | **PARTIAL** | Handled in reports (see section 11). `sales.cost_total` is not adjusted. |
| VAT | **MISSING** | Return rows carry no VAT. |

UI options (`lib/features/sales/sales_logic.dart:227-248`): cash, card or transfer, plus debt and bonus when the sale has a customer. The default is the method that paid the largest share.

### 3.5 `voidSale(saleId, userId, reason, shiftId)` (`:686-785`): IMPLEMENTED

Rules:

| Condition | Error |
|---|---|
| Empty reason | `errVoidReasonRequired` |
| `status != 'completed'` (any return blocks a void) | `errVoidOnlyWithoutReturns` |
| `sale.shiftId != null && sale.shiftId != shiftId` | `errSaleOtherShift` |

- A missing sale throws a `StateError` from `getSingle`, not a `BusinessException` (`:690`).
- If `sale.shiftId == null` (shifts off), a void is allowed at any later time.
- The passed shift is not checked to be open.

Effects:
- Per item: `StockService.move(+qty, type 'return', refType 'void', refId saleId)` with no `unitCost`, so the movement takes the *current* `costPrice`. Then `returned_qty = qty`.
- Customer (`:711-752`): `debt −= Σ debt payments`; `bonus += Σ bonus payments`; then `bonus = max(0, bonus − bonusEarned)`.
  - A `debt_adjust` ledger row is **always** inserted, even with amount 0.
  - A `bonus_adjust` row is inserted only if the balance changed.
  - The note is the hard-coded Russian `'Аннулирование чека №…'`.
  - `total_spent −= total`, `visits −= 1` (both clamped at 0).
- Gift cards (`:753-777`): balance restored `+= amount`, located by `gift_card_id` (fallback: code). If the card's own `gift_card_sales` document is voided, the balance stays 0 and the card stays `blocked`. A blocked or expired status is kept.
- `sales.status='voided'`, `void_reason`, `refunded_total = total`. Audit **`sale.void`**.
- No `returns` document is created. Cash goes back implicitly, because the shift report excludes voided sales.

---

## 4. StockService (`lib/domain/services/stock_service.dart`)

| Op | Lines | Behaviour |
|---|---|---|
| `move({id, productId, delta, type, refType, refId, userId, reason, unitCost, enforce})` | `:19-66` | (1) If `id` is given and a movement with that id exists, `errEffectDoneElsewhere` (code `effect_done`). (2) `trackStock=false`: return with no movement and no change. (3) `after = Qty.round(stock + delta)`. If `enforce && delta<0 && after<0 && !product.allowNegativeStock && setting allow_negative_stock != '1'`, `errInsufficientStock(name, qty)` (code `stock`). (4) Writes `products.stock_qty` and a `stock_movements` row (`qty`, `qty_after`, `unit_cost = unitCost ?? costPrice`, ref, user, reason). No audit. |
| `receive(productId, qty, unitCost, …)` | `:69-99` | `qty<=0` gives `errQtyMustBePositive`. **WAC**: `oldQty = max(0, stockQty)`; `newCost = (oldQty+qty)<=0 ? unitCost : round((costPrice×oldQty + unitCost×qty)/(oldQty+qty))`. Writes `products.cost_price`, then `move(+qty, 'receipt', refType default 'manual')`. For a `trackStock=false` product the cost changes but no movement is written. No audit (`ReceiptService` audits). |
| `writeOff({id, productId, qty, reason, …})` | `:105-130` | `qty<=0` gives `errQtyMustBePositive`. `move(−qty, 'writeoff', enforce: true)`. Audit **`stock.writeoff`** `'$qty; $reason'`. No write-off document or number, and no reason catalog. |
| `setStock({id, productId, newQty, reason, type='adjustment', …})` | `:133-161` | `delta = Qty.round(newQty − stock)`. A zero delta does nothing. `move(delta, type)` with no enforce. Audit **`stock.adjust`** `'old → new; reason'`. |
| `completeCount(countId, userId)` | `:165-204` | Count must be `draft`, else `errCountClosed`. Pre-check: any `effectId('inventory_count', item.id)` movement already present gives `errEffectDoneElsewhere`. For each counted line, `setStock(id: effectId(...), newQty: countedQty, type 'inventory', refType 'count', reason 'Инвентаризация №…')`. Then `inventory_counts.status='completed'`, `completed_at`, and audit **`inventory.complete`**. **It sets the absolute counted qty at completion time**: sales between the count and completion are overwritten. `expected_qty` is only a UI hint (`lib/features/inventory/inventory_logic.dart:404-408`). |

Movement types in the schema (`tables.dart:93-94`): sale, return, receipt, receipt_reversal, writeoff, adjustment, inventory, **transfer**. `transfer` is declared but no service writes it, and there is no location column.

---

## 5. ReceiptService: goods receipts «Приход №N» (`lib/domain/services/receipt_service.dart`)

### `post({lines, supplierId, orderId, supplierInvoice, note, userId, canEditPrices=true})` (`:63-217`)

Validation:

| Condition | Error |
|---|---|
| Empty lines | `errAddLine` |
| `unitCost<0` | `errPurchasePriceNegative` / `errLinePurchasePriceNegative` |
| `newPrice<=0` | `errRetailPricePositive` |
| Product missing / deleted | `errProductNotFound` / `errProductDeleted` |
| Qty problem (`_qtyError`, `:346-353`) | qty>0; integer for non-fractional units (`errQtyIntegerOnly`); `≤1e7` (`errQtyTooLarge`) |
| Duplicate `(productId, orderItemId)` | `errProductRepeated` |
| Supplier missing / deleted | `errSupplierNotFound` |
| Order missing / deleted | `errOrderNotFound` |
| Order of another supplier | `errOrderOtherSupplier` |
| Order status not `ordered`/`draft` | `errOrderClosed` |
| Order line mismatch | `errOrderLineNotFound` |
| `orderItemId` without an order | `errOrderLineWithoutOrder` |

Writes:
- `goods_receipts`: `number = nextNumber('receipt')`, `device_code`, `supplier_id`, `order_id`, `supplier_invoice`, `total = Σ round(qty×unitCost)`, `user_id`, `note`, status default `posted`.
- Per line: `StockService.receive` (WAC + movement `refType 'receipt'`, `refId` = doc id).
- Optional retail price change, only when the caller says `canEditPrices` (a trusted flag): `products.price` plus audit **`product.price`**.
- `goods_receipt_items(qty, unit_cost, old_price, new_price, order_item_id)`.
- Supplier debt: `SupplierLedgerService.post(kind 'receipt', +total, refType 'goods_receipt')`.
- Audit **`receipt.post`**.

Purchase-order received quantities are updated by the caller `PurchasingRepo.receiveOrderDoc` (`lib/features/purchasing/purchasing_logic.dart:791+`), not here.

No purchase VAT, landed costs/expenses, currency, batch/expiry/serial, or partial-payment terms.

### `reverse(receiptId, reason, userId)` («сторно») (`:221-343`)

Checks:

| Condition | Error |
|---|---|
| Empty reason | `errReversalReasonRequired` |
| Receipt missing | `errReceiptNotFound` |
| Not `posted` | `errReceiptAlreadyReversed` |
| Sync opening receipt (total 0) | `errReceiptOpeningNoReversal` |
| Supplier deleted | `errSupplierDeletedNoReversal` |

Per line:
- `move(id: effectId('receipt_reversal', item.id), −qty, 'receipt_reversal', unitCost, enforce: true)`. It fails if the goods were already sold and negative stock is off.
- **WAC reversal**: `value = costPrice×stock − unitCost×qty`; `rest = round(stock − qty)`; `newCost = rest>0 && value>0 ? round(value/rest) : costPrice`.
- Retail price reverts to `old_price` only if the current price still equals `new_price` (audit `product.price`).

Then:
- Purchase order: `received_qty −= qty` (min 0). A `received` order goes back to `ordered` if any line is now open.
- Supplier ledger `receipt_reversal` (−total, `id = effectId('receipt_reversal', receipt.id)`).
- Status `reversed`, `reversed_at`, `reversed_by`, `reverse_reason`. Audit **`receipt.reverse`**.

There is no partial reversal and no "return to supplier" document (the only option is reversing the whole receipt).

---

## 6. SupplierLedgerService (`lib/domain/services/supplier_service.dart`)

Ledger kinds: `opening, receipt, receipt_reversal, payment, payment_cancel, adjustment`. Sign: positive means the store owes more.

| Op | Lines | Rules / writes |
|---|---|---|
| `post({id, supplierId, kind, amount, …})` | `:36-80` | Supplier missing gives `errSupplierNotFound`. Deleted supplier (unless kind `opening`) gives `errSupplierDeleted`. Existing `id` gives `errEffectDoneElsewhere`. `after = balance + amount`. Writes `supplier_ledger(balance_after)` and `suppliers.balance`. Invariant: `balance = Σ ledger.amount`. |
| `pay({supplierId, amount, method, shiftId, userId, orderId, note, allowOverpay})` | `:86-161` | `amount<=0` gives `errPaymentMustBePositive`. Method not in `{cash, card, transfer}` gives `errUnknownPaymentMethod`. Cash without shift gives `errOpenShiftForCashPayout` (code `shift`). Supplier missing gives `errSupplierNotFound`. `amount > balance && !allowOverpay` gives `errOverpaySupplier` (code `overpay`; with the flag it becomes a prepayment / negative balance). Order checks: other supplier `errOrderOtherSupplier`, cancelled `errOrderCancelled`. Cash shift not open gives `errShiftClosedOpenShift`. It does **not** check drawer cash or that the shift is this register's. Writes `supplier_payments` (`shift_id` only for cash), ledger `payment` (−amount), `purchase_orders.paid += amount`, and audit **`supplier.payment`**. |
| `cancelPayment(paymentId, reason, userId)` | `:170-226` | Empty reason gives `errCancelReasonRequired`. Missing gives `errPaymentNotFound`; already cancelled gives `errPaymentAlreadyCancelled`. Cash: the shift must be open (`errPaymentShiftClosed`) and be this register's (`errPaymentOtherRegisterShift`). Sets `cancelled_at`, `cancel_reason`, ledger `payment_cancel` (+amount, `id = effectId('payment_cancel', p.id)`), `order.paid −= amount`, audit **`supplier.payment_cancel`**. The `Perm.cashInOut` check is UI-only (`PROJECT_STATUS.md:71`). |
| `adjust(supplierId, amount, reason, userId)` | `:230-253` | `amount==0` gives `errAdjustmentZero`; empty reason gives `errAdjustmentReasonRequired`. Ledger `adjustment`, audit **`supplier.adjust`**. The `Perm.manageSettings` gate is UI-only (comment `:228-229`). |

No AP aging, due dates or payment terms per receipt; no payment allocation to specific receipts; no supplier currency.

---

## 7. ShiftService (`lib/domain/services/shift_service.dart`)

| Op | Lines | Behaviour |
|---|---|---|
| `currentShift({registerId})` | `:102-106` | Delegates to `currentShiftQuery` (this device code / own shifts). |
| `open({userId, openingCash, registerId})` | `:108-130` | `openingCash<0` gives `errAmountNegative`. An existing current shift gives `errShiftAlreadyOpen(No)`. Inserts `shifts(number = nextNumber('shift'), device_code, register_id, opened_by, opened_at, opening_cash)`. Audit **`shift.open`** `opening=…`. |
| `cashMovement({shiftId, kind, amount, userId, reason, expenseCategory})` | `:132-165` | `amount<=0` gives `errAmountMustBePositive`. Kind not in `pay_in, pay_out, expense, collection` gives `errUnknownOperation`. Shift not open gives `errShiftClosed`. Any kind other than `pay_in` with `amount > report.expectedCash` gives `errNotEnoughCash`. Writes `cash_movements`. Audit **`cash.<kind>`**. `expense_category` is free text. |
| `report(shiftId)` | `:167-257` | Builds the X/Z figures (below). |
| `close({shiftId, userId, countedCash, note})` | `:259-283` | `countedCash<0` gives `errAmountNegative`. Not open gives `errShiftAlreadyClosed`. Stores `status='closed'`, `closed_by`, `closed_at`, `expected_cash`, `counted_cash`, `note`. Audit **`shift.close`** `expected=…; counted=…`. It does not post the over/short difference anywhere, does not restrict who closes, does not enforce a blind count, and has no Z number or fiscal link. |

**X/Z report** (`report`):
- `valid sales` = sales with this `shift_id` and status not `voided` or `held`.
- `byMethod` = Σ `sale_payments` by method of valid sales.
- `refundsByMethod` = Σ `returns.total` by `refund_method` for returns with this `shift_id`.
- `returnedCost = Σ return_items.qty × sale_items.unit_cost` over those returns. **The `restock` flag is ignored here** (`:186-191`), but the reports respect it (section 11).
- `payIn` = Σ `pay_in`. `payOut` = Σ `pay_out + expense + collection`.
- `debtCollectedCash/NonCash` = −Σ `customer_ledger.amount` with kind `debt_payment` and `shift_id`, split by `payment_method` (null counts as cash).
- `supplierCashPaid` = Σ cash `supplier_payments` in the shift, not cancelled and not deleted.
- Gift: `giftSalesByMethod` covers `gift_card_sales` created in the shift (including ones voided later). `giftRefundsByMethod` covers gift sales voided in this shift (`void_shift_id`).

**Expected cash** (`:78-86`, D-010):

```
expectedCash = openingCash + cashSales − cashRefunds + payIn − payOut
             + debtCollectedCash − supplierCashPaid
             + (giftSales.cash − giftRefunds.cash)
```

- `difference = countedCash − expectedCash` (`:88-89`).
- `grossProfit = (salesTotal − costTotal) − (returnsTotal − returnedCost)` (`:76`).
- `netRevenue = salesTotal − returnsTotal`.

`salesTotal` includes the bonus-, debt- and gift-card-paid parts of receipts, and excludes gift-card sales (advances).

---

## 8. CustomerService (`lib/domain/services/customer_service.dart`)

| Op | Lines | Behaviour |
|---|---|---|
| `payDebt({customerId, amount, method, userId, shiftId, note})` | `:12-50` | `amount<=0` gives `errAmountMustBePositive`. Customer looked up with `getSingle` (a `StateError` if missing). `debtBalance<=0` gives `errNoDebt`. `amount > debtBalance` gives `errAmountExceedsDebt` (no prepayment). Cash with `shiftId==null` gives `errOpenShiftForCash`; the shift is **not** checked to be open. **`method` is not validated.** Writes ledger `debt_payment` (−amount, `shift_id`, `payment_method`, note, no `ref_type`), `customers.debt_balance`. Audit **`debt.payment`**. Payments are not allocated to specific debt sales; overdue is computed FIFO in the UI (`lib/features/customers/customer_logic.dart:101-124`). |
| `adjustBonus({customerId, delta, userId, reason})` | `:53-81` | `delta==0` does nothing. `after<0` gives `errBonusNegative`. Ledger `bonus_adjust`, audit **`bonus.adjust`**. Reason may be empty, and no permission is checked. |

There is **no** debt adjustment or write-off API, no customer credit/prepayment API (negative debt only arises from a `debt` refund), and no interest/penalties.

---

## 9. GiftCardService: certificates as advances (D-023) (`lib/domain/services/gift_card_service.dart`)

- `validateCode` (`:166-174`) normalizes the code, which must be 6..32 characters of `[A-Z0-9]`. Errors: `errGiftCodeTooShort`, `errGiftCodeTooLong`, `errGiftCodeChars`.
- `giftSaleMethods = cash, card, transfer` (`:15`).

### `sell(GiftCardSaleRequest)` (`:177-275`)

Validations:

| Condition | Error |
|---|---|
| `amount<=0` | `errFaceValuePositive` |
| `expiresAt < now` | `errExpiryPassed` |
| No shift | `errOpenShiftToSellGift` (always required, regardless of `require_shift`) |
| No payments | `errChoosePaymentMethod` |
| Bad payment method | `errGiftPaymentMethods` |
| Payment amount ≤ 0 | `errPaymentMustBePositive` |
| `Σ payments != amount` | `errGiftPaymentsMismatch` |
| `cashTendered` given without a cash part | `errCashNotInPayment` |
| `cashTendered` < cash part | `errCashTenderedLess` |
| Shift not open | `errOpenShiftToSellGift` |
| Code exists (including deleted cards) | `errGiftCodeExists` |
| Customer missing / deleted | `commonCustomerNotFound` |

`change = cashTendered − cashPart`.

Writes:
- `gift_cards(code, initial_amount = balance = amount, expires_at, customer_id, sold_sale_id)`.
- `gift_card_sales(number = nextNumber('gift_sale'), device_code, gift_card_id, amount, shift_id, register_id = r.registerId ?? shift.registerId, cashier_id, customer_id, change_due, note)`.
- `gift_card_sale_payments`.
- Audit **`gift_card.sell`**.
- Nothing touches `sales` or `cash_movements`.

### `voidBlockReason` (`:279-287`) and `_isUsed` (`:289-298`)

A card counts as used if `balance != initial_amount`, or status is `used`, or *any* `sale_payments` row with method `gift_card` references it. That includes payments of sales that were later voided, which is conservative.

### `voidSale(giftSaleId, reason, userId, shiftId)` (`:302-350`)

| Condition | Error |
|---|---|
| Empty reason | `errVoidReasonRequired` |
| No shift | `errOpenShiftToVoid` |
| Shift not open | `errOpenShiftToVoid` |
| Document missing | `errDocumentNotFound` |
| Not `completed` | `errGiftSaleNumberVoided` |
| Card used | `errGiftUsedCannotVoid` |

Writes: sale `voided` (`voided_at`, `voided_by`, `void_shift_id`, `void_reason`); card `status='blocked'`, `balance=0`; audit **`gift_card.void_sale`** with the refund by original methods.

There is no drawer-cash check, and the void shift is not checked to be this register's.

### Gift card liability: PARTIAL

- There is no ledger table; `gift_cards.balance` is a cache.
- Derived balance (`aggregates.dart:13`, `:417-446`): voided gift sale gives 0; otherwise `initial_amount − Σ sale_payments(gift_card, this card, sale not voided)`.
- The "outstanding" figure is computed in the UI only: Σ `balance` of cards whose effective status is `active` (`lib/features/marketing/gift_cards_tab.dart:126-127`).
- Expired cards silently drop out of the liability, with no breakage/revenue entry. Status `expired` is never written; it is derived for display (`lib/features/marketing/marketing_repo.dart:50-62`) and enforced at redemption.
- Revenue is recognized at redemption: the receipt's `sales.total` includes the gift-card portion.
- Free (promotional) gift-card issue is disabled (`PROJECT_STATUS.md:73`).

---

## 10. Auth, PIN, RBAC

### PinHasher (`lib/core/security/pin.dart`)

- **Salt**: 16 bytes from `Random.secure()`, base64url (`:16-19`).
- **Hash** (`:21-28`): `d = sha256(utf8('$salt:$pin'))`, then 20,000 iterations of `d = sha256(d.bytes ‖ bytes)`, hex output.
- **Verify**: constant-time comparison (`:30-38`).
- **Validation** (`:40-47`):
  - Must be 4–8 digits (`corePinFormat`).
  - Refused as too simple (`corePinTooSimple`) when all digits are the same (`1111`), or when the PIN is a substring of `0123456789` or `9876543210` (`1234`, `4321`, `345678`).
- **PINs identify the user, not user + PIN.** Uniqueness and login hash the candidate PIN against *every* active user (O(N × 20k SHA-256) per login). That is a scaling issue for large staff lists per DB.

### AuthService (`lib/domain/services/auth_service.dart`)

`maxAttempts = 5`, `lockMinutes = 5` (`:13-14`).

| Op | Lines | Behaviour |
|---|---|---|
| `createUser` | `:21-60` | Validates the PIN and name (`commonEnterName`). A PIN used by an active user gives `errPinInUse`. Owner/admin get `maxDiscountPercent=100`, but `StaffRepo.create` then overwrites it with the form value (`lib/features/staff/staff_logic.dart:104-110`). Audit **`user.create`**. |
| `changePin` | `:62-81` | Validates; unique among other active users. Resets `failed_pin_attempts=0`, `locked_until=null`. Audit **`user.pin_change`**. Runs outside an explicit transaction (the caller wraps it). |
| `loginWithPin(pin)` | `:90-131` | (1) Global throttle: ≥ **10** `auth.fail` audit rows in the last 5 minutes gives `errTooManyAttempts` (code `throttle`). (2) More than one active user matches: audit **`auth.pin_conflict`**, then `errPinAmbiguous` (code `pin_conflict`). (3) Exactly one: if `locked_until > now`, `errAccountLockedTryLater`; else write `last_login_at` and reset counters, audit **`auth.login`**. (4) No match: audit **`auth.fail`**, re-check the throttle, then `errWrongPin` (code `bad_pin`). |
| `verifyApprover(pin)` (D-018) | `:136-159` | Manager approval **without logging in**. Throttle: ≥ **5** `auth.approve_fail` in 5 minutes gives `errTooManyAttempts`. Returns the **first** active user whose PIN matches; unlike login it does not detect ambiguous PINs. `locked_until > now` gives `errAccountLocked`. No match: audit **`auth.approve_fail`**, then `errWrongPin`. It checks no role or permission; the UI's `approvalError` does that (`pos_dialogs.dart:355-369`: approver must have `Perm.applyDiscount`, must not be the cashier, must have a higher limit, and the percent must fit their limit). The UI writes audit **`discount.approve`** (`lib/features/pos/pos_actions.dart:191`); the service writes **`discount.override`**. |
| `isThrottled()` | `:161-168` | Same check as the login throttle. |

Lockout reality:
- **Per-user lockout is never activated.** Nothing ever increments `failed_pin_attempts` or sets `locked_until` (repo-wide grep: only resets, at `:77-78` and `:113-116`).
- The throttle is per device (local `audit_log`, which is not synced). A burst of wrong PINs blocks *all* users on that register for 5 minutes.
- There is no session timeout or auto-lock in the services. `Session` is an in-memory `Notifier` (`providers.dart:154-169`).

### Role and Perm catalog (`lib/core/permissions.dart`)

- `Role` (`:4-25`): `owner, admin, manager, cashier, storekeeper`. `Role.parse` falls back to **cashier** for unknown strings (`:23-24`). Roles are a fixed enum: **custom roles are MISSING**, and there is no per-user permission override.
- `Perm` (`:27-49`), 21 values: `sell, applyDiscount, voidSale, refund, openCloseShift, cashInOut, viewProducts, editProducts, editPrices, viewCost, stockOps, purchasing, viewCustomers, editCustomers, manageDebts, managePromotions, viewReports, viewAllShifts, manageStaff, manageSettings, viewAudit`.

Mapping (`:51-89`):

| Perm | owner | admin | manager | cashier | storekeeper |
|---|---|---|---|---|---|
| sell | ✔ | ✔ | ✔ | ✔ | |
| applyDiscount | ✔ | ✔ | ✔ | | |
| voidSale | ✔ | ✔ | ✔ | | |
| refund | ✔ | ✔ | ✔ | | |
| openCloseShift | ✔ | ✔ | ✔ | ✔ | |
| cashInOut | ✔ | ✔ | ✔ | ✔ | |
| viewProducts | ✔ | ✔ | ✔ | ✔ | ✔ |
| editProducts | ✔ | ✔ | ✔ | | ✔ |
| editPrices | ✔ | ✔ | ✔ | | |
| viewCost | ✔ | ✔ | ✔ | | ✔ |
| stockOps | ✔ | ✔ | ✔ | | ✔ |
| purchasing | ✔ | ✔ | ✔ | | ✔ |
| viewCustomers | ✔ | ✔ | ✔ | ✔ | |
| editCustomers | ✔ | ✔ | ✔ | ✔ | |
| manageDebts | ✔ | ✔ | ✔ | | |
| managePromotions | ✔ | ✔ | ✔ | | |
| viewReports | ✔ | ✔ | ✔ | | |
| viewAllShifts | ✔ | ✔ | ✔ | | |
| manageStaff | ✔ | ✔ | | | |
| manageSettings | ✔ | ✔ | | | |
| viewAudit | ✔ | ✔ | | | |

Totals: owner 21, admin 21, manager 18, cashier 6, storekeeper 5.

Other access rules:
- **Owner vs admin** differ only in UI staff rules: only an owner may assign or edit the owner role, and the last active owner cannot be demoted (`lib/features/staff/staff_logic.dart:19-34`).
- **Enforcement points (UI-only)**:
  - Nav and routes (`nav.dart:24-36`; `router.dart:55` redirects).
  - `sale_detail.dart:68-69` hides the refund and void buttons.
  - Debt payments are accepted by users with `manageDebts || sell`, so a cashier can (`customer_detail.dart:92`).
  - `CustomerRepo` takes `canEditDiscount` / `canEditDebtLimit` flags.
  - Supplier cash buttons require `cashInOut`.
- There is no approval flow for refunds or voids: a cashier must switch user to a manager.

---

## 11. Profit / COGS (how it is actually computed)

- **COGS at sale** = `sale_items.unit_cost × qty`, where `unit_cost = products.cost_price` at the moment of sale. That is the moving weighted average; FIFO and batch costing are **MISSING**. `sales.cost_total = Σ round(costPrice × qty)` (`sale_service.dart:358-359`).
- **Reports** (`lib/features/reports/data/report_queries.dart:13-14, 63-66, 75-89, 128-136, 216-224`):
  - `net = Σ sales.total(valid) − Σ returns.total` (returns counted by return date, cash basis).
  - `netCost = Σ sales.cost_total − Σ_{restocked returns} ri.qty × si.unit_cost`.
  - `profit = net − netCost`. A non-restocked return is a full loss.
  - Voided and held sales are excluded entirely.
- **Shift report**: gross profit uses `returnedCost` without the restock filter, so it **differs** from the reports when non-restocked returns exist (`shift_service.dart:186-191`).
- **Not in profit**: expenses (`cash_movements.kind='expense'` never reach the reports), seller commission (computed separately as `Money.percent(netRevenue, commissionPercent)`, `staff_logic.dart:439`), bonus cost, gift-card breakage, write-off/inventory losses (stock movements are not costed in P&L), and supplier price differences.
- **Bonus redemption counts as revenue** (it is a payment method, not a discount). Bonus accrual is not booked as a liability or expense. "Bonus liability" is only a UI sum of `customers.bonus_balance` (`customers_screen.dart:190`).
- **WAC edge cases**:
  - Negative stock is treated as 0 when averaging, so `newCost = unitCost`, and COGS for units sold into negative stock is never trued up.
  - Return and void restocks do not re-average.
  - In sync, `cost_price` is last-writer-wins (`aggregates.dart:21-22`).

---

## 12. Table read/write matrix per operation

| Operation | Reads | Writes | Audit |
|---|---|---|---|
| `SaleService.checkout` | settings, shifts, products, promotions, customers, users (limits), gift_cards | sales, sale_items, stock_movements (+products.stock_qty), sale_payments, gift_cards, customer_ledger, customers, counters | `sale.discount`, `discount.override` |
| `SaleService.returnItems` | sales, settings, sale_items, return_items (refunded sum), sale_payments (unused), customers | return_items, sale_items.returned_qty, stock_movements(+products), returns, sales.refunded_total/status, customer_ledger, customers, counters | `sale.return` |
| `SaleService.voidSale` | sales, sale_items, sale_payments, customers, gift_cards, gift_card_sales | stock_movements(+products), sale_items.returned_qty, customer_ledger, customers, gift_cards, sales | `sale.void` |
| `StockService.move` | stock_movements (effect check), products, settings | products.stock_qty, stock_movements | (none) |
| `StockService.receive` | products | products.cost_price, then move | (none) |
| `StockService.writeOff` / `setStock` | products | move | `stock.writeoff` / `stock.adjust` |
| `StockService.completeCount` | inventory_counts, inventory_count_items, stock_movements | via setStock, inventory_counts | `inventory.complete` (+`stock.adjust` per line) |
| `ReceiptService.post` | products, suppliers, purchase_orders, purchase_order_items | goods_receipts, goods_receipt_items, products (cost, price), stock_movements, supplier_ledger, suppliers, counters | `receipt.post`, `product.price` |
| `ReceiptService.reverse` | goods_receipts, suppliers, goods_receipt_items, products, purchase_orders/items | stock_movements, products, purchase_order_items, purchase_orders, supplier_ledger, suppliers, goods_receipts | `receipt.reverse`, `product.price` |
| `SupplierLedgerService.post` / `pay` / `cancelPayment` / `adjust` | suppliers, supplier_ledger, purchase_orders, shifts, settings | supplier_ledger, suppliers, supplier_payments, purchase_orders.paid | `supplier.payment`, `supplier.payment_cancel`, `supplier.adjust` |
| `ShiftService.open` / `cashMovement` / `close` | shifts (+ all report sources) | shifts, cash_movements, counters | `shift.open`, `cash.<kind>`, `shift.close` |
| `ShiftService.report` | shifts, sales, sale_payments, returns, return_items, sale_items, cash_movements, customer_ledger, supplier_payments, gift_card_sales, gift_card_sale_payments | (none) | (none) |
| `CustomerService.payDebt` / `adjustBonus` | customers | customer_ledger, customers | `debt.payment` / `bonus.adjust` |
| `GiftCardService.sell` | shifts, gift_cards, customers | gift_cards, gift_card_sales, gift_card_sale_payments, counters | `gift_card.sell` |
| `GiftCardService.voidSale` | shifts, gift_card_sales, gift_cards, sale_payments | gift_card_sales, gift_cards | `gift_card.void_sale` |
| `AuthService.*` | users, audit_log | users | `user.create`, `user.pin_change`, `auth.login`, `auth.fail`, `auth.pin_conflict`, `auth.approve_fail` |

---

## 13. Weaknesses and gaps for an enterprise multi-branch ERP

### A. Correctness / control gaps in current code (confirmed by reading the code)

1. **Refunds are not tied to the original tender.**
   - `paidBy` is computed but unused (`sale_service.dart:584-588`), and `refundMethod` is not even whitelisted.
   - A sale paid on debt, bonus or gift card can be refunded in cash, card or transfer. Debt stays open, gift-card liability turns into cash, and bonuses turn into money.
   - Only one refund method per return; split refunds are MISSING.
   - Severity: high (fraud vector).
2. **Gift card balance is never restored by a return.** Only `voidSale` restores it.
3. **A `debt` refund can drive `debt_balance` negative** with no check, creating an unmanaged customer credit. `payDebt` then refuses when `debtBalance<=0`.
4. **Cash-out operations are not consistently checked against the drawer.**

   | Operation | Checks drawer cash? | Checks shift open? |
   |---|---|---|
   | `cashMovement` | Yes | Yes |
   | Return cash refund | No | No (only `shiftId != null`) |
   | `payDebt` | n/a | No |
   | Gift void refund | No | Yes |
   | Supplier cash payment | No | Yes |
   | Void (sale) | n/a | No |

5. **Bonus clawback is clamped** to the current balance (`:662`). Spent bonuses are lost on return or void; there is no negative bonus or debt conversion.
6. **Restocking returns and voids do not re-average cost.** Void movements use the current `costPrice`, not the sale's `unit_cost` (`:700-707`).
7. **The shift's gross profit ignores the restock flag**, unlike the reports (section 11).
8. **Manager approval is trusted by id in the service** (`:263-271`). The approver's role/perm/active state and PIN are verified only in the UI. Any caller can pass any user id with a high `maxDiscountPercent` (including inactive, deleted or storekeeper users).
9. **`verifyApprover` returns the first PIN match** and does not handle ambiguous PINs (`auth_service.dart:149-155`), while login refuses them.
10. **Per-user PIN lockout is dead code.** The global device throttle (10 failures in 5 minutes) blocks all users and is not synced.
11. **The debt-limit default is unlimited credit.** `debtLimit=0` and `debt_requires_limit` unset means no limit, contradicting `tables.dart:121` ("0 = no credit").
12. **Missing service-side validation in checkout**: price override vs catalog price and `editPrices`; `isActive`; integer qty for `pcs`; customer `deletedAt`; existence of cashier and register; shift belonging to this register; the duplicate gift card map collision (`:338-352`).
13. **Missing service-side validation elsewhere**:
    - `payDebt` method is not validated.
    - `adjustBonus` reason may be empty.
    - `voidSale` and `payDebt` throw `StateError` instead of `BusinessException` on missing rows.
    - `voidSale` always writes a zero-amount `debt_adjust` ledger row.
14. **Permissions are enforced in zero services.** Everything depends on UI gating; a future API, sync handler or admin panel would bypass RBAC entirely.
15. **Idempotency is missing for checkout, return, void, payDebt, gift sell and gift void.** `effectId` covers only receipt reversal, inventory count, supplier payment cancel and warranty replacement.
    - Double-submit protection is only the UI `_busy` flag.
    - Offline returns on two registers can over-return the same line, and a return against a sale voided elsewhere double-counts (`PROJECT_STATUS.md:82`).
    - `customers.total_spent`/`visits`, `cost_price` and order status are LWW and can lose increments (`aggregates.dart:21-27`).
16. **Inventory count overwrites the absolute qty at completion.** Movements between the count snapshot and completion are lost.
17. **Gift card**: no ledger; `expired` is never persisted; no breakage accounting; `_isUsed` counts redemptions of voided sales.
18. **Pricing edge cases**:
    - A promo code with value ≤ 100 is a *percent* (`pricing.dart:201`). A fixed 100-minor-unit code (1.00 TJS, or 100 UZS) would become 100% off; this is blocked only by the UI (`promotion_logic.dart:189`).
    - A valid promo code can silently grant nothing when an automatic order promotion is larger.
    - Promo codes have no usage limits or tracking.
    - The manual discount limit is measured against the gross subtotal, not the net after automatic discounts.
    - Cash rounding is stored inside `discount_total` (not a separate field) and triggers the `sale.discount` audit.
    - Qty is not rounded before pricing.
    - `return_days` uses 24-hour periods, not calendar days.
19. **VAT**: only `sales.vat_total` plus `sale_items.vat_percent` are stored. There is no per-line VAT amount, VAT on returns, VAT report, or input VAT on purchases. Fiscalization is MISSING (D-014).
20. **Audit**: local only, not synced; free-text `details` (mostly Russian), no structured before/after, no device or register code column. Several stored texts are hard-coded Russian (`'Аннулирование чека №'`, `'Инвентаризация №'`, `'Приход №'`, `'Сторно прихода №'`).
21. **PIN scheme does not scale**: login and uniqueness checks hash the PIN against every active user (20k SHA-256 each). There is also no password/2FA for owner or admin, and no session timeout.

### B. Capabilities MISSING or PARTIAL for "DREAM DEV Universal POS & ERP"

| Capability | Status | Evidence |
|---|---|---|
| Multi-tenant (enterprise → org → branch → warehouse/register) | **MISSING** | No tenant/branch/warehouse columns. `registers` has only `name, isActive` (`tables.dart:59-62`). Settings are a global key/value table per DB. A sync "store" is the only tenancy (Firestore `stores/{store}`). |
| Multi-warehouse stock, transfers | **MISSING** | Single `products.stock_qty`. Movement type `transfer` is declared but unused. |
| Custom roles / per-user permissions | **MISSING** | Fixed `Role` enum plus a const map. |
| Service-layer authorization | **MISSING** | (A.14) |
| Multi-currency, FX, finance accounts (cash desks/bank accounts) | **MISSING** | One `CurrencyConfig`. Payment methods are a fixed list. No accounts or chart of accounts. Cash is tracked only per shift. |
| Credit sales | **PARTIAL** | Open-ended debt with a limit, one optional `due_date` per `debt_sale` row, FIFO aging in the UI. |
| Installments / payment schedules / down payment / interest / penalties | **MISSING** | (none) |
| Exchanges (обмен) | **MISSING** | Return + new sale manually. No linkage. Refund method is free choice. |
| Layaway / held sales in DB | **MISSING** | Parked carts in SharedPreferences (`lib/features/pos/parked_carts.dart:67`). Status `held` is never written. |
| Serial/IMEI tracking | **MISSING** | Only `warranty_claims.serial_number`. |
| Batches / expiry (pharmacy, grocery) | **MISSING** | (none) |
| Weighted goods | **PARTIAL** | REAL qty with 3 decimals and fractional units kg/l/m, plus a `qty*code` scan multiplier. No scale barcodes or scale integration. |
| Price lists / wholesale | **PARTIAL** | `products.wholesale_price` column exists but no service uses it. |
| Promotions | **IMPLEMENTED (basic)** | No segments, limits, stacking rules, schedules by weekday/hour, or bundles. |
| Loyalty | **IMPLEMENTED (basic)** | Single earn %, max redeem %. No tiers or expiry. |
| Gift cards as liability | **PARTIAL** | Document + advance model done. No ledger or breakage. |
| Supplier AP | **IMPLEMENTED (ledger)** | No aging, terms or allocation. Returns to supplier are only possible as a full receipt reversal. |
| COGS method | **PARTIAL** | Moving average only. |
| Expenses / P&L | **MISSING** | Expenses are cash movements only, not in reports. |
| Subscriptions / tariffs / limits, Super Admin | **MISSING** | (none) (roadmap item 4 in `PROJECT_STATUS.md:95`) |
| Hardware (ESC/POS, drawer, scales), fiscalization, acquiring | **MISSING** | `PROJECT_STATUS.md:65, 93-94`; D-014 |
| Idempotent commands for server/API era | **PARTIAL** | effectId pattern exists for 4 effects only. |

### C. What is solid and reusable

- Every business write is one transaction, with ledger plus cache, and the cache equals the ledger sum. Sync recomputes caches (`aggregates.dart:7-19`).
- The pricing engine is pure, its allocation is deterministic, and partial-return refunds are exact.
- Numbered documents carry a register code (`docNo`). Documents are reversed, not deleted: receipt reversal, gift-sale void, supplier payment cancel.
- Gift cards follow advance-not-revenue accounting (D-023), and expected-cash reconciliation includes debt, supplier and gift flows.
- The `effectId` (UUID v5) pattern is a good basis for idempotent commands in the new platform.
