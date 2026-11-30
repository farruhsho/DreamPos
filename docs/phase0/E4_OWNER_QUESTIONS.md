# Э4 — вопросы владельцу

Открытые вопросы этапа Э4 «Ядро проведения и права в сервисах». По каждому в коде вариант по умолчанию, который ничего не меняет для пользователя (кроме отмеченных). Отчёт этапа — PROJECT_STATUS.md, этап 10.


## OQ-I9 (invariants plan): negative customer debt after «refund to account»
- Context: SA §11.2 I-9 says customer debt is not negative «кроме явного аванса». v7 has no explicit advance marker.
  Today `SaleService.returnItems(refundMethod: 'debt')` lowers debt by the refund with no floor, so a customer
  who already paid can end with a negative debt (credit on account).
- Question: is a negative debt created by a return refunded to the customer's account an «explicit advance»
  (allowed), or should the return be capped / refunded otherwise?
- Default (behaviour-neutral, implemented only as the invariant check): yes, it is an advance. I-9 accepts a negative
  debt iff every ledger step into/deeper below 0 is `customer_ledger kind = debt_adjust, ref_type = 'return'`.
  No service behaviour changes.

## OQ-P1 (permissions plan): commands without an actor (`userId == null`)
- Context: ReceiptService, SupplierLedgerService, StockService, InventoryRepo, PurchasingRepo take `String? userId`;
  UI passes the session user (never null on guarded screens), many tests omit it. UR §11.2 requires an Actor.
- Question: refuse unattributed commands now, or later?
- Default (neutral, implemented): E4 treats null as `unattributed`, allowed; an architecture ratchet counts such call
  sites in lib/ (target 0 in lib/features); refused from E5.

## OQ-P2 (permissions plan): rights from the DB row vs the login snapshot
- Context: UI checks the role captured at login (`Session.can`). The service guard reads `users` in the transaction.
  They differ only if the role / is_active changed after login (other register via sync, or owner edit).
- Question: may the service refuse in that case (security fix, small visible change), or must it follow the session?
- Default (neutral, implemented): shadow mode — DB decision computed, session snapshot wins on disagreement, mismatch
  counted in memory; strict DB-only after an answer.

## OQ-P3 (permissions plan): closing a shift opened by another user
- Context: today any user with `openCloseShift` closes the register's current shift regardless of who opened it.
  UR maps `shift.close.other` only from `viewAllShifts` (cashier would lose it).
- Question: enforce `shift.close.other` (cashier can no longer close a colleague's shift), or grant it with
  `openCloseShift` in the legacy adapter?
- Default (neutral, implemented): E4 checks only `shift.close`; adapter keeps UR mapping; decide before v8 templates.

## OQ-P4 (permissions plan): manual-discount approver re-check and "PIN in the same command" (§22 #1)
- Context: the approver id travels in the cart (and in parked carts in SharedPreferences, surviving restart); the
  service checks only the approver's limit by id. ROADMAP §7.1 row 1 wants the service to re-check: active, has the
  right and limit, not the author, PIN verified in this command.
- Question: (a) may checkout refuse when the approver was deactivated/demoted/limit lowered after approving (parked
  cart restored later)? (b) must a restored parked cart ask the PIN again?
- Default: (a) yes, re-check active/right/limit/not-self (approver == checkout user just falls back to his own limit);
  (b) no — in-memory PIN grants are used when present, legacy approver id accepted until E5 `approval_requests`.
  (a) is a visible change only for stale approvals; not implemented before the answer if the parent requires strict
  neutrality.

## OQ-P5 (permissions plan): personal customer discount limit (§22 #9)
- Context: anyone with `editCustomers` (incl. cashier) can set a customer's personal discount up to 100 %; UR §10.2
  does not map `customers.discount.edit` at all.
- Question: cap it by the editor's `max_discount_percent` now (visible change) or keep until E11?
- Default (neutral, implemented): adapter gives `customers.discount.edit` to `editCustomers` with `max_pct = null`.

## OQ-P6 (permissions plan): service-side check of an edited POS price
- Context: only the UI checks `editPrices`; the service trusts `unitPrice`. Comparing with `products.price` would
  refuse carts whose catalogue price changed by sync after the line was added, and parked carts with a manager-edited
  price checked out by a cashier.
- Question: is the cart's `basePrice` + `priceEditedBy` (who edited) an acceptable basis for `pos.price.override`?
- Default (neutral, implemented): optional `basePrice`/`priceEditedBy` on CheckoutLine/CartLine (parked-cart JSON;
  old carts → not checked); service requires `pos.price.override` of `priceEditedBy ?? cashier` when
  `unitPrice != basePrice`.

## OQ-P7 (permissions plan): audit rows for denials and grants on v7
- Context: UR §3 wants `auth.denied` for every high/critical denial and `approval.granted/consumed`; on v7 a denial
  rolls back its transaction and new codes would appear in the staff audit screen.
- Question: write them in 1.x, or only with the v8 audit_log?
- Default (neutral, implemented): not written in E4 (switch exists, off); existing `discount.approve` /
  `discount.override` / `auth.approve_fail` unchanged.

## OQ-P8 (permissions plan): actor of the demo seed
- Context: if the seed moves onto module services in E4, it needs an actor; UR §11.2 limits `system` to a fixed
  rule table that has no `demo_seed`.
- Default (neutral): the seed acts as the existing owner user (owner holds `setup.demo.manage`); no new rule_code.

## OQ-P9 (permissions plan): scope of enforcement in E4
- Context: ROADMAP §7.1 row 1 names Sale/Receipt/SupplierLedger/Shift/Customer/GiftCard/Stock services. Other writers
  (settings functions, BackupService, StaffService, TimeClock, InventoryRepo/PurchasingRepo, data repos with trusted
  flags) also mutate. Settings need a key→right map first (reorder_tab writes settings under `purchasing`, setup
  screen writes before any user exists).
- Default: E4 enforces the 18 commands of the seven services (+ composite closeShiftWithCollection); the rest are
  listed in the guard-coverage ratchet and moved in their module stages (E8 catalog, E10/E11 customers, settings with
  M01/M02).

## OQ-P10 (permissions plan): subscription mask rows marked [РЕШЕНИЕ ВЛАДЕЛЬЦА]
- Context: SUB §3.3 / UR §2.6 rows ПР-СУБ-07 (K-8) and BL M23.8 p.15 await the owner. v7 has no subscription status
  (mask is pass-through, SUB-4/CMP-15).
- Default (neutral): implement the recommended variant (a) in the mask table; unreachable on v7.

## OQ-P11 (permissions plan): limit level 0 vs null on v7
- Context: ПР-U02: `0` = every action needs approval, `null` = unlimited. On v7 all limits are null except manual
  discount = users.max_discount_percent (0 for a new cashier = needs approver, exactly today's UI).
- Default (neutral): as stated; no other v7 limit is introduced before v8 roles.

## OQ-P12 (permissions plan): holes found by the §3.26 closure test of the legacy adapter
- Default: none known after reading; if the test finds a key whose dependency is not granted by the same role, the
  key is dropped from the legacy role only if no v7 command uses it, otherwise reported here before changing anything.

## Registries plan (plan_registries.md) — OQ-R1…R13. All defaults are behaviour-neutral.

## OQ-R1: BL error-number collisions and keyless rows
- Context: ERR-M22-010/020/021/022 are defined twice in BUSINESS_LOGIC (lines 2143-2146: doc_incomplete, attachment_too_large,
  attachment_type, comment_empty; lines 5509-5521: backup_corrupt, import_opening_after_ops, import_period_locked, import_running).
  65 BL ERR rows have no snake_case key (e.g. ERR-M04-014/015, ERR-M07-001..010, ERR-M07-042).
- Default: §0.7.4 keeps the numbers; the M22-data rows get the next free numbers in the registry (`renumbered_from`);
  keyless rows get a derived key (the code lib already emits, else snake_case of the ARB key). Doc back-port requested.

## OQ-R2: GL mirror prefix
- FIN §3.3.1 p.5 / lines 564, 1213 write `gl.void.<rule_code>`; BL (1895, 17473), CSI (3956) and DB §1.18 C-3 write `void.<kind>`.
- Default: `void.gl.<rule_code>` (DB C-3); FIN text is a tail to fix.

## OQ-R3: key kind vs row kind
- DB: `cadj.pay` money row keyed `effectKey('cost_adjustments', id, 'money', 0)`; receipt costs keyed `cost_money`/`cost_supplier`;
  warranty `warranty.out` keyed `replacement`.
- Default: registry keeps per-row `key_kind` exactly as DB writes it; no renaming.

## OQ-R4: `purchase` / `purchase_return` kinds
- BL §0.4.3 lists them under customer_ledger; DB customer_ledger has none; roadmap Э5 plans a `turnover` journal.
- Default: registered as pending journal `turnover` (stage E5), not generated as customer_ledger kinds.

## OQ-R5: colon inside `line_ref`
- DB §1.1 says an effect key has exactly 3 or 4 colons; the gift-card auto-fix key uses line_ref `fix:<yyyymmdd>` (4 colons, no sub).
- Default: allowed only for documented line_ref forms; doc wording to adjust.

## OQ-R6: retiring legacy error codes
- lib emits `throttle`, `barcode`, `shift` (supplier cash payout) where the registry key is too_many_attempts / barcode_taken / shift_required;
  7 test assertions pin these strings.
- Default: keep emitting them in Э4 (ratchet baseline); switch strings + tests together in the error-message stage (Э9).

## OQ-R7: audit-code test path
- UR §12.3 names `test/arch/audit_codes_test.dart`; the repo uses `test/architecture/` and the plan adds `test/registries/`.
- Default: test/registries/registry_usage_test.dart; UR path to update.

## OQ-R8: `discount.approve` / `discount.override` audit codes
- Catalog codes are `approval.granted` / `approval.consumed`; changing the written string changes Audit-tab labels and filters for new rows.
- Default: keep writing the legacy strings in Э4; switch with approvals (Э7), keeping labels for old rows.

## OQ-R9: subscription mask options (restates РВ ПР-СУБ-07 and BL M23.8 p.15)
- Default: option (a) stored as data; no effect on v7 (no subscription status locally, resolver treats org as active).

## OQ-R10: permission catalog placement
- Roadmap §3.1 says lib/modules/m03_access/domain/permissions.dart; UR §2.3 says lib/core/permissions/; E3 Q9 default keeps the catalog in core.
  M01/M05/M15/M22/M25 may not call M03 (architecture_rules.json), and M01 settings / M22 backup restore need permission keys.
- Default: generated catalog in lib/core/registries/permission_catalog.g.dart; Role/Perm stay in lib/core/permissions.dart.

## OQ-R11: `installment_plans.restructured`
- DB line 5002 has `restructured`; BL §0.3.3 lifecycle omits it. Default: DB wins; BL tail.

## OQ-R12: allow_manual for 1090/1180/2180
- FIN §15.2 proposes allow_manual = 0; DB §5.6.1 says 1. Default: follow DB until the v8 schema freeze (Э5).

## OQ-R13: `round_half_up` tails in BL
- BL 9734 (FX conversion), 12661, 14006, 15072, 15646, 15836, 17976-17978. Default: RND-2 (half away from zero, on |x|, sign after)
  everywhere; 9734 kept as a doc-test baseline until fixed. Money.percent is not switched in Э4 (RND-1 switch belongs to v8).

## OQ-E4-01 (engine plan): service calls without a user (userId == null)
- Context: tests and some call sites (stock dialogs via nullable session, ReceiptService.post without user) call services with no actor. Refusing them would break flows that work today.
- Default (implemented): such calls run as system actor `legacy_unattributed`, allowed without permission checks, counted in diagnostics; every UI call site passes the session user (test enforces). Tighten (refuse) in E5/E7.

## OQ-E4-02: PIN of the manager bound to the command on v7
- Context: roadmap §7.1 row 1 asks «PIN проверен в этой же команде». v7 has no approval_requests; the approver id lives in the cart and in parked carts (SharedPreferences) across restarts, so an in-memory PIN ticket would force re-approval after restart (visible change).
- Default (implemented): inside the transaction the service re-checks the approver (exists, active, ≠ cashier, has applyDiscount, limit higher than cashier, value within limit) with today's texts; PIN-bound grants come with approval_requests/approval_consumptions in E5.

## OQ-E4-03: sale void returns goods at the current average cost, not the sale cost
- Context: MM §5.2 p.1 calls this a defect (sale_service.dart:700-707). Fixing changes stock_movements.unit_cost of void rows (visible in the movements journal with cost rights).
- Default: keep v7 behaviour in 1.x; mirror at the original cost from v8 (flag build.posting_ek).

## OQ-E4-04: price override check in the service (pos.price.override)
- Context: the service trusts unitPrice; a check «unitPrice ≠ products.price needs editPrices» may refuse legitimate carts (price changed after the line was added, parked cart restored).
- Default: not checked in E4 (UI gate only, as today); decide with E9 (price lists). **Superseded:** OQ-P6 implemented a check of the editor, narrowed by OQ-E4-40.

## OQ-E4-05: inventory count posts absolute quantity (§22 #7)
- Default: E4 keeps absolute semantics (behaviour-neutral); the «difference from book at count time» fix is Э0/Э8 work (gate STK-1/STK-19).

## OQ-E4-06: X/Z and shift report ignore the `restock` flag (§22 #6)
- Default: not changed in E4 (visible report change); belongs to Э0.

## OQ-E4-07: registries (§3.1, «вход Э4») do not exist yet
- Default: E4 step 0 extracts them from DB/UR/SA/BL into docs/phase0/registries/*.json (no yaml dependency) with a generator and --check; owner/architect sign-off of the content.

## OQ-E4-08: audit codes
- Default: 1.x keeps today's audit action strings (labels in the staff audit screen); mapping to UR §12.3 codes is stored in the registry; renaming happens with the v8 audit_log (E5).

## OQ-E4-09: system actor rule codes beyond UR §11.2 p.4
- Default: add `legacy_unattributed`, `demo_seed` and actor type `bootstrap` (first owner while no owner exists) to the system-rules registry.

## OQ-E4-10: repeated void / receipt reversal / payment cancel / count completion
- Context: BL treats a repeat as idempotent success; today it is refused with a message (and nothing is written, so the DB hash does not change — I-3 holds).
- Default: keep the refusal in E4.

## OQ-E4-11: cart draft id (command id of the sale)
- Default: created with the first cart line, kept across payment retries, stored in the parked cart and kept on restore, regenerated after a successful sale or cart clear.

## OQ-E4-12: build.posting_ek on a v7 database
- Default: the app refuses to start (StateError) — the flag never runs on v7.

## OQ-E4-13: approver or cashier whose state changed after the approval
- Context: with the in-transaction re-check an approval given before the approver was deactivated / changed role / lowered limit is refused at checkout (today it passes). Locked users (PIN attempts) are NOT checked in E4 (a cashier locked after login keeps selling as today).
- Default: refuse with today's approver texts; user-lock check with the session model in E7.

## OQ-E4-14: `stock.receive` / `stock.receive.reverse` source
- Context: UR §10.2 derives them from `purchasing`; today receipts are also posted/reversed from the stock screen under `stockOps`. For all five v7 roles both rights coincide.
- Default: UR §10.2 as written + equivalence test per role; revisit if custom roles appear (v8).

## OQ-E4-15: closing a shift opened by another user (`shift.close.other`)
- Default: not checked in E4 (v7 shift belongs to the register); E7 with branch/role model.

## OQ-E4-16: domain events on v7
- Default: in-memory, after commit, at-most-once (no subscribers exist today); persistent outbox_events with retry from E5.

## OQ-E4-17 (FYI): engine folder
- Default: `lib/domain/posting/` (roadmap, MM §8.4, SA §2.6, BL §0.4.1; arch rule domain-root-no-upward already exists); module implementations in lib/modules/mNN_*/domain (D-029). Proposed decision D-030.

## OQ-E4-18: demo seed through module services
- Default: optional last E4 step with system actor `demo_seed`, shadow-compared; skipped if it risks the demo dataset.

## Registries implementation (commit "E4: registries ...") — OQ-R14…R16. Defaults implemented, behaviour-neutral.

## OQ-R14: `gift.redeem` vs `redeem` (gift card redemption key kind)
BUSINESS_LOGIC ОП‑M08 «Ключи эффектов» (lines ~9636, 9789, 10993) writes `EK('sales', id, 'gift.redeem', n)` and the
mirror `void.gift.redeem`; DATABASE_SCHEMA §5.3.15 `gift_card_ledger.kind` is `redeem` (`doc_type = sales`). Default: DB
wins (`redeem`); `gift.redeem` is recorded in `effect_kinds.json` `doc_variants` and accepted by the reconciliation test
until BL is corrected. Nothing writes either kind on v7.

## OQ-R15: `supplier_adjustments` missing from the part‑1 row of DB §5.0.3; `advance_release` / `order.fee` pending
DB §3.5.10 defines `supplier_adjustments` (BL keys `effectKey('supplier_adjustments', …, 'supplier', …)`), but the
«(часть 1)» row of the document-type registry §5.0.3 does not list it. Default: registry includes it with a note; doc
fix requested. `advance_release` (BL ПР‑БЛ3‑19) and `order.fee`/`customer.fee`/`installment.fee` (ПР‑БЛ3‑28) are
«ненормативно» in DB Прил. Б: registered as `pending` (no writer before the schema accepts them).

## OQ-R16 (FYI): conflict kind count
DB §5.10.7 has 77 kinds; `tool/doc_registry_check.py reg_conflicts` reports 78 because it counts the table header
cell `kind`. Harmless for its checks (check C needs an underscore); the Dart test skips the header. No decision needed.

## Permissions implementation (E4 permissions commit) — OQ-P13…P18. Defaults implemented, all neutral for the UI.

## OQ-P13: «П+Л» keys the actor lacks answer `approval_required`, and a grant can stand in for the key
- Context: UR §2.6: a missing key in mode «П+Л» (pos.void, pos.return.*, stock.writeoff, purchasing.payment, …) is
  "needs approval", not "forbidden". The guard follows it, so a cashier with a manager's PIN grant
  (`ApprovalService.verifyOnSite` → `CommandContext.approvalIds`) can void or return. No v7 screen passes
  `approvalIds` (the UI still hides these actions), so nothing changes for users.
- Question: should the POS offer "ask a manager" for void/return/write-off now (1.x) or only with `approval_requests` (E5)?
- Default: not wired in the UI; the capability is tested (RET-08, grants) and ready for E5.

## OQ-P14: approver lock on the legacy discount path
- Context: UR §6.2 p.2 wants the approver "not locked" at posting. On the v7 path (`discountApprovedBy` from the cart)
  the PIN was checked when the dialog ran; `locked_until` is set by wrong PINs and may appear later.
- Default (neutral): the legacy path re-checks active, rights, limit and "not the actor", but not the wrong-PIN lock;
  grants (PIN in the same command) check the lock too.

## OQ-P15: subscription mask
- Context: the plan wanted the full SUB §3.3 table in M19 now; the E4 task asked for a pass-through.
- Default: `EntitlementsPort` (lib/domain/posting) with `PassThroughEntitlements`, TODO(E14) for M19 `Entitlements`
  and the status table (OQ-P10 rows then).

## OQ-P16: actor of sync replay / restore / demo seed
- Context: OQ-P8 proposed the seeded owner for the seed; the E4 task asks for a system actor for replay, seed, restore.
- Default: `SystemRules.replay = {sync_replay, backup_restore, demo_seed}` pass the guard without checks, the
  UR §11.2 p.4(в) rule codes too (no limits/approvals), any other rule code is refused. None of the three calls a
  service on v7 (sync apply writes rows, restore swaps the file, the seed inserts rows); a test pins that sync apply
  consults no guard. The seed choice (system vs owner) is open for when the seed moves onto services.

## OQ-P17: edited POS price of carts parked before E4
- Context: `CartLine.priceEditedBy` is new (JSON field of parked carts, no schema change). Old parked carts have no
  editor, so the service cannot tell who edited the price.
- Default (neutral): such lines are not checked; new edits record the session user and checkout checks that user's
  `pos.price.override`.

## OQ-P18 (FYI): refusal texts name v7 permission labels
- Refusals say «Недостаточно прав: «Аннулирование чека»…» with the label of the v7 `Perm` that grants the key
  (the ПР‑211 labels); catalog keys without a v7 Perm show the key. Per-key display names come with the v8 roles UI.

## Engine core (E4, commit "posting engine core") — FYI only, defaults implemented

- **OQ-E4-19 (FYI, technical).** After-commit event dispatch needs the outermost transaction to be a `PostingScope`: drift 2.31 has no public probe for an enclosing transaction (`resolvedEngine` is `@internal`), so a posting run under a bare `db.transaction` would dispatch when its savepoint is released. **Default:** composite callers (`closeShiftWithCollection`, receive-by-order, `InventoryLogic.completeCount`, warranty write-off) switch their outer `db.transaction` to `PostingScope.run` in the same commit as their document type. On v7 nothing subscribes, so nothing is visible either way.
- **OQ-E4-20 (FYI).** New `already_posted` / `reverse_blocked` texts (`errAlreadyPosted`, `errReverseBlocked`, ru/uz/ky/en) are not reachable on v7 yet: no poster uses them until a document type moves onto the engine. **Default:** keep the wording; review it with the first migrated type.

## POS documents on the posting engine (E4, commit "pos documents posted through DocumentPoster") — defaults implemented

- **OQ-E4-21 (FYI, placement).** The sale void poster lives in M08 (`lib/modules/m08_pos/domain/void_poster.dart`), not M09 as plan_engine §12.3 sketched: the void writes only the sale's own rows (status, `returned_qty`) plus journal effects, and M08 owns `sales`/`sale_items`. The return poster is in M09 (owner of `returns`/`return_items`); `SaleService.returnItems` (M08) reaches it through `PostingRegistry.posterOf` because MM §8.2 lets M09 call M08, not the other way round. **Default:** as implemented; revisit when M09 gets its own service API (E9).
- **OQ-E4-22 (deviation from the OQ-E4-11 default).** Command ids come from the dialogs, not from the cart: the payment dialog, the return wizard, the debt payment form and the gift card sale form create one id when they open and pass it on every press, so a retry inside the dialog finds the posted document. The cart-level draft id of OQ-E4-11 (kept in parked carts across restarts) is not implemented: it changes the parked-cart JSON, and on v7 a sale commits in one local transaction, so there is no "posted but not acknowledged" state a restart could repeat. **Default:** dialog ids now; cart draft id with the v8 outbox/sync work (E5) if the owner still wants it.
- **OQ-E4-23 (pre-existing bug, NOT fixed — follow-up).** Checkout with two gift card payments of the same card: the cards are collected in a map keyed by the card row, so the second payment overwrites the first. `sale_payments` gets one gift row (the last amount), the card is debited only that amount, while the cash due was computed from both amounts — the sale's payments sum to less than its total, and the balance check runs per payment, not on their sum. The POS dialog offers one gift card per sale, so the UI cannot produce it today. Kept byte-identical by the engine (the shadow test pins today's behaviour). **Proposed fix (owner decision):** refuse a second payment by the same card, or merge the amounts and check the sum (E9).
- **OQ-E4-24 (pre-existing, NOT fixed — follow-up).** `return_items.qty` stores the requested quantity unrounded, while `sale_items.returned_qty` stores `Qty.round(returned + qty)`; for fractional goods (e.g. 0.3333 kg) the two can differ in the last decimals. Kept as is.
- **OQ-E4-25 (FYI).** `CustomerService.adjustBonus` (bonus correction) is not in the pos group and still writes `customers` itself (baseline 1 in `tool/arch_allow.txt`); it moves onto the customer journal writer with the next M12 step. **Default:** as is.
- **OQ-E4-26 (FYI).** Value-dependent permission checks (manual discount with approver, edited price, debt sale limit, return amount and refund-method override) stay at the point the service always checked them, inside the poster's `load`, through M03 `PermissionGuard`; the engine's guard chain checks the base key first (`pos.sell`, `pos.void`, `pos.return.receipt` key-only, `gift_cards.*`, `debts.payment.accept`). Same keys, values, texts and precedence as before. Report mode therefore covers only the base keys. **Default:** as implemented.

## Stock documents on the posting engine (E4, commit "stock documents posted through DocumentPoster") — defaults implemented

- **OQ-E4-27 (FYI, registry).** A manual stock correction (`StockService.setStock`, «Корректировка остатка») has no v8 document type of its own in DB §5.0.3; v7 already checked `stock.adjust` under `write_offs`. **Default:** `SetStockPoster` keeps doc type `write_offs` with effect kind `count` (the write-off itself uses kind `stock`); the v8 document (`inventory_counts` one-line count or `cost_adjustments`) is decided with the v8 stock writers (E5/E8).
- **OQ-E4-28 (FYI, idempotency).** Receiving by purchase order (`PurchasingRepo.receiveOrderDoc`) is a composite: the receipt plus the order's received quantities and status, written by the caller after the receipt. It takes no command id: a repeat that found the posted receipt would still add the quantities again. The dialog keeps its double-press guard. **Default:** no command id for receive-by-order in E4; move the order caches into the receipt poster (one document, one id) with the v8 purchasing work (E8).
- **OQ-E4-29 (FYI, placement).** The warranty status change stays in `WarrantyRepository.changeStatus` (M23 data layer); only its replacement write-off posts through the engine (`WriteOffPoster`, legacy `warranty_replacement` id), and the whole change runs in one posting scope. Moving it to an M23 domain `WarrantyService` (plan_engine §12.13) means changing the claim screen's call site and removing the `data-core-only warranty_repository -> stock_service` baseline; that is M23 work. **Default:** as implemented, move in the M23 stage.
- **OQ-E4-30 (pre-existing, NOT fixed — follow-up).** `ReceiptService.reverse` processes the receipt lines in `created_at` order, but all lines of one receipt are inserted in the same second, so the order of equal keys is SQLite's choice (in practice insertion order). It matters only when one product is on two lines (two order lines): the recomputed average cost and the restored retail price depend on the order. Kept byte-identical (the shadow test pins today's behaviour). **Proposed fix (owner decision):** order by `created_at, rowid` (or line number in v8).
- **OQ-E4-31 (pre-existing, NOT fixed — follow-up).** `StockService.completeCount` called directly completes a count with no counted lines (status `completed`, one `inventory.complete` audit row), while `InventoryRepo.completeCount` (the UI path) refuses it (`invNoCountedQty`). The UI cannot reach the direct path. Kept as is. Also a write-off of a not tracked product writes only its audit row (no movement); with a command id a repeat therefore cannot find it and writes a second audit row — the forms make a new command id only after a success, so the UI cannot repeat it.

## Shift documents on the posting engine (E4, commit "shift documents posted through DocumentPoster") — defaults implemented

- **OQ-E4-32 (FYI, events).** Cash operations publish `cash.paid_in` (pay-in), `cash.collected` (collection) and `cash.paid_out` for both pay-out and expense (MM §7.2 has no expense event; MM 6.18 describes the expense as cash leaving the drawer). Shift open/close publish `shift.opened` / `shift.closed`; the bonus correction publishes nothing (no `bonus.*` adjust event in MM §7.2). On v7 nothing subscribes, so nothing is visible. **Default:** as implemented; add `cash.expense_posted` (or similar) to the catalog if the owner wants expenses separate.
- **OQ-E4-33 (FYI, idempotency).** Command ids: the shift open panel (`current_shift_view.dart`, a new id after each successful open, since the panel can open the next shift later), the POS open-shift dialog, the cash operation dialog and the bonus correction form (one id per dialog). The shift id / movement id / `bonus_adjust` ledger row id is the command id; a repeat returns the posted document, another user's / amount's / kind's id is `already_posted`. The shift close and the close with a collection (`closeShiftWithCollection`, now one posting scope) keep their status refusal (`errShiftAlreadyClosed`, OQ-E4-10); the collection inside that composite takes no command id of its own. **Default:** as implemented.
- **OQ-E4-34 (list, justification).** After this step every document effect of a user command is written by a `DocumentPoster`. Writes of journal tables (`stock_movements`, `customer_ledger`, `supplier_ledger`, caches) that stay outside the engine: (1) `SyncService` apply of remote changes (`lib/modules/m22_data/data/sync_service.dart`, `customStatement` with triggers suppressed) — replay of documents already posted on another register, system actor, no guards (MM ПР-140); (2) `BackupService` restore (`lib/modules/m22_data/application/backup_service.dart`) — file copy, not commands; (3) schema migrations: `insertOpeningSupplierEntries` (`database.dart`, v3 opening supplier rows) and `SyncAggregates.normalize` (`aggregates.dart`, v5 «Начальный остаток (синхронизация)» rows and opening receipts) — one-off repairs that make caches equal their journals, run inside `onUpgrade`; (4) `demo_seed.dart` — demo data (OQ-E4-18; baseline lines kept); (5) `ProductsRepo` creating a product with an initial stock calls the `StockService.receive` port directly (`products_repo.dart:428`) — catalog master data with an opening balance; there is no v7 opening-balance document, plan_engine §12.15 keeps it for E8/E17. Ports `StockService.move/receive` and `SupplierLedgerService.post` remain as the writers' implementation. Writers of non-effect rows stay as they are: customer/supplier/product master data (`customer_repo.dart`, `pickers.dart` quick customer create, `purchasing_logic.dart` supplier save, `products_repo.dart`), count drafts (`InventoryRepo`), purchase order caches after receive-by-order (OQ-E4-28), warranty status (OQ-E4-29), gift card block/unblock (`marketing_repo.dart setGiftBlocked`, a status, no balance), staff/users/settings. **Default:** keep; the initial stock of a new product becomes an opening-balance document with E8/E17 (owner: confirm).
- **OQ-E4-35 (pre-existing, NOT fixed — follow-up).** (a) A cash operation or close on a shift id that does not exist fails with drift's `StateError` («No element»), not a `BusinessException`; the UI always passes an existing shift. (b) After a bonus correction the form calls `CustomerRepo.markBalanceChanged` in a separate transaction (touches `customers.updated_at` again, outside the document); the correction itself already sets `updated_at` and the sync triggers send the rows, so the second write is redundant. (c) `max_payout_per_shift` sums only this user's `pay_out` rows (not expenses or collections), as before. All kept byte-identical (the shadow test pins today's behaviour).

## Invariant registry and property tests (E4, commit "invariant registry and property tests …") — defaults implemented

- **OQ-I9 (addendum, default widened).** The property tests found a second legitimate path to a negative debt: a sale
  paid partly on debt, the debt paid off, then the sale voided — `VoidPoster` writes `debt_adjust` with
  `ref_type = 'void'` and no floor. Default (behaviour-neutral, only the check): a void is a refund to the account
  too; I-9 accepts a step below zero when it is `debt_adjust` with `ref_type` in (`return`, `void`).
- **OQ-E4-36 (pre-existing, NOT fixed — follow-up).** `ReturnPoster`, `VoidPoster` and `DebtPaymentPoster` accept
  a *closed* shift id from a direct caller: a cash refund / void / debt payment is then booked into a shift that is
  already closed and its report no longer equals the stored `expected_cash` (invariant I-2b). Checkout, gift card
  sale and void, supplier payment and cash operations refuse a closed shift. The screens
  pass the current open shift only (none after a close), so the UI cannot do it; the property generator models that.
  Question: should these posters refuse a closed shift (`shift_closed`) like checkout? Default: unchanged (no
  behaviour change in E4); I-2b is assertive for the UI-shaped scenarios.
- **OQ-E4-37 (FYI, idempotency).** `StockService.setStock` to the quantity the product already has writes nothing
  (as before E4), so nothing records its command id; a later repeat of the same command id (after the stock moved)
  is a first post and sets the stock again. Not reachable from the adjustment dialog in one session (it closes after
  a success). Default: unchanged; the property tests treat a no-op command as not posted (regression seed
  15370405).
- **OQ-E4-38 (FYI, placement).** The invariant registry is `lib/core/db/invariants.dart` (read-only SQL over all
  tables; `core-no-upward` forbids calling module services, so M14 registers I-2b from
  `lib/app/posting_setup.dart`). `SyncAggregates.verifyAll` and its callers are unchanged; the registry wraps it as
  `AGG`. Nothing runs the registry in the app; the «Проверка целостности» screen still shows the cache check only.
  Question for later: should that screen run the whole registry? Default: no (UI change, out of E4).
- **OQ-E4-39 (FYI, scope).** I-10 is a pure property test of `effectKey` / `reversalId` / `mirrorOf` that runs in
  every build (pure functions, nothing written), not only with `build.posting_ek`. I-2, I-5, I-7, I-12 are
  registered with `sinceSchema: 8` and TODO(E5) bodies; they never run on a v7 database. Held sales: no v7 service
  writes `sales.status = 'held'` (parked carts are not documents), so «hold/resume» is not in the command alphabet;
  I-6 still checks that a held sale has no effects.

## E4 verification: void of a sale whose earned bonus was already spent (I-4 report-only)
- Context: the 5000-scenario property run (base seed 20261201) reported 10 report-only I-4 findings
  «bonus sale + void = N (claw-back clamped at 0)». Voiding a sale takes the earned bonus back only down to 0
  (VoidPoster, as the v7 SaleService.voidSale did); if the customer already spent the bonus, the rest stays
  with him, so sale + void do not sum to zero in bonus (SA §11.2 I-4).
- Question: should a void (and a return) of such a sale push the bonus balance negative, refuse the void, or
  keep today's clamp?
- Default (behaviour-neutral, kept): today's clamp at 0; I-4 reports it as a note, not a failure. Revisit with
  the bonus ledger of v8 (E5/E11).

## E4 review fixes (commit "E4: review fixes")
- **OQ-E4-40 (OQ-P6 follow-up, default implemented; supersedes the "not checked in E4" text of OQ-E4-04).** Checkout
  re-checks `pos.price.override` of the user who edited a line price only when that user is the checkout actor or
  still signed in (has a session snapshot). A price edited by a manager who has since signed out (parked/held cart,
  switch back by PIN) and was then deactivated or demoted no longer blocks the sale: v7 sold it at the edited price
  and the UI has no flow to re-approve the line. Question: should a restored cart whose price editor lost
  `editPrices` ask for a new edit/approval in the UI (as `_authorize` does for the discount approver)? Default: no
  (v7 behaviour); revisit with E5 grants / E9 price lists.
- **OQ-E4-41 (partly implemented).** `commandContext(ctx, userId)` now refuses an actor-less context paired with a
  real `userId` (ArgumentError; no caller does it, so neutral). A **system** context with a real `userId` is still
  accepted and skips the guard (the replay keeps the original author on the rows; test «system actor: replay rule
  codes pass»). Question: should a system context record the system rule instead of a user (or require
  `userId == null`)? Default: unchanged until the v8 replay path (E5) defines the author of a replayed command.
- **OQ-E4-42 (spec note, default implemented).** MM §7.1 `event_id = UUIDv5(doc_type:doc_id:event_name)` collides for
  an in-place void / reversal that publishes the same name for the same document (`stock.moved` of a sale and of its
  void; of a receipt and of its reversal); a v8 outbox deduping on event_id would drop the second. `DomainEvent` has
  an optional `step`; the void / reversal events use `step: 'void'` and their id is `UUIDv5(…:event_name:void)`.
  The posting keeps the documented formula. Question: amend MM §7.1 (step discriminator) or emit reversal events
  under the antipode id (`reversalId`)? Default: the step discriminator. Debug/test builds also assert that every
  effect key and event id inside one plan is unique.
- **OQ-E4-43 (FYI).** Return to bonus with an earned-bonus claw-back produced two effects with one key
  (`returns:<id>:bonus_adjust:0`). The effect kinds are now `bonus_refund` and `bonus_clawback` (registry kinds); the
  v7 `customer_ledger.kind` stays `bonus_adjust` for both rows. Rows unchanged (shadow test R6).
- **OQ-E4-44 (OQ-P4 extension, NOT fixed — behaviour change).** The legacy discount approval `discountApprovedBy`
  on a cart line is not tied to the cashier it was given for: after a lock and a login by another cashier (the
  cart provider survives), or a parked cart restored by another cashier, the approval is accepted for the new
  cashier (the service re-checks only the approver's state, rights and limit; no PIN in the command). Pre-existing
  (before E4 the service checked even less). UR §6.2 binds a grant to its actor. Proposed fix: store
  `discountApprovedFor` in the cart / parked-cart JSON and accept the legacy approver only when it equals the
  checkout cashier (else `approval_required`, the UI asks for the PIN again), or clear approvals when the session
  user changes. Default: unchanged in E4 (refusing cashier B is visible); closes with E5 grants at checkout
  (roadmap §7.1 row 1 «PIN проверен в этой же команде»).
- **OQ-E4-45 (latent, NOT fixed — needs a design decision).** The manual-discount, debt-sale and gift-card-sale
  grants are consumed with no `docId` (fingerprint `key:sales::branch:register`), so a grant issued for cart X can be
  consumed once by another sale of the same cashier within its TTL; UR §6.2 p.6 puts doc_id in the fingerprint and
  §7.2 cancels a grant when the cart is cleared or the cashier changes. Unreachable today: no screen passes
  `approvalIds` (OQ-P13). Passing `docId: ctx.commandId` needs the UI to issue the basis with the same id, but the
  discount is approved on the cart while the command id is created by the payment dialog. Question: a cart-level
  draft id (OQ-E4-11/22) shared by the discount dialog and the payment dialog, or revoke grants on cart clear /
  cashier change? Default: decide with E5 when the UI starts issuing grants.
- **FYI (tests).** The property harness now fails I-3 when a repeat of a command that carries a command id and
  already succeeded is refused (except `already_posted`, which means the probe found the document and the harness
  re-resolved a changed target such as the open shift). Self-check: `LostIdProbe` (a repeat with a lost id) must
  fail I-3 (test/posting/posting_regression_test.dart).
