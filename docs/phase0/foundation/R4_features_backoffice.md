# R4 — Back-office features, navigation, design system (DreamPOS as-is)

Scope: `lib/app/*`, `lib/core/theme.dart`, `lib/core/widgets/*`, and feature modules
`products, inventory, purchasing, reports, dashboard, notifications, staff, settings, auth`
of the worktree `dream-dev-phase-zero-125e21` (branch `claude/dream-dev-phase-zero-125e21`,
schema v7). Read-only survey. All paths are relative to the repo root.

Legend: **IMPLEMENTED** = in code and wired to UI; **PARTIAL** = exists but limited or
inconsistent; **MISSING** = no code found (grep-verified where stated).

Visual notes in §6 are also checked against the harness screenshots in the main checkout
`C:/project/dreampos/build/screens/desktop_*.png` (generated 2026-11-24, 1440×900, demo store).

---

## 0. Executive summary

* Single-tenant, single-store app: one SQLite DB = one store. No organization/branch/warehouse
  entity anywhere in these modules. `products.stockQty` is a single stock figure (no per-location
  stock). The only multi-device concept is a `registers` table and the sync `device_code` (A, B…).
* RBAC is a **hard-coded enum**: 5 roles × 21 permissions (`lib/core/permissions.dart`). The "Роли и
  права" tab is a read-only matrix. Custom roles: MISSING.
* Navigation: 13 top-level routes in one flat `ShellRoute`, no entity routes (`/products/:id`
  MISSING), so there are no deep links, and no breadcrumbs.
* Design system: small token set (5 semantic colors, 6 spacing steps, 3 breakpoints, M3 seed
  theme from indigo `#4338CA`, Roboto). Good shared kit in `widgets.dart` (PageScaffold, EmptyState,
  AsyncView, MoneyField, StatCard, SectionCard, confirm/promptText, toasts). But there are parallel
  components (StatCard vs KpiTile, 3 table styles, 2 filter-chip styles, 2 `StockFilter` enums).
* Reports are real SQL aggregations over `sales/sale_items/returns/return_items/sale_payments/
  customer_ledger/stock_movements/products`. Rule-based "AI insights" (11 rules), ABC, demand forecast.
  Charts are hand-built bar charts and a heatmap. There is no chart library.
* Notifications: a local engine every 10 min creates 5 alert kinds plus `system` (sync conflicts).
  No push, email, SMS, or per-user targeting.
* Settings: 10 sections, about 25 store-level keys in a key/value `settings` table, plus a
  placeholder 30-day trial that is never enforced.
* UX compared with premium SaaS: the chrome is functional but dense and admin-like (double header,
  72-px icon tabs, a scrolling rail with no group separators). Many tables are hand-rolled `Row`s of
  fixed `SizedBox` widths. Missing: a global search or command palette, row context menus,
  skeletons, bulk actions outside Products, saved views, deep links, and a file picker (CSV import
  takes a typed file path or pasted text).

---

## 1. Navigation structure and shell layout

### 1.1 Router (`lib/app/router.dart`)

* go_router, `initialLocation: '/login'`, `refreshListenable` = `routerRefreshProvider`
  (pings on `sessionProvider` / `setupDoneProvider` changes, `lib/core/providers.dart`).
* Redirect logic (`router.dart:43-58`):
  1. while `setupDoneProvider` is loading, no redirect (`app.dart` shows a full-screen spinner);
  2. `setup_done != '1'` → force `/setup`;
  3. setup done and at `/setup` → `/login`;
  4. no session → `/login`;
  5. at `/login` or `/` with session → `homeFor(session)`;
  6. **permission guard**: for every `navItems` entry, `loc.startsWith(n.path) && !session.can(n.perm)`
     → `homeFor(session)` (`router.dart:53-56`).
* `homeFor` (`router.dart:27-33`): `Perm.sell` → `/pos`; else `viewReports` → `/dashboard`;
  else `stockOps` → `/inventory`; else `/products`. **Owner/admin/manager land on POS, not the
  dashboard**, because they all have `sell`.
* Routes (`router.dart:59-81`): `/setup`, `/login` (outside the shell); `ShellRoute` with 14 children
  using `NoTransitionPage`: `/dashboard /pos /sales /shifts /products /inventory /purchasing
  /customers /marketing /warranty /reports /staff /settings /notifications`.
* MISSING: nested or entity routes (`/products/:id`, `/purchasing/orders/:id` …). Detail views
  open through `Navigator.push(MaterialPageRoute)` on narrow screens or through in-widget state
  (`_openId`) on wide screens, so URLs and back-stack do not reflect the selected entity.
  `/notifications` is not in `navItems`, so it has **no permission guard** (any role can open it).

### 1.2 Navigation items (`lib/app/nav.dart:23-37`, single source of truth)

| # | Path | RU label | Icon (outlined / filled) | Required `Perm` | Group |
|---|------|----------|--------------------------|-----------------|-------|
| 1 | /dashboard | Обзор | space_dashboard | viewReports | 0 ops |
| 2 | /pos | Касса | point_of_sale | sell | 0 |
| 3 | /sales | Чеки | receipt_long | sell | 0 |
| 4 | /shifts | Смена | schedule | openCloseShift | 0 |
| 5 | /products | Товары | inventory_2 | viewProducts | 1 mgmt |
| 6 | /inventory | Склад | warehouse | stockOps | 1 |
| 7 | /purchasing | Закупки | local_shipping | purchasing | 1 |
| 8 | /customers | Клиенты | people | viewCustomers | 1 |
| 9 | /marketing | Маркетинг | campaign | managePromotions | 1 |
| 10 | /warranty | Гарантия | verified_user | sell | 1 |
| 11 | /reports | Отчёты | insights | viewReports | 2 admin |
| 12 | /staff | Сотрудники | badge | manageStaff | 2 |
| 13 | /settings | Настройки | settings | manageSettings | 2 |

Items are filtered by `session.can(n.perm)` (`shell.dart:33`). `group` is used **only** by the
drawer (dividers). The rail ignores it.

### 1.3 Shell (`lib/app/shell.dart`, class `AppShell`)

* Breakpoint: `wide = width >= Breakpoints.medium (1000)` (`shell.dart:35`).
  * **Wide (≥1000 px)**: `NavigationRail` (`_Rail`, `shell.dart:70-107`): `labelType: all`,
    `minWidth: 84`, label font 12, logo tile on top (44×44 gradient `#4F46E5→#7C3AED`, letter "D",
    `shell.dart:110-128`). Wrapped in `SingleChildScrollView + IntrinsicHeight`. With 13 items at
    900 px height the rail **scrolls**: in the 1440×900 screenshot "Настройки" is off-screen. There
    are no group separators, no collapse or expand, no tooltips, and no store or user block at the bottom.
  * **Narrow (<1000 px)**: `NavigationDrawer` (`_NavDrawer`, `shell.dart:130-176`) with logo and the
    "DreamPOS" title, dividers between groups 0/1/2. It opens from a hamburger in the top bar.
* **Top status bar** `_TopStatusBar` (`shell.dart:178-302`), height 48, white (light) or
  `surfaceContainer` (dark), bottom hairline. Left to right:
  1. hamburger (narrow only);
  2. store name (`settings.store_name`, ellipsized);
  3. shift chip (tap → `/shifts`): `StatusChip` "Смена закрыта" (warning) or
     "Смена №A-3 · с 09:00" (success), auto-shortened by `shiftChipLabel()` (`shell.dart:307-328`);
  4. `_SyncIndicator` (only when sync is configured; cloud icon colored by phase, badge = pending
     count, tap = sync now, tooltip with phase and pending; `shell.dart:334-395`);
  5. `ClockButton(compact: true)` — staff clock-in/out timer (`features/staff/time_tab.dart:14`);
  6. notifications bell with `Badge` = unread count (`unreadNotificationsProvider`) → `/notifications`;
  7. profile `PopupMenuButton`: avatar initial, user name (if width > 700), menu = disabled
     "Name · Role" row + "Заблокировать / сменить кассира (Ctrl+L)" which calls logout.
* Each page then renders its **own** `Scaffold + AppBar` via `PageScaffold` (title 20 sp per theme,
  optional subtitle, actions, optional `bottom` TabBar). Result: 48 px status bar + 56 px app bar
  (+ 72 px icon-over-text TabBar in Inventory/Purchasing/Staff, or 44 px inline-icon TabBar in
  Reports) before any content.
* Background engines started by the shell for the session lifetime (`shell.dart:31-32`):
  `notificationEngineProvider` (see §5.2) and `backgroundJobsProvider` (`lib/app/background_jobs.dart`:
  auto-backup check 10 s after start then hourly; runs when `auto_backup_daily='1'` and ≥24 h since
  `last_backup_at`; audit `backup.auto`; old backups are never deleted).
* `app.dart`: `MaterialApp.router`, `theme/darkTheme = buildTheme(light/dark)`, `themeMode` from the
  setting `theme_mode` (system/light/dark), locales ru/uz/ky/en, a builder spinner while setup state
  loads.
* MISSING in the shell: global search or command palette (no `SearchAnchor` outside POS),
  breadcrumbs, a store/branch switcher, help or what's-new, idle auto-lock (no inactivity timer;
  lock is only manual via Ctrl+L or the menu), a bottom `NavigationBar` for phones (phones use the
  drawer).

### 1.4 Hotkeys (grep of `SingleActivator` / `LogicalKeyboardKey`)

| Scope | Keys | Action | Where |
|---|---|---|---|
| Global (shell) | Ctrl+L | lock / switch cashier (logout) | `shell.dart:40` |
| Global | F1 | go `/pos` | `shell.dart:41` |
| Global | F2 | go `/sales` (**inside POS, F2 = focus search**; overloaded meaning) | `shell.dart:42`, `pos_screen.dart:180` |
| POS | F2 / F4 / F8 / F9 / F12 or Ctrl+Enter / Esc | search / attach customer / park / parked list / pay / clear search | `pos/pos_screen.dart:180-206` |
| Products | Ctrl+N, Ctrl+F, Esc | new product, focus search, exit selection or close detail | `products_screen.dart:239-249` |
| Product editor | Ctrl+S, Esc | save, close (with unsaved-changes confirm) | `product_editor.dart:283-284` |
| Customers | Ctrl+F, Ctrl+N | search, new | `customers/customers_screen.dart:81-82` |
| Notifications | F5 | run checks now | `notifications_screen.dart:188` |
| Settings forms | Ctrl+S / Cmd+S | save section | `settings/settings_widgets.dart:250-251` |
| Dialogs (user form, close shift, return wizard, warranty, promo/customer editors) | Ctrl+Enter (some Esc) | submit | various |
| PIN pad | digits, Backspace, Enter | physical keyboard input | `core/widgets/pin_pad.dart` |

Discoverability: only tooltips (`'Ctrl+N'` on the "Новый товар" button, "Ctrl+L" subtitle in the profile
menu) and a footer hint in the product editor. A shortcut cheat-sheet or `?` overlay is MISSING.

---

## 2. Design system as implemented

### 2.1 Tokens (`lib/core/theme.dart`)

* **Colors** (`AppColors`, lines 5-11): `brand #4338CA` (indigo-700), `success #15803D`,
  `warning #B45309`, `danger #B91C1C`, `info #0369A1`. Everything else comes from
  `ColorScheme.fromSeed(seedColor: brand)` (Material 3 tonal palette). The rendered primary is a
  muted lavender or indigo (see the screenshots), not the saturated `#4338CA`.
  Light scaffold `#F6F7FB`; cards, app bar, rail and inputs are white in light mode.
  Category palette (12 ARGB values) in `products/product_logic.dart:658`. Role colors in
  `staff/user_form_dialog.dart:397-403` (storekeeper hard-codes `#6D28D9`). Medal colors in
  `staff/motivation_tab.dart:175-177`. Logo gradient `#4F46E5→#7C3AED` is duplicated in
  `shell.dart:118` and `auth/login_screen.dart:98` (not a token).
* **Typography**: `fontFamily: 'Roboto'` (bundled, D-016), `AppFonts.mono = 'RobotoMono'`. No
  custom `TextTheme`; only the AppBar title is set explicitly (20/1.2/w600, `theme.dart:54-59`);
  buttons 15 w600. Everything else is the M3 default scale plus ad-hoc `copyWith(fontWeight…)`.
  85 hard-coded `fontSize:` literals across `lib/`.
* **Spacing** `Gap` (lines 21-28): xs 4, s 8, m 12, l 16, xl 24, xxl 32. Well adopted: 1,531
  `Gap.*` uses vs 68 `EdgeInsets` with numeric literals and 127 literal `SizedBox(width/height: N)`.
* **Breakpoints** (lines 30-34): compact 600, medium 1000, expanded 1400. Only 4 references to
  `Breakpoints.*` outside theme.dart. Widgets use ad-hoc width thresholds instead: 380, 480, 520,
  560, 600, 640, 700, 720, 760, 820, 840, 860, 900, 1000, 1100, 1150 (grep). The context helpers
  `context.isCompact (<600)` and `context.isWide (≥1000)` are in `widgets.dart:595-599`.
* **Radii**: theme card and dialog radius 12; inputs and buttons 10; chips 8; `StatusChip` 6. Grep
  of `BorderRadius.circular(n)`: 10×27, 12×8, 8×9, 6×7, 3/4×3 each, 14×2, 16/20/2×1. Not tokenized.
* **Component theme overrides** (`buildTheme`, `theme.dart:36-109`): cards elevation 0 with a 1-px
  `outlineVariant@0.6` border (flat bordered style); inputs filled, outlined, dense, padding
  14/14; FilledButton and OutlinedButton min height 46; SnackBar floating, width 420; Divider color
  `outlineVariant@0.6`; NavigationRail white with `primaryContainer` indicator; `useMaterial3: true`,
  `VisualDensity.standard`.
* **Dark theme**: the same builder with `Brightness.dark` (scaffold = `scheme.surface`, cards/app bar/rail =
  `surfaceContainer`, inputs = `surfaceContainerHigh`). PARTIAL: `AppColors.*` are **not
  brightness-aware**. They are used as foreground text and icon colors (e.g. KPI deltas, red debt
  text, `_ChipShell` star, inventory qty colors), so in dark mode these dark-700 tones sit on dark
  surfaces with poor contrast. Only 2 files branch on brightness outside theme.dart. No dark
  screenshots exist in the harness set.

### 2.2 Shared component kit (`lib/core/widgets/widgets.dart`, header comment line 1-3)

| Component | Signature / behavior | Line |
|---|---|---|
| `PageScaffold` | `{title, subtitle?, body, actions=[], fab?, bottom? (PreferredSize, e.g. TabBar), padding=all(16), leading?}` → `Scaffold(AppBar + Padding(body))`. Used by 13 module screens. | 19 |
| `EmptyState` | `{icon, title, message?, action?}`, centered, max width 380, icon in a `primaryContainer@0.5` circle (size 40). 44 files use it. | 66 |
| `ErrorView` | `{error, onRetry?}` → `EmptyState(error_outline, "Что-то пошло не так", errorText(e), Retry)` | 113 |
| `LoadingView` | centered `CircularProgressIndicator.adaptive` (no skeletons anywhere) | 130 |
| `AsyncView<T>` | `{value: AsyncValue<T>, data: (T)→Widget, onRetry?}`, data / error / loading switch | 138 |
| `errorText(e)` | `BusinessException.message`, maps SQLite UNIQUE errors (barcode/card/code) to localized text | 152 |
| `showSuccess(ctx, msg)` / `showError(ctx, err)` | floating SnackBar, green or red background, icon, error lasts 5 s | 167/180 |
| `runGuarded(ctx, action, {success})` | try/catch wrapper → toast, returns bool | 195 |
| `confirm(ctx, {title, message?, ok?, cancel?, destructive=false})` | `AlertDialog`, red FilledButton when destructive, returns `Future<bool>` | 207 |
| `promptText(ctx, {title, label?, initial?, required=true})` | single-line text dialog (reasons), returns `String?` | 234 |
| `MoneyField` | `{label, initial(int minor)?, onChanged(int?), validator?, required, allowZero, autofocus, controller?, onSubmitted?, helper?, enabled}`; digit grouping as you type (`MoneyGroupingFormatter`), currency suffix, validation (required, invalid, negative, zero) | 272 |
| `QtyField` | `{controller, label?, unit?, allowZero, autofocus, onSubmitted?}`; decimals for fractional units, integer check for `pcs` | 347 |
| `SearchField` | `{onChanged, hint?, autofocus, controller?, focusNode?, onSubmitted?, debounce=250ms}`, clear button | 393 |
| `StatCard` | `{label, value, icon?, color?, hint?, onTap?, dense}`: icon tile on the **left** (10-px pad, color@0.12), label above a bold value (titleLarge, or titleMedium when dense) | 461 |
| `StatusChip(label, {color})` | pill, color@0.12 bg, 12-sp w600 text, radius 6 | 531 |
| `SectionCard` | `{title, subtitle?, child, trailing?}`: Card + 16 padding + title row (min height 40) | 555 |
| `showFormDialog<T>(ctx, {title, child, width=520})` | Dialog with title row + close X, max height 90% | 602 |
| `MoneyGroupingFormatter` | "1234567" → "1 234 567", caret preserved | 626 |
| `pluralRu` (deprecated), `formatDate` (dd.MM.yyyy), `formatDateTime`, `formatTime` | hand-rolled, **not locale-aware** (EN users also see dd.MM.yyyy) | 651-663 |

Other shared widgets:
* `core/widgets/pickers.dart`: `searchProducts(db, q)` (name LIKE / SKU / barcode, active only,
  limit 50), `findByCode`, `pickProduct(ctx)` (640-px dialog, Enter = exact barcode), `searchCustomers`,
  `pickCustomer(ctx)` (with inline "new customer" mini-form).
* `core/widgets/pin_pad.dart` `PinPad({onCompleted, length=4, maxLength=8, error?, busy})`: 3×4 keypad of
  76×64 buttons, dot indicators, keyboard input, auto-clear after submit.
* `core/widgets/language_picker.dart`: `UiLanguagePicker` (ChoiceChips), `UiLanguageChip`
  ("RU ▾" for login), `ReceiptLanguageTile` (writes `receipt_locale` + audit + markDirty).
* **Feature-local but reused cross-module** (not in the core kit):
  `reports/widgets/kpi.dart` → `KpiTile` (icon inline **above** the value, headlineSmall value,
  `DeltaBadge` vs previous, `inverse` flag, tooltip), `ResponsiveGrid({minTile, maxColumns,
  stretchLast})`, `TwoPane`; `reports/widgets/charts.dart` → `SimpleBarChart` (Container bars +
  Tooltip, highlight, optional axis max label), `ShareBars`, `HourHeatmap` (7×24), `DeltaBadge`,
  `paymentMethodColor`; `reports/widgets/report_table_view.dart` → `ReportTableCard` (sortable
  `DataTable`, page 50 then +200 "show more", phone card-list fallback under 560 px, `ExportMenu`:
  copy CSV / save CSV / save PDF / print); `settings/settings_widgets.dart` → `SectionView`,
  `SaveBar` (sticky unsaved bar), `SettingsFormMixin`, `SettingSwitch` (instant-apply), `TileCard`,
  `InfoBanner`, `copyToClipboard`; `products/product_widgets.dart` → `FormSection`, `FieldRow`,
  `ReadOnlyField`, `StockBadge`, `CategoryDot`, `ProductRow`, `ProductTableHeader`.
  `products/products_screen.dart:535-634` → private `_MenuChip` / `_ChipShell` filter chips.

### 2.3 Consistency findings (design system level)

* Two KPI cards: `StatCard` (core; used in customers, inventory, products detail, purchasing
  suppliers, shifts, staff, marketing) vs `KpiTile` (reports; used in dashboard and reports). They differ
  in icon placement, value size and delta support. The screenshots show the difference between Inventory
  and Dashboard directly.
* Three table idioms: (a) `ReportTableCard`/`DataTable` (reports, roles matrix only); (b) hand-rolled
  `Row` + fixed `SizedBox(width: …)` "tables" (products list `ProductRow`, inventory stock, receipt
  documents `_ReceiptsTable` `receipt_documents_view.dart:235`, receipt lines `_LinesTable`
  `receipt_document.dart:470`, supplier ledger); (c) `ListTile` lists (orders, suppliers, users,
  audit, notifications, movements). None share sorting, column resize, selection or export, except (a).
* Two filter idioms: custom `_MenuChip` dropdown chips (Products) vs `FilterChip`/`ChoiceChip` +
  `DropdownButtonFormField` (Inventory, Purchasing, Staff audit, Notifications, Movements).
* Two `StockFilter` enums with different semantics: `products/product_logic.dart:154`
  (`all,inStock,low,out,negative`; `out` = `stock_qty <= 0`) vs `inventory/inventory_logic.dart:282`
  (`all,low,out,negative`; `isOut` = `stockQty == 0` exactly). The dashboard counts `out` as `<= 0`. The
  notification engine counts `out` as `<= 0` and (min>0 or any movement).
* Tabs: `Tab(icon, text)` (72 px, icon over text) in Inventory/Purchasing/Staff vs a 44-px inline
  icon+label row in Reports.

---

## 3. Screen-by-screen inventory

Permission source: `lib/core/permissions.dart`. owner/admin = all 21 perms; manager = all except
`manageStaff, manageSettings, viewAudit`; cashier = `sell, openCloseShift, cashInOut, viewProducts,
viewCustomers, editCustomers`; storekeeper = `viewProducts, editProducts, viewCost, stockOps,
purchasing`.

### 3.1 Dashboard — `/dashboard` → `DashboardScreen` (`dashboard/dashboard_screen.dart`) — IMPLEMENTED
* Gate: route `viewReports`. AppBar: title "Обзор", subtitle "Сегодня, dd.MM.yyyy · user", actions
  Reports icon (viewReports), FilledButton "Касса" (sell). A 1-minute ticker refreshes "today".
* State switch: `storeProgressProvider` → if `sales == 0` show **`_Onboarding`** (3-step checklist,
  §4.3), else `_DashboardBody`.
* Body layout by content width: ≥1150 = KPI row, [chart 2/3 | shift card + alerts 1/3], [top-5 |
  payments | recent receipts]; 720–1150 = 3/2 split + 2 columns + recent; <720 = single column.
* Sections: KPI row (5 `KpiTile`: revenue today, receipts, average check, gross profit (only with
  `viewCost`) with margin, returns with count and voids; each vs **yesterday up to the same time**);
  revenue for 14 days (`SimpleBarChart`, today highlighted, summary "итого / в среднем за торговый
  день"); `_ShiftCard` (open shift: number, since, duration, cashier, receipts and revenue; "long" chip
  at ≥16 h; closed: CTA "Открыть"); `_Alerts` (stock low/out → /inventory; customer debt → /customers);
  top-5 products (Today / 7 days segmented); payments today (`ShareBars` by method); last 5
  receipts (voided struck through; status label).
* States: loading/error via `AsyncView` (only the top-level has `onRetry`); empty texts per card
  ("Нет продаж", "Нет оплат"). Links are disabled with a "no access" tooltip when the role cannot open
  the target route (`canOpenRoute`).
* MISSING: date-range selection, store/branch comparison, goals/targets, customizable widgets,
  drill-down to a filtered list (links go to the module root only), sparkline per KPI.

### 3.2 Products — `/products` → `ProductsScreen` (`products/products_screen.dart`) — IMPLEMENTED
* Gate: route `viewProducts`. Actions: "Категории" (TextButton; in the overflow on phones), overflow
  menu (Import CSV [editProducts], Export CSV [by filter / whole catalog]), FilledButton
  "Новый товар" (editProducts, Ctrl+N; FAB on phones).
* List: `SearchField` (name/SKU/barcode; Enter with an exact code opens the product or offers to
  create one with that 8–14-digit barcode, `products_screen.dart:98-118`); filter chips: category
  (incl. "Без категории"), stock (`all/inStock/low/out/negative`), active (`active/archived/all`),
  favorites toggle, sort (`name/price/stock/margin/updated` asc or desc); "Сбросить". Count label
  "Товаров: N". SQL paging 100 rows plus infinite scroll (`products_repo.dart:165-184`; margin sort =
  `(price-cost_price)/price`).
* Row (`ProductRow`): category color dot, name, ★ favorite, barcode · category, price, cost (viewCost),
  margin % (viewCost), `StockBadge`.
* Selection mode ("Выбрать" or long-press; tri-state header checkbox): bulk Category
  [editProducts], Prices % [editPrices] (`bulk_dialogs.dart:65`, % change + rounding step, preview,
  confirm), Price labels, Archive, Restore, Export. On phones 2 icons + overflow.
* Detail: master-detail panel on wide screens (36% width, 380–560 px) or a pushed `ProductDetailPage` on
  narrow ones (`product_detail.dart`): header with Edit, Price label, ⋮ (Duplicate, Favorite,
  Archive/Restore, Delete [confirm; blocked when history exists → offers archive]);
  `StatCard`s: price, cost (viewCost), stock (color by level, min), sold for 30 days, revenue for 30 days,
  last receipt; "Характеристики" (barcode, SKU, unit, wholesale price, VAT, negative sale,
  warranty months, supplier, updatedAt, description); last 50 stock movements.
* Editor (`product_editor.dart`): dialog max 820 px on wide screens, full-screen page on phones or
  height <560; Ctrl+S, Esc with dirty-confirm. Sections: Basic (name*, category + inline "new
  category", unit `pcs/kg/g/l/m/pack`, description, active, favorite); Prices (retail* [editPrices
  for existing], cost (viewCost; avg-cost hint), wholesale, live margin/markup/profit per unit,
  "price below cost" warning, VAT chips 0/12/15/20 + custom); Codes (barcode with EAN-13 check and
  internal EAN generator, SKU with suggestion); Stock (track stock, allow negative, min stock,
  initial stock [new] or current stock [read-only]); Extra (warranty months 0–240, default
  supplier). Save-time confirms: duplicate barcode → replace, price < cost, zero price.
* Categories dialog (`categories_dialog.dart`): create, rename, recolor (12-color palette),
  drag-reorder (`ReorderableListView`), delete with product count. `categories.parentId` exists in
  the schema but is **unused in UI** (flat categories only).
* Import CSV (`import_export.dart`): paste text **or type a file path** (`_loadFile`, ≤20 MB; there is no
  file-picker package in pubspec), delimiter auto-detect, header aliases ru/en (`product_logic.dart:425`),
  preview with per-row errors, "update existing" switch, sample. Export CSV of current filter or selection
  (cost column only with viewCost) to Documents.
* Price labels (`price_labels.dart`): A4 grid small 4×10, medium 3×8, large 2×5; copies each; with or without
  barcode (EAN-13/EAN-8/Code128) → PDF print.
* States: loading (first load spinner, then a thin `LinearProgressIndicator` while refetching),
  error + retry, empty catalog (CTA new/import), nothing found (reset filters).
* MISSING: product images, variants (size/color matrix), multiple barcodes per product, serial/IMEI
  tracking, batches/expiry, unit conversions/packs, multiple price lists (only retail + one wholesale
  field), per-branch price or stock, brand/manufacturer attributes, custom fields, column chooser,
  saved filters.

### 3.3 Inventory (Склад) — `/inventory` → `InventoryScreen` (`inventory/inventory_screen.dart`) — IMPLEMENTED
* Gate: route `stockOps` and an in-screen lock `EmptyState` (double guard). 5 tabs, swiping disabled:
  1. **Остатки** `StockTab` (`inventory/stock_tab.dart`): 4 `StatCard`s (tracked positions, value at cost
     [viewCost], value at retail + potential markup, "Мало / нет / минус" counts); search; category
     dropdown; FilterChips All/Low/Out/Negative with counts; rows (name + Low/Out/Negative chip,
     category · SKU · barcode · min, cost, price, stock value, qty colored) and ⋮ per row: Приход (quick
     receipt dialog → posts a numbered receipt document), Списание, Корректировка (adjust with
     required reason), Движения (last 200). **Loads all products into memory** (`invProductsProvider`,
     `inventory_logic.dart:69`). Products uses SQL paging.
  2. **Приход** `ReceiptTab`: segmented "Новый приход | Документы". Form: supplier, supplier invoice
     no., comment, scan field + "Добавить товар"; lines with qty, purchase price, optional new retail price
     [editPrices]; Clear (confirm), Post (confirm) → `ReceiptService` "Приход №N". Documents list
     (`receipt_documents_view.dart`): date range, supplier, status (posted/reversed), search; a
     hand-rolled table on wide screens or cards on narrow ones; open document (`receipt_document.dart`): info,
     lines, print PDF, **Сторно** with required reason (stockOps).
  3. **Списание** `WriteOffTab`: form (product picker, qty, reason chips: Брак/defect, Истёк срок/
     expired, Испорчен/spoiled, Недостача/shortage, Личное пользование/personal use, Другое [comment
     required], `inventory_logic.dart:39`) + journal of 30 days (max 100 shown, total at cost).
     Write-off is a **movement, not a numbered document**.
  4. **Инвентаризация** `CountsTab` (`counts_tab.dart`): list of counts (draft/completed/cancelled);
     create with scope All / Category / Selected + note; editor: scan "+1", counted qty per line,
     filters, warnings when stock changed since start, "not in sheet → add?" confirm; summary
     surplus/shortage value; actions Save, Blank (PDF count sheet), Post (confirm with value
     [viewCost]), Cancel. The diff is posted against **current** stock (`CountLine.diff`).
  5. **Движения** `MovementsTab`: filters date range, type (sale, return, receipt,
     receipt_reversal, writeoff, adjustment, inventory, transfer), product picker; limit 500.
* MISSING: warehouses or locations, transfers between locations (the type label `transfer` exists, no
  feature), batches/lots/expiry dates, serial numbers, numbered write-off documents with approval,
  barcode label printing from receipt, stock reservation, export of movements.

### 3.4 Purchasing (Закупки) — `/purchasing` → `PurchasingScreen` (`purchasing/purchasing_screen.dart`) — IMPLEMENTED
* Gate: route `purchasing` and an in-screen lock. Tabs:
  1. **Поставщики** `SuppliersTab`: list (search, "Только с долгом" filter, total "Мы должны: X"),
     "+ Поставщик" form (name, phone, contact person, tax id, address, note). Detail (master-detail;
     empty right pane "Выберите поставщика" until a selection): debt `StatCard`, "Оплатить", "Новый заказ";
     sub-tabs **Взаиморасчёты** (supplier ledger with period chips, totals, running balance, "Корректировка"
     [**manageSettings**], "Акт сверки" PDF / save CSV / copy CSV, cancel payment with reason
     [cash requires `cashInOut` and an open shift of this register]), **Заказы**, **Оплаты**. Delete supplier
     with confirm.
  2. **Заказы** `OrdersTab` (`orders_tab.dart`): status chips (Активные, Черновик, Заказан,
     Частично получен (derived), Получен, Отменён, Все); list → `OrderDetail`: Mark ordered, Receive goods
     (dialog: invoice no., per-line received qty and purchase price, "all as ordered" / "zero all",
     confirm → receipt document), Edit (draft only), Pay, ⋮ Print / Share / Cancel or Close without
     remainder (reason via `promptText`); chips order/received/paid amounts; linked receipts.
     PO editor: supplier*, expected delivery date, note, scan or pick products, qty, price, "Save and
     send".
  3. **Автозаказ** `ReorderTab`: target days field + Recalculate; rows with checkbox, suggested qty,
     supplier dropdown; "Создать заказы" → one draft PO per supplier (`createOrdersFromSuggestions`,
     note "Автозаказ").
  4. **Закупочные цены** `PriceControlTab`: period 30/90/180/365 days, "rise only" filter; per-product
     history of receipt unit costs with % change; spike = >10% (`PricePoint.isSpike`).
* Payment methods for suppliers: cash, card, transfer (`purchasing_logic.dart:49-53`).
* MISSING: supplier price lists or catalogs, multi-currency purchase, landed costs (freight/customs),
  PO approval workflow, emailing PO to supplier (Share = OS share sheet), supplier returns
  document (only receipt reversal), purchase-to-pay matching, supplier ratings.

### 3.5 Reports (Отчёты) — `/reports` → `ReportsScreen` (`reports/reports_screen.dart`) — IMPLEMENTED
* Gate: route `viewReports`. Global period (`reportPeriodProvider`, default **Неделя**; presets
  today, yesterday, week, month, lastMonth, quarter, year (calendar-to-date) + custom date range;
  `PeriodButton`, `widgets/period_picker.dart`). Seven scrollable tabs: Продажи, Товары, Сотрудники,
  Оплаты, Склад (period-based), Прогноз спроса, AI-аналитика (not period-based; subtitle "за 30 дней").
* Every table is a `ReportTableCard` with sort, paging and export (copy CSV / CSV / PDF / print). Cost-
  related columns and tiles are hidden without `viewCost`. Formulas are in §5.1.
* States: `AsyncView` loading/error (retry on some), empty texts per table, "no sales in period"
  info card.
* MISSING: scheduled or e-mailed reports, multi-store consolidation, custom report builder, tax/VAT
  report, P&L with expenses (no expense module beyond cash movements), cash-flow, inventory turnover /
  GMROI, customer cohort / RFM in reports (segments live in CRM), comparison to arbitrary period
  (only "previous period of same length"), line/area charts.

### 3.6 Notifications — `/notifications` → `NotificationsScreen` (`notifications/notifications_screen.dart`) — IMPLEMENTED
* No route permission (see §1.1). AppBar subtitle "N непрочитанных"; actions "Проверить сейчас" (F5),
  "Прочитать все", ⋮ "Удалить прочитанные" (confirm). Chips: Все (n), Непрочитанные (n), per kind (n).
  List (latest 500): icon/color per kind, title, body, time, unread dot; tap → marks read and goes
  to the kind route (**module root only**, `refId` is not used for navigation); swipe to delete with Undo
  `SnackBarAction`; ⋮ per item read/unread, open, delete. Empty state with "Проверить сейчас".

### 3.7 Staff (Сотрудники) — `/staff` → `StaffScreen` (`staff/staff_screen.dart`) — IMPLEMENTED
* Gate: route `manageStaff` and an in-screen lock. AppBar action `ClockButton` (labelled). Tabs:
  1. **Сотрудники** `UsersTab`: search, "show inactive", "Добавить сотрудника"; tile: name, role chip,
     "Вы", inactive, "На работе", last login, today's hours; ⋮ Edit, Activate/Deactivate (confirm;
     deactivation closes open work sessions). `UserForm` (`user_form_dialog.dart`): name*, phone,
     role (owner assignable only by owner, `staff_logic.dart:33`), PIN + repeat (new) or "reset PIN"
     switch, max manual discount %, commission %, monthly sales plan (money); guards against
     demoting yourself and against removing the last owner (`lastOwnerGuard`, `staff_logic.dart:19`).
  2. **Рабочее время** `TimeTab`: range chips, employee filter, add or edit manual entry (start/end,
     note; overlap and >24 h validation), totals `StatCard`s.
  3. **Мотивация** `MotivationTab`: month picker; per seller net revenue, plan completion %, commission,
     average check; top-3 medal colors.
  4. **Роли и права** `RolesTab`: **read-only** permission matrix (DataTable on wide screens, per-permission
     role chips on phones). There is nothing to edit.
  5. **Журнал действий** `AuditTab` (only `viewAudit`): date range, employee, action group (19 groups:
     auth, sale, shift, cash, stock, inventory, user, time, product, debt, bonus, discount, pos,
     customer, supplier, po, promotion, settings, backup); latest 500; sensitive actions highlighted
     (`auditIsWarning`, `staff_logic.dart:641`). The audit log is per device (not synced, per PROJECT_STATUS).
* MISSING: custom roles or permission editing, per-branch roles, payroll or salary calculation (only
  commission %), shift scheduling or rosters, employee documents, login by e-mail/password per
  employee (PIN only), 2FA.

### 3.8 Settings (Настройки) — `/settings` → `SettingsScreen` (`settings/settings_screen.dart`) — IMPLEMENTED
* Gate: route `manageSettings` and an in-screen lock. Wide: 290-px section list (icon, title, hint) +
  content; narrow: list → pushed section page. Unsaved-changes guard (`SettingsDirtyScope`,
  `confirmDiscard`). Text fields save through the sticky `SaveBar` (Ctrl+S). **Switches, segmented controls and
  rounding apply instantly** (`SettingSwitch`, `applySettings`), so the section mixes two save models.
  All saves audit `settings.change` and markDirty for sync (`settings_logic.dart:saveSettings`).
* Sections and settings: see §5.3.

### 3.9 Auth — `/login` → `LoginScreen`, `/setup` → `SetupScreen` (+ `SetupJoinPanel`) — IMPLEMENTED
See §4.

---

## 4. Onboarding / setup wizard and login flow

### 4.1 First run (`auth/setup_screen.dart`, `SetupScreen`)
Router forces `/setup` while `settings.setup_done != '1'`. A single 560-px card shows "Добро пожаловать" and intro text.

* **Step 1 — Магазин** (`_storeStep`): UI language chips (`UiLanguagePicker`, ru/uz/ky/en, applied
  instantly); store name* (required); address; phone; tax ID (ИНН). Below the buttons, **only if** a sync
  transport is available **and** the DB has no business data (`_canJoin`, line 172): divider "или" +
  "Подключиться к существующему магазину" (→ §4.2).
* **Step 2 — Валюта** (`_currencyStep`): ChoiceChips from `CurrencyConfig.presets` (`core/money.dart`):
  UZS «сум» 0 dp, TJS «сом.» 2, KZT «тг» 0, KGS «сом» 2, RUB «₽» 2, USD «$» 2 (symbol before);
  live example "1 234 500"; warning (amber) that the currency cannot be changed after the first sale.
* **Step 3 — Владелец** (`_ownerStep`): owner name*; PIN + repeat (`PinHasher.validate`: 4–8 digits,
  not all the same digit, not an ascending or descending run); checkbox "Загрузить демо-данные".
* Stepper: custom `_Steps` (3 circles with check marks), Back / Next / "Начать работу" with a busy spinner.
* `_finish()` (`setup_screen.dart:40-86`):
  1. if the DB is already connected to the cloud → abort (`syncConnectedProvider` invalidated);
  2. `AuthService.createUser(name, Role.owner, pin)`;
  3. writes settings: `store_name, store_address, store_phone, store_tax_id, currency_code,
     currency_symbol, currency_decimals, currency_symbol_before, require_shift=1,
     allow_negative_stock=0, return_days=14, loyalty_enabled=0, loyalty_earn_percent=2,
     loyalty_max_redeem_percent=50, receipt_footer=<localized>, receipt_locale=<UI lang>,
     demo_mode=0|1`;
  4. `Money.currency = chosen`; if demo, `DemoSeeder(db).seed(ownerId)` (D-013, sets a demo
     badge on login);
  5. `setup_done=1`, **auto-login as owner**, invalidate `setupDoneProvider` → router: `/setup` →
     `/login` → `homeFor(owner)` = **`/pos`**.
* There is no tax-system, business-type, timezone, logo, or first-register naming step. Tenant or
  organization creation in a cloud account is MISSING (the account is only created in the optional
  join flow).

### 4.2 Join an existing store (`auth/setup_join.dart`, `SetupJoinPanel`) — D-025/D-026
1. UI language chips; title "Подключиться к магазину"; intro.
2. `SyncSignInForm` (`settings/sync_widgets.dart:109`): fields **Firebase Project ID, Web API key**,
   e-mail, password (+ repeat in register mode). Link-switch "Нет аккаунта? Зарегистрироваться"
   (`signUp`). The endpoint fields are pre-filled only from previously stored `sync_state`. There is
   **no built-in default endpoint** (grep for `fromEnvironment` / project id: none), so a fresh install
   requires typing the Firebase project id and API key.
3. Signed in → "Вы вошли как …" → `SyncStorePicker` (list of stores where the uid is a member;
   auto-select if one) → "Подключить" → `joinStore(id)`: register as the next register code, pull
   everything (users included) → `setup_done` set by the engine → PIN login.
4. New account with no stores → banner + "Создать новый магазин" (back to the local wizard) + warning
   about disabling self-registration.
5. Interrupted join → "resume" view (DB already connected): retry download, re-sign-in if the token was
   rejected; there is no way back to a local store.

### 4.3 In-app onboarding (dashboard)
`_Onboarding` (`dashboard_screen.dart:95-206`) is shown on `/dashboard` while there are zero valid sales:
progress bar `stepsDone/3` with three cards: (1) add products → `/products` (done when products>0),
(2) open shift → `/shifts` (done when shifts>0), (3) first sale → `/pos`. The CTA is disabled with a
tooltip
if the role lacks access. **Gap:** after setup the owner lands on `/pos` (§1.1), so this checklist is
only seen if the user navigates to Обзор.

### 4.4 Login / lock (`auth/login_screen.dart`)
* Gradient background (primary@0.10 → scaffold), 440-px card: logo "D", store name (headlineSmall),
  live clock and date (20-s timer), "Введите PIN-код", `PinPad` (auto-submit is not used; OK enabled at ≥4
  digits; physical keyboard), chips "Демо-режим" (demo_mode) and test-store badge (sync env `test`),
  `UiLanguageChip`.
* `AuthService.loginWithPin` (`domain/services/auth_service.dart:90-131`): PIN alone identifies the
  user (unique among active users; iterated SHA-256 with salt, 20,000 iterations,
  `core/security/pin.dart:14`). Global throttle: ≥10 `auth.fail` audit rows in 5 min → "too
  many attempts" (`maxAttempts=5`, `lockMinutes=5`, threshold `maxAttempts*2`). A PIN matching two
  users → refuse + audit `auth.pin_conflict`. Per-user `lockedUntil` is honored but not incremented
  here. Success → `lastLoginAt`, audit `auth.login`, `sessionProvider.login(u)`.
* Lock = `logout()` (Ctrl+L or profile menu) → back to `/login`. Session is in memory only; there is no
  persistence or auto-lock on idle.
* MISSING: user list or avatar picker, "forgot PIN" flow, owner e-mail/password login to a cloud
  back office, SSO, 2FA, device trust, idle timeout.

---

## 5. Reports/KPIs, notifications, settings

### 5.1 KPI and report formulas (`reports/data/report_queries.dart`, `analytics.dart`, `insights.dart`)
Conventions (file header lines 1-14): money is `int` minor units; periods are half-open
`[start,end)`; drift stores DateTime as unix seconds; local day or hour buckets use
`date(x + utcOffset, 'unixepoch')` with the device offset (no DST support assumed).
`validSale = "s.deleted_at IS NULL AND s.status NOT IN ('voided','held')"` (line 21). **Returns are
subtracted by return date (cash basis).**

| KPI / block | Formula (code) | Tables |
|---|---|---|
| Receipts | `COUNT(*)` valid sales in period | sales |
| Gross (Продажи) | `SUM(sales.total)` (after discounts) | sales |
| Subtotal | `SUM(sales.subtotal)` (before discounts) | sales |
| Discounts | `SUM(sales.discount_total)`; `discountPct = discounts/subtotal×100` | sales |
| Cost (COGS) | `SUM(sales.cost_total)` | sales |
| Voids | `COUNT` status='voided' | sales |
| Returns total / count | `SUM(returns.total)`, `COUNT` by `returns.created_at` | returns |
| Returns cost | `SUM(return_items.qty × sale_items.unit_cost)` where `returns.restock=1` | return_items, returns, sale_items |
| **Net revenue** | `gross − returnsTotal` (`SalesSummary.net`, line 64) | |
| Net cost | `cost − returnsCost` | |
| **Gross profit** | `net − netCost` | |
| Margin % | `profit/net×100` | |
| Average check | `round(gross/receipts)` (before returns) | |
| Returns % | `returnsTotal/gross×100` | |
| By day (`_byDaySql`, l.127) | UNION of sales (gross, cost, n, disc) and returns (−restocked cost); zero-filled for each calendar day | sales, returns, return_items, sale_items |
| By hour × weekday (`_byHourSql`, l.173) | `strftime('%w'/'%H')` counts and revenue; heatmap 7×24; "receipts per day" = n / `period.dayCount`; peak hour | sales |
| By product (`_netLinesSql` + `_byProductSql`, l.216-237) | sale lines (+qty, +total, +qty×unit_cost) UNION return lines (−qty, −amount, −cost if restock) grouped by product; ordered by revenue | sale_items, sales, return_items, returns, products, categories |
| By category (l.269) | same net lines grouped by `products.category_id`; distinct products | + categories |
| ABC (`abcClassify`, analytics.dart:36) | by revenue desc; class A while the cumulative share **before** the item is <80%, B <95%, else C; value ≤0 → C | in-memory |
| Staff (`_staffSql`, l.317) | by `cashier_id` or `seller_id`: receipts, revenue, discounts, voids; returns joined to the original sale's employee by return date; net = revenue − returns | sales, returns, users |
| Payments (`_paymentsSql`, l.371) | `sale_payments.amount` by method for valid sales in period, minus `returns.total` by `refund_method`; n = count of payment rows | sale_payments, sales, returns |
| Customer debts (`_debtSql`, l.405) | issued = Σ ledger `debt_sale`; collected = −Σ `debt_payment`; adjusted = Σ `debt_adjust`; outstanding = Σ `customers.debt_balance>0`; debtors count | customer_ledger, customers |
| Gift-card advances (D-023) | sold / refunded by method from `gift_card_sales`/`gift_card_sale_payments`; shown as "аванс, не выручка" | gift_card_sales, gift_card_sale_payments |
| Stock value (l.437) | per category: Σ `stock_qty×cost_price`, Σ `stock_qty×price` for tracked items with stock>0; potential profit = retail − cost; avg markup = (retail−cost)/cost | products, categories |
| Dead stock (l.467) | tracked, stock>0, created >60 days ago, no valid sale in the last 60 days; frozen value = stock×cost; last sale date | products, sale_items, sales |
| Write-offs by reason (l.498) | `stock_movements` type='writeoff': count, −qty, −qty×unit_cost grouped by trimmed reason | stock_movements |
| Demand forecast (`computeForecast`, analytics.dart:104) | window = product age clamped 7…28 days; `avg = max(0,sold28)/window`; `recent = sold7/7`; `cover = stock/avg`; `stockout = now + cover`; `reorder = ceil(avg×horizon + minStock − stock)` (0.1 step for fractional); `atRisk` = cover ≤7 days; trend% = (recent−avg)/avg; horizon 7/14/30 | `_demandSql`: products, sale_items (qty − returned_qty), sales |
| Dashboard "vs yesterday" | yesterday 00:00 → (now − 1 day) rounded down to 5 min (`_yesterdaySoFar`, dashboard_screen.dart:323) | |
| Reports "vs previous" | `ReportPeriod.previous` = same number of days immediately before (`period.dart:95`); `DeltaBadge` % = (cur−prev)×100/|prev| | |
| Dashboard alerts | low = tracked active with `0<stock≤min (min>0)`; out = `stock ≤ 0`; debt total & debtors (`dashboard_providers.dart:38-65`) | products, customers |
| Shift totals | receipts and Σ total of valid sales in shift − Σ returns in shift | sales, returns, shifts, users |

**AI-аналитика** (`buildInsights`, insights.dart:79), offline and explainable. Windows: week = last 7 days
incl. today, prevWeek = 7 days before, month = last 30 days:
1. revenue up or down ≥10% week over week (positive / warning → /marketing);
2. out of stock with demand (critical) and stockout within ≤7 days (top 3; critical if ≤3 days) → /purchasing;
3. category with ≥40% of profit (info, viewCost);
4. products with margin <5% or negative (top 3, viewCost) → /products;
5. ≥3 customers inactive for 60+ days (visits>0) → /marketing;
6. discounts ≥10% of subtotal (30 days);
7. returns ≥5% with ≥3 returns (30 days) → /sales;
8. 2-hour peak window holding ≥25% of receipts (needs ≥30 receipts) → /staff;
9. dead stock (60 days) with frozen value → /inventory;
10. overdue debtors (FIFO allocation of payments, `loadOverdueDebtors`, insights.dart:351) → /customers;
11. best seller of the week (≥3 products sold) → /inventory.
Sorted critical > warning > info > positive. Recomputed only on open or Refresh (FutureProvider).

**Inconsistencies to resolve in Phase Zero:**
* Product detail "Revenue (30 days)" uses **sale-date basis** with returns prorated by `returned_qty`
  (`products_repo.dart:239-271`). Reports use **return-date (cash) basis**. The same product shows
  different numbers on the two screens.
* Two reorder algorithms: Reports forecast (28-day window, age-clamped, ignores open POs) vs
  Purchasing "Автозаказ" (`computeReorder`, `purchasing_logic.dart`: 30-day lookback,
  `need = max(targetDays×avg, minStock) − stock − onOrder`, includes drafts and ordered POs).
* Staff report credits returns to `cashier_id`/`seller_id`. Motivation credits
  `COALESCE(seller_id, cashier_id)` (`staff_logic.dart:452`).

### 5.2 Notifications (`notifications/notification_engine.dart`)
Table `notifications` (`core/db/tables.dart:438`): `kind, title, body, refType, refId, isRead` +
sync columns. Title and body are stored already localized in the UI language at creation time.

| Kind | Trigger (SQL / logic) | Auto-resolve | Route |
|---|---|---|---|
| `low_stock` | active tracked product with `0 < stock_qty ≤ min_stock` (l.76-100) | when no longer low | /inventory |
| `out_of_stock` | `stock_qty ≤ 0` and (`min_stock>0` or any stock movement) | when restocked | /inventory |
| `debt_due` | `loadOverdueDebtors`: unpaid part of `debt_sale` with `due_date < now` (FIFO) | when no longer overdue | /customers |
| `birthday` | `customers.birthday` matches today (29 Feb → 28 Feb in common years) | next day | /customers |
| `shift` | open shift of **this register** (`device_code`) opened > 16 h ago (`longShiftHours`) | when closed | /shifts |
| `system` | sync conflict recorded (`core/sync/sync_service.dart:2100-2117`, refType `sync_conflict`) | no | none |
| `task` | defined kind, **no producer found** (grep) | — | none |

Engine rules: runs once at shell start, then every 10 minutes, and on "Проверить сейчас"/F5. Dedupe key
`kind|ref_id`: blocked while an unread one exists or one was created in the last 24 h
(`renotifyAfter`). At most 100 per kind per run. Everything happens inside one transaction with
markDirty, so notifications **sync to all registers**.
MISSING: per-user or per-role targeting (all users see all), push/OS notifications, e-mail,
SMS, Telegram, user preferences or mute, entity deep links, notification for large discounts, voids, or cash
discrepancies, expiring batches (no batches), subscription/limit alerts.

### 5.3 Settings — sections and every exposed key
Store keys live in the `settings` key/value table (`Settings(key TEXT PK, value TEXT)`). Constants are
in `SettingKeys` (`settings/settings_logic.dart:18-51`).

| Section (RU) | Controls → keys | Save model |
|---|---|---|
| **Магазин** (`store_section.dart`) | store name* (`store_name`, ≤120), address (`store_address`), phone (`store_phone`, 5–15 digits), tax ID (`store_tax_id`, digits 9–14), receipt footer (`receipt_footer`, ≤300 chars, <6 lines); paper width 58/80 (`receipt_width_mm`); auto-print receipt (`auto_print_receipt`); receipt language (`receipt_locale`, `ReceiptLanguageTile`) | text = SaveBar; width, auto-print, language = instant |
| **Валюта и налоги** (`currency_section.dart`) | currency (6 presets → `currency_code/_symbol/_decimals/_symbol_before`; **locked after first sale**, `hasAnySale`); default VAT % (`default_vat_percent`, chips) | currency instant with confirm (resets banknotes and rounding); VAT = SaveBar |
| **Продажи** (`sales_section.dart`) | require open shift (`require_shift`, default on, confirm); allow negative stock (`allow_negative_stock`, confirm); debt requires a limit (`debt_requires_limit`); return period in days (`return_days`, 0–3650, 0 = unlimited); quick-tender banknotes (`pos_banknotes`, ≤10, per-currency defaults); cash rounding (`cash_rounding`: none/50/100/500/1000 minor units, D-015) | switches and rounding instant; days and banknotes = SaveBar |
| **Лояльность** (`loyalty_section.dart`) | enable (`loyalty_enabled`); earn % (`loyalty_earn_percent`); max redeem % of receipt (`loyalty_max_redeem_percent`); live example | switch instant; % = SaveBar |
| **Кассы и устройства** (`devices_section.dart`) | registers CRUD (`registers` table: name, active; delete blocked with an open shift); "this device" → register binding (shared_prefs `register_id`, audit `register.bind_device`); printer test print (PDF, width from setting; "not fiscal"); scanner tips (5 texts) | instant |
| **Синхронизация** (`sync_section.dart`) | status card (store, account, device code, last sync, pending, next retry), Connect (dialog: project id, API key, e-mail, password, store), Sync now, Sign in again, Disconnect (destructive confirm); integrity check card; conflicts journal | actions |
| **Внешний вид** (`appearance_section.dart`) | theme system/light/dark (`theme_mode`); UI language (device pref `ui_locale`) | instant |
| **Резервное копирование** (`backup_section.dart`) | last backup (`last_backup_at`), "Создать копию", daily auto-backup (`auto_backup_daily`), folder path copy, list of backups (restore on next start with confirm, copy path, delete), cancel pending restore | actions and instant |
| **Данные** (`data_section.dart`) | demo vs live mode info (`demo_mode`) with manual steps to start clean (no "reset" button), DB path copy; export products CSV, export customers CSV | actions |
| **О программе** (`about_section.dart`) | version `appVersion='1.0.0'`; "license": **trial placeholder** 30 days from `installed_at` (`trialPeriodDays`, progress bar) that is **not enforced anywhere** (grep); support diagnostics text (copy) | read-only |

Other keys used but not exposed in Settings UI: `setup_done`, `installed_at`, `device_code`, sync
`fb_project_id`/`fb_api_key` (in `sync_state`), `sync_own_shifts`, `gift_quick_nominals`,
`gift_receipt_note` (per PROJECT_STATUS, no screen yet).
MISSING settings: business profile or type, timezone, date or number format, logo, multiple tax
rates or tax systems, fiscal or OFD, payment-terminal config, printer selection (ESC/POS), scale,
customer display, cash drawer, e-mail/SMS providers, subscription/billing, organization/branch
management, data retention.

---

## 6. Visual / UX weaknesses compared with premium SaaS (Stripe / Shopify / Linear)

Evidence: code references above plus the 1440×900 harness screenshots (`desktop_dashboard.png`,
`desktop_products.png`, `desktop_inventory.png`, `desktop_reports.png`, `desktop_purchasing.png`).

### 6.1 Chrome and navigation
1. **Double header**: a 48-px status bar plus a 56-px page AppBar, plus a 72-px icon-over-text TabBar on
   Inventory, Purchasing and Staff. About 176 px (≈20% of a 900-px viewport) is chrome before content. In
   the screenshots the page title ("Товары", "Склад") renders small and visually weaker than the
   store name.
2. **Rail overflow**: 13 labelled destinations in an 84-px rail scroll at 900 px height
   ("Настройки" is hidden). There are no section groups in the rail (the drawer has them), no collapse
   to icons, and no pinned or favorite modules.
3. No global search or command palette (⌘K), no "recent items", no breadcrumbs, no entity URLs or
   deep links, and no back-stack for wide-screen master-detail (state lives in `_openId`).
4. Profile menu has only "Lock". There is no account, store, or branch switcher, theme toggle, help, or
   shortcuts.
5. Landing logic sends owner/manager to POS, not to the dashboard or onboarding (§1.1, §4.3).

### 6.2 Data-dense screens ("plain admin table" areas)
* Products list, Inventory stock, Receipt documents, Receipt lines, Supplier ledger: hand-rolled
  `Row` + fixed `SizedBox` widths. No column sort by header click (Products sorts only through a chip
  menu), no column chooser or resize, no sticky header on scroll (header is outside the list), no
  inline edit (price or stock), no row hover state (no `MouseRegion`), no right-click context menu
  (`onSecondaryTap`: 0 uses), no keyboard row navigation.
* Bulk selection exists **only in Products**. Inventory, Orders, Suppliers, Notifications (except
  delete-read) and Staff have no multi-select or bulk actions.
* Lists without totals or summary bars in many places (orders list, movements). Movements, audit and
  notifications are hard-capped (500) with no pagination or "load more" and no export
  (movements/audit).
* Two different KPI card styles on adjacent screens (Inventory `StatCard` vs Dashboard/Reports
  `KpiTile`). Different filter controls on Products (dropdown chips) vs Inventory (outlined
  dropdown field + FilterChips). Different tab styles (72-px vs 44-px).
* Master-detail with a large empty "Выберите поставщика" / "Выберите заказ" pane on desktop
  (Purchasing screenshot). There is no default selection, no summary, and no preview in the empty pane.

### 6.3 Charts and analytics presentation
* Charts are basic Container bars (`SimpleBarChart`), `ShareBars`, and a heatmap. There are no line or area charts,
  no axis gridlines or ticks beyond a max label, no comparison overlay (previous period), no zoom or
  brush, and no legends. With 2 data points (week view) the chart is two lonely bars across 1,300 px
  (Reports screenshot).
* KPI tiles have no sparklines and no click-through to filtered lists (`onTap` only on ABC tiles).
* Insights are rule cards with a link to a **module root** (no filtered target).

### 6.4 States and feedback
* Loading: spinner only (`LoadingView`). There are no skeletons or shimmer (0 uses), and no optimistic UI.
* Error: `ErrorView` with retry, but many `AsyncView`s pass no `onRetry`.
* Undo exists only for notification swipe-delete (`SnackBarAction`: 1 place). Destructive actions
  rely on confirm dialogs or reversal documents.
* Toasts: generic floating SnackBar (420 px). There is no toast stack or queue and no progress toasts for long jobs.
* Empty states are well covered (44 files). Disabled-by-permission states use tooltips
  ("no access"), and some screens use full-page lock `EmptyState` duplicates of the router guard.
* Settings mixes instant-apply switches with explicit Save-bar fields in the same card, so it is
  ambiguous which controls are saved.

### 6.5 Visual polish and system
* Brand identity is weak: a letter "D" tile and a gradient hard-coded twice; M3 `fromSeed` produces a
  desaturated lavender primary (charts and buttons look generic Material). There is no custom type scale
  (only defaults + 85 ad-hoc font sizes), radii are not tokenized (2/3/4/6/8/10/12/14/16/20), and there are
  ~16 ad-hoc width breakpoints.
* Dark mode is under-designed: semantic `AppColors` are fixed 700-weight tones that are reused as text
  colors on dark surfaces. There are no dark screenshots in the QA harness.
* Formatting is locale-unaware: `formatDate` is hard-wired to dd.MM.yyyy; decimals are converted to comma with
  `replaceAll('.', ',')` in 32 places, including for the English UI. Money uses its own grouping.
* No images anywhere (`Image.*`: 0 uses): no product photos, logo upload, or avatars (initial letter
  only).
* File I/O UX: CSV import has **no file picker** (paste or type an absolute path). Exports write to
  `Documents/DreamPOS/...` and show a path dialog (no "open folder" or share).
* Sync setup asks end users for **Firebase Project ID and Web API key** (developer-level fields).

### 6.6 Accessibility and ergonomics
* Touch targets: deliberate 44–48 px handling on phones (good). Desktop uses compact density in
  places.
* Hotkeys are powerful in POS but have little discoverability. F2 has two meanings (global "Чеки" vs POS
  search).
* No `Semantics` customization was observed in these modules (not exhaustively verified).

---

## 7. Gaps against the DREAM DEV Universal POS & ERP target (observed in these modules only)

| Target capability | Status in current code |
|---|---|
| Enterprise → branches → warehouses/registers hierarchy | MISSING (single store per DB; `registers` table = name + active only; stock = `products.stockQty`) |
| Branch/warehouse switcher in shell, per-branch reports | MISSING |
| Custom roles, editable permission matrix | MISSING (enum `Role` × enum `Perm`, read-only matrix) |
| Business profiles (clothing variants, IMEI, weighted plus expiry, pharmacy, building materials) | PARTIAL: units `kg/g/l/m/pack` and fractional qty exist; `warranty_claims.serialNumber` exists only in warranty; no variants, IMEI or serial stock, batches or expiry, or unit conversions |
| Finance accounts, multi-currency | MISSING (one currency per store, locked after first sale; payment method strings only) |
| Credit sales / installments | PARTIAL: customer debt ledger with due date, limit, overdue FIFO; no installment schedules |
| Subscriptions / tariffs / limits | MISSING (trial placeholder, not enforced) |
| Super Admin panel | MISSING |
| Hardware (ESC/POS, scales, drawer, display) | MISSING (PDF printing + test print only; scanner = keyboard wedge tips) |
| Notifications multi-channel | MISSING (local in-app only) |
| Deep-linkable web back office | MISSING (no entity routes; Flutter desktop/Android only, D-001) |

Reusable assets for Phase Zero: the SQL report layer and its documented conventions, the ABC, forecast and
insight engines (pure, unit-testable), the `ReportTableCard` export pipeline, the empty, error and permission
state patterns, the notification engine dedupe and auto-resolve pattern, the settings audit + sync trail,
and the setup/join flow structure.
