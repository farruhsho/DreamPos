# R1 — DreamPOS database schema: current state and structural limits

Input for PHASE ZERO of "DREAM DEV Universal POS & ERP". Repo: `C:/project/dreampos/.claude/worktrees/dream-dev-phase-zero-125e21`, branch `claude/dream-dev-phase-zero-125e21`, schema **v7**.

**Sources read in full:** `lib/core/db/tables.dart` (536 lines), `lib/core/db/database.dart` (485), `lib/core/sync/sync_tables.dart` (271), `lib/core/sync/aggregates.dart` (540), `PROJECT_STATUS.md`, `DECISIONS.md`.
**Cross-checked:** `lib/core/db/database.g.dart` (FKs, CHECKs), `lib/core/permissions.dart`, `lib/core/money.dart`, `lib/core/doc_number.dart`, `lib/domain/services/*.dart`, `lib/domain/pricing.dart`, `lib/features/settings/settings_logic.dart`, `lib/core/sync/sync_service.dart` (constants), `firebase/firestore.rules`, and greps across `lib/` for setting keys and feature keywords.

Status labels used below: **IMPLEMENTED** / **PARTIAL** / **MISSING**.

---

## 0. Storage conventions (what every table inherits)

| Convention | Exact form | Where |
|---|---|---|
| Sync columns mixin `SyncColumns` | `id TEXT NOT NULL PRIMARY KEY` (no default: the app sets it), `created_at INTEGER NOT NULL DEFAULT now`, `updated_at INTEGER NOT NULL DEFAULT now`, `deleted_at INTEGER NULL` (soft delete) | tables.dart:13-21 |
| Ids | `newId()` = UUID v4; `effectId(kind, sourceId)` = UUID v5 in the fixed namespace `6b1f9a52-3c4e-4d8b-9e57-2f0c8d1a7b33` over `'$kind:$sourceId'` (the same id on every register, for one-time effects) | database.dart:15-25 |
| DateTime | drift default (there is **no `build.yaml`**, so `store_date_time_values_as_text` is off): stored as **INTEGER Unix seconds**, so timestamps have 1-second resolution. Exception: `sync_outbox.at` is INTEGER **milliseconds** (v5) | tables.dart:459-479 |
| Money | `INTEGER` minor units (tiyin/cents). Never double. One store currency (see §6.11) | tables.dart:7; D-004 |
| Quantity | `REAL`, rounded to 3 decimals by `Qty.round(q) = round(q*1000)/1000` | money.dart:117 |
| Booleans | `INTEGER` with SQL `CHECK ("col" IN (0, 1))` (generated) | database.g.dart e.g. :324, :2713 |
| Text length (`withLength`) | checked **in Dart only** (drift `additionalChecks: checkTextLength`), not a SQL CHECK | database.g.dart:266 |
| Foreign keys | `REFERENCES t(id)` only where `.references()` is declared (24 FKs, listed per table). `PRAGMA foreign_keys = ON` in `beforeOpen` | database.dart:212 |
| Journal mode | `PRAGMA journal_mode = WAL` (errors ignored) | database.dart:221-223 |
| Enumerations | All status/kind/type/method values are **free TEXT** with no CHECK constraint. Allowed values exist only in comments and services | — |

The table set is the `@DriftDatabase(tables: [...])` list (database.dart:56-95): **38 tables**. PROJECT_STATUS.md:18 still says "34 таблицы", which was the count before the four v5 sync tables.

---

## 1. Every table, column by column

Legend: `S` = the 4 SyncColumns above. **[cache]** = in `cachedColumns` (derived, never applied from a remote payload). **[stat]** = in `statColumns` (bookkeeping part of the row: its own LWW version, outbox op `stat`). NN = NOT NULL.

### 1.1 `settings` — key/value store settings (tables.dart:24-29)
| Column | Type | Null | Default | Meaning |
|---|---|---|---|---|
| key | TEXT | NN | — | **PK** |
| value | TEXT | NN | — | always a string |

There are no SyncColumns. The table is synced by key through its own triggers, except local keys (§4).

### 1.2 `users` — staff (tables.dart:32-48)
| Column | Type | Null | Default | Meaning |
|---|---|---|---|---|
| S | | | | |
| name | TEXT | NN | — | 1..120 chars (Dart check) |
| phone | TEXT | NULL | — | |
| role | TEXT | NN | — | `owner\|admin\|manager\|cashier\|storekeeper`; `Role.parse` maps any unknown value to `cashier` (permissions.dart:23-24) |
| pin_hash | TEXT | NN | — | iterated salted SHA-256 (D-011) |
| pin_salt | TEXT | NN | — | |
| is_active | BOOL | NN | 1 | |
| max_discount_percent | REAL | NN | 0 | manual discount limit without approval |
| sales_plan | INTEGER | NN | 0 | monthly plan, minor units (0 = none) |
| commission_percent | REAL | NN | 0 | seller motivation |
| last_login_at | INTEGER(dt) | NULL | — | **[stat]** (v7) |
| failed_pin_attempts | INTEGER | NN | 0 | **[stat]** |
| locked_until | INTEGER(dt) | NULL | — | **[stat]**; lock after 5 failures for 5 min (auth_service.dart:13-14) |

PIN uniqueness among active users is enforced in `AuthService` only. There is no index. With sync, a PIN shared by two users is refused at login (D-025, third review).

### 1.3 `work_sessions` — clock-in/out (tables.dart:51-56)
`S`, `user_id TEXT NN FK→users(id)`, `started_at INTEGER(dt) NN`, `ended_at INTEGER(dt) NULL`, `note TEXT NULL`.

### 1.4 `registers` — cash registers / terminals (tables.dart:59-62)
`S`, `name TEXT NN`, `is_active BOOL NN DEFAULT 1`.
There is no code, branch, warehouse, device id or fiscal module column. The device-to-register binding is **not in the DB**: SharedPreferences key `register_id` (settings_logic.dart:54, settings_providers.dart:65-73, pos_providers.dart:127). The register *document code* (`A`, `B`…) is a separate concept: the setting `device_code`, assigned by the server.

### 1.5 `categories` (tables.dart:64-69)
`S`, `name TEXT NN (1..120)`, `parent_id TEXT NULL` (tree; **no FK**), `color INTEGER NN DEFAULT 0xFF4F46E5`, `sort_order INTEGER NN DEFAULT 0`.

### 1.6 `products` (tables.dart:72-91)
| Column | Type | Null | Default | Meaning |
|---|---|---|---|---|
| S | | | | |
| name | TEXT | NN | — | 1..200 |
| sku | TEXT | NULL | — | indexed, **not unique** |
| barcode | TEXT | NULL | — | **one** barcode; partial UNIQUE among non-deleted rows |
| category_id | TEXT | NULL | — | FK→categories(id) |
| unit | TEXT | NN | `'pcs'` | `pcs\|kg\|g\|l\|m\|pack` (Qty.units, money.dart:130). Fractional only for `kg`, `l`, `m` (money.dart:145); note that `g` is not fractional |
| price | INTEGER | NN | — | retail price, VAT included (D-008) |
| cost_price | INTEGER | NN | 0 | **[stat]** moving weighted average; LWW, not derivable |
| wholesale_price | INTEGER | NULL | — | stored, edited and displayed only. **Never used in pricing or sales** (no reference in `lib/domain`) |
| vat_percent | REAL | NN | 0 | |
| track_stock | BOOL | NN | 1 | false: no movements are written (`StockService.move` returns early, stock_service.dart:39) |
| allow_negative_stock | BOOL | NN | 0 | per-product override |
| stock_qty | REAL | NN | 0 | **[cache][stat]** = Σ stock_movements.qty |
| min_stock | REAL | NN | 0 | low-stock notifications, reorder |
| warranty_months | INTEGER | NN | 0 | copied to `sale_items.warranty_until` |
| is_active | BOOL | NN | 1 | |
| is_favorite | BOOL | NN | 0 | POS quick grid |
| description | TEXT | NULL | — | |
| supplier_id | TEXT | NULL | — | default supplier, **no FK**, only one |

### 1.7 `stock_movements` — stock ledger (tables.dart:95-107)
| Column | Type | Null | Default | Meaning |
|---|---|---|---|---|
| S | | | | |
| product_id | TEXT | NN | — | FK→products(id) |
| type | TEXT | NN | — | comment: `sale\|return\|receipt\|receipt_reversal\|writeoff\|adjustment\|inventory\|transfer`. **Actually written:** `sale` (sale_service.dart:420), `return` (returns :573 and voids :703), `receipt` (stock_service.dart:91), `receipt_reversal` (receipt_service.dart:253), `writeoff` (stock_service.dart:120), `adjustment` (setStock; v5 normalisation aggregates.dart:224), `inventory` (stock_service.dart:191). **`transfer` is never written**: it is only a UI label (inventory_logic.dart:29) |
| qty | REAL | NN | — | signed delta |
| qty_after | REAL | NN | — | running stock as seen by the writing register (with sync this is not the global running balance) |
| unit_cost | INTEGER | NN | 0 | cost at the moment of the movement |
| ref_type | TEXT | NULL | — | written: `sale`, `return`, `void`, `receipt` (goods_receipts.id), `count`, `manual`, `sync`. Legacy rows: `purchase` |
| ref_id | TEXT | NULL | — | id of the source document |
| user_id | TEXT | NULL | — | |
| reason | TEXT | NULL | — | stored Russian text (D-024) |

There is **no location/warehouse, batch, serial or variant column**.

### 1.8 `customers` — CRM (tables.dart:110-126)
| Column | Type | Null | Default | Meaning |
|---|---|---|---|---|
| S | | | | |
| name | TEXT | NN | — | 1..160 |
| phone | TEXT | NULL | — | indexed, not unique |
| email | TEXT | NULL | — | |
| card_number | TEXT | NULL | — | loyalty card; partial UNIQUE among non-deleted rows |
| birthday | INTEGER(dt) | NULL | — | |
| note | TEXT | NULL | — | |
| discount_percent | REAL | NN | 0 | personal auto-discount |
| bonus_balance | INTEGER | NN | 0 | **[cache][stat]** |
| debt_balance | INTEGER | NN | 0 | **[cache][stat]**; positive = the customer owes the store |
| debt_limit | INTEGER | NN | 0 | 0 = no credit (or unlimited, unless `debt_requires_limit=1`) |
| total_spent | INTEGER | NN | 0 | **[stat]** LWW, clamped ≥ 0 |
| visits | INTEGER | NN | 0 | **[stat]** |
| last_visit_at | INTEGER(dt) | NULL | — | **[stat]** |
| tags | TEXT | NULL | — | comma-separated; there is no customer-group table |

### 1.9 `customer_ledger` → data class `LedgerEntry` (tables.dart:131-143)
`S`, `customer_id TEXT NN FK→customers`, `kind TEXT NN` (`debt_sale|debt_payment|debt_adjust|bonus_earn|bonus_spend|bonus_adjust`), `amount INTEGER NN` (signed), `balance_after INTEGER NN` (running balance of the writing register, for that kind family), `ref_type TEXT NULL` (`sale|return|void|sync`), `ref_id TEXT NULL`, `user_id TEXT NULL`, `shift_id TEXT NULL` (no FK), `payment_method TEXT NULL` (debt payments: `cash|card|transfer`), `note TEXT NULL`, `due_date INTEGER(dt) NULL` (on `debt_sale` only).
A `debt_payment` row has **no ref_type/ref_id** (customer_service.dart:32-42): payments are not allocated to particular sales.

### 1.10 `suppliers` (tables.dart:145-154)
`S`, `name TEXT NN (1..160)`, `phone`, `contact_person`, `tax_id`, `address`, `note` (all TEXT NULL), `balance INTEGER NN DEFAULT 0` **[cache][stat]** (positive = the store owes the supplier).

### 1.11 `purchase_orders` (tables.dart:157-173)
`S`, `number INTEGER NN`, `device_code TEXT NULL` (v5), `supplier_id TEXT NN FK→suppliers`, `status TEXT NN DEFAULT 'draft'` (`draft|ordered|received|cancelled`; the UI-only computed `partial` is never stored, purchasing_logic.dart:38), `total INTEGER NN DEFAULT 0`, `paid INTEGER NN DEFAULT 0` **[cache][stat]**, `expected_at INTEGER(dt) NULL`, `received_at INTEGER(dt) NULL` **[stat]**, `user_id TEXT NULL`, `note TEXT NULL`, `lines_rev TEXT NULL` (v6: revision of the line set of the last draft save).

### 1.12 `purchase_order_items` (tables.dart:175-183)
`S`, `order_id TEXT NN FK→purchase_orders`, `product_id TEXT NN FK→products`, `qty REAL NN`, `received_qty REAL NN DEFAULT 0` **[cache][stat]**, `unit_cost INTEGER NN`, `lines_rev TEXT NULL` (v6).

### 1.13 `supplier_payments` (tables.dart:186-198)
`S`, `supplier_id TEXT NN FK→suppliers`, `order_id TEXT NULL` (no FK), `amount INTEGER NN` (> 0), `method TEXT NN DEFAULT 'cash'` (`cash|card|transfer`, supplier_service.dart:12), `shift_id TEXT NULL` (required for cash), `user_id`, `note`, `cancelled_at INTEGER(dt) NULL` (v3), `cancel_reason TEXT NULL` (v3). Payments are never deleted, only cancelled. There is no document number.

### 1.14 `goods_receipts` — «Приход №N» (tables.dart:201-215)
`S`, `number INTEGER NN` (counter `receipt`), `device_code TEXT NULL`, `supplier_id TEXT NULL` (no FK), `order_id TEXT NULL` (no FK), `supplier_invoice TEXT NULL` (supplier's waybill no.), `status TEXT NN DEFAULT 'posted'` (`posted|reversed`), `total INTEGER NN DEFAULT 0`, `user_id`, `note`, `reversed_at INTEGER(dt) NULL`, `reversed_by TEXT NULL`, `reverse_reason TEXT NULL`.

### 1.15 `goods_receipt_items` (tables.dart:217-225)
`S`, `receipt_id TEXT NN FK→goods_receipts`, `product_id TEXT NN FK→products`, `order_item_id TEXT NULL` (no FK), `qty REAL NN`, `unit_cost INTEGER NN`, `old_price INTEGER NULL` / `new_price INTEGER NULL` (retail price change made by this receipt; the only structured price history). There are no batch, expiry, serial or warehouse columns.

### 1.16 `supplier_ledger` → `SupplierLedgerEntry` (tables.dart:231-240)
`S`, `supplier_id TEXT NN FK→suppliers`, `kind TEXT NN` (`opening|receipt|receipt_reversal|payment|payment_cancel|adjustment`, supplier_service.dart:15-22), `amount INTEGER NN` (signed; + = owe more), `balance_after INTEGER NN`, `ref_type TEXT NULL` (`goods_receipt|supplier_payment`), `ref_id`, `user_id`, `note`.

### 1.17 `shifts` (tables.dart:243-257)
`S`, `number INTEGER NN`, `device_code TEXT NULL`, `register_id TEXT NULL` (no FK), `opened_by TEXT NN FK→users`, `closed_by TEXT NULL`, `opened_at INTEGER(dt) NN`, `closed_at INTEGER(dt) NULL`, `opening_cash INTEGER NN DEFAULT 0`, `expected_cash INTEGER NULL` (written at close), `counted_cash INTEGER NULL`, `status TEXT NN DEFAULT 'open'` (`open|closed`), `note TEXT NULL`.

### 1.18 `cash_movements` (tables.dart:260-267)
`S`, `shift_id TEXT NN FK→shifts`, `kind TEXT NN` (`pay_in|pay_out|expense|collection`, checked in shift_service.dart:141), `amount INTEGER NN` (positive; the sign comes from kind), `reason TEXT NULL`, `expense_category TEXT NULL` (free text from a hard-coded list, §6.13), `user_id TEXT NULL`.

### 1.19 `sales` (tables.dart:270-292)
| Column | Type | Null | Default | Meaning |
|---|---|---|---|---|
| S | | | | |
| number | INTEGER | NN | — | counter `sale` |
| device_code | TEXT | NULL | — | register code |
| shift_id / register_id / cashier_id / seller_id / customer_id | TEXT | NULL | — | **none has an FK** |
| status | TEXT | NN | — | `completed\|voided\|partially_returned\|returned\|held`. `held` is never written: parked carts live in SharedPreferences `pos.parked_carts.v1` (parked_carts.dart:67) |
| subtotal | INTEGER | NN | — | Σ gross (qty × unit_price) before discounts |
| discount_total | INTEGER | NN | 0 | Σ line discounts (auto + manual + allocated order discount + cash rounding) |
| total | INTEGER | NN | — | to pay = Σ line totals |
| cost_total | INTEGER | NN | 0 | Σ round(products.cost_price × qty) at sale time |
| vat_total | INTEGER | NN | 0 | Σ line VAT |
| paid_total | INTEGER | NN | 0 | always written = total (sale_service.dart:380) |
| change_due | INTEGER | NN | 0 | cash tendered − cash needed |
| bonus_earned | INTEGER | NN | 0 | |
| refunded_total | INTEGER | NN | 0 | **[cache][stat]** |
| promo_code | TEXT | NULL | — | |
| note | TEXT | NULL | — | |
| void_reason | TEXT | NULL | — | |

There are no fiscal columns (fiscal sign, OFD QR, fiscal module id), no currency and no branch/warehouse column.

### 1.20 `sale_items` (tables.dart:294-306)
`S`, `sale_id TEXT NN FK→sales`, `product_id TEXT NN FK→products`, `product_name TEXT NN` (snapshot), `qty REAL NN`, `returned_qty REAL NN DEFAULT 0` **[cache][stat]**, `unit_price INTEGER NN`, `unit_cost INTEGER NN DEFAULT 0`, `discount INTEGER NN DEFAULT 0` (line discount total), `total INTEGER NN` (= qty×price − discount), `vat_percent REAL NN DEFAULT 0`, `warranty_until INTEGER(dt) NULL`. There are no serial/IMEI, batch, marking code or variant columns.

### 1.21 `sale_payments` (tables.dart:309-318)
`S`, `sale_id TEXT NN FK→sales`, `method TEXT NN` (`cash|card|transfer|bonus|debt|gift_card`, sale_service.dart:13), `amount INTEGER NN` (applied amount; cash is net of change), `reference TEXT NULL` (gift card code / txn id), `gift_card_id TEXT NULL` (v6, no FK). There is no currency, account, terminal or acquirer column.

### 1.22 `returns` (tables.dart:320-331)
`S`, `number INTEGER NN` (counter `return`), `device_code TEXT NULL`, `sale_id TEXT NN FK→sales`, `shift_id TEXT NULL`, `user_id TEXT NULL`, `total INTEGER NN`, `refund_method TEXT NN` (`cash|card|transfer|debt|bonus`), `reason TEXT NULL`, `restock BOOL NN DEFAULT 1`. A return without a receipt (no `sale_id`) is impossible.

### 1.23 `return_items` (tables.dart:333-339)
`S`, `return_id TEXT NN FK→returns`, `sale_item_id TEXT NN FK→sale_items`, `product_id TEXT NN FK→products`, `qty REAL NN`, `amount INTEGER NN`.

### 1.24 `gift_cards` (tables.dart:342-350)
`S`, `code TEXT NN` (UNIQUE, also over deleted rows), `initial_amount INTEGER NN`, `balance INTEGER NN` **[cache][stat]**, `status TEXT NN DEFAULT 'active'` (`active|used|expired|blocked`; derived in part), `expires_at INTEGER(dt) NULL`, `sold_sale_id TEXT NULL` (→ gift_card_sales.id, no FK), `customer_id TEXT NULL`.

### 1.25 `gift_card_sales` — «Продажа сертификата №N» (tables.dart:355-372)
`S`, `number INTEGER NN` (counter `gift_sale`), `device_code TEXT NULL`, `gift_card_id TEXT NN FK→gift_cards`, `amount INTEGER NN` (nominal = Σ payments), `shift_id`, `register_id`, `cashier_id`, `customer_id` (TEXT NULL), `status TEXT NN DEFAULT 'completed'` (`completed|voided`), `change_due INTEGER NN DEFAULT 0`, `voided_at INTEGER(dt) NULL`, `voided_by TEXT NULL`, `void_shift_id TEXT NULL`, `void_reason TEXT NULL`, `note TEXT NULL`.

### 1.26 `gift_card_sale_payments` (tables.dart:376-381)
`S`, `sale_id TEXT NN FK→gift_card_sales`, `method TEXT NN` (`cash|card|transfer`), `amount INTEGER NN` (> 0, cash net of change), `reference TEXT NULL`.

### 1.27 `promotions` (tables.dart:386-398)
`S`, `name TEXT NN`, `type TEXT NN` (`percent_order|amount_order|percent_category|percent_product|buy_x_get_y|promo_code`), `value REAL NN` (percent or minor-unit amount), `target_id TEXT NULL` (category/product id, **one** target), `code TEXT NULL`, `min_order_total INTEGER NN DEFAULT 0`, `buy_qty INTEGER NN DEFAULT 0`, `get_qty INTEGER NN DEFAULT 0`, `starts_at`/`ends_at INTEGER(dt) NULL`, `is_active BOOL NN DEFAULT 1`. There is no scope by branch, customer group, weekday or time of day.

### 1.28 `inventory_counts` (tables.dart:401-409)
`S`, `number INTEGER NN` (counter `inventory`), `device_code TEXT NULL`, `status TEXT NN DEFAULT 'draft'` (`draft|completed|cancelled`), `user_id`, `note`, `completed_at INTEGER(dt) NULL`. There is no warehouse/zone column.

### 1.29 `inventory_count_items` (tables.dart:411-417)
`S`, `count_id TEXT NN FK→inventory_counts`, `product_id TEXT NN FK→products`, `expected_qty REAL NN`, `counted_qty REAL NULL`, `unit_cost INTEGER NN DEFAULT 0`.

### 1.30 `warranty_claims` (tables.dart:421-433)
`S`, `number INTEGER NN` (counter `warranty`), `device_code TEXT NULL`, `sale_item_id`, `product_id`, `customer_id` (TEXT NULL, no FK), `serial_number TEXT NULL` (**the only serial number in the schema**: free text typed into the claim), `problem TEXT NN`, `status TEXT NN DEFAULT 'received'` (`received|in_repair|replaced|refunded|rejected|returned_to_client`), `resolution TEXT NULL`, `user_id TEXT NULL`.

### 1.31 `notifications` → `AppNotification` (tables.dart:438-445) — LOCAL
`S`, `kind TEXT NN` (`low_stock|debt_due|birthday|shift|system|task`), `title TEXT NN`, `body TEXT NULL`, `ref_type TEXT NULL` (e.g. `customer`, `sync_conflict`), `ref_id TEXT NULL`, `is_read BOOL NN DEFAULT 0`. It has SyncColumns but is local-only.

### 1.32 `audit_log` → `AuditEntry` (tables.dart:449-457) — LOCAL
`seq INTEGER PK AUTOINCREMENT`, `at INTEGER(dt) NN DEFAULT now`, `user_id TEXT NULL`, `action TEXT NN`, `entity TEXT NULL`, `entity_id TEXT NULL`, `details TEXT NULL`. There are no SyncColumns (no UUID), so the table cannot be synced as it is. Actions written in code: `auth.approve_fail auth.fail auth.login auth.pin_conflict backup.* bonus.adjust cash.<kind> category.delete customer.create/delete/terms data.export debt.payment discount.approve discount.override gift_card.sell gift_card.void_sale inventory.complete pos.cart_clear pos.price_edit product.barcode_generate product.bulk_category product.bulk_price product.cost product.create/delete/import/price/update promotion.* receipt.post receipt.reverse register.bind_device register.delete sale.discount sale.return sale.void settings.change shift.open shift.close stock.adjust stock.writeoff supplier.delete time.clock_in user.create/deactivate/pin_change/update` (plus supplier payment actions in supplier_service.dart:152/218/244).

### 1.33 `sync_outbox` (tables.dart:472-479) — LOCAL
`seq INTEGER PK AUTOINCREMENT`, `entity TEXT NN` (table name), `entity_id TEXT NN` (row id or settings key), `op TEXT NN` (`upsert|stat|delete`), `at INTEGER NN DEFAULT <sqlNowMs>` (epoch ms), `synced_at INTEGER(dt) NULL`. Written **only by triggers**.

### 1.34 `counters` (tables.dart:531-536) — LOCAL
`name TEXT PK`, `value INTEGER NN`. See §5.

### 1.35 `sync_flags` → `SyncFlag` (tables.dart:486-491) — LOCAL
`id INTEGER PK DEFAULT 1`, `applying INTEGER NN DEFAULT 0`. A one-row flag. When `applying = 1` the triggers write nothing (`withSyncSuppressed`, database.dart:473-484).

### 1.36 `sync_state` → `SyncStateEntry` (tables.dart:496-501) — LOCAL
`key TEXT PK`, `value TEXT NN`. Keys: §4.3.

### 1.37 `sync_row_versions` → `SyncRowVersion` (tables.dart:506-513) — LOCAL
`entity TEXT NN`, `entity_id TEXT NN`, `version INTEGER NN` (HLC), `device_id TEXT NN`; **PK (entity, entity_id)**.

### 1.38 `sync_conflicts` → `SyncConflict` (tables.dart:520-528) — LOCAL
`id INTEGER PK AUTOINCREMENT`, `at INTEGER(dt) NN DEFAULT now`, `kind TEXT NN`, `entity TEXT NULL`, `entity_id TEXT NULL`, `details TEXT NULL` (language-neutral payload), `resolved BOOL NN DEFAULT 0`. Kinds (sync_service.dart:159-197 plus aggregates.dart): `unique_barcode, unique_card, unique_gift_code, negative_stock, negative_gift_balance, negative_bonus, unique_number, void_return, over_return, identity, double_void, rejected, void_redeem, join_users, normalize`.

### 1.39 Indexes (complete)
Primary keys are listed per table above. Every other index:

| Index | Definition | Added |
|---|---|---|
| ux_products_barcode | UNIQUE products(barcode) WHERE barcode IS NOT NULL AND deleted_at IS NULL | v1 |
| ix_products_name / ix_products_sku / ix_products_category | products(name) / (sku) / (category_id) | v1 |
| ix_stock_mov_product | stock_movements(product_id, created_at) | v1 |
| ix_stock_mov_type | stock_movements(type, created_at) | v2 |
| ix_sales_created / ix_sales_shift / ix_sales_customer | sales(created_at) / (shift_id) / (customer_id) | v1 |
| ix_sales_status_created | sales(status, created_at) | v2 |
| **ux_sales_number** | UNIQUE sales(ifnull(device_code,''), number) | v1 (number only), v5 (code+number) |
| ix_sale_items_sale / ix_sale_items_product | sale_items(sale_id) / (product_id) | v1 |
| ix_sale_payments_sale | sale_payments(sale_id) | v1 |
| ix_sale_payments_gift_card | sale_payments(gift_card_id) WHERE method='gift_card' | v6 |
| ix_sale_payments_gift_ref | sale_payments(reference) WHERE method='gift_card' | v6 |
| ix_customers_phone | customers(phone) | v1 |
| ux_customers_card | UNIQUE customers(card_number) WHERE card_number IS NOT NULL AND deleted_at IS NULL | v1 |
| ix_ledger_customer | customer_ledger(customer_id, created_at) | v1 |
| ix_ledger_kind | customer_ledger(kind, customer_id, created_at) | v2 |
| ux_gift_code | UNIQUE gift_cards(code) (deleted rows included) | v1 |
| ix_cash_mov_shift | cash_movements(shift_id) | v1 |
| ix_returns_sale / ix_returns_shift | returns(sale_id) / (shift_id) | v1/v2 |
| ix_return_items_return / ix_return_items_sale_item | return_items(return_id) / (sale_item_id) | v2 / v6 |
| ix_audit_at | audit_log(at) | v2 |
| ix_goods_receipts_created / _supplier / _order | goods_receipts(created_at) / (supplier_id) / (order_id) | v3 |
| ix_goods_receipt_items_receipt / _order_item | goods_receipt_items(receipt_id) / (order_item_id) | v3 / v6 |
| ix_supplier_ledger_supplier | supplier_ledger(supplier_id, created_at) | v3 |
| ix_gift_sales_shift / _void_shift / _created / _card | gift_card_sales(shift_id) / (void_shift_id) / (created_at) / (gift_card_id) | v4 |
| **ux_gift_sales_number** | UNIQUE gift_card_sales(ifnull(device_code,''), number) | v4/v5 |
| ix_gift_sale_payments_sale | gift_card_sale_payments(sale_id) | v4 |
| ix_sync_outbox_entity | sync_outbox(entity, entity_id, synced_at) | v6 |
| ix_{returns,shifts,goods_receipts,purchase_orders,inventory_counts,warranty_claims}_code_number | NON-unique (ifnull(device_code,''), number) | v6 |

Sources: `_indexes` database.dart:316-355, `_syncIndexes` :277-291, `_numberIndexes` :243-252.
Missing indexes worth noting: `customer_ledger(shift_id)`, `supplier_payments(shift_id)`, `gift_cards(customer_id)`, `sales(cashier_id/seller_id)`, `stock_movements(ref_type, ref_id)` (counts_tab.dart:281 queries by ref_type+ref_id with no index). There is no FTS (PROJECT_STATUS roadmap item 5).

### 1.40 Foreign keys (complete, from database.g.dart)
work_sessions.user_id→users · products.category_id→categories · stock_movements.product_id→products · customer_ledger.customer_id→customers · purchase_orders.supplier_id→suppliers · purchase_order_items.order_id→purchase_orders, .product_id→products · supplier_payments.supplier_id→suppliers · goods_receipt_items.receipt_id→goods_receipts, .product_id→products · supplier_ledger.supplier_id→suppliers · shifts.opened_by→users · cash_movements.shift_id→shifts · sale_items.sale_id→sales, .product_id→products · sale_payments.sale_id→sales · returns.sale_id→sales · return_items.return_id→returns, .sale_item_id→sale_items, .product_id→products · gift_card_sales.gift_card_id→gift_cards · gift_card_sale_payments.sale_id→gift_card_sales · inventory_count_items.count_id→inventory_counts, .product_id→products. **24 in total.**
**Without an FK** (TEXT references): categories.parent_id, products.supplier_id, every `*.user_id`, `*.shift_id` (except cash_movements), `*.register_id`, `sales.cashier_id/seller_id/customer_id`, goods_receipts.supplier_id/order_id, goods_receipt_items.order_item_id, supplier_payments.order_id, sale_payments.gift_card_id, gift_cards.sold_sale_id/customer_id, gift_card_sales.customer_id/void_shift_id, warranty_claims.*_id, shifts.closed_by, customer_ledger.shift_id. During sync, a child whose parent has not arrived yet is parked (`sync_state.parked`).

### 1.41 Migration history (database.dart:105-225)
`schemaVersion => 7`. `onCreate`: `createAll` + `_indexes` + `_installSync` (trigger DDL plus the `sync_flags` row). `onUpgrade`: each step runs in its own `transaction` and is idempotent (columns are added only when missing, `CREATE TABLE IF NOT EXISTS`, triggers dropped and re-created):
- **v2**: report indexes (the whole `_indexes` list is re-run at the end of every upgrade).
- **v3**: `goods_receipts`, `goods_receipt_items`, `supplier_ledger`; `supplier_payments.cancelled_at/cancel_reason`; `insertOpeningSupplierEntries` (an `opening` ledger row for every non-zero balance, database.dart:32-54).
- **v4**: `gift_card_sales`, `gift_card_sale_payments` (no back-fill; `soldSaleId = null`).
- **v5**: the 4 sync tables; `device_code` on 8 numbered tables; `sync_outbox.at` × 1000 (seconds → ms); the number indexes rebuilt as (code, number); v6 columns; triggers; `SyncAggregates.normalize` (cache == Σ ledger difference rows, plus opening receipts for order lines received before v3).
- **v6**: `sale_payments.gift_card_id`, `purchase_orders.lines_rev`, `purchase_order_items.lines_rev` plus sync indexes; triggers re-created (user/stat split).
- **v7**: triggers re-created (users' login bookkeeping becomes stat columns). No DDL change to tables.
- `beforeOpen`: `PRAGMA foreign_keys = ON`, `_syncIndexes`, `pruneUnconnectedOutbox()` (deletes unsynced outbox rows when `sync_state.store_id` is absent), WAL.

The README rule (PROJECT_STATUS.md:13): a schema change means `dart run build_runner build -d --force-jit` plus a `schemaVersion` bump plus a step in `onUpgrade`.

### 1.42 Other helpers in `AppDatabase` (database.dart:357-484)
`numberedDocumentTables` (:360), `nextNumber(name)` (:380), `getSetting/setSetting/watchSettings` (:400-411), `audit(action, …)` (:413; an insert into audit_log with no transaction of its own), `markDirty(...)`: a **no-op since v5** that is kept for API compatibility (:430-432); the triggers capture every write. `deviceCode()` (:436), `ownShiftsSettingKey = 'sync_own_shifts'` and `parseOwnShifts` (:446-450), `currentShiftQuery(code, ownShifts, registerId:)` (:455-466), `withSyncSuppressed` (:473), `pruneUnconnectedOutbox` (:299), `syncTableColumns` (:236).

---

## 2. Classification: synced vs local, journals vs caches vs master data

### 2.1 Sync membership (sync_tables.dart)
- **Synced (29 tables + settings)**, `syncedTables` (sync_tables.dart:12-42, in FK-safe order): users, work_sessions, registers, categories, products, stock_movements, customers, customer_ledger, suppliers, purchase_orders, purchase_order_items, supplier_payments, goods_receipts, goods_receipt_items, supplier_ledger, shifts, cash_movements, sales, sale_items, sale_payments, returns, return_items, gift_cards, gift_card_sales, gift_card_sale_payments, promotions, inventory_counts, inventory_count_items, warranty_claims. `settings` is synced by key except local keys (sync_tables.dart:44-46, 161-179).
- **Local-only (8)**, `localOnlyTables` (sync_tables.dart:50-59): sync_outbox, sync_flags, sync_state, sync_row_versions, sync_conflicts, counters, notifications, audit_log.
- Triggers: `trg_sync_<table>_{ins,upd,upds,del}` (`upds` only for statColumns tables), all guarded by `COALESCE((SELECT applying FROM sync_flags WHERE id=1),0)=0` (sync_tables.dart:194, 242-271). An UPDATE that changes a user column writes `upsert`. One that changes a stat column (or only `updated_at`) writes `stat`. One that changes both writes both.
- Cloud shape (D-026, firestore.rules): `stores/{storeId}` {name, environment test|production, createdBy, createdAt, nextSeq, nextCode, hasData}; `/members/{uid}` {role: 'owner' only, addedAt}; `/devices/{deviceId}` {code `^[A-Z]{1,4}$`, name, createdAt, lastSeenAt}; `/codes/{code}` {deviceId}; `/changes/{changeId}` {seq, deviceId, entity, entityId, op upsert|delete, version, payload (JSON string), receivedAt}, which is append-only. `users/{uid}/stores/{storeId}` is an index. Every member has full access (rules lines 7-10).

### 2.2 Role of each table
| Role | Tables |
|---|---|
| **Master data** (edited by people, LWW per row, user part) | users, registers, categories, products, customers, suppliers, promotions, gift_cards (code/expiry/customer), settings |
| **Document headers** (numbered, with status) | sales, returns, shifts, goods_receipts, gift_card_sales, purchase_orders, inventory_counts, warranty_claims |
| **Document lines** | sale_items, sale_payments, return_items, goods_receipt_items, gift_card_sale_payments, purchase_order_items, inventory_count_items |
| **Journals / ledgers** (immutable, source of truth) | stock_movements, customer_ledger, supplier_ledger, cash_movements; supplier_payments are *cancel-not-delete*; audit_log (local, immutable by convention) |
| **Append-only for sync** (`appendOnlyTables`, sync_tables.dart:65-75) | stock_movements, customer_ledger, supplier_ledger, sale_items, sale_payments, return_items, gift_card_sale_payments, cash_movements, goods_receipt_items |
| **Cache columns** (`cachedColumns`, sync_tables.dart:81-90) | products.stock_qty · customers.debt_balance, bonus_balance · suppliers.balance · gift_cards.balance · purchase_orders.paid · purchase_order_items.received_qty · sales.refunded_total · sale_items.returned_qty |
| **Stat columns** (`statColumns`, :105-115) | caches above + users.last_login_at, failed_pin_attempts, locked_until · products.cost_price · customers.total_spent, visits, last_visit_at · purchase_orders.received_at |
| **Stat-range statuses** (`statStatuses`, :120-124) | gift_cards active↔used; sales completed↔partially_returned↔returned; purchase_orders ordered↔received |
| **Sticky statuses** (`stickyStatus`, :130-138) | sales `voided`; gift_card_sales `voided`; goods_receipts `reversed`; inventory_counts `completed`. Once set on any register they win regardless of version |
| **Initial status** (`initialStatus`, :146) | purchase_orders `draft`, inventory_counts `draft`: an edit made in draft never overrides a row that has left draft |
| **Sync bookkeeping** (local) | sync_outbox, sync_flags, sync_state, sync_row_versions, sync_conflicts, counters |
| **Per-device** | notifications, audit_log |

### 2.3 Idempotent one-time effects (`effectId`, UUID v5)
| kind | source | written by |
|---|---|---|
| `receipt_reversal` | goods_receipt_items.id (stock move) and goods_receipts.id (supplier ledger) | receipt_service.dart:250, :319 |
| `inventory_count` | inventory_count_items.id | stock_service.dart:178-186 |
| `payment_cancel` | supplier_payments.id | supplier_service.dart:199 |
| `warranty_replacement` | warranty_claims.id | warranty_repository.dart:286 |

If the effect row already exists, the services throw `BusinessException(code: 'effect_done')` (stock_service.dart:31-36, supplier_service.dart:55-60).

---

## 3. Invariants and where they are enforced

### 3.1 Cache == derived (aggregates.dart:7-19). Rows with `deleted_at IS NULL` only.
| Cache | Formula | Maintained by (single register) |
|---|---|---|
| products.stock_qty | `Qty.round(Σ stock_movements.qty)` per product | `StockService.move` (stock_service.dart:19-66): update cache plus insert movement in the same call |
| customers.debt_balance | Σ customer_ledger.amount, kind ∈ {debt_sale, debt_payment, debt_adjust} | SaleService.checkout/returnItems/voidSale; CustomerService.payDebt |
| customers.bonus_balance | Σ amount, kind ∈ {bonus_earn, bonus_spend, bonus_adjust} | SaleService; CustomerService.adjustBonus |
| suppliers.balance | Σ supplier_ledger.amount | `SupplierLedgerService.post` (supplier_service.dart:36-80): the only writer |
| gift_cards.balance | 0 if its gift_card_sales doc is voided; else initial_amount − Σ sale_payments.amount (method gift_card, by gift_card_id, or by reference = code for pre-v6 rows) of non-voided sales | GiftCardService.sell/voidSale; SaleService.checkout/voidSale. Returns never refund to a card |
| gift_cards.status | voided sale → `blocked`; active/used → balance ≤ 0 ? `used` : `active`; expired/blocked kept | same |
| purchase_orders.paid | Σ supplier_payments.amount WHERE order_id AND cancelled_at IS NULL | SupplierLedgerService.pay/cancelPayment |
| purchase_order_items.received_qty | `Qty.round(Σ goods_receipt_items.qty)` of **posted** receipts by order_item_id | PurchasingRepo.receiveOrderDoc (+), ReceiptService.reverse (−) |
| sale_items.returned_qty | sale voided → qty; else Qty.round(Σ return_items.qty) | SaleService.returnItems/voidSale |
| sales.refunded_total | sale voided → total; else Σ returns.total | same |
| sales.status | voided/held kept; no return lines → completed; every line fully returned → returned; else partially_returned | same |

**Enforcement layers:**
1. Domain services keep the cache and the journal in one transaction (D-005/D-007/D-021). The DB has no trigger or CHECK for any of these.
2. `SyncAggregates.verifyAll(db)` is a read-only check, run from Settings → Sync «Проверка целостности» (sync_section.dart:404) and in tests.
3. `SyncAggregates.recompute(db, touched)` runs after every applied remote batch (sync_service.dart:1502), with triggers suppressed. Caches are derived on each device and never pushed.
4. `SyncAggregates.normalize(db)` runs in the v5 migration (database.dart:184). Ledger-backed mismatches get a difference row («Начальный остаток (синхронизация)», refType `sync`). Other mismatches go to `sync_conflicts(kind='normalize')`.

**Weakened invariant:** "balance == last balance_after" (D-021) **no longer holds** with multiple registers. Only "cache == Σ amount" holds (D-025). `qty_after` and `balance_after` are the view of the register that wrote the row.

**Not derivable (LWW, known limitation):** products.cost_price and products.price; customers.total_spent, visits, last_visit_at (clamped at 0, can lose concurrent increments); purchase_orders.status/total/received_at; goods_receipts.total; shifts.expected_cash (aggregates.dart:21-36).

### 3.2 Document arithmetic (service-only, no DB constraint)
- **Line pricing** (pricing.dart:66-107): `gross = qty × unitPrice`; `discount = autoDiscount + manualDiscount + orderDiscount`; `line.total = gross − discount`; `line.vat = vat% ≤ 0 ? 0 : round(total × vat% / (100 + vat%))` (prices include VAT). `sales.subtotal = Σ gross`, `discount_total = Σ discount`, `total = Σ line.total`, `vat_total = Σ vat`.
- **Discount policy** (D-008): the best auto discount, no stacking; manual discount on top, limited to `users.max_discount_percent` (manual part = discount with manual − discount without, checked `pct ≤ limit + 0.01`, sale_service.dart:256-279); the order discount is spread over lines pro-rata; cash rounding (D-015) applies only when everything is paid in cash, rounds DOWN, and is spread as an order discount.
- **Payments** (sale_service.dart:290-308, 428-443): `nonCash ≤ total`; `cashNeeded = total − nonCash`; `cashTendered ≥ cashNeeded`; `change = cashTendered − cashNeeded`; the stored cash payment = cashNeeded, so **Σ sale_payments.amount = sales.total** and `paid_total = total`.
- **Cost:** `cost_total = Σ round(costPrice × qty)` (sale_service.dart:358-359).
- **Bonus:** `bonusEarned = percent(max(0, total − bonusPay), loyalty_earn_percent)` when a customer is set and loyalty is on; `bonusPay ≤ bonus_balance` and `≤ percent(total, loyalty_max_redeem_percent)` (sale_service.dart:310-324, 360-363).
- **Credit:** `debt_limit > 0 ⇒ debt_balance + debtPay ≤ debt_limit`; `debt_limit = 0` with `debt_requires_limit = '1'` ⇒ refuse (sale_service.dart:326-336). Debt payments cannot exceed the balance (customer_service.dart:24).
- **Partial return** (sale_service.dart:541-556): `cumulative = isLast ? line.total : round(line.total × (returned + q) / qty)`; `amount = max(0, min(line.total − alreadyRefunded, cumulative − alreadyRefunded))`. The return period is `return_days` (default 14; 0 = unlimited). Void is allowed only without returns and only in the same shift (D-009).
- **Weighted average cost on receipt** (stock_service.dart:82-85): `oldQty = max(0, stock)`; `newCost = round((cost × oldQty + unitCost × qty) / (oldQty + qty))`. **On reversal** (receipt_service.dart:261-263): `value = cost × stock − unitCost × qty`; `newCost = (rest > 0 && value > 0) ? round(value / rest) : cost`; the retail price is restored to `old_price` if it is still `new_price`.
- **Receipt total:** `Σ round(qty × unitCost)` (receipt_service.dart:33, :131). It posts `supplier_ledger(kind=receipt, +total)`.
- **Expected cash** (shift_service.dart:78-86, D-010): `opening_cash + cashSales − cashRefunds + payIn − (pay_out + expense + collection) + debtCollectedCash − supplierCashPaid + (giftSales.cash − giftRefunds.cash)`. Non-cash outflows (`pay_out`, `expense`, `collection`) need `amount ≤ expectedCash` (shift_service.dart:146-151).
- **Negative stock:** refused only when `enforce: true` (sale, write-off, receipt reversal) and `!product.allow_negative_stock` and setting `allow_negative_stock != '1'` (stock_service.dart:41-47). Returns, inventory and adjustments are not enforced. With sync, an oversell becomes a `negative_stock` conflict, not a block.
- **Gift card sale:** `amount = Σ gift_card_sale_payments.amount`; this is an advance, not revenue (D-023).

### 3.3 Uniqueness
| Rule | Enforced by |
|---|---|
| products.barcode unique among live rows | partial UNIQUE index; sync resolves collisions (`unique_barcode`) |
| customers.card_number unique among live rows | partial UNIQUE index (`unique_card`) |
| gift_cards.code unique (all rows) | UNIQUE index (`unique_gift_code`) |
| (device_code, number) unique | UNIQUE for sales and gift_card_sales; **plain index plus a sync-time check** for returns, shifts, goods_receipts, purchase_orders, inventory_counts, warranty_claims (`unique_number`) |
| PIN unique among active users | AuthService only (salted hashes cannot be compared across registers) |
| sku, phone, supplier name, category name, register name | **not unique** in the DB (register name is case-insensitive unique in the UI validator, settings_logic.dart:529) |

### 3.4 Other rules
- A deleted supplier must have balance 0. `post` refuses any kind except `opening` (supplier_service.dart:49-54).
- A cash supplier payment or cash debt payment needs an open shift. A sale needs an open shift unless `require_shift = '0'`.
- Currency cannot change after the first sale (D-004; atomic check in settings_logic.dart around line 440).
- Gift card sale: always needs an open shift; a void needs an unused card (balance = nominal).

---

## 4. Settings keys

### 4.1 Store settings in the `settings` table (synced to every register of the store)
| Key | Default (setup wizard, setup_screen.dart:52-68) | Meaning / reader |
|---|---|---|
| store_name | wizard input | receipts, PDFs (`SettingKeys.storeName`) |
| store_address / store_phone / store_tax_id | wizard input | printed headers; tax id: 9-14 digits (validateTaxId) |
| receipt_footer | localized default | receipt footer, ≤ 300 chars, < 6 lines |
| receipt_locale | wizard UI language | language of printed documents (D-024; providers.dart:147) |
| currency_code / currency_symbol / currency_decimals / currency_symbol_before | UZS / сум / 0 / 0 | `CurrencyConfig.fromSettings` (money.dart:29-34). Presets: UZS, TJS, KZT, KGS, RUB, USD |
| default_vat_percent | (unset) | VAT for new products (product_logic.dart:649) |
| require_shift | '1' | sale needs an open shift (`!= '0'` means on) |
| allow_negative_stock | '0' | global negative stock |
| return_days | '14' | return period, 0 = unlimited |
| debt_requires_limit | (unset) | '1': selling on credit needs debt_limit > 0 |
| pos_banknotes | (unset) | quick-tender buttons, minor units, comma-separated. Reset on currency change |
| cash_rounding | (unset/'none') | step in minor units or `none`. Reset on currency change |
| loyalty_enabled / loyalty_earn_percent / loyalty_max_redeem_percent | '0' / '2' / '50' (code fallback 100) | bonus program (sale_service.dart:117-120) |
| demo_mode | '0'/'1' | demo data marker (D-013). **Synced** (not in the local list) |
| gift_quick_nominals | (unset) | quick nominal buttons (gift_sale_dialog.dart:25); no settings screen |
| gift_receipt_note | (unset ≠ '0') | gift slip note on/off (gift_receipt.dart:123); no settings screen |
| reorder_target_days | (unset) | auto-reorder horizon (reorder_tab.dart:16) |

Every settings change through the UI goes via `saveSettings` → audit `settings.change` "key: old → new" (settings_logic.dart:398-418).

### 4.2 Device-local keys in the `settings` table (never synced; `isLocalSettingKey`, sync_tables.dart:161-179)
Exact keys: `register_id` (reserved; the real value is in SharedPreferences), `device_code` (register code `A`, `B`… assigned by the server), `setup_done`, `installed_at` (ISO-8601; trial start), `theme_mode` (system|light|dark), `receipt_width_mm` ('58'|'80'), `auto_print_receipt`, `auto_backup_daily`, `last_backup_at`.
Prefixes: `sync_` (e.g. `sync_own_shifts`: comma-separated open shift ids kept as own after a code change, database.dart:446), `ui_`, `printer_`, `hw_`, `backup_`.

### 4.3 `sync_state` keys (local, `SyncKeys`, sync_service.dart:58-103)
`device_id, hlc, pull_cursor, store_id, store_name, store_env, connected, fb_project_id, fb_api_key, refresh_token, email, last_push_at, last_pull_at, last_sync_at, last_error, push_inflight, join_pending, parked (JSON of changes waiting for parents), pending_store, reidentify_pending, join_local_users`.

### 4.4 Outside the DB (SharedPreferences)
`register_id` (device ↔ register binding), `ui_locale` (UI language), `pos.parked_carts.v1` (parked/held carts).

### 4.5 Settings that do not exist (although PROJECT_STATUS mentions "срок долга")
The debt term is **not a setting**. It is a choice in the payment dialog (7/14/30 days or a date, default 14, payment_dialog.dart:112-115), stored as `customer_ledger.due_date`. The PO "partial" status is display-only.

---

## 5. Document numbering and counters

- The `counters(name PK, value)` table is local-only, so every database file numbers on its own.
- `nextNumber(name)` (database.dart:380-398): `next = counters[name] + 1`. If `name` is a numbered document table **and** `device_code` is set: `next = max(next, MAX(number) of rows with that device_code + 1)`. Then upsert the counter. It must be called inside the document's transaction.
- Counter names → tables (`numberedDocumentTables`, database.dart:360-369) and callers:

| Counter | Table | Caller |
|---|---|---|
| sale | sales | sale_service.dart:357 |
| return | returns | sale_service.dart:604 |
| shift | shifts | shift_service.dart:116 |
| receipt | goods_receipts | receipt_service.dart:128; aggregates.dart:308 (opening receipts) |
| gift_sale | gift_card_sales | gift_card_service.dart:222 |
| po | purchase_orders | purchasing_logic.dart:678 |
| inventory | inventory_counts | inventory_logic.dart:551 |
| warranty | warranty_claims | warranty_repository.dart:222 |

- Display: `docNo(number, code)` → `15` (sync off) or `A-15` (doc_number.dart:5-8); search parses `15`, `№15`, `A-15`, `a15`, `AB-7` (code 1-3 letters).
- Register codes: allocated by the server (`stores/{id}.nextCode`, reserved in `codes/{code}`, pattern `^[A-Z]{1,4}$`). A restored backup or copied DB gets a new code (`reidentify_pending`); duplicates become `unique_number` conflicts and the newer one gets a suffixed code.
- **Limits:** numbering is per register code only. There is no series per branch, document type prefix, fiscal year reset or configurable format. **Un-numbered** money and stock events: supplier payments, customer debt payments (customer_ledger), cash movements (pay-in/out/expense/collection), write-offs and manual adjustments (stock_movements only, with no document header), price changes, bonus adjustments.

---

## 6. Structural limits for multi-tenant / multi-branch / multi-warehouse (gap analysis)

Overall: **one SQLite file = one store = one stock location = one currency = one price per product**. The cloud copy is a full replica of all 29 tables, an append-only change log per store (`stores/{storeId}/changes`) with a global `seq`. Every register pulls everything; there is no partitioning.

| # | Capability | Status | Evidence | What blocks it |
|---|---|---|---|---|
| 6.1 | **Organizations / tenants (enterprise)** | MISSING | No org/tenant/company table; no `org_id`/`store_id` column on any row. The tenant exists only in the cloud (`stores/{storeId}`) and locally as `sync_state.store_id`. The store profile is flat settings keys | Every table needs a tenant key, or a strict one-DB-per-tenant rule plus an org layer above stores. No company legal details table (multiple legal entities, VAT payer status) |
| 6.2 | **Branches** | MISSING | No `branches` table. `registers` has only name/is_active. `settings` are store-global. Users, promotions, prices and shifts carry no branch. `device_code` is per register, not per branch | Branch-scoped settings, users, permissions, reports, numbering; replication filtered by branch (today every register receives all data of the store) |
| 6.3 | **Multiple warehouses / stock per location** | MISSING | `products.stock_qty` is a single scalar (tables.dart:84). `stock_movements` has no location column (tables.dart:95-107). `StockService.move` updates the one cache. Inventory counts, receipts, write-offs and sales carry no warehouse. `min_stock` is single | Needs `warehouses` (+ register→warehouse), `stock_movements.warehouse_id`, a per-(product, warehouse[, variant, batch]) balance cache, and a rewrite of `SyncAggregates._stock` and all reports |
| 6.4 | **Transfers between warehouses/branches** | MISSING | Type `transfer` appears only in a comment (tables.dart:93-94) and a UI label (inventory_logic.dart:29); nothing writes it. No transfer document, no in-transit state | Transfer document (send/receive, discrepancies), in-transit stock, numbering |
| 6.5 | **Variants (size/colour matrix)** | MISSING | `products` is flat: one `sku`, one `barcode` (unique), no parent/model, no attribute tables, no multiple barcodes per item, no packaging/unit conversion (`unit` is a text code; `pack` has no factor) | Product model / variant (SKU) split; attributes and values; barcode table; stock, prices and lines at variant level |
| 6.6 | **Serial numbers / IMEI** | MISSING (only a free-text trace) | The only serial is `warranty_claims.serial_number` TEXT NULL (tables.dart:428), typed at claim time. `products.warranty_months` → `sale_items.warranty_until` gives warranty by date only. No serial registry; no serial on receipt/sale/return lines; no uniqueness; no per-unit status (in stock/sold/returned/defective) | Serial/IMEI table linked to receipt line, sale line, return line, warranty and warehouse; scan-to-sell; dual IMEI |
| 6.7 | **Batches / lots / expiry** | MISSING | No batch table. `goods_receipt_items` has no lot/expiry/manufacture date. Movements carry no batch. The only expiry in the schema is `gift_cards.expires_at` | Batch entity with expiry, FEFO picking, expiry alerts (the `notifications.kind` list has no `expiry`), write-off of expired goods, batch-level cost |
| 6.8 | **Weighted goods** | PARTIAL | Qty REAL rounded to 3 decimals; units kg/g/l/m; fractional input for kg, l, m only (`g` is treated as integer, money.dart:145). EAN-13 in-store prefix `200` is used for generated barcodes (product_logic.dart:17) | No weight-embedded barcode parsing (prefix + PLU + weight/price), no PLU codes, no tare, no scale integration (roadmap: "весы") |
| 6.9 | **DataMatrix / marking codes (Asl Belgisi etc.)** | MISSING | No column or table for marking codes; nothing GS1-related beyond EAN-13 check digits | Per-unit code capture at receipt and sale, uniqueness, status reporting to the national system, link to fiscal receipt |
| 6.10 | **Price types (retail/wholesale/…) and price lists** | PARTIAL | `products.price` (retail, VAT incl.) + `products.wholesale_price` (nullable, **never used by the POS or the services**) + `cost_price`. Personal discount `customers.discount_percent`. Price history only via audit `product.price` and `goods_receipt_items.old_price/new_price` | `price_types` / `price_lists` (+ per branch, per customer group, validity dates), price-change documents, price used on a sale line by type, rounding rules per price type |
| 6.11 | **Multi-currency** | MISSING | A single store currency in settings (`currency_code/symbol/decimals/symbol_before`, money.dart:29-34) held in a global static `Money.currency`; no currency column on any money field; currency locked after the first sale (D-004) | Currency table, exchange-rate history, currency on prices, payments, supplier balances, customer debts and accounts; conversion and rounding rules; reporting currency. Critical for USD-priced goods (phones, electronics) |
| 6.12 | **Finance accounts & transfers** | MISSING | No accounts table. Money destinations are only method strings (`cash/card/transfer/bonus/debt/gift_card`) on payment rows. Cash exists only as a per-shift computed drawer (`expectedCash`). `cash_movements.collection` (инкассация) has no destination account. Card/transfer receipts and supplier non-cash payments touch no balance | Accounts (cash desks, safe, bank, card acquirer, e-wallets such as Payme/Click) with a ledger, inter-account transfers, opening balances, reconciliation, account per register/branch, currency per account |
| 6.13 | **Expense / income categories** | PARTIAL | `cash_movements.expense_category` free TEXT, values from a hard-coded Russian list `['Аренда','Зарплата','Хозтовары','Транспорт','Коммунальные','Прочее']` (shift_logic.dart:139). Only **cash** expenses **inside an open shift**. `pay_in` has no category | Category table (tree, income/expense), non-cash and non-shift expenses/incomes, link to accounts, P&L (today: gross profit only, `ShiftReport.grossProfit`) |
| 6.14 | **Credit sales / installments** | PARTIAL | Payment method `debt` → `customer_ledger(kind=debt_sale, due_date)`. One due date per sale; `customers.debt_limit`; `debt_payment` rows carry no ref to the sale (no allocation); overpayment/advance refused; notifications `debt_due` | Installment plan entity (schedule, down payment, interest/markup, penalties), per-installment status, allocation of payments to plans/sales, contract document, guarantor/ID details, customer advances/prepayments |
| 6.15 | **Supplier returns** | PARTIAL | Only a **full reversal** (сторно) of a goods receipt (`goods_receipts.status='reversed'`, ReceiptService.reverse), with stock, cost, price and supplier ledger undone. Supplier ledger `adjustment` is manual. Write-off has no supplier effect | Partial "return to supplier" document (lines, reason, supplier credit), number series |
| 6.16 | **Custom roles / permissions** | MISSING | `users.role` TEXT parsed into a fixed Dart `enum Role {owner, admin, manager, cashier, storekeeper}` with hard-coded `Perm` sets (21 perms, permissions.dart:27-89); an unknown role string becomes `cashier`. The cloud has only `members/{uid}.role == 'owner'` with full access (firestore.rules:96-97) | `roles` + `role_permissions` tables (synced), permission scope per branch/warehouse, per-user overrides; server-side enforcement (today RBAC is only in the registers' UI and services, and some checks are UI-only, e.g. `cashInOut` for cancelling a cash supplier payment, PROJECT_STATUS.md:71) |
| 6.17 | **Subscriptions / tariffs / entitlements / limits** | MISSING | Only `installed_at` + `trialPeriodDays = 30` placeholder (settings_logic.dart:15, :519-526) and a "subscription placeholder" card (about_section.dart:12). No license, no plan, no limits on registers/users/products/branches; Firebase self-registration cannot be disabled on Spark (D-026) | Tenant-level plan, entitlements, usage counters, enforcement offline (grace period), billing |
| 6.18 | **DREAM DEV Super Admin** | MISSING | Members are added by the Firebase project owner in the console (firestore.rules:16-17). There is no admin collection or backend | Platform-level tenant registry, support access, plan management, monitoring |
| 6.19 | **Business profiles (clothing / phones / grocery / pharmacy / building materials)** | MISSING | No profile setting and no feature flags beyond loyalty/negative stock/shift | Profile → enabled modules and fields (variants, IMEI, batches/expiry, weight, marking, units of measure with conversion) |
| 6.20 | **Hardware integrations** | MISSING (data side) | Only local keys `receipt_width_mm`, `auto_print_receipt`, and the reserved prefixes `printer_`, `hw_`. PDF/text receipts. No ESC/POS, cash drawer, scale or fiscal module (roadmap items 2-3) | Device registry per register (printer, scanner, scale, drawer, fiscal module/OFD), fiscal receipt fields on `sales`/`returns` |

### 6.21 Further structural limits a redesign must address
- **Audit is local only** (`audit_log` has an integer `seq`, no UUID, is not in `syncedTables`). Owners cannot see actions from other registers.
- **Full replication**: every register stores and pulls every row of every table of the store (`syncedTables`, single `pull_cursor`). This does not scale to many branches and offers no data isolation between branches.
- **LWW on non-derivable bookkeeping**: cost_price, customer statistics and PO status can lose concurrent updates (aggregates.dart:21-36). The server holds JSON payload strings with no server-side validation or business logic. Firestore rules only check envelope fields.
- **Timestamps are second-resolution INTEGERs** (no `build.yaml`). Ordering of same-second events depends on insert order.
- **Enumerations are unconstrained TEXT** (status, kind, method, type, role, unit): no CHECK, no lookup tables.
- **Many references have no FK** (§1.40), including all user/shift/register/customer references on sales.
- **Categories:** `parent_id` tree without FK or cycle protection. **Products:** a single `supplier_id` with no FK; no product↔supplier table (supplier SKU or price), no images, no kits/bundles, no services (only `track_stock = 0`), no production/assembly.
- **Customers:** groups only as comma-separated `tags`; no loyalty tiers; customer data is per store (no shared customer base across an organization's stores).
- **Promotions:** one `target_id`; no branch, segment or schedule scope.
- **Sales:** `held` status is defined but parked carts live in SharedPreferences (not synced); no customer orders, reservations, layaway or delivery; no fiscal data.
- **Tax:** only `vat_percent` per product, VAT included in price; no tax groups, no VAT-exclusive pricing, no excise.
- **Staff:** `sales_plan` and `commission_percent` on the user; `work_sessions` for time; no payroll and no branch assignment.
- **Units of measure:** a text code with no conversion table (buying in boxes and selling in pieces is impossible).
- **Inventory counts:** whole-store, with no zones or partial (category) counts per warehouse. A quantity entered offline after the count was completed elsewhere does not change stock (PROJECT_STATUS.md:87).
- **Shifts:** tied to `register_id` (TEXT, no FK) and to `device_code`; the cash drawer is the only "cash account".

### 6.22 What can be reused as-is for the new platform
- The ledger plus derived-cache pattern with `verifyAll`/`recompute` (aggregates.dart) generalises to per-(product, warehouse, variant, batch) stock and to finance-account ledgers.
- UUID text ids, soft delete, `created_at`/`updated_at` on every synced row; `effectId` for idempotent one-time effects; sticky/initial status rules; the user/stat split of rows.
- Document numbering with register codes `(device_code, number)` and the `nextNumber` max-guard.
- INTEGER minor-unit money and 3-decimal quantities (which will need a currency column next to every money field).
- Trigger-based change capture (`sync_tables.dart`) driven by one table list, so new tables only need to be added to `syncedTables`, `cachedColumns` and `statColumns`.
