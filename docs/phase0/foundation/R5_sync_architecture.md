# R5 — Sync architecture, Firebase model, auth/rules, tests (as-is) and what it means for DREAM DEV multi-tenant

Repo: `C:/project/dreampos/.claude/worktrees/dream-dev-phase-zero-125e21`, branch `claude/dream-dev-phase-zero-125e21`, HEAD `33272df` (2026-11-26).
Sources read in full: `lib/core/sync/{sync_tables,transport,firebase_transport,sync_service,aggregates}.dart` (+ head of `conflict_text.dart`), `firebase/firestore.rules`, `firebase/firestore.indexes.json`, `firebase.json`, `docs/specs/multi-register-sync.md`, `docs/specs/firebase-sync.md`, `docs/SYNC_SETUP.md`, `docs/ARCHITECTURE.md`, `lib/main.dart`, `lib/features/settings/backup_service.dart`, `pubspec.yaml`, `PROJECT_STATUS.md`, `DECISIONS.md`; spot-read `lib/core/db/{tables,database,db_location}.dart`, `lib/core/{permissions,doc_number,providers}.dart`, `lib/core/security/pin.dart`, `test/` tree.

Legend: **IMPLEMENTED** = in code and tested; **PARTIAL** = exists with documented limits; **MISSING** = not in code. Anything marked **PROPOSAL** or **(verify)** is analysis, not a fact about the repo.

---

## 0. Executive summary

* The product is a single-tenant, single-store, offline-first POS. One SQLite file (drift) per device is the source of truth (D-002). There is no `org/branch/warehouse/store_id` column anywhere in the local schema; one database file = one shop.
* Multi-register sync (D-025) is a **client-side replication engine** on top of a **"dumb", append-only, per-store change log** in Cloud Firestore accessed over **plain REST** (D-026, no FlutterFire). All conflict resolution, cache derivation and business-conflict detection run on each register; the cloud never validates business data (the payload is an opaque JSON string).
* Mechanics: SQLite triggers → `sync_outbox` → push the *current full row* with an HLC-style version → Firestore transaction assigns gap-free `seq` from `stores/{id}.nextSeq` → every register pulls `seq > cursor`, applies row-level LWW (separately for "user" and "stat" parts), sticky/initial statuses, unique-key and document-number collision resolution, parks orphans, then recomputes 11 derived caches from ledgers and records business conflicts locally.
* Cloud auth = Firebase Auth e-mail/password, **one cloud account per store recommended** (shared by registers). Employees are **local PIN users** (iterated SHA-256), synced as ordinary rows. Firestore rules check only **store membership**; `role` is informational; **every member has full read/write over the store**.
* Spark plan quotas (50k reads/20k writes per day per project) are already the binding constraint for one shop with polling; a SaaS with many tenants in one project is impossible on Spark. No Cloud Functions → no server-side validation, projections, compaction, entitlements minting, or audited admin access.
* Tests: 88 `*_test.dart` files; official count 682 tests + 15 screenshot tests (`PROJECT_STATUS.md:61`). Sync is the most heavily tested area (~230 of ~731 static `test()/testWidgets()` call sites), incl. seeded randomized convergence and fuzz with fault injection. Gaps: real Firestore rules never executed by tests, live Firebase never run, no CI config, no volume/perf/clock-skew tests.

---

## 1. As-is architecture

### 1.1 Layers (docs/ARCHITECTURE.md, D-006, D-007)

```
lib/main.dart            boot: apply pending restore → open AppDatabase → load currency → ProviderScope
lib/app/                 MaterialApp, go_router, adaptive shell
lib/core/db/             drift schema (tables.dart), AppDatabase (database.dart), DbLocation, demo seed, SQL functions
lib/core/sync/           sync_tables.dart, sync_service.dart (engine), transport.dart (interface),
                         firebase_transport.dart (REST impl), aggregates.dart (derived caches), conflict_text.dart
lib/core/                money.dart (int minor units), permissions.dart (Role/Perm), providers.dart (Riverpod), doc_number.dart
lib/domain/services/     SaleService, ShiftService, StockService, CustomerService, AuthService, ReceiptService, SupplierLedgerService, GiftCardService …
lib/features/<module>/   UI + module logic (pos, sales, products, inventory, purchasing, customers, marketing, shifts, staff, reports, settings, …)
```

Rules that matter for sync (ARCHITECTURE.md rule 3): ledgers/documents only through domain services; catalogs may be written via drift directly with `updatedAt`; `db.markDirty` is a **no-op since v5** (`database.dart:430-433`) because triggers capture every write; new numbered documents copy `db.deviceCode()`.

Boot (`lib/main.dart:11-32`): `DbLocation.applyPendingRestore()` (rename current DB to `.before-restore-<ts>`, activate `<db>.restore`, `db_location.dart:51-81`) → `AppDatabase()` → `Money.currency = CurrencyConfig.fromSettings(...)` (**global static, single currency per DB**, `main.dart:18`) → UI locale from SharedPreferences → `ProviderScope(overrides: databaseProvider, uiLocaleProvider)`. Sync is started lazily by `syncStatusProvider` → `SyncService.init()` (`providers.dart:57-84`, `sync_service.dart:486-499`).

DB connection (`database.dart:99-103`): `driftDatabase(name: 'dreampos', native: DriftNativeOptions(databasePath: DbLocation.dbPath, shareAcrossIsolates: true, setup: registerSqlFunctions))` — **native only, no `web:` options**. `beforeOpen` sets `PRAGMA foreign_keys = ON`, creates sync indexes, prunes the outbox of never-connected DBs, sets WAL (`database.dart:210-224`). `schemaVersion => 7` (`database.dart:106`).

### 1.2 Packages (pubspec.yaml)

| Package | Version | Role |
|---|---|---|
| flutter_riverpod | ^3.3.2 | state/DI |
| go_router | ^17.5.0 | navigation |
| drift / drift_flutter / drift_dev | ^2.31.0 / ^0.2.8 / ^2.31.0 | SQLite ORM + codegen |
| sqlite3_flutter_libs / sqlite3 | ^0.5.42 / **2.9.4 pinned** | native SQLite |
| http | ^1.6.0 | **only network client** (Firebase REST) |
| uuid | ^4.6.0 | UUID v4 ids, UUID v5 `effectId` |
| crypto | ^3.0.8 | SHA-256 (PIN hashing) — no signature verification lib |
| pdf / printing | ^3.12.0 / ^5.14.3 | receipts/reports |
| shared_preferences | ^2.5.5 | device prefs (`ui_locale`, `register_id`) |
| intl, collection, path, path_provider | — | misc |

**No Firebase SDK (FlutterFire) at all**, no secure storage package, no crypto-signature package, no background-task package. SDK `^3.10.7`. Platforms folders exist for android/ios/linux/macos/web/windows, but D-001 says web is not supported.

### 1.3 Local schema relevant to sync

38 drift tables (`database.dart:56-95`; PROJECT_STATUS still says "34 таблицы" — outdated count).

* `SyncColumns` mixin (`tables.dart:13-21`): `id TEXT PK (uuid)`, `created_at`, `updated_at`, `deleted_at` (soft delete).
* **Synced (29 + settings)** — `syncedTables` (`sync_tables.dart:12-42`, parents before children): users, work_sessions, registers, categories, products, stock_movements, customers, customer_ledger, suppliers, purchase_orders, purchase_order_items, supplier_payments, goods_receipts, goods_receipt_items, supplier_ledger, shifts, cash_movements, sales, sale_items, sale_payments, returns, return_items, gift_cards, gift_card_sales, gift_card_sale_payments, promotions, inventory_counts, inventory_count_items, warranty_claims. Plus `settings` (key/value, entity_id = key) except device-local keys (`localSettingKeys` `sync_tables.dart:161-171`: register_id, device_code, setup_done, installed_at, theme_mode, receipt_width_mm, auto_print_receipt, auto_backup_daily, last_backup_at; prefixes `sync_ ui_ printer_ hw_ backup_` `:175`).
* **Local-only (8)** — `localOnlyTables` (`sync_tables.dart:50-59`): sync_outbox, sync_flags, sync_state, sync_row_versions, sync_conflicts, counters, notifications, **audit_log** (audit is NOT synced — known limitation).
* Sync bookkeeping tables (`tables.dart:472-536`):
  * `sync_outbox(seq autoinc, entity, entity_id, op ∈ upsert|stat|delete, at INTEGER epoch-ms default sqlNowMs, synced_at)`
  * `sync_flags(id=1, applying)` — triggers are suppressed while `applying=1` (normal table because triggers cannot read TEMP objects).
  * `sync_state(key, value)` — device-local KV (keys in `SyncKeys`, `sync_service.dart:58-105`): `device_id, hlc, pull_cursor, store_id, store_name, store_env, connected, fb_project_id, fb_api_key, refresh_token, email, last_push_at, last_pull_at, last_sync_at, last_error, push_inflight, join_pending, parked, pending_store, reidentify_pending, join_local_users`.
  * `sync_row_versions(entity, entity_id, version, device_id)` PK(entity, entity_id); the stat part uses entity `"<table>#s"` (`sync_service.dart:370`).
  * `sync_conflicts(id autoinc, at, kind, entity, entity_id, details, resolved)`.
  * `counters(name, value)` — local document counters.

### 1.4 Change capture — SQLite triggers (IMPLEMENTED)

`syncTriggerStatements(columns)` (`sync_tables.dart:242-271`) generates, per synced table, `AFTER INSERT` (`trg_sync_<t>_ins`, op `upsert`), `AFTER UPDATE` (`_upd`), `AFTER DELETE` (`_del`, op `delete`); for the 9 `statColumns` tables an extra `_upds` trigger (op `stat`). Settings triggers filter local keys with `substr` (LIKE is replaced by a Unicode app function D-017 that SQLite refuses inside triggers, `:183-191`). Guard: `COALESCE((SELECT applying FROM sync_flags WHERE id=1),0)=0` (`:194`). Total ≈ 29×3 + 9 + 3 = **99 triggers**, installed in `onCreate` and v5/v6/v7 upgrades (`database.dart` `_installSync`).

User vs stat split (schema v6/v7): an UPDATE that changes a person-edited column writes `upsert`; one that changes only bookkeeping columns (or only `updated_at`) writes `stat`; both when both changed (`_userChanged` / `_statChanged`, `sync_tables.dart:210-232`).

| Constant (`sync_tables.dart`) | Content |
|---|---|
| `statColumns` (:105-115) | users{last_login_at, failed_pin_attempts, locked_until}; products{stock_qty, cost_price}; customers{debt_balance, bonus_balance, total_spent, visits, last_visit_at}; suppliers{balance}; gift_cards{balance}; purchase_orders{paid, received_at}; purchase_order_items{received_qty}; sales{refunded_total}; sale_items{returned_qty} |
| `statStatuses` (:120-124) | status transitions counted as bookkeeping: gift_cards{active,used}; sales{completed, partially_returned, returned}; purchase_orders{ordered, received} |
| `cachedColumns` (:81-90) | never taken from payload for existing rows, recomputed: products.stock_qty; customers.debt_balance/bonus_balance; suppliers.balance; gift_cards.balance; purchase_orders.paid; purchase_order_items.received_qty; sales.refunded_total; sale_items.returned_qty |
| `appendOnlyTables` (:65-75) | stock_movements, customer_ledger, supplier_ledger, sale_items, sale_payments, return_items, gift_card_sale_payments, cash_movements, goods_receipt_items |
| `stickyStatus` (:130-138) | sales 'voided'; gift_card_sales 'voided'; goods_receipts 'reversed'; inventory_counts 'completed' (+ the columns travelling with them) |
| `initialStatus` (:146) | purchase_orders 'draft', inventory_counts 'draft' (an edit made in draft never overrides a row that left draft) |

### 1.5 Wire format (`transport.dart:91-143`)

`SyncChange{changeId uuid, entity (SQL table or 'settings'), entityId, op upsert|delete, version int, deviceId, payload Map? (raw SQL row: DateTime = int epoch seconds, bool = 0/1; null for delete), seq? (server)}`. Payload key `@parts` = `u` / `s` (absent = both) marks which part an upsert carries (`sync_service.dart:110`, set at `:1182-1184`). The `stat` op is internal; on the wire it is an `upsert` with `@parts: 's'`.

### 1.6 Versions, HLC, LWW (IMPLEMENTED; PARTIAL as a "true HLC")

* Version assignment at push (`sync_service.dart:1175`): `version = min(max(g.at, hlc + 1), maxSyncVersion)` where `g.at` = MAX(`sync_outbox.at`) (wall-clock ms of the last local write of that entity), then `hlc = max(hlc, version)`; on pull `hlc = max(hlc, remote.version)` (`:1487`, `:1511`). `maxSyncVersion = 7258118400000` (2200-01-01 ms, `:147`; same bound in rules). Note: this is a single-integer Lamport clock seeded by physical ms, not a two-component HLC; a register with a clock far in the future wins all LWW ties and drags every register's `hlc` forward (bounded only by year 2200).
* LWW per part (`_localWins`, `:1723-1733`): local wins if `remote.version < local.version`, or equal and `remote.deviceId <= local.deviceId` (string compare), or if an **unpushed** local edit of that part has `at > remote.version`.
* Existing row merge (`_applyOne`, `:1605-1704`): user part writes all non-stat, non-id columns (status only if outside the stat status set); stat part writes stat columns minus cached ones; `updated_at = max(updated_at, ?)`; sticky values win regardless of version, and if a newer change won the rest of the row the row is re-sent (`_Owed`, `:1644-1671`); `initialStatus` override (`:1609-1617`).
* New row: inserted with all payload columns (incl. caches, then recomputed) after FK presence check; missing parent → `deferred` → **parked** (`sync_state.parked`) and retried with later pages (`:1589-1603`, `:1480-1499`).
* Delete: if any local child references the row (real FK via `PRAGMA foreign_key_list` or soft refs `_softReferences`), the row is **soft-deleted** with `deleted_at = version/1000` (deterministic on all registers), else hard-deleted (`_applyDelete`, `:1819-1853`).
* Deterministic effect ids: `effectId(kind, sourceId)` = UUID v5 (`database.dart:18-25`) so a reversal/count completion/payment cancel done on two offline registers writes the same row id → counted once.
* Own changes are not skipped: an own change newer than the local row ⇒ file is a restored backup/copy ⇒ `reidentify_pending` ⇒ new device id + code (`_reidentify`, `:1260-1287`, conflict kind `identity`).

### 1.7 Push (`_push` / `_preparePush`, `sync_service.dart:1077-1206`)

1. Batch of ≤ `pushBatchSize = 200` distinct (entity, entity_id) from unsynced outbox, ordered by first seq.
2. For each: read the **current row** (`SELECT * FROM <t> WHERE id = ?`); pending FK parents and the document of an effect row (`_docOfEffect`, `:1806-1811`) are added first (parents before children).
3. Reuse changeId/version from `push_inflight` if the same outbox tail was already attempted (idempotent retry after "server accepted, answer lost"); else new uuid + version.
4. Write `sync_row_versions` for the parts; save `hlc` and `push_inflight` — all in one local transaction.
5. `transport.push(...)`; on success mark outbox rows `synced_at`, delete `push_inflight` (`:1086-1098`).
6. U+0000 stripped from text (legacy Postgres constraint) locally and in the payload (`_sanitize`, `:1211-1229`).
Outbox rows synced > 7 days ago are deleted (`cleanupOutbox`, `:1071`).

### 1.8 Pull / apply (`_pull` / `_applyBatch`, `sync_service.dart:1233-1523`)

Pages of `pullBatchSize = 500` (`:429`) `seq > pull_cursor`. Each page in **one transaction** via `db.withSyncSuppressed` (triggers off, `database.dart:473-484`) with `PRAGMA defer_foreign_keys = ON`; **each change in its own SAVEPOINT** — a change that fails type validation against `PRAGMA table_info` (`_validate`, `:1308-1337`) or any non-local SQLite error is rolled back alone and logged as conflict `rejected` (`:1448-1468`). After the page: parked retry loop → `_trimDraftOrderLines` (keep only lines of the winning `lines_rev`) → `_enqueueOwed` (push the local loser of a collision) → `SyncAggregates.recompute(touched)` → business-conflict checks (`_negativeConflicts`, `_returnConflicts`, `_voidRedeemConflicts`) → `_record` each conflict → save `hlc`, `pull_cursor = page.last.seq`, `last_pull_at` (`:1498-1513`).

Order of a sync (`_doSync`, `:970-1013`): **pull, then push** (so a copied DB learns it was superseded before pushing under a stolen id). Scheduler (`:2122-2160`, `SyncSchedule` `:316-332`): every 30 s in foreground + 3 s debounce after local writes to synced tables; exponential backoff 30 s → 5 min; off in `flutter test`.

### 1.9 Derived caches (`aggregates.dart`, IMPLEMENTED)

Formula table (`aggregates.dart:7-19`), all over rows with `deleted_at IS NULL`:

| Cache | Derivation |
|---|---|
| products.stock_qty | `Qty.round(Σ stock_movements.qty)` per product |
| customers.debt_balance | Σ customer_ledger.amount, kind ∈ {debt_sale, debt_payment, debt_adjust} |
| customers.bonus_balance | Σ customer_ledger.amount, kind ∈ {bonus_earn, bonus_spend, bonus_adjust} |
| suppliers.balance | Σ supplier_ledger.amount |
| gift_cards.balance | 0 if its gift_card_sales doc is voided; else `initial_amount − Σ sale_payments.amount` (method gift_card, by `gift_card_id`, pre-v6 by `reference = code`) of non-voided sales (`giftCardsSql`, `:417-427`) |
| gift_cards.status | voided sale → blocked; active/used → (balance ≤ 0 ? used : active); expired/blocked kept |
| purchase_orders.paid | Σ supplier_payments.amount (order_id, cancelled_at IS NULL) |
| purchase_order_items.received_qty | `Qty.round(Σ goods_receipt_items.qty)` of posted receipts |
| sale_items.returned_qty | voided sale → qty; else `Qty.round(Σ return_items.qty)` |
| sales.refunded_total | voided → total; else Σ returns.total |
| sales.status | voided/held kept; no return lines → completed; no open lines → returned; else partially_returned |

`recompute(db, touched)` resolves child rows to owners (`resolveTargets`, `:149-197`) and writes derived values with triggers suppressed, not touching `updated_at` (`:134-146`). `verifyAll` = integrity check shown in Settings → Синхронизация (`sync_section.dart:404`). `normalize` (v5 migration) appends «Начальный остаток (синхронизация)» ledger rows so `cache == Σ ledger` (`:207-284`) and creates opening goods receipts for pre-v3 received lines (`:293-330`).
**Not derivable, kept LWW (PARTIAL):** `products.cost_price` (moving weighted average), `products.price`, `customers.total_spent/visits/last_visit_at`, `purchase_orders.status/total/received_at`, `goods_receipts.total`, `shifts.expected_cash` (`aggregates.dart:21-36`). Concurrent increments can be lost.

### 1.10 Unique keys, device codes, document numbers (IMPLEMENTED)

* Device code: letter per device per store `A…Z, AA…` = `deviceCodeForIndex(stores.nextCode)` (`transport.dart:357-369`), rules restrict to `^[A-Z]{1,4}$`. Stored in synced-excluded setting `device_code`.
* `docNo(number, code)` → `15` or `A-15`; `parseDocNo` accepts `№15`, `A-15`, `a15`, `AB-7` (`doc_number.dart`).
* Numbered tables (`AppDatabase.numberedDocumentTables`, `database.dart:360-369`): sales, returns, shifts, goods_receipts, gift_card_sales, purchase_orders, inventory_counts, warranty_claims. Unique `ux_sales_number`, `ux_gift_sales_number` on `(ifnull(device_code,''), number)`; plain `ix_<t>_code_number` on the rest.
* `nextNumber` = max(local counter + 1, MAX(number)+1 of docs with this code) (`database.dart:380-401`) so re-created stores/restores never reuse numbers.
* Collisions on apply (`_resolveUnique` `:1914-1969`, `_resolveNumber` `:1988-2026`): barcode / card_number → lower version loses the value (set NULL); gift code → loser renamed `code~<id8>` and `blocked`; duplicate (code, number) → newer doc gets `<code>~XXXX`. The loser is pushed as an edit (`_Owed`, version + 1) so all registers converge.
* Shifts: with sync on, the current shift = latest open shift with this device code or ids in `sync_own_shifts` (`database.dart:446-470`).

### 1.11 Conflict journal (IMPLEMENTED, local-only)

`sync_conflicts.details` = language-neutral JSON `{"m": kind, "a": {...}}` rendered by `ConflictText` in the current UI language (`conflict_text.dart:1-80`). Kinds (`SyncConflictKind`, `sync_service.dart:159-198`): `unique_barcode, unique_card, unique_gift_code, negative_stock, negative_gift_balance, negative_bonus, unique_number, void_return, over_return, identity, double_void, rejected, void_redeem, join_users` + `normalize` (aggregates). `_record` (`:2100-2118`) dedupes unresolved (kind, entity_id) and inserts a local notification (`kind 'system'`, `refType 'sync_conflict'`). UI: list + "mark resolved" only (`sync_section.dart:501-549`) — **no corrective workflow; conflicts are per device, never synced, so the owner sees them only on the register that detected them** (each register detects independently after its own pull).

### 1.12 Flows (`sync_service.dart`)

| Flow | Lines | Behaviour |
|---|---|---|
| signIn / signUp | 659-693 | stores `fb_project_id`, `fb_api_key`, `email`, `refresh_token` (never password); sign-up only on a non-connected DB |
| createStoreAndUpload | 742-773 | production refused for demo DB (`environmentMismatch`) and for a DB that was on a test store (`testData`); store id saved before request (`pending_store`) for idempotent retry; registerDevice (code A); `_recodeOwnShifts`; `enqueueEverything` (every row of every synced table + synced settings); first sync |
| joinStore | 850-887 | refused when DB has business data (`businessDataTables` `:115-135`) unless reconnecting to the same store; demo DB refused by production; registerDevice; enqueue own users/registers/work sessions; drop local settings changes (store settings win); remember local active users → deactivated after first full pull if store has an active owner/admin (`_retireJoinLocalUsers`, `:1023-1068`, conflict `join_users`); `setup_done` after first complete sync |
| disconnect | 929-951 | clears connected, refresh_token, cursor, inflight, error, joinPending, parked; keeps data, device id/code, HLC, row versions, outbox |
| reidentify | 1260-1287 | restored/copied file gets new device id + code; open shifts with old code kept as own (`sync_own_shifts`) |

### 1.13 Firestore data model (as-is; `firebase-sync.md §2`, `firebase_transport.dart:12-17`)

| Path | Fields (types) | Written by |
|---|---|---|
| `stores/{storeId}` (client uuid v4) | `name` string 1–200, `environment` 'test'\|'production' (immutable), `createdBy` uid, `createdAt` ts (REQUEST_TIME), `nextSeq` int (last issued seq), `nextCode` int (next device index), `hasData` bool | createStore (create), registerDevice (`nextCode`), push (`nextSeq`, `hasData`) |
| `stores/{storeId}/members/{uid}` | `role` ('owner' via app; others informational, console only), `addedAt` ts | createStore (creator); **other members only in Firebase console** |
| `users/{uid}/stores/{storeId}` | `name`, `environment` | createStore; console for others. Index for `listStores` |
| `stores/{storeId}/devices/{deviceId}` | `code` `^[A-Z]{1,4}$`, `name` ≤200, `createdAt`, `lastSeenAt` (register clock on push) | registerDevice, push |
| `stores/{storeId}/codes/{code}` | `deviceId` | registerDevice — code uniqueness |
| `stores/{storeId}/changes/{changeId}` | `seq` int, `deviceId`, `entity` 1–100, `entityId` 1–200, `op`, `version` int 0..7258118400000, `payload` **JSON string** or null, `receivedAt` ts | push (create only) |

Indexes (`firestore.indexes.json`): no composite indexes; field override exempts `changes.payload` from indexing. Single-field index on `seq` is automatic. Nothing is ever deleted; no retention/compaction (`firebase-sync.md:51`). Hierarchy today: **Firebase project → store → devices**; no organization, branch, warehouse level. Since 2026-11-26 the main project `dreampos-37b53` (europe-west3) hosts both test and production stores separated by the `environment` field; `dreampos-test-uz26` (nam5) is a spare test project (D-026 update, `DECISIONS.md:316-318`).

### 1.14 Transport (`firebase_transport.dart`, IMPLEMENTED)

* Hosts (HTTPS only): Identity Toolkit `accounts:signInWithPassword`, `accounts:signUp`, `accounts:delete` (stray account cleanup); Secure Token `token` (refresh); Firestore REST v1 (`:81-83`). 20 s timeout per request (`:58`). `Authorization: Bearer <ID token>`.
* Endpoint validation before the password leaves the device: project id `^[a-z][a-z0-9-]{4,28}[a-z0-9]$`, API key `^[A-Za-z0-9_-]{8,200}$` (`:87-122`). ID-token `aud` must equal project id → else `projectMismatch` (`:312-318`).
* Token: refreshed 60 s before expiry and once on 401; concurrent refreshes share one future (`:410-419`, `:434-467`). `signOut` is local only (no REST revoke, `:422-427`).
* Transactions (`_transaction`, `:663-689`): `beginTransaction` → `batchGet` (every name must come back found/missing, `:636-654`) → `commit`; retry on ABORTED/ALREADY_EXISTS up to `maxAttempts = 5` with jitter `100·2ⁿ ms ±50%`; then `server` error.
* `createStore` (`:729-768`): one non-transactional commit of 3 creates with `exists:false`; idempotent via caller-supplied id (`_ownStore`).
* `registerDevice` (`:801-833`): tx read store+device; existing device → same code; else create device, create `codes/{code}`, `nextCode+1`.
* `push` (`:856-922`): client-side validation mirrors rules (`_validate`, `:839-853`: deviceId == pusher, ids, sizes, version bounds, payload scalars only); dedupe change ids; chunks of `maxCommitWrites − 2 = 398` changes (`:73`, `:868`); per chunk tx: batchGet store+device+change docs, skip existing (idempotent), create changes with `seq = nextSeq+1…`, patch store `{nextSeq, hasData:true}`, patch device `lastSeenAt`.
* `pull` (`:943-980`): `runQuery` on `stores/{id}` `changes where seq > since order by seq limit clamp(max,1,1000)`; stream error elements fail the call (`_throwStreamError`, `:487-493`); strict seq order check. Note `_change` (`:924-940`) does **not** surface `receivedAt` (server time) to the engine.
* Value coding: integers as `integerValue` strings; payload stays one JSON string so Firestore never types columns (`:528-574`, `:911-912`).
* Errors: 24 `SyncErrorKind` values (`transport.dart:163-243`), localized via ARB; details never contain tokens/password/key/body.

### 1.15 Auth model (two independent layers)

**A. Cloud identity — Firebase Authentication e-mail/password (IMPLEMENTED).** One account signs a register into the cloud. SYNC_SETUP recommends **one owner account on all registers** (`SYNC_SETUP.md:177-179`). Additional accounts must be added by hand in the console (`members/{uid}` + `users/{uid}/stores/{id}` docs, `SYNC_SETUP.md:181-196`). Owner account can be registered from the app (`accounts:signUp`, commit `33272df`). Persisted: only `refresh_token` in local SQLite `sync_state` (plaintext, not OS keystore); backups scrub `refresh_token` and `push_inflight` with `secure_delete` (`backup_service.dart:79-97`). Web API key + project id typed by the user and stored in `sync_state` (`fb_project_id`, `fb_api_key`).
Self-sign-up: **doc inconsistency** — `DECISIONS.md:319-320` says self-registration by public key cannot be disabled on Spark (needs Identity Platform); the newer `SYNC_SETUP.md:79-91` (commit 33272df) instructs to untick *Authentication → Settings → User actions → Enable create (sign-up)* and the transport maps `ADMIN_ONLY_OPERATION` → `signUpDisabled`. (verify which holds on Spark).

**B. Employee identity — local PIN users (IMPLEMENTED).** `users` table (role ∈ owner|admin|manager|cashier|storekeeper, `pin_hash`, `pin_salt`, `is_active`, `max_discount_percent`, …). Hash = iterated SHA-256, 20 000 iterations, 16-byte salt, PIN `^\d{4,8}$` minus trivial patterns (`pin.dart:14-46`). Lockout 5 min after failed attempts (`auth_service.dart:14`), ambiguous PIN (two active users) refused (`errPinAmbiguous`). RBAC is a hard-coded map `Role → Set<Perm>` (21 perms; owner = admin = all) in `permissions.dart:51-89` — **no custom roles**. Users rows (with hashes) are synced, i.e. readable by every cloud member (`SYNC_SETUP.md:171-175`). Login works offline. Manager approval = PIN check without session change (D-018).

### 1.16 Security rules logic (`firebase/firestore.rules`, IMPLEMENTED; semantics mirrored in a Dart emulator, never executed by tests)

* `isMember(storeId)` = signed in ∧ `exists(stores/{id}/members/{uid})` (`:33-35`). **Role is never checked.**
* `stores/{id}`: `get` if signed in ∧ (missing ∨ member) (`:54`, so "not found" ≠ "forbidden"); `list` denied; `create` with exact field set, counters 0, `hasData=false`, `createdBy == uid`, `createdAt == request.time`, env ∈ {test, production}, and `existsAfter` of own member doc + own index doc (`:59-75`); `update` by members, only `nextSeq/nextCode/hasData`, counters monotonic, hasData never back to false (`:78-85`); delete denied.
* `members/{uid}`: read by members; create only own `owner` doc in the store-creating commit (`!exists(store) ∧ getAfter(store).createdBy == uid`) (`:89-100`); update/delete denied.
* `devices/{deviceId}`: create by members with code matching `codes/{code}` after commit; update only `lastSeenAt` timestamp (`:102-121`).
* `codes/{code}`: create by members when the device (after) carries the code and `nextCode` grows by exactly 1 (`:123-132`). It does not check that the code equals `deviceCodeForIndex(old nextCode)`.
* `changes/{changeId}`: read by members; create-only with exact fields/types, `deviceId` an existing device, version bound, payload string for upsert / null for delete, `receivedAt == request.time`, and `get(store).nextSeq < seq ≤ getAfter(store).nextSeq` (`:134-162`).
* `users/{uid}/stores/{id}`: read/create only by that uid with membership after commit and matching environment (`:167-178`).
* Catch-all deny (`:181-183`).

**Not enforced by the cloud (by design, documented):** role/permission of a member; which device a member pushes as (`deviceId` is not bound to `request.auth.uid` — any member can push as any registered device); payload content (opaque string — a member can push any row of any table, e.g. a `users` row with role owner and a known PIN hash, new prices, settings); rate/volume; store-counter abuse (a member may bump `nextSeq`/`nextCode` arbitrarily upward). "A member is trusted with the whole store" (`firebase-sync.md:189`).

### 1.17 Environment test / production (IMPLEMENTED)

`StoreEnvironment{test, production}`; unknown wire value parses as `test` (`transport.dart:13-26`). Fixed at creation (rules make it immutable). Demo DB (`demo_mode=1`) may only create/join `test` stores; a DB that was on a test store cannot create a production store; the UI shows a persistent «Тестовый магазин» badge. Both environments now live in the same Firebase project (`dreampos-37b53`) → test traffic consumes production quota.

### 1.18 Backup/restore interplay (IMPLEMENTED)

`BackupService.create` = `VACUUM INTO <Documents>/DreamPOS/backups/...sqlite` then scrubs secrets (`backup_service.dart:53-97`). Restore is staged as `<db>.restore` and applied at next boot (`main.dart:14`). A restored DB keeps store/device id/cursor, so the engine detects "copy" on the next pull and re-identifies (new letter). Uses `dart:io` `File` — native only.

### 1.19 Quotas/cost (as documented, `firebase-sync.md §5`, `SYNC_SETUP.md:238-265`)

Spark per project/day: 50 000 reads, 20 000 writes, 20 000 deletes; 1 GiB storage; 10 GiB/month egress. Sale with k lines ≈ `2 + 3k` changes; writes per push = changes + 2; reads per pull page = docs + 1 rule lookup; idle poll = 2 reads → up to 5 760 reads/register/day (30 s). Example from the doc: 2 registers × 12 h ≈ 1 000 three-line sales/day. First upload of > ~20 000 rows cannot finish in a day on Spark (`RESOURCE_EXHAUSTED`, resumes after reset). A joining register reads **the entire change log from seq 0** (`_connect` sets `pull_cursor = 0`, `sync_service.dart:899`).

### 1.20 Known limitations (documented by the project)

From `PROJECT_STATUS.md:80-89`, spec "Known limitations": never run against live Firebase; rules never run in the Firestore emulator (Java 11+ missing); void on one register + return on another counted twice (owner fixes manually); customer stats / cost price / PO receive status LWW; audit log not synced; joining DB's own users deactivated; parked change whose parent never arrives stays parked forever; stock count entered after completion elsewhere does not move stock; barcode/card collision judged differently may clear both; re-sign-in needed after restore; log never compacted.

---

## 2. Implications for DREAM DEV multi-tenant platform

### 2.1 Gap matrix

| Platform requirement | As-is | Status |
|---|---|---|
| Organization (tenant) entity | none; top level is `stores/{id}` | MISSING |
| Branches | none; 1 store = 1 DB file | MISSING |
| Warehouses, per-warehouse stock | single `products.stock_qty`; `stock_movements` has no location column (`tables.dart:95-107`; `type` comment lists `transfer` but no warehouse) | MISSING |
| Registers per branch | `registers` table (synced) + device letter codes + `register_id` in SharedPreferences (`settings_logic.dart:54`) — three loosely related identities | PARTIAL |
| Org-wide master data vs branch operational data | everything in one store log; every register pulls everything | MISSING |
| Custom roles / permission sets | hard-coded `Role→Perm` map (`permissions.dart:51-89`) | MISSING |
| Per-branch access for employees (cloud-enforced) | employees are PIN-only local users; cloud membership = full store access; `role` informational | MISSING |
| Employee invitations / onboarding | console-only member docs (`SYNC_SETUP.md:181-196`) | MISSING |
| Super Admin (cross-tenant read with audit) | none; project owner uses Firebase console (bypasses rules, no app-level audit) | MISSING |
| Subscriptions/tariffs/limits tenants can't write | 30-day trial *display* only from local `installed_at` (`settings_logic.dart:15`, `:289`; `about_section.dart:64`), nothing enforced; roadmap item 4 "Лицензирование/подписки (серверная часть)" | MISSING |
| Offline license grace | none | MISSING |
| Multi-currency, finance accounts | single store currency, `Money.currency` global static (`main.dart:18`), "currency cannot change after first sale" (D-004) | MISSING |
| Central audit log | `audit_log` local-only, int autoincrement ids | MISSING |
| Central conflict visibility | `sync_conflicts` local-only | MISSING |
| Server-side validation of writes | none (opaque payload, Spark, no Functions) | MISSING |
| Log compaction / snapshots for joiners | none; full replay from seq 0 | MISSING |
| Server-side read models (dashboards/back-office/admin) | none; the cloud has only change logs | MISSING |
| Web admin panel | web not supported (D-001); drift configured native-only | MISSING |
| Test/production separation | per-store `environment` field, same project | PARTIAL |
| Offline-first registers, convergence, derived caches | engine + tests | IMPLEMENTED (reusable) |

### 2.2 What can be reused as-is

* The **engine pattern** (triggers → outbox → full-row push → ordered log → per-part LWW → caches derived from ledgers → conflict journal) is sound and extensively tested; it generalises to more scopes if the log is partitioned.
* "Cache = Σ ledger" (`aggregates.dart`) extends naturally to `(product, warehouse)` balances, customer credit/installment balances, finance-account balances — provided the ledger rows needed for a balance are present on every device that shows/enforces it.
* Deterministic effect ids (UUID v5), sticky/initial statuses, parked orphans, per-change savepoints with `rejected`, idempotent push with `push_inflight`, device re-identification after restore — all directly reusable.
* `SyncTransport` interface (`transport.dart:302-348`) isolates the backend; Firebase was swapped in for Supabase without engine changes (D-026), so a different/added backend is feasible.

### 2.3 Local schema consequences (analysis)

* Every synced row needs a **scope**: at least `org_id` implicitly (one DB per org per device is acceptable) and `branch_id` / `warehouse_id` on operational rows (shifts, sales, returns, cash_movements, stock_movements, goods_receipts, inventory_counts, purchase orders, warranty claims, transfers). Today nothing carries it; numbered documents only carry `device_code`.
* `settings` is a flat KV with a device-local key list; must become **org / branch / device** scoped (currency, VAT, receipt footer, loyalty, return_days … are org- or branch-level decisions).
* Cross-branch balances (customer debt/bonus, gift cards, supplier balance, installments) are derived from rows that, in a partitioned design, are written in different branch streams. Example: gift card balance joins `sale_payments` with `sales` (`aggregates.dart:417-427`) — a branch that does not pull other branches' sales cannot derive it. These balances need **org-level ledgers** (e.g. a gift-card ledger, customer ledger in the org stream) instead of derivation from branch documents. (PROPOSAL)
* Credit limits / installments: offline LWW cannot enforce an org-wide limit across offline registers (today debt limits can be exceeded offline and are only surfaced, spec §6). The platform must decide: accept-and-surface (as now) vs require online authorization for credit sales above a threshold.
* Device codes are per store; with several branches in one org, `A-15` would repeat across branches in an org-wide back-office. Either assign codes org-wide (counter at org level; rules regex allows up to 4 letters) or prefix numbers with a branch code. `ux_sales_number` is unique on `(device_code, number)` per DB (`database.dart:245-250`).
* `users` (with PIN hashes) currently go to every register; branch-scoped staff would need either a users stream per branch or acceptance that all org staff exist on all devices.

### 2.4 Firestore model for org → branches → registers (PROPOSAL)

```
platform/config                                  (Super-Admin managed; console/Admin SDK only)
platformAdmins/{uid}                             (write: false for clients)
platformAudit/{id}                               (append-only)
billing/{orgId}                                  (plan, limits, status, validUntil, graceDays, signed license; write: false for clients)
orgs/{orgId}                                     (name, environment, createdBy, createdAt, status, nextCode)
orgs/{orgId}/members/{uid}                       (role, permissionSetId, branchIds[], status)
orgs/{orgId}/roles/{roleId}                      (custom permission sets; synced to devices)
orgs/{orgId}/branches/{branchId}                 (name, address, warehouses[])
orgs/{orgId}/branches/{branchId}/devices/{deviceId}   (code, registerId, enrolledBy, lastSeenAt)
orgs/{orgId}/streams/{streamId}                  (nextSeq, hasData, scope: 'org' | 'branch:<id>' | 'ledger')
orgs/{orgId}/streams/{streamId}/changes/{changeId}    (as today + branchId?, parts?, entity)
orgs/{orgId}/conflicts/{id}, orgs/{orgId}/audit/{id}  (append-only uploads of local journals)
```

* **Streams instead of one log**: an `org` stream (catalog, categories, prices, customers, suppliers, promotions, roles, users, org settings, org ledgers) + one stream per branch (shifts, sales, returns, cash, stock movements of its warehouses, receipts, counts). A register pulls `org` + its branch; an owner back-office device pulls all. The engine needs **a cursor per stream** (`sync_state.pull_cursor` is a single value today, `sync_service.dart:61`) and parking already tolerates cross-stream parent/child order (with the "parked forever" limitation).
* **Hot counter**: every push transaction updates `stores/{id}.nextSeq` (`firebase_transport.dart:915`). All registers of a log serialize on one document; Firestore guidance is roughly 1 sustained write/second per document (verify current limit) and the transport gives up after 5 ABORTED attempts (`:76`, `:680-682`). One log per org would not scale to many registers; per-branch streams bound contention to branch size.
* Lift routing metadata out of the opaque payload into top-level change fields (`branchId`, `parts`, maybe `warehouseId`) so rules and queries can see them.
* Keep test vs production in **separate Firebase projects** for the platform (today mixed by field in `dreampos-37b53`).

### 2.5 Rules for org-wide master data, per-branch operations, employees (PROPOSAL)

* `isOrgMember(org)`, `memberDoc(org) = get(orgs/{org}/members/{uid})`, `hasRole(org, roles)`, `canBranch(org, b) = memberDoc.role in ['owner','admin'] || b in memberDoc.branchIds`.
* `org` stream: read by all org members; create changes only for an allow-listed set of `entity` values, and for sensitive entities (`users`, `roles`, `settings`, prices) only by roles with that permission — rules can check the top-level `entity` field but **not** columns inside the payload. A cashier's sale legitimately writes the product's stat part (`stock_qty`, `cost_price`), so "cashier may write products only with `parts == 's'`" requires `parts` as a top-level field; even then the payload may carry other columns, and the receiver applies stat columns only (cost_price is a stat column and LWW-applied, so it stays forgeable). True field-level authorization needs server-side validation (write gateway) — not possible on Spark.
* Branch streams: read/create only if `canBranch(org, branchId)`; bind `deviceId` to the caller (device doc stores the enrolling uid / device credential) — today any member can push as any device.
* Member management: only owner/admin may create/update `members` (today only console). Rules can do this, but **custom claims** (cheaper than `get()` per request) need the Admin SDK in a trusted environment (Functions/Cloud Run on Blaze, or a self-hosted admin tool). Each rule `get()`/`exists()` is billed as a read and capped per request (10 for single-document requests, 20 for batched writes/transactions — verify current limits).
* Employee identity choice: (a) **device credentials scoped to a branch + employee PINs offline** (closest to today; staff never get cloud accounts), or (b) employee Firebase accounts with `branchIds` (enables per-person cloud audit, back-office logins). Note: with today's model every cloud member can read all PIN hashes; 4–8 digit PINs with 20 000 SHA-256 iterations are brute-forceable offline in little time once a hash is obtained, so (b) requires keeping `pin_hash` out of streams readable by non-admins.

### 2.6 Super Admin (cross-tenant read with audit) (PROPOSAL)

* Rules can grant cross-tenant **read** via `exists(platformAdmins/{uid})` or a custom claim, but **security rules cannot write anything on a read**, so per-read audit is impossible in rules alone. Options:
  1. **Access-grant pattern (works on Spark):** a super admin must first create an append-only `accessGrants/{uid}_{org}` doc `{reason, expiresAt, createdAt == request.time}`; tenant reads are allowed only while an unexpired grant exists. Audit = immutable grant log (per session, not per document).
  2. **Server proxy (Blaze):** super-admin panel has no direct Firestore read rights; a Cloud Run/Functions endpoint (Admin SDK) serves data and writes `platformAudit`.
  3. GCP Cloud Audit Logs "Data Access" for Firestore (must be enabled; billed via Cloud Logging) — verify coverage of end-user REST reads.
* Practical blocker: the cloud stores only change logs, not current state. A Super Admin "tenants / usage / last seen / sales totals" view needs **materialized read models** (server projection via Functions/BigQuery export, or trusted summaries) — not available on Spark without trusting clients.

### 2.7 Subscriptions/entitlements and offline grace (PROPOSAL)

* `billing/{orgId}` with `allow write: if false` (only console/Admin SDK) and read by org members. Rules **can** enforce some limits server-side without Functions, e.g. device enrollment `nextCode < get(billing/{org}).data.maxDevices`, branch creation count, or refusing `changes` creates when `request.time > validUntil + grace`.
* Blocking pushes on expiry creates divergence for offline registers; better: cloud keeps accepting pushes during grace, the app degrades features locally.
* Offline grace needs a **signed license** (JWS/Ed25519 signed by the platform, verified with an embedded public key) cached locally with `validUntil`, `graceDays`, limits and modules — a Firestore document alone can be edited in the local SQLite copy. Signing requires a trusted backend (Blaze or external). The repo has no signature-verification dependency (`crypto` covers hashes only).
* Clock rollback: the engine already keeps a monotonic `sync_state.hlc`; server time is available as `receivedAt` on change docs but is not returned to the engine today (`firebase_transport.dart:924-940`) — could be surfaced as a trusted time anchor. Local state is still tamperable (SQLite file, `refresh_token` plaintext).

### 2.8 Spark vs Blaze

| Concern | Spark (today) | Blaze |
|---|---|---|
| Cloud Functions / Cloud Run triggers | not available | available |
| Quotas | 50k reads / 20k writes per day **per project, shared by all tenants** | pay per operation, free tier still free |
| Server validation, projections, compaction, scheduled jobs, payment webhooks (Payme/Click/etc.) | impossible in-project | possible |
| Custom claims, license signing | only from an external trusted host with Admin SDK | Functions/Cloud Run |
| Identity Platform features (multi-tenancy, blocking functions, sign-up control) | not available (verify) | available as upgrade |

Arithmetic from the project's own numbers (`firebase-sync.md:213-218`): a 2-register shop open 12 h costs ≈ 5 800 reads/day idle + ≈ 40 reads per 3-line sale; at 200 sales/day that is ≈ 13 800 reads/day/shop, so 50 000 reads cover **~3–4 such shops in one project**. Hence: the SaaS must be on Blaze (or another backend). Polling cost could fall with streaming listeners, but Firestore's `listen` is gRPC/WebChannel only, not plain REST (verify), and FlutterFire Windows support was the reason to avoid it (`firebase-sync.md:16-19`).

### 2.9 Flutter web for an admin panel

* D-001: web not supported. `AppDatabase._openConnection` passes only `native:` options (`database.dart:99-103`); drift on web needs `DriftWebOptions(sqlite3Wasm, driftWorker)` (wasm build + worker assets), and D-017 Unicode `like/lower/upper` functions are registered through the native `setup:` callback (`sql_functions.dart`).
* `dart:io` used in `db_location.dart`, `backup_service.dart`, `sync_service.dart` (Platform, guarded), `pos_screen.dart`, `import_export.dart`, `statement_pdf.dart`, `report_table.dart`, `data_section.dart`, `settings_providers.dart` — needs platform abstractions for a web build (not verified by a web build).
* Running the POS engine in a browser means replaying a tenant's whole change log into browser storage (IndexedDB/OPFS) per admin session — slow, costly, impossible cross-tenant. A **separate admin web app over server-side read models** fits better than reusing the drift engine on web. Reusable for web: domain models, l10n ARBs, `http`-based REST client; Firestore REST and Identity Toolkit are callable from the browser (the Firebase JS SDK uses them; verify CORS for direct `http` calls).

### 2.10 Other platform constraints

* **Data residency:** customer PII (name, phone, e-mail, birthday) and staff PIN hashes travel in plaintext JSON payloads to Google regions (`europe-west3`, test `nam5`). Central-Asian personal-data localisation rules (e.g. Uzbekistan) may require local storage — needs legal review before choosing the platform backend (verify).
* **No compaction:** joiners replay from seq 0; storage grows forever (`SYNC_SETUP.md:313-316`). A platform needs snapshots (per-stream checkpoint + log truncation) → server job.
* **Tenant offboarding/deletion:** rules forbid deletes; only console/Admin SDK can delete.
* **Abuse:** the Web API key is public by design; sign-up control is unclear on Spark (see 1.15); App Check has no Windows attestation provider (verify) — platform onboarding should go through a controlled backend.
* **Hardware integrations:** none in sync scope; printers/scanners/scales are device-local (`printer_`, `hw_` setting prefixes are excluded from sync, `sync_tables.dart:175`).

---

## 3. Test strategy (as-is) and gaps

### 3.1 Inventory

88 `*_test.dart` files. Official: **682 tests + 15 screenshot tests** (`PROJECT_STATUS.md:61`). Static `test(`/`testWidgets(` call sites: 731 (some generated in loops, some skipped unless `SCREENSHOTS=1`).

| Area | Files | Static tests | Content |
|---|---|---|---|
| `test/core/sync/` | 16 (+ `sync_harness.dart`) | 191 | engine, transport, rules mirror, migrations, fuzz |
| `test/domain/` | 6 | 73 | pricing, sale, gift card, receipts, supplier ledger, core requests |
| `test/features/pos` | 6 | 58 | cart, payment dialog, checkout, gift sale, screen, ux |
| `test/features/settings` | 6 | 61 | settings logic/screen, **sync_section (9), sync_sign_up (12), sync_ux_screens (4)** |
| `test/features/products` | 4 | 55 | logic, repo, screen, ux |
| `test/features/purchasing` | 5 | 42 | logic, screen, supplier ledger screen, statement, ux |
| `test/features/marketing` | 5 | 36 | gift sale UI, repo, screen, promotion logic, ux |
| `test/features/reports` | 3 | 30 | report queries, screen, gift sales report |
| `test/features/customers` | 4 | 28 | logic, repo, screen, ux |
| `test/features/sales` | 5 | 28 | incl. `doc_number_display_test` (8) |
| `test/features/staff` | 4 | 24 | logic, screen, audit details, ux |
| `test/features/inventory` | 4 | 22 | logic, screen, receipt documents, ux |
| `test/features/shifts` | 4 | 21 | logic, screen, gift section, ux |
| `test/features/warranty` | 4 | 16 | logic, screen, act, ux |
| `test/features/notifications` | 2 | 13 | engine, screen |
| `test/features/dashboard` | 2 | 6 | screen, ux |
| `test/features/auth` | 1 | 4 | `setup_join_test` (join via wizard, FakeSyncServer) |
| `test/features/sync_display_fixes_test.dart` | 1 | 3 | shell shift chip, ky texts |
| `test/l10n_check_test.dart`, `l10n_ru_snapshot_test.dart` | 2 | 15 | missing/forgotten strings, ru snapshot |
| `test/core/sql_functions_test.dart` | 1 | 2 | Unicode LIKE/lower/upper |
| `test/ux/` | 2 (+ `harness.dart`) | 2 | screenshot harness (desktop 1440 / tablet 1024 / phone 390) |
| `test/live/firebase_live_test.dart` | 1 | 1 | real Firebase, skipped without env vars |

Sync test files (static counts): `firebase_transport_test` 48 (1 639 lines, includes `_FirestoreEmulator` at `:1241`), `sync_service_test` 26, `sync_review_fixes4_test` 21, `sync_review_fixes_test` 20, `sign_up_test` 15, `sync_review_fixes3_test` 13, `sync_review_fixes2_test` 11, `fake_server_test` 7, `migration_v5_test` 6 (v4→v5, real v4 file with gift cards, v5→v6, v6→v7, outbox pruning, half-migrated v4), `triggers_test` 6, `conflict_text_test` 5, `sync_scheduler_test` 5, `aggregates_test` 4, `doc_number_test` 2, `sync_random_test` 1 (3 devices, 300 random ops), `sync_fuzz_regression_test` 1 (4 registers, injected push/pull faults, fixed seeds). Sync-related total ≈ 230 static tests ≈ 30% of the suite.

### 3.2 Techniques used

* In-memory drift DBs (`test/helpers.dart` `memoryDb()`), real domain services, multi-device harness (`sync_harness.dart`, `dump`/`dumpDiff` full-table comparison).
* `FakeSyncServer` (`test/support/fake_sync_server.dart`): Firestore-equivalent semantics (seq, idempotent change id, codes, environment, membership) with fault injection (`failNextPush` before/after accept, `failNextPull`, `offline`).
* `FirebaseTransport` against `http/testing.dart` `MockClient` + an in-memory **Dart re-implementation of Firestore REST and of the rules** (refuses what the rules refuse).
* Invariant checks: identical synced data on all devices, `verifyAll` empty, nothing pending, no duplicate numbers, no rejected changes.
* Query-plan regression tests on aggregate SQL (`@visibleForTesting` SQL constants in `aggregates.dart`).
* Screenshot UX tests (`SCREENSHOTS=1`), l10n lint as a test.

### 3.3 Gaps

1. **Real rules never executed**: `firestore.rules` was only compiled (`firebase deploy --dry-run`); semantics are duplicated by hand in Dart (`firebase-sync.md:194-197`) — drift between the two is undetected. No `@firebase/rules-unit-testing` / emulator suite.
2. **Live Firebase never run** (`PROJECT_STATUS.md:55,81`); live test is opt-in via env vars and creates a store each run.
3. **No CI** in the repo (no `.github/`); analyze/test are manual.
4. **No volume/performance tests**: large catalogs (>10k–50k, roadmap item 5), first upload/join of a long log, Spark `RESOURCE_EXHAUSTED` mid-upload, hot-document contention with many registers (only one concurrent-writer test, `firebase_transport_test.dart:565`).
5. **No wall-clock skew tests** (only `version > maxSyncVersion` rejection, `sync_review_fixes4_test.dart:605`).
6. **No adversarial-member tests** (pushing forged `users`/prices, pushing as another device) — accepted by design.
7. **No device tests**: no `integration_test/`, Android never run on device, no hardware.
8. Nothing for platform features (tenancy, roles, entitlements) — expected.

---

## 4. Top architectural risks (for the platform decision)

| # | Risk | Evidence | Mitigation direction (PROPOSAL) |
|---|---|---|---|
| 1 | **Cloud is a trust-everything log**: any member can write any row (users with PIN hashes, roles, prices, settings) and push as any device; payload is opaque to rules | rules `:134-162`, `firebase-sync.md:187-189`, `SYNC_SETUP.md:171-175` | server-side write gateway or typed top-level fields + per-entity rules; device-bound credentials; Blaze |
| 2 | **Single global sequence per store** on one Firestore document — throughput ceiling and ABORTED storms as registers grow; one log per org won't scale | `firebase_transport.dart:882-922`, `maxAttempts = 5` | per-branch streams; sharded/server-assigned sequences |
| 3 | **Spark quotas are per project and shared by all tenants**; polling every 30 s is the main cost | `firebase-sync.md:199-224` | Blaze mandatory; listeners or adaptive polling; stream "head" docs |
| 4 | **No tenancy/branch/warehouse scope in local schema**; settings global; single currency static; single stock cache | `tables.dart`, `main.dart:18`, `sync_tables.dart:161-175` | schema v8+ with scope columns, scoped settings, per-warehouse ledgers |
| 5 | **Cross-branch balances derived from branch documents** (gift cards via sales, debt via customer ledger) break when logs are partitioned | `aggregates.dart:417-427` | explicit org-level ledgers for every cross-branch balance |
| 6 | **No server-side state / read models**: back-office, super-admin, BI, entitlements need projections the architecture doesn't have | `firebase-sync.md §2` (log only) | Functions/Cloud Run projections or a parallel relational backend |
| 7 | **Unbounded log, full replay on join**, no compaction, no deletes | `sync_service.dart:899`, rules deny deletes | stream snapshots + truncation (server job) |
| 8 | **Clock-based versions**: a register with a future clock wins LWW and pushes all clocks ahead (bounded only by 2200) | `sync_service.dart:1175`, `:147` | two-part HLC with drift bound, server-time anchor (`receivedAt`) |
| 9 | **Secrets and identity on the device**: refresh token plaintext in SQLite; PIN hashes on every device and cloud member; licensing is a local display | `sync_state`, `pin.dart:14`, `settings_logic.dart:15` | OS keystore, separate staff-secret stream, signed licenses |
| 10 | **Business invariants only surfaced, not prevented** (oversell, double gift redemption, void+return counted twice, debt limit) — hard for credit sales/installments across branches | spec §6, `PROJECT_STATUS.md:82-83` | online authorization for credit above threshold; corrective workflows from conflicts |
| 11 | **Conflicts and audit are per device** — no central owner/super-admin view | `localOnlyTables` `sync_tables.dart:50-59` | upload journals to append-only org collections |
| 12 | **Unproven in production**: never run on live Firebase, rules never emulated, no CI, no device runs | `PROJECT_STATUS.md:55,64-67,81` | emulator-backed rules tests in CI, live staging soak |
| 13 | **Web not supported**; drift native-only; `dart:io` across features | D-001, `database.dart:99-103` | separate admin web app on server read models |
| 14 | **Data residency** of PII in Google EU/US regions | D-026 regions | legal review before backend choice (verify) |

---

## Appendix — key file:line index

* Engine: `lib/core/sync/sync_service.dart` — SyncKeys 58-105; `@parts` 110; businessDataTables 115-135; maxSyncVersion 147; unique columns 152-156; conflict kinds 159-198; schedule 316-332; signIn/signUp 659-693; createStoreAndUpload 742-773; joinStore 850-887; enqueueEverything 909-923; disconnect 929-951; _doSync 970-1013; _retireJoinLocalUsers 1023-1068; _push 1077-1102; _preparePush 1112-1206 (version 1175); _pull 1233-1243; _reidentify 1260-1287; _validate 1308-1337; _applyBatch 1435-1523; _applyOne 1539-1704; _localWins 1723-1733; _applyDelete 1819-1853; _trimDraftOrderLines 1859-1899; _resolveUnique 1914-1969; _resolveNumber 1988-2026; conflicts 2031-2093; _record 2100-2118; scheduler 2122-2160.
* Tables/triggers: `lib/core/sync/sync_tables.dart` 12-271. Caches: `lib/core/sync/aggregates.dart` 7-36, 134-197, 207-330, 364-539.
* Transport: `lib/core/sync/transport.dart` 13-26, 32-56, 91-143, 163-243, 302-348, 357-369; `lib/core/sync/firebase_transport.dart` 73-90, 312-318, 357-390, 434-467, 663-689, 700-833, 839-980.
* Rules: `firebase/firestore.rules` 33-35, 54-87, 89-132, 134-162, 167-183; indexes `firebase/firestore.indexes.json`; `firebase.json`.
* DB: `lib/core/db/database.dart` 18-25 (effectId), 99-106, 210-224, 299-312, 360-401, 430-484; `lib/core/db/tables.dart` 13-21, 472-536.
* Auth/RBAC: `lib/core/permissions.dart` 4-89; `lib/core/security/pin.dart` 14-46; `lib/domain/services/auth_service.dart` 14.
* Boot/backup: `lib/main.dart` 11-32; `lib/core/db/db_location.dart` 51-81; `lib/features/settings/backup_service.dart` 53-97.
* Providers: `lib/core/providers.dart` 50-89.
* Docs: `docs/specs/multi-register-sync.md` (design + implementation notes 222-381), `docs/specs/firebase-sync.md` (§2 model, §3 ops, §4 rules, §5 quotas), `docs/SYNC_SETUP.md`, `DECISIONS.md` D-025 (246-301), D-026 (303-320).
