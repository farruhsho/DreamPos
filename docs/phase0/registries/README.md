# Машиночитаемые реестры (DEVELOPMENT_ROADMAP §3.1, вход Э4)

Каждый файл — машиночитаемая форма одного реестра документов Phase Zero. Из них `tool/gen_registries.dart`
генерирует константы кода в `lib/core/registries/*.g.dart`; тесты `test/registries/` сверяют реестр с документами,
с сгенерированным кодом и с тем, что реально пишет `lib/`.

Формат — JSON, а не YAML (§3.1 «[ПРЕДЛОЖЕНИЕ] *.yaml»): `package:yaml` не прямая зависимость проекта, а новых
зависимостей Э4 не вводит; так же устроены `design/tokens.json` + `tool/gen_tokens.dart`.

| Файл | Реестр | Источник истины | Код |
|---|---|---|---|
| `effect_kinds.json` | формула ключа эффекта, типы документов, виды эффектов по журналам, 4 legacy‑вида | DB §1.1, §1.8–§1.9, §1.18 С‑1…С‑3, §5.0.3, §5.3.x, §5.5.6; BL §0.4.3; INV §1.4; SA ПР‑104 | `effect_kinds.g.dart`, API `lib/core/ids/effect_key.dart` |
| `error_codes.json` | ключи ошибок, номера `ERR‑Mxx‑nnn`, синонимы, legacy‑коды v7 | DB §1.17; BL §0.7.4 и таблицы модулей | `error_codes.g.dart`, фасад `lib/core/errors/codes.dart` |
| `audit_codes.json` | коды аудита, уровни, устаревшие синонимы, legacy‑коды v7 | UR §12.2–§12.3 | `audit_codes.g.dart` |
| `permissions.json` | каталог прав арендатора (192) + `self.*`, атрибуты, зависимости, только‑владелец, `Perm` v7 → ключи | UR §3, §3.25–§3.27, §10.2 | `permission_catalog.g.dart` |
| `role_templates.json` | восемь шаблонов ролей (код, ключ ARB имени, мин. длина ПИН, область назначения) с правами и лимитами по умолчанию матрицы §4; роли миграции «… (как в DreamPOS 1.x)» | UR §4.1–§4.8, §2.5, §10.4; DB §3.2.2–§3.2.3, §4.2 | `role_templates.g.dart`, модель `lib/core/access/role_model.dart` |
| `settings_keys.json` | ключи настроек: область (`org` / `branch` / `device`), значение по умолчанию, источник; префиксы локальных ключей устройства | DB §3.1.7, §5.0.10; E5_SCHEMA_FREEZE Р‑33 | `settings_keys.g.dart`, `isLocalSettingKey` (`lib/core/db/sync_tables.dart`) |
| `conflict_kinds.json` | виды `sync_conflicts.kind` и прежние имена | DB §5.10.7 | `conflict_kinds.g.dart` |
| `doc_statuses.json` | жизненный цикл документа, статусы v7 и v8 по таблицам, липкие/начальные/учётные | DB §1.8 и перечисления таблиц | `doc_statuses.g.dart` (`DdStatus` остаётся ручным, тест держит коды равными) |
| `gl_accounts.json` | засеваемый план счетов v1 | DB §5.6.1 (= FIN §3.1) | `gl_accounts.g.dart` (только за `build.posting_ek`) |
| `gl_rules.json` | коды правил проведения GL | FIN §3.3.3, DB §5.6.5 | `gl_rules.g.dart` (только за `build.posting_ek`) |

Правило округления (§3.1 строка 8, XDOC‑23 — «половина от нуля по модулю, знак после») — одно значение, отдельного
файла нет. Реестры строк 9–11 (горячие клавиши, размещение по разделам, облачная модель), платформенные права UR §9.2
и действия `platform_audit` — этапы Э6/Э9/Э14. Имена событий — реестр с Э3 (`lib/core/events/event_names.dart`,
`test/architecture/events_catalog_test.dart`).

## Как менять

1. Исправить документ‑источник (таблица выше).
2. Исправить JSON (значения хранятся в том же написании, что в документе; тексты для пользователя — только в ARB).
3. `dart run tool/gen_registries.dart` (CI: `--check`).
4. `flutter test test/registries` — тест сверки с документами покажет строку документа, если они разошлись.

Хранимые значения (коды аудита, виды конфликтов, статусы, виды журналов, legacy‑id эффектов, `BusinessException.code`)
меняются только вместе с миграцией данных; в Э4 ни одно значение, которое пишет v7, не меняется. Значения v7, которых
нет в каноне, перечислены в разделах `legacy` со списком мест (`sites`), где они допустимы; тест
`registry_usage_test.dart` не даёт им появиться в других местах.
