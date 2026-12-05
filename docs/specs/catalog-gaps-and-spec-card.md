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
