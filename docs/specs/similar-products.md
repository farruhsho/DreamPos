# Spec: similar products and phone specs

Status: done on the 1.x line (release 1.1.6). Decision: D-033 (owner, 2026-12-05).

## Goal
- No duplicate products: whoever creates a product sees the existing ones that look like it and can pick one.
- A phone shop enters memory, RAM and colour from ready lists, fast.

## Matching (`lib/modules/m07_purchasing/domain/invoice/product_matcher.dart`)
`ProductMatcher.similar(name, codes, top, minScore, exclude)`:
- every product owning one of the codes (barcode or SKU, each in its scan spellings: UPC-A, EAN-13, GTIN-14) — 1.0;
- every product with the same normalized name — 0.97. Normalization: lower case, Cyrillic → Latin (Uzbek scheme),
  sizes canonical (`1,5 л` = `1.5L`, `500 мл` = `0.5l`, `128 ГБ` = `128gb`, `1 ТБ` = `1024gb`, `8/256GB` = RAM 8 +
  memory 256), colour words in ru/uz/ky/en treated as one word («qora» = «чёрный» = «black»), «светло-»/«light»/
  «ачык» and «тёмно-»/«dark»/«toʻq» make another colour (light blue ≠ blue);
- the fuzzy neighbours scoring at least `minScore` (0.60). A size or colour conflict multiplies the fuzzy score by 0.4,
  so another size, memory, RAM or colour is another product.

Strong match = a code hit or a score ≥ 0.85. `match()` (invoice lines) keeps its behaviour; it gains the gb/tb sizes and
the colour conflict.

## Product editor (`lib/features/catalog/product_editor.dart`, `similar_products.dart`)
New products only (also a copy, an invoice line, an unknown scan):
- After a pause in typing the name, barcode or SKU, the panel «Похожие товары уже есть» / «Похоже, такой товар уже
  есть» lists up to 3 look-alikes (name, codes, price, «в архиве», «тот же код»), each with:
  - «Это он» — the editor closes without creating and returns the existing product's id (the receipt adds it, the
    count counts it, the invoice line links to it);
  - «Это он, привязать штрихкод» — the same, and the barcode typed for the new product goes to the existing one when it
    has none (`ProductsRepo.linkBarcode`);
  - «Это он, вернуть из архива» — the archived product is restored (and gets the barcode the same way).
  If an opening stock was typed, the user confirms that it is dropped.
- On save, strong matches the user has not yet answered open «Похоже, такой товар уже есть»: «Отмена» (keep editing),
  «Это он» per product, «Всё равно создать». Saving right after opening waits for the catalogue index.
- The index (`ProductsRepo.productBriefs`: id, name, sku, barcode, unit, active, price of non-deleted products) is built
  once per editor, off the UI thread above 3 000 products.

## Phone specs (`lib/modules/m04_catalog/domain/phone_specs.dart`, `lib/features/catalog/phone_specs_ui.dart`)
- Switch «Характеристики телефона» under the name: the field becomes «Модель *»; chips: memory 16 GB – 2 TB, RAM
  2–24 GB, 14 colours, plus «Другой цвет». Tapping a selected chip clears it.
- The saved name is «{model}, {memory}, ОЗУ {RAM}, {colour}» in the UI language, shown live under the chips.
- Nothing is remembered on the device (the SharedPreferences key `catalog.phone_specs` is gone, D-040): in a phone
  shop every new product starts with the switch on, also one opened from an invoice line or an unknown barcode (a
  name the chips wrote is read back into model + chips); turned off, it is off for that product only. A copy
  («Дублировать») follows its source instead: chips only when the source's name was written by the chips; another
  memory or colour of a phone is «Добавить вариант».
- Editing or copying opens with the chips only when the name was written by the chips (read back exactly, in any of
  the four UI languages, with memory or RAM); a hand-typed name is never rewritten. Turning the switch off puts the full
  name back into the field.
- No schema change on the 1.x line: the specs live in the name, so the till's search finds them and receipts print
  them.
- Since D-035 the switch (and, since D-040, the start with it on) is shown only in stores where the platform owner
  turned on «Магазин телефонов» (`phone_shop`); a name written by the chips opens with its chips in any store
  (`docs/specs/catalog-gaps-and-spec-card.md`). The editor listens to the flag: when it arrives after the editor
  opened, a new product that is not a copy turns the switch on unless the user already touched it.

## Import (`lib/features/catalog/import_export.dart`)
New rows that strongly match an existing product get «Похож на «…»» and the badge «Похожих: N» (OP-M04-14: only a
warning). Checked off the UI thread for big files.

## Not covered
- Two tills creating the same product offline still produce two products (sync keeps both).
- No merge of existing duplicates (archive one, move stock).
