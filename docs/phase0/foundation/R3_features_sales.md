# R3 — Front-of-house features: POS, Sales/Returns, Shifts, Customers, Marketing, Warranty

Input report for DREAM DEV "Phase Zero". Scope: `lib/features/pos/`, `sales/`, `shifts/`, `customers/`, `marketing/`, `warranty/` (all files read), plus the domain services they call (`lib/domain/services/sale_service.dart`, `shift_service.dart`, `customer_service.dart`, `gift_card_service.dart`, `stock_service.dart`, `lib/domain/pricing.dart`), RBAC (`lib/core/permissions.dart`), routing (`lib/app/router.dart`, `lib/app/nav.dart`, `lib/app/shell.dart`), pickers (`lib/core/widgets/pickers.dart`) and receipt printing (`lib/core/printing/receipt.dart`).

All paths below are relative to the repo root `C:/project/dreampos/.claude/worktrees/dream-dev-phase-zero-125e21`. Line refs are `file:line` (start line of the construct). Nothing in the repo was modified.

Legend: **IMPLEMENTED** = works end to end in code; **PARTIAL** = exists with material limits; **MISSING** = no code path. "UI-only" = rule enforced in the widget but not in the domain service.

---

## 0. Top findings (read this first)

1. **One-store, one-currency, single-register-per-device POS.** Money is `int` minor units of one store currency (D-004); no multi-currency tender anywhere in these modules. One open shift per device code (`lib/core/db/database.dart:455` `currentShiftQuery`), shared by every user who logs in on that device.
2. **Core till is solid and keyboard-first**: scanner queue, `N*code` multiplier, live re-quote, best-of auto discounts + manual discounts with manager-PIN approval, split payment (cash/card/transfer/bonus/debt/gift card), cash rounding, quick-tender chips, parked carts, scan-ahead on the success dialog.
3. **Fastest cash sale (desktop + scanner, exact cash, no print): 3 scans + 2 keystrokes** (`F12`, `Enter`); the next scan closes the success dialog automatically. With change: +1 click on a quick-tender chip. Printing always goes through `Printing.layoutPdf` (OS print flow) — there is no direct ESC/POS print, no cash-drawer kick (0 uses of `directPrintPdf` in `lib/`).
4. **Hold/recall is local-only**: parked carts live in `SharedPreferences` key `pos.parked_carts.v1` (`lib/features/pos/parked_carts.dart:69`), not in SQLite → not synced to other registers, not in DB backups, not reportable. The `sales.status = 'held'` value is filtered everywhere but never written.
5. **No exchange flow, no return-without-receipt, no return from the POS screen.** Returns start only from `/sales` → receipt detail → «Возврат». The **cashier role has neither `Perm.refund` nor `Perm.voidSale`** (`lib/core/permissions.dart:74`) and there is no PIN override for returns (only for discounts) → a manager must log in (Ctrl+L) for every return/void.
6. **Return refund method is not validated against how the sale was paid** (`sale_service.dart:583` builds `paidBy` and never uses it): a card-paid sale can be refunded in cash. Gift-card-paid amounts cannot be refunded back to the card on a return (only `voidSale` restores gift card balances).
7. **Discount-limit bypass via customer personal discount**: cashiers have `Perm.editCustomers`, and the customer editor gates the personal-discount field with `editCustomers` (`customer_editor.dart:190`, `customer_repo.dart:165` via `canEditDiscount: session.can(Perm.editCustomers)`). The engine treats the customer % as an *automatic* discount (`pricing.dart:145`), which is excluded from the `maxDiscountPercent` check (`sale_service.dart:255-282`). A cashier can therefore create a customer with up to 100 % discount and attach it.
8. **No serial/IMEI capture at sale, no batches/expiry, no variants, no weighted barcodes, no scale.** `sale_items` has no serial column; the only serial/IMEI field is free text on a warranty claim (`claim_form.dart:218`). Weighted goods = unit `kg|l|m` + manual weight dialog or `0,5*code` (`cart_controller.dart:395`).
9. **No installment sales**: credit = payment method `debt` with a single due date (chips 7/14/30 days + calendar, default hard-coded 14 days at `payment_dialog.dart:112`), per-customer `debtLimit`, overdue computed FIFO (`customer_logic.dart:102`).
10. **Several UI/UX defects found** (section 6), e.g. `Esc` does not close the payment dialog although its tooltip says «Закрыть (Esc)» (dialog opened with `barrierDismissible: false`, `pos_actions.dart:464`; Flutter's `_DismissModalAction.isEnabled` returns `route.barrierDismissible`); POS "open shift" dialog ignores the opening-cash suggestion; line deletion is not audited; `debt_requires_limit` is not reflected in the payment dialog.

---

## 1. Screen-by-screen inventory

### 1.1 Route map and gating (`lib/app/nav.dart:200`, `lib/app/router.dart:146`)

| Route | Screen class | Nav permission (router redirect) | Landing |
|---|---|---|---|
| `/pos` | `PosScreen` (`pos/pos_screen.dart:29`) | `Perm.sell` | home for any role with `sell` (`router.dart:120`) |
| `/sales` | `SalesScreen` (`sales/sales_screen.dart:23`) | `Perm.sell` | deep link `?receipt=<no>` |
| `/shifts` | `ShiftsScreen` → `ShiftsView` (`shifts/shifts_screen.dart:9`, `shifts_view.dart:13`) | `Perm.openCloseShift` | |
| `/customers` | `CustomersScreen` (`customers/customers_screen.dart:18`) | `Perm.viewCustomers` | |
| `/marketing` | `MarketingScreen` (`marketing/marketing_screen.dart:12`) | `Perm.managePromotions` | |
| `/warranty` | `WarrantyScreen` (`warranty/warranty_screen.dart:19`) | `Perm.sell` | deep link `?receipt=<no>` opens "new claim" |

Roles (`permissions.dart:51`): `owner`, `admin` = all perms; `manager` = all except `manageStaff`, `manageSettings`, `viewAudit`; `cashier` = `sell, openCloseShift, cashInOut, viewProducts, viewCustomers, editCustomers`; `storekeeper` = products/stock/purchasing. Roles are a fixed enum — **no custom roles** (relevant to Phase Zero requirement).

Global shortcuts (`lib/app/shell.dart:39`): `Ctrl+L` lock/switch user, `F1` → `/pos`, `F2` → `/sales` (inside POS, `F2` is captured by the POS screen first and focuses the search field).

Top bar (`shell.dart:225-330`): shift chip (taps to `/shifts`; «Смена закрыта» warning chip when none), `_SyncIndicator` cloud icon with pending-changes badge (only when sync is configured), clock, notifications bell with unread badge, profile menu (lock).

---

### 1.2 POS — `PosScreen` (`pos/pos_screen.dart`)

**Layout** (`pos_screen.dart:252-313`)
- Wide (content ≥ 900 px, `_kSideCartMinWidth`, line 27): product area left + `CartPanel` right, cart width 460 / 420 / 380 px by breakpoint (lines 295-299).
- Narrow (< 900 px): product area + `_CartBottomBar` (cart icon with line-count badge, total, «Чек» button) → opens `_CartPage` full-screen route (lines 407-554).
- Shift banner `_ShiftBanner` (line 370) when `posCanSellProvider` is false (shift required and none open): text + «Открыть смену» button if user has `openCloseShift`, otherwise "ask a manager" text.

**Product area** (`widgets/product_area.dart`)
- `PosSearchBar` (line 12): single text field, autofocus, hint «Сканируйте штрихкод или введите название (F2)», spinner while a scan is processed, inline error text (e.g. not found, auto-cleared after 3 s), clear button (Esc).
- `CategoryChips` (line 62): «Все», «Избранное» (only if any product `isFavorite`), one chip per category (colour dot); horizontal scroll with fade.
- `ProductGrid` (line 115): live `posProductsProvider` (`pos_providers.dart:36`) — filter by text (name/SKU LIKE, barcode exact or prefix), category or favourites; favourites first then name; **limit 240 rows without query / 120 with query, no pagination** (line 57). Tile 190×118 px max (`ProductTile`, line 168): name (2 lines), star if favourite, price (+ "/ kg" for fractional units), stock chip coloured red (≤0) / amber (≤ minStock) / green, or «без учёта остатка». **No product images.**
- Hints line (desktop wide only): `posHints` = «F2 поиск · F4 клиент · F8 отложить · F9 отложенные · F12 / Ctrl+Enter оплата · Del удалить · +/− количество · ↑↓ выбор позиции · Esc очистить поиск · 3*код — несколько штук».
- States: `AsyncView` loading/error(+retry); empty states for "no results for query", "category empty", "catalogue empty".

**Cart panel** (`widgets/cart_panel.dart`)
- `_CartHeader` (line 62, wide only): «Чек» title + "N поз." chip; seller button (shows chosen seller name, `pickSeller`); parked-carts icon with count badge; overflow menu: Отложить (F8), Отложенные (F9), Продавец, Продать сертификат (with disabled-reason subtitle), Очистить чек.
- `_CustomerBox` (line 174): «Клиент (F4)» button, or avatar + name + discount %, bonus balance (if loyalty on or balance > 0), debt/limit (red if debt > 0); tap name = change customer; detach icon.
- `_Lines` / `CartLineTile` (lines 259, 302): name, line total (struck-through gross if discounted), −/qty/+ steppers (44 px targets; − disabled at qty 1), qty box tap = qty dialog, "× price" link (dotted underline when `editPrices`; asterisk + amber when edited), % button = line discount, delete button. Notes under line: auto discount reason (promo name / «Скидка клиента»), manual discount (+ «подтв.» mark when manager-approved), share of order discount, red stock warning "only X in stock" when `trackStock && !allowNegativeStock && qty > stockQty` (line 328). Selected line highlighted (keyboard ↑/↓).
- `_Totals` (line 498): chips «Промокод» / promo InputChip (✓ valid / ✗ invalid / ⌛ pending, deletable), «Скидка на чек» / InputChip; subtotal, discount (with applied promo names), «НДС включён», total (spinner while re-quoting; error text if quote failed), big green «Оплатить · F12» button 60 px (disabled if cart empty or no shift).
- Empty cart state: icon + «Отсканируйте штрихкод или выберите товар в каталоге».

**`_CartPage` (narrow)** (`pos_screen.dart:470`): AppBar title «Чек (N)», parked icon with badge, menu (park, seller, sell gift card, clear); body = `CartPanel(showHeader:false)`; closes itself after a sale.

**Dialogs opened from POS** (`widgets/pos_dialogs.dart`)
| Dialog | Line | Content |
|---|---|---|
| `askQty` / `_QtyDialog` | 21 | qty or weight (3 decimals), unit suffix, example «0,75», validation `validateQty` |
| `askPrice` / `_PriceDialog` | 97 | list price, new price, «Вернуть цену прайса» if edited |
| `askDiscount` / `_DiscountDialog` | 184 | segmented % / amount, live summary (discount, effective %, result), "your limit X %" / "over limit" warning, «Убрать скидку» |
| `askManagerApproval` / `_ApprovalDialog` | 373 | text "what, %, cashier limit", `PinPad`; validates via `AuthService.verifyApprover` (no session change, D-018) + `approvalError` (line 355) |
| `showOpenShiftDialog` / `_OpenShiftDialog` | 456 | opening cash (**initial 0**, line 509), Open |
| `pickSeller` | 536 | «Кассир (по умолчанию)» + active users with role |
| `showParkedList` / `_ParkedList` | 579 | parked receipts newest first: note/customer/time, total, date · N поз. · cashier, first 3 item names; delete (confirm); tap = restore; empty state |
| `pickCustomer` (core) | `core/widgets/pickers.dart:139` | search (name LIKE, card exact, phone digits), list with phone/card/discount/debt/bonus, «Новый» quick-create (name + phone only) |
| `promptText` (promo code, park note) | core | single text field |
| `confirm` (clear cart) | core | destructive confirm |
| Gift card sale | `marketing/gift_sale_dialog.dart:65` | see 1.7 |
| `PaymentDialog` | `widgets/payment_dialog.dart:65` | see below |
| `SaleSuccessDialog` | `widgets/sale_success_dialog.dart:29` | see below |

**Permissions on POS**
| Action | Gate | Where enforced |
|---|---|---|
| Open screen | `sell` | router |
| Pay | `sell` + shift (unless `require_shift='0'`) | UI `pos_actions.dart:420-427`; service checks shift (`sale_service.dart:229`) but **not** `sell` |
| Edit price | `editPrices` (manager+) | UI only (`pos_actions.dart:134`); audit `pos.price_edit` |
| Manual line/order discount | `users.maxDiscountPercent` (default 0) else manager PIN | UI (`_authorize`, `pos_actions.dart:163`) **and** service (`sale_service.dart:255`) |
| Open shift from banner | `openCloseShift` | UI |
| Sell gift card | `sell` + open shift | UI + service |
| Remove line / clear cart / park / delete parked | none | clear cart audited (`pos.cart_clear`); **line removal and parked deletion not audited** |

**Payment dialog** (`widgets/payment_dialog.dart`)
- Header: «К оплате» + big total (cash-rounded total when paying cash only), rounding note, customer name, close button.
- Cash field (autofocus, prefilled with amount due, selected), quick-tender chips: «Без сдачи» + up to 4 round-ups to banknotes (`tender.dart:22`, denominations per currency or `pos_banknotes` setting).
- `_ChangeBox` (line 714): «Сдача» (green) / «Не хватает» (red) / «Безнал больше суммы» with amount.
- Before expanding: «Картой», «Переводом» (put the whole remainder on that method), «Смешанная оплата».
- Expanded method rows (line 572): Card, Transfer (+ reference field when > 0), Bonus (only if loyalty on and customer has balance; helper shows balance and max), Debt (only with customer; helper shows debt/limit/available; due-date chips 7/14/30 d + calendar), or hint «Для оплаты в долг или бонусами выберите клиента (F4)»; Gift card code + «Проверить» → balance/expiry helper → «Оплата сертификатом» row. Each row has «Всё» (fill the remainder, capped).
- Footer: error line, «Провести оплату (Enter)» 56 px button with busy spinner.
- States: busy (no pop while checkout runs, `PopScope`), validation errors inline, server error inline. **No loading indicator between pressing Pay and the dialog appearing** (up to 5 sequential async calls, see 4.2).

**Sale success dialog** (`widgets/sale_success_dialog.dart`)
- «Продажа №N», receipt total, discount, bonus earned, big change box.
- Buttons: «Печать чека» / «Печать ещё раз» (spinner), «Новая продажа» (autofocus).
- Auto print if `auto_print_receipt='1'` (line 75).
- Keyboard capture (line 49): typed `[0-9A-Za-z*.,-]` buffered, Backspace edits; Enter closes and forwards the buffer to the POS search as a scan (`posScanForwardProvider`) → next customer's first item is added without losing the keystrokes.

---

### 1.3 Sales — `/sales` (`sales/sales_screen.dart`)

Tabs: «Чеки» and «Возвраты» (line 85). Master-detail on wide (≥ 1000 px), push page on narrow.

**Receipts tab** (`_SalesTab`, line 107)
- Search (receipt number incl. `A-15`, customer name, product name, phone ≥ 3 digits — `sales_queries.dart:38`), filter menus: Period (today/yesterday/week/month/all/custom range; hidden for restricted users), Status (completed / partially returned / returned / voided), Payment method, Cashier.
- Users **without `viewAllShifts`** (cashiers) see only receipts of the current shift; message "receipts of shift №X" / "no open shift" (lines 163-201).
- Totals strip: count, sales, refunds, net, voided count (`_TotalsBar`, line 345; SQL `sales_queries.dart:122`).
- List tile (line 395): status avatar, №, time/date, cashier · customer · N поз. · methods, total (struck-through if voided), status chip if not completed. «Показать ещё» +100 rows (`SalesFilter.pageSize = 100`).
- States: loading, error+retry, empty (with «Сбросить фильтры» / «Показать за всё время»), thin progress bar on refresh.

**Returns tab** (`_ReturnsTab`, line 465): search (return no., sale no., reason, customer), period (default week), refund method filter; totals (count, sum); tile «Возврат №R по чеку №S», date · method · user · customer · N поз. · reason, −amount; opens sale detail focused on that return.

**Sale detail** (`sales/sale_detail.dart:38`)
- Header: «Чек №N», date · shift №, status chip.
- Actions (`_ActionGrid`, line 77): «Возврат» (`refund`; disabled with reason if voided / all returned), «Копия чека» (print copy), «Текст чека» (monospace preview + copy to clipboard, line 218), «Аннулировать» (`voidSale`; disabled with reason from `voidBlockReason`, `sales_logic.dart:276`).
- Sections: void reason banner; participants (cashier, seller if different, customer, phone, promo code, note); items (qty × price, discount, warranty until, returned qty); payment (subtotal, discount, total, VAT, each payment — cash shown as tendered = amount + change, change, bonus earned, refunded); returns list (each with print «Акт возврата»).

**Return wizard** (`sales/return_wizard.dart`) — dialog 780 px on desktop, full-screen on phones (line 20). Detailed in 3.8.

**Return done dialog** (`sale_detail.dart:299`): refund summary; if not restocked → hint + «Гарантийная заявка» button (`/warranty?receipt=`); «Акт возврата» (A5 PDF, `return_slip.dart`); «Готово».

---

### 1.4 Shifts — `/shifts` (`shifts/`)

`ShiftsView` (`shifts_view.dart:13`): title «Смена», subtitle "closed" / "№X open"; tabs «Текущая», «История».

**Current tab — no shift** (`OpenShiftPanel`, `current_shift_view.dart:36`): card with lock icon, hint, opening-cash `MoneyField` **prefilled with `suggestOpeningCash`** (= last closed shift's counted cash for this register, `shift_logic.dart:222`), «Открыть смену» (disabled + tooltip without `openCloseShift`).

**Current tab — open shift** (`OpenShiftDashboard`, line 150)
- `_ShiftHeader` (line 284): «Смена №X» + «Открыта» chip, opened at · by · running duration (minute timer), red «Закрыть смену» (gated `openCloseShift`).
- 4 `StatCard`s: Sales (count, average check), Returns, Gross profit (if `viewCost`) else Net revenue, Expected in drawer (with opening cash hint).
- «X-отчёт» section with print menu (80 mm roll / A4) and all report sections live (`ReportSectionsView`, `z_report.dart`).
- `_CashPanel` (line 378): 4 buttons «Внесение» (pay_in), «Выплата» (pay_out), «Расход» (expense), «Инкассация» (collection) — gated `cashInOut`; list of movements (kind · category, time · user · reason, ±amount). **No edit/cancel of a movement.**
- Layout: 3:2 columns ≥ 1000 px, single list below.

**Cash operation dialog** (`cash_operation_dialog.dart:38`): kind hint, "cash in drawer now" for outflows, amount (> 0; outflow ≤ expected cash — UI and service `shift_service.dart:147`), expense category chips (`Аренда, Зарплата, Хозтовары, Транспорт, Коммунальные, Прочее` — stored as Russian DB values, `shift_logic.dart:139`), reason (required for pay_out and for expense «Прочее»), «Провести».

**Close shift dialog** (`close_shift_dialog.dart`) — see 3.10.

**History tab** (`shift_history_view.dart`): period chips 7/30/90 days/all (default 30), «Только мои» chip for users without `viewAllShifts` (filter opened_by OR closed_by = me); tiles: number avatar, open/closed status, period, opened→closed by, sales total, receipts count, difference (colour). Wide ≥ 840 px: master-detail `ZReportPanel`; narrow: Z-report dialog. States: loading/error/empty.

---

### 1.5 Customers — `/customers` (`customers/`)

**List** (`customers_screen.dart`)
- Actions: CSV export (semicolon, **copied to clipboard**, not a file, line 56), «Новый клиент» (`editCustomers`).
- Shortcuts: `Ctrl+F` search, `Ctrl+N` new (line 79).
- KPI row: customers count, receivables (taps → debtors segment, overdue hint), bonus liability.
- Search (name, card, email, phone digits ≥ 3 — `customer_logic.dart:203`); Enter opens the single match. Sort menu (name, last visit, spent, debt, bonus, created). Tag filter menu.
- Segment chips with counts (`CustomerSegment`, `customer_logic.dart:12`): All, Debtors (debt > 0), Overdue (FIFO overdue > 0), VIP (top 10 % by `totalSpent`, `vipThreshold`), Sleeping (last visit > 60 days), Birthdays (within 7 days).
- Tile: initials, name + cake icon if birthday soon, phone · card · discount %, purchases · visits · last visit, debt (red), «Просрочено» chip, bonus.
- **All customers are loaded into memory and filtered in Dart** (`customersListProvider`, `customer_repo.dart:235`, no limit).
- States: loading/error; empty (with «Добавить»); not-found (with «Сбросить фильтры»); right pane empty state "select a customer".

**Detail** (`customer_detail.dart`)
- Header: name, copyable phone/email/card chips, birthday (today/in N days), discount chip, tags, note; overflow «Удалить» (`editCustomers`; blocked if debt ≠ 0; warns bonus loss).
- Actions: «Принять оплату долга» (when debt > 0; `manageDebts || sell`), «Изменить» (`editCustomers`), «Напомнить» (debt > 0), «Бонусы» (`managePromotions`). Phone layout = primary full-width + icon tiles.
- 6 KPIs: spent, visits, average check, last visit (ago), debt (overdue / limit / no credit), bonuses.
- Segmented tabs: Purchases (last 300 sales, expandable items, bonus earned), Ledger (last 500 `customer_ledger` rows: kind, date, method, due date, note, ±amount, balance after, «срок прошёл»), Favourites (top 5 products by net qty with bar).

**Editor** (`customer_editor.dart`): name*, phone (normalised, duplicate warning by last 9 digits), email, card number (+ generate EAN-13 with prefix 29, uniqueness check), birthday picker, personal discount % (**gated by `editCustomers` — cashiers can set it**), debt limit (gated `manageDebts`, else read-only), tags (+ suggestions), note. `Ctrl+Enter` / `Ctrl+S` save. Server-side permission re-check in `CustomerRepo.save` (`customer_repo.dart:110`). Audit `customer.create`, `customer.terms`.

**Dialogs** (`customer_dialogs.dart`): pay debt (line 44), bonus adjust (line 284), debt reminder (line 392) — see 3.15.

---

### 1.6 Marketing — `/marketing` (`marketing/`, gated `managePromotions`)

Tabs (`marketing_screen.dart:15`): «Акции», «Сертификаты», «Бонусы», «Рассылки».

- **Promotions tab** (`promotions_tab.dart`): search (name/code), «Новая акция», «Проверить на чеке» (simulator), status chips with counts (all/active/scheduled/finished/disabled); card per promotion: type icon, name, status chip, description (e.g. «−10% на чек от 100 000»), type · period, on/off `Switch`, menu (edit, duplicate → inactive copy without code, delete → soft delete). Empty / no-match states.
- **Promotion editor** (`promotion_editor.dart`): name, type dropdown + help text, type fields (promo code + %/amount toggle; category dropdown or product picker; buy/get qty with "every 3rd free" preview; percent or amount; min order total), period from/to (inclusive days), enabled switch with computed status. `Ctrl+Enter`/`Ctrl+S`.
- **Simulator** (`promo_simulator.dart`): add products, qty, customer %, promo code → runs real `PricingEngine` with active promotions; shows per-line auto discount and reason, order share, subtotal/discount/total, code accepted/rejected, applied promotions.
- **Gift cards tab** (`gift_cards_tab.dart`): segmented «Сертификаты» | «Продажи сертификатов»; stats: active count, outstanding balance; search code/customer; «Выпустить» (= sale flow; disabled without `sell` or shift), «Проверить баланс» dialog; status chips (active/used/expired/blocked); row: code, balance, status, "of nominal", issued/expiry/customer, menu (sale document, blank PDF, copy code, block/unblock with reason).
- **Gift sales list** (`gift_sales_list.dart`): period chips today/7/30 days/all + status chips; summary line; rows open card detail.
- **Gift card detail** (`gift_card_detail.dart`): code, status, balance, nominal/expiry/customer; blank PDF, copy code; sale document (number, date, cashier, amount, payments with refs, change, comment, voided info), «Печать», «Аннулировать продажу» (`voidSale` + open shift + unused card; reason shown under the button when blocked).
- **Loyalty tab** (`loyalty_tab.dart`): read-only program settings (enabled chip, earn %, max redeem %, "1 бонус = 1 <currency unit>"), link to Settings (`manageSettings`), 30-day stats: liability + holders, earned, spent, adjusted.
- **Mailing tab** (`mailing_tab.dart`): segment chips (birthdays, sleeping, debtors, overdue, VIP) with counts, message template with placeholders `{name} {fullname} {store} {debt} {bonus} {discount}`, «Скопировать телефоны (N)», «Скопировать сообщения», recipient checklist (exclude; customers without phone disabled), note "SMS gateway not connected" (D-014).

---

### 1.7 Warranty — `/warranty` (`warranty/`, gated `sell`)

- **List** (`warranty_screen.dart`): search (claim no., receipt no., product, customer, serial, phone digits), group chips (all/open/in repair/resolved/closed), tile «№N · product», date · customer · S/N · receipt · problem, status chip, red "N дн." if open ≥ 14 days; «Показать ещё» +100; FAB on phones / button on desktop; empty state with «Новая заявка».
- **New claim** (`claim_form.dart`): segmented «По чеку» | «Без чека»; by receipt: receipt number (supports `A-15` when sync on) + «Найти» → items list with warranty chip (none/until/expired) and block chips (voided receipt, fully returned) → warranty banner; without receipt: product picker; customer (optional, prefilled from receipt); «Серийный номер / IMEI»; problem* (≥ 3 chars). Warnings (confirm): expired/no warranty → "paid repair?"; duplicate open claim for same sale item. `Esc`, `Ctrl+Enter`. After create → prompt to print the acceptance act (A4 PDF, `warranty_act.dart`).
- **Detail** (`claim_detail.dart`): claim №, accepted at · by, status chip; action buttons for allowed transitions + «Акт»; refund hint with «К чеку»; product (name, serial, purchase receipt with open link, warranty state), customer, problem, resolution, history (from `audit_log` entity `warranty_claim`).
- **Status dialog** (`claim_detail.dart:255`): note (required for replaced/refunded/rejected), «Списать 1 шт. со склада» checkbox for replacement (enabled only with `stockOps`), refund note; after «refunded» → confirm "go to receipt to make the return".

---

### 1.8 Keyboard shortcuts (complete list in these modules)

| Context | Keys | Action | Source |
|---|---|---|---|
| Global | Ctrl+L | lock / switch user | `shell.dart:40` |
| Global | F1 / F2 | go to POS / Sales | `shell.dart:41` |
| POS | F2 | focus + select search | `pos_screen.dart:180` |
| POS | F4 | attach customer | :185 |
| POS | F8 / F9 | park / parked list | :189, :193 |
| POS | F12 or Ctrl+Enter | pay (error if no shift) | :197 |
| POS | Esc | clear search (when focused & non-empty) | :206 |
| POS (line selected, search empty/unfocused) | Delete, + / numpad+, − / numpad−, ↑ ↓ | remove line, qty ±1, select line | :218-238 |
| POS search | `N*code` (`*`, x, X, х, Х, ×) | multiplier, e.g. `0,5*2000001` | `cart_controller.dart:392` |
| Payment dialog | Enter | confirm when valid (from any field) | `payment_dialog.dart:442` |
| Sale success | Enter / typed chars / Backspace | new sale, forward scan | `sale_success_dialog.dart:49` |
| Return wizard | Ctrl+Enter, Esc | submit, close | `return_wizard.dart:338` |
| Close shift | Ctrl+Enter | submit | `close_shift_dialog.dart:136` |
| Customers | Ctrl+F, Ctrl+N | search, new | `customers_screen.dart:81` |
| Customer / promotion editors | Ctrl+Enter, Ctrl+S | save | `customer_editor.dart:207`, `promotion_editor.dart:171` |
| Warranty new claim / status | Esc, Ctrl+Enter | close, submit | `claim_form.dart:184`, `claim_detail.dart:299` |

No shortcuts for: discount, price edit, quantity entry dialog (only `+`/`−`), seller, promo code, cash in/out, X-report, returns, reprint last receipt, open drawer.

### 1.9 Loading / empty / error states

Present almost everywhere via `AsyncView` (loading spinner, error with retry) and `EmptyState` (icon, title, message, optional action). Gaps:
- POS: no busy indicator between Pay and the payment dialog (async chain in `pos_actions.dart:412-474`).
- Quote failure shows only a small red line under the total (`cart_panel.dart:629`); checkout still possible (fresh quote is taken in `_pay`).
- Customer picker / product picker: `FutureBuilder` loading/error/empty present; customer picker has no Enter-to-select.
- Close-shift and cash-op dialogs are `showFormDialog` (barrier-dismissible): an outside tap loses a half-entered denomination count.

---

## 2. Permission matrix (feature → gate → enforced where)

| Feature | Perm / rule | Cashier? | Manager | UI | Service |
|---|---|---|---|---|---|
| Sell (checkout) | `sell` | yes | yes | yes | shift only, not perm |
| Manual discount | `maxDiscountPercent` (per user, default 0) or approver PIN (approver needs `applyDiscount` and a higher limit, `pos_dialogs.dart:355`) | via PIN | per limit | yes | yes (`sale_service.dart:255`) |
| Edit line price | `editPrices` | no | yes | yes | **no** |
| Customer personal discount | `editCustomers` | **yes** | yes | yes | yes (same perm) |
| Customer debt limit | `manageDebts` | no | yes | yes | yes |
| Accept debt payment | `manageDebts` or `sell` | yes | yes | yes | no |
| Bonus manual adjust | `managePromotions` | no | yes | yes | no |
| Delete customer | `editCustomers` | **yes** | yes | yes | debt≠0 check only |
| Return | `refund` | **no** | yes | yes | **no** |
| Void sale | `voidSale` + same open shift | no | yes | yes | shift rule only |
| Open/close shift | `openCloseShift` | yes | yes | yes | no |
| Cash in/out | `cashInOut` | yes | yes | yes | no |
| See all receipts / shifts | `viewAllShifts` | no (current shift only) | yes | query filter | n/a |
| Promotions / gift card admin | `managePromotions` (route) | no | yes | route | no |
| Sell gift card (POS) | `sell` + open shift | yes | yes | yes | shift only |
| Void gift card sale | `voidSale` + open shift | no | yes | yes | shift only |
| Warranty claims (create, status) | `sell` (route) | yes | yes | route | no |
| Warranty replacement write-off | `stockOps` | no (checkbox disabled; replacement allowed without write-off) | yes | yes | no |

PROJECT_STATUS already lists "право отмены наличной оплаты (`cashInOut`) проверяется в интерфейсе, не в сервисе" — the same pattern applies to most rows above.

---

## 3. Cashier workflows as implemented

### 3.1 Scan / search → cart
1. Focus is kept in `PosSearchBar` on desktop (`_refocus`, `pos_screen.dart:65`; disabled on touch to avoid the soft keyboard).
2. Enter (scanner sends digits + Enter) → field cleared immediately, code queued (`_scanQueue`, line 93) so fast scans never merge.
3. `PosActions.submitSearch` (`pos_actions.dart:93`): `parseScanInput` (`N*code`) → `findByCode` (exact `barcode` or `sku`, not deleted, `pickers.dart:29`) → if found `_add`; else if input is not digits-only ≥ 4 chars (`looksLikeBarcode`) → `searchProducts(limit 2)`: exactly one → add; several → «Найдено несколько товаров…» and text kept so the grid shows candidates; else «не найден» (inline error 3 s, text re-selected).
4. `_add` (line 70): inactive product → error; fractional unit (`kg|l|m`, `Qty.isFractional`) without multiplier → `askQty` weight dialog; `CartController.addProduct` merges with an existing line of the same product (qty += n), validates `validateQty` (positive, ≤ `maxLineQty` 100 000, integer for pcs, 3-decimal rounding).
5. Tap on a tile = same `_add` path.
6. Every pricing-relevant change re-runs `cartQuoteProvider` (`pos_providers.dart:92`) keyed by `pricingSignature` (`cart_controller.dart:230`) → `SaleService.quote` (DB: products, active promotions, customer %).

Not supported: unknown barcode → create product; weight/price-embedded EAN-13; PLU; scale; customer card scanned in the main field (only products are looked up).

### 3.2 Cart edits
- Qty: −/+ (never to 0), tap qty → `askQty`, keyboard +/−; `setQty`.
- Price (`editPrices`): `askPrice`, audit `pos.price_edit` with old→new and list price. Parked-cart restore re-prices only lines whose price was not edited (`withCatalogPrices`, `cart_controller.dart:179`).
- Line discount: `askDiscount` (% or amount ≤ line gross) → `_authorize(next, requestPercent)`: computes cumulative manual share exactly like checkout = (discountTotal with manual − without manual) / subtotal (`cartManualDiscountPercent`, `cart_controller.dart:368`, two quotes); if `max(request, cumulative) ≤ user.maxDiscountPercent` → ok; else reuse existing approver if still valid, else manager PIN dialog; audit `discount.approve`. Approver id stored on the cart (`approverId`) and sent as `discountApprovedBy`.
- Order discount: base = sum(line gross − auto − manual); same authorisation; % or amount (amount ≤ cart gross; capped again when lines are removed, `remove`, line 475).
- Promo code: `promptText`, normalised upper-case; validity shown live; invalid code blocks Pay (`pos_actions.dart:432`) and checkout (`sale_service.dart:250`).
- Seller (consultant): one per receipt (`sales.sellerId`, default = cashier).
- Receipt note: `CartState.note` / `setNote` exist (`cart_controller.dart:539`) **but no UI sets it** (MISSING).
- Remove line (Del / icon): no confirmation, **no audit**. Clear cart: confirm + audit `pos.cart_clear`.

### 3.3 Customer
F4 / button → `pickCustomer` (search by name, exact card number, phone digits; most-recent visitors first; limit 50) → tap; or «Новый» → name + phone → inserted directly (`pickers.dart:191`) **without phone normalisation, duplicate check or audit** (the full editor does all three). Cart shows discount, bonus, debt/limit live (`cartCustomerProvider`). Customer % applies automatically as a line auto-discount.

### 3.4 Payment
Pre-dialog (`PosActions._pay`, `pos_actions.dart:412`): guard against double F12 (`_paying`); checks: cart not empty, `sell`, shift; fresh quote; promo valid; re-authorise manual discounts (they may have grown after qty changes); resolve device register (`SharedPreferences` `register_id`); quote of the cash-only total (`applyCashRounding: true`); load customer; open `PaymentDialog` (`barrierDismissible: false`).

Math (`PaymentSplit`, `payment_dialog.dart:23`; all minor units):
- `nonCash = card + transfer + bonus + debt + gift`
- `total = cashOnly ? cashTotal (rounded down by cash_rounding) : quote.total`
- `cashNeeded = max(0, total − nonCash)`; `change = max(0, cash − cashNeeded)`; `missing = max(0, cashNeeded − cash)`
- errors: nonCash > total; missing > 0; cash entered while cashNeeded = 0.
- While the cash field is untouched it auto-tracks `cashNeeded` (line 178).

Extras validation (line 274, UI) and service (`sale_service.dart:292-353`):
| Method | UI rule | Service rule |
|---|---|---|
| cash | tendered ≥ needed; change computed | same; stored payment = applied amount (tendered − change), `sales.changeDue` = change |
| card | free amount, **no slip/RRN reference field** | ≤ total (with other non-cash) |
| transfer | optional reference text | same |
| bonus | customer + loyalty on + balance > 0; ≤ min(balance, total × `loyalty_max_redeem_percent`%) | customer, loyalty enabled, ≤ balance, ≤ `Money.percent(total, maxRedeem)` |
| debt | customer required; ≤ `debtLimit − debtBalance` when limit > 0, "no limit" when limit = 0 | same + if `debtLimit == 0` and setting `debt_requires_limit='1'` → reject (**UI does not know this rule**) |
| gift_card | one code per receipt; local check: exists, status active, not expired, balance > 0; amount ≤ balance; «Проверить» auto-fills min(remaining, balance) | supports a list of gift payments; same checks; `gift_cards.balance` decremented, status `used` at 0 |
- Due date for debt: chips 7/14/30 days, calendar up to 730 days; default 14 (hard-coded).
- Cash rounding (D-015): only when every payment is cash (`_roundingStep`, `sale_service.dart:166`); difference allocated as order discount; not counted as manual discount.

### 3.5 Checkout effects (`SaleService.checkout`, `sale_service.dart:211`, one transaction)
1. Validate lines/payments; shift open if `require_shift != '0'`; products exist.
2. Price (`PricingEngine.price`), promo code valid, manual-discount limit (cashier limit or approver's if higher; audit `discount.override`).
3. Payment validation (above); `nextNumber('sale')`; `costTotal = Σ costPrice × qty`.
4. `bonusEarned = Money.percent(max(0, total − bonusPay), loyalty_earn_percent)` if customer & loyalty on (earned also on the debt- and gift-card-paid parts).
5. Insert `sales` (status `completed`, subtotal, discountTotal, total, costTotal, vatTotal, paidTotal = total, changeDue, bonusEarned, promoCode, note, deviceCode, shiftId, registerId, cashierId, sellerId, customerId).
6. Insert `sale_items` (productName snapshot, qty, unitPrice, unitCost, discount, total, vatPercent, `warrantyUntil = now + product.warrantyMonths` months).
7. `StockService.move(type 'sale', enforce: true)` per product: rejects negative stock unless `products.allowNegativeStock` or setting `allow_negative_stock='1'`.
8. Insert `sale_payments` (cash = applied amount; gift card rows carry code + `giftCardId`).
9. Customer: `customer_ledger` rows `debt_sale` (with `dueDate`), `bonus_spend`, `bonus_earn`; update `debtBalance`, `bonusBalance`, `totalSpent`, `visits`, `lastVisitAt`.
10. Audit `sale.discount` if any discount; sync outbox via triggers/`markDirty`.

### 3.6 Receipt & success
Cart cleared → `SaleSuccessDialog` (change in large type) → optional auto print. Receipt = monospaced text (`ReceiptData.toText`, `core/printing/receipt.dart:58`: store header, «Чек №», date, cashier, customer, items with qty × price, discount, warranty-until, totals, VAT, payments, change, bonus earned, customer debt, footer) rendered to an 80/58 mm PDF and sent with `Printing.layoutPdf` (line 132). Receipt language = store setting `receipt_locale`. No barcode/QR on the receipt, no fiscal data (D-014).

### 3.7 Parked carts (hold / recall)
- Park: F8 / menu → `promptText` note (optional) → `ParkedCartsController.park` (`parked_carts.dart:85`): saves full `CartState` JSON (lines, discounts, approver, customer, seller, promo, note) + cashier name + time in `SharedPreferences` → cart cleared → toast.
- Recall: F9 → list (newest first) → tap → `take` removes it; **if the current cart is not empty it is auto-parked** with note «Автоматически отложен» (`pos_actions.dart:331`); prices refreshed from catalogue for unedited lines, toast reports "N lines re-priced".
- Delete from list with confirm (not audited). Corrupted entries skipped on load. No limit, no expiry, no stock reservation, no cross-register visibility.

### 3.8 Returns wizard (`return_wizard.dart`, service `SaleService.returnItems`, `sale_service.dart:511`)
1. `/sales` → find receipt → detail → «Возврат» (`refund`; enabled for status `completed|partially_returned` with returnable qty).
2. Lines = items with `qty − returnedQty > 0`; if exactly one line, qty pre-filled with all available, else 0; «Сбросить» / «Вернуть всё»; stepper ±1 and text field (integer for pcs); per-line refund preview.
3. Refund method chips: `cash, card, transfer` (+ `debt, bonus` when the sale has a customer) (`refundMethodOptions`, `sales_logic.dart:227`); default = the refundable method that paid the largest share, else cash (`defaultRefundMethod`, line 237). Cash requires an open shift (UI + service). Debt refund larger than current debt warns (customer goes into prepayment).
4. «Вернуть на склад» switch (default on); reason quick chips «Брак» (turns restock off), «Не подошёл», «Ошибка кассира», «Другое»; reason text required.
5. Banners: return period expired (`return_days`, default 14, 0 = unlimited; `inDays > days` → blocks submit); bonus clawback preview.
6. Confirm dialog (method, amount, N lines, restock) → service.
- Refund formula per line (`sale_service.dart:548-555`, preview `sales_logic.dart:199`): `alreadyRefunded = Σ return_items.amount for the line`; `cumulative = isLast ? line.total : round(line.total × (returnedQty + qty) / line.qty)`; `amount = max(0, min(line.total − alreadyRefunded, cumulative − alreadyRefunded))` — the last unit takes the rounding remainder (D-009).
- Effects: `returns` (number `nextNumber('return')`, shiftId, userId, total, refundMethod, reason, restock), `return_items`, `sale_items.returnedQty`, `stock_movements` type `return` with original `unitCost` (if restock), `sales.refundedTotal` and status `partially_returned|returned`; customer ledger `debt_adjust` (−total) or `bonus_adjust` (+total); bonus clawback `round(bonusEarned × total / sale.total)` (full return: remainder), **capped to the current bonus balance** (`min(claw, bonus)`, line 662) so a spent bonus is silently not recovered; `totalSpent −= total`; audit `sale.return`.
- Not supported: refund to gift card, validation of refund method vs. original payments, return without receipt, exchange, return reasons as a reference list, partial restock per line, returns from other stores.

### 3.9 Void (`sale_detail.dart:270`, `SaleService.voidSale`, `sale_service.dart:686`)
Only status `completed` (no returns) and only in the same open shift (`voidBlockReason`, `sales_logic.dart:276`). Reason prompt → destructive confirm → restock every item (type `return`, refType `void`), `returnedQty = qty`, reverse debt and bonus payments and subtract `bonusEarned` (floored at 0) with ledger rows (`debt_adjust` row is inserted even with amount 0), restore gift card balances (unless that card's own sale was voided → stays blocked at 0), `sales.status = 'voided'`, `voidReason`, `refundedTotal = total`; audit `sale.void`. Voided receipts are excluded from shift `byMethod`, so expected cash drops automatically.

### 3.10 Shift open / X / close (Z) / cash in-out
- Open: POS banner dialog (opening cash default **0**, passes the device `registerId`) or Shifts screen panel (prefilled suggestion, passes no registerId — `current_shift_view.dart:80`). `ShiftService.open` refuses a second open shift for the device; audit `shift.open`.
- X-report: live on the Shifts dashboard (`shiftFiguresProvider` re-computes on any change of sales, payments, returns, cash movements, ledger, supplier payments, gift sales); printable (80 mm roll or A4) as «X-отчёт».
- Expected cash (`ShiftReport.expectedCash`, `shift_service.dart:78`):
  `openingCash + cashSales − cashRefunds + payIn − (payOut + expense + collection) + debtCollectedCash − supplierCashPaid + giftCashNet`, where `giftCashNet = gift-card sales paid in cash in this shift − cash refunds of gift sales voided in this shift`.
- Report sections (`report_data.dart:75`): Shift (no., opened, closed); Sales (receipts, total, by method, discounts, average check, voided count); Returns (count, total, by method); Gift cards (sold, total, by method, voided, refunded, cash impact, "advance, not revenue"); Summary (net revenue, cost + gross profit if `viewCost`); Cash (opening, cash sales, cash refunds, each cash-movement kind, expense categories, debt collected cash/non-cash, supplier cash paid, gift cash, expected, actual, shortage/surplus, note).
- Close (`close_shift_dialog.dart`): count by denomination (default; currency-specific list `shift_logic.dart:15`, e.g. UZS 200 000…100) or by total; card shows expected, gift-cash share, counted, shortage/surplus/difference (**expected is visible → not a blind close**); note required if counted ≠ expected; optional collection at close («Инкассировать всё»); confirm → `closeShiftWithCollection` (collection movement + close in one transaction, `shift_logic.dart:95`); note gets «Купюры: 200 000 × 3; …»; Z-report dialog with print. Shift stores `expectedCash` (frozen), `countedCash`, `closedBy`, `closedAt`.
- Cash in/out: see 1.4; service checks amount > 0, known kind, shift open, outflow ≤ expected cash; audit `cash.<kind>`. No correction/cancel.

### 3.11 Gift cards (D-023)
- Sell: POS menu «Продать сертификат» or Marketing «Выпустить» → `sellGiftCard` (one flow at a time, `gift_sale_dialog.dart:65`): needs `sell` + open shift (even if `require_shift='0'`; POS offers to open one). Form: nominal (+ quick chips from setting `gift_quick_nominals`, default 50 000 / 100 000 / 200 000 / 500 000 major units), code (auto 12 chars from `ABCDEFGHJKMNPQRSTUVWXYZ23456789`, editable/scannable, 6–32 chars, regenerate), valid until (default +1 year, 23:59:59; clearable = no expiry), buyer (optional), payment mode cash / card / transfer / mixed (card + transfer parts, cash = remainder), cash tendered → change, slip/transfer reference. Result document `gift_card_sales` («Продажа сертификата №N», counter `gift_sale`) + `gift_card_sale_payments`; card `gift_cards` (balance = nominal, `soldSaleId`). Success dialog: grouped code, nominal, expiry, change, «Бланк» (A6 landscape PDF with Code128), «Печать» (slip), «Готово».
- Not revenue: never in `sales` / `byMethod`; shows in the shift Gift section and expected cash.
- Redeem: payment method `gift_card` in a normal sale (one code per receipt in UI).
- Void sale: only unused card (balance = nominal, never used), reason, open shift; refunds by original methods in the voiding shift; card → `blocked`, balance 0.
- Block/unblock manually (reason; cannot unblock a card whose sale was voided). Status shown: active / used / expired (computed from `expiresAt`) / blocked.
- Free issuance (gift/compensation): disabled (PROJECT_STATUS).

### 3.12 Warranty claim lifecycle (`warranty_logic.dart:23`)
States: `received → in_repair → (replaced | refunded | rejected) → returned_to_client`; a decision can be taken directly from `received`. Resolution text mandatory for `replaced/refunded/rejected` (stored in `warranty_claims.resolution`); other notes only in audit. Replacement may write off 1 unit via `StockService.writeOff` with a deterministic movement id `effectId('warranty_replacement', claimId)` (one-time across registers) in the same transaction (`warranty_repository.dart:257-321`). **`refunded` moves no money** — the UI sends the user to the receipt to do a normal return (no restock). Concurrency: re-check of status inside the transaction ("changed by another user"). Numbering `nextNumber('warranty')` + device code. Warranty period on the sale line = `products.warrantyMonths` from sale date; the claim screens show active/expired/not set. No SLA timers beyond the 14-day red marker, no service-centre/vendor RMA, no repair cost/parts, no customer notification.

### 3.13 Promotion types and engine (`promotion_logic.dart:7`, `pricing.dart`)
| Type | Value | Target | Min order | Level |
|---|---|---|---|---|
| `percent_order` | % | — | yes | order |
| `amount_order` | amount (minor) | — | yes | order |
| `percent_category` | % | category | — | line |
| `percent_product` | % | one product | — | line |
| `buy_x_get_y` | — | one product | — | line: `free = floor(qty / (buy+get)) × get`, discount = `unitPrice × free` |
| `promo_code` | % if value ≤ 100 else amount ≥ 101 minor units | — | yes | order (needs code) |

Engine order (D-008): (1) per line the **best single** of customer %, product %, category %, BXGY; manual line discount added on top (capped); (2) order level: **best single** of active order promotions and the matching promo code, minimum checked against net after line discounts, % applied to discountable net; (3) manual order discount % (of net after order promo) or amount; (4) cash rounding remainder; (5) order discount allocated proportionally across lines (floor + remainder to largest lines). VAT is extracted per line from VAT-inclusive totals: `vat = round(total × v / (100 + v))`. Status: disabled / scheduled / active / finished (endsAt exclusive). Promo code unique among active non-finished promos.
Missing: time-of-day / weekday rules, customer-segment targeting, code usage limits, multi-product sets/bundles, tiered qty pricing, price lists (the `products.wholesalePrice` column is not used at POS), stacking control, "cheapest item free", per-store/branch scope.

### 3.14 Loyalty rules
Settings `loyalty_enabled` ('1'), `loyalty_earn_percent` (setup default 2), `loyalty_max_redeem_percent` (setup default 50; code fallback 100). 1 bonus = 1 currency major unit as displayed (stored in minor units). Earn only with a customer attached (see 3.5 formula). Redeem as payment method `bonus` (3.4). Return: proportional clawback (3.8); refund to bonus possible. Void: bonus payment returned, earned bonus removed. Manual adjustment with reason ≥ 3 chars (`managePromotions`). Stats: liability, holders, 30-day earned/spent/adjusted. Missing: tiers, bonus expiry, welcome/birthday bonus, earn exclusions per category, card scan from the main POS field.

### 3.15 Debt (credit) management
Debt created only by payment method `debt` at checkout (`customer_ledger.kind = 'debt_sale'`, `dueDate`). Payment (`CustomerService.payDebt`, `customer_service.dart:12`): methods cash/card/transfer, amount ≤ debt, cash needs an open shift (counted in X/Z as "debt collected"); optional 80 mm PDF slip (debt before/paid/after, signature). Overdue (`computeOverdue`, `customer_logic.dart:102`): payments are applied FIFO, so the current balance consists of the newest charges; every unpaid part of a charge whose due date passed is overdue. Reminder: text built in the receipt language (`debtReminderText`) → copied to clipboard (no SMS, D-014). Limits: `debtLimit` (0 = no credit only when `debt_requires_limit='1'`, otherwise unlimited).

### 3.16 Mailing
Manual campaign builder only: pick segment, edit template, copy phones or personalised messages to the clipboard. No sending, no history, no opt-out flag, no message log.

---

## 4. Tap / keystroke count and friction

### 4.1 Most common sale: scan 3 items, pay cash
| Scenario | Actions |
|---|---|
| A. Desktop + scanner, exact cash, no printing | scan, scan, scan (0 keys each) → `F12` → `Enter` (cash field pre-filled with total and selected) → next scan closes the success dialog and starts the next sale (or `Enter`). **= 3 scans + 2 keys** (3 with explicit «Новая продажа») |
| B. Same, customer gives a 100 000 note | 3 scans → `F12` → click quick-tender chip «100 000» → `Enter` → (Enter). **= 3 scans + 1 click + 2–3 keys** (typing the amount instead = 6 digits) |
| C. Card instead of cash | 3 scans → `F12` → click «Картой» → `Enter` → (Enter) |
| D. With paper receipt | + click «Печать чека» (or `auto_print_receipt=1`) + confirm in the OS print flow of `Printing.layoutPdf` (≥ 1 extra interaction; exact behaviour depends on the platform print dialog) |
| E. Touch tablet (wide ≥ 900 px), tapping tiles | tap tile ×3 (+ category chip if needed) → tap «Оплатить» → tap «Провести оплату» → tap «Новая продажа» = **6 taps** |
| F. Phone (< 900 px) | tap tile ×3 → tap bottom bar «Чек» → tap «Оплатить» → tap «Провести оплату» → tap «Новая продажа» = **7 taps** (cart page closes itself) |
| Weighted item (kg) | +1 dialog per item: type weight + `Enter` (or prefix `0,5*` before scanning) |
| With loyalty customer | + `F4` → scan/type card or phone → click result (no Enter-to-select) = +3 |

### 4.2 Friction identified
1. **Latency before the payment dialog**: `_pay` runs sequentially quote → (if manual discounts) 2 more quotes → `SharedPreferences` + register lookup → cash-only quote → customer query (`pos_actions.dart:431-460`) with no spinner on the Pay button.
2. **Esc doesn't close the payment dialog** (and gift sale dialog) despite «Закрыть (Esc)» tooltip — `barrierDismissible: false` disables Flutter's modal dismiss action (verified against the installed SDK's `_DismissModalAction.isEnabled` → `route.barrierDismissible`).
3. **F4 hint inside the payment dialog** («…выберите клиента (F4)», `payment_dialog.dart:615`) — F4 is handled by the POS screen's `Focus`, which is not an ancestor of the dialog route; the cashier must close the dialog, attach the customer and press F12 again.
4. **Printing** always via the OS print flow (`Printing.layoutPdf`, 15 call sites, no `directPrintPdf`), no drawer kick → extra interactions per printed receipt.
5. **Returns need a manager login** (cashier lacks `refund`, no PIN override) and cashiers only see current-shift receipts → a return of yesterday's purchase cannot even be found by a cashier.
6. **Opening a shift from the POS banner** starts at 0 instead of the suggested float (`pos_dialogs.dart:509` vs `current_shift_view.dart:53`).
7. **Debt due date** always defaults to 14 days; `debt_requires_limit` rejection only appears after «Провести оплату».
8. **No on-screen numeric keypad** for touch tills (cash, qty, weight use the system keyboard).
9. **Customer picker**: no Enter/scan-to-select; quick-create skips phone normalisation/duplicate check.
10. **Product grid**: no images, capped at 240 items, favourites are a single global flag (no per-register quick-key pages).
11. **Phone layout**: cart is a separate page (+1 tap per sale); scanner refocus disabled on touch platforms.
12. **Close shift**: barrier-dismissible dialog (outside tap loses a denomination count); expected cash visible (no blind count).

---

## 5. UX gaps vs a best-in-class fast POS

| Capability | Status | Evidence / note |
|---|---|---|
| Exchange (return + new sale, net settlement in one document) | **MISSING** | return and sale are separate flows/screens; no net payment |
| Return without receipt / from POS / by scanning receipt barcode | **MISSING** | wizard requires a `SaleDetail`; receipts carry no barcode/QR |
| Quick keys / favourites grid | **PARTIAL** | `products.isFavorite` + «Избранное» chip, favourites sorted first; no configurable pages, colours, images, per-register layouts |
| Hold / recall | **PARTIAL** | F8/F9, auto-park on recall, repricing; device-local `SharedPreferences`, not synced/backed up/reported |
| Customer-facing display | **MISSING** | no second-screen code |
| Offline indicator | **PARTIAL** | app is offline-first (SQLite); cloud-sync icon + pending badge only when sync is configured (`shell.dart:334`); no explicit "offline" state on POS |
| Price check (scan without adding) | **PARTIAL** | typing in search shows tiles with price + stock; scanning always adds |
| Weighted items | **PARTIAL** | units `kg/l/m`, weight dialog, `0,5*code`; no scale, no weight/price-embedded barcodes, no tare, no PLU |
| Serial / IMEI capture at sale | **MISSING** | no column in `sale_items`; free-text S/N only on warranty claims |
| Installment sale | **MISSING** | only `debt` with one due date and a credit limit |
| Multi-currency tender | **MISSING** | single store currency (D-004) |
| Card terminal / fiscal (OFD) | **MISSING by decision** D-014 | card amount typed manually; POS card payment has no slip/RRN field |
| Direct thermal printing / cash drawer | **MISSING** | roadmap item 2 |
| Product variants (size/colour matrix) | **MISSING** | one `barcode` per product |
| Batch / expiry at sale | **MISSING** | no batch tables |
| Price levels / wholesale at POS | **MISSING** | `products.wholesalePrice` unused by POS/pricing |
| Line-level salesperson | **PARTIAL** | per-receipt `sellerId` only |
| Receipt / line note | **PARTIAL** | `CartState.note` exists, no UI |
| Manager override by PIN for returns/voids/price | **PARTIAL** | PIN override only for discounts (D-018) |
| Line-void audit | **MISSING** | `removeLine` not audited (cart clear is) |
| Split bill / split by item | **MISSING** | |
| Layaway / prepayment orders | **MISSING** | |
| Multiple gift cards per receipt | **PARTIAL** | service supports a list, UI one code |
| Gift card sold inside a goods receipt | **MISSING by design** D-023 (separate document) | |
| Loyalty card scan in main scan field | **MISSING** | `findByCode` searches products only |
| Unknown barcode → quick product create | **MISSING** | |
| E-receipt (SMS/QR/Telegram) | **MISSING** | |
| Blind cash count at close | **MISSING** | expected cash shown in the close dialog |
| Cash movement correction | **MISSING** | |
| Per-cashier shifts | **MISSING** | shift per device |
| On-screen numpad | **MISSING** | |

---

## 6. Defects and inconsistencies found (code facts)

| # | Severity | Finding | Ref |
|---|---|---|---|
| D1 | High | Cashier can assign a customer personal discount (gate `editCustomers`), applied as automatic discount → bypasses `maxDiscountPercent` and manager approval | `customer_editor.dart:190,304`; `customer_repo.dart:110`; `pricing.dart:145`; `sale_service.dart:255` |
| D2 | High | Refund method not validated against original payment methods (`paidBy` computed, unused) | `sale_service.dart:583-602` |
| D3 | Medium | Returns cannot refund to a gift card; gift-card-paid sales refunded in cash/card | `sales_logic.dart:227` |
| D4 | Medium | Warranty replacement without write-off allowed when user lacks `stockOps` (checkbox disabled, replacement still saved) → replacement unit not deducted | `claim_detail.dart:195,336` |
| D5 | Medium | Cashier (`editCustomers`) can delete customers (soft) with zero debt; bonus balance lost | `customer_detail.dart:177`; `customer_repo.dart:180` |
| D6 | Medium | Parked carts outside the DB (not synced, not in backups) | `parked_carts.dart:69` |
| D7 | Medium | Most permission checks are UI-only (return, void, price edit, cash ops, debt payment, bonus adjust, warranty) | section 2 |
| D8 | Low | Esc does not close payment / gift-sale dialogs although tooltip says Esc | `pos_actions.dart:464`, `payment_dialog.dart:488`, `gift_sale_dialog.dart:89` |
| D9 | Low | F4 suggested inside payment dialog but not handled there | `payment_dialog.dart:615` |
| D10 | Low | POS open-shift dialog: opening cash 0 (no suggestion), passes `registerId`; Shifts screen prefills suggestion, passes none | `pos_dialogs.dart:479,509`; `current_shift_view.dart:80` |
| D11 | Low | Debt due date default hard-coded 14 days; `debt_requires_limit` not shown in UI | `payment_dialog.dart:112,267` |
| D12 | Low | Removing a cart line / deleting a parked cart is not audited | `pos_actions.dart:260`; `pos_dialogs.dart:672` |
| D13 | Low | POS quick-create customer: no phone normalisation, duplicate check, audit | `core/widgets/pickers.dart:191` |
| D14 | Low | Void inserts a `debt_adjust` ledger row even when the amount is 0 | `sale_service.dart:721` |
| D15 | Low | Bonus clawback capped by current balance — unrecovered part not tracked | `sale_service.dart:662` |
| D16 | Low | Card/transfer refunds allowed without an open shift → `returns.shiftId` null → absent from every X/Z report | `sale_service.dart:597`; `shift_service.dart:179` |
| D17 | Info | Cart `note` has an API but no UI | `cart_controller.dart:539` |
| D18 | Info | Customer list loads all customers in memory; POS grid capped at 240/120 without paging | `customer_repo.dart:235`; `pos_providers.dart:57` |
| D19 | Info | Customer card numbers use EAN-13 prefix `29` (in-store range) — will collide with weight-embedded barcode ranges if those are added | `customer_logic.dart:305` |
| D20 | Info | Expense categories stored as Russian strings in DB (`cash_movements.expenseCategory`) | `shift_logic.dart:139` |

---

## 7. Implications for Phase Zero design (recommendations, not facts)

- Model a **sale document with typed lines** (goods, service, gift card, deposit) so exchange, gift-card-in-receipt, layaway and installments can share one checkout; keep the proven pricing order (best auto per line → best order promo → manual → rounding → proportional allocation) and the exact proportional-refund rule.
- Move **holds into the DB** (status `held` already reserved) with register/branch scope.
- Add **per-line attributes**: serial/IMEI, batch/expiry, variant, salesperson, note; product **variants** and **multiple barcodes**; weighted/price-embedded barcode parsing with a configurable prefix (avoid the `29` card range).
- **Role engine**: custom roles with action-level permissions enforced in services, plus a generic "manager PIN override" for refund/void/price/discount/line void (today only discounts).
- Returns: refund-method policy vs original tenders, gift-card refunds, no-receipt returns with policy, exchange document.
- Shifts per register **and/or per cashier**, blind close option, cash-movement reversal, fiscal/terminal adapters behind interfaces (D-014 remains an owner decision).
- Hardware layer: ESC/POS direct print, drawer kick, scale, customer display.
- Touch-first variant of the till (on-screen keypad, quick-key pages with images) alongside the existing keyboard-first flow.
