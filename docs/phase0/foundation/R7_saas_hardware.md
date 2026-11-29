# R7 — SaaS subscriptions & billing, Super-Admin back office, retail hardware from Flutter

_Research report for "DREAM DEV Universal POS & ERP" — PHASE ZERO input. Prepared 2026-11-27._
_Repo baseline: `C:/project/dreampos/.claude/worktrees/dream-dev-phase-zero-125e21` (branch `claude/dream-dev-phase-zero-125e21`, HEAD `33272df`). No repo file was modified._

## 0. How to read this report

| Tag | Meaning |
|---|---|
| **[V:Sn]** | Verified fact, taken from source *Sn* (list in §6). Where a page could not be fetched directly and the fact comes from a search-result snippet of that page, it is marked **[V~:Sn]** (lower confidence, re-check before relying on it). |
| **[A]** | Assumption / inference / general engineering knowledge not verified against a source in this session. |
| **[R]** | Recommendation for DREAM DEV design documents (opinion, not fact). |
| **IMPLEMENTED / PARTIAL / MISSING** | State of the current DreamPOS code base (verified by reading the repo, file:line given). |

pub.dev package figures (version, last publish date, pub points, likes, 30-day downloads, verified publisher, platforms) were pulled from the pub.dev JSON API (`https://pub.dev/api/packages/<name>` and `/score`, `/publisher`) on **2026-11-27** [V:S40]. "Publisher: none" = unverified uploader.

---

## 1. DreamPOS baseline relevant to R7 (what exists today)

### 1.1 Licensing / subscription / tenancy

| Area | State | Evidence |
|---|---|---|
| Trial | **PARTIAL (display only, not enforced)** | `const trialPeriodDays = 30;` "placeholder licensing" — `lib/features/settings/settings_logic.dart:14-15`; `trialDaysLeft(installedAt, now)` clamps backward clocks — `settings_logic.dart:286-294`; shown as a progress bar in About — `lib/features/settings/sections/about_section.dart:59-88`; clock starts when Settings is first opened (`installed_at`) — `lib/features/settings/settings_screen.dart:94-95`; `installed_at` is a per-install, non-synced key — `lib/core/sync/sync_tables.dart:156`. Nothing blocks any feature when the trial ends. |
| Plans / tariffs / entitlements / limits | **MISSING** | No table, setting or service for plan, feature flags, limits (branches/registers/users/SKUs). Grep for `licen/subscription/tariff` in `lib/` finds only the trial placeholder above. |
| License token / offline license | **MISSING** | — |
| Billing, invoices to tenants, payment of subscription | **MISSING** | Roadmap item 4 in `PROJECT_STATUS.md:95` ("Лицензирование/подписки (серверная часть)…автообновление"). |
| App version | **PARTIAL** | `const appVersion = '1.0.0'` hand-synced with `pubspec.yaml:19` (`version: 1.0.0+1`) — `settings_logic.dart:11-12`. No minimum-version / forced-update check. No `package_info_plus`. |
| Tenant model in cloud | **PARTIAL (single level: store)** | Firestore: `stores/{storeId}` (fields `name, environment, createdBy, createdAt, nextSeq, nextCode, hasData`) — `firebase/firestore.rules:51-87`; `members/{uid}` only `role: 'owner'` created with the store, never updated/deleted — `firestore.rules:89-100`; `devices/{deviceId}` (`code, name, createdAt, lastSeenAt`, only `lastSeenAt` updatable) — `firestore.rules:102-121`; `codes/{code}`, `changes/{changeId}`, `users/{uid}/stores/{storeId}`; catch-all deny — `firestore.rules:181-182`. `allow list: if false` on stores — `firestore.rules:55`. "A member is trusted with the whole store (… `role` is informational)" — `docs/specs/firebase-sync.md:189`. No organization → branch → warehouse/register hierarchy, no platform (super-admin) role. |
| Self-sign-up | Known gap | On Firebase Spark, e-mail self-registration with the public API key cannot be disabled without Identity Platform (D-026, `DECISIONS.md:223-224`). |
| Cost driver per tenant | Documented | Idle polling every 30 s → up to **5 760 Firestore reads per register per day**; 2 registers × 12 h ≈ 1 000 three-line sales/day inside Spark's 50 000 reads — `docs/specs/firebase-sync.md:205-222`. **Register count is the dominant cloud-cost driver** → natural pricing/limit unit [R]. |

### 1.2 Audit / monitoring

| Area | State | Evidence |
|---|---|---|
| Tenant audit log | **IMPLEMENTED locally, not synced** | `AuditLog` table: `seq, at, userId, action, entity, entityId, details` — `lib/core/db/tables.dart:449-457`. "Журнал аудита не синхронизируется (у каждой кассы свой)" — `PROJECT_STATUS.md:84`. |
| Sync health data | **PARTIAL** | Device heartbeat `devices/{id}.lastSeenAt` (register's own clock, "informational") — `firestore.rules:116-119`, written by `lib/core/sync/firebase_transport.dart:918`. Local `sync_conflicts` (`kind, entity, entityId, details, resolved`) — `tables.dart:520-529` (local-only). No server-side metrics, no crash reporting. |
| Platform audit, support access, feature flags, ticketing | **MISSING** | — |

### 1.3 Hardware

| Device | State | Evidence |
|---|---|---|
| Receipt printer | **PARTIAL (PDF through OS print dialog only)** | `Printing.layoutPdf` with page width from `receipt_width_mm` (58/80) — `lib/core/printing/receipt.dart:128-136`; gift slip — `lib/core/printing/gift_receipt.dart:177-185`; test print — `lib/features/settings/sections/devices_section.dart:287-335`; hint text "Receipts print through the system print dialog. Install the printer driver…" (`settingsPrinterHint`). A plain-text renderer exists for future ESC/POS: `String toText({int width = 42})` — `receipt.dart:56-58`. **No ESC/POS byte generation, no raw/direct transport, no auto-print without dialog** beyond `Printing` defaults. |
| Cash drawer | **MISSING** | No drawer-kick anywhere. |
| Barcode scanner | **IMPLEMENTED (HID keyboard wedge)** | Scanner field keeps focus on desktop, codes queued so fast scans don't merge — `lib/features/pos/pos_screen.dart:5, 90-135`; `parseScanInput` supports `qty*code` with Latin/Cyrillic "x/х" — `lib/features/pos/cart_controller.dart:383-401`; `looksLikeBarcode` = `^\d{4,}$` — `cart_controller.dart:404`; exact match on `barcode` or `sku` — `lib/core/widgets/pickers.dart:28-37`; setup tips (Enter suffix, EN layout) — `devices_section.dart:338-353`. **No camera scanning on Android, no serial/intent scanners, no DataMatrix/GS1 parsing.** |
| Weighted goods | **PARTIAL (manual weight entry)** | `unit: pcs | kg | g | l | m | pack`, quantities REAL with 3 decimals — `tables.dart:7-8, 71-77`; POS asks qty for fractional units — `lib/features/pos/pos_actions.dart:66-90`. **No scale integration, no weight-embedded barcode parsing.** |
| EAN prefix usage (conflict risk) | Fact | Internal product barcodes use prefix **`200`** — `lib/features/products/product_logic.dart:15-17`, generator `products_repo.dart:302-312`; loyalty card numbers are EAN-13 with prefix **`29`** — `lib/features/customers/customer_logic.dart:303-312`. Both sit inside the GS1 20–29 restricted-circulation range that label-printing scales also use (§4.4). |
| Label printer | **PARTIAL (PDF labels via driver)** | Price labels with EAN-13/EAN-8 symbology selection — `lib/features/products/price_labels.dart:37-41, 172`. No TSPL/ZPL. |
| Customer display | **MISSING** | — |
| Card terminal | **MISSING by decision** | D-014: card/transfer recorded manually (amount + reference) — `DECISIONS.md:75-77`; `SalePayments.method, amount, reference` — `tables.dart:309-319`. |
| Fiscal module / OFD | **MISSING by decision** | D-014. No fiscal columns in schema: `Products` (`tables.dart:72-91`) has no IKPU/MXIK, package code, marking flag; `SaleItems` (`tables.dart:294-308`) has no marking code; `Sales` (`tables.dart:270-293`) has no fiscal sign / QR / FM receipt id. |
| Hardware packages in pubspec | none | `pubspec.yaml:30-54` — only `printing`, `pdf`; no esc_pos/serial/scanner/display packages. |
| Real-device verification | not done | "Не проверено: чековый принтер, сканер штрихкодов, денежный ящик… Android-устройства" — `PROJECT_STATUS.md:64-66`. |

---

## 2. (A) Multi-tenant SaaS subscription & billing

### 2.1 Market reference: how POS/ERP vendors structure plans

| Vendor | Structure (verified) | Source |
|---|---|---|
| **MoySklad** (RU/CIS, tariffs from 1 Jul 2026) | Free (0 ₽, 5 employees, ≤100 products/counterparties/documents, 1 legal entity, 50 MB) · Start 495 ₽ (annual only) · Basic 1 120/1 400 ₽ · Prof 3 280/4 100 ₽ · Corp 7 840/9 800 ₽ per month (annual/monthly); legal entities 1/2/10/unlimited; individual user permissions from Prof. **Add-ons per month:** +employee 700 ₽, +point of sale 700 ₽, online-trade option 700 ₽, +1 GB 700 ₽, CRM 700 ₽, Marking 700 ₽; Production, Finance, Automations, Advanced loyalty 1 400 ₽ each. Discounts for 3/6/12-month prepayment (size not stated). Some per-tier user/POS numbers were not extractable. | [V:S20] |
| **Loyverse** | Free core (POS, 31-day analytics, essential inventory, loyalty, customer display, KDS, multi-store). Paid add-ons: unlimited sales history $5/store/mo; Employee management $5/employee/mo (global page) — **the US page states $25/store/mo and "no per-employee charges"** (conflicting regional pricing); Advanced inventory $25/store/mo. 14-day add-on trial, no card required; annual ≈ 2 months free. | [V:S21] |
| **Square for Retail** | Per-location pricing (Plus: US $89, CA $79, AU $109 per location/month); 30-day free trial of Plus; inactive locations are not charged. | [V:S22] |
| **Lightspeed Retail X-Series** | Cancellation ends access immediately; reactivation within **180 days** restores data, then permanent deletion; 30 days' notice before next billing date; paid "on ice" pause keeps data. | [V~:S23] (help page returned 403 to fetch) |

**[R] Plan model for DREAM DEV:** `Plan` (base tier with included quantities + feature set) + quantity add-ons (`extra_branch`, `extra_register`, `extra_user`, `extra_warehouse`) + module add-ons (e.g. `module.fiscal`, `module.installments`, `module.imei`, `module.expiry_batches`, `module.marking`, `module.multi_currency`, `module.api`) + business-profile templates (clothing / electronics / grocery / pharmacy / building materials) that only pre-configure features and do not by themselves change price. Charge per **register** (cost driver, §1.1) and per **branch**; users and SKUs as soft caps.

### 2.2 Entitlements and usage limits

- Stripe's model: create **Features**, attach them to **Products**; when a subscription becomes `active`, Stripe creates an **active entitlement** per feature; entitlements are revoked on cancellation (including automatic cancellation after failed payments); Stripe recommends **persisting entitlements internally** for fast checks; webhook `entitlements.active_entitlement_summary.updated` fires on change (summary carries max 10 entitlements); feature changes on existing subscriptions apply at the next billing period. [V:S17, S13]
- **[R] Entitlement schema** (server, per organization): `features: Set<String>` (boolean gates) + `limits: Map<String,int>` (`branches`, `registers`, `users`, `warehouses`, `skus`, `storage_mb`, `api_calls_day`) + `period_start/period_end` + `status`. Enforcement points:
  - **Creation-time hard limits** (server-checked): new branch / new register pairing (`devices` create in Firestore rules, `firestore.rules:106-115`) / new user. *Note [A]:* `stores.nextCode` cannot be used as "active register count" because restored or copied databases get a new letter (D-025 notes, `DECISIONS.md:166-167`); count `devices` with recent `lastSeenAt` or explicit "active seat" documents instead.
  - **Soft limits** (warn, allow X% overage, bill next period): SKUs, users, storage.
  - **Client-side checks** come from the signed license token (§2.7) because the POS works offline.
- **Never** make an offline sale fail because of a *soft* limit [R].

### 2.3 Trials

- Stripe: `trial_end` / `trial_period_days` (≤ **730 days**); a trial may start **without a payment method**; at trial end `trial_settings.end_behavior.missing_payment_method` = `cancel` | `pause` | `create_invoice` (`create_invoice` → `past_due` if still unpaid); `customer.subscription.trial_will_end` is sent "a few days before" the trial ends; when a trial ends (not paused) Stripe creates an invoice and charges it ≈1 h later; Stripe warns that card-less trials invite spam sign-ups. [V:S16]
- ChartMogul measures **trial-to-paid** by trial-start cohort (see §2.10). [V:S8]
- Market: Loyverse 14-day add-on trial without card [V:S21]; Square 30-day Plus trial [V:S22].
- **[R]** 14- or 30-day trial of the top tier, no card; at the end → `pause` (read-only, data kept) rather than `cancel`; trial bound to organization (not install) — the current per-install `installed_at` trial (`settings_logic.dart:14`) is trivially reset by reinstalling and must be replaced by a server-issued trial in the license token.

### 2.4 Proration on upgrade/downgrade

- Stripe example: upgrade from 10 → 20 USD/month at mid-period → credit −5 (unused old), debit +10 (remaining new) → **+5 USD**. Default granularity is **per second** (customisable to day/hour/week/month). `proration_behavior`: `create_prorations` (default; items invoiced with next invoice except special cases), `always_invoice` (invoice immediately), `none`. Negative prorations are **not refunded automatically** (they become credit). Discounted price is used for proration. `billing_mode=classic` credits at the *current* price; `flexible` credits at the *last billed* price (avoids crediting time never paid). Preview with `invoices.create_preview` + fixed `proration_date`. [V:S15]
- **Formula** (classic, single item, time-based):
  `remaining = (period_end − change_at) / (period_end − period_start)`
  `credit_old = −P_old × remaining` ; `debit_new = +P_new × remaining` ; `net = (P_new − P_old) × remaining` [V:S15 example; general form A].
- **[R] DREAM DEV:** prorate **by day** in integer minor units (D-004: `int` minor units, UZS decimals 0), round half-up per line, show preview before confirm; **upgrades immediate** (`always_invoice`-like), **downgrades at period end** (no credit notes needed, simpler in a market with manual/bank-transfer payments); quantity add-ons (extra register) prorated the same way; use "flexible" semantics (credit only what was actually paid).

### 2.5 Dunning, grace periods, statuses

- Stripe subscription statuses [V:S13]: `trialing`, `active`, `incomplete` (first payment must succeed within **23 h**), `incomplete_expired`, `past_due` (renewal failed; invoices continue; retries per settings), `unpaid` (retries exhausted; Stripe says **revoke access**; invoices continue as drafts), `canceled` (terminal), `paused` (trial ended without payment method with `pause`).
- Smart Retries: enabled by default for new accounts, **up to 8 retries within 2 weeks**; window selectable 1 w / 2 w / 3 w / 1 m / 2 m; custom schedule up to **3 retries** with day offsets; no retry on hard declines (`lost_card`, `stolen_card`, `authentication_required`, …); final state after last retry: **cancel / mark unpaid / leave past_due / pause**. [V:S14]
- Shopify: store is **frozen** after missed bill / repeated failed payments: admin access lost, storefront and checkout blocked until paid. [V~:S24]
- **Stripe is not available to businesses in Uzbekistan, Kazakhstan or Kyrgyzstan** [V:S18] → DREAM DEV needs its **own billing engine** (subscription state machine, invoices, dunning) and local collection: Payme Business "Subscribe API" (card binding/tokenization, JSON-RPC 2.0, `cards.create` — documented by an *unofficial* mirror) [V~:S27], Click merchant API [V:S28], bank transfer against invoice (typical for B2B in UZ) [A].
- **[R] State machine** (server-authoritative, mirrored into the license token):
  `trialing → active → past_due (grace G1 = 7 days: full function, banner + notifications) → restricted (G2 = 7–14 days: back-office read-only, POS can still sell offline? — business decision) → suspended (no sync, no new documents; login + export only) → canceled → retention window → purge`.
  Dunning messages via SMS/Telegram/e-mail at D-3, D0, D+1, D+3, D+7 [A: channel preferences in UZ unverified].

### 2.6 Suspension vs read-only mode; data retention after cancellation

- Patterns observed: immediate loss of access + recoverable window (Lightspeed X-Series 180 days [V~:S23], Lightspeed VT 90 days [V~:S23]); frozen store until paid (Shopify) [V~:S24]; Square: after 30 days the Dashboard can still be viewed but payments cannot be processed [V~:S22-AU help, from search snippet].
- Legal constraints in Uzbekistan:
  - Mandatory retention of tax returns and supporting documents reduced **from 5 to 3 years** from 2024 [V~:S25] → the tenant (not DREAM DEV) is obliged, but DREAM DEV must let them **export** sales/fiscal/stock journals before purge [R].
  - Personal-data localization: the 2021 Art. 27-1 rule (store citizens' data on servers physically in Uzbekistan) was **narrowed by an amendment signed 26 March 2026**: mandatory in-country storage now only for biometric/genetic data and telecom subscriber data; other personal data may be stored abroad in countries recognised as adequate (49 countries approved by an August 2026 resolution). [V~:S26] — **verify on lex.uz**; relevant because DreamPOS cloud is in `europe-west3` (Frankfurt) (D-026, `DECISIONS.md:220-221`); whether Germany is in the approved list was **not verified**.
- **[R] Retention policy:** `canceled` → data kept read-only/exportable for 90 days (reactivation restores everything) → cloud purge; local SQLite on the tenant's PC is the tenant's property and is **never remotely wiped** (aligns with D-025 "Сервер ничего не удаляет", `DECISIONS.md:161`); purge job writes a platform audit record.

### 2.7 Offline license tokens for an offline-first client

- Keygen (licensing vendor) recommends **license files** for offline/air-gapped use: generated by API, moved by e-mail/USB; signed with **Ed25519** or **RSA-2048**, optionally **AES-256-GCM** encrypted; signed keys prefer `ED25519_SIGN` (ECDSA P-256 for FIPS); license files carry an expiry; *embedded data is immutable* (so renewal = re-issue); common embedded values: offline-use duration, **grace period after expiry**, **max app version**, hardware identifiers, licensee. [V:S19] License files have a TTL (default 30 days per Keygen's cryptography docs) [V~:S19].
- JWT registered claims `iss, sub, aud, exp, nbf, iat, jti` (RFC 7519); EdDSA for JOSE (RFC 8037). [A: standards, not fetched]
- Dart packages [V:S40, S82]:

| Package | Version / date | Points / likes / 30-day dl | Note |
|---|---|---|---|
| `dart_jsonwebtoken` | 3.4.1 / 2026-04-19 | 160 / 360 / 2.19 M | Supports HS*, RS*, PS*, ES*, **EdDSA (ed25519)**; throws `JWTExpiredException`; leeway option not documented on the page. |
| `cryptography` | 2.9.0 / 2025-11-21 | 130 / 316 / 1.55 M | Ed25519 primitives (dint.dev). |
| `ed25519_edwards` | 0.3.2 / 2026-08-25 | 160 / 13 / 0.75 M | pure-Dart Ed25519, unverified uploader. |
| `jose` | 0.3.5+2 / 2026-03-31 | 160 / 73 / 42 k | JWS/JWE. |
| `flutter_secure_storage` | 11.2.0 / 2026-09-16 | 160 / 4 512 / 6.66 M | Store token + monotonic clock high-water mark (Windows: DPAPI-backed [A]). |

- **[R] DreamPOS license token (JWS compact, EdDSA, `kid` for key rotation):**
  ```json
  {"iss":"dreamdev-licensing","aud":"dreampos","sub":"<orgId>","jti":"<uuid>",
   "iat":…, "nbf":…, "exp": iat + 14 d, "grace_until": exp + 14 d,
   "dev":"<deviceId/register code>","branch":"<branchId>","env":"production|test",
   "status":"trialing|active|past_due|restricted|suspended",
   "plan":"pro","feat":["fiscal","imei","installments"],
   "lim":{"branches":3,"registers":5,"users":20,"skus":50000},
   "minApp":"1.4.0","syncProto":7}
  ```
  Client rules: verify signature with bundled public keys; `aud`, `dev` must match; `now ≤ exp` → normal; `exp < now ≤ grace_until` → normal + banner; `now > grace_until` → restricted mode; **clock-rollback guard**: persist `max(server_time_seen, local_now)`; if `local_now < high_water − 10 min` treat as tampered → require online refresh; server time from Firestore commit timestamps (rules already use `request.time`) or HTTP `Date` header. Token refreshed on every successful sync. Signing key lives only server-side (Cloud Function / separate service) — [A] Cloud Functions require the Blaze (pay-as-you-go) plan; current project runs on Spark (D-026) — verify.

### 2.8 Add-ons
See MoySklad add-on list (per-unit 700 ₽ / module 1 400 ₽) [V:S20] and Loyverse per-store/per-employee add-ons [V:S21]. **[R]** model add-ons as separate subscription items (quantity × unit price) so proration and MRR movement classification work per item (ChartMogul: buying/cancelling an add-on while another subscription stays active = Expansion/Contraction, not New/Churn [V:S1]).

### 2.9 Multi-currency for subscriptions
ChartMogul creates **no MRR movement for exchange-rate fluctuations** [V:S1]. **[R]** price plans in UZS (primary) + USD/KZT/KGS price books; report MRR in one reporting currency at a fixed monthly rate; store amounts as integer minor units per currency (D-004).

### 2.10 SaaS metric definitions & formulas (as used by ChartMogul / Stripe / Baremetrics)

| Metric | Definition / formula | Source |
|---|---|---|
| **MRR** | Σ over paying subscriptions of *(recurring amount actually paid, after recurring discounts) ÷ months in billing interval*. Annual $60 → $5 MRR. **Excludes one-time / setup / consulting fees**; discounted price counts (20 % off $10 → $8). Taxes and usage not addressed by the page — [A] exclude VAT. | [V:S2] |
| **ARR** | `ARR = MRR × 12` | [V:S2] |
| **MRR movements** (6 types) | **New Business** (lead's first subscription), **Expansion** (upgrade, additional subscription/add-on, discount ending), **Contraction** (downgrade, cancelling one of several subscriptions, discount applied), **Churn** (cancels *last* subscription), **Reactivation** (previously churned customer pays again), **Neutral** (change with no MRR impact). Movement value = MRR after − MRR before; Σ movements = MRR. Edge cases: pause → by setting (default no movement; or Churn on pause + Reactivation on resume); FX changes → no movement; cancel + buy pricier plan = Churn + Reactivation unless subscriptions are connected (→ Expansion); related events within e.g. 60 min may be grouped. | [V:S1] |
| **Net new MRR** | `NetNewMRR = New + Expansion + Reactivation − Contraction − Churn` ; `MRR_end = MRR_start + NetNewMRR` (Neutral = 0) | [A: arithmetic consequence of S1] |
| **Customer (logo) churn rate** | ChartMogul: customers at start who churned during the period and did **not** reactivate, excluding churners who joined during the period, ÷ customers at start. Example: 100 at start, 12 churn, 1 of them reactivates, 1 had joined in-period → (12 − 2)/100 = **10 %**. | [V~:S5] |
| **Gross MRR churn rate** (revenue churn) | `(Churn MRR + Contraction MRR) ÷ MRR at start of period`; never < 0. | [V:S4] |
| **Net MRR churn rate** | `(Churn + Contraction − Expansion − Reactivation) ÷ Starting MRR`; negative = net expansion. | [V:S3] |
| Logo vs revenue churn | Logo churn counts customers; revenue churn counts MRR — a few large churns can give low logo churn but high revenue churn and vice versa. ChartMogul advises focusing on the **gross** number to understand churn. | [V:S4, S5] |
| **NRR** (Stripe) | `NRR % = (Beginning recurring revenue − MRR lost from churned customers − MRR lost from downgrades + revenue from upgrades) ÷ Beginning recurring revenue × 100`; **excludes revenue from customers acquired in the period**; reactivation not addressed. | [V:S9] |
| **GRR** (Stripe) | `GRR % = (Recurring revenue at end of period − upsell/expansion revenue during period) ÷ recurring revenue at start × 100`; ignores expansion → ≤ 100 %. Equivalent cohort form `(Start − Churn − Contraction) ÷ Start` when end revenue is measured on the starting cohort only [A]. Stripe cites 2025 SaaS medians **NRR 102 %, GRR 91 %**. | [V:S10] |
| **ARPA** (= ARPU/ARPC) | `ARPA = total MRR in period ÷ number of paying customers` (5 customers, $1 500 → $300). | [V:S6] |
| **LTV** | ChartMogul: `LTV = ARPA ÷ (6-month trailing average customer churn rate)` ($100 / 5 % = $2 000), no gross margin. Baremetrics: `LTV = ARPU ÷ user churn rate`, no margin; margin-adjusted variant `ARPU × gross margin ÷ churn` exists but Baremetrics does not use it — pick one and stay consistent. | [V:S7, S11] |
| **CAC** | `CAC = sales & marketing spend in period ÷ new customers acquired in period` | [A: standard] |
| **CAC payback (months)** | `CAC ÷ (ARPA_new × gross margin %)`; company-level: `S&M spend ÷ (New MRR × gross margin %)`; expansion & churn excluded. No Stripe/Baremetrics formula found. | [V~:S12] |
| **Trial-to-paid conversion** | ChartMogul: customers who **started a trial in the interval** and later subscribed to a paid plan ÷ customers who started a trial in that interval; numerator can grow retroactively (May 50 % → 70 % after July conversions). Recommended fixed windows (e.g. 14-day rate for a 14-day trial; 30/45/90-day). Separate "trial-to-free-or-paid". | [V:S8] |

**[R]** Super-admin "Revenue" dashboard should store *events* (subscription item created/changed/cancelled with before/after MRR) so every metric above is recomputable; never store only current MRR.

---

## 3. (B) Super-admin / back-office panel for B2B SaaS

### 3.1 Tenant list & health score
- Gainsight groups health inputs into **behavioral** (feature adoption, login frequency), **support** (ticket volume, resolution time) and **relationship/sentiment** (exec engagement, CS interactions); example weights **usage 40 %, support 25 %, sentiment 20 %, executive engagement 15 %**, tuned per segment (onboarding accounts weighted to activation and support volume). Usage-only scores mislead; absence of tickets can itself be a risk. [V:S30]
- **[R] POS-specific health signals** (per org/branch/register): days since last sale synced; registers active (heartbeat < 24 h) vs paid; sales/day trend vs 4-week baseline; sync lag & error rate (§3.5); open conflicts (`sync_conflicts`, today local-only → must be reported up); payment status / days past due; trial progress (activation milestones: first product import, first sale, first Z-report, second register paired); app version age; support tickets in 30 d. Score 0–100, bands green/yellow/red, with the reason list visible.
- **[R] Tenant list columns:** org name, business profile, plan & status, MRR, branches/registers (used/limit), last activity, health band, app versions in use, environment (`test`/`production` — exists today as `stores.environment`, `firestore.rules:41-43, 61-71`), owner contact, sales rep.
- Gap [A]: the cloud stores only the change log `stores/{s}/changes` (D-025/D-026), not queryable current state; KPIs for the panel need **server-side aggregation** (Cloud Function / backend consuming changes, or per-device daily summary docs written by the client).

### 3.2 Impersonation / support access (consent + audit)
Verified control set from vendor guidance [V:S31]:
- **Time-bounded** sessions (~30 min, auto-expire, new session to extend).
- **Reason code + ticket/case ID** required; scope limited to the specific tenant/user/task; separation of duties (support vs billing vs security).
- **Explicit consent/approval**: e.g. Okta requires approval by the customer's Super Admin before impersonation; delegated approval by account owner.
- **Immutable audit**: actor, target, start/end, reason, IP/device; separate events for grant / extend / revoke / end; real-time alert when impersonation starts; consider notifying the impersonated user. Audit deters only after the fact — combine with preventive controls.
- **[R] DreamPOS specifics:** the source of truth is the tenant's **local SQLite** (D-002), so "log in as tenant" can only mean (a) read-only access to a cloud replica rebuilt from `changes`, or (b) the tenant starting a remote-desktop support session. Implement a tenant-side toggle "Allow DREAM DEV support access until <date>" stored in the org document; super-admin rules/Admin-SDK code check `supportGrant.expiresAt > request.time`; default **read-only**; any write by support is a normal change with `actor=platform:<staffId>` plus a platform audit row.

### 3.3 Feature flags
- Fowler's four toggle categories [V:S32]: **Release** (transitional, days–weeks, static), **Experiment** (hours–weeks, per-request cohort), **Ops** (mostly short-lived; long-lived *kill switches*; must change fast without redeploy), **Permissioning** (can live years, per-user dynamic). Manage toggle debt: removal task when added, expiry dates / "time bombs", cap the number of active toggles, record owner/description/expiry.
- **[R]** Separate *entitlements* (commercial, per plan — §2.2) from *feature flags* (technical rollout/kill switch). Flags resolved server-side → embedded in license token or a cached `platform/flags` doc with TTL so offline registers keep the last known value; precedence: global default < plan < org override < device override.

### 3.4 Minimum app version / forced update
- Firebase guidance: Remote Config param `minimum_version` (block below), optional `latest_version` (dismissible prompt), **always ship safe in-app defaults** in case fetch fails, test with a small group before raising, real-time listener for urgent cases. [V:S33]
- `upgrader` 14.0.0 (2026-11-14, 150 pts, 2 494 likes): checks App Store, Google Play (scraping), or an **Appcast** RSS (the only option on Windows); `minAppVersion` hides Later/Ignore (forced prompt, not a hard block); `sparkle:criticalUpdate` in Appcast does the same. [V:S34, S40] `package_info_plus` 10.2.2 (Flutter Favorite) reads the running version. [V:S40]
- DreamPOS uses Firebase via **REST without FlutterFire** (D-026) → the Remote Config client SDK is not available as-is [A]. **[R]** publish `platform/config {minApp, latestApp, syncProto, maintenance}` as a Firestore doc readable by any signed-in user, and duplicate `minApp/syncProto` in the license token; **hard-block only sync** (not offline selling) when `syncProto` is incompatible; prompt for update otherwise. Windows auto-update needs an installer/updater (MSIX/Inno Setup — roadmap item 4).

### 3.5 Platform monitoring
- Google SRE "four golden signals": **latency, traffic, errors, saturation** (SRE book ch. 6); errors include explicit (5xx), implicit (wrong content) and policy (too slow). [V:S38]
- **[R] DreamPOS metrics:** *sync lag* per device = `stores.nextSeq − device pull cursor` (in changes) and `now − oldest unsent sync_outbox.at` (in seconds); push/pull success rate and error codes (`RESOURCE_EXHAUSTED`, `PERMISSION_DENIED` — already mapped in `docs/specs/firebase-sync.md:152`); conflicts by kind per day; Firestore reads/writes per tenant vs quota (cost guard, §1.1); app crashes (needs a crash reporter — none today); devices with `lastSeenAt` > 24 h on an active plan; clock skew (device clock vs `request.time`). Requires a small telemetry upload (daily counters) because the client is offline-first.

### 3.6 Support ticketing
- **[A/R]** Integrate an existing help-desk (Zendesk/Freshdesk/Intercom-type) or a Telegram-bot front end (Telegram is the dominant messenger in UZ — not verified) rather than building one; from the app: "Report a problem" → attaches diagnostics bundle (app version, device code, sync state, last 200 audit rows, **no PINs/tokens**). Tickets linked to org ID so health score and impersonation reason codes reference them.

### 3.7 Audit logs
- OWASP Logging Cheat Sheet [V:S35]: log authn successes/failures, authz failures, session anomalies, **admin and high-risk actions** (privilege changes, break-glass use, data export/import, key rotation), config changes, suspicious business-logic activity; each entry: *when* (event + log time, correlation id), *where* (app, version, host, code location), *who* (user, source IP/device), *what* (type, severity, security flag, description, object, result, reason). **Never log** passwords, tokens, session ids (hash if needed), keys, card data, government IDs. Protect: tamper detection, read-only storage, restricted & logged access, TLS transport, separate least-privilege writer account, structured JSON, CR/LF sanitisation, retention period.
- **[R]** Two separate logs: **tenant audit** (exists locally, `tables.dart:449-457`; must become synced/append-only for multi-register orgs — today each register has its own) and **platform audit** (super-admin actions, impersonation, plan changes, refunds, purges) — append-only, not editable by any platform role, retained ≥ 3 years.

### 3.8 Security of the platform side
- Firebase **MFA (TOTP, SMS) requires upgrading to Firebase Authentication with Identity Platform**; TOTP needs Admin Node SDK ≥ 11.6.0, Android SDK ≥ 22.1.0; sign-in then raises `auth/multi-factor-auth-required`. [V:S36] The same upgrade is what D-026 says is needed to disable self-sign-up (`DECISIONS.md:223`).
- **Custom claims** (Admin SDK) for roles: payload ≤ **1000 bytes**, propagate on next ID-token refresh / re-login / forced `getIdToken(true)`, use only for access control. [V:S37] In Firestore rules they appear as `request.auth.token.<claim>` [A: standard syntax, the fetched page showed RTDB `auth.token.admin`].
- Tenant isolation: never trust a client-supplied tenant id; every query scoped server-side; AWS SaaS Lens SEC-2 asks how cross-tenant access is prevented; an OWASP multi-tenant cheat sheet is only a **proposal** (not published). [V~:S39]
- **[R] Platform roles (least privilege):** `platform_viewer`, `support_l1` (read tenant metadata, no data), `support_l2` (consented read-only data), `billing` (plans, invoices, refunds), `sales` (trials, discounts within limits), `platform_admin` (flags, versions), `super_admin` (role management; break-glass, 2-person rule for purge). Mandatory TOTP for all staff, short sessions, IP allow-list for the admin app, separate Firebase project or at least separate hosting origin for the admin panel, service-account keys never on laptops.

---

## 4. (C) Hardware integration from Flutter (Windows + Android) for retail

### 4.0 Summary matrix

| Device | Recommended approach — Windows | Recommended approach — Android | Maturity of Dart ecosystem | Main risks |
|---|---|---|---|---|
| ESC/POS receipt printer | Own `RawTransport`: **winspool RAW** (installed queue) + **TCP 9100** + serial/BT-SPP COM; bytes from `esc_pos_utils_plus`/`flutter_esc_pos_utils` | USB host / BT classic / TCP 9100; vendor SDK for Sunmi/iMin built-ins | Medium: byte generators popular but stale; transports fragmented | Cyrillic/Uzbek/Kyrgyz code pages; driver/XPS path; BT pairing |
| Cash drawer | `ESC p` via printer DK port | same / Sunmi API | High (1 command) | wrong pin/pulse; opening without sale |
| Barcode scanner | **HID wedge (done)** + optional COM mode | HID wedge; **camera** `mobile_scanner`; Sunmi/Zebra broadcast intents | High (HID, camera on Android) | DataMatrix `GS` loss in wedge mode; keyboard layout |
| Weighing scale (POS) | Serial/USB-VCP driver per protocol (CAS, Масса-К, Штрих, MT-SICS) | `usb_serial` + same drivers | Low: no mature scale package | many protocols; certification; unstable weight |
| Label-printing scale barcodes | Parse EAN-13 prefix 2x template | same | n/a (pure Dart) | prefix collisions with DreamPOS `200`/`29` |
| Label printer | Generate **TSPL/ZPL** strings → same raw transports; PDF fallback (exists) | same | Low (young packages) | Cyrillic fonts/code pages, label calibration |
| Customer display | 2nd window on 2nd monitor (`desktop_multi_window` + `screen_retriever`/`window_manager`); VFD via COM (CD5220/Epson) | Android `Presentation` (`flutter_presentation_display`, `presentation_displays`); Sunmi LCD via `sunmi_printer_plus` | Medium (Windows), Low–Medium (Android) | per-window engines/plugins; device-specific dual screens |
| Card terminal (Uzcard/Humo) | Bank ECR SDK/protocol under contract (USB/RS-232/Ethernet PIN pad) | Run on Android smart-POS + bank app integration (intent/SDK) | None public | no public spec; per-bank certification |
| Fiscalization (UZ) | Integrate a registered **virtual cash register provider API** (e.g. E-POS REST; Multikassa) | same; or 2-in-1 smart POS | None public on pub.dev | regulation changes; FM/online dependency; IKPU & marking data |

### 4.1 ESC/POS receipt printers

**Verified facts**
- Windows raw printing (bypass driver): `OpenPrinter` → `StartDocPrinter` with `DOC_INFO_1.pDatatype = "RAW"` → `StartPagePrinter` → `WritePrinter` → `EndPagePrinter` → `EndDocPrinter` → `ClosePrinter`; **WritePrinter is not supported for XPS/OpenXPS print paths** (use XPS Print API / `XPS_PASS` for XPSDrv). [V:S47]
- Network: raw TCP **port 9100** (JetDirect/AppSocket/RAW): open a socket, stream data; may be refused while busy; no security. [V:S48] (ESC/POS over 9100 is standard practice for LAN receipt printers [A].)
- Bluetooth on Windows: Microsoft supports **SPP** (virtual COM ports created on pairing; use the *outgoing* port) but recommends **HCRP**; BLE does not create COM ports. [V:S49]
- ESC/POS code pages: `ESC t n` selects the character table; on Epson **n = 17 = PC866 (Cyrillic #2)**, persists until `ESC @`/reset; other vendors number differently (NCR: 7 = CP866). [V:S45]
- **CP866 lacks** Kyrgyz **Ң ң Ө ө Ү ү**, Uzbek-Cyrillic **Қ қ Ғ ғ Ҳ ҳ** and the modifier letter **ʻ (U+02BB)** used in Uzbek Latin (oʻ, gʻ); it has **Ў ў** (0xF6/0xF7). [V:S46] DreamPOS prints receipts in ru/uz/ky/en (`receipt_locale`, D-024) and already patched fonts for ʻ (`PROJECT_STATUS.md:45`).
- `esc_pos_utils_plus` (2.0.4, 2024-09-01, 140 pts, 126 likes, **132 k dl/30d**, publisher mylekha.app, all platforms): `Generator` with `text()`, `row()`, `barcode()` (UPC-A/E, EAN-13/8, CODE39, ITF, CODABAR, CODE128), `qrcode()` (native; or render PNG and `image()`), `image()` (`ESC *`), `imageRaster()` (`GS v 0` / `GS ( L`), `cut()`, `beep()`, **`drawer({PosDrawer pin = PosDrawer.pin2})`**, `CapabilityProfile.load('<model>')` for code tables, `setGlobalCodeTable()`. **`text()` encodes with `latin1.encode`** (or GBK for Kanji) → Cyrillic cannot be printed through `text()`; use `textEncoded(Uint8List)` with your own CP866/CP1251 encoder or `rawBytes()`. Known bug: `beep(n > 9)` drops the extra beeps. [V:S41]
- `flutter_thermal_printer` 2.3.0 (2026-09-10, 140 pts, 143 likes, 9.7 k dl): Android BT/BLE/USB/Wi-Fi, Windows BT/BLE/USB/Wi-Fi, iOS no USB; depends on `esc_pos_utils_plus`; advises installing **XPrinter driver** on Windows/macOS; macOS network scan only finds installed queues; BLE default 10 s stabilisation delay. Windows USB API not documented. [V:S42]
- `print_bluetooth_thermal` 1.2.5 (2026-09-28, 160 pts, 169 likes, **130 k dl**): Android requires the printer to be **paired in system settings first**, needs `BLUETOOTH_CONNECT` on Android 12+; Windows via `win_ble` (BLE) and lacks `writeString`, `bluetoothEnabled`, permission checks; images/QR/barcodes need `esc_pos_utils_plus`. [V:S43]

**Package maturity (pub.dev, 2026-11-27)** [V:S40]

| Package | Ver / last publish | Points / likes / 30-d dl | Publisher | Platforms | Verdict |
|---|---|---|---|---|---|
| `esc_pos_utils_plus` | 2.0.4 / 2024-09-01 | 140 / 126 / 132 314 | mylekha.app | all | De-facto byte generator; **stale 2+ years**; latin1 text limitation. |
| `flutter_esc_pos_utils` | 1.0.1 / 2024-05-03 | 160 / 169 / 11 617 | lithos.in | all | Alternative generator, also stale. |
| `esc_pos_utils` (original) | 1.1.0 / 2021-09-21 | 130 / 160 / 10 515 | tablemi.com | all | Abandoned. |
| `esc_pos_printer` | 4.1.0 / 2021-09-21 | 110 / 402 / 3 988 | tablemi.com | — | Abandoned (network printing). |
| `flutter_esc_pos_network` | 1.0.3 / 2024-05-03 | 130 / 30 / 1 455 | lithos.in | no web | Thin TCP 9100 sender — trivial to replace with `dart:io Socket`. |
| `flutter_thermal_printer` | 2.3.0 / 2026-09-10 | 140 / 143 / 9 714 | sunilflutter.in | Android, iOS, Windows, macOS | Most complete multi-transport plugin; young (2024). |
| `print_bluetooth_thermal` | 1.2.5 / 2026-09-28 | 160 / 169 / 130 271 | none | Android, iOS, Windows, macOS | Good for Android BT; Windows = BLE only. |
| `flutter_pos_printer_platform_image_3` | 1.2.4 / 2024-12-06 | 110 / 58 / 2 276 | none | Android, iOS, Windows | Fork of a **discontinued** plugin (`flutter_pos_printer_platform` is `is:discontinued`). |
| `thermal_printer` | 1.0.5 / 2024-02-02 | 110 / 38 / 420 | codingdevs.com | Android, iOS, Windows | Stale. |
| `blue_thermal_printer` | 1.2.3 / 2022-07-19 | 140 / 285 / 6 390 | kakzaki.dev | Android, iOS, macOS | Abandoned. |
| `flutter_usb_printer` | 0.3.2 / 2026-08-18 | 150 / 28 / 3 300 | mylekha.app | Android | Android USB host raw write. |
| `windows_printer` | 0.2.1 / 2025-05-26 | 150 / 14 / 2 399 | manasbasnet.com | Windows | Raw printing to Windows queues; small. |
| `printing_ffi` | 0.0.11 / 2025-09-25 | 160 / 19 / 866 | shreeman.dev | Windows, Linux, macOS | Early. |
| `win32` | 6.4.0 / 2026-08-05 | 160 / 958 / 12.7 M | halildurmus.dev (Flutter Favorite) | Windows | FFI base for own winspool code (whether 6.4.0 exports every winspool function was **not verified** [A]; otherwise `DynamicLibrary.open('winspool.drv')`). |
| `sunmi_printer_plus` | 4.2.0 / 2026-11-02 | 160 / 156 / 28 281 | marcus.brasizza.com | Android (Sunmi) | Text/image/barcode/QR, cut, **cash drawer open + status**, **LCD customer display**, label mode, custom ESC/POS. Cyrillic handling not documented. [V:S50] |
| `imin_printer` | 0.7.5 / 2026-05-15 | 130 / 12 / 7 082 | imin.sg | Android (iMin) | Vendor package. |
| `printing` (already used) | 5.15.1 / 2026-09-19 | 150 / 1 813 / 1.34 M | nfet.net | all | Keep as PDF fallback. |

**[R] Approach**
1. `lib/core/hardware/` with `abstract class RawTransport { Future<void> send(Uint8List bytes); }` and implementations: `WinSpoolTransport` (FFI, RAW datatype, works with any installed driver queue incl. "Generic/Text only" — avoids libusb/WinUSB driver swaps [A]), `TcpTransport` (9100), `SerialTransport` (COM, incl. BT-SPP), `AndroidUsbTransport`, `AndroidBtTransport`, `VendorTransport` (Sunmi/iMin).
2. `EscPosReceiptRenderer(ReceiptData, profile)` reusing existing `ReceiptData` (`receipt.dart`) and the `toText(width)` layout logic; widths: 58 mm ≈ 32 chars Font A / 384 dots, 80 mm ≈ 42–48 chars / 576 dots at 203 dpi [A: typical, model-dependent].
3. Text strategy per receipt language: **ru → text mode with CP866 (or CP1251 where the profile supports it)**; **uz-Latin → text mode with ʻ→' substitution (lossy) or raster**; **ky → raster** (render lines with the bundled Roboto font to a bitmap, `imageRaster`) because CP866 lacks Ң/Ө/Ү [V:S46 → R]. Raster mode is slower and uses more paper bandwidth [A].
4. Printer profiles per device stored **device-locally** (like `register_id` in shared_preferences, `settings_logic.dart:54`), not synced — hardware belongs to a machine [R].
5. Printing must never block or roll back a sale; queue + retry + "reprint" button; log print failures [R].

### 4.2 Cash drawer (kick via printer)
- `ESC p m t1 t2` (hex `1B 70 m t1 t2`): pulse to drawer connector **m = 0 → pin 2, m = 1 → pin 5** (also 48/49); ON = **t1 × 2 ms**, OFF = **t2 × 2 ms**, t1/t2 0–255; Epson advises OFF > ON; Samsung clamps t2 < 50 to 50; Citizen: drawer solenoid ≥ 24 Ω, observe duty ratio. Common sequence `1B 70 00 19 FA` = pin 2, 50 ms on, 500 ms off. [V~:S44, S84]
- `esc_pos_utils_plus.drawer(pin: PosDrawer.pin2|pin5)` emits this command. [V:S41] Sunmi built-in drawer via `sunmi_printer_plus` (open + status). [V:S50] Standalone USB drawer package `flutter_cash_drawer` 1.0.0 (2025-07-03, Windows, 1 like, 32 dl) — immature. [V:S40]
- **[R]** Open automatically only for payments with a cash component and on "cash in/out" (`cashInOut` permission exists per `PROJECT_STATUS.md:71`); "open drawer without sale" = separate permission + audit `drawer.open`; configurable pin (2/5) and pulse; optional status read (`DLE EOT`) [A].

### 4.3 Barcode scanners
- **HID keyboard wedge** (current implementation, §1.3) works on Windows and Android with no driver; DreamPOS already handles focus, queueing, Enter suffix and layout issues.
- **Camera scanning (Android):** `mobile_scanner` 7.5.0 (2026-11-01, 150 pts, **2 312 likes, 2.55 M dl/30d**, steenbakker.dev): Android/iOS/macOS/Web, **Windows/Linux unsupported**; Android = CameraX + ML Kit, **bundled (+3–10 MB) by default** or unbundled via Play Services (~600 KB, `dev.steenbakker.mobile_scanner.useUnbundled=true`); formats incl. EAN-13/8, UPC-A/E, Code 128/39/93, ITF, Codabar, QR, **DataMatrix**, PDF417, Aztec, GS1 DataBar. [V:S51, S40] Alternative `flutter_zxing` 4.0.0 (2026-11-24, 160 pts) lists Windows too [V:S40] (camera support on Windows not verified [A]).
- **Built-in scanners on Android POS:** Sunmi — set scanner output to **broadcast** (type 0 keyboard / 1 KeyEvent / 2 broadcast) and register a receiver for `com.sunmi.scanner.ACTION_DATA_CODE_RECEIVED`, extra `data` (raw `source_byte` from scanner app 2.3.1); defaults differ by device/firmware. [V:S52] Zebra devices: DataWedge intent output [V:S52 search]. Needs a small platform channel [R].
- **Serial-mode scanners** (virtual COM): `flutter_libserialport` 0.6.0 (2025-08-01, 150 pts, 206 likes, 37.9 k dl, Android/Windows/Linux/macOS, unverified uploader, builds libserialport C via Flutter build) [V:S53, S40]; `serial_port_win32` 3.0.0 (2026-08-11, Windows only) [V:S40].
- **Marking codes (DataMatrix) — UZ:** since **1 March 2026** a permit regime applies to retail sale of marked goods: before forming the receipt the online cash register checks the marking code's authenticity and the expiry date in **Asl Belgisi** (operator CRPT TURON) via the OFD; groups include alcohol, tobacco, beer, some household appliances, medicines, water & soft drinks, car batteries (Jan 2026), fertilisers/plant-protection (May 2026); repeated violations up to 20 % of quarterly net revenue. [V~:S79] → **pharmacy and electronics profiles need 2D imagers and per-unit marking-code capture**.
- Risks: GS1 DataMatrix contains the `GS` (0x1D) group separator, which keyboard-wedge mode often drops or maps to a layout-dependent key → configure scanner to replace GS with a printable token or use COM/intent mode [A: widely reported, verify per scanner]; Cyrillic keyboard layout alters characters (DreamPOS tip 3 already covers this); Android soft keyboard popping up on a focused field when a HID scanner is connected [A].

### 4.4 Weighing scales

**(a) POS-connected scales (weight read by the register)**
- CAS PD-II: one 9-pin RS-232C + 4-bit parallel ECR port; serial **9600 baud, 7 data bits, even parity, 1 stop**; ECR protocol selectable **TYPE 0 … TYPE 6**; users report contradictory CAS docs (Type-2 returned the displayed value once per request). [V~:S54]
- Generic ECR scale handshake (template): POS sends **ENQ**, scale replies **ACK** if stable (BEL if not), then STX…ETX frame with BCC. Not CAS-specific — verify per model. [V~:S54]
- Mettler Toledo **MT-SICS**: `S` = stable weight, `SI` = immediate weight (stable or dynamic); response `ID Status Value Unit CRLF`, e.g. `S S     100.00 g` (status `S` stable, `D` dynamic), errors `S I` busy, `S +` overload, `S -` underload; layouts differ per product family. [V~:S55]
- **Масса-К** "Протокол 100" (v3 r5, 2018): USB (virtual COM), RS-232, Ethernet, Wi-Fi; PC always initiates; scale must answer every command. "Протокол №2" RS-232: **4800 baud**, 11-bit frame (start, 8 data, parity, stop), 1-byte command, 2- or 5-byte answer with state, sign and mass in grams. **1C "Электронные весы" driver** supports Штрих-М (protocol **POS2**) and Масса-К (protocol 100). [V~:S56]
- Dart serial stack: Windows `flutter_libserialport` / `serial_port_win32`; Android `usb_serial` 0.6.0 (2026-11-22, 160 pts, 194 likes, Android only; drivers CDC-ACM, FTDI, CP210x, CH34x, PL2303; **project seeks a new maintainer**). [V:S53, S40] Scale-specific packages are immature: `flutter_industrial_scale` 0.0.1 (2026-04-06, 1 like), `dopos_weight_scale` 0.0.3 (2024-12-17, 0 likes). [V:S40]
- **[R]** Implement protocol drivers in Dart behind `ScaleDriver { Stream<WeightReading> read(); }` with `WeightReading {grams, stable, overload}`; ship CAS (ECR types), Масса-К (100 / №2), Штрих POS2, MT-SICS; in the POS replace the manual `askQty` for kg/g products (`pos_actions.dart:76-81`) with "take weight from scale" when a scale is configured; **accept only stable readings**; keep manual entry as fallback with permission + audit. Legal-for-trade (metrology certification) of the scale is the merchant's responsibility [A].

**(b) Label-printing scales & weight-embedded EAN-13**
- GS1: prefixes **20–29** (and 02) are **restricted circulation numbers (RCN)** whose structure is defined by each national GS1 Member Organisation; RCNs may only be encoded in EAN-8/EAN-13/UPC-A/UPC-E, never with Application Identifiers; check digit computed normally (Mod 10). [V~:S57]
- Common CIS templates (vendor docs, not a standard): **`PP CCCCC WWWWW K`** = 2-digit prefix + 5-digit product code + 5-digit weight + check digit; variants with 7-digit code and 2-decimal weight; prefixes 20/21/22/23 used differently by different systems (Saby: 20 weighted, 21 piece; Cleverence: 22/23 typical); some systems do not validate the check digit. [V~:S58]
- **Conflict in DreamPOS:** internal codes `200…` (`product_logic.dart:17`) and loyalty cards `29…` (`customer_logic.dart:306`). **[R]** configurable `scale_barcode_templates` (prefix list, code length 5–7, value = weight g / weight with N decimals / price), defaulting to prefixes **21–25** (never 20 or 29 while those are used internally); parse order in `PosActions.submitSearch` (`pos_actions.dart:93-118`): exact `findByCode` → template match + valid check digit → lookup by new `products.plu`/`scale_code` column → add with `qty = W/1000` (or price ÷ unit price) → not found. PLU upload to label scales is vendor-specific (CAS/Rongta/Штрих-Принт utilities) [A].

### 4.5 Label printers (TSPL / ZPL / EPL)
- **TSPL/TSPL2** (TSC, also used by many Chinese label printers): commands `SIZE`, `GAP` (e.g. `GAP 3 mm,0 mm`; `GAP 0,0` continuous), `CLS` (after SIZE), `CODEPAGE`, `TEXT`, `BARCODE`, `BITMAP`, `PRINT`; current manual © 2025. Whether CODEPAGE 1251 is listed was **not confirmed** in the fetched snippets. [V~:S59]
- **ZPL**: each label `^XA … ^XZ`; `^BE` = EAN-13 (Mod 10); `^CI28` selects UTF-8 (forum-confirmed for Russian); `^CI17` deprecated → use `^CI28–30`; Zebra's **generic Windows driver is not compatible with UTF-8 Unicode formatting** (workaround `^CI33` + Windows-1251 font). [V~:S60]
- Transports: same as receipt printers (winspool RAW, TCP 9100, USB, BT) [A].
- Packages (all young/low adoption) [V:S40]: `flutter_zpl_generator` 4.0.0 (2026-11-15, 5 likes), `zpl_kit` 0.0.8, `flutty_tsc_printer` 0.1.1 (first 2026-10-22), `flutter_xprinter_sdk` 1.0.1 (Android/iOS/Windows), `flutter_xprinter_tspl_sdk` 0.0.1, `label_printer` 0.0.7 (2024), `zsdk` 5.0.0 (Zebra Link-OS wrapper, Android/iOS, 43 likes), `zebra_printer` 0.6.1 (Android).
- **[R]** Generate TSPL/ZPL text in Dart ourselves (template engine with fields name/price/barcode/date), send via `RawTransport`; render Cyrillic/Uzbek/Kyrgyz text as bitmap (`BITMAP` in TSPL, `^GF` graphic field in ZPL [A]) unless a UTF-8-capable font is confirmed on the device; keep the existing PDF label path (`price_labels.dart`) as universal fallback.

### 4.6 Customer-facing displays
- **Windows second monitor:** `desktop_multi_window` 0.3.1 (2026-08-26, 160 pts, 290 likes, 83 k dl, mixin.dev): `WindowController.create(...)`; **each window runs its own Flutter engine**, communication via `WindowMethodChannel`; **plugins must be registered manually per window** (edit `flutter_window.cpp`); positioning on a specific monitor not documented. [V:S61] Combine with `screen_retriever` 0.4.1 and `window_manager` 0.7.1 (both leanflutter.dev, 160 pts) to enumerate displays and set bounds [V:S40; usage A].
- **VFD pole display** (serial): CD5220 command set — `ESC Q A` (`1B 51 41`) + ≤ 20 chars + `CR` writes upper line (`ESC Q B` lower line), `CLR` (`0C`) clears screen, `CAN` (`18`) clears line; while in `ESC Q A/B` mode other commands are ignored until CLR/CAN; 2 × 20 characters; default 9600 baud (DIP switch); command mode selectable (Epson default). [V~:S63] Cyrillic depends on the display's character table [A].
- **Android secondary display:** Presentation API — `presentation_displays` 1.0.0 (**2023-12-15, stale**; Android-only entry point; tested on Sunmi-D2; one-way data main→secondary; needs USB-C 3.0+/HDMI) [V:S62]; newer: `flutter_presentation_display` 2.0.9 (2026-11-10, 160 pts, 5 likes), `external_display` 0.5.4 (2026-11-23), `secondary_screen` 2.1.1. [V:S40] Sunmi small LCD via `sunmi_printer_plus`. [V:S50]
- **[R]** Customer display shows lines, total, change, promo, and the **payment QR** (UzQR §4.7); render as a dedicated route fed by a serialisable `CartState` snapshot (cart controller already exists, `cart_controller.dart`) to keep it engine-independent.

### 4.7 Card payment terminals and QR payments in Uzbekistan
- Card schemes: **Uzcard** and **Humo** (domestic). Terminal interoperability (Uzcard terminals accepting Humo and vice versa) was planned by end of March 2024 and launched in test mode in April 2024; the Central Bank attributed delays to different software. [V~:S66]
- Humo's terminal catalogue: Android smart-POS **SUNMI P3, P3H Dual (2 displays), P3H, P2, P2 PRO, P2 Smart PAD** ("works with banking software and cash register systems") and PIN pad **Ingenico Lane/3600** (connects to cash registers via **Ethernet/USB/RS232**); **no ECR protocol or SDK is published**. [V:S64] Ipoteka Bank lists PAX A910S / A930 (Uzcard via partners) and PAX S90. [V~:S65]
- `UzcardPay SDK v2.0` is for **card tokenisation in payment-provider apps (NFC)**, not for ECR integration. [V~:S67]
- **UzQR**: legal entities in trade and services must accept payments via **UzQR from 1 July 2026**; operator **MUNIS**; merchant fee **0.65 %** (acquirer 0.10, MUNIS 0.20, payment initiator 0.15, payer's bank 0.05, Uzcard/Humo 0.15); Payme/Click/Uzum QR may remain (CB: removing them is not required); individual entrepreneurs/self-employed need a special QR (Paynet Xolis), fines 5 / 20 mln sum. Static vs dynamic QR and link to fiscal receipt **not described**. [V~:S68]
- E-POS bundles Click/Payme/Uzum/Humo/Uzcard payments with fiscal receipts in one API (§4.8). [V:S76]
- pub.dev: no Uzcard/Humo terminal package; `uzpay` 0.0.3+2 (6 dl/30d) is online-payment only. [V:S40]
- **[R]** Phase 1: keep manual card recording (D-014) but add structured fields (RRN, auth code, terminal id, masked PAN last 4) to `sale_payments.reference`. Phase 2: per-acquirer "semi-integrated" ECR adapter (`PaymentTerminal { Future<CardResult> sale(amount); refund(...); }`) built only after obtaining the bank's ECR spec/SDK under contract; on Android smart-POS terminals, run DreamPOS on the device and call the bank app via its documented intent/SDK [A: vendor-specific]. Phase 3: dynamic UzQR / Payme / Click QR on the customer display, status polled via provider API.

### 4.8 Uzbekistan fiscalization (online-KKM / virtual cash register)
**Verified facts**
- Online cash registers and virtual cash registers are mandatory for retail/cash services; a receipt with **QR code and fiscal mark** must be issued for cash **and** card payments; non-compliant equipment/software → **20 mln sum** fine (same for using a terminal registered to someone else). [V~:S75]
- Architecture per the Tax Committee: online-KKM and virtual cash register work with a **fiscal module (FM)** that **encrypts and signs receipts with an EDS before sending to the OFD servers**. [V~:S69] (soliq.uz refused connection to the fetch; fact from search snippet.)
- FM form factor: FEITIAN **eJava USB token** or **A22CR SIM-size Java card**; applets loaded locally in UZ by CBS; used for "online tax and digital signing". [V:S72] A virtual cash product manual (Rahmat) requires a free USB port for the FM. [V~:S80]
- Only KKM / virtual cash models **included in the State Register** may be used. [V~:S73] Software IS-security certification instruction published by csec.uz (2025). [V~:S74]
- Receipt content (legal basis: Decree **УП-5813 of 06.09.2019** p. 5; **ПКМ № 943 of 23.11.2019** — App. 1 "Regulation on online-KKM and virtual cash", App. 1a "electronic fiscal receipt via payment organisation/marketplace", App. 2 "Technical requirements to online-KKM, virtual cash and fiscal module"): per item **name, IKPU (MXIK), unit of measure, barcode, digital marking code, quantity, price, cost, discounts, VAT**; per receipt **VAT total and total, payment type ("Продажа", "Возврат", "Аванс", "Рассрочка"/"Кредит"), payment form (cash / card)**; using a KKM whose receipt misses even one mandatory requisite is prohibited. [V:S70] IKPU codes are selected on **tasnif.soliq.uz**. [V~:S71]
- Marking: permit regime since 1 March 2026 — KKM checks marking code and expiry in Asl Belgisi via OFD before forming the receipt. [V~:S79]
- Integration options in the market:
  - **E-POS REST API**: one POST per fiscal receipt (items, payment, cashier), refunds by original receipt id (partial/full), receipt status + **fiscal mark + verification link**, catalog sync; Bearer/OAuth2, IP allow-list, request signing; offline behaviour and IKPU handling not stated. [V:S76]
  - **Multikassa**: virtual cash register in the state register; installed on the same device as the POS; Poster integration fiscalises sales/returns, shift open/close and Z-report, sends IKPU + package codes; fees $28 connection + $8/month Multikassa + $5/month Poster module; works on all devices except iOS; also integrated with MoySklad. [V:S77]
  - **Paloma365** supports **UzKassa, EPosKassa, QPosKassa** as paid modules; limitations: **no mixed payment**, UzKassa refunds done on the terminal, no fiscal cash-in/out for EPos/QPos. [V:S78]
  - Humo says its POS terminals can operate as **online cash register "2 in 1 / 3 in 1"**. [V~:S64 search snippet]
- pub.dev has **no** Uzbekistan fiscal package. [V:S40]

**[R] Approach**
1. Do **not** become a registered virtual cash register in phase 1 (state register inclusion + IS certification + FM support = regulatory project). Integrate one or two registered providers behind `FiscalProvider { open/closeShift, fiscalize(sale), refund(return), xReport, zReport, status }`, store results on documents.
2. Data model additions (MISSING today): `products.ikpu_code`, `products.package_code` (код упаковки), `products.unit_code`, `products.requires_marking`, `products.vat_percent` (exists), `sale_items.marking_code`, `return_items.marking_code`, `sales.fiscal_status`, `sales.fiscal_receipt_id`, `sales.fiscal_sign`, `sales.fiscal_qr_url`, `sales.fiscal_fm_id`, `sales.fiscal_at`, same for `returns` and `gift_card_sales` (advance = "Аванс" payment type, which matches D-023's "аванс, не выручка").
3. Offline: fiscalization queue per register with retry and "unfiscalized receipts" alarm in X/Z report; legal acceptability of delayed fiscalization must be checked with the provider/Tax Committee [A] — **open legal question for the owner**.
4. Mixed payments (DreamPOS supports split payment) may not be supported by every provider (Paloma365 limitation) — provider capability matrix needed. [V:S78 → R]

### 4.9 Cross-cutting hardware recommendations [R]
- One **Device Manager** screen per register: list configured devices (printer, drawer, scale, display, terminal, fiscal), test buttons, last error, firmware/profile; config stored device-locally; export/import config for fleet setup.
- Hardware calls only from services (D-007 spirit): `SaleService` emits "sale completed" → `HardwareCoordinator` prints, kicks drawer, updates display, fiscalizes; failures never roll back the sale; all hardware actions audited (`drawer.open`, `print.fail`, `fiscal.fail`).
- Integration test rigs: virtual printer (TCP 9100 listener writing `.bin` + decoded preview), serial loopback (com0com on Windows [A]) for scale/VFD drivers, so CI tests stay hardware-free (matches the repo's 682-test culture).

---

## 5. Gaps & open questions for the owner (decisions needed before design docs)

1. **Billing collection channel** (Stripe unavailable in UZ/KZ/KG [V:S18]): Payme/Click recurring vs bank-transfer invoices vs both? Who issues VAT invoices (ЭСФ) to tenants [A]?
2. **Behaviour when unpaid**: may an unpaid tenant keep selling offline during grace? How many days of grace/restricted/suspended?
3. **Plan unit**: per register, per branch, or both; are users/SKUs limited?
4. **Fiscal provider(s)** to integrate first (E-POS, Multikassa, UzKassa…) and whether delayed (offline) fiscalization is acceptable.
5. **Acquiring partner bank(s)** for ECR integration; target hardware list (which printers, scales, smart-POS models) for certification testing.
6. **Cloud region & personal data**: confirm Germany (europe-west3) is on the approved-country list under the March 2026 amendment [V~:S26].
7. **Identity Platform upgrade** (MFA for staff, disable self-sign-up) and **Blaze plan** (server-side signing/aggregation) — both imply Firebase billing.

---

## 6. Sources

Retrieved 2026-11-27. [V~] = fact from a search-result snippet of the page (page fetch failed or not done).

- **S1** ChartMogul — Understanding MRR movements: https://help.chartmogul.com/hc/en-us/articles/4416682609426
- **S2** ChartMogul — MRR (SaaS metrics library): https://chartmogul.com/mrr
- **S3** ChartMogul — Report: Net MRR Churn Rate: https://help.chartmogul.com/article/207-chart-net-mrr-churn-rate
- **S4** ChartMogul — Gross MRR Churn Rate: https://help.chartmogul.com/hc/en-us/articles/204898491 ; blog https://chartmogul.com/blog/net-vs-gross-churn-rate-best-practices/
- **S5** ChartMogul — Report: Customer Churn Rate: https://help.chartmogul.com/hc/en-us/articles/203359321
- **S6** ChartMogul — Chart: Average Revenue Per Account: https://help.chartmogul.com/hc/en-us/articles/203359301 ; https://chartmogul.com/arpu
- **S7** ChartMogul — LTV: https://chartmogul.com/metrics/ltv/
- **S8** ChartMogul — Trial-to-Paid Conversions: https://help.chartmogul.com/hc/en-us/articles/115000865205 ; cohorts: https://chartmogul.com/blog/make-trial-to-paid-conversion-rates-meaningful-with-cohorts/
- **S9** Stripe — Net revenue retention: https://stripe.com/us/resources/more/net-revenue-retention
- **S10** Stripe — Gross revenue retention: https://stripe.com/resources/more/gross-revenue-retention-what-it-is-how-to-calculate-it-and-what-it-can-tell-businesses ; NRR vs GRR: https://stripe.com/en-ch/resources/more/net-revenue-retention-vs-gross-revenue-retention
- **S11** Baremetrics — Calculating LTV: https://baremetrics.com/academy/saas-calculating-ltv
- **S12** CAC payback: https://chartmogul.com/saas-metrics/cac-payback/ ; https://www.wallstreetprep.com/knowledge/cac-payback-period/
- **S13** Stripe — How subscriptions work: https://docs.stripe.com/billing/subscriptions/overview
- **S14** Stripe — Automate payment retries (Smart Retries): https://docs.stripe.com/billing/revenue-recovery/smart-retries
- **S15** Stripe — Prorations: https://docs.stripe.com/billing/subscriptions/prorations
- **S16** Stripe — Free trial periods: https://docs.stripe.com/billing/subscriptions/trials/free-trials
- **S17** Stripe — Entitlements: https://docs.stripe.com/billing/entitlements
- **S18** Stripe — Global availability: https://stripe.com/global
- **S19** Keygen — Offline licenses: https://keygen.sh/docs/choosing-a-licensing-model/offline-licenses/ ; cryptography: https://keygen.sh/docs/api/cryptography
- **S20** МойСклад — тарифы с 1 июля 2026: https://www.moysklad.ru/subscription-2026/
- **S21** Loyverse — Pricing: https://loyverse.com/pricing (US variant https://loyverse.com/en-us/pricing)
- **S22** Square for Retail pricing: https://squareup.com/help/ca/article/6357 ; https://squareup.com/help/au/article/6357-square-for-retail-pricing ; deactivation https://squareup.com/help/au/article/7779
- **S23** Lightspeed X-Series — data on cancellation: https://x-series-support.lightspeedhq.com/hc/en-us/articles/25533953679771 (403) ; Lightspeed VT retention: https://support.lightspeedvt.com/docs/general-data-retention
- **S24** Shopify — Frozen stores: https://help.shopify.com/en/manual/your-account/frozen-store
- **S25** Forvis Mazars — UZ tax alert (retention 5→3 years): https://www.forvismazars.com/uz/en/insights/our-publications/tax-alerts/issue-1-republic-of-uzbekistan
- **S26** UZ personal-data amendment 2026: https://daryo.uz/en/2026/03/29/uzbekistan-amends-personal-data-law-for-domestic-storage-and-regulated-foreign-processing/ ; 49 countries: https://kun.uz/en/news/2026/08/04/uzbekistan-approves-49-countries-for-simplified-personal-data-transfers
- **S27** Payme Subscribe API (unofficial mirror): https://joyida.github.io/payme/api/subscribe-protocol.html ; https://www.spot.uz/ru/2022/10/25/payme/
- **S28** Click API: https://docs.click.uz/en/?p=15
- **S30** Gainsight — Customer health scores: https://www.gainsight.com/guides/customer-health-scores/
- **S31** Impersonation controls: https://appmaster.io/blog/secure-admin-impersonation-controls-audit-scope ; https://support.okta.com/help/s/article/read-only-impersonation-access-system-logs-audit-events ; https://workos.com/blog/support-impersonation-delegated-sessions ; https://www.propelauth.com/post/secure-user-impersonation
- **S32** Martin Fowler — Feature Toggles: https://martinfowler.com/articles/feature-toggles.html
- **S33** Firebase — Enforce a minimum app version with Remote Config: https://firebase.google.com/docs/remote-config/use-cases/minimum-version
- **S34** upgrader: https://pub.dev/packages/upgrader
- **S35** OWASP Logging Cheat Sheet: https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html
- **S36** Firebase TOTP MFA: https://firebase.google.com/docs/auth/web/totp-mfa ; MFA: https://firebase.google.com/docs/auth/web/multi-factor
- **S37** Firebase custom claims: https://firebase.google.com/docs/auth/admin/custom-claims
- **S38** Google SRE book, Monitoring Distributed Systems: https://sre.google/sre-book/monitoring-distributed-systems/ (summarised via https://www.splunk.com/en_us/blog/learn/sre-metrics-four-golden-signals-of-monitoring.html)
- **S39** AWS SaaS Lens SEC 2: https://wa.aws.amazon.com/saas.question.SEC_2.en.html ; OWASP Cloud Tenant Isolation: https://owasp.org/projects/cloud-tenant-isolation
- **S40** pub.dev API, package metadata/score/publisher (2026-11-27): `https://pub.dev/api/packages/<name>`
- **S41** esc_pos_utils_plus: https://pub.dev/packages/esc_pos_utils_plus ; source https://github.com/kechankrisna/esc_pos_utils_plus/blob/master/lib/src/generator.dart
- **S42** flutter_thermal_printer: https://pub.dev/packages/flutter_thermal_printer
- **S43** print_bluetooth_thermal: https://pub.dev/packages/print_bluetooth_thermal
- **S44** Epson ESC/POS `ESC p`: https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_lp.html (403; via search snippet)
- **S45** Epson ESC/POS `ESC t`: https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_lt.html
- **S46** Code page 866: https://en.wikipedia.org/wiki/Code_page_866
- **S47** Microsoft — Sending data directly to a printer: https://learn.microsoft.com/en-us/windows/win32/printdocs/sending-data-directly-to-a-printer ; KB138594 https://support.microsoft.com/kb/138594 ; WritePrinter https://learn.microsoft.com/windows/win32/printdocs/writeprinter
- **S48** JetDirect / port 9100: https://en.wikipedia.org/wiki/JetDirect
- **S49** Microsoft — Bluetooth printing: https://learn.microsoft.com/en-us/windows-hardware/drivers/print/bluetooth-printing ; COM ports Q&A https://learn.microsoft.com/en-gb/answers/questions/1166304/standard-serial-over-bluetooth-link-select-com-por
- **S50** sunmi_printer_plus: https://pub.dev/packages/sunmi_printer_plus
- **S51** mobile_scanner: https://pub.dev/packages/mobile_scanner
- **S52** Sunmi Barcode Scanner User Guide: https://file.cdn.sunmi.com/SUNMIDOCS/Barcode-Scanner-User-Guide-20201202.pdf ; Zebra DataWedge intent output https://techdocs.zebra.com/datawedge/latest/guide/output/intent/
- **S53** usb_serial: https://pub.dev/packages/usb_serial ; flutter_libserialport: https://pub.dev/packages/flutter_libserialport
- **S54** CAS PD-II: https://www.storetenderonline.com/wp-content/uploads/PDII_Owners_Manual.pdf ; https://cdn11.bigcommerce.com/s-novopaarpb/content/brochure/p/d/pd-2e_3.pdf ; https://discourse.nodered.org/t/serial-connection-to-cas-pd-ii-scale/86976 ; generic protocol https://cdn.shopify.com/s/files/1/0613/4205/6698/files/TVP_POS_protocol-Standard.pdf
- **S55** Mettler Toledo MT-SICS: https://mt.com/dam/ind/IND_PDF/2024/ind400-downloads/sics-reference-manual/30881805%20_A_MAN_RM_IND400_SICS%20Commands_EN.pdf ; https://www.datacolor.com/wp-content/uploads/2022/03/Weight_mettler_scale_sics_protocol.pdf
- **S56** Масса-К: Протокол 100 https://massa.ru/upload/iblock/6db/Protokol_100%20(r%205)%202018%20V3.pdf ; Протокол 2 https://massa.ru/upload/iblock/7db/1mhbbf6oxn9cy0060urc8tr3d1ebgzgn/MACCA_K_Protocol2_2021.pdf ; 1C driver https://its.1c.ru/db/content/metod81/src/appsolutionselffinanced/equipment/i8107918.htm
- **S57** GS1 prefixes 20–29: https://www.gs1.org/docs/barcodes/SummaryOfGS1MOPrefixes20-29.pdf ; RCN https://www.gs1.org/docs/barcodes/GSCN-23-006-RCN.pdf ; GS1 UK https://www.gs1uk.org/how-to-barcode-variable-measure-items
- **S58** Weighted barcode templates: https://www.cleverence.ru/kb/wh15/working-with-weighed-goods-warehouse-15/ ; https://saby.ru/help/inventory/work_catalog/shtrih_weight
- **S59** TSC TSPL/TSPL2 programming manual: https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf
- **S60** Zebra ZPL: `^CI` https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-ci.html ; `^BE` https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-be.html ; support https://supportcommunity.zebra.com/articles/en_US/Knowledge/000022690 ; forum https://developer.zebra.com/thread/34704
- **S61** desktop_multi_window: https://pub.dev/packages/desktop_multi_window
- **S62** presentation_displays: https://pub.dev/packages/presentation_displays
- **S63** CD5220 manual: https://cdn.barcodesinc.com/resources/CD5220_Manual.pdf
- **S64** HUMO — terminals for business: https://humocard.uz/en/business/terminals/
- **S65** Ipoteka Bank POS: https://www.ipotekabank.uz/en/business/acquiring/pos/
- **S66** Uzcard–Humo terminal integration: https://kun.uz/en/news/2024/01/26/integration-of-uzcard-and-humo-terminals-is-planned-to-be-completed-by-the-end-of-march-central-bank ; https://kun.uz/kr/news/2024/04/23/uzcard-va-humo-terminallari-integratsiyasi-test-rejimida-ishga-tushirildi
- **S67** UzcardPay SDK v2.0: https://api.uzcard.uz/wp-content/uploads/2025/10/Standart_UzcardPay_SDK_v_2_0.pdf
- **S68** UzQR: https://kun.uz/ru/news/2026/07/03/v-uzbekistane-zapushchen-uzqr-otvety-na-glavnyye-voprosy-ce5d99 ; https://www.kun.uz/ru/news/2026/07/03/tsb-s-poyavleniyem-uzqr-predprinimateli-ne-obyazany-ubirat-qr-kody-drugix-servisov-32c9cc
- **S69** Tax Committee — online NKM: https://soliq.uz/page/onlayn-nkm?lang=ru (connection refused; via search snippet)
- **S70** buxgalter.uz — mandatory receipt requisites (12.03.2023): https://buxgalter.uz/ru/publish/doc/text189002_kakuyu_informaciyu_doljen_soderjat_chek_onlayn-kkm_i_virtualnoy_kassy11
- **S71** buxgalter.uz — IKPU in receipt: https://buxgalter.uz/publish/doc/text172294_kak_pravilno_v_cheke_onlayn-kkm_sdelat_zapis_o_prodannyh_tovarah1
- **S72** FEITIAN — Fiscal Module for Cashiers (STC Uzbekistan): https://www.ftsafe.com/Reference/State_Tax_Committee_of_Uzbekistan/
- **S73** gov.uz — choice of online-KKM model / State Register: https://gov.uz/ru/soliq/news/view/19560
- **S74** csec.uz — software certification instruction (20.02.2025): https://csec.uz/upload/iblock/2db/
- **S75** zamin.uz — Tax Committee reminder on fines: https://zamin.uz/en/uzbekistan/180179-soliq-qomitasi-chek-bermasdan-savdo-qilish-uchun-jarimalarni-eslatdi.html
- **S76** E-POS API: https://epos.uz/en/products/api
- **S77** Multikassa: https://joinposter.com/en/applications/multikassa ; https://www.spot.uz/ru/2024/04/23/multikassa-moysklad/
- **S78** Paloma365 — fiscal registers: https://dashboard.paloma365.com/docs/en/pos-classic/fiscal-registers
- **S79** Asl Belgisi / CRPT TURON: https://www.spot.uz/ru/2026/07/08/crpt-turon/ ; https://gov.uz/ru/soliq/activity_page/raqamli-markirovka
- **S80** Rahmat virtual cash user manual: https://rhmt.uz/upload/Руководство_пользователя_Rahmat_Виртуальная_касса.pdf
- **S82** dart_jsonwebtoken: https://pub.dev/packages/dart_jsonwebtoken
- **S84** Drawer pulse notes (Citizen/Samsung manuals, via search): https://www.manualslib.com/manual/28235/Citizen-Pmn.html?page=109 ; https://manualsonline.com/manuals/mfg/samsung/srp275apg.html?p=51
- Internal: `docs/specs/firebase-sync.md:152, 189, 205-222`; `DECISIONS.md` D-002, D-004, D-007, D-014, D-023–D-026; `PROJECT_STATUS.md:45, 64-66, 71, 84, 95`.
