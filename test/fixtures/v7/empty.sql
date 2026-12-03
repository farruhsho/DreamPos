-- DreamPOS fixture «empty» (test/fixtures/v7/GENERATOR.dart.txt). Generated; do not edit.
-- Data only: load after the tables and indexes of schema_v7.sql, before its triggers (fixture_loader.dart).
INSERT INTO "settings" ("key", "value") VALUES ('store_name', 'Empty shop');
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
INSERT INTO "settings" ("key", "value") VALUES ('loyalty_enabled', '0');
INSERT INTO "settings" ("key", "value") VALUES ('loyalty_earn_percent', '2');
INSERT INTO "settings" ("key", "value") VALUES ('loyalty_max_redeem_percent', '50');
INSERT INTO "settings" ("key", "value") VALUES ('receipt_footer', 'Thank you!');
INSERT INTO "settings" ("key", "value") VALUES ('receipt_locale', 'ru');
INSERT INTO "settings" ("key", "value") VALUES ('demo_mode', '0');
INSERT INTO "settings" ("key", "value") VALUES ('login_pin_only', '0');
INSERT INTO "settings" ("key", "value") VALUES ('setup_done', '1');
INSERT INTO "users" ("id", "created_at", "updated_at", "deleted_at", "name", "phone", "role", "pin_hash", "pin_salt", "is_active", "max_discount_percent", "sales_plan", "commission_percent", "last_login_at", "failed_pin_attempts", "locked_until") VALUES ('bb0a9c33-920e-57f1-aff0-4efbf2fa89cd', 1793505601, 1793505601, NULL, 'Owner', NULL, 'owner', '5f87519eaae254c5320b54aab295f936c1cb4ddc4118454ba2f7f7fed0ddcab3', '8YMtKooPjhz8bQLkBwtWCw==', 1, 100.0, 0, 0.0, NULL, 0, NULL);
INSERT INTO "sync_flags" ("id", "applying") VALUES (1, 0);
DELETE FROM sqlite_sequence;
INSERT INTO sqlite_sequence (name, seq) VALUES ('sync_outbox', 20);
PRAGMA user_version = 7;
