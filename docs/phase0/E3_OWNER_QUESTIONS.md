# Э3 — вопросы владельцу (Q1–Q22)

Открытые вопросы этапа Э3 «Каркас и навигация». У каждого вопроса есть вариант по умолчанию, он уже в коде; ответ владельца может его изменить. Отчёт этапа — PROJECT_STATUS.md, этап 9.


## Routes / guards / shell (from plan_routes.md §8)

- **Q1:** after Ctrl+L → PIN on the till PC, should owner/admin/manager land on «Обзор» (strict G8) or return to the
  till they locked from?
- **Q2:** v7 role `manager` → treated as `branch_manager` (start «Обзор»). Confirm.
- **Q3:** visible «нет доступа» changes:
  - G9 toast «Недостаточно прав: {право}» (today silent)
  - tooltip text «Нужно право «…»» instead of «Нет доступа к разделу»
  - SYS‑24 page for direct links
  Allowed in E3, or deferred until approvals/notifications (Э4/Э7)?
- **Q4:** F2 on the till when focus is outside the till content: keep «→ Чеки» (today) or make it always «поиск»
  (CSI «конфликт снимается ПР‑203»)?
- **Q5:** `/platform` (D‑027 in‑app platform console) is not in the SA tree. Keep `/platform` as is until Console
  becomes a separate app (Э14), or move it under `/auth/*`?
- **Q6:** SYS‑13: show only existing keys (recommended), or the full CSI §3.3 table with [НОВОЕ] keys marked?
  «Распечатать памятку» in E3 or later?
- **Q7:** «касса привязана» (G8): in v7 the binding is optional and selling works unbound. Recommended: ignore it until
  Э7. Strict SA would send an unbound cashier to `/app/dashboard` and then via G9 to `/app/catalog/products`.

## File move / module folders (from plan_move.md §7)

These are conflicts between the source docs. Each one has a default that the move map uses (switching means editing
move_map.json and running the dry run again). Please confirm or change.

- **Q8 (folder model):** MM §8.4 and the roadmap (E3) say `lib/modules/mNN_<name>/{domain,data,application}` with UI in
  `lib/features/`. SA §2.6, which MM §8.4 calls "окончательная структура", is organised by layer instead
  (`lib/application/<m>`, `lib/domain/<m>`, `lib/data/queries/<m>`, `lib/sync/`, `lib/platform/`). **Default:**
  MM/roadmap (`lib/modules/mNN_*`). After that, SA §2.6 and §2.7 need a doc fix (XDOC entry).
- **Q9 (permission catalog):** MM §8.4 moves `core/permissions.dart` to M03. SA §2.2/§2.6 keeps the permission
  catalog in core (`core/permissions/`). **Default:** stays in `lib/core/permissions.dart` (catalog). M03 gets
  `PermissionGuard` in Э4. With the MM reading, M01/M17/M22 code that reads permissions would break the M01-level rule.
- **Q10 (pricing):** MM puts `domain/pricing.dart` under M11. SA §2.6 puts it at `lib/domain/pricing/`. **Default:**
  MM (`lib/modules/m11_marketing/domain/pricing.dart`).
- **Q11 (sync):** MM puts `core/sync/*` under M22. SA puts it in `lib/sync/`. **Default:** MM
  (`lib/modules/m22_data/data/`). The exceptions are `sync_tables.dart` and `aggregates.dart`, which move to `lib/core/db/`
  because `core/db/database.dart` imports them and the v7 tables stay in core until Э5.
- **Q12 (platform console D-027):** `lib/core/platform/*` and `lib/features/platform/*` belong to M20 by meaning. MM
  says M20 is a separate app (`lib/console/` or `apps/console`). **Default:** keep them where they are until Э14. This
  leaves 5 core→m22 imports as baseline exceptions. The alternative is `lib/console/` now.
- **Q13 (feature folder renames, SA §2.7):** products→catalog, inventory→stock, warranty→service, auth/setup_*→onboarding
  are done as a separate mechanical commit, and test/ folders keep their old names. The file-level splits
  (price_labels→labels, devices_section→devices, staff users/roles→access, customer debts→credit) are **not** done.
  They would add features→features imports that SA §2.7 forbids. Do them together with the logic splits
  (Э7/Э8/Э11). Confirm, or skip the renames completely in E3.

## Shell: palette SYS-04, key help SYS-13, ПР-211 (from the shell commit)

- **Q14 (palette scope):** the v7 palette has sections the session may open, plus actions that already have handlers:
  open the till, new product, new customer, new promotion, keyboard help and lock. Search by product, customer or
  receipt, and the `#` prefix for document numbers, wait for the entity routes (later stages). The single-key `/`
  binding from CSI §3.3 is **not** bound, because it would compete with typing in fields; only Ctrl+K opens the
  palette. The top-bar «Поиск и команды» trigger is shown on desktop and tablet only; the phone bar has no room.
  Confirm, or tell me what should be in the palette before entity search exists.
- **Q15 (ПР‑211 hidden actions):** I did not change actions that are currently **hidden** instead of disabled with
  a reason. Each one is a visible behaviour change, and some are covered by tests:
  - receipt «Возврат» / «Аннулировать» without `refund` / `voidSale` (`sales_screen_test` checks they are hidden for
    a cashier; CSI wants an approval on the till, POS‑13, which does not exist yet)
  - receipt document «Сторнировать» without `stockOps`
  - the product card «⋯» menu without `editProducts`
  - the time tab add-work-session buttons without `manageStaff`
  - insight cards without the route permission
  - the forecast «Перейти к закупкам» without `purchasing` (this is a navigation link, so hiding it fits the rule)

  Should these become disabled with «Нужно право «…»» in Э4, together with the approvals?
- **Q16 (Q3, partly done):** this commit ships only the tooltip text. Dashboard actions that link to a screen the
  role may not open now say «Нужно право «Отчёты»» (and so on) instead of «Нет доступа к разделу». The links with no
  reason before («Подробнее», «Все чеки», «Открыть» on a closed shift) now get one. Permission logic is unchanged. The
  G9 toast and the SYS‑24 page are not done. Keep the tooltip change or revert it?
- **Q17 (palette recents):** recent entries are stored per device (SharedPreferences `palette_recent`), not per user.
  Entries the current session may not use are skipped when the list is shown. Is per device enough?

## From the E3 reviews (regressions + spec)

- **Q18 (start screen, visible change):** E3 changes the landing screen after login for owner/admin/manager from the
  till (`/pos`, old `homeFor`: anyone who can sell went to the till) to «Обзор» (`/app/dashboard`, strict SA §2.5 G8,
  ПР‑213 «Владелец попадает в обзор»). It also applies after every Ctrl+L relock on the till PC (Q1), and a manager
  sent away from a denied screen now goes to the dashboard instead of `/pos`. Keep it, or keep the till as start
  screen until Э7? (If "keep the till": `startFor` in `lib/app/guards.dart` returns `AppRoutes.pos` for
  owner/admin/manager, and `test/app/router_test.dart` expectations flip.)
- **Q19 (G9 fallback chain):** when a role is sent away from a screen it may not open, E3 tries the role's start screen
  first (`startFor`: cashier → `/pos`, storekeeper → stock, kept from v7 `homeFor`), then the SA §2.5 chain
  (dashboard → stock → products → notifications). Strict SA uses only the chain, so a cashier would land on the first
  screen of the chain they may open instead of the till. Keep the v7 order (current code), or the strict SA chain?
- **Q20 (ПР‑UI‑27 expandable nav groups):** CANON §18 / ПР‑UI‑27 describe expandable navigation groups (`DdNavGroup`,
  rail flyout). Today the sidebar shows flat sections under captions; there is no `DdNavGroup`. It is a visible change
  of the navigation. In E3, or with the route tree of later stages (Э7) when the groups get sub-screens?
- **Q21 (SYS‑05 notification panel):** the bell opens the notifications page (`/app/notifications`). SYS‑05 is a
  panel/popover under the bell. The roadmap lists SYS‑05 in E3 and again in Э7. Panel in E3, or keep the page until
  Э7 (current code)?
- **Q22 (SYS‑13 subtitle «работают в любой раскладке»):** the canvas subtitle claims all keys work in any keyboard
  layout (Russian, Uzbek, English). Shortcuts use logical keys; letters (Ctrl+K, Ctrl+L, Ctrl+N) follow Flutter's
  Latin fallback on Cyrillic layouts, but Ctrl+/ on the Russian layout (where that key types «.») is not verified on
  a real till. The subtitle is not shown until this is checked by hand on the till PC (Windows, RU/UZ layouts).
  Show it after the manual check, or drop it?
