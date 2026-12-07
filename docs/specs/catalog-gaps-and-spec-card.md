# Spec: spec card printing and «Не заполнено»

Status: done on the 1.x line (branch feature/catalog-print, no version bump). Decision: D-034 (owner, 2026-12-05).

## Goal
- «Распечатать характеристику телефона, красиво оформить»: a showcase card of a product, printed.
- «Чтобы был фильтр, у которых нету себестоимость и так далее, чтобы я знал, и чтобы уведомил»: see which cards
  miss something, and be told about the ones that cost money.

## Spec card (`lib/modules/m04_catalog/domain/spec_card.dart`, `lib/features/catalog/spec_card_pdf.dart`,
`spec_card_dialog.dart`)
- Where: «Печать характеристик» in the product card footer (a labelled button where it fits, an icon with the same
  tooltip otherwise; widths are measured, so uz/ky labels never overflow) and in the catalog's multi-select actions
  (several products → one PDF; on phones in the «Действия» menu).
- Dialog: format A4 (one card per page), A5 (one per page), A6 (four per A4 sheet with cut marks); «Показать оптовую
  цену» when a product has one; the store name from the settings (`store_name`, or a note that it is not set);
  «Листов: N»; «Предпросмотр» (in-app `PdfPreview` with the printing package's print/share) and «Печать»
  (`Printing.layoutPdf`, as the price labels). Default A5 for one product, A6 for several.
- Card (designed at A6 and scaled ×√2 for A5, ×2 for A4, so every format looks the same): accent bar + store name,
  model in large type, memory / RAM / colour as badges (read from the name, D-033, in any UI language; printed in the
  print language), the photo when there is one, «ХАРАКТЕРИСТИКИ» — the description lines «Ключ: значение» as a table
  with hairlines, other lines as text, the price band (one accent colour, Dream Indigo) with the price very large,
  «Оптом: …» on request and «Гарантия N мес.», then the barcode (EAN-13 when valid, else Code 128), «арт. …» and
  «Напечатано dd.mm.yyyy». Print language: the receipt language (`L.receipt`), like the price labels; ʻ ʼ via
  `L.printable`.
- Room: `fitSpecText` keeps the rows that fit (`specCardRoom`: 12 lines, −3 for a photo, −2 for badges, −1 for the
  wholesale line; a long value takes two lines), then up to 4 lines of text; a table still too tall is scaled down to
  fit (never cut, never overflowing the price band).
- Description lines: `parseSpecText` — a key of at most 32 characters / 4 words with a letter, a colon, a value.
  A key without a value (a template line not filled) is skipped; links and times stay text; bullets are dropped. The
  product card shows the description the same way (table + text).
- Product editor: under «Описание» the hint «Строки «Ключ: значение» печатаются таблицей в карточке характеристик.»
  and the chip «Шаблон телефона»: appends «Экран:», «Процессор:», «Основная камера:», «Фронтальная камера:»,
  «Аккумулятор:», «SIM:», «ОС:» (UI language) that are not there yet, after the text, cursor after the first one.

## «Не заполнено» (`ProductGap` in `product_logic.dart`, `ProductsRepo.watchGapCounts`, `products_screen.dart`)
| gap | rule (active products by default) |
|---|---|
| Без себестоимости | `cost_price <= 0` |
| Цена ниже себестоимости | `cost_price > 0 AND price > 0 AND price < cost_price` |
| Без цены | `price <= 0` |
| Без штрихкода | no barcode or blanks |
| Без категории | `category_id IS NULL` |
| Без фото | not in the device's photo index (D-031, the ids are passed in the query) |
- «Без характеристик телефона» is not offered: a phone cannot be told from an accessory cheaply.
- A filter chip «Не заполнено» with a count per gap (the counts follow the search, category, stock, archive and
  favourites filters). Cost gaps are hidden from users without the cost permission. The chip icon turns amber while a
  money gap (cost, below cost, price) exists. While a gap is chosen every row shows «⚠ Без себестоимости · Без фото…»
  (what that card misses). «Сбросить» clears it.
- Link: `/app/catalog/products?missing=<gap>` (`AppRoutes.catalogMissing`) opens the catalog with just that gap.

## Notifications (`lib/modules/m18_notify/application/notification_engine.dart`)
- Kind `catalog_gap`, ref_type `catalog`, ref_id = the gap name; receivers: `catalog.cost.view` (owner, admin,
  manager, storekeeper — not the cashier).
- One notice per money gap: «12 товаров без себестоимости — прибыль в отчётах неточная», «3 товара продаются ниже
  себестоимости», «2 товара без цены»; the tap opens the catalog with that filter.
- Never repeated: dedupe by kind + gap like low stock (unread, or created in the last 24 h); while it stays, its text
  follows the count (no new notice); an older notice of the same gap (a 24 h reminder, another register's copy) is
  removed, so there is one per gap; when the gap is fixed it is removed (soft delete, synced).

## «Магазин телефонов» and «Добавить вариант» (D-035, owner 2026-12-05)
- Store feature `phone_shop` (`SubFeature.phoneShop`, `lib/core/platform/subscription.dart`): in no tariff and not
  in the pilot's «everything» (`SubFeature.all` is the tariff list; `SubFeature.known` = all + store switches is what
  `StoreSubscription.fromFields` keeps). Off unless the platform owner switches it on for the store.
- Console (`platform_subscription.dart`, «Подписка» card): a separate `SwitchListTile` «Магазин телефонов» with a
  one-line hint, key `platform-sub-phone-shop`, writing `features.phone_shop` through `changeSubscription` (action
  `feature`, history «Включено / Выключено: Магазин телефонов»; off writes `phone_shop: false`, the key is never
  removed — `platformFeaturesAfter`, D-040). Not in «Функции», never «По тарифу». No Firestore rules change
  (`features` map ≤ 20). An older console rewrites the document without the key.
- Sticky on the tills (D-040, owner 2026-12-07): a register that read the switch on for a store keeps it on while
  the store's document has no key for it (`keepStoreSwitches`, `lib/core/platform/subscription.dart`, applied to
  every successful read in `SyncService._refreshSubscription`); only an explicit `false` turns it off. A copy of
  another store is never carried over, a read with no document carries nothing, a failed read keeps the cache. The
  IMEI rule (`ImeiRules.phoneShopOn`) reads the cache only when it is the gate's store. At start the app shows the
  status bootstrap read (`SyncService.storedStatus` → `bootSyncStatusProvider`) until the sync engine read its own;
  a failed first read is tried again (1, 2, 5, 10, 30 s), and a sync started meanwhile reads the state first and
  never shows the empty start value.
- Till: `phoneShopProvider` (`m22_data/application/subscription_providers.dart`) =
  `subscriptionProvider.feature(phone_shop)`. With it, every new product that is not a copy starts with the
  «Характеристики телефона» switch on (turned off: for that product only; no remembered choice, D-040); a copy
  follows its source. Without it: no switch / chips for new products, no «Шаблон телефона», no «Добавить
  вариант», no row «⋯» in the catalog. A product whose name was written by the chips opens with its chips anyway.
  The spec card's badges, the price tag's phone lines and the spec card itself stay for every store (they only read
  names). Dev/test builds: as `SubscriptionState.feature` everywhere — a store without a subscription document is off.
- «Добавить вариант» (`addVariantAction`, product card «⋯» key `product-add-variant`; catalog row «⋯»
  `product-row-menu-<id>` → `product-row-variant-<id>`, with «Печать характеристик»): the editor
  (`ProductEditor.variant`) as a copy of the model — title «Новый вариант», a hint, chips on (a hand-typed name is the
  model as a whole, chips empty), barcode / SKU / opening stock empty, price and the rest kept, the focus on the
  memory chip (no keyboard over the chips on a phone). New products must be allowed (`ensureNewDocumentsAllowed`).
  «Похожий товар» still treats 128 GB and 256 GB as different products; an unchanged variant is warned about.
- Phone lookup (stock_phone.dart): «Характеристики» next to «Ценник» (key `lookup-spec-card`) opens the spec card
  dialog through `specCardProvider` (lib/core/widgets/product_hooks.dart, wired in lib/app/app_hooks.dart for anyone
  signed in), so features/stock does not import the catalog.
- One reader of the phone parts for both prints: `phoneSpecParts` (phone_specs_ui.dart); the price tag's
  `labelPhoneSpecs` (1.1.8) keeps the values as written, the spec card prints them in its own language.

## «Привести телефоны к формату» (D-036, owner 2026-12-05)
- Where: the catalog's «Ещё» (`products-phone-names`), only with `phone_shop` and `Perm.editProducts`. Subtitle: an
  example in the UI language («8/256 black → 256 ГБ, ОЗУ 8 ГБ, Чёрный»).
- Parser (pure, `lib/modules/m04_catalog/domain/phone_name_convert.dart`, table test
  `test/modules/m04_catalog/phone_name_convert_test.dart`): `proposePhoneName(name, labels, formats:)` →
  `PhoneNameProposal` (new name, model, specs, doubts) or null (no memory in free form, no model, already a chips name
  in any language — `readPhoneName`). Reads: pairs RAM-then-memory «8/256», «8+256», «8GB/256GB», «12/1TB» (a rejected
  pair such as «12+ 8» of «Note 12+ 8/256» is retried one character on); single sizes «128gb», «256 ГБ», «1TB»; markers
  «RAM / ОЗУ / ROM / ПЗУ» before or after a size (a marker that does not fit the size belongs to the next one); a bare
  number 32–512 after the model followed only by a colour. Colours: chip colours in ru / uz / ky / en with Russian
  endings and every apostrophe of «koʻk» (plus the labels of all four languages, «light blue», «ачык көк»); colours
  without a chip (graphite, midnight, navy…) and phrases of up to three words ending with a colour word («Midnight
  Black», «Natural Titanium») are kept as typed («другой цвет»). Words after the memory: with digits or model words
  (5G, NFC, Dual SIM…) join the model; anything else joins the model with a doubt. The model is the text before the
  memory as typed, separators at its ends dropped, commas made spaces. A proposal must read back as a chips name.
- Doubts (offered unticked, reason under the row): `bareNumber`, `oneSize` (only RAM, or 16 GB alone), `twoSizes`,
  `order` («256/8»), `unknownWord` (named), `accessory` (чехол, кабель, карта, флешка, microsd…), `sameName` (another
  product has the name, archived ones included, or two proposals get one name).
- `planPhoneRenames(briefs, labels, formats:)`: active products only, sorted by the current name.
- Preview (`phone_names_dialog.dart`): a page on phones, a 760 px dialog wider; intro (barcodes, prices and stock do
  not change), group «Распознано: N» (ticked) and «Не уверен: N» with a hint, a tristate checkbox per group, each row
  «было» (muted) → «станет»; «Применить к N». Nothing to convert → a toast.
- Apply (`convertPhoneNamesAction` in bulk_dialogs.dart → `ProductsRepo.renameProducts({id: (from, to)})`): one
  transaction; only the name and `updated_at`; `markDirty` (synced like any edit); audit `product.update` «название:
  было → стало»; a product renamed or deleted since the preview is skipped (the toast says how many). No undo button:
  the audit keeps the old names.

## Camera search in the catalog (D-036)
- `products_screen.dart`: where `cameraScanSupportProvider` is true (phones, tablets, phone browsers) the search row
  has `CameraScanButton(outlined: false)` (key `camera-scan`, title «Найти товар по коду»). A desktop till without a
  camera has no button; Enter in the field (USB scanner) behaves as before.
- A code goes through the same `ProductsRepo.findByCode` (barcode, then SKU, exact, trimmed) and opens the product
  card: the pane beside the list on wide screens (≥ 1000 px), `ProductDetailPage` otherwise — also in selection mode.
- Unknown code: «Товара нет в каталоге» / «Код … не найден ни у одного товара.» with «Создать товар» (the editor with
  the code as its barcode, new products must be allowed) and «Закрыть»; those who cannot edit products get a toast.
- The product card (`ProductDetailView`, every store) now lists «Память», «ОЗУ», «Цвет» first in «Характеристики»
  for a name written by the chips (`phoneSpecParts`). A scan in the catalog never adds anything to a sale.
