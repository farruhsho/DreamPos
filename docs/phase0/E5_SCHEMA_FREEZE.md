# E5_SCHEMA_FREEZE — заморозка схемы v8 («Ворота Э5»)

_Дата: 2026‑12‑01. Этап: DEVELOPMENT_ROADMAP §7 «Э5. Схема v8, файл на организацию, локальная миграция v7 → v8»._
_Дополнение 2026‑12‑06: перенос учёта IMEI из 1.x — Р‑41…Р‑43, шаг 10а (§4), `serial_unit_events` (§2.4), I‑M15 (§6)._

Этот документ закрывает ворота Э5 (DEVELOPMENT_ROADMAP §3.2, строки «Э5»): фиксирует **точный** состав схемы v8,
судьбу каждой таблицы v7, полный упорядоченный список шагов миграции, SQL‑функции и инварианты. Источник имён и
колонок по‑прежнему DATABASE_SCHEMA.md (далее **DB**); здесь — только решения «что именно строит Э5» и разбор
противоречий между документами. Всё, что не перечислено здесь, в Э5 **не** создаётся (добавляется позже аддитивными
миграциями v9+, поезд 2.x, DEVELOPMENT_ROADMAP §4.1).

Обозначения: **Н** — новая таблица; **И** — изменяется `ALTER TABLE ADD COLUMN` + `UPDATE` (DB §1.12 п. 2b);
**П** — пересборка (drift `TableMigration`, 12 шагов SQLite) с переносом данных до удаления колонок, в той же
транзакции; **С** — сохраняется без изменения структуры; **Л** — локальная (не синхронизируется);
**Гр.** — группа реализации из плана Э5 (после ревизии ворот — 15 групп в порядке выполнения: G1a заморозка v7
без изменения схемы; G1b каркас миграции и арендаторы; G2a доступ; G2b аудит, конфликты, подписка; G3 каталог;
G4 склад; G5 закупки и инвентаризация; G6 деньги и смены; G7a продажи и возвраты; G7b сертификаты, отложенные чеки,
сервис, уведомления; G8 клиенты, кредит, лояльность, персонал; G9a синхронизация и проверки v8; G9b агрегатные шаги
лидера и X/Z из журнала денег; G9c GL, закрытие периодов, доменные события; G10 экраны, реестр организаций, демо,
выпуск).

**Правило пересборки (ревизия ворот).** Каждая таблица пересобирается **один раз** за этап, в своей окончательной
форме v8 (классы drift описывают только окончательную форму, промежуточную форму позже воспроизвести нельзя). Если
колонки таблицы читает несколько групп, ранние группы только добавляют колонки (`ADD COLUMN`) и переключают
читателей, а старые колонки до пересборки пишутся как зеркало (`products`: G3 добавляет колонки и зеркально пишет
`price`/`sku`/`barcode`/`wholesale_price`/`supplier_id`, G4 пересобирает таблицу один раз и удаляет все восемь
колонок). Каждая пересборка и каждый снимок M0 проверяют наличие старой колонки (`PRAGMA table_info`) и пропускаются,
если таблица уже в форме v8 (повторный запуск уровня, §4).

---

## 1. Принципы заморозки

1. **Состав v8 = DB ч.1 §3 + DB ч.2 §5 (кроме облачных коллекций §6) + принятые таблицы DB Прил. Б.1.**
   Основание: DEVELOPMENT_ROADMAP §7 Э5 «Объём» («Таблицы DB ч.1 и ч.2 после заморозки Э1») и ворота §3.2 Э5
   (CMP‑10 «сущности Прил. Б», CMP‑11). Прил. Б.3 подтверждает, что ни один оставшийся блок «⚠ Нет в схеме» не вводит
   P0‑таблицу проведения; эти блоки ненормативны и в v8 не входят.
2. **Таблица создаётся целиком, даже если её писатель появится позже** (Э7–Э16): структура заморожена, данные пишут
   сервисы своих этапов. Касса в Э5 работает как в 1.x: один филиал, один склад, те же экраны (DEVELOPMENT_ROADMAP
   §4.1, поезд 2.0); новые экраны Э5 — только ONB‑10, блок «Кредит» CRM‑07/02, SYS‑46, SET‑45 (+ баннеры SYS‑32).
3. **Не создаются:** облачные коллекции DB §6 (в т. ч. `pairing_codes`, `pairing_throttle`, `billing_*`,
   `receipt_lookup`, `stock_snapshots`, `support_sessions`) — Э6/Э14; `budgets`, `budget_lines` — не приняты до
   [РЕШЕНИЕ ВЛАДЕЛЬЦА] FIN §10.1 (Прил. Б.1, последняя строка «бюджет»); ненормативные блоки Прил. Б.3
   (`document_attachments`, `pos_layouts`, `print_jobs`, `hardware_devices`, `saved_reports`, `customer_consents` …).
4. **Колонки** — по DB; для таблиц Прил. Б.1, у которых DB пишет «полный состав колонок доводится при сборке по
   документу‑источнику без изменения имени, класса и раздела», — колонки из строки Б.1 + документ‑источник, указанный
   в той строке; добавление колонок к ним после Э5 — только аддитивно (v9+).
5. **Схема в коде:** определения drift остаются в ядре (`lib/core/db/tables/<раздел>.dart`, по разделам DB), как в
   v7 (E3_OWNER_QUESTIONS Q11: «v7 tables stay in core until Э5» — перенос в модули не делается, иначе
   `core/db/database.dart` импортировал бы модули, что запрещают правила зависимостей). Владельцы таблиц для теста
   владения — MM §3.1 (`test/architecture/architecture_rules.json`).

---

## 2. Таблицы v8

Колонки наборов **S** (DB §1.2: `id`, `created_at`, `updated_at`, `deleted_at`), **H** (§1.7: `number`,
`device_code`, `branch_id`, `doc_date`, `business_date`, `status`, `posted_at/by`, `currency_code`, `rate_e9` …),
**E** (§1.9: `doc_type`, `doc_id`, `line_no`/`line_ref`, `effect_date`, `business_date`) в столбце «ключевые колонки»
не повторяются.

### 2.1 Платформа и арендаторы (DB ч.1 §3.1; M01, M02)

| Таблица | Назначение | Ключевые колонки | Модуль | DB § | Судьба | Гр. |
|---|---|---|---|---|---|---|
| `organizations` | организация (арендатор) в файле | `name`, `country_code`, `base_currency_code`, `business_profile`, `default_locale`, `timezone`, `environment`, `is_demo`, `primary_owner_user_id`, `pin_key_epoch` | M01 | 3.1.1 | Н | G1b |
| `legal_entities` | юрлица / ИП | `name`, `tin`, `vat_payer`, `tax_regime` (перечень с LEG‑10 (а)), `turnover_tax_percent`, `sales_tax_*_percent`, `tax_period`, `tax_regime_confirmed_at` | M01 | 3.1.2 | Н | G1b |
| `branches` | филиалы | `code`, `kind`, `name`, `receipt_name`, `legal_entity_id`, `timezone`, `default_warehouse_id` (мягкая) | M01 | 3.1.3 | Н | G1b |
| `warehouses` | склады | `code`, `type` (`sales_floor`,`transit`…), `branch_id` (NULL у транзита), `is_sellable` | M01/M06 | 3.1.4 | Н | G1b |
| `registers` | кассы | + `branch_id`, `code`, `warehouse_id`, `price_list_id`, `cash_account_id`, `fiscal_mode`, `inactive_reason` | M01/M08 | 3.1.5 | И | G1b |
| `devices` | установки приложения | `code`, `name`, `kind`, `platform`, `register_id`, `branch_id`, `status`, `schema_version`, `bound_at`, `revoke_reason`, `wipe_on_revoke` | M01/M22 | 3.1.6 | Н | G1b |
| `settings` | настройки организации | `key`, `value` (локальные ключи уходят в `device_settings`, реквизиты — в колонки) | M01 | 3.1.7 | С (данные: М2) | G1b, G6 |
| `branch_settings` | переопределения филиала | `id = naturalId('bset', branch_id, key)`, `branch_id`, `key`, `value` | M01 | 3.1.7 | Н | G1b |
| `device_settings` | настройки устройства | `key` PK, `value`, `updated_at` | M01 | 3.1.7 | Н, Л | G1b |

### 2.2 Пользователи, роли, права, согласования, аудит (DB ч.1 §3.2, ч.2 §5.10.1; M03, M16, M22)

| Таблица | Назначение | Ключевые колонки | Модуль | DB § | Судьба | Гр. |
|---|---|---|---|---|---|---|
| `users` | сотрудники | − `role`, `pin_hash`, `pin_salt`, `failed_pin_attempts`, `locked_until`, `max_discount_percent`; + `email`, `cloud_uid`, `inactive_reason`, `invite_status`, `home_branch_id`, `pin_min_length` | M03 | 3.2.1 | П | G2a |
| `roles` | шаблоны, legacy и свои роли | `template_code`, `name`, `name_key`, `is_template`, `is_legacy`, `based_on_template`, `pin_min_length` | M03 | 3.2.2 | Н | G2a |
| `role_permissions` | права роли и лимиты | `role_id`, `permission_key`, `params_json` | M03 | 3.2.3 | Н | G2a |
| `user_roles` | роль × филиал | `user_id`, `role_id`, `branch_id` (NULL = все), `valid_from/to`, `granted_by`, `revoked_at/by`, `note` | M03 | 3.2.4 | Н | G2a |
| `user_pin_credentials` | ПИН привилегированных | `user_id`, `branch_id`, `pin_hash`, `pin_salt`, `pin_algo`, `pin_iterations`, `pin_key_epoch`, `must_change`, `pin_set_at`, `failed_attempts`, `locked_until`, `lock_level`, `approve_failed_attempts`, `approve_locked_until` | M03 | 3.2.5 | Н | G2a |
| `staff_pin_credentials` | ПИН рядовых | те же, кроме `approve_*`; `id = naturalId('spin', …)` | M03 | 3.2.5 | Н | G2a |
| `user_permission_overrides` | персональные `limit`/`deny` | `user_id`, `permission_key`, `branch_id`, `effect`, `params_json`, `set_by` | M03 | 3.2.6 | Н | G2a |
| `approval_requests` | согласования | `kind`, `permission_key`, `requested_by`, `approver_id`, `status` (С‑15), `doc_type/doc_id`, `params_json`, `expires_at`, `decided_at` | M03 | 3.2.7 | Н | G2a |
| `approval_consumptions` | погашение гранта | `approval_request_id`, `doc_type`, `doc_id` (журнал, только добавление) | M03 | 3.2.7 | Н | G2a |
| `approval_decisions` | удалённые решения | `approval_request_id`, `decided_by`, `decision`, `decided_at` | M03 | 3.2.7 | Н | G2a |
| `access_requests` | запрос доступа (Прил. Б.1) | `requested_by`, `kind`, `permission_key`, `branch_id`, `device_id`, `status` | M03 | Б.1 | Н | G2a |
| `work_sessions` | приход/уход | + `branch_id`, `register_id`, `source`, `edited_by` | M16 | 3.2.8, 5.7.7 | И | G2a |
| `audit_log` | журнал действий, синхронизируемый, цепочка хэшей | `id` UUID, `at` (сек.), `device_id`, `branch_id`, `user_id`, `actor_type`, `on_behalf_of`, `approved_by`, `approval_request_id`, `action`, `severity`, `entity`, `entity_id`, `reason`, `amount_base`, `data_json`, `legacy_seq`, `chain_seq`, `prev_hash`, `hash`, `app_version` | M22 | 5.10.1 | П (INTEGER `seq` → UUID) | G2b |

### 2.3 Каталог (DB ч.1 §3.3; M04, M05)

| Таблица | Назначение | Ключевые колонки | Модуль | DB § | Судьба | Гр. |
|---|---|---|---|---|---|---|
| `categories` | дерево категорий | + FK `parent_id → categories`, `is_active`, `non_returnable` | M04 | 3.3.1 | П | G3 |
| `brands` | бренды | `name`, `name_key` | M04 | 3.3.2 | Н | G3 |
| `units` | единицы | `id` = код, `name`, `kind`, `is_fractional`, `decimals`, `is_system` | M04 | 3.3.3 | Н | G3 |
| `products` | модель товара | − `sku`, `barcode`, `price`, `cost_price`, `wholesale_price`, `stock_qty`, `min_stock`, `supplier_id`; + `brand_id`, `type`, `vat_mode`, `tracking`, `marking`, `is_weighted`, `age_restricted`; FK `unit → units`; `track_stock` **сохраняется** (РВ‑18) | M04 | 3.3.4 | И (G3: новые колонки, зеркальная запись старых) → П (G4: одна пересборка, удаление всех 8 колонок) | G3, G4 |
| `product_variants` | SKU | `id` (= `products.id` для варианта по умолчанию), `product_id`, `sku`, `combo_key`, `is_default`, `min_stock`, `last_cost`, `last_receipt_at`, `plu_code` | M04 | 3.3.5 | Н | G3 |
| `attributes`, `attribute_values`, `attribute_value_sets` | характеристики | по DB | M04 | 3.3.6 | Н (пустые) | G3 |
| `product_axes`, `variant_attribute_values`, `product_attribute_values` | оси матрицы | по DB | M04 | 3.3.7 | Н (пустые) | G3 |
| `unit_conversions` | упаковки | `product_id`/`variant_id`, `unit_id`, `factor` | M04 | 3.3.8 | Н (пустая) | G3 |
| `barcodes` | штрихкоды | `variant_id`, `code`, `symbology`, `kind`, `qty_factor`, `is_primary`, `source` | M05 | 3.3.9 | Н | G3 |
| `price_lists` | прайс‑листы | `code`, `is_default`, `is_active`, `currency_code` | M04 | 3.3.10 | Н | G3 |
| `price_list_items` | регистр цен (только добавление) | `price_list_id`, `variant_id`, `product_id`, `unit_id`, `min_qty`, `price`, `valid_from` + E | M04 | 3.3.11 | Н | G3 |
| `price_list_current` | кэш текущих цен | `price_list_id`, `variant_id`, `price`, `valid_from` | M04 | 3.3.12 | Н, Л | G3 |
| `price_revaluations`, `price_revaluation_items` | переоценка | H + строки | M04 | 3.3.13 | Н (пустые) | G3 |
| `kit_components` | состав комплекта | `kit_variant_id`, `component_variant_id`, `qty` | M04 | 3.3.14 | Н (пустая) | G3 |
| `label_templates` | шаблоны этикеток | `preset`, `width_mm`, `height_mm`, `layout_json` | M05 | 3.3.15 | Н | G3 |
| `catalog_fts` | FTS5 по каталогу | виртуальная; при отсутствии FTS5 — не создаётся, поиск LIKE | M04 | 3.3.16, 7.2 | Н, Л | G3 |

### 2.4 Склад (DB ч.1 §3.4; M06, M15)

| Таблица | Назначение | Ключевые колонки | Модуль | DB § | Судьба | Гр. |
|---|---|---|---|---|---|---|
| `stock_movements` | журнал движений | − `ref_type`, `ref_id`; + E, `warehouse_id`, `branch_id`, `variant_id`, `batch_id`, `serial_unit_id`, `cost_amount`, `cost_estimated`, `reason_code`; `type` + `sale_void`, `return_void`, `warranty_in` | M06 | 3.4.1 | П | G4 |
| `stock_balances` | кэш остатков | PK (`warehouse_id`,`variant_id`,`batch_key`), `qty_on_hand`, `qty_reserved`, `value`, `avg_cost`, `last_receipt_cost` | M06 | 3.4.2 | Н, Л | G4 |
| `stock_balance_snapshots` | снимки чужих складов | по DB | M06 | 3.4.3 | Н, Л (пустая) | G4 |
| `stock_norms` | нормы запаса | `warehouse_id`, `variant_id`, `min_qty`, `max_qty` | M06 | 3.4.4 | Н (пустая; `min_stock` → `product_variants.min_stock`) | G4 |
| `batches` | партии | `naturalId('batch', …)`, `variant_id`, `batch_no`, `expires_on` | M06 | 3.4.5 | Н (пустая) | G4 |
| `serial_units` | серийные единицы | `serial_no`, `status` (кэш), `warehouse_id`, `serial_no_prev` | M06 | 3.4.6 | Н (пустая; в файле 1.x с учётом IMEI — строки `imei_units`, шаг 10а, Р‑41) | G4, G7a (импорт) |
| `serial_unit_events` | журнал событий IMEI товара с `tracking = none` (Р‑42) | `serial_unit_id`, `kind`, `qty` (±1), `warehouse_id`, `doc_type`, `doc_id`, `doc_line_id`, `sort_order`, `movement_id`, `effect_at`, `user_id`, `device_code` | M06 | 3.4.6а | Н (пустая; в файле 1.x с учётом IMEI — строки `imei_events`, шаг 10а) | G7a |
| `marking_codes`, `marking_code_events` | DataMatrix | по DB | M05/M25 | 3.4.7 | Н (пустые) | G4 |
| `document_line_units` | единицы в строках документов | `doc_type`, `doc_id`, `line_ref`, `serial_unit_id`/`marking_code_id`, `recv_state` | M06 | 3.4.8 | Н (пустая) | G4 |
| `stock_reservations` | резервы | по DB | M06 | 3.4.9 | Н (пустая) | G4 |
| `stock_transfers`, `stock_transfer_items` | перемещения | H + строки (`loss_resolution`, `liable_user_id`) | M06 | 3.4.10 | Н (пустые) | G4 |
| `document_steps` | шаги многошаговых документов (Прил. Б.1) | `naturalId('doc_step', doc_type, doc_id, step_id)`, только вставка | M06 | Б.1 | Н (пустая) | G4 |
| `inventory_counts` | инвентаризация | + H, `scope`, `is_blind`, `started_at`, `kind`, `corrects_count_id`, `corrects_item_id`, `liable_amount` | M06 | 3.4.11 | И | G5 |
| `inventory_count_items` | строки | + `line_no`, `variant_id`, `diff_qty`, `book_qty_at_count`, `diff_amount`, `posted_counted_qty`, `recount_*` | M06 | 3.4.11 | И | G5 |
| `inventory_count_entries` | журнал подсчётов | `item_id`, `qty`, `book_qty_at_entry`, `counted_by` (только добавление) | M06 | 3.4.11 | Н | G5 |
| `inventory_count_zones` | зоны подсчёта (Прил. Б.1) | по INVENTORY §8.4 | M06 | Б.1 | Н (пустая) | G5 |
| `write_offs`, `write_off_items` | списания | H + строки, `reason_code` | M06 | 3.4.12 | Н | G5 |
| `cost_adjustments`, `cost_adjustment_items` | корректировки себестоимости | H + строки; документ «Начальная стоимость запасов» (`migration_opening`) | M15 | 3.4.13 | Н | G4 |

### 2.5 Закупки и поставщики (DB ч.1 §3.5; M07)

| Таблица | Назначение | Ключевые колонки | Модуль | DB § | Судьба | Гр. |
|---|---|---|---|---|---|---|
| `suppliers` | поставщики | + `name_key`, `currency_code`, `is_active`, `balance_base` | M07 | 3.5.1 | И | G5 |
| `product_suppliers` | ассортимент поставщика | `product_id`, `variant_id`, `supplier_id`, `pack_factor`, `is_default`, `last_price` | M07 | 3.5.2 | Н | G3 (засев), G5 (писатель) |
| `purchase_orders`, `purchase_order_items` | заказы | + H‑колонки, `source`; строки + `line_no`, `variant_id`, `unit_factor`, `total` | M07 | 3.5.3–3.5.4 | И | G5 |
| `goods_receipts` | приходы | + H, `currency_code`, `rate_e9`, `total_base`, `vat_total`, `input_vat_mode`, `receipt_kind`, `offset_gl_account_id` | M07 | 3.5.5 | П | G5 |
| `goods_receipt_items` | строки прихода | + `line_no`, `lines_rev`, `variant_id`, `unit_factor`, `unit_cost_doc`, `vat_*`, `total`, `total_base`, `vat_base`, `landed_cost_base`; FK `order_item_id` | M07 | 3.5.6 | П | G5 |
| `goods_receipt_costs` | доп. расходы прихода (Прил. Б.1) | по INVENTORY §2.7 | M07 | Б.1 | Н (пустая) | G5 |
| `supplier_returns`, `supplier_return_items` | возвраты поставщику | H + строки | M07 | 3.5.7 | Н (пустые) | G5 |
| `supplier_ledger` | взаиморасчёты | − `ref_type/ref_id` → E (`doc_type`,`doc_id`), `currency_code`, `rate_e9`, `amount_base` | M07 | 3.5.8 | П | G5 |
| `supplier_payments` | оплаты поставщикам | + `status`, `branch_id`, H‑даты, `currency_code`, `rate_e9`, `amount_base`, `number` | M07 | 3.5.9 | И | G5 |
| `supplier_adjustments` | корректировки | H | M07 | 3.5.10 | Н (пустая) | G5 |

### 2.6 Продажи и касса (DB ч.2 §5.1; M08, M09, M24, M25)

| Таблица | Назначение | Ключевые колонки | Модуль | DB § | Судьба | Гр. |
|---|---|---|---|---|---|---|
| `sales` | чек | `cashier_id` NN, H, `register_id`, `warehouse_id`, `status` (`posted`/`voided`), `return_state`, `voided_at`, `void_shift_id`, `refunded_total`, разбивка скидок | M08 | 5.1.1 | П | G7a |
| `sale_items` | позиции | + `line_no`, `variant_id`, `base_qty`, `list_price`, `vat_amount`, `cost_total`, `returned_qty` | M08 | 5.1.2 | И | G7a |
| `sale_payments` | оплаты | + `line_no`, `payment_method_id`, `account_id`, `amount_base`, `rate_e9`, `fee_amount` | M08/M13 | 5.1.3 | И | G7a |
| `returns`, `return_items` | возврат | `return_type`, `disposition`, `bonus_clawback`, `bonus_clawback_unrecovered`, `rounding`, `legal_entity_id` | M09 | 5.1.4–5.1.5 | П | G7a |
| `return_refunds` | возвраты денег по способам | `return_id`, `line_no`, `method`, `payment_method_id`, `account_id`, `amount_base`, `written_off` | M09/M13 | 5.1.6 | Н | G7a |
| `exchanges` | обмен | по DB | M09 | 5.1.7 | Н (пустая) | G7a |
| `parked_carts` | отложенные чеки | `cart_id`, `register_id`, `branch_id`, `device_id`, `source`, `owner_user_id`, `status`, `number`, `payload_json`, `deleted_by`, `deleted_reason` | M08 | 5.1.8 | Н (заполняется шагом 25) | G7b |
| `customer_orders`, `customer_order_items`, `customer_order_payments` | заказы клиентов | по DB | M24 | 5.1.9–5.1.11 | Н (пустые) | G7a |
| `fiscal_receipts` | очередь фискализации | по DB | M25 | 5.1.12 | Н (пустая) | G7a |

### 2.7 Смены и деньги (DB ч.2 §5.2, §5.5; M13, M14)

| Таблица | Назначение | Ключевые колонки | Модуль | DB § | Судьба | Гр. |
|---|---|---|---|---|---|---|
| `shifts` | смена кассы | `register_id`, `branch_id`, `cash_account_id`, H, `opening_expected`, `opening_difference`, `cash_difference`, `discrepancy_status`, `discrepancy_approval_status`, `discrepancy_approval_id`, `fiscal_z_status` | M14 | 5.2.1 | П | G6 |
| `shift_cash_counts` | пересчёт по валютам | `shift_id`, `line_no`, `currency_code`, `counted`, `denominations_json` | M14 | 5.2.2 | Н (пустая) | G6 |
| `cash_movements` | внесения/выплаты/расходы/инкассации | + H (`number` — счётчик `cash_op`), `account_id`, `counter_account_id`, `gl_account_id`, `currency_code` | M14 | 5.2.3 | И | G6 |
| `shift_handovers` | передача смены (Прил. Б.1) | `shift_id`, `from_user_id`, `to_user_id`, `expected_cash`, `counted_cash`, `difference`, `denominations_json` | M14 | Б.1 | Н (пустая) | G6 |
| `shift_shortage_assignments` | недостача на сотрудника (Прил. Б.1) | `shift_id`, `user_id`, `amount`, `source`, `source_line_no`, `seq` | M14 | Б.1 | Н (пустая) | G6 |
| `currencies` | валюты | `id = UUIDv5('currency:{code}')`, `code`, `symbol`, `decimals`, `symbol_before`, `is_base`, `cash_rounding_step`, `banknotes_json`, `is_active` | M13 | 5.5.1 | Н | G6 |
| `exchange_rates` | курсы | по DB | M13 | 5.5.2 | Н (пустая) | G6 |
| `finance_accounts` | денежные счета | `kind` (`cash_register`,`cash_safe`,`acquiring_clearing`,`bank`…), `register_id`, `branch_id`, `currency_code`, `is_primary`, `balance` (кэш) | M13 | 5.5.3 | Н | G6 |
| `payment_methods`, `payment_method_accounts` | способы оплаты и их счета | `code`, `kind`, `refund_fee_policy`; связь способ × филиал → счёт | M13 | 5.5.4–5.5.5 | Н | G6 |
| `money_movements` | журнал движения денег | E, `account_id`, `branch_id`, `kind`, `amount`, `currency_code`, `rate_e9`, `amount_base`, `cf_article`, `gl_account_id`, `counterparty_type/id`, `shift_id`, `register_id`, `user_id` | M13 | 5.5.6 | Н | G6 |
| `cash_transfers` | переводы, инкассация, эквайринг | H, `from_account_id`, `to_account_id`, `amount_from`, `amount_to`, `amount_received` | M13 | 5.5.7 | Н | G6 (таблица), G9b (шаг 21) |
| `account_adjustments`, `expenses`, `incomes`, `recurring_expense_templates` | документы финансов | по DB | M13 | 5.5.8–5.5.12 | Н (пустые) | G6 |
| `fx_revaluations`, `fx_revaluation_lines` | валютная переоценка (Прил. Б.1) | `period`, `close_no`, `rate_date` | M13 | Б.1 | Н (пустые) | G9c |
| `payment_transactions` | эквайринг/QR (Прил. Б.1) | `doc_type/doc_id`, `provider`, `method`, `amount_base`, `status` | M13/M21 | Б.1 | Н (пустая) | G9c |

### 2.8 Клиенты, лояльность, сертификаты, кредит (DB ч.2 §5.3, §5.4; M10, M11, M12)

| Таблица | Назначение | Ключевые колонки | Модуль | DB § | Судьба | Гр. |
|---|---|---|---|---|---|---|
| `customers` | клиенты | + `phone_digits`, `credit_mode` (`none`,`limited`,`unlimited`), `advance_balance`, `installment_balance`, `tier_id`; `total_spent`/`visits`/`last_visit_at` — кэши журнала `turnover` | M10 | 5.3.1 | И | G8 |
| `customer_groups`, `customer_group_members` | группы | по DB | M10 | 5.3.2–5.3.3 | Н (пустые) | G8 |
| `customer_ledger` | журнал клиента | + `account` (`debt`,`bonus`,`advance`,`installment`,`turnover`), E (`doc_type`,`doc_id`), `branch_id`; `ref_type/ref_id` — только чтение истории | M10/M12 | 5.3.4 | И (колонки и переименование видов — G7a, оборот `turnover` — G8) | G7a, G8 |
| `customer_payments`, `customer_adjustments` | документы погашений и корректировок | H, `purpose`, `method`; `kind` (`adjust`,`opening`,`reclass`) | M12/M10 | 5.3.5–5.3.6 | Н | G8 |
| `customer_merges` | слияние карточек (Прил. Б.1) | `winner_id`, `loser_id`, `details_json` | M10 | Б.1 | Н (пустая) | G8 |
| `loyalty_programs`, `loyalty_tiers` | программа лояльности | `earn_percent`, `max_redeem_percent`, `earn_base`, `expiry_days` | M11 | 5.3.7–5.3.9 | Н | G8 |
| `promotions` | акции | + `value_kind` | M11 | 5.3.10 | И | G8 |
| `promotion_targets`, `promo_codes`, `promo_code_redemptions` | цели, промокоды, применения | по DB | M11 | 5.3.11–5.3.13 | Н | G8 |
| `marketing_campaigns` | рассылки (Прил. Б.1) | `name`, `kind`, `customer_group_id` | M11/M18 | Б.1 | Н (пустая) | G8 |
| `gift_cards` | сертификаты | + `status` `expired`; `balance` — кэш журнала | M11 | 5.3.14 | И | G7b |
| `gift_card_ledger` | журнал сертификата | E, `gift_card_id`, `kind` (`issue`,`opening`,`redeem`,`void.*`,`adjust`,`expire`,`reactivate`…), `amount` | M11 | 5.3.15 | Н | G7b |
| `gift_card_sales`, `gift_card_sale_payments` | продажа сертификата | `status` `completed` → `posted`; оплаты + `account_id`, `payment_method_id` | M11 | 5.3.16–5.3.17 | И | G7b |
| `gift_card_adjustments` | бесплатный выпуск, корректировка, реактивация (Прил. Б.1, CMP‑12, хвост №9) | H (`gift_adj`), `gift_card_id`, `kind` (`free_issue`,`adjust`,`reactivate`), `amount`, `reason`; ключ эффекта `line_no = 1` | M11 | Б.1 | Н (пустая) | G7b |
| `installment_terms`, `installment_plans`, `installment_schedule`, `installment_payments`, `installment_allocations` | рассрочка | по DB | M12 | 5.4.1–5.4.5 | Н (пустые) | G8 |

### 2.9 Управленческий учёт (DB ч.2 §5.6; M15)

| Таблица | Назначение | Ключевые колонки | Модуль | DB § | Судьба | Гр. |
|---|---|---|---|---|---|---|
| `gl_accounts` | план счетов | `id = UUIDv5('gl_account:{code}')`, `code`, `name`, `class`, `parent_code`, `allow_manual`, `cf_article`, `is_system` | M15 | 5.6.1 | Н (засев шаг 2) | G6 |
| `gl_entries` | книга GL (производная) | `doc_type`, `doc_id`, `line_no`, `account_code`, `debit`, `credit`, `business_date`, `rule_code`, `is_late` | M15 | 5.6.2 | Н, Л | G9c |
| `gl_journals`, `gl_journal_lines` | ручные и служебные журналы | `kind` (`manual`,`migration_opening`,`claim_writeoff`…) | M15 | 5.6.3 | Н | G9c |
| `period_locks` | закрытие периода | `through_date`, `close_no`, `gl_checksums_json`, `gl_rules_version`, `cutoffs_json` | M15 | 5.6.4 | Н (пустая) | G9c |

### 2.10 Персонал (DB ч.2 §5.7; M16)

| Таблица | Назначение | Модуль | DB § | Судьба | Гр. |
|---|---|---|---|---|---|
| `employee_pay_terms` | условия оплаты (засев шаг 16) | M16 | 5.7.1 | Н | G8 |
| `commission_rules` | правила мотивации (засев шаг 16) | M16 | 5.7.2 | Н | G8 |
| `employee_ledger` | взаиморасчёты с сотрудником (`kind` вкл. `repayment`, хвост №10) | M16 | 5.7.3 | Н (пустая) | G8 |
| `payroll_runs`, `payroll_items` | расчёт зарплаты | M16 | 5.7.4 | Н (пустые) | G8 |
| `employee_payouts`, `employee_payout_lines` | выплаты (Прил. Б.1) | M16 | 5.7.5 | Н (пустые) | G8 |
| `work_schedules`, `timesheets`, `timesheet_lines` | графики, табель | M16 | 5.7.6, 5.7.8 | Н (пустые) | G8 |

### 2.11 Сервис, уведомления (DB ч.2 §5.8, §5.9; M18, M23)

| Таблица | Назначение | Модуль | DB § | Судьба | Гр. |
|---|---|---|---|---|---|
| `warranty_claims` | гарантийные заявки: + `branch_id`, `doc_date`, `variant_id`, `sale_id` | M23 | 5.8.1 | И | G7b |
| `repair_orders`, `repair_order_items` | ремонт | M23 | 5.8.2 | Н (пустые) | G7b |
| `notifications` | уведомления: + `event_key`, `severity` | M18 | 5.9.1 | И, Л | G7b |
| `notification_rules` | правила (засев §5.9.2 вкл. `register_offline`) | M18 | 5.9.2 | Н | G7b |
| `notification_channels`, `notification_subscriptions`, `outbound_messages` | каналы, подписки, очередь | M18 | 5.9.3–5.9.5 | Н (пустые) | G7b |

### 2.12 Служебные данные, подписка, интеграции (DB ч.2 §5.10, §5.11, §7.5, Прил. Б.1; M19, M22, M25)

| Таблица | Назначение | Модуль | DB § | Судьба | Гр. |
|---|---|---|---|---|---|
| `sync_outbox` | очередь: + `partition_id` | M22 | 5.10.2 | И, Л | G9a |
| `sync_flags` | флаг применения (+ `purging_partition`) | M22 | 5.10.3 | С/И, Л | G2b |
| `sync_state` | ключи: `org_id`, `legacy_store_id`, `legacy_pull_cursor`, `v8_epoch`, `migration_v8_state`, `schema_v8_level` | M22 | 5.10.4 | С (новые ключи), Л | G1b, G9a |
| `sync_cursors` | курсоры разделов | M22 | 5.10.5 | Н, Л | G9a |
| `sync_row_versions` | версии строк: + `first_seq` | M22 | 5.10.6 | И, Л | G9a |
| `sync_conflicts` | конфликты: INTEGER → TEXT id `UUIDv5('conflict_legacy:{device_id}:{id}')`, синхронизируется | M22 | 5.10.7 | П | G2b |
| `counters` | нумерация (новые: `cash_op`, `cust_pay`, `cust_adj`, `parked`, `gift_adj` …) | M01 | 5.10.8 | С, Л | G6–G9a |
| `import_jobs` | импорт/экспорт; `kind = migration_report` | M22 | 5.10.9 | Н, Л | G1b |
| `backups` | реестр копий; `kind = pre_migration` | M22 | 5.10.10 | Н, Л | G1b |
| `ledger_checkpoints`, `purged_ranges` | свёртка журналов | M22 | 5.10.11 | Н, Л (пустые) | G9a |
| `outbox_events` | очередь доменных событий (Прил. Б.1) | M22 | Б.1 | Н | G9c |
| `license_cache` | лицензия (локальная запись `comp`, ПР‑СУБ‑14) | M19 | 5.11.1 | Н, Л | G2b |
| `usage_counters`, `remote_config_cache` | использование и конфигурация | M19/M20 | 5.11.2–5.11.3 | Н, Л | G2b |
| `entitlement_holds`, `org_features` | удержания и модули | M19 | 5.11.4 | Н (пустые, синхр.) | G2b |
| `tax_rates` | ставки налогов (Прил. Б.1) | M25 | Б.1 | Н | G9c |
| `fiscal_registrations`, `e_invoices` | фискальный модуль, ЭСФ (Прил. Б.1) | M25 | Б.1 | Н (пустые) | G9c |
| `customers_fts` | FTS5 клиентов | M10 | 7.2 | Н, Л | G9c |
| `agg_sales_daily`, `agg_variant_daily` | агрегаты отчётов | M17 | 7.5 | Н, Л | G9c |
| `v8_legacy_rows` | служебная отметка «строка перенесена из v7» (`table_name`, `row_id`, PK по обоим, WITHOUT ROWID): смены, продажи, сертификаты и их продажи, возвраты; нужна агрегатным шагам при повторном запуске уровня и заданию «догоняющие агрегаты» (DB §8.4), чтобы не выводить заново строки, созданные кодом v8 (Р‑27) | M22 | — (Э5) | Н, Л, не удаляется в M12 | G1b (каркас), G6–G7b (свои таблицы) |

Вне базы (не таблица): реестр организаций устройства `org_registry.json` (SA ПР‑103 F‑1…F‑6) — минимальная запись
`{org_id, db_path, environment, last_opened_at}` появляется в G1b (Р‑24), остальное (демо, переключение, F‑3/F‑6) —
G10. Новый реестр ключей настроек `docs/phase0/registries/settings_keys.json` (ключ, область `org`/`branch`/`device`,
значение по умолчанию; DB §3.1.7 и §5.0.10) — G1b, дополняется группами, вводящими ключи (Р‑33).

**Итог:** 38 таблиц v7 → 3 «С» без изменения структуры (`settings`, `sync_state`, `counters`), 22 «И» (в т. ч.
`sync_flags` + `purging_partition`), 13 «П» (`users`, `categories`, `products`,
`stock_movements`, `goods_receipts`, `goods_receipt_items`, `supplier_ledger`, `shifts`, `sales`, `returns`,
`return_items`, `audit_log`, `sync_conflicts`); ≈ 150 новых таблиц (включая локальные и виртуальные FTS).

---

## 3. Судьба каждой таблицы v7

| Таблица v7 | Судьба | Колонки / данные | Шаг | Гр. |
|---|---|---|---|---|
| `settings` | С | локальные ключи → `device_settings` (M2); `store_*`, `currency_*`, `demo_mode` → `organizations`/`branches`/`legal_entities`/`currencies` и удаляются **после** шага 1 (M2, хвост); `loyalty_*` → `loyalty_programs` и удаляются после шага 15 | M2, шаги 1, 15 | G1b, G6, G8 |
| `users` | П | −6 колонок (переносятся в `user_roles`, `*_pin_credentials`, `user_permission_overrides` до пересборки); +6 | M3 | G2a |
| `work_sessions` | И | `branch_id`, `register_id`, `source = manual`, `edited_by` | M3, шаг 16 | G2a |
| `registers` | И | `branch_id`, `warehouse_id`, `code`, `fiscal_mode` …; касса по умолчанию, если касс нет | M2 | G1b |
| `categories` | П | висячий `parent_id` → NULL; FK; `is_active = 1`, `non_returnable = 0` | M4 | G3 |
| `products` | И → П | `sku`→`product_variants.sku` (дубли → NULL), `barcode`→`barcodes`, `price`/`wholesale_price`→`price_list_items`, `supplier_id`→`product_suppliers` (G3, старые колонки пишутся зеркально до G4); `stock_qty`→`stock_balances` (+ `stock_fix`, начальная стоимость), `cost_price`→`product_variants.last_cost` + стоимость, `min_stock`→`product_variants.min_stock` (G4); одна пересборка в G4; решения ONB‑10 по `track_stock = 0` (услуга / учёт с остатком 0) применяются в M4/M5 из `V8MigrationInputs` уже в G3/G4 | M4, M5 | G3, G4 |
| `stock_movements` | П | `ref_type/ref_id` → `doc_type/doc_id` по таблице M5 п. 2; `cost_amount`, `business_date`, `reason_code` (`dp_writeoff_reason`) | M5 | G4 |
| `customers` | И | `credit_mode` по шагу 13 + решение ONB‑10; `phone_digits`; кэши из журнала | шаг 13 | G8 |
| `customer_ledger` | И | `account`, `doc_type/doc_id`, переименование видов возвратов/аннулирований/нормализации (шаги 10, 13, 14); строки `turnover` | шаги 10, 13, 14 | G7a, G8 |
| `suppliers` | И | `name_key = dp_norm(name)`, `balance_base` | M6 | G5 |
| `purchase_orders`, `purchase_order_items` | И | H‑колонки, `line_no` внутри ревизии | M6 | G5 |
| `supplier_payments` | И | `status` из `cancelled_at`, H‑колонки; денежный эффект — шаг 12 | M6, шаг 12 | G5, G6 |
| `goods_receipts`, `goods_receipt_items` | П | по M6; сторнированные приходы v3–v7 антиподов не получают | M6 | G5 |
| `supplier_ledger` | П | `doc_type/doc_id` по §3.5.8; `amount_base` | M6 | G5 |
| `shifts` | П | шаг 5; разницы — шаг 6 (только лидер) | шаги 5, 6 | G6, G9b |
| `cash_movements` | И | номер `cash_op` по устройству; счета; движения `cash.<kind>` ноги 1/2 | шаг 7 | G6 |
| `sales`, `sale_items`, `sale_payments` | П / И / И | шаги 8–9 | шаги 8, 9 | G7a |
| `returns`, `return_items` | П | шаг 10 + `return_refunds` | шаг 10 | G7a |
| `gift_cards`, `gift_card_sales`, `gift_card_sale_payments` | И | шаг 11; `expired` для карт, которые v7 уже отклоняла (`gift_card_service.dart:198`) | шаг 11 | G7b |
| `promotions` | И | `value_kind`; цели и промокоды — в новые таблицы | шаг 15 | G8 |
| `inventory_counts`, `inventory_count_items` | И | по M6; записи подсчётов → `inventory_count_entries` | M6 | G5 |
| `warranty_claims` | И | шаг 17 | шаг 17 | G7b |
| `notifications` | И | `event_key`, `severity` | шаг 17 | G7b |
| `audit_log` | П | `seq` → `id = UUIDv5('audit_legacy:{device_id}:{seq}')`, `legacy_seq`, цепочка заново | шаг 18 | G2b |
| `sync_outbox` | И | `partition_id`; неотправленные строки сохраняются все | шаг 19, M11 | G9a |
| `sync_flags` | С | (+ `purging_partition`) | — | G2b |
| `sync_state` | С | новые ключи; `store_id` → `legacy_store_id`, `org_id = store_id` | шаг 19 | G9a |
| `sync_row_versions` | И | `first_seq` | шаг 19 | G9a |
| `sync_conflicts` | П | TEXT id, синхронизируется | шаг 18 | G2b |
| `counters` | С | ключи v7 не меняются; новые = MAX номера своей серии | шаг 20 | G6–G9a |
| `imei_units` (таблица 1.x с учётом IMEI, схема остаётся 7; Р‑41) | импорт, затем удаление | копия строк → `serial_units` с тем же `id`, `variant_id` = вариант по умолчанию; кэш статуса выводится заново; таблица удаляется в M12 после I‑M15 | шаг 10а, M10, M12 | G7a |
| `imei_events` (таблица 1.x, Р‑41) | импорт, затем удаление | копия строк → `serial_unit_events` с тем же `id`, `warehouse_id = :wh`; движениям v7 `serial_unit_id` не ставится; таблица удаляется в M12 **раньше** `imei_units` | шаг 10а, M10, M12 | G7a |

**Удаление данных v7.** Колонка или ключ v7 удаляется только пересборкой (DB §1.12 п. 2b, ПР‑БД1‑16) или
`DELETE FROM settings` **после** того, как значение скопировано в новое место, в той же транзакции; проверка
переноса — I‑M12 и сравнение с временными снимками `_v7_*` (M0). Ни одна таблица v7 не удаляется целиком
(`audit_log`, `sync_conflicts` пересобираются с сохранением всех строк). Исключение — таблицы 1.x `imei_units` и
`imei_events` (Р‑41). Их строки целиком переходят в таблицы v8 с теми же id, а фатальная проверка I‑M15 подтверждает
перенос. Исходные таблицы остаются в копии `pre-v8`. Без удаления схема перенесённого файла не совпала бы с `onCreate`
(§6.2). Вне базы тоже ничего не удаляется: копия
`pre-v8-…` не удаляется автоматически (Р‑23), файл `parked_carts.json` переименовывается (Р‑3), ключ SharedPreferences
`pos.parked_carts.v1` остаётся на месте (DB §8.3 шаг 25 предписывает удалить — в Э5 не удаляется, импорт защищён
`INSERT OR IGNORE` и `sync_state.migration_v8_state`).

---

## 4. Порядок шагов миграции (одна транзакция `if (from < 8)`)

Часть 1 (M0…M12) и часть 2 (шаги 1…25) сведены по DB §4.1 п. 7 («шаги части 2 — после M6 и до M8») и DB §8.2
(«шаг 6 — после шагов 7–14»). Буква **L** — агрегатный шаг, выполняется только лидером (DB §8.4, ПР‑D2‑35);
автономная база — всегда лидер. Столбец «Ф/О» — что делает нарушение проверки шага: **Ф** — фатально (откат всей
транзакции, файл остаётся v7), **О** — конфликт `migration_v8` + раздел отчёта, миграция продолжается (§6.1).

**Защиты открытия (до шагов, G1b; Р‑10, Р‑25).**
- `onUpgrade(from, to)` при `from > to` первым действием бросает `NewerSchemaException` (drift вызывает `onUpgrade`
  и при понижении версии, а версию записывает после `beforeOpen`); `beforeOpen` повторяет проверку
  `user_version > schemaVersion`. Файл новее сборки не меняется ни одним байтом (тест сравнивает хэш).
- Уровень: `sync_state.schema_v8_level > kV8MigrationLevel` → `NewerSchemaException` (тот же экран
  `newer_db_screen`); проверка есть и в сыром `checkDatabaseFile` до открытия drift. Уровень ниже — повторный
  идемпотентный шаг v8 после резервной копии с причиной `migration` (копия `pre-v8` при этом не трогается).
- Атомарность версии: `PRAGMA user_version = 8`, `sync_state.schema_v8_level` и всё M12 выполняются **внутри** той же
  транзакции (запись версии самим drift после `beforeOpen` становится повтором того же значения). Файл формы v8 с
  `user_version = 7` поэтому невозможен; тест: сбой после фиксации и до записи drift → файл открывается как v8.
- Миграция автоматически запускается сборкой только при включённом флаге `build.e5_migration`
  (`--dart-define=DREAMPOS_E5_MIGRATION=true`, по умолчанию **выключен** до G10, где он включается вместе с ONB‑10).
  Выключен → файл v7 не открывается и не меняется: экран «Эта сборка ещё не умеет обновлять базу данных. Установите
  выпущенную версию DreamPOS» (Р‑26). Тесты и репетиция передают `V8MigrationInputs` напрямую.

| № | Шаг | Источник | Что делает | Ф/О | Гр. |
|---|---|---|---|---|---|
| — | **P1** | DB §4.3 | `PRAGMA user_version` и уровень сырым `sqlite3`; место ≥ 2,5 × файла (+ `-wal`) | Ф (не начинается) | G1b |
| — | **P2** | DB §4.3 P2, §8.1 п. 4, §5.10.10, RM §6.2 п. 2, SA ПР‑134 | копия `VACUUM INTO …/backups/pre-v8-<YYYYMMDD-HHmmss>.sqlite` через `BackupService.createBefore` с новой причиной `pre_v8`; копии этой причины **не удаляются** `pruneAutoBackups` (DB §5.10.10: «хранится до ручного удаления»; RM: не менее 30 дней); повторные запуски уровня делают копию с причиной `migration` (обычная очистка до 3); путь и хэш копии передаются в M2 (строка `backups.kind = pre_migration`) | Ф (не начинается) | G1b |
| — | **P2a** | DB §8.1 п. 5 | `verifyAll` v7 — замороженный SQL‑перенос (`legacy_v7/legacy_verify.dart`, равенство с кодом v7 доказано в G1a); результат — раздел отчёта «расхождения v7 до переноса» и база для классификации §6.1 | О | G1a (перенос), G1b (вызов) |
| — | **P3** | DB §4.3 | `register_id` из SharedPreferences (чтение; запись — только в M2 в `device_settings`) | — | G1b |
| — | **P4** | DB §4.3, §8.1 п. 5 | число неотправленных изменений; подключённая база — режим «не лидер» (Р‑4) | — | G1b |
| — | **P5** | DB §4.3 | контекст `:org` (Р‑24), `:branch`, `:wh`, `:transit`, `:country`, `:tz`, `:tz_offset_s`, `:env`, `:device_id`, `:device_code`, `:this_register`, `:seed_ts` (Р‑28), решения ONB‑10, признак лидера, признак репетиции | — | G1b |
| — | **P6** | Р‑29 | предпросмотр висячих ссылок по каждому FK v8 у таблиц, которые получают FK: обнуляемая ссылка → будет NULL + конфликт; ссылка NOT NULL без родителя → миграция не начинается, список строк в отчёте репетиции / ONB‑10 (данные не выдумываются и не удаляются) | Ф (не начинается) для NOT NULL | G1b (каркас), группы своих таблиц |
| 0 | **M0** | DB §4.4 | `sync_flags.applying = 1`; снимки `_v7_*`/`_v8_*` (каждый снимок — только если исходная колонка v7 ещё есть); временные индексы на колонках v7 для тяжёлых шагов (удаляются в M12); строки `v8_legacy_rows` | — | G1b (каркас), G2a–G8 (свои снимки) |
| 1 | **M1** | DB §4.4 | `CREATE TABLE IF NOT EXISTS` всех новых таблиц **вместе с их индексами** (`CREATE INDEX IF NOT EXISTS`) — тяжёлые шаги 6, 7, 9, 22а идут уже по индексам | Ф | G1b–G9c |
| 2 | **M2** | DB §4.4 | организация, юрлицо, филиал, склады, касса по умолчанию, устройство, `device_settings`, конфликт `device_register_shared`; удаление локальных ключей из `settings`; строка `backups.kind = pre_migration` (Р‑31) | Ф | G1b |
| 3 | **M3** | DB §4.4 | роли‑шаблоны и legacy‑роли, `user_roles`, ПИН (по уровню, Р‑2), `user_permission_overrides`, пересборка `users`, `work_sessions`; аудит `migration.role_unknown` пишется не здесь, а в M12 (Р‑32) | Ф | G2a |
| 4 | **M4** | DB §4.4 | категории, единицы, варианты, штрихкоды, прайсы, поставщики товара, `registers.price_list_id`; решение ONB‑10 «сделать услугой» для `track_stock = 0`; `products` — только новые колонки | Ф | G3 |
| 5 | **M5** | DB §4.4 | `stock_fix`, пересборка `stock_movements`, `stock_balances`, начальная стоимость; решение ONB‑10 «включить учёт (остаток 0)»; **одна** пересборка `products` | Ф | G4 |
| 6 | **M6** | DB §4.4 | приходы, заказы, инвентаризации, поставщики, оплаты поставщикам | Ф | G5 |
| 7 | шаг 1 | DB §8.3 | `currencies`; затем хвост M2: удаление `store_*`, `currency_*`, `demo_mode` из `settings` | Ф | G6 |
| 8 | шаг 2 | DB §8.3 | `gl_accounts` (шаблон v1, язык `receipt_locale`) | Ф | G6 |
| 9 | шаг 3 | DB §8.3 | `finance_accounts` | Ф | G6 |
| 10 | шаг 4 | DB §8.3 | `payment_methods`, `payment_method_accounts` | Ф | G6 |
| 11 | шаг 5 | DB §8.3 | пересборка `shifts` (касса: существующая → по коду устройства → R0) | Ф | G6 |
| 12 | шаг 7 | DB §8.3 (хвост №8) | `cash_movements` + `money_movements` `cash.<kind>` ноги 1/2; операция без существующей смены не теряется: `LEFT JOIN`, движение с `shift_id = NULL` + конфликт (Р‑29) | Ф | G6 |
| 13 | шаг 8 | DB §8.3 | пересборка `sales`, `sale_items` | Ф | G7a |
| 14 | шаг 9 | DB §8.3 | `sale_payments` + `sale.pay` / `void.sale.pay` | Ф | G7a |
| 15 | шаг 10 | DB §8.3 | `returns`, `return_items`, `return_refunds`, `refund.pay`; виды журнала клиента возвратов/аннулирований | Ф | G7a |
| 15а | **шаг 10а — импорт IMEI 1.x** | Р‑41, Р‑42 | только если в файле есть `imei_units`: копия `imei_units` → `serial_units` и `imei_events` → `serial_unit_events` с теми же id; движениям v7 и строкам документов `serial_unit_id` не ставится; `products.tracking` не меняется; неявные факты 1.x — явными событиями из снимков `_v7_*`; сверка статуса 1.x с выводом по журналу (расхождение — конфликт `serial_state` и раздел отчёта); ключ настроек `pos_phone_shop`; строки очереди `imei_*` переписываются на `serial_units`/`serial_unit_events` | Ф | G7a |
| 16 | шаг 11 (без выравнивания) | DB §8.3 | `gift_card_ledger`, продажи и оплаты сертификатов, `gift_sale.pay`; срок `expired` — по последнему `updated_at` в файле, не по часам устройства | Ф | G7b |
| 17 | шаг 12 | DB §8.3 | `supplier.pay` / `supplier.pay_cancel` (тот же `shift_id`) | Ф | G6 |
| 18 | шаг 13 | DB §8.3 | журнал клиента: `account`, `turnover`; `credit_mode` | Ф | G8 |
| 19 | шаг 14 | DB §8.3 | `customer_payments` + `customer.pay`, `customer_adjustments` | Ф | G8 |
| 20 | **шаг 6 (L)** | DB §8.3 | `shift.open_diff` / `shift.close_diff`, `shifts.opening_*` — только смены из `v8_legacy_rows` без строк шага 6 | Ф | G9b |
| 21 | **шаг 11 — выравнивание (L)** | DB §8.3 | строка `adjust` сертификата при расхождении с v7 (только сертификаты из `v8_legacy_rows`) | Ф | G9b |
| 22 | шаг 15 | DB §8.3 | `loyalty_programs`, `promotions`, цели, промокоды; удаление `loyalty_*` из `settings` | Ф | G8 |
| 23 | шаг 16 | DB §8.3 | `employee_pay_terms`, `commission_rules` | Ф | G8 |
| 24 | шаг 17 | DB §8.3 | `warranty_claims`, `notifications`, засев `notification_rules` | Ф | G7b |
| 25 | шаг 18 | DB §8.3 | пересборка `audit_log` (цепочка по (`device_id`, раздел), Р‑30), `sync_conflicts` | Ф | G2b |
| 26 | шаг 19 | DB §8.3 | `sync_outbox.partition_id`, `sync_row_versions.first_seq`, ключи `sync_state`, `sync_cursors` | Ф | G9a |
| 27 | шаг 20 | DB §8.3 | `counters` | Ф | G6–G9a |
| 28 | **шаг 21 (L)** | DB §8.3 | `cash_transfers` «Зачисление эквайринга до v8» | Ф | G9b |
| 29 | **шаг 22а (L)** / 22б | DB §8.3 | вводный журнал GL (лидер); перестройка `gl_entries` (каждое устройство с `gl_enabled`) | Ф | G9c |
| 30 | **M8** | DB §4.4 | только замена индексов v7 (удалить `ux_products_barcode`, `ix_products_sku`, `ix_stock_mov_type`) и уникальные индексы номеров там, где нет дублей (иначе индекс без уникальности + конфликт `unique_number`); индексы новых таблиц уже созданы в M1 | Ф | G1b (каркас) – G9c |
| 31 | **M9** | DB §4.4 | триггеры `_installSync()` по спискам v8; триггеры неизменяемости `audit_log` | Ф | G1b – G9c |
| 32 | шаг 23 | DB §8.3 | `catalog_fts`, `customers_fts`, `agg_*`, `ANALYZE` | Ф | G3, G9c |
| 33 | **M10 + шаг 24** | DB §4.4, §4.6, §8.5 | `SyncAggregates.recompute` v8; I‑M1…I‑M15 и V1…V21 с классификацией §6.1; фатальные → `MigrationFailure(code, details)` → откат | Ф/О по §6.1 | G1b (каркас) – G9c |
| 34 | **M11** | DB §4.4 | очередь: «свои» строки устройства, производные строки неотправленных документов v7 из `_v8_pending` — части 1 **и части 2** (Р‑34), «надгробия» `user_roles`; изменения `imei_*` в очереди уже переписал шаг 10а (Р‑41), M11 их не дублирует | Ф | G1b – G9a |
| 35 | **M12** | DB §4.4 | аудит миграции в форме v8 (`data.migration_v8`, `migration.role_unknown` …, Р‑32); `DROP TABLE _v7_*`, `_v8_*` и временных индексов (`v8_legacy_rows` остаётся); `DROP TABLE imei_events`, затем `imei_units` (Р‑41); `applying = 0`; подключённая база — `v8_epoch = pending`; отчёт в `import_jobs`; `schema_v8_level`; `PRAGMA user_version = 8` — всё в транзакции | Ф | G1b, G7a (`imei_*`) |
| — | **после фиксации** | Р‑24 | запись реестра организаций (`org_id`, `db_path`) — только настоящий запуск, не репетиция | — | G1b |
| — | **шаг 25** (после фиксации) | DB §8.3 | хук первого запуска `PostMigrationV8`: отложенные чеки → `parked_carts`; файл переименовывается, ключ SharedPreferences остаётся; в репетиции не выполняется (только подсчёт чтением) | — | G7b |

Цепочка с файлов v2–v6: прежние шаги `from < 3 … from < 7` выполняются **замороженным SQL v7** (DDL и
нормализация v5 без классов drift v8) внутри той же внешней транзакции, затем шаг `from < 8` (§7, Р‑9).

**Репетиция (DB §4.3, RM §6.3; G1b).** Копия `VACUUM INTO` во временную папку через соединение только для чтения;
миграция копии с `rehearsal = true`, которая отключает **все** побочные действия вне копии: резервные копии и их
очистку (обратный вызов копии не передаётся), шаг 25 и переименование `parked_carts.json`, запись SharedPreferences
(в т. ч. `theme_mode` из DB M2), запись реестра организаций, сетевые вызовы. Удаляется только своя временная папка.
Тест: хэши живого файла, его `-wal`/`-shm`, `parked_carts.json`, список и хэши папки `backups`, снимок
SharedPreferences до и после — равны.

**Повторный запуск уровня (G1b).** Файл с `user_version = 8` и меньшим уровнем: копия с причиной `migration` →
тот же шаг v8. Пересборки и снимки пропускаются по наличию колонок (правило пересборки в начале документа),
вставки — `INSERT OR IGNORE` по детерминированным id, агрегатные шаги работают только со строками из
`v8_legacy_rows`. Тест каждой группы: фикстура, перенесённая на уровне k, + новые данные, введённые кодом уровня k
→ уровень k+1 → инварианты и истина v7 (для старых строк) без изменений.

---

## 5. SQL‑функции

Регистрируются в `registerSqlFunctions` (`lib/core/db/sql_functions.dart`) на каждом соединении (приложение,
тесты, репетиция) и используются только в `INSERT … SELECT` миграции, не в триггерах (ПР‑D2‑28).

| Функция | Смысл | Реализация | Проверка |
|---|---|---|---|
| `dp_uuid5(text)` | UUID v5 в пространстве `6b1f9a52-3c4e-4d8b-9e57-2f0c8d1a7b33` (DB §1.1) | `Uuid().v5(ns, s)` | равенство с `naturalId`/`effectKey`/`reversalId` на тех же строках |
| `dp_norm(text)` | нормализация естественных ключей: trim, схлопывание пробелов, верхний регистр | та же функция, что `norm()` в Dart | тест на кириллице и узбекской латинице |
| `dp_effect_id(doc_type, doc_id, kind, line_ref)` | `dp_uuid5(doc_type‖':'‖doc_id‖':'‖kind‖':'‖line_ref)` = `effectKey` | вызывает `lib/core/ids/effect_key.dart` | V10 |
| `dp_writeoff_reason(text)` | причина списания v7 (текст, сохранённый v7 на языке интерфейса в момент записи) → код | **замороженная** таблица на чистом Dart `lib/core/db/migration/v8/writeoff_reasons.g.dart` (без импорта Flutter l10n — правило зависимостей ядра): все значения `invReasonDefect/Expired/Spoiled/Shortage/PersonalUse` во всех 4 языках **за всю историю** ARB (собраны один раз из `git log -p` фрагментов ARB генератором `tool/gen_writeoff_reasons.dart`, результат фиксируется в репозитории, `--check`); сравнение после `dp_norm`; не найдено → `other` | тест на всех 4 языках и на исторических вариантах текста |

Все функции детерминированы и не читают часы, локаль и настройки устройства (DB §8.1 п. 3).

---

## 6. Инварианты

**После миграции (DB §4.6, проверяются в M10, повторяются тестами):** I‑M1 (организация, юрлицо, филиал, склады);
I‑M2 (вариант по умолчанию у каждого товара); I‑M3 (движения v7 сохранились); I‑M3a (добавленные движения —
ровно `stock_fix` и `opening_value`); I‑M4 (остатки = `stock_qty` v7); I‑M5 (стоимость = `round(stock_qty ×
cost_price)` при любом знаке); I‑M6 (цены и `price_list_current`); I‑M7 (штрихкоды); I‑M8 (журнал поставщиков);
I‑M9 (строки приходов, `received_qty`); I‑M10 (роли, ПИН, лимит скидки через `PermissionResolver`); I‑M11 (кассы
филиала); I‑M12 (настройки на новых местах, нет локальных ключей в `settings`); I‑M13 (`foreign_key_check`,
`quick_check`); I‑M14 (`verifyAll` v8 пуст); I‑M15 (IMEI 1.x перенесены, Р‑41: `imei_units` и `serial_units` совпадают по
`id` и колонкам, которые копирует Р‑41 п. 2, кэш (`status`, `warehouse_id`, `last_*`) не сравнивается; `imei_events` и
`serial_unit_events` без строк `_v8_imei_implicit` — по всем колонкам события; включая удалённые строки, `EXCEPT` в
обе стороны; расхождение статуса 1.x с выводом по журналу — не I‑M15, а конфликт по Р‑41 п. 5; файл без `imei_units` —
проверка пуста).

**`verifyAll` v8 (DB §8.5):** V1 баланс счёта; V2 оплаты = итог; V3 позиции = итог; V4 деньги чека; V5 возврат =
возмещения (+ `rounding`); V6 кэши клиента; V7 сертификаты (при миграции — и формула v7); V8 наличность закрытых
смен v7 = `expected_cash`, баланс после смены = `counted_cash`; V9 неотрицательность; V10 детерминизм эффектов;
V11 рассрочка (пустые таблицы — тривиально); V12 книга GL; V13 нумерация; V14 разделы и FK; V15 закрытые периоды
(пусто); V16 агрегаты; V17 свёртка (пусто); V18 склад; V19 поставщики; V20 серийные единицы (пусто; в файле с IMEI 1.x — вывод по журналу
`serial_unit_events`, Р‑42); V21
строки‑кэши документов.

**Инварианты движка (SA §11.2 I‑1…I‑12, `lib/core/db/invariants.dart`):** тела «v8 (TODO(E5))» реализуются по
журналам v8: I‑1 (стоимость склада), I‑4 (денежные и GL‑сторно), проверки `money_movements` по счёту и GL Дт = Кт;
тест свойств `test/posting/property/` гоняется на v8.

**Сравнение с истиной v7 (§6.9 DEVELOPMENT_ROADMAP):** для каждой фикстуры v7 при её создании (G1a, кодом v7)
записываются ожидаемые итоги — X/Z каждой закрытой смены, остатки и стоимость запаса, долги и бонусы клиентов,
сальдо поставщиков, балансы сертификатов, выручка по дням; после миграции те же итоги, посчитанные кодом v8, обязаны
совпасть (V8 — побайтно по суммам). Состав «истины v7» (G1a, кодом v7): X/Z каждой закрытой смены и ожидаемая
наличность открытой; остаток и стоимость по товару и отчёт «Стоимость запаса»; розничная и оптовая цена каждого
товара и результаты ценообразования эталонных корзин (акции всех видов, промокоды, начисление/списание бонусов с
пределом); набор прав и лимит скидки каждого пользователя; для каждого клиента — долг, бонусы, оборот, визиты,
последний визит, просрочка (`computeOverdue`), право продажи в долг и лимит, отчёт по долгам (`_debtSql`);
сальдо поставщиков, принятое и оплаченное по заказам; балансы сертификатов; выручка по дням; комиссии сотрудников;
следующий номер каждой серии счётчиков; результат `verifyAll` v7. Деловые даты в истине считаются с фиксированным
смещением страны фикстуры (как v8), а не по часовому поясу машины: генератор и тесты не зависят от пояса машины;
строки около местной полуночи проверяют правило смещения.

### 6.1 Что останавливает миграцию (ревизия ворот, Р‑35)

DB §4.4 M10 («любая неудача → откат»), DB §4.6 I‑M14 («`verifyAll` v8 пуст»), DB §8.5 (столбец «При нарушении»:
только V10 и V14 — «ошибка миграции», остальные — конфликт/пересчёт/отчёт) и CSI ONB‑10 («расхождение сверки → перенос
не завершается») расходятся. Решение Э5:

| Класс | Проверки | При нарушении |
|---|---|---|
| **Ф — ошибка самой миграции** | I‑M1…I‑M13 (перенос части 1 сравнивается со снимками `_v7_*`: строки, остатки, стоимость, цены, штрихкоды, сальдо поставщиков, права, настройки, `foreign_key_check`, `quick_check`); I‑M15 (IMEI 1.x, Р‑41); V10, V14; любое нарушение V2–V9, V11–V21, которого **не было** в v7 (см. ниже); исключение SQL любого шага | `MigrationFailure(code, details)`, откат, файл остаётся v7, экран «Не удалось обновить базу данных. Данные не изменены» |
| **О — расхождение, унаследованное из v7** | V2–V9, V11–V21, если то же расхождение есть в результате `verifyAll` v7 (P2a) или в истине v7 той же сущности (например, оплаты ≠ итог чека уже в v7, отрицательный долг, отрицательная касса) | конфликт `migration_v8` (id по SA ПР‑110), раздел отчёта «расхождения, перенесённые из v7»; пересчёт кэша, где DB §8.5 говорит «пересчёт» |
| **О — не‑лидер** | на подключённой базе (Р‑4): V7 против журнала для сертификатов с расхождением (сохраняется баланс v7), V8 и V9 для счетов кассы/сейфа/банка (нет шагов 6 и 21) | не проверяются, отметка «итоги миграции ещё не рассчитаны» в отчёте и балансах |

I‑M14 в Э5 читается так: после `recompute` в `verifyAll` v8 нет записей класса **Ф**; записи класса **О** превращены
в конфликты и отчёт. Это и закрывает требование CSI ONB‑10 «итог сверки»: раздел отчёта «Итог сверки» перечисляет
все записи класса О; расхождения, внесённые самой миграцией, откатывают её.

### 6.2 Эквивалентность схемы (ROADMAP §6.9, таблица тестов «Миграции … `SchemaVerifier` drift»)

Тест каждой группы: файл, перенесённый из каждой фикстуры, и файл, созданный `onCreate` той же сборки, имеют
одинаковые таблицы, колонки (имя, тип, NOT NULL, значение по умолчанию, PK — без учёта порядка колонок, т. к.
`ADD COLUMN` добавляет в конец), внешние ключи, индексы (имя, колонки, уникальность, условие) и триггеры. Средство —
`SchemaVerifier` из уже подключённого `drift_dev` (если доступен без новых зависимостей) или сравнение `PRAGMA
table_info`/`foreign_key_list`/`index_list`/`index_xinfo` и `sqlite_master` триггеров.

---

## 7. Решения по противоречиям и открытым местам

| Р | Противоречие / [УТОЧНИТЬ] | Решение Э5 | Основание |
|---|---|---|---|
| Р‑1 | DB §4.1 п. 6 перечисляет пересборку только 7 таблиц части 1; DB §8.3 пересобирает `shifts`, `sales`, `returns`, `return_items`, `audit_log`, `sync_conflicts` | Пересобираются все 13 (объединение); для таблиц части 2 условие §1.12 п. 2b выполняется (NN‑колонки с FK к существующим колонкам, смена типа PK) | DB §4.1 п. 6 ↔ §8.3 шаги 5, 8, 10, 18 |
| Р‑2 | M3 (DB §4.4) вставляет ПИН всех в `user_pin_credentials`; DB §3.2.5 (самоконтроль р.2 CMP‑11): рядовые — в `staff_pin_credentials` | По §3.2.5: уровень пользователя на момент миграции (владелец, администратор, `pin_min_length ≥ 6`, права риска К) → `user_pin_credentials`, иначе `staff_pin_credentials` с `naturalId('spin', …)` | DB §4.4 M3 ↔ §3.2.5 (более поздняя правка) |
| Р‑3 | DB §8.3 шаг 25: отложенные чеки — ключ SharedPreferences `pos.parked_carts.v1`, удалить ключ; Э0 (D‑032) перенёс их в файл `parked_carts.json` рядом с БД | Источник — `parked_carts.json` (и ключ SharedPreferences, если остался у старой установки); после успешной вставки файл **переименовывается** в `parked_carts.json.migrated-<ts>` (не удаляется); ключ SharedPreferences **не удаляется** (повторный импорт исключён `INSERT OR IGNORE` и `migration_v8_state`); в репетиции хук не выполняется | DB §8.3 шаг 25 ↔ D‑032, `db_location.dart`; правило «данные не удаляются» |
| Р‑4 | DB §4.3 P4 разрешает миграцию с неотправленными изменениями; DB §8.1 п. 5 требует от лидера пустую очередь и полный pull; инструмента переноса (лидер, заморозка `stores/{id}`) в Э5 нет — это Э6 | Подключённая база (`sync_state.store_id` есть) мигрирует **как не‑лидер**: агрегатные шаги 6, 11‑выравнивание, 21, 22а не выполняются; `v8_epoch = pending`, обмен с облаком остановлен, `sync_outbox` сохраняется целиком, баннер «Синхронизация приостановлена до переноса магазина в новую версию облака»; балансы сертификатов с расхождением сохраняют значение v7 до строки `adjust` лидера (Э6) и помечаются «итоги миграции ещё не рассчитаны»; проверки V7 (журнал), V8, V9 (счета денег) для не‑лидера не применяются (§6.1). Автономная база — лидер | DB §4.3 P4 ↔ §8.1 п. 5, §8.4; DEVELOPMENT_ROADMAP §6.5 (Э6) |
| Р‑5 | CSI SCR‑ONB‑10: перенос требует облачной учётной записи владельца; DEVELOPMENT_ROADMAP §4.4 путь А: автономная база — только локальная миграция | ONB‑10 в Э5 — локальная часть (план, решения, ход, ошибка, отчёт) без облачных предусловий; облачные шаги переноса — Э6 | CSI SCR‑ONB‑10 ↔ RM §4.4 А, §7 Э6 |
| Р‑6 | SUB §1.9: автономная база после миграции получает `local_trial` на 30 дней с требованием регистрации; RM §4.4 А, РВ‑18: не ограничивать до решения владельца | Не ограничивать: `license_cache` — `source = local_trial`, `status = active`, `plan_code = business`, `claims_json.comp_reason = 'v7_pilot'`, срок «без окончания» (`valid_until`/`grace_until` = максимальная дата), баннера SYS‑27 нет; страж G4 до Э14 — заглушка | SUB §1.9 ↔ RM §4.4 А, ПР‑RM‑09, РВ‑18 |
| Р‑7 | CSI SCR‑ONB‑10 (отчёт): «отрицательные долги v7, перенесённые в аванс (`Переплата до v8`)»; DB §8.3 шаги 13–14 такого переноса не содержат | По DB: отрицательный долг остаётся долгом (как в v7, OQ‑I9 Э4), в аванс не переносится; клиенты с отрицательным долгом перечисляются в отчёте; переклассификация — документом `customer_adjustments.kind = reclass` (Э11) | CSI ONB‑10 ↔ DB §8.3 шаги 13–14 |
| Р‑8 | DB §3.2.5 и С‑11: новые ПИН — `pbkdf2_sha256_pepper_v1` с перцем `org_pin_key`; распределение перца между устройствами (облако) и перехэширование при входе — SA ПР‑116 в объёме Э6 | Схема (все колонки верификатора) — Э5. Перец и перехэширование — Э6. В Э5 новые и сменённые ПИН строятся прежним алгоритмом `sha256_i20000` (как в v7), `pin_key_epoch = 1` | DB §3.2.5, §1.18 С‑11 ↔ RM §7 Э6 (ПР‑116) |
| Р‑9 | Прежние шаги `from < 3 … from < 7` (`database.dart:105-225`) вызывают `m.createTable`/`m.addColumn` и `SyncAggregates.normalize` по классам drift, которые в v8 описывают уже новую форму таблиц | Шаги v3–v7 замораживаются как SQL формы v7 (`lib/core/db/migration/legacy_v7/`), нормализация v5 — переносом в SQL по колонкам v7; вся цепочка с файлов v2–v7 идёт в одной внешней транзакции | DB §4.1 п. 1; требование «цепочки v3–v7 работают» |
| Р‑10 | DB §4.5 / §8.6 [УТОЧНИТЬ]: поведение drift при `from > to`; `PRAGMA foreign_keys` в `onUpgrade` | Закрывается тестами G1b: файл с `user_version` 9 не открывается (существующая проверка `checkDatabaseFile`, экран `newer_db_screen`) и сам `AppDatabase.beforeOpen` бросает при `user_version > schemaVersion`; в `onUpgrade` проверяется `PRAGMA foreign_keys = 0` (иначе `MigrationFailure`). Ревизия ворот: drift 2.31 вызывает `onUpgrade` и при `from > to`, а `user_version` пишет после `beforeOpen` (`engines.dart:522-527`), поэтому `onUpgrade` первым действием бросает при `from > to`, тест проверяет, что файл новее остаётся побайтно тем же; версия и уровень пишутся внутри транзакции миграции (§4 «Защиты открытия») | DB §4.1 п. 5, §4.5, О‑8 |
| Р‑11 | DB §4.1 п. 8 [УТОЧНИТЬ] смещение KZ | `KZ = +18000` (единый UTC+5 с 1 марта 2024 г.); UZ/TJ +18000, KG +21600, RU +10800 | DB О‑9 |
| Р‑12 | DB §3.3.16, О‑8: наличие FTS5 | Проверяется при миграции (`sqlite_compileoption_used('ENABLE_FTS5')`); без FTS5 `catalog_fts`/`customers_fts` не создаются, поиск — прежний `LIKE` (D‑017) | DB О‑8 |
| Р‑13 | LEG‑10 / DB О‑2: перечень режимов налогообложения [РЕШЕНИЕ ВЛАДЕЛЬЦА], рекомендация (а) | Перечень с (а): + `kg_single_tax`, `kg_sales_tax_only`, `kz_simplified` (TEXT без CHECK, ПР‑БД1‑04). Миграция ставит только `vat_general` (НДС v7 > 0) или `turnover_tax` (DB §4.2) + баннер подтверждения | DB §3.1.2, §4.2 |
| Р‑14 | DB §8.3 шаг 11: `status = expired` для просроченных карт; РВ‑42 «доход от прошлых сгораний» — нужно решение | `expired` ставится (v7 уже отклоняла такие карты — `gift_card_service.dart:198`, видимое поведение то же); строк `expire` и дохода 7130 за прошлые сгорания нет | DB §8.3 шаг 11, РВ‑42 |
| Р‑15 | DB §5.10.1: выгрузка истории аудита v7 [РЕШЕНИЕ ВЛАДЕЛЬЦА]; РВ‑37 по умолчанию «аудит v7 — после удаления ПДн» | Э5 переносит историю локально (`legacy_seq`), реализует редактирование ПДн для `customer.create`, `customer.delete`, `auth.pin_conflict`, `user.create`; строки `legacy_seq IS NOT NULL` в очередь не ставятся; выгрузка после редактирования — с переносом в облако (Э6) | DB §5.10.1, РВ‑37 |
| Р‑16 | OQ‑E4‑27: ручная корректировка остатка (`setStock`) не имеет документа v8 | v8: однострочная инвентаризация `inventory_counts.kind = spot`, проведённая сразу (разница — как сейчас); списание — документ `write_offs`. Экран и права те же | E4_OWNER_QUESTIONS OQ‑E4‑27; DB §3.4.11, §3.4.12 |
| Р‑17 | DB §8.3 шаг 13 `credit_mode` vs «не менять молча» (COV‑16, UR ПР‑U16) | Правило DB по умолчанию; ONB‑10 даёт три политики (правило DB / всем «нет кредита» / всем «без ограничения»), отчёт перечисляет клиентов, у которых поведение изменится (лимит 0, без истории долга → `none`). Ревизия ворот: правило DB делает старых клиентов без истории долга `none`, а новый клиент по OQ‑E5‑25 получает поведение v7 (`unlimited`, если не включено `debt_requires_limit`) — в одном магазине получается разное отношение к лимиту 0. Вопрос вынесен владельцу явно (OQ‑E5‑25 переписан); до ответа действует правило DB (указание этапа «credit_mode по DB §8.3 шаг 13»), но не молча: до G10 автоматическая миграция выключена (Р‑26), а в G10 политика выбирается на ONB‑10 и попадает в отчёт | DB §8.3 шаг 13, CSI ONB‑10, РВ‑18 |
| Р‑18 | Права: шаблоны UR §4 vs `Perm` v7 (UR §10.2) | Если набор ключей роли v7 ≠ шаблону — legacy‑роль `is_legacy = 1` ровно с набором v7 (без лимитов); персональные лимиты скидки → `user_permission_overrides`; каждый сотрудник после миграции может ровно то же, что в v7 (I‑M10) | UR §10.4 (ПР‑U16), DB §4.2 |
| Р‑19 | `pairing_throttle` (CMP‑11) | Облачная коллекция функций (DB §6.3.6), локальной таблицы нет; Э6 | DB §6.2, §6.6 |
| Р‑20 | Синхронизация v1 (`stores/{id}/changes`) и файл v8 | В конверт добавляется `schemaVersion`; устройство не применяет изменения новее своей схемы (DB §4.7 п. 7). Подключение/создание облачного магазина из файла v8 в интерфейсе отключено до Э6 («Перенос в новую версию облака — в следующем обновлении»); движок синхронизации остаётся рабочим на таблицах v8 и проверяется только тестовым сервером (`test/support/fake_sync_server.dart`), записей в настоящий Firebase нет | DB §4.7 пп. 5, 7; RM §4.3 |
| Р‑21 | Размещение копий (SA §3.1: `backups/<org_id>/`) | Перенесённая организация сохраняет прежнюю папку `Documents\DreamPOS\backups` (там её копии, в т. ч. `pre-v8`); новые организации (демо) — `backups\<org_id>\` | SA §3.1 ↔ «ничего не меняется молча» |
| Р‑22 | DB §8.3 шаг 22 и `gl_enabled` (§5.0.10) | Автономная касса‑ПК с бэк‑офисом — `gl_enabled = 1` (по §5.0.10: ПК кассы, где по PIN работает бэк‑офис); книга строится локально, отчёты GL появятся в Э12 | DB §5.0.10 |
| Р‑23 | Копия до миграции: DB §4.3 P2 / RM §6.2 п. 2 — `pre-v8-…`, «не удалять 30 дней»; DB §5.10.10 — `pre_migration` «до ручного удаления»; код Э0 (`backup_service.dart:193, 202, 260`) оставляет 3 последние автокопии причины `migration`, и повторные запуски уровня вытеснили бы единственную настоящую копию v7 | Новая причина `pre_v8`, имя `pre-v8-<YYYYMMDD-HHmmss>.sqlite`, `pruneAutoBackups` такие копии не удаляет никогда (строже обоих источников); повторные запуски уровня — причина `migration` | DB §4.3 P2, §5.10.10; RM §6.2 п. 2 |
| Р‑24 | DB §4.2: `organizations.id` автономной базы — новый UUID v7; повтор миграции того же магазина (восстановленная `pre-v8`, повтор после сбоя, репетиция → настоящий запуск) дал бы другой id, и правило реестра F‑1 отказало бы восстановленному магазину | `:org` = `sync_state.store_id` (подключённая) → иначе `org_id` записи реестра `org_registry.json` с тем же `db_path` → иначе новый UUID v7. Реестр пишется только после успешной настоящей миграции. Репетиция и тесты могут передать `org_id` во входных данных (детерминизм автономной фикстуры) | DB §4.2 ↔ SA ПР‑103 F‑1/F‑2 |
| Р‑25 | Уровень миграции (`schema_v8_level`) обрабатывал только «ниже»; файл, перенесённый более поздней сборкой этапа, имеет тот же `user_version = 8` | Уровень выше `kV8MigrationLevel` → `NewerSchemaException` и экран `newer_db_screen`, как у файла новее | Р‑10 |
| Р‑26 | С G1b ветка main умеет мигрировать любой файл v7 с решениями по умолчанию, а ONB‑10 и отчёт появляются только в G10; тестовая сборка `dreampos-test-uz26` могла бы перенести файлы пилотов без отчёта, а G8 меняет смысл лимита 0 | Флаг сборки `build.e5_migration` (`DREAMPOS_E5_MIGRATION`), по умолчанию выключен до G10: файл v7 не открывается и не меняется, экран с просьбой установить выпущенную версию. Флаг по окружению (`DREAMPOS_ENV`) не годится: сборки для тестового сайта собираются с окружением по умолчанию. Тестовый сайт не обновляется сборками main до закрытия Э5 (OQ‑E5‑27) | правило «ничего не меняется молча» |
| Р‑27 | Агрегатные шаги (6, 11‑выравнивание) и задание «догоняющие агрегаты» DB §8.4 должны знать, какие смены и сертификаты пришли из v7; в схеме DB признака нет (смена v7 и смена v8 с нулевой разницей неотличимы) | Локальная служебная таблица `v8_legacy_rows(table_name, row_id)` заполняется в M0 и не удаляется в M12; агрегатные шаги и повторный запуск уровня работают только по ней; признак «строка v7 другой кассы» для облачного задания лидера — Э6 | DB §8.4 |
| Р‑28 | DB M2/M3 SQL пишет `created_at`/`updated_at = :now`, DB §8.1 п. 3 запрещает часы устройства | Строки, выведенные из исходной строки, берут её `created_at`/`updated_at`; строки без источника (организация, филиал, склады, роли, счета, способы оплаты, валюты, прайс‑листы, правила) получают `:seed_ts` = MAX(`updated_at`) по таблицам данных файла, для пустого файла — константа `kV8SeedTs`. Свои строки устройства (`devices`, `device_settings`, `backups`, `import_jobs`, аудит миграции) — реальное время. Последствие для LWW: на двух кассах засевные строки отличаются только временем, первая правка пользователя побеждает любую из них | DB §8.1 п. 3 ↔ §4.4 M2/M3 |
| Р‑29 | Пересобираемые таблицы получают FK к существующим колонкам; одна висячая ссылка, не перечисленная в DB §4.4, ломает `foreign_key_check` (I‑M13) навсегда; шаг 7 `JOIN shifts` молча терял бы операции без смены | Общий проход по каждому FK v8: обнуляемая ссылка → NULL + конфликт `migration_v8` + отчёт; ссылка NOT NULL без родителя → миграция не начинается (P6), строки перечислены в отчёте репетиции (данные не выдумываются и не удаляются; OQ‑E5‑29); шаг 7 — `LEFT JOIN`, движение без смены | DB §4.4, §4.6 I‑M13 |
| Р‑30 | Цепочка хэшей аудита: план — по (`device_id`, `branch_id`); SA ПР‑126 / §6 строка «Аудит» — по (`device_id`, раздел) | По (`device_id`, `partition_id`): `org` или `branch_<id>` | SA ПР‑126 |
| Р‑31 | §4 этого документа (P2): строка `backups` пишется в M2; прежний бриф G1 — в M12 | M2 (таблица создаётся в M1; путь и хэш копии — из входных данных) | DB §8.1 п. 4 |
| Р‑32 | Аудит `migration.role_unknown` пишется в M3, до пересборки `audit_log` (шаг 18), и стал бы строкой истории `legacy_seq`, которая не выгружается | Все строки аудита, создаваемые миграцией, пишутся в M12 в форме v8 (UUID v7, цепочка, без `legacy_seq`) | DB §4.4 M3, §5.10.1 |
| Р‑33 | Значения по умолчанию ключей настроек части 2 (DB §5.0.10) нигде не перечислены для кода | Реестр `docs/phase0/registries/settings_keys.json` (ключ, область, значение по умолчанию, источник) → `tool/gen_registries.dart` → константы; строки в `settings` не создаются, отсутствующий ключ читается со значением по умолчанию реестра | DB §3.1.7, §5.0.10 |
| Р‑34 | DB §4.4 M11 перечисляет производные строки только части 1; неотправленные документы v7 части 2 (продажи, возвраты, смены, кассовые операции, продажи сертификатов, погашения, оплаты поставщикам) пришли бы к лидеру в Э6 без своих эффектов (применение синхронизации их не выводит) | M11 ставит в очередь производные строки неотправленных документов: `money_movements`, `return_refunds`, `customer_payments`, `gift_card_ledger`, строки `turnover`, а для правок реквизитов — `organizations`/`branches`/`legal_entities`/`currencies`. Id детерминированы, поэтому те же строки лидера сливаются LWW без дублей (OQ‑E5‑28) | DB §4.4 M11 ↔ §8.4 |
| Р‑35 | DB §4.4 M10 / §4.6 I‑M14 / §8.5 / CSI ONB‑10 — какие проверки останавливают миграцию | §6.1: ошибки самой миграции — фатальны; расхождения, унаследованные из v7, — конфликт и отчёт; для не‑лидера часть проверок не применяется | DB §4.6, §8.5; CSI ONB‑10 |
| Р‑36 | INVENTORY ПР‑ИЛ‑28: проведение в v8 перенесённого черновика v7 (инвентаризация, гарантийная заявка) | Перед проведением проверяется legacy‑ключ `effectId('inventory_count', item.id)` / `effectId('warranty_replacement', id)`; найден → `effect_done` (G5, G7b) | INVENTORY ПР‑ИЛ‑28 |
| Р‑37 | Писатели разниц для **новых** смен v8 (`opening_expected`, `opening_difference`, `shift.open_diff`/`close_diff`, DB §5.2.1, BL M14) нигде не назначены; G6 пишет только `cash.*` | Пишутся в G9b вместе с шагом 6 и переходом X/Z на журнал денег: только тогда баланс счёта кассы полон (продажи — G7a, погашения — G8). До G9b смены пишут 0 и X/Z считается формулой v7; шаг 6 при повторном запуске уровня работает только по `v8_legacy_rows` | DB §5.2.1, §8.3 шаг 6 |
| Р‑38 | Id конфликтов: план вводил только `conflict_legacy:`; SA §6/ПР‑110 — `UUIDv5('conflict:{kind}:{entity}:{entity_id}:{key}')` | Новые конфликты (включая `migration_v8`) — по SA ПР‑110 с ключом из реестра видов; `conflict_legacy:` — только для пересобираемых строк v7 (G2b) | SA ПР‑110, DB §5.10.7 |
| Р‑39 | `registers.price_list_id` (DB §3.1.5) не заполнялся ни одной группой | M4: розничный прайс‑лист по умолчанию для каждой кассы (G3) | DB §3.1.5, §4.4 M4 |
| Р‑40 | SYS‑32 в «Объёме» Э5 — «требуется обновление» (отказ применять изменения новее своей схемы, DB §4.7 п. 7); план использовал SYS‑32 только как баннер паузы | G9a: конверт `schemaVersion` и отказ применять изменения новее с состоянием «требуется обновление»; G10: экран/баннер SYS‑32 для обоих состояний (пауза до переноса и требуется обновление) | DB §4.7 п. 7; CSI SYS‑32 |
| Р‑41 | Выпуск 1.x с учётом IMEI (после 1.1.8, схема остаётся 7) добавляет в файл таблицы `imei_units` и `imei_events`. В v7 и v8 их нет, и main о них не знает: M1 их не трогает, движок v8 пропускает их строки, перенос в облако (Э6) их не увезёт. Записанные магазином IMEI потерялись бы | Шаг 10а «импорт IMEI 1.x» (§4) — после шагов 8–10 и до шага 19, который даёт строкам очереди раздел. (1) Если в файле нет `imei_units`, шаг пропускается. (2) Импорт — копия колонок: имена и значения в 1.x совпадают с v8 по договорённости 2026‑12‑05. `imei_units` → `serial_units` (`product_id`, `serial_no`, `serial_no_2`, `serial_no_prev`, `serial_key`, `serial_key_2`, `serial_key_prev`, `serial_kind`, `unit_cost`, `first_receipt_doc_id`, `is_blocked`, `note`, колонки S), `variant_id` = вариант по умолчанию (= `product_id`, M4); кэш (`status`, `warehouse_id`, `last_*`) не копируется, а выводится по журналу (Р‑42). `imei_events` → `serial_unit_events` по именам колонок (колонка единицы в 1.x тоже `serial_unit_id`, договорённость 2026‑12‑06); `warehouse_id = :wh`. (3) Id переносятся без изменений. Id единицы с `serial_key` не сверяется: в 1.x он равен `naturalId('serial', product_id, ключ номера при создании)`, после исправления номера они расходятся (DB §3.4.6); межлинейный тест сверяет только формулу для новой единицы. (4) Движениям v7 и строкам документов `serial_unit_id` не ставится. 1.x пишет одно движение на строку прихода и одно на (продажу, товар), поэтому частичная связь дала бы неверный Σ: приход строкой +5 без связи и продажа −1 со связью — это `serial_double_sale` вместо `sold`. Связь с документом остаётся в событии (`doc_type`, `doc_id`, `doc_line_id` — мягкие ссылки). (5) Неявные факты 1.x — аннулирование и возврат кассой 1.1.8 продажи, у которой есть событие IMEI, — шаг 10а записывает явными событиями функцией `implicitImeiFacts` 1.x как есть: `sale_void` +1 и `return` +1 (без возврата на склад — ещё `writeoff` −1); id и время — по её правилам, `movement_id`, `user_id`, `device_code` — NULL. Входы (`sales.status`, `sales.updated_at`, `returns.sale_id`, `returns.created_at`, возврат на склад, `return_items.sale_item_id`) берутся из снимков `_v7_*` (M0), если шаги 8–10 меняют эти таблицы. Факт, id которого уже есть в журнале (в том числе у удалённой явной строки), не вставляется. Id добавленных строк пишутся во временную `_v8_imei_implicit` (удаляется в M12). Остальное расхождение вывода по журналу со статусом 1.x — конфликт `serial_state` и раздел отчёта, а не нарушение I‑M15; данные не выдумываются. (6) Строки очереди не удаляются (§3 `sync_outbox`, Р‑4), а переписываются: `imei_units` → `serial_units`, `imei_events` → `serial_unit_events`, `entity_id` тот же. (7) M12 удаляет `imei_events`, затем `imei_units`: I‑M15 фатальна, исходные таблицы остаются в копии `pre-v8`. (8) Фикстура `rich_imei` из выпуска 1.x с IMEI: `CREATE TABLE`/`CREATE INDEX` `imei_*` идут до данных, триггеры `trg_sync_imei_*` — после данных, как триггеры v7 в загрузчике; для неё `fixtures_test` и `expectValidV7` ждут `schema_v7.sql` плюс эти операторы; `rich_imei.truth.json` пишет GENERATOR, перенесённый на сборку 1.x с IMEI. Случаи: строка прихода на 5 телефонов и продажа одного; приход одного и продажа двух; продажа, помеченная кассой со спешащими часами раньше прихода; регистрация, затем приход; продажа и её аннулирование; возврат; исправленный номер; заблокированная единица; списание; гарантийная замена; продажа с событием, аннулированная кассой 1.1.8; телефон из остатка без IMEI, чей IMEI записан при продаже, и его возврат. Фикстура появляется вместе с шагом: до шага 10а ни один уровень не удаляет `imei_*`, и повторный запуск уровня их ещё находит. (9) P6 проверяет и внешние ключи `imei_*`: висячая ссылка NOT NULL останавливает миграцию, как у таблиц v7. (10) Шаг 10а ставит ключ настроек организации `pos_phone_shop = 1` (по умолчанию 0; DB §5.0.10, в реестр Р‑33 — в G7a), если в файле есть строки `imei_units`. При переносе Э6 значение берётся из `phone_shop` подписки 1.x (`stores/{id}/subscription/current`), если оно там есть; дальше ключ меняет владелец в настройках | Ревью плана IMEI 1.x (2026‑12‑05), две проверки этой записи и окончательное правило 1.x (feature/imei ebfcbf6, 2026‑12‑06); DB §3.4.6, §3.4.6а; §4 «Повторный запуск уровня»; §6.2 |
| Р‑42 | Кэш статуса серийной единицы выводится из движений с `serial_unit_id` (DB §3.4.6), а движения 1.x связать с единицами нельзя (Р‑41 п. 4). Перевод товара на `tracking = serial` при миграции нарушил бы И‑4 на движениях v7 и `tracking_locked`, а телефоны на складе без записанного IMEI стали бы непродаваемыми (`serial_not_in_stock`). Проверка этой записи отвергла вывод статуса по связям строк документов с «начальной позицией» 1.x: время связи не определено, аннулирование документа 1.x в 2.0 не видно, начальная позиция расходится между кассами по LWW | (1) `products.tracking` остаётся `none`. Статус единицы такого товара выводится по журналу `serial_unit_events` по правилу 1.x как есть (DB §3.4.6а: порядок с рангом вида, пары сторно, начало с расхода после пар, регистрации, двойной приход и двойная продажа), а не по таблице движений DB §3.4.6. Писатели v8 ставят время события как 1.x (DB §3.4.6а «Время события»). Так же устроен кэш кодов маркировки (`marking_code_events`, ПР‑БД1‑12). Журнал синхронизируется (раздел `org`), строки только добавляются, id детерминированы, поэтому все устройства выводят одно и то же. Аннулирование и сторно — новые события, которые гасят свою пару; две продажи одной единицы дают конфликт `serial_double_sale`. По этому же выводу работает V20 при миграции и в `verifyAll` v8. (2) Порт 2.0 для товара с `tracking = none` пишет события `serial_unit_events` по тем же операциям, что 1.x (приход, продажа, аннулирование, возврат, списание, инвентаризация, гарантия), и не ставит `serial_unit_id` движениям и строкам документов. (3) Правило «IMEI обязателен» и поведение при IMEI, которого нет в реестре, — как в выпуске 1.x (ответ 1.x 2026‑12‑06). Неизвестный IMEI при продаже регистрирует единицу событием `inventory` +1 (`doc_type = legacy_manual`, `doc_id = doc_line_id` = id единицы, детерминированный id) и продаёт её событием `sale` −1 в одной транзакции. Сколько таких IMEI можно записать, решает `imeiRoomOf` 1.x как есть (в том числе превышение с аудитом `over_count` и отсутствие предела, когда остаток не учитывается или может уйти в минус); при отказе — `serial_not_in_stock`. «Добавить IMEI» к остатку пишет то же событие `inventory` +1. Возврат без возврата на склад — `return` +1 и `writeoff` −1, итог `written_off`. Подсказка «Сканируйте IMEI» для товара, похожего на телефон по названию, — при ключе `pos_phone_shop`. (4) Заменяет цель из договорённости 2026‑12‑05 «импорт ставит `tracking = serial`»; кода 1.x это не меняет. (5) Перевод товара на `tracking = serial` — Э8: исключение из `tracking_locked`. Как вывод статуса после перевода учитывает журнал до перевода (единицы не на складе не должны стать `unknown`) и как И‑4 обходит движения до перевода, решают ворота Э8 | DB §3.3.4, §3.4.6, §3.4.6а, §8.5 V20, ПР‑БД1‑12; INVENTORY_LOGIC И‑4, И‑5; ROADMAP §4.1 (2.0: «Касса работает как в 1.x») |
| Р‑43 | По ПР‑БД1‑15, SA §4.12 п. 1–3 и DB §6.9 п. 3 pull до головы и заморозку `stores/{id}` выполняет клиент 2.0 лидера над его файлом v7 до локальной миграции. 1.1.8 пропускала неизвестные ей сущности `imei_*` и сдвигала курсор. Выпуск 1.x с IMEI догружает их отдельно, но касса могла вернуться на 1.1.8 или перейти на 2.0 прямо с 1.1.8. Движок v8 эти сущности тоже пропускает | (1) Перед заморозкой инструмент переноса **всегда** догружает `imei_units`, затем `imei_events` чтением журнала по сущности (как 1.x), независимо от ключа догрузки 1.x. Если таблиц `imei_*` в файле нет, он сначала создаёт их по DDL выпуска 1.x. Догрузка читает только изменения этих двух сущностей, повтор безвреден (LWW). (2) Pull по протоколу 1 в файл v7 выполняет применитель v7 инструмента переноса (Э6, для всех сущностей v7). Он применяет и `imei_units`/`imei_events` по правилам 1.x: части, LWW, отложенные дочерние строки, пересчёт кэша 1.x. Движок v8 для этого не используется. (3) Заморозка — только после (1) и (2). (4) Тест Э6: изменение IMEI, отправленное кассой 1.x перед заморозкой, есть в снимке | DB ПР‑БД1‑15, §4.7 п. 5, §6.9 п. 3, §8.4; SA §4.12; ROADMAP §7 Э6 |

---

## 8. Ворота DEVELOPMENT_ROADMAP §3.2 «Э5»

| Находка | Суть | Как закрыта в Э5 | Гр. |
|---|---|---|---|
| XDOC‑11 | Таблицы доступа по §1.18 С‑9/С‑11/С‑12/С‑14 | `user_roles` без `all_branches`, `user_permission_overrides`, колонки `users` (`invite_status` вместо `status`), id шаблонов `v8:role:` | G2a |
| XDOC‑17 | Сущности «⚠ Нет в схеме» | Таблицы Прил. Б.1 созданы (§2 выше); Б.3 — ненормативны, не создаются; `budgets` — не принято | G2a–G9c |
| XDOC‑18 | Один `audit_log` | Состав DB §5.10.1, секунды, `actor_type`, `data_json`, цепочка хэшей | G2b |
| SEC‑7 | Неизменяемость аудита vs синхронизация | `firstWriteWinsTables = {audit_log}`, конфликт `audit_tamper`, триггеры `RAISE(ABORT)` на UPDATE/DELETE (исключение — `sync_flags.purging_partition`) | G2b |
| SEC‑14 | Верификатор PIN по ПР‑116 | Колонки `pin_algo`, `pin_iterations`, `pin_key_epoch`, `must_change`, `lock_level` в обеих таблицах ПИН; алгоритм с перцем — Э6 (Р‑8) | G2a |
| SYNC‑13 | Оборот клиента | Журнал `customer_ledger.account = turnover` (`purchase`, `void.purchase`, `purchase_return`); `total_spent`/`visits`/`last_visit_at` — кэши (`cachedColumns`), не LWW | G8 |
| STK‑5 | Количество строки в базовой единице | `sale_items.base_qty`, `goods_receipt_items.unit_factor`, движение = `qty × unit_factor`; при миграции `unit_factor = 1` | G4, G5, G7a |
| PRM‑14 | Одна модель персональных переопределений | `user_permission_overrides` (`limit`/`deny`); `PermissionResolver` читает её | G2a |
| COV‑02 | Блок «Кредит» CRM‑07/02 | `credit_mode` в редакторе и карточке клиента, без подписи «0 — без продажи в долг» | G8 |
| COV‑16 | Экран решений миграции и отчёт | ONB‑10: решения (товары без учёта, политика кредита, налоговый режим), ход, ошибка, отчёт (`import_jobs.kind = migration_report`) | G1b (движок, решения в `V8MigrationInputs`), G3/G4/G8 (применение решений), G10 (экран) |
| SUB‑5 | Поля биллинга и лицензии в схеме | `license_cache`, `usage_counters`, `remote_config_cache`, `entitlement_holds`, `org_features`; `organizations.primary_owner_user_id` | G2b |
| LEG‑10 | Перечень режимов налогообложения | Р‑13 | G1b |
| CMP‑10 | Сущности Прил. Б | §2 выше | G2a–G9c |
| CMP‑11 | `approval_decisions`, `staff_pin_credentials`, `pairing_throttle` | Первые две — таблицы G2a; `pairing_throttle` — облако Э6 (Р‑19) | G2a |
| CMP‑12 | Ключ `gift_card_adjustments` | `effectKey('gift_card_adjustments', id, kind, 1)` (BL/FIN) | G7b |
| CMP‑16 | GL документа заменяется целиком | `GlPostingService.repost` удаляет строки документа и вставляет заново в одной транзакции | G9c |
| Хвост №8 | Ключи миграции `cash_movements` | `'cash.' ‖ kind`, нога кассы `line_ref = 1`, встречная — 2 | G6 |
| Хвост №9 | `gift_card_adjustments.kind = reactivate` | Значение перечня, право `gift_cards.adjust`, правило GL 7130/2130 в реестре | G7b, G9c |
| Хвост №10 | `employee_ledger.kind = repayment` | Значение перечня; документ — `cash_movements` `pay_in` или `incomes` со счётом 2150 (писатель — Э12) | G8 |

### 8.1 Ревизия ворот (проверка полноты плана, 2026‑12‑01)

Проверка плана нашла пробелы в безопасности данных, промежуточных сборках, очереди неотправленного и несколько
нерешённых противоречий. Принятые замечания закрыты так: атомарная запись версии и защита от понижения — §4
«Защиты открытия», Р‑10, Р‑25; копия `pre-v8` не вытесняется — Р‑23; репетиция без побочных действий — §4
«Репетиция»; стабильный id организации — Р‑24; промежуточные сборки не мигрируют рабочие файлы — Р‑26; фатальные и
отчётные проверки — §6.1, Р‑35; висячие ссылки — P6, Р‑29; ключ SharedPreferences не удаляется — Р‑3; `verifyAll` v7
до миграции — P2a; ПР‑ИЛ‑28 — Р‑36; разницы новых смен — Р‑37; M11 части 2 — Р‑34; отметка строк v7 — Р‑27;
решения ONB‑10 в G3/G4 — §3, §4 шаги 4–5; SYS‑32 «требуется обновление» — Р‑40; id конфликтов — Р‑38; цепочка аудита
— Р‑30; `registers.price_list_id` — Р‑39; ключи §5.0.10 — Р‑33; аудит миграции в M12 — Р‑32; индексы в M1 — §4 шаг 1;
одна пересборка таблицы — правило в начале документа; `dp_writeoff_reason` без Flutter и с историей текстов — §5;
эквивалентность схемы — §6.2; детерминизм без часов — Р‑28; расширенная «истина v7» и фиксированное смещение — §6;
противоречие `credit_mode` старых и новых клиентов — Р‑17 и OQ‑E5‑25; строка `backups` в M2 — Р‑31. Разбиение групп
(G1a/G1b, G2a/G2b, G7a/G7b, G9a/G9b/G9c) — обозначения в начале документа. Отклонённые и частично принятые замечания с
причинами перечислены в плане Э5 (рабочий файл плана, раздел «Ревизия»).

---

## 9. Решения владельца этапа (по умолчанию)

| РВ | Вопрос | Принято по умолчанию в Э5 |
|---|---|---|
| РВ‑18 (1) | товары `track_stock = 0` | остаются без учёта остатков; ONB‑10 позволяет выбрать «услуга» / «включить учёт» по строкам |
| РВ‑18 (2) | `credit_mode` клиентов с лимитом 0 | правило DB §8.3 шаг 13 (Р‑17); выбор политики на ONB‑10, список изменившихся клиентов в отчёте; разница со значением для новых клиентов — вопрос владельцу (OQ‑E5‑25) |
| РВ‑18 (3) | режим налогообложения | из НДС v7 + баннер подтверждения владельцем при первом входе |
| РВ‑18 (4) | ограничение автономных баз | не ограничивать (Р‑6) |
| РВ‑16 | дата окончания бесплатного «Бизнеса» | `comp` без даты окончания |
| РВ‑37 | выгрузка аудита v7 | после удаления ПДн, при переносе в облако (Э6); в Э5 — только локально (Р‑15) |
| РВ‑42 | доход от прошлых сгораний сертификатов | не признаётся (Р‑14) |

Вопросы с выбранным вариантом записаны в `E5_OWNER_QUESTIONS.md` (публикуется последней группой Э5).
