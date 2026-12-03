-- DreamPOS fixture «orphan_notnull» (test/fixtures/v7/GENERATOR.dart.txt). Generated; do not edit.
-- Data only: load after the tables and indexes of schema_v7.sql, before its triggers (fixture_loader.dart).
INSERT INTO "settings" ("key", "value") VALUES ('store_name', 'Orphan');
INSERT INTO "settings" ("key", "value") VALUES ('store_address', 'Tashkent, Amir Temur 1');
INSERT INTO "settings" ("key", "value") VALUES ('store_phone', '+998 71 000 00 00');
INSERT INTO "settings" ("key", "value") VALUES ('store_tax_id', '301234567');
INSERT INTO "settings" ("key", "value") VALUES ('currency_code', 'UZS');
INSERT INTO "settings" ("key", "value") VALUES ('currency_symbol', 'so''m');
INSERT INTO "settings" ("key", "value") VALUES ('currency_decimals', '0');
INSERT INTO "settings" ("key", "value") VALUES ('currency_symbol_before', '0');
INSERT INTO "settings" ("key", "value") VALUES ('require_shift', '1');
INSERT INTO "settings" ("key", "value") VALUES ('allow_negative_stock', '0');
INSERT INTO "settings" ("key", "value") VALUES ('return_days', '14');
INSERT INTO "settings" ("key", "value") VALUES ('loyalty_enabled', '1');
INSERT INTO "settings" ("key", "value") VALUES ('loyalty_earn_percent', '2');
INSERT INTO "settings" ("key", "value") VALUES ('loyalty_max_redeem_percent', '50');
INSERT INTO "settings" ("key", "value") VALUES ('receipt_footer', 'Thank you!');
INSERT INTO "settings" ("key", "value") VALUES ('receipt_locale', 'ru');
INSERT INTO "settings" ("key", "value") VALUES ('demo_mode', '0');
INSERT INTO "settings" ("key", "value") VALUES ('login_pin_only', '0');
INSERT INTO "settings" ("key", "value") VALUES ('setup_done', '1');
INSERT INTO "products" ("id", "created_at", "updated_at", "deleted_at", "name", "sku", "barcode", "category_id", "unit", "price", "cost_price", "wholesale_price", "vat_percent", "track_stock", "allow_negative_stock", "stock_qty", "min_stock", "warranty_months", "is_active", "is_favorite", "description", "supplier_id") VALUES ('86c365d9-8ca1-5ade-ab74-da629081b644', 1793505602, 1793505602, NULL, 'Milk', NULL, NULL, NULL, 'pcs', 12000, 9000, NULL, 0.0, 1, 0, 0.0, 0.0, 0, 1, 0, NULL, NULL);
INSERT INTO "sale_items" ("id", "created_at", "updated_at", "deleted_at", "sale_id", "product_id", "product_name", "qty", "returned_qty", "unit_price", "unit_cost", "discount", "total", "vat_percent", "warranty_until") VALUES ('8facf1f3-9beb-5166-97a4-5d1fd7d4dd9f', 1793505602, 1793505602, NULL, '00000000-dead-4000-8000-000000000001', '86c365d9-8ca1-5ade-ab74-da629081b644', 'Milk', 1.0, 0.0, 12000, 0, 0, 12000, 0.0, NULL);
INSERT INTO "sync_flags" ("id", "applying") VALUES (1, 0);
DELETE FROM sqlite_sequence;
INSERT INTO sqlite_sequence (name, seq) VALUES ('sync_outbox', 20);
PRAGMA user_version = 7;
