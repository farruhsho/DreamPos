# SYSTEM_ARCHITECTURE — системная архитектура DREAM DEV Universal POS & ERP

**Дата:** 2026‑11‑27 · **Фаза:** Phase Zero · **Статус документа:** проект для утверждения владельцем
**Базовая версия кода:** DreamPOS, ветка `claude/dream-dev-phase-zero-125e21`, HEAD `33272df`, схема БД v7.

## Назначение

Документ описывает целевую техническую архитектуру платформы DREAM DEV Universal POS & ERP и путь эволюции к ней
от работающего приложения DreamPOS: контекст системы и внешние зависимости, архитектуру клиента (слои, Riverpod,
go_router, структура папок, границы модулей, пакет дизайн‑системы), офлайн‑first модель данных и движок проведения,
развитие синхронизации D‑025/D‑026 до разделов (partitions), облачную часть на Firebase (модель данных, правила
безопасности, Cloud Functions, работа без них на тарифе Spark, резидентность данных), архитектуру DREAM DEV Console,
лицензирование и офлайн‑льготу, слой оборудования и адаптеры интеграций, безопасность (модель угроз), наблюдаемость,
бюджеты производительности и пределы масштабирования, стратегию тестирования, окружения, CI, выпуск и обновление.
Раздел 12 — реестр предлагаемых архитектурных решений ПР‑100…ПР‑134.

Документ не повторяет схему таблиц (она в DATABASE_SCHEMA.md) и бизнес‑правила (BUSINESS_LOGIC.md, POS_WORKFLOWS.md,
INVENTORY_LOGIC.md, FINANCIAL_LOGIC.md); он задаёт, **где** и **как** эти правила исполняются.

## Связанные документы (docs/phase0/)

| Документ | Связь с этим документом |
|---|---|
| BUSINESS_LOGIC.md | правила проведения документов, тексты ошибок бизнес‑правил (здесь — механизм их исполнения) |
| COMPLETE_MODULE_MAP.md | модули M01–M25, владение таблицами; здесь — отображение модулей на папки и пакеты |
| USER_ROLES_AND_PERMISSIONS.md | каталог прав `модуль.действие`; здесь — где и как права проверяются (клиент, правила, функции) |
| USER_FLOWS.md | сквозные сценарии; здесь — офлайн‑матрица и онлайн‑зависимости |
| POS_WORKFLOWS.md | кассовые сценарии; здесь — бюджеты производительности кассы, оборудование, фискальная очередь |
| INVENTORY_LOGIC.md | склад; здесь — разделы склада, пересчёт кэшей, межфилиальные остатки |
| FINANCIAL_LOGIC.md | деньги и GL; здесь — где строится GL, закрытие периода |
| SUBSCRIPTION_LOGIC.md | тарифы и статусы; здесь — лицензионный токен, офлайн‑льгота, точки контроля лимитов |
| DATABASE_SCHEMA.md | таблицы (§1–§5), облачная модель Firestore (§6), индексы и объёмы (§7); здесь — краткая сводка облака и правила разделов |
| SYSTEM_ARCHITECTURE.md | этот документ |
| UI_UX_DESIGN_SYSTEM.md | токены и компоненты; здесь — пакет дизайн‑системы и его границы |
| COMPLETE_SCREEN_INVENTORY.md | экраны SCR‑…; здесь — дерево маршрутов по группам экранов |
| DESIGN_REVIEW.md | сводка рисков и дефектов; сюда попадают риски из §9 и §10 |
| DEVELOPMENT_ROADMAP.md | порядок работ; здесь — этапность архитектурных изменений (Spark → Blaze, v7 → v8, store‑log → partitions) |
| design/PICKER_SPEC.md | «Подбор товаров» SCR‑SYS‑48, SCR‑SYS‑49, SCR‑SYS‑50 (запрос владельца); здесь — платформа iOS (§2.1), транспорты сканирования на iOS (§8.3), классификатор QR товара и контекст документов (§8.6, ПР‑ПДБ‑09), бюджеты подбора (§10.5), сборка и выпуск iOS (§11.3–11.6) |

Внутренние источники: канон Phase Zero (`foundation/CANON.md`), отчёты as‑is и исследования R1–R7
(`foundation/R1_db_schema.md`, `R2_domain_services.md`, `R3_features_sales.md`, `R4_features_backoffice.md`,
`R5_sync_architecture.md`, `R6_market_regulatory.md`, `R7_saas_hardware.md` — все в `foundation/`; в тексте — «R5 §1.19»
и т. п.), `DECISIONS.md` (D‑001…D‑026),
`PROJECT_STATUS.md`, `docs/ARCHITECTURE.md`, `docs/specs/multi-register-sync.md`, `docs/specs/firebase-sync.md`,
`docs/SYNC_SETUP.md`, код `lib/`, `test/`, `firebase/`.

## Легенда

| Метка | Значение |
|---|---|
| **[ЕСТЬ]** | реализовано в коде (указан путь файла), проверено чтением кода |
| **[ЧАСТИЧНО]** | есть, но требует доработки (что именно — указано) |
| **[НОВОЕ]** | проектируется в Phase Zero, в коде отсутствует |
| **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** | требует согласия владельца (деньги, юридические вопросы, внешние сервисы, тарифы) — не считается принятым |
| **[УТОЧНИТЬ]** | факт не проверен (поставщик, юрист, документация провайдера) |
| **[ЦЕНА]** | цена не указывается до решения владельца / проверки прайса |
| **[ОЦЕНКА]** | инженерная оценка по указанным допущениям, не измерение |
| **[НЕ ПРОВЕРЕНО]** | спроектировано или есть в коде, но на настоящем устройстве (телефон, планшет, iPhone, сканер, принтер) не проверялось; работающим не считается (канон §16) |
| **ПР‑1xx** | предлагаемое архитектурное решение (реестр — §12); станет D‑записью после утверждения |

> ⚠ Вопрос к канону (нумерация ПР): канон задаёт «предлагаемые решения ПР‑27…», но 14 документов Phase Zero пишутся
> параллельно, и номера ПР неизбежно совпадут. Рекомендация: выделить каждому документу диапазон и вести сводный
> реестр в DEVELOPMENT_ROADMAP.md. В этом документе используется диапазон **ПР‑100…ПР‑134**, чтобы не пересекаться
> с документами, начинающими с ПР‑27.

## Содержание

0. Сводка
1. Контекст системы (C4: уровни 1–2)
2. Архитектура клиента DreamPOS
3. Офлайн‑first архитектура данных
4. Развитие синхронизации
5. Облачная архитектура (Firebase)
6. Архитектура DREAM DEV Console
7. Лицензирование и права по тарифу (entitlements)
8. Слой оборудования (HAL) и адаптеры интеграций
9. Безопасность
10. Наблюдаемость, производительность, пределы масштабирования
11. Тестирование, окружения, CI, выпуск и обновление
12. Реестр архитектурных решений ПР‑100…ПР‑134
13. Открытые вопросы и вопросы к канону

---

## 0. Сводка

1. **Офлайн‑first сохраняется полностью** (D‑002): источник истины — локальная SQLite (drift) на каждом устройстве,
   **один файл на организацию** (канон §2). Облако — журнал изменений и служебные документы, а не основная БД.
2. **Движок синхронизации D‑025 сохраняется** (триггеры → `sync_outbox` → полная строка → упорядоченный журнал →
   LWW по версии → кэши = Σ журналов → журнал конфликтов). Меняется адресация: один журнал магазина
   `stores/{id}/changes` → **разделы** `orgs/{org}/partitions/{org | branch_<id> | org_restricted}/changes` с отдельным
   счётчиком `seq` и курсором на устройстве (канон §3; третий вид `org_restricted` — зарплата, P‑8).
3. **Все бизнес‑эффекты пишет движок проведения** в одной транзакции SQLite с детерминированным `effect_id`
   (канон §5). Права и лимиты проверяет `PermissionGuard`: предварительно — в прикладном слое (`check`, для UI), а
   обязательно — **внутри транзакции проведения** (`require`, с погашением гранта согласования), а не только в UI
   (исправление дефекта канона §22.1; §2.3).
4. **Клиент — одно приложение DreamPOS с тремя режимами** (Касса / Бэк‑офис / Владелец‑мобильный) и тремя деревьями
   маршрутов `/pos`, `/app`, `/m`. **Console** — отдельное веб‑приложение в том же репозитории, без drift.
5. **Firebase остаётся облаком** (D‑026): Auth + Firestore (REST на клиенте), далее Cloud Functions (TypeScript),
   FCM, Storage, Hosting. Коммерческий запуск SaaS на Spark невозможен по квотам (оценка §4.11: один средний арендатор
   ≈ 155 тыс. чтений/сутки при лимите Spark 50 тыс. на весь проект) → переход на Blaze **[РЕШЕНИЕ ВЛАДЕЛЬЦА]**.
   До перехода работает подмножество функций (матрица §5.4), в т.ч. привязка устройств без функций (ПР‑114).
6. **Безопасность облака усиливается поэтапно:** собственная учётная запись у **каждой установки** приложения
   (касса, ПК бэк‑офиса, телефон владельца), привязанная к `device_id`, области филиалов и профилю (`pos` |
   `backoffice`); в разделы пишут **только** учётные записи устройств; чувствительные сущности (права, цены, настройки,
   счета, закрытие периода) правила принимают только от устройства `backoffice` с привязанным человеком; при применении
   каждый клиент **обнаруживает** (не блокирует) изменения от автора без права; асинхронный серверный валидатор (Blaze);
   персонал платформы не имеет прямого доступа к данным арендатора — только через журналируемый прокси в рамках сеанса
   поддержки.
7. **Лицензия** — подписанный токен JWS (Ed25519) с коротким сроком (14 дней), статусом подписки и сроком его
   действия (`status`, `status_until`), офлайн‑льготой 7 дней и защитой от перевода часов; до Blaze — неподписанный кэш
   (принять ли риск подделки на пилоте — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]**).
8. **Оборудование** — слой `lib/core/hardware/` с интерфейсами и транспортами (WinSpool RAW, TCP 9100, COM, Android
   USB/BT, SDK вендоров); интеграции (фискализация, оплаты, ЭСФ, маркировка, курсы, мессенджеры) — адаптеры за
   флагами функций (D‑014) с исходящими очередями по образцу `sync_outbox`.
9. **Данные в europe‑west3 (Франкфурт)** вероятно допустимы для арендаторов УЗ после поправок марта 2026 (R6 §A1.7),
   но **нужна юридическая проверка**; для Казахстана требуется локальное хранение → закладывается атрибут
   `data_region` организации (ПР‑132).
10. **Качество:** к 682 существующим тестам добавляются свойства движка проведения, тесты миграции v7→v8 на реальных
    файлах, тесты правил Firestore в эмуляторе (сейчас не запускались), тесты оборудования на симуляторах, CI
    (сейчас отсутствует), инсталлятор и автообновление Windows.

---

## 1. Контекст системы (C4: уровни 1–2)

### 1.1 Диаграмма контекста (C4 уровень 1)

```mermaid
flowchart LR
  classDef person fill:#08427b,color:#fff,stroke:#052e56
  classDef system fill:#1168bd,color:#fff,stroke:#0b4884
  classDef cloud fill:#438dd5,color:#fff,stroke:#2e6295
  classDef ext fill:#999999,color:#fff,stroke:#6b6b6b
  classDef hw fill:#6b8e23,color:#fff,stroke:#4b6319

  subgraph PEOPLE["Люди"]
    P1["Кассир / продавец<br/>(PIN на привязанной кассе)"]:::person
    P2["Владелец, управляющий,<br/>бухгалтер, кладовщик<br/>(облачная учётная запись)"]:::person
    P3["Покупатель<br/>(чек, экран покупателя, QR)"]:::person
    P4["Персонал DREAM DEV<br/>(platform_owner, admin, billing,<br/>support, analyst; 2FA)"]:::person
  end

  subgraph DD["DREAM DEV Universal POS и ERP"]
    A1["DreamPOS<br/>Flutter: Windows, Android<br/>режимы Касса / Бэк-офис / Владелец<br/>drift SQLite на организацию"]:::system
    A2["DREAM DEV Console<br/>Flutter Web<br/>Super Admin, только онлайн"]:::system
  end

  subgraph FB["Firebase / Google Cloud, europe-west3"]
    F1["Authentication<br/>(+ Identity Platform: 2FA)"]:::cloud
    F2["Cloud Firestore<br/>разделы журнала, членство,<br/>устройства, биллинг, платформа"]:::cloud
    F3["Cloud Functions<br/>лицензии, привязка, расписания,<br/>бот, вебхуки, агрегаты"]:::cloud
    F4["Cloud Messaging FCM<br/>push на телефон владельца"]:::cloud
    F5["Cloud Storage<br/>снимки разделов, бэкапы,<br/>диагностика, изображения"]:::cloud
    F6["Hosting<br/>Console, манифест обновлений"]:::cloud
  end

  subgraph EXT["Внешние системы"]
    E1["Фискальный провайдер УЗ<br/>UzKassa / E-POS / Multikassa / Rahmat<br/>→ ОФД"]:::ext
    E2["Платёжные провайдеры<br/>Payme, Click, Uzum, UzQR;<br/>банки-эквайеры Uzcard/Humo"]:::ext
    E3["Курсы валют<br/>ЦБ РУз, НБКР, НБК"]:::ext
    E4["Telegram Bot API"]:::ext
    E5["SMS-шлюз, e-mail"]:::ext
    E6["Операторы ЭСФ<br/>Didox, Faktura.uz"]:::ext
    E7["Маркировка Asl Belgisi<br/>через ОФД / провайдера"]:::ext
  end

  subgraph HW["Оборудование кассы"]
    H1["Чековый принтер ESC/POS,<br/>денежный ящик"]:::hw
    H2["Сканер ШК, весы,<br/>принтер этикеток"]:::hw
    H3["Экран покупателя,<br/>платёжный терминал,<br/>фискальный модуль"]:::hw
  end

  P1 --> A1
  P2 --> A1
  P3 -.-> H3
  P4 --> A2
  A1 -->|REST HTTPS, вход| F1
  A1 -->|REST HTTPS, push/pull журнала| F2
  A1 -->|callable HTTPS| F3
  A1 -->|загрузка снимков| F5
  F4 -->|push| A1
  A2 -->|SDK Web, MFA| F1
  A2 -->|чтение платформенных данных| F2
  A2 -->|все записи, режим B| F3
  A2 -.->|режим S: записи биллинга с platform_audit| F2
  F6 --> A2
  F3 --> F2
  F3 --> F4
  F3 --> F5
  F3 -->|бот, отчёты| E4
  F3 -->|сообщения| E5
  F3 -->|вебхуки оплат подписки| E2
  F3 -->|курсы| E3
  A1 -->|фискализация чека| E1
  E1 --> E7
  A1 -->|QR-оплата, статус| E2
  A1 -->|ЭСФ| E6
  A1 -->|USB, COM, LAN, BT| H1
  A1 --> H2
  A1 --> H3
```

### 1.2 Внешние системы и зависимости

| Система | Назначение | Кто вызывает | Протокол / способ | Нужен интернет | Статус | Решение |
|---|---|---|---|---|---|---|
| Firebase Authentication (Identity Toolkit, Secure Token) | вход владельца/сотрудников с облачной учётной записью, токены устройств | DreamPOS (REST), Console (SDK Web), Functions (Admin SDK) | HTTPS REST `accounts:signInWithPassword`, `accounts:signUp`, `token` (`lib/core/sync/firebase_transport.dart`) | да (первый вход, обновление токена) | [ЕСТЬ] e‑mail/пароль; [НОВОЕ] анонимные учётные записи устройств, TOTP | Identity Platform для 2FA и отключения самостоятельной регистрации — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** |
| Cloud Firestore | журнал изменений, членство, устройства, биллинг, платформенные данные, агрегаты | DreamPOS (REST), Console (SDK Web), Functions | REST v1: `beginTransaction`, `batchGet`, `commit`, `runQuery` | для синхронизации | [ЕСТЬ] модель `stores/{id}` (D‑026); [НОВОЕ] `orgs/{org}/partitions/…` | — |
| Cloud Functions | подписание лицензий, привязка устройств, расписания, Telegram‑бот, вебхуки, агрегаты, снимки | DreamPOS, Console, планировщик, Firestore‑триггеры | HTTPS callable, Firestore triggers, Cloud Scheduler | — | [НОВОЕ] | требует Blaze — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** |
| FCM | push на телефон владельца (согласования, алерты, «лицензия изменилась», «есть новые изменения») | Functions → Android‑клиент | FCM HTTP v1 | да | [НОВОЕ] | отправка только с сервера → Blaze |
| Cloud Storage | снимки разделов для новой кассы, зашифрованные бэкапы (опция), диагностические пакеты, изображения товаров | DreamPOS, Functions | HTTPS (подписанные URL ≤ 15 мин / `storage.rules` по членству; постоянные ссылки `getDownloadURL` для данных арендатора запрещены — пути и доступ §5.2 «Cloud Storage») | да | [НОВОЕ] | доступность бакета на Spark — [УТОЧНИТЬ] |
| Hosting | Console (Flutter Web), манифест обновлений `appcast.json` | браузер, апдейтер DreamPOS | HTTPS | да | [НОВОЕ] | — |
| Фискальный провайдер (UzKassa, EposKassa/E‑POS, Multikassa, Rahmat) | фискализация чеков, возвратов, X/Z через ОФД; проверка кодов маркировки | DreamPOS (касса) | REST провайдера или локальная программа провайдера на ПК кассы (E‑POS Communicator, R6 §A1.1) | зависит от провайдера [УТОЧНИТЬ] | [НОВОЕ], D‑014 | выбор провайдера — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]**; блокер релиза в УЗ (канон §21) |
| Платёжные провайдеры (Payme, Click, Uzum, UzQR/MUNIS) | QR‑оплата на кассе (динамический QR, статус), оплата подписки (вебхуки) | касса — DreamPOS; подписка — Functions | REST/JSON‑RPC провайдера | да | [НОВОЕ], D‑014 | **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** |
| Банки‑эквайеры (терминалы Uzcard/Humo) | оплата картой | касса | сейчас ручное подтверждение (D‑014); позже ECR‑протокол банка по договору | — | [ЕСТЬ] ручной ввод; [НОВОЕ] интеграция | **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** |
| Курсы валют (ЦБ РУз, НБКР, НБК) | `exchange_rates` с источником `cbu_uz`, `nbkr_kg`, `nbk_kz` (канон §9) | Functions (кэш в Firestore) или клиент напрямую | HTTPS, формат по источнику [УТОЧНИТЬ] | да | [НОВОЕ] | — |
| Telegram Bot API | ежедневные отчёты, алерты, привязка чата | Functions | HTTPS webhook | да | [НОВОЕ] | общий бот платформы — после Blaze |
| SMS‑шлюз, e‑mail | напоминания клиентам, счета, отчёты | Functions | API провайдера / SMTP | да | [НОВОЕ] | SMS — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** (канон §14) |
| Операторы ЭСФ (Didox, Faktura.uz) | исходящие ЭСФ оптовых продаж, входящие ЭСФ поставщиков → черновики приходов | DreamPOS (бэк‑офис) или Functions [УТОЧНИТЬ API операторов] | REST оператора, ЭЦП | да | [НОВОЕ] | **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** |
| Маркировка Asl Belgisi (CRPT Turon) | проверка кода DataMatrix до выдачи чека (с 01.03.2026) | касса через фискального провайдера/ОФД | по API провайдера [УТОЧНИТЬ] | **да** — без связи маркированный товар блокируется (канон §21) | [НОВОЕ] | — |
| Оборудование | печать, ящик, сканер, весы, этикетки, экран покупателя, терминал, ФМ | DreamPOS | USB, COM (вкл. BT‑SPP), LAN 9100, Android USB/BT, SDK вендоров | нет | [ЧАСТИЧНО]: PDF‑печать через диалог ОС (`lib/core/printing/receipt.dart:132` `Printing.layoutPdf`), HID‑сканер (`lib/features/pos/pos_screen.dart`) | «не проверено», пока не проверено физически (канон §16) |

### 1.3 Контейнеры (C4 уровень 2)

```mermaid
flowchart TB
  classDef app fill:#1168bd,color:#fff,stroke:#0b4884
  classDef store fill:#2f6f4f,color:#fff,stroke:#1d4532
  classDef cloud fill:#438dd5,color:#fff,stroke:#2e6295

  subgraph CLIENT["DreamPOS (одно устройство)"]
    UI["Презентация<br/>features: /pos, /app, /m"]:::app
    APPL["Прикладной слой<br/>use cases, права, лимиты,<br/>EntitlementService"]:::app
    DOM["Доменный слой<br/>движок проведения, цены,<br/>инварианты"]:::app
    DATA["Слой данных<br/>drift DAO, запросы, миграции"]:::app
    DB[("SQLite файл организации<br/>WAL, триггеры outbox")]:::store
    SYNC["Движок синхронизации<br/>разделы, курсоры, LWW, кэши"]:::app
    LIC["Лицензия<br/>проверка JWS, часы"]:::app
    HAL["HAL оборудования<br/>драйверы, транспорты"]:::app
    INT["Адаптеры интеграций<br/>фискал, оплаты, ЭСФ, маркировка"]:::app
    SEC[("ОС-хранилище секретов<br/>DPAPI / Android Keystore")]:::store
  end

  subgraph CONSOLE["DREAM DEV Console (браузер)"]
    CUI["Flutter Web UI"]:::app
    CSDK["FlutterFire Web SDK<br/>Auth, Firestore, Functions"]:::app
  end

  subgraph CLOUD["Firebase"]
    AUTH["Auth / Identity Platform"]:::cloud
    FS[("Firestore")]:::cloud
    FN["Cloud Functions TypeScript"]:::cloud
    ST[("Storage")]:::cloud
    MSG["FCM"]:::cloud
  end

  UI --> APPL --> DOM --> DATA --> DB
  APPL --> HAL
  APPL --> INT
  APPL --> LIC
  SYNC --> DATA
  SYNC -->|REST| FS
  SYNC -->|REST| AUTH
  LIC -->|callable| FN
  SYNC --> SEC
  LIC --> SEC
  SYNC -->|снимок| ST
  CUI --> CSDK
  CSDK --> AUTH
  CSDK -->|чтение| FS
  CSDK -->|записи| FN
  FN --> FS
  FN --> ST
  FN --> MSG
  MSG --> UI
```

---

## 2. Архитектура клиента DreamPOS

### 2.1 Приложения, точки входа и режимы

| Приложение | Точка входа | Платформы | Хранилище | Статус |
|---|---|---|---|---|
| DreamPOS | `lib/main.dart` | Windows (основная касса), Android планшет/телефон (D‑001) | drift SQLite, один файл на организацию | [ЕСТЬ] (один магазин); [НОВОЕ] режимы и организации |
| DreamPOS на iPhone | тот же `lib/main.dart`: та же сборка Flutter, отдельной точки входа нет | iOS (iPhone) — **[НОВОЕ, запрос владельца]** (PICKER_SPEC §2.4); iPad не заявлен | как на Android: drift SQLite, один файл на организацию в каталоге приложения | [НОВОЕ]; объём — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** РВ‑45; в линии 1.x — только подготовка проекта (ниже) |
| DREAM DEV Console | `apps/console/lib/main.dart` (отдельный пакет приложения в том же репозитории, ПР‑101) | Web (основная), desktop — опционально | без drift; только облако | [НОВОЕ] |

> ⚠ Вопрос к канону (§1 «одна кодовая база Flutter, разные точки входа»): Console нельзя собрать как вторую точку
> входа того же пакета без риска — пакет DreamPOS зависит от `sqlite3_flutter_libs`, `dart:io` (`lib/core/db/db_location.dart`,
> `lib/features/settings/backup_service.dart` и др., R5 §2.9) и нативных опций drift (`lib/core/db/database.dart:99-103`,
> только `native:`). Рекомендация: «одна кодовая база» = **один репозиторий (pub workspace)** с общими пакетами
> (`dd_core`, `dd_ui`, `dd_l10n`) и двумя пакетами приложений (`dreampos`, `console`). Это сохраняет смысл канона и
> исключает попадание drift/FFI в веб‑сборку (ПР‑101).

**iOS (iPhone) — новая платформа [НОВОЕ, запрос владельца].** Владелец попросил экран «Подбор товаров» SCR‑SYS‑48
для ПК, Android‑планшета и телефонов iOS и Android (PICKER_SPEC §0, §2.4). Объём iOS — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** РВ‑45
(реестр DEVELOPMENT_ROADMAP §12); до ответа на iOS ничего не обещается и не выпускается.

> ⚠ Вопрос к канону (§1 «DreamPOS (Windows — основная касса; Android планшет/телефон)», §16 «камера на Android»):
> канон знает только Windows и Android, iOS в нём нет. Канон в этом проходе не правится; вопрос — К‑11 (§13.1).

- **Рекомендуемый объём** (PICKER_SPEC §2.4 п. 1): подбор в документах (SCR‑SYS‑48), корзина консультанта
  SCR‑POS‑74, остатки, режим «Владелец (мобильный)» `/m`. Продажа с фискальным чеком на iPhone — только если
  фискальный провайдер поддерживает iOS [УТОЧНИТЬ у провайдера, канон §21]. iPad не заявлен.
- **Интерфейс** — тот же Flutter и Dream UI, что на Android (не Cupertino); раскладка телефона 390 px одна для Android и
  iOS (буква платформы P, COMPLETE_SCREEN_INVENTORY §0.4). Безопасные зоны (вырез, Dynamic Island, индикатор
  «домой») — `MediaQuery.paddingOf` / `SafeArea` по правилу UI_UX_DESIGN_SYSTEM §9.12 (ПР‑UI‑30); подбор — паттерн
  UI_UX_DESIGN_SYSTEM §8.12 (ПР‑UI‑29).
- **Что меняется в архитектуре:**

| Раздел | Для iOS |
|---|---|
| §1.2, §5 (Firebase) | iOS‑приложение в каждом проекте Firebase (test, prod); push на iPhone — через ключ APNs в проекте (получение токена без FlutterFire, D‑026, — [УТОЧНИТЬ]); фоновая работа iOS ограничена → синхронизация при открытом приложении |
| §3.1, §3.6 | файл БД — в каталоге приложения iOS; секреты — Keychain через `flutter_secure_storage` [УТОЧНИТЬ спайком]; идентификатор установки для привязки (AUTH‑10) после переустановки приложения — [УТОЧНИТЬ] |
| `Info.plist` | камера `NSCameraUsageDescription`, Bluetooth `NSBluetoothAlwaysUsageDescription`, локальная сеть для LAN‑принтеров `NSLocalNetworkUsageDescription`; манифест конфиденциальности; отказ в камере повторно не запрашивается — только «Открыть настройки» (PICKER_SPEC §9) |
| §8.3 | камера и Bluetooth‑HID‑сканер; принтеры — BLE и LAN; **нет** USB, COM, сканеров Sunmi/Zebra, второго экрана; весы — только весовые штрихкоды |
| §10.5 | наличие FTS5 в сборке iOS — [УТОЧНИТЬ]; эталонный iPhone не выбран |
| §11.3–11.6 | сборка только на macOS (Xcode), аккаунт разработчика Apple, подпись, TestFlight, проверка App Store; обновление только через App Store |
| §13.3 | облачные поля DATABASE_SCHEMA со списком платформ `windows`, `android` — дополнить `ios` (С‑13) |

**Состояние кода — [ЧАСТИЧНО] (линия 1.x, ветка `integrate/1.1`; в `main` нет).** Сделана только подготовка проекта
(4e48743): `ios/Podfile`, bundle id `uz.dreamdev.dreampos`, iOS 14.0, `Info.plist` с `NSCameraUsageDescription` и
`NSPhotoLibraryUsageDescription` (по‑русски, регион ru). В коде камера и блокировка по бездействию включены и для iOS;
фото накладной и OCR на iOS выключены. Сборки `.ipa` нет; docs/IOS.md: «на Windows iOS-сборка невозможна», «Ничего из
этого не проверено на устройстве». iPhone в линии 1.x обслуживается через браузер (веб‑версия, docs/WEB.md; ветка
`feature/web` → `integrate/1.1`), но «на настоящем iPhone ещё не проверено». В `main` каталог `ios/` — только шаблон
Flutter, без `Podfile`. Всё перечисленное — **[НЕ ПРОВЕРЕНО]** на устройстве. Bundle id iOS решением D‑020 не закреплён
(D‑020 называет только Windows и Android) — нужна новая D‑запись после РВ‑45.

**Режимы DreamPOS** (канон §1):

| Режим | Дерево маршрутов | Оболочка | Типичное устройство | Кто | Условие входа |
|---|---|---|---|---|---|
| Касса | `/pos/…` | полноэкранная, без бокового меню; верхняя строка: касса, смена, синхронизация, кассир | Windows ПК кассы, Android‑планшет | кассир, старший кассир, продавец | устройство привязано к кассе (`devices.register_id`), у пользователя `pos.sell` |
| Бэк‑офис | `/app/…` | боковое меню групп канона §18, верхняя строка с переключателем организации/филиала, Ctrl+K | Windows ПК, планшет ≥ 1024 px (брейкпоинты 600 / 1024 / 1440 — UI_UX_DESIGN_SYSTEM ПР‑UI‑05) | владелец, администратор, управляющий, бухгалтер, кладовщик | есть хотя бы одно право бэк‑офиса; запись документов бэк‑офиса — только на установке с профилем `backoffice` (§5.2); изменения прав, цен, настроек, счетов и закрытие периода — только при вошедшем на этой установке человеке с облачной учётной записью (§5.2, «привязка человека») |
| Владелец (мобильный) | `/m/…` | нижняя навигация — 5 вкладок (SCR‑MOB‑09): Сводка, Продажи, Склад, Согласования (счётчик), Ещё — маршруты `/m/summary`, `/m/sales`, `/m/stock`, `/m/approvals`, `/m/more` | Android‑телефон < 600 px | владелец, управляющий | облачная учётная запись; ширина < 600 px или выбор пользователя |

Переключение режима — пункт меню профиля («Перейти в бэк‑офис» / «Открыть кассу»), доступный только при наличии прав
обоих режимов. Дефект канона §22.14 («главная для владельца — касса») закрывается правилом выбора стартового режима
(§2.5, охранник G8). ПК кассы, на котором по PIN работает и бэк‑офис (типичный магазин с одним компьютером),
привязывается с профилем `backoffice` (§5.2): профиль задаёт, какие сущности установка может отправлять в облако, а
права конкретного сотрудника по‑прежнему проверяет прикладной слой. На установке с профилем `pos` пункты бэк‑офиса,
создающие документы, недоступны: «Эта касса привязана только для продаж. Документы бэк‑офиса оформляются на компьютере
бэк‑офиса или после перепривязки кассы с профилем «Касса и бэк‑офис»».

### 2.2 Слои и правила зависимостей

```mermaid
flowchart TB
  P["Презентация<br/>lib/features/module/ui<br/>виджеты, view-model провайдеры"]
  A["Прикладной слой<br/>lib/application/module<br/>use cases, CommandContext, PermissionGuard.check,<br/>EntitlementService, события после commit"]
  D["Доменный слой<br/>lib/domain/<br/>движок проведения, Poster по типам документов,<br/>PermissionGuard.require в транзакции,<br/>PricingEngine, правила, ошибки"]
  DA["Слой данных<br/>lib/data/<br/>drift таблицы, DAO, read-запросы, миграции"]
  S["Синхронизация<br/>lib/sync/"]
  I["Инфраструктура<br/>lib/core/hardware, lib/core/integrations,<br/>lib/platform: лицензия, телеметрия, обновления, секреты"]
  U["Дизайн-система<br/>lib/core/design (Dd*) → пакет dd_ui"]
  C["Ядро<br/>lib/core: деньги, id, часы, l10n, права (каталог)"]

  P --> A
  P --> U
  P -->|только read-запросы| DA
  A --> D
  A --> I
  D --> DA
  S --> DA
  P --> C
  A --> C
  D --> C
  DA --> C
  I --> C
```

| Слой | Ответственность | Может импортировать | Не может |
|---|---|---|---|
| Презентация (`features/<m>/ui`) | экраны, состояние формы, навигация, форматирование | `application/<m>`, read‑запросы `data/queries/<m>`, дизайн‑система `core/design` (этап 2 — `dd_ui`), `core` | писать в drift напрямую; вызывать `domain` в обход use case; обращаться к HAL/интеграциям |
| Прикладной (`application/<m>`) | сценарий команды: контекст, **предварительная проверка прав и лимитов** (`PermissionGuard.check`), лицензия, вызов движка проведения, публикация событий после commit, координация оборудования и интеграций | `domain`, `data` (через репозитории), `core/hardware`, `core/integrations`, `platform`, `core` | виджеты, `BuildContext` |
| Доменный (`domain`) | правила документов, расчёт эффектов, инварианты, цены; **обязательная проверка прав, лимита и гранта** `PermissionGuard.require` внутри транзакции проведения (`domain/access`, M03); чистый Dart + транзакция drift | `data` (репозитории/DAO), `core` | Flutter, HAL, сеть |
| Данные (`data`) | схема, DAO, запросы, миграции, кэши | `core` | бизнес‑правила |
| Синхронизация (`sync`) | outbox, разделы, push/pull, применение, пересчёт кэшей, конфликты | `data`, `core` | `domain` (применение изменений не проводит документы повторно — эффекты приходят готовыми строками) |
| Инфраструктура | драйверы, адаптеры, лицензия, телеметрия, секреты, апдейтер | `core` | `features` |

**Текущее состояние [ЧАСТИЧНО]:** слои `features / domain/services / core/db` есть (`docs/ARCHITECTURE.md`, D‑006, D‑007),
но прикладного слоя нет: экраны вызывают доменные сервисы напрямую, а справочники пишут в drift сами (правило 3
`docs/ARCHITECTURE.md`). `databaseProvider` используется в `lib/features` **152 раза в 43 файлах** (подсчёт `grep`
на HEAD). Права проверяются только в UI (`ref.watch(sessionProvider)!.can(Perm.x)`, правило 7), сервисы прав не
проверяют (R2 §0, канон §22.1). Целевое состояние достигается поэтапно (DEVELOPMENT_ROADMAP): сначала use cases для
документов с эффектами (продажа, возврат, аннулирование, смена, приход, перемещение, списание, инвентаризация,
оплаты), затем для справочников (чтобы лимиты тарифа, аудит и права действовали и на них).

### 2.3 Команды и прикладной слой

Каждое изменяющее действие — **команда** с `command_id` (UUID v7 — `newId()`, DATABASE_SCHEMA §1.18 С‑5; для команд
«создать и провести» это id документа; создаётся UI до первого нажатия и не меняется при повторе) и `CommandContext`:

```dart
/// lib/application/command_context.dart  [НОВОЕ]
class CommandContext {
  final String commandId;          // идемпотентность повторного нажатия
  final String actorUserId;        // локальный пользователь (PIN-сессия)
  final List<String> approvalRequestIds; // гранты согласования (D-018): id строк approval_requests, а не id
                                   // подтверждающего (USER_ROLES §6.2); перепроверяются и гасятся в PermissionGuard.require
  final String deviceId;           // устройство (облачная идентичность)
  final String? branchId;          // филиал кассы / выбранный в бэк-офисе
  final String? registerId;        // касса (режим Касса)
  final String? shiftId;           // открытая смена кассы
  final PermissionSet permissions; // вычислено из user_roles + roles (область филиалов)
  final Entitlements entitlements; // из лицензии (§7)
  final TrustedClock clock;        // локальное время + защита от перевода назад (§7.5)
}
```

Порядок исполнения команды (единый для всех use cases):

1. `PermissionGuard.check(actor, 'stock.writeoff', amountBase: …)` — **предварительная** проверка права и
   параметра‑лимита (канон §10) вне транзакции, только для UI и диалога согласования; не гарантия (USER_ROLES_AND_PERMISSIONS
   §11.2, COMPLETE_MODULE_MAP §5.1 шаг 2). Результат `Allowed | NeedsApproval | Denied`; `NeedsApproval` → запрос PIN
   менеджера на месте (D‑018) или удалённый `approval_requests`, после чего команда повторяется с `approvalRequestIds`.
   Единственное имя компонента во всех документах — `PermissionGuard` (`lib/domain/access/`, модуль M03; прежнее имя
   этого документа `Authorizer` отменено — самопроверка р.1 PRM‑13).
2. `EntitlementService.check(ctx, feature/limit)` — модуль и лимит тарифа (§7), так же предварительно.
3. `PostingEngine.post(doc, ctx)` — одна транзакция drift (§3.3). **Первым шагом внутри транзакции** — обязательные
   стражи: `PermissionGuard.require(actor, key, amountBase: …, approvalRequestId: …, docType: …, docId: …)` заново
   проверяет право, лимит и действительность гранта и **гасит** грант строкой `approval_consumptions` в этой же
   транзакции; затем `EntitlementService.require`, страж периода и смены (иначе роль, грант или подписка могли
   измениться между проверкой и записью — синхронизация, повторное нажатие). Отказ — `BusinessException` с кодом
   `no_permission` / `approval_required` / `approval_invalid` (§3.3). Подтверждение менеджера **перепроверяется**:
   активен, не удалён, имеет право и лимит в филиале операции, PIN проверен для этого запроса (дефекты R2 §13.A.8–9).
4. После commit — публикация `DomainEvent` (`SaleCompleted`, `ShiftClosed`, `StockBelowMin`, …) во внутреннюю шину
   (`StreamController.broadcast` в провайдере); подписчики: `HardwareCoordinator` (печать, ящик, экран покупателя),
   `FiscalQueue`, движок уведомлений (`lib/features/notifications/notification_engine.dart` [ЕСТЬ], запуск каждые
   10 мин, строка 247), телеметрия. **Сбой подписчика не откатывает документ.**

Ошибки — `BusinessException(message, {code})` [ЕСТЬ] (`lib/domain/errors.dart:3-9`). Целевое изменение: исключение
несёт `code` + `args`, текст строится в презентации из ARB (сейчас текст формируется через `L.current` в момент
броска — на языке устройства, где произошла ошибка). Сводный каталог кодов — BUSINESS_LOGIC.md; коды уровня
архитектуры приведены в §3.3.

### 2.4 Соглашения Riverpod (граф провайдеров)

Текущее [ЕСТЬ]: Riverpod 3 (`flutter_riverpod ^3.3.2`), ручные провайдеры без кодогенерации, все ядровые — в
`lib/core/providers.dart` (`databaseProvider` переопределяется в `main()`, сервисы — `Provider((ref) => XService(db))`,
`syncStatusProvider` — `NotifierProvider`, `settingsProvider` — `StreamProvider`, `sessionProvider` —
`NotifierProvider<SessionNotifier, Session?>`, `routerRefreshProvider` связывает сессию и go_router).

```mermaid
flowchart TB
  subgraph ROOT["Корневой контейнер приложения"]
    REG["orgRegistryProvider<br/>список файлов организаций"]
    ACT["activeOrgProvider"]
    UIL["uiLocaleProvider"]
  end
  subgraph ORG["Контейнер организации (пересоздаётся при смене организации)"]
    DBP["databaseProvider<br/>AppDatabase файла организации"]
    CLK["clockProvider<br/>TrustedClock"]
    LICP["licenseProvider"]
    SESS["sessionProvider"]
    DEV["deviceProvider<br/>устройство, касса, филиал"]
    CTX["commandContextProvider"]
    REPO["Репозитории и read-запросы<br/>catalogQueriesProvider, …"]
    SVC["Доменные сервисы<br/>postingEngineProvider, pricingProvider"]
    UC["Use cases<br/>checkoutUseCaseProvider, …"]
    SYN["syncServiceProvider<br/>syncStatusProvider"]
    HWP["hardwareProvider"]
    VM["View-model провайдеры экранов<br/>autoDispose"]
  end
  ACT --> DBP
  DBP --> REPO
  DBP --> SVC
  DBP --> SYN
  SESS --> CTX
  DEV --> CTX
  LICP --> CTX
  CLK --> CTX
  CTX --> UC
  SVC --> UC
  REPO --> VM
  UC --> VM
  HWP --> UC
```

Правила (обязательные для новых модулей):

| # | Правило | Обоснование |
|---|---|---|
| RP‑1 | Тип провайдера по слою: данные — `Provider<XQueries>`/`Provider<XRepository>`; домен — `Provider<XService>`; прикладной — `Provider<XUseCase>`; презентация — `NotifierProvider`/`AsyncNotifierProvider`/`StreamProvider` (с `.autoDispose` для экранов) | предсказуемый граф, простые переопределения в тестах |
| RP‑2 | Провайдеры модуля — в `features/<m>/providers.dart` и `application/<m>/providers.dart`; ядровые — в `lib/core/providers/` (разбить текущий `lib/core/providers.dart` по темам: db, session, sync, settings, l10n) | границы модулей |
| RP‑3 | **Смена организации = новый `ProviderContainer`** (`UncontrolledProviderScope`) для поддерева организации: закрыть `AppDatabase`, остановить синхронизацию и HAL, создать контейнер с новым `databaseProvider`. Никаких `ref.invalidate` по одному провайдеру | гарантирует, что ни один кэш/стрим не покажет данные чужой организации (канон §2) |
| RP‑4 | Нет глобальных статических состояний бизнес‑данных. `Money.currency` (`lib/core/money.dart:49`, устанавливается в `lib/main.dart:19` и в `settingsProvider`) заменяется `baseCurrencyProvider` и валютой в каждом денежном значении (мультивалютность канона §9). `L.current`/`L.receipt` остаются только для текстов, а не для данных | мультивалютность и мультиорганизация |
| RP‑5 | Списки — `drift .watch()` через `StreamProvider.family` с параметром‑record фильтра; постраничная загрузка для таблиц > 1 000 строк | производительность бэк‑офиса (§10.5) |
| RP‑6 | В `build` — только `ref.watch`; в обработчиках — `ref.read`; побочные эффекты (тосты, навигация) — `ref.listen` | стандарт Riverpod 3 |
| RP‑7 | `commandContextProvider` — единственный способ получить контекст команды; UI не собирает его сам | права проверяются одинаково |
| RP‑8 | Тесты переопределяют `databaseProvider` (память, `test/helpers.dart` `memoryDb()` [ЕСТЬ]), `syncTransportFactoryProvider` [ЕСТЬ], `clockProvider`, `hardwareProvider` (симуляторы, §8.7), `licenseProvider` | детерминированные тесты |
| RP‑9 | Кодогенерация `riverpod_generator` не вводится (текущий стиль — ручной; смешение стилей ухудшает читаемость) | консистентность |
| RP‑10 | Фоновые движки (синхронизация, уведомления, авто‑бэкап `lib/app/background_jobs.dart`, фискальная очередь, телеметрия) — `Provider<void>`, запускаемые оболочкой организации, с `ref.onDispose` для остановки таймеров | корректная остановка при смене организации |

### 2.5 Маршрутизация go_router

**Текущее [ЕСТЬ]** (`lib/app/router.dart`): `initialLocation: '/login'`; плоский `ShellRoute` из 14 маршрутов
(`/dashboard /pos /sales /shifts /products /inventory /purchasing /customers /marketing /warranty /reports /staff
/settings /notifications`), `NoTransitionPage`; охранник по `navItems` (`loc.startsWith(n.path) && !session.can(n.perm)`);
`homeFor()` отправляет любого с `Perm.sell` на `/pos`; нет маршрутов сущностей (`/products/:id`), `/notifications` без
проверки прав (R4 §1.1).

**Целевая структура [НОВОЕ]:**

```text
/boot                                   заставка; конвейер охранников G1–G9
/orgs                                   выбор организации (если на устройстве > 1 файла)        SCR-AUTH-*
/auth/sign-in | /auth/sign-up | /auth/pair | /auth/pin | /auth/locked                         SCR-AUTH-*
/onboarding/:step                       мастер организации / бизнес-профиль (сейчас /setup)     SCR-ONB-*
/blocked/:reason                        license_suspended | license_archived | clock_rollback   SCR-SYS-*
                                        (min_version и maintenance — не экран блокировки, а окно/баннер, §11.6)
/pos                                    РЕЖИМ КАССА, без бокового меню                          SCR-POS-*
  /pos/return?receipt=…                 возврат / обмен
  /pos/shift                            открыть / X / закрыть смену, внесение / выплата
  /pos/parked                           отложенные чеки
  /pos/consult                          корзина продавца‑консультанта без оплаты (ПР‑213)        SCR-POS-74
/app                                    РЕЖИМ БЭК-ОФИС, ShellRoute с боковым меню (канон §18)
  /app/dashboard                                                                          SCR-DASH-*
  /app/sales/receipts[/:id] | returns[/:id] | orders[/:id] | shifts[/:id]                    SCR-POS-*, SCR-CRM-*
  /app/catalog/products[/:id] | prices | revaluations[/:id] | labels                        SCR-CAT-*
  /app/stock/balances | receipts[/:id] | transfers[/:id] | counts[/:id] | writeoffs[/:id]  SCR-STK-*
  /app/purchasing/orders[/:id] | suppliers[/:id] | returns[/:id]                            SCR-PUR-*
  /app/customers[/:id] | debts | loyalty | promotions[/:id] | gift-cards[/:id]               SCR-CRM-*, SCR-LOY-*
  /app/finance/overview | accounts[/:id] | operations | transfers[/:id] | income-expense | currencies | pnl | cashflow   SCR-FIN-*
  /app/staff/employees[/:id] | roles[/:id] | timesheets | payroll[/:id] | audit             SCR-STF-*
  /app/analytics/:report                                                                   SCR-ANL-*
  /app/service/warranty[/:id] | repairs[/:id]                                              SCR-SRV-*
  /app/settings/:section | /app/settings/subscription | /app/sync/conflicts                 SCR-SET-*
  /app/notifications                                                                       SCR-SYS-*
/m                                      РЕЖИМ ВЛАДЕЛЕЦ, StatefulShellRoute.indexedStack (5 вкладок)  SCR-MOB-*
  /m/summary | /m/sales | /m/stock | /m/approvals[/:id] | /m/more (уведомления, смены, финансы, настройки, бэк‑офис;
                                        вкладки — SCR-MOB-09: Сводка, Продажи, Склад, Согласования, Ещё)
```

Точные идентификаторы экранов — COMPLETE_SCREEN_INVENTORY.md; здесь указаны группы канона §19.

**Метаданные маршрута** (одна таблица на всё приложение, заменяет `navItems` из `lib/app/nav.dart`):

```dart
class RouteMeta {          // [НОВОЕ] lib/app/routes.dart
  final String path;       // '/app/stock/transfers/:id'
  final String module;     // 'M06'
  final String screenGroup;// 'SCR-STK'
  final String? permission;// 'stock.transfer' (null = любой вошедший)
  final String? feature;   // модуль тарифа, например 'module.multi_warehouse'
  final Set<AppMode> modes;// {AppMode.backOffice}
  final bool needsOnline;  // экран работает только онлайн (Console-подобные, подписка)
}
```

Её используют: охранник прав, боковое меню, палитра команд Ctrl+K, хлебные крошки, телеметрия просмотров экранов.

**Конвейер охранников** (порядок важен; каждый — чистая функция состояния):

| # | Охранник | Условие | Переход |
|---|---|---|---|
| G1 | загрузка | реестр организаций / БД / лицензия ещё грузятся | остаться на `/boot` |
| G2 | организация | нет активной организации, файлов > 1 | `/orgs`; файлов нет → `/onboarding/start` |
| G3 | минимальная версия | `app_version < min_app_version` из `app_config/global` или лицензии | **без перехода**: синхронизация останавливается; при закрытой смене — окно «Нужно обновление» с кнопками «Обновить сейчас» и «Продолжить без синхронизации», при открытой — баннер; продажи и открытие смены офлайн не блокируются (§11.6, ПР‑131) |
| G4 | лицензия | состояние клиента (§7.3): «Приостановлен», «Отменён», «Архив» | «Приостановлен»/«Отменён»: переход `/pos/*` → `/blocked/license_suspended` **только при пустой корзине и закрытом диалоге оплаты** (начатый чек завершается полностью — SUBSCRIPTION_LOGIC §6.6, ПР‑СУБ‑08); экран блокировки кассы (SCR‑POS‑55) с кнопками «X‑отчёт», «Z‑отчёт», «Закрыть смену», «Инкассация», «Повторить фискализацию» — для смены, открытой до смены статуса; бэк‑офис — только чтение и экспорт с баннером; «Архив»: всё → `/blocked/license_archived` (с тем же откладыванием до пустой корзины; на экране — только закрытие ранее открытой смены и экспорт); «Ограничен» — без перехода, бэк‑офис только для чтения (кроме смен/продаж/возвратов) |
| G5 | часы | обнаружен перевод часов назад (§7.5) и нет открытой смены | `/blocked/clock_rollback` |
| G6 | настройка | `setup_done != '1'` (как сейчас, `lib/app/router.dart:47-49`) | `/onboarding/…` |
| G7 | сессия | нет PIN‑сессии | `/auth/pin` (сейчас `/login`) |
| G8 | стартовый режим (+ ПР‑213) | вход в `/` | если у пользователя роль‑шаблон — режим по умолчанию из USER_ROLES_AND_PERMISSIONS §4.1: `owner`/`admin`/`branch_manager` → `/app/dashboard`; `senior_cashier`/`cashier` → `/pos` (на привязанной кассе; на установке без кассы — `/app/dashboard`); `sales_consultant` → `/pos/consult`; `storekeeper` → `/app/stock/balances`; `accountant` → `/app/finance/overview` (при нескольких ролях — первая по порядку таблицы §4.1). Пользовательские роли — прежнее правило: касса привязана, есть `pos.sell` и нет прав бэк‑офиса → `/pos`; иначе `/app/dashboard`. Ширина < 600 и облачная учётная запись → `/m/summary`, **когда модуль MOB включён** (экраны SCR‑MOB — P1); до этого — `/app/dashboard` в телефонной раскладке. Владелец попадает в обзор, а не в кассу |
| G9 | права и тариф | `RouteMeta.permission` нет в `PermissionSet` (с учётом филиала) или модуль не входит в тариф | переход по цепочке запасных экранов `/app/dashboard` (`reports.view`) → `/app/stock/balances` (`stock.view`) → `/app/catalog/products` (`catalog.view`) → `/app/notifications` (`self.notifications`, есть у всех) — первый доступный; **никогда не перенаправлять на текущий маршрут** (защита от цикла) + тост «Недостаточно прав: {право}» / «Модуль не входит в тариф {план}» |

Совместимость: старые пути (`/dashboard`, `/products`, `/sales?receipt=…`, `/warranty?receipt=…`) перенаправляются на
новые, чтобы не сломать ссылки из уведомлений (`notifications.ref_type/ref_id`). `StatefulShellRoute.indexedStack`
применяется только в `/m` (5 вкладок); в `/app` — обычный `ShellRoute` (разделов много, держать все стеки в памяти
дорого).

### 2.6 Структура папок: текущая и целевая

**Текущая [ЕСТЬ]** (проверено `find lib -type d`):

```text
lib/
  main.dart
  app/            app.dart, background_jobs.dart, nav.dart, router.dart, shell.dart
  core/           doc_number.dart, money.dart, permissions.dart, providers.dart, theme.dart
    db/           tables.dart, database.dart (+.g.dart), db_location.dart, demo_seed.dart, sql_functions.dart
    printing/     receipt.dart, gift_receipt.dart, pdf_fonts.dart
    security/     pin.dart
    sync/         sync_tables.dart, sync_service.dart, transport.dart, firebase_transport.dart, aggregates.dart, conflict_text.dart
    widgets/      widgets.dart, pin_pad.dart, pickers.dart, language_picker.dart
  domain/         errors.dart, pricing.dart
    services/     auth, customer, gift_card, receipt, sale, shift, stock, supplier (_service.dart)
  features/       auth, customers, dashboard, inventory, marketing, notifications, pos(+widgets), products,
                  purchasing, reports(data, tabs, widgets), sales, settings(sections), shifts, staff, warranty
  l10n/           gen/ (сгенерировано), src/<module>/<lang>.arb
```

**Целевая [НОВОЕ]** (этап 1 — внутри пакета приложения; этап 2 — вынос общих пакетов, ПР‑101):

```text
repo/
  pubspec.yaml                         pub workspace
  apps/
    dreampos/                          (текущий корень переезжает сюда на этапе 2)
      lib/
        main.dart
        bootstrap/                     восстановление бэкапа, реестр организаций, открытие БД, загрузка лицензии
        app/                           routes.dart (RouteMeta), router.dart, guards.dart, shells/{pos,backoffice,mobile}_shell.dart
        application/<module>/          use cases, providers.dart; events/ (DomainEvent bus)
        domain/
          access/                      permission_guard.dart (PermissionGuard: check / require), permission_resolver.dart — M03
          posting/                     posting_engine.dart, effects.dart, period_locks.dart, posters/<doc_type>_poster.dart
          pricing/                     pricing.dart [ЕСТЬ, перенос]
          <module>/                    доменные правила и сервисы модуля (sale, return, shift, stock, finance, …)
          errors.dart
        data/
          db/                          database.dart, tables/<module>.dart (разбиение tables.dart), sql_functions.dart
          migrations/                  v8_*.dart, тестовые фикстуры схем (drift schema dumps)
          queries/<module>/            read-запросы для экранов
        sync/                          engine/, partitions/, transport/ (firebase_transport), aggregates/, conflicts/
        core/
          hardware/                    интерфейсы, транспорты, драйверы, симуляторы (канон §16)
          integrations/                fiscal/, payments/, einvoice/, marking/, rates/, messaging/
          design/                      дизайн-система этапа 1: токены, тема, компоненты с префиксом Dd* (§2.8)
          money.dart, ids.dart, clock.dart, doc_number.dart, permissions/ (каталог прав)
        platform/                      license/, entitlements/, telemetry/, updater/, secure_storage/, org_registry/
        features/<module>/             ui/, providers.dart (только презентация)
        l10n/
    console/
      lib/main.dart, app/, features/<area>/, data/ (Firestore SDK, callable-клиенты)
  packages/
    dd_core/                           деньги, id, часы, Result, коды ошибок — чистый Dart
    dd_ui/                             дизайн-система (токены, тема, компоненты) — только Flutter
    dd_l10n/                           ARB и сгенерированные локализации (общие строки)
    dd_contracts/                      JSON-схемы облачных документов, формат лицензии, тестовые векторы
  functions/                           Cloud Functions (TypeScript), тесты эмулятора
  firebase/                            firestore.rules, storage.rules, firestore.indexes.json, rules-tests/
  tool/                                l10n_merge, l10n_check [ЕСТЬ], check_imports (новый), schema_dump
```

### 2.7 Границы модулей

Каждый модуль M01–M25 владеет своими таблицами (единственный писатель — его сервис; распределение — COMPLETE_MODULE_MAP.md)
и предоставляет другим модулям только: (1) read‑запросы `data/queries/<m>`, (2) use cases `application/<m>`, (3) доменные
события. Межмодульные эффекты (продажа меняет склад, деньги, долги, бонусы, GL) создаются **только движком проведения**
по правилам типа документа, а не прямыми вызовами сервисов другого модуля.

| Модуль | Папки features (сейчас → цель) | Доменные сервисы (сейчас → цель) |
|---|---|---|
| M01 Платформа и арендаторы | — → `features/org`, `platform/org_registry` | — → `domain/org` |
| M02 Бизнес‑профили и настройка | `features/auth/setup_*` → `features/onboarding` | — → `domain/onboarding` (шаблоны профилей) |
| M03 Пользователи, роли, вход, согласования | `features/auth`, `features/staff` (часть) → `features/auth`, `features/access` | `auth_service.dart` → `domain/access` |
| M04 Каталог | `features/products` → `features/catalog` | — (запись drift из UI) → `domain/catalog` |
| M05 Штрихкоды, этикетки, маркировка | `features/products/price_labels.dart` → `features/labels` | — → `domain/barcodes`, `core/integrations/marking` |
| M06 Склад | `features/inventory` → `features/stock` | `stock_service.dart` → `domain/stock` |
| M07 Закупки | `features/purchasing` | `receipt_service.dart`, `supplier_service.dart` → `domain/purchasing` |
| M08 Касса | `features/pos` | `sale_service.dart` (checkout) → `domain/sales` |
| M09 Возвраты, обмены, аннулирование | `features/sales` | `sale_service.dart` (return/void) → `domain/returns` |
| M10 Клиенты и CRM | `features/customers` | `customer_service.dart` → `domain/crm` |
| M11 Акции, лояльность, сертификаты | `features/marketing` | `pricing.dart`, `gift_card_service.dart` → `domain/pricing`, `domain/loyalty` |
| M12 Долги, кредит, рассрочка | `features/customers` (долги) → `features/credit` | `customer_service.dart` → `domain/credit` |
| M13 Финансы | — → `features/finance` | — → `domain/finance` |
| M14 Смены и кассовая дисциплина | `features/shifts` | `shift_service.dart` → `domain/shifts` |
| M15 Себестоимость, GL, закрытие периода | — → `features/accounting` | — → `domain/posting`, `domain/gl` |
| M16 Персонал | `features/staff` | — → `domain/staff` |
| M17 Отчёты и аналитика | `features/reports`, `features/dashboard` | — (SQL в `reports/data`) → `data/queries/reports` |
| M18 Уведомления и автоматизация | `features/notifications` | `notification_engine.dart` → `application/notifications` |
| M19 Подписки и биллинг арендатора | — → `features/subscription` | — → `platform/license`, `platform/entitlements` |
| M20 DREAM DEV Console | — → `apps/console` | — → `functions/` |
| M21 Интеграции и оборудование | `features/settings/sections/devices_section.dart` → `features/devices` | — → `core/hardware`, `core/integrations` |
| M22 Данные: синхронизация, бэкап, импорт/экспорт, аудит | `features/settings` (sync, data, backup) | `core/sync/*`, `backup_service.dart` → `sync/`, `platform/backup` |
| M23 Гарантия и сервис | `features/warranty` → `features/service` | `warranty_repository.dart` → `domain/service` |
| M24 Заказы клиентов, резервы | — → `features/orders` | — → `domain/orders` |
| M25 Налоги и фискализация | — → `features/fiscal` | — → `domain/tax`, `core/integrations/fiscal` |

**Контроль границ:** `tool/check_imports.dart` (по образцу `tool/l10n_check.dart`, без новых зависимостей) — в CI
проверяет таблицу «кто кого импортирует» из §2.2 и запрет импорта `features/<a>` из `features/<b>`. Нарушение
допускается только списком исключений с комментарием и сроком.

### 2.8 Пакет дизайн‑системы

**Текущее [ЕСТЬ]:** токены в `lib/core/theme.dart` — `AppColors` (brand `#4338CA`, success, warning, danger, info),
`AppFonts` (Roboto, RobotoMono, D‑016; заменяются на Onest + IBM Plex Mono по D‑028, РВ‑15), `Gap` (4/8/12/16/24/32), `Breakpoints` (600/1000/1400; цель — 600/1024/1440, ПР‑UI‑05), `buildTheme()` на M3 seed;
компоненты в `lib/core/widgets/widgets.dart` (PageScaffold, EmptyState, AsyncView, MoneyField, StatCard, SectionCard,
confirm/promptText, тосты), `pin_pad.dart`, `pickers.dart`. Параллельные компоненты (StatCard/KpiTile, 3 стиля таблиц,
2 стиля фильтров — R4 §2.3).

**Целевое [НОВОЕ]:** этап 1 — папка `lib/core/design/` с префиксом имён `Dd*` (`DdTokens`, `DdTheme`, `DdButton`, …;
UI_UX_DESIGN_SYSTEM ПР‑UI‑03) и теми же правилами импорта; этап 2 — пакет `packages/dd_ui`, когда начинается Console:

| Часть | Содержимое | Правило |
|---|---|---|
| `tokens/` | цвет (семантические роли, светлая/тёмная), типографика, отступы, радиусы, тени, длительности анимаций, **плотность**: `desktop` (бэк‑офис с мышью), `touch` (сенсорный бэк‑офис: планшет), `pos` (касса) — UI_UX_DESIGN_SYSTEM §5.2, ПР‑UI‑06 | генерируются из одного источника токенов (JSON) — значения в UI_UX_DESIGN_SYSTEM.md |
| `theme/` | `ThemeData` + `ThemeExtension<DdTokens>` для режимов POS / Back‑office / Mobile / Console | фичи берут цвета только из темы (правило 5 `docs/ARCHITECTURE.md` сохраняется) |
| `components/` | кнопки, поля (MoneyField [ЕСТЬ], QtyField, поиск), таблица данных с виртуализацией, фильтры, чипы статуса, диалоги, тосты, пустые состояния, скелетоны, индикатор синхронизации, бейдж тестовой среды | без Riverpod и drift; строки — параметрами или через `dd_l10n` |
| `patterns/` | master‑detail, палитра команд Ctrl+K, мастер (stepper), форма документа (шапка + строки + итоги + статус) | — |
| `golden/` | golden‑тесты компонентов в 2 темах × **применимых** плотностях (`desktop`/`touch`/`pos` — по матрице UI_UX_DESIGN_SYSTEM §12.6) × 4 языках | §11.2 |

Зависимости `dd_ui`: только `flutter`, `intl`, шрифты: **Onest (интерфейс, PDF) и IBM Plex Mono (растровый чек
uz/ky, §8.3) — D‑028 (решение владельца РВ‑15; UI_UX_DESIGN_SYSTEM ПР‑UI‑02 / ПР‑UI‑26), заменяет D‑016**; принцип
D‑016 «шрифты встроены, `monospace` не используется» сохраняется. Текущий код [ЕСТЬ] ещё на D‑016 (Roboto с патчем ʻ —
`tool/patch_fonts_02bb.py`); Roboto и патч удаляются только после перевода рендерера чека (UI_UX_DESIGN_SYSTEM §15.1
#15). Пакет используется DreamPOS и Console; Console не тянет drift.

> **Решено владельцем (РВ‑15):** шрифты Onest + IBM Plex Mono (ПР‑UI‑02, ПР‑UI‑26), D‑028 вместо D‑016. Отдельно
> **остаётся открытым** РВ‑29 — знак валюты Казахстана («тенге» словом или «₸»; UI_UX_DESIGN_SYSTEM §15.2).

---

## 3. Офлайн‑first архитектура данных

### 3.1 Один файл SQLite на организацию

Канон §2: на устройстве — один файл SQLite на организацию; `org_id` хранится в файле (строка `organizations` и
настройка), в локальных таблицах не дублируется.

**Текущее [ЕСТЬ]:** один файл `dreampos.sqlite` в каталоге application support (`lib/core/db/db_location.dart`,
`DbLocation.dbPath`; на Windows — `%APPDATA%\Dream Dev\DreamPOS`, D‑020), бэкапы в `Documents\DreamPOS\backups`
(`DbLocation.backupsDir`), безопасное восстановление при старте (`applyPendingRestore`: текущая БД переименовывается в
`.before-restore-<ts>`, никогда не удаляется).

**Целевое [НОВОЕ] размещение (ПР‑103):**

```text
<app support>\                                   Windows: %APPDATA%\Dream Dev\DreamPOS; Android: каталог приложения
  org_registry.json                              [{org_id, name, environment, data_region, db_path, last_opened_at, is_demo}]
  dreampos.sqlite                                файл v7 остаётся на месте; реестр ссылается на него (без переноса файла)
  orgs\<org_id>\dreampos.sqlite (-wal, -shm)     новые организации
  orgs\<org_id>\bootstrap\                       временные файлы снимков раздела (§4.9), удаляются после импорта
  orgs\<org_id>\logs\                            журналы клиента этой организации (§10.2)
  logs\                                          журнал устройства: только загрузка (boot), обновление, выбор организации —
                                                 без данных арендатора и без org_id других организаций (F‑5)
<Documents>\DreamPOS\backups\<org_id>\           резервные копии (шифрованные, §9.3)
ОС‑хранилище секретов (flutter_secure_storage)   токены облака, ключи (бэкап, БД, org_pin_key), метка часов лицензии
```

Правила:

| # | Правило |
|---|---|
| F‑1 | При открытии файла сравнивается `organizations.id` в файле с `org_id` записи реестра; расхождение → отказ: «Файл базы принадлежит другой организации. Откройте его через «Сменить организацию»». |
| F‑2 | Миграция v7 → v8 не переносит файл: в реестр добавляется запись с `db_path` = текущий путь. Перенос файла (rename) — лишний риск потери данных при сбое питания. |
| F‑3 | Демо‑организация — отдельный файл с `environment = test`, `demo_mode = 1` (D‑013); боевой файл никогда не подключается к тестовой организации и наоборот (правило D‑025 сохраняется). |
| F‑4 | Синхронизируется только активная организация; неактивные — при переключении (фоновая синхронизация нескольких организаций — не в первой версии). |
| F‑5 | У каждой организации на устройстве своя облачная идентичность устройства (§5.2), свой курсор, своя лицензия. REST‑транспорт держит токены в экземпляре (`lib/core/sync/firebase_transport.dart`), поэтому несколько сессий на одном устройстве допустимы. |
| F‑6 | Удаление организации с устройства — только перемещение файла в `orgs\<org_id>.removed-<ts>` (как `before-restore`), с предупреждением о несинхронизированных изменениях (`sync_outbox` не пуст → запрет, пока не будет экспорта или явного подтверждения владельца с PIN). |

### 3.2 Транзакции и конкурентность

[ЕСТЬ]: drift с `shareAcrossIsolates: true` и `PRAGMA journal_mode = WAL` (`lib/core/db/database.dart:99-103, 210-224`),
`PRAGMA foreign_keys = ON`; триггеры пишут `sync_outbox` в той же транзакции, что и бизнес‑запись (D‑025) — изменение и
его постановка в очередь атомарны. Каждая бизнес‑операция — одна транзакция в сервисе (D‑007).

| # | Правило [НОВОЕ, если не указано] |
|---|---|
| T‑1 | Одна команда = одна транзакция drift (проведение документа со всеми эффектами, кэшами и аудитом). [ЕСТЬ для текущих сервисов] |
| T‑2 | Внутри транзакции запрещён любой ввод‑вывод вне SQLite: сеть, печать, оборудование, фискализация, ожидание пользователя. Всё это — после commit через события (§2.3). |
| T‑3 | Бюджет транзакции чека: p95 < 150 мс для чека в 30 строк на эталонной кассе (§10.5). |
| T‑4 | `PRAGMA busy_timeout = 5000` на каждом соединении: отчёт в фоновом изоляте не должен ронять продажу с `SQLITE_BUSY`. |
| T‑5 | Тяжёлые чтения (отчёты за месяц, экспорт, пересчёт GL) — в фоновом изоляте через общий изолят drift; UI получает результат порциями. |
| T‑6 | Применение изменений синхронизации и проведение документов сериализуются одним писателем (общий изолят drift); применение идёт страницами по 500 изменений в одной транзакции с `SAVEPOINT` на изменение [ЕСТЬ, `lib/core/sync/sync_service.dart` `_applyBatch`] — длинная страница не должна блокировать кассу дольше 200 мс → размер страницы адаптивный (уменьшается, если транзакция применения дольше 200 мс). |
| T‑7 | Порядок событий одной секунды не должен зависеть от часов: сейчас время хранится в секундах (R1 §0, нет `build.yaml`). Для упорядочивания внутри смены используются номера документов и `posted_at` с миллисекундами в новых столбцах (формат — DATABASE_SCHEMA §1). |

### 3.3 Движок проведения (posting engine)

Канон §5: всё — документ (`draft → posted → reversed | voided`), эффекты пишет только доменный сервис в одной
транзакции, детерминированный `effect_id`, проведённое не редактируется, закрытие периода, кэши = Σ журналов, GL —
производный регистр.

```mermaid
flowchart TB
  CMD["Команда UI<br/>command_id = id документа"] --> PRE["PermissionGuard.check, EntitlementService.check<br/>предварительно, вне транзакции (UI, диалог согласования)"]
  PRE --> TX["BEGIN транзакция drift"]
  TX --> GUARD["PermissionGuard.require<br/>право + лимит + грант, погашение approval_consumptions;<br/>EntitlementService.require, смена"]
  GUARD --> LOAD["Загрузка документа<br/>и снимка состояния"]
  LOAD --> IDEM{"Уже проведён?"}
  IDEM -->|тот же command_id| OK["Вернуть результат<br/>идемпотентный успех"]
  IDEM -->|нет| LOCK{"doc_date не позже<br/>даты закрытия периода?"}
  LOCK -->|да, закрыт| ERR1["period_locked"]
  LOCK -->|открыт| VAL["Poster.validate<br/>бизнес-правила"]
  VAL --> EFF["Poster.effects<br/>чистая функция"]
  EFF --> WR["Запись эффектов в журналы<br/>UNIQUE effect_id"]
  WR --> CACHE["Инкрементальное обновление кэшей"]
  CACHE --> GLW["GL-проводки, если gl_enabled<br/>локально, ПР-106"]
  GLW --> ST["status = posted, posted_at, posted_by"]
  ST --> AUD["audit_log"]
  AUD --> COMMIT["COMMIT<br/>триггеры уже записали sync_outbox"]
  COMMIT --> EV["События после commit<br/>печать, фискал, уведомления"]
```

Интерфейсы [НОВОЕ] (эскиз; имена таблиц — канон §5, §7, §9):

```dart
/// lib/domain/posting/posting_engine.dart
abstract class DocumentPoster<D extends PostableDocument> {
  String get docType;                                    // имя таблицы документа: 'sales', 'returns', 'stock_transfers', ...
                                                         // (DATABASE_SCHEMA §1.18 С‑2)
  Future<void> validate(D doc, PostingState s, CommandContext ctx);
  List<Effect> effects(D doc, PostingState s);           // без побочных эффектов, тестируется свойствами (§11.2)
}

sealed class Effect {
  const Effect(this.kind, this.lineRef, [this.sub]);
  final String kind;                                     // 'stock', 'money', 'debt', 'bonus', ... (перечни — DATABASE_SCHEMA)
  final String lineRef;                                  // line_ref: номер строки ('0' — эффект заголовка) или естественный
                                                         // id строки (строка инвентаризации — её id; DATABASE_SCHEMA §1.9, С‑1)
  final int? sub;                                        // индекс единицы внутри строки: партия FEFO, компонент
                                                         // комплекта, серийная единица (0…n−1, детерминированный порядок)
}
final class StockEffect extends Effect { /* warehouse_id, variant_id, batch_id?, serial_unit_id?, qty, unit_cost, cost_amount, cost_estimated */ }
final class MoneyEffect extends Effect { /* account_id, amount, currency, amount_base, rate, category, counterparty */ }
final class CustomerLedgerEffect extends Effect { /* customer_id, kind debt_*|bonus_*, amount, due_date? */ }
final class SupplierLedgerEffect extends Effect { /* supplier_id, amount */ }
final class GiftCardLedgerEffect extends Effect { /* gift_card_id, amount */ }
final class EmployeeLedgerEffect extends Effect { /* user_id, amount, kind */ }
final class AuditEffect extends Effect { /* action, severity, entity, entity_id, doc_number, reason, amount_base,
                                             user_id, actor_type, approved_by, approval_request_id, support_session_id,
                                             data_json {m, a, before, after}; цепочка chain_seq, prev_hash, hash —
                                             имена DATABASE_SCHEMA §5.10.1 (прежние details_json/before_json/after_json,
                                             approver_id, row_hash не используются) */ }
// GL-проводки — локальный производный эффект: GlPostingService пишет их в той же транзакции на устройствах
// с включённым учётом (gl_enabled) и после применения синхронизации; в облако не отправляются (ПР-106, ⚠ К-7)

String effectIdOf(String docType, String docId, String kind, String lineRef, [int? sub]) =>
    uuidV5(effectNamespace, sub == null                   // docType — имя таблицы документа (С‑2)
        ? '$docType:$docId:$kind:$lineRef'
        : '$docType:$docId:$kind:$lineRef:$sub');         // = effectKey DATABASE_SCHEMA §1.9; namespace — существующий

String reversalIdOf(String table, String originalId) =>     // = reversalId DATABASE_SCHEMA §1.1, §1.8
    uuidV5(effectNamespace, 'reversal:$table:$originalId');
```

**Ключ эффекта с индексом единицы.** Одна строка документа может дать несколько эффектов одного вида: расход по FEFO
из нескольких партий, списание компонентов комплекта, несколько серийных единиц. Ключ из четырёх частей у них
совпадает, и уникальный индекс молча отбросил бы все, кроме первого. Поэтому такие эффекты получают пятую часть
`:<sub>` — индекс единицы в детерминированном порядке (`document_line_units.id`, `kit_components.sort_order`, порядок
FEFO по `batches.expiry_date, id` на момент проведения; формат — DATABASE_SCHEMA §1.9). Порядок FEFO фиксируется в
строках документа (`document_line_units`), а не вычисляется заново при повторном проведении, — иначе два устройства
с разными остатками партий дали бы разные ключи.

> ⚠ Вопрос к канону (§5.3 `effect_id = hash(doc_type, doc_id, kind, line_no)`): четырёх частей недостаточно для
> эффектов «по единице» внутри строки (партии FEFO, компоненты комплекта, серийные единицы) — ключи совпадут, и
> уникальный индекс отбросит часть эффектов. Рекомендация: `hash(doc_type, doc_id, kind, line_no[, sub])`, где `sub` —
> индекс единицы в порядке, зафиксированном в строках документа (как DATABASE_SCHEMA §1.9, ПР‑БД1‑02).

**Детерминированный `effect_id` и совместимость.** [ЕСТЬ] `effectId(kind, sourceId)` = UUID v5 в пространстве
`6b1f9a52-3c4e-4d8b-9e57-2f0c8d1a7b33` над `'$kind:$sourceId'` (`lib/core/db/database.dart:18-25`) для 4 эффектов:
`receipt_reversal`, `inventory_count`, `payment_cancel`, `warranty_replacement` (R1 §2.3). [НОВОЕ] формула канона
`hash(doc_type, doc_id, kind, line_no[, sub])` = UUID v5 в том же пространстве над `'$docType:$docId:$kind:$lineRef'`
(+ `':$sub'`; 4–5 частей — не пересекается с 2‑частной старой формулой; `line_no` канона = `line_ref`). Для 4
существующих видов постеры сохраняют старую формулу (таблица совместимости в `effects.dart`), чтобы повторное
проведение после миграции не задвоило уже синхронизированные строки. `effect_id` канона — это **`id` строки журнала**
(первичный ключ; отдельной колонки `effect_id` нет — DATABASE_SCHEMA §1.18 С‑1), поэтому механизм D‑025 «одна строка
с одинаковым id на всех кассах» продолжает работать (точная формулировка столбцов — DATABASE_SCHEMA §1.9).

**GL в транзакции проведения (ПР‑106).** На устройстве с включённым учётом (`gl_enabled`: бэк‑офис, владелец;
DATABASE_SCHEMA §5.6.2) `GlPostingService` пишет строки `gl_entries` с `id = effect_id` (вид `gl`) **в той же
транзакции**, что и остальные эффекты, а для документов других устройств — после применения страницы синхронизации
(рядом с `SyncAggregates.recompute`). Строки GL **не синхронизируются**: на всех устройствах они выводятся из одних и
тех же документов по одной версии правил и поэтому совпадают; на кассе с `gl_enabled = 0` их нет.

> ⚠ Вопрос к канону (К‑7; §5.2 «эффекты пишет … записи управленческой книги (GL)» и §5.7 `gl_entries … effect_id`):
> канон перечисляет GL среди эффектов проведения, что читается как «GL — синхронизируемый журнал». Синхронизация GL
> добавила бы ≈ 3–4 изменения на чек (+30–40 % трафика, [ОЦЕНКА]) и второй источник истины рядом с документами.
> Рекомендация (ПР‑106): GL пишется в той же транзакции и с тем же `effect_id`, но как **локальный производный
> регистр** (не синхронизируется, перестраивается из документов, канон §5.7 «GL можно полностью перестроить»). Вид
> эффекта `gl` в COMPLETE_MODULE_MAP §0.3 читать как «локальный производный эффект» и отметить там это явно.

**Идемпотентность команд.** Для команд «создать и провести» `command_id` = id документа, выданный UI до первого нажатия;
повторное нажатие/повтор после сбоя находит документ `posted` с тем же id и возвращает результат без ошибки. Для команд
над существующим документом (аннулирование, сторно, отмена оплаты) эффекты детерминированы: аннулирование одного чека
на двух кассах без связи даёт одинаковые `effect_id` и учитывается один раз (закрывает канон §22.3 для void). Два разных
возврата одной строки на двух кассах — разные документы; это бизнес‑конфликт `over_return` [ЕСТЬ, вид конфликта
`lib/core/sync/sync_service.dart:159-198`], а не дубль.

**Сторно и корректировка.** `reverse(docId)` создаёт документ‑антипод (`reversal_of = docId`) с эффектами обратного
знака; исходный получает статус `reversed` («липкий» при синхронизации — механизм `stickyStatus` [ЕСТЬ] для
`goods_receipts.reversed`, расширяется на все документы). **Id антипода детерминирован:**
`id = UUIDv5(ns, 'reversal:' + table + ':' + original_id)` (`reversalIdOf`, DATABASE_SCHEMA §1.8 `reversalId`), поэтому
две кассы, сторнировавшие один документ без связи, создают одну и ту же строку антипода (LWW по `id`) с одними и теми же
ключами эффектов — двойного сторно не бывает. Повторное сторно уже сторнированного документа отклоняется:
«Документ уже сторнирован ({date}, {user}).» (`already_reversed`). Алгоритм и стражи — BUSINESS_LOGIC §0.4.4
`Reverse` (самопроверка р.1 SYNC‑2, SYNC‑7): (1) антипод **зеркалит записанные строки эффектов** оригинала
(`journals.byDoc`) с ключами `effectKey(table, a_id, 'void.' + kind, line_ref[, sub])`, той же себестоимостью и тем же
курсом, а не пересчитывает их; (2) до вставки проверяется **полный ожидаемый набор ключей** оригинала
(`Poster.effectKeys`): если какой‑то строки эффекта ещё нет на устройстве — «Дождитесь синхронизации документа», а если
эффекты лежат в разделах, куда устройство не пишет (межфилиальный `cash_transfers`, P‑6; возврат в `org`, P‑7), —
«Сторно возможно только на устройстве с доступом к филиалам {A}, {B}» (`reverse_blocked`); иначе неполный антипод
вместе с «липким» `reversed` навсегда оставил бы одну ногу без зеркала; (3) **сторно сторно запрещено**: у антипода
(`reversal_of IS NOT NULL`) нет «Сторно»/«Исправить», только «Копировать» исходный (`reverse_blocked`). «Правка» проведённого документа бэк‑офиса = сторно +
новый документ с `replaces_doc_id` (канон §5.4); id нового документа — обычный id команды, т.е. две офлайн‑«правки»
одного документа дают одно сторно и **два** новых документа — это бизнес‑конфликт `double_replace` (журнал §4.7), а не
дубль эффектов.

**Коды ошибок уровня движка** (основные коды и окончательные тексты — DATABASE_SCHEMA §1.17 и реестр
BUSINESS_LOGIC §0.7.4, ARB; `code` стабилен и используется тестами и ключами ARB). Синонимы ниже **не** выдаются
кодом: они живут только в карте псевдонимов (`errorAliases` в `dd_core`) для совместимости с ранними редакциями
документов и тестов; новый код пишет основной.

| code | Синонимы (только карта псевдонимов) | Когда | Текст (ru) |
|---|---|---|---|
| `already_posted` | — | документ уже проведён другой командой | «Документ уже проведён.» |
| `doc_posted` | `not_draft` | попытка изменить проведённый документ | «Проведённый документ нельзя изменить. Оформите сторно или корректировку.» |
| `already_reversed` | — | сторно документа в статусе `reversed` | «Документ уже сторнирован ({date}, {user}).» |
| `reverse_blocked` | — | сторно непроведённого документа, сторно антипода, нехватка строк эффектов оригинала на устройстве, разделы эффектов вне области записи устройства, нарушение инварианта (BUSINESS_LOGIC ERR‑M22‑111) | по причине: «Сторно сторно невозможно: оформите документ заново — «Копировать» исходный» / «Дождитесь синхронизации документа» / «Сторно возможно только на устройстве с доступом к филиалам {A}, {B}» |
| `period_locked` | — | `doc_date` ≤ даты закрытия | «Период по {date} закрыт. Проведите документ текущей датой или попросите бухгалтера открыть период.» |
| `no_permission` | `permission_denied`, `perm` | нет права | «Недостаточно прав: {permission}.» |
| `approval_required` | — | превышен лимит права | «Нужно подтверждение менеджера: {limit_name} превышает {limit_value}.» |
| `approval_invalid` | — | грант недействителен, истёк или уже погашен (проверка `PermissionGuard.require` в транзакции, §2.3; BUSINESS_LOGIC ERR‑M03‑203) | «Подтверждение недействительно или уже использовано.» |
| `limit_exceeded` | `entitlement_limit` | лимит тарифа | «Достигнут лимит тарифа «{plan}»: {limit_name} — {limit_value}.» |
| `license_restricted` | — | подписка в статусе `restricted`/`suspended` | «Подписка ограничена: доступен только просмотр. Откройте «Настройки → Подписка».» |
| `shift_required` | — | операция с наличными без открытой смены | «Откройте смену, чтобы проводить операции с наличными.» |
| `cash_insufficient` | `insufficient_cash` | выплата/возврат наличными больше остатка счёта кассы | «В кассе недостаточно наличных: есть {available}, нужно {required}.» |
| `stock` | `negative_stock_forbidden` | продажа в минус при запрещённой настройке | «Недостаточно товара «{name}» на складе «{warehouse}»: есть {qty}.» |
| `credit_limit` | `credit_limit_exceeded` | продажа в долг сверх лимита | «Превышен кредитный лимит клиента: доступно {available}.» |
| `marking_offline` | `marking_online_required` | маркированный товар без связи (канон §21) | «Маркированный товар нельзя продать без интернета: проверка кода в Asl Belgisi недоступна.» |
| `effect_done` | — | [ЕСТЬ] строка эффекта уже есть (`stock_service.dart:31-36`) | сохраняется; для той же команды трактуется как успех |

Коды ошибок и виды конфликтов синхронизации (§4.7) / правила уведомлений — **разные пространства имён**: вид конфликта
не совпадает с кодом ошибки (например, офлайн‑продажи в долг сверх лимита на двух кассах — конфликт
`credit_limit_offline`, а не `credit_limit`). Имена видов конфликтов — **только** из реестра DATABASE_SCHEMA §5.10.7
(самоконтроль р.2 CMP‑19; прежние имена этого документа `credit_over_limit`, `marking_reused`, `approval_forged`
заменены).

### 3.4 Журналы и кэши

Кэши хранятся рядом с журналами, обновляются инкрементально в транзакции проведения и **пересчитываются** из журналов
после применения изменений синхронизации (D‑005, D‑025). Кэши **не применяются** из синхронизации: сейчас столбцы
`cachedColumns` (`lib/core/sync/sync_tables.dart:81-90`) входят в `statColumns` (`:105-115`) и **передаются** в «учётной»
части строки, но при применении игнорируются (`sync_service.dart:1606, 1620, 1638`) и пересчитываются из журналов. В целевой модели
кэши остатков и балансов — отдельные локальные таблицы (`stock_balances`, балансы счетов) и в облако не отправляются
вовсе; кэшевые столбцы, остающиеся в синхронизируемых строках (`customers.debt_balance` и т.п.), исключаются из
payload при подготовке отправки (экономия трафика, без изменения семантики).

| Кэш | Источник (журнал) | Раздел журнала (§4.2) | Статус |
|---|---|---|---|
| `stock_balances.qty_on_hand` (склад, вариант, партия) | Σ `stock_movements.qty` | раздел склада (филиал или `org`) | [ЧАСТИЧНО]: сейчас `products.stock_qty` = Σ движений (`aggregates.dart:7-19`) |
| `stock_balances.value`, `avg_cost` | `value` = Σ `stock_movements.cost_amount` — целое знаковое изменение стоимости запаса в минорных единицах базовой валюты, округлённое **один раз** при проведении (`±round(abs(qty) × unit_cost)`, D‑004); корректировка себестоимости (`cost_adjustment`, `cost_trueup`, канон §7) — движение с `qty = 0` и ненулевым `cost_amount`; `avg_cost` = `round(value / qty_on_hand)` при `qty_on_hand > 0` и `value > 0`, иначе последняя цена прихода (формула — DATABASE_SCHEMA §3.4.2) | то же | [НОВОЕ]; устраняет LWW `products.cost_price` (R5 §1.9); сумма коммутативна — одинакова на всех устройствах с одним набором движений (ПР‑БД1‑08) |
| `stock_balances.qty_reserved` | Σ активных `stock_reservations` | раздел склада | [НОВОЕ] |
| Баланс `finance_accounts` | Σ `money_movements.amount` по счёту | раздел счёта | [НОВОЕ] |
| `customers.debt_balance`, `bonus_balance` | Σ `customer_ledger` по видам | `org` | [ЕСТЬ] формула; [НОВОЕ] раздел `org` |
| `gift_cards.balance`, статус | Σ `gift_card_ledger` (новый журнал, канон §22.8) | `org` | [ЧАСТИЧНО]: сейчас выводится из `sale_payments` чеков (`aggregates.dart:417-427`) — при разделах невозможно (R5 §2.3) |
| `suppliers.balance` | Σ `supplier_ledger` | `org` | [ЕСТЬ] формула |
| статусы и остаток `installment_schedule` | Σ `installment_payments` | `org` | [НОВОЕ] |
| сальдо сотрудника | Σ `employee_ledger` | `org_restricted` (P‑8; только устройства с доступом к зарплате) | [НОВОЕ] |
| `sales.refunded_total`, `sale_items.returned_qty`, статус чека | Σ строк возвратов своего филиала (раздел филиала) **и** возвратов этого чека в других филиалах (раздел `org`, правило P‑7) | раздел филиала + `org` | [ЕСТЬ] для своего филиала; [НОВОЕ] межфилиальные возвраты |
| `purchase_order_items.received_qty` | Σ строк проведённых приходов | раздел заказа | [ЕСТЬ] |
| `customers.total_spent`, `visits`, `last_visit_at`, `tier_id` | Σ `customer_ledger` (`account = 'turnover'`) — строки оборота пишет движок проведения чека/возврата; `tier_id` — по обороту и порогам уровней (BUSINESS_LOGIC M11) | `org` | [НОВОЕ]: кэш, как остальные балансы клиента — столбцы в `cachedColumns`; значения из payload **не применяются**, пересчитываются из журнала на каждом устройстве (DATABASE_SCHEMA §5.3, перенос из `statColumns` в `cachedColumns`). Сейчас [ЕСТЬ] — «учётная» часть с LWW (R5 §1.9), заменяется |
| `gl_entries` | документы и журналы (по правилам GL, DATABASE_SCHEMA §5.6.5) | не синхронизируется; пишется в транзакции проведения на устройствах с `gl_enabled` и после применения синхронизации (ПР‑106, ⚠ К‑7) | [НОВОЕ] |

Режимы пересчёта:

| Режим | Когда | Механизм |
|---|---|---|
| инкрементальный | проведение документа | движок проведения, та же транзакция |
| по затронутым | после страницы синхронизации | `SyncAggregates.recompute(db, touched)` [ЕСТЬ] (`aggregates.dart:134-197`), расширяется новыми кэшами |
| полная проверка | по кнопке (Настройки → Синхронизация) | `verifyAll` [ЕСТЬ] |
| плановая самопроверка | при закрытии смены и ночью, если приложение запущено | [НОВОЕ]; расхождение → исправление кэша + конфликт `cache_drift` в журнал |

**Правило неполных данных.** Устройство вычисляет только те кэши, чьи журналы целиком входят в его подписку (§4.8).
Иначе экран показывает «Данные филиала «{name}» на этом устройстве не хранятся» и предлагает онлайн‑запрос (§4.10).
Поэтому балансы, которые касса любого филиала обязана проверять (долг, бонусы, сертификат, рассрочка), ведутся в
журналах раздела `org` (ПР‑105).

### 3.5 Закрытие периода

`period_locks` (раздел `org`; поля — DATABASE_SCHEMA §5.6.4): `scope` (`org` | `legal_entity` | `branch`), `scope_id`,
`locked_through` (последний закрытый день), `status` (`active` | `lifted`), `locked_by`, `locked_at`, `lifted_by`,
`lifted_at`, `lift_reason`, `devices_synced_json`. Действующая дата закрытия документа = максимум `locked_through`
по активным блокировкам его организации, юрлица и филиала.

| # | Правило |
|---|---|
| PL‑1 | Движок проведения отказывает документу с `doc_date` ≤ даты закрытия (`period_locked`); исправления — документами текущего периода (канон §5.5). |
| PL‑2 | Применение синхронизации **никогда** не отвергает документ из‑за закрытия (иначе устройства разойдутся). Документ, проведённый офлайн до прихода блокировки («поздний»), принимается; журналы (склад, деньги, взаиморасчёты) сохраняют его **настоящую** дату; конфликт `period_locked_late_doc` для бухгалтера (имя — DATABASE_SCHEMA §5.6.4). |
| PL‑2a | **Дата GL позднего документа** = `max(doc_date, locked_through + 1 день)`: его проводки попадают в первый открытый период (канон §5.5 «исправления — текущим периодом»), поэтому GL закрытого периода не меняется и PL‑5 не срабатывает ложно. «Поздний» определяется детерминированно по данным синхронизации, а не по часам устройств: закрытие записывает в `period_locks.cutoffs_json` (`{partition_id: seq}`, DATABASE_SCHEMA §5.6.4) курсоры всех разделов на устройстве, выполнившем закрытие (оно обязано забрать все разделы непосредственно перед закрытием); документ поздний, если `seq` первого появления его шапки в своём разделе больше записанного (движок хранит этот `seq` для шапок документов в `sync_row_versions.first_seq` — новый столбец; для своих документов — из ответа отправки; снимок раздела переносит его, §4.9). Документ, ещё не отправленный автором, считается поздним. При приходе новой блокировки построитель GL перестраивает проводки поздних документов. |
| PL‑3 | Перед закрытием бэк‑офис показывает список устройств, не синхронизировавшихся после конца периода (по `devices.last_seen_at` и телеметрии §10.3): «Касса B‑2 не синхронизировалась с 30.11 18:40 — закрытие может быть неполным». Закрыть можно с подтверждением; снимок — `devices_synced_json`. |
| PL‑4 | Снятие блокировки — отдельное право (каталог — USER_ROLES_AND_PERMISSIONS.md; DATABASE_SCHEMA §5.6.4 — только владелец), с причиной и аудитом; GL снятого периода перестраивается, поздние документы возвращаются в свои даты. |
| PL‑5 | Закрытие фиксирует контрольные суммы GL периода в той же строке `period_locks` (DATABASE_SCHEMA §5.6.4; отдельной таблицы `period_closings` нет): `gl_checksums_json` = `{"<код счёта>": [Σ Дт, Σ Кт]}` за закрытый период, `gl_rules_version` — версия правил GL (DATABASE_SCHEMA §5.6.5), по которой они посчитаны, `close_no` — номер закрытия той же даты (входит в id строки), граница данных — `cutoffs_json` (PL‑2a). Повторное построение закрытого периода (без поздних документов) по **той же** `gl_rules_version` должно дать те же суммы, иначе конфликт `gl_mismatch` (признак ошибки правил GL или подмены данных, а не позднего документа); при другой версии правил суммы пересчитываются и сверяются с отчётом перестройки, а не с конфликтом. `gl_checksums_json` = NULL (закрытие на устройстве без GL) — сверка не выполняется. |

> **Согласовано (самоконтроль р.2 CMP‑19; С‑2 закрыто).** DATABASE_SCHEMA §5.6.4 (ПР‑D2‑21, пересмотрено) принял
> правило PL‑2a: поздний документ — `sync_row_versions.first_seq` > `period_locks.cutoffs_json[раздел]`, в GL — первый
> открытый период (`is_late = 1`); прежний признак `created_at > locked_at` (часы устройства) отменён.

### 3.6 Локальные и секретные данные

| Данные | Где сейчас | Цель |
|---|---|---|
| служебные таблицы синхронизации (`sync_outbox`, `sync_flags`, `sync_state`, `sync_row_versions`, `sync_conflicts`, `counters`) | локальные таблицы (`sync_tables.dart:50-59`) [ЕСТЬ] | остаются локальными, **кроме `sync_conflicts`** — она становится синхронизируемой сущностью раздела с детерминированным id (§4.7, DATABASE_SCHEMA §5.10.7); `sync_state.pull_cursor` → таблица `sync_cursors` по разделам (§4.4) |
| уведомления устройства `notifications` | локальная таблица [ЕСТЬ] | остаются локальными; кросс‑устройственные алерты — через облачную очередь (§5.3) |
| `audit_log` | локальная, не синхронизируется (R1 §6.21) | синхронизируемый журнал только для добавления (ПР‑126) |
| привязка устройства к кассе | `SharedPreferences` `register_id` (`lib/features/settings/settings_logic.dart:54`) и настройка `register_id` | таблица устройства в БД организации (`devices`, локальная строка «это устройство») |
| отложенные чеки | `SharedPreferences` (`lib/features/pos/parked_carts.dart:71-77`) — не синхронизируются, не в бэкапе (канон §22.11) | таблица в БД (раздел филиала; DATABASE_SCHEMA §5) |
| настройки оборудования | локальные ключи `printer_`, `hw_` (`sync_tables.dart:175`) | локальная таблица профилей оборудования (§8.4) |
| токен обновления облака | `sync_state.refresh_token` открытым текстом в SQLite (R5 §1.15) | ОС‑хранилище секретов (ПР‑124) |
| Web API key и project id | вводятся пользователем, `sync_state.fb_api_key`, `fb_project_id` | встраиваются в сборку для окружения (ПР‑133); ручной ввод — только в режиме поддержки |
| лицензия | нет | файл `license.jws` в БД организации + метка часов в ОС‑хранилище (§7) |

### 3.7 Резервные копии

[ЕСТЬ] `BackupService.create` — `VACUUM INTO` (согласованный снимок при работающем приложении), затем удаление
`refresh_token` и `push_inflight` с `secure_delete` (`lib/features/settings/backup_service.dart:52-97`); ежедневный
авто‑бэкап (`lib/app/background_jobs.dart`), восстановление при следующем старте. [НОВОЕ]: бэкап по организации
(папка `<org_id>`), шифрование (ПР‑125), **обязательный автоматический бэкап перед миграцией схемы** (ПР‑134),
политика хранения (последние 14 ежедневных + 12 ежемесячных, настраивается), опциональная копия в облако (Storage, только
зашифрованная) — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** (стоимость хранения и резидентность данных).

---

## 4. Развитие синхронизации

### 4.1 Что сохраняется [ЕСТЬ]

| Механизм | Где |
|---|---|
| триггеры SQLite → `sync_outbox` (upsert/stat/delete), подавление при применении (`sync_flags.applying`) | `lib/core/sync/sync_tables.dart:194, 242-271` |
| отправка текущей строки целиком, разделение строки на «правку человека» (`u`) и «учёт» (`s`) | `sync_service.dart:1112-1206`, ключ `@parts` (`:110`) |
| версия LWW, сравнение `(version, device_id)`, учёт неотправленной локальной правки | `_localWins`, `sync_service.dart:1723-1733` |
| «липкие» и «начальные» статусы, парковка детей без родителя, точки сохранения на изменение, отказ `rejected` | `sync_tables.dart:130-146`, `sync_service.dart:1435-1523` |
| сначала забрать, потом отправить; повторная идемпотентная отправка (`push_inflight`) | `_doSync` `:970-1013` |
| пересчёт кэшей, бизнес‑конфликты (перепродажа, двойное списание, возврат аннулированного) | `aggregates.dart`, `sync_service.dart:2031-2118` |
| коды касс в номерах документов (`A-15`), разрешение совпадений номеров/штрихкодов/карт | `transport.dart:357-369`, `_resolveUnique`, `_resolveNumber` |
| повторная идентификация восстановленной/скопированной базы (в v8 — через повторную привязку кодом, §5.2 «Восстановленная копия») | `_reidentify` `:1260-1287` |
| интерфейс транспорта `SyncTransport` (облако заменяемо — так Supabase сменили на Firebase, D‑026) | `transport.dart:302-348` |
| Firestore‑транзакция, выдающая `seq` без дыр; идемпотентность по `changeId` | `firebase_transport.dart:856-922` |

**Изменение применения «учётной» части [НОВОЕ] (правило движка, общее для клиента и `dd_sync_core`; DATABASE_SCHEMA
§1.9).** Сейчас, если строки ещё нет, `_applyOne` вставляет **все** колонки payload независимо от `@parts`
(`sync_service.dart:1589-1600`; части учитываются только для существующей строки, `:1527-1533`). В v8:

1. Изменение с `parts == 's'` применяет **только `statColumns`** таблицы. Если строки нет, она **не создаётся**:
   изменение откладывается (`deferred`, как при отсутствии родителя) до прихода части `u` той же строки. Если части `u`
   нет 24 ч — конфликт `unauthorized_change` (§4.7), изменение не применяется. Правило действует для всех таблиц со
   `statColumns`, включая `user_pin_credentials`, `staff_pin_credentials`, `users`, `customers`, `product_variants`.
2. Клиент (`_preparePush`) никогда не отправляет `s` для строки, ни разу не отправленной с `u`: новая строка уходит как
   `us`.

Так «учётная» часть, которую правила принимают от устройства любого профиля (§5.2, принцип 5), не может создать строку
чувствительной сущности (например, верификатор PIN владельца в филиале, где у него строки нет).

### 4.2 Разделы (partitions)

Канон §3: `orgs/{org}/partitions/{partitionId}/changes`, `partitionId` = `org` или `branch_<branchId>`; у каждого раздела
свой `seq` и курсор на устройстве. [НОВОЕ] третий вид — `org_restricted` (зарплата, P‑8, ⚠ ниже).

**Правила размещения строк [НОВОЕ] (ПР‑105):**

| # | Правило |
|---|---|
| P‑1 | Раздел строки определяется при создании и **не меняется**. Строки, которые «переезжают» между филиалами (серийные единицы, партии, коды маркировки, перемещения), живут в `org`. |
| P‑2 | Строки документа (позиции, оплаты) всегда в разделе шапки. |
| P‑3 | Эффекты документа — в разделе документа, **кроме** журналов балансов уровня организации (долги и бонусы клиентов, сертификаты, рассрочки, поставщики) — они всегда в `org`, потому что их проверяет касса любого филиала. Журнал взаиморасчётов с сотрудниками (`employee_ledger`) — в `org_restricted` (P‑8). |
| P‑4 | Движения склада — в разделе склада (`branch_<warehouses.branch_id>`, для склада без филиала — `org`); движения денег — в разделе счёта (`branch_<finance_accounts.branch_id>` или `org`). |
| P‑5 | Внешний ключ из строки раздела `branch_X` может ссылаться на строку `branch_X` или `org`; ссылка из `org` на строку филиала — только «мягкая» (без FK) с денормализованными полями показа (номер, код филиала, дата, сумма) — иначе такая строка будет вечно «запаркована» на кассах других филиалов (ограничение парковки R5 §1.20). |
| P‑6 | **Межфилиальные переводы — одно правило для товара и денег** (согласовано с DATABASE_SCHEMA §1.11, правило `owner`, ПР‑БД1‑17, и §5.5.7): шапка и строки документа (`stock_transfers`, `cash_transfers` между счетами разных филиалов) — `org`, их статус (`shipped`/`in_transit` → `received`/`posted`) виден обоим филиалам. Эффекты каждого шага пишет устройство филиала, выполняющего шаг, **в раздел владельца баланса** (P‑4): отгрузка — движение склада/счёта источника (раздел филиала‑источника) и приход на транзитный склад (`org`); приёмка — расход с транзитного склада (`org`) и движение склада/счёта получателя (раздел филиала‑получателя). Деньги «в пути» отражаются только в GL (счёт 1090, DATABASE_SCHEMA §5.5.7), отдельного транзитного счёта нет. Так каждое устройство пишет только в `org` и раздел своего филиала, а баланс склада/счёта филиала по‑прежнему полностью лежит в его разделе. Переоценки — `org`. |
| P‑7 | **Возврат или обмен по чеку другого филиала** (канон §3) — шапка и строки возврата (`returns`, `return_items`, `return_refunds`; часть «возврат» обмена) в разделе `org`, а не в разделе возвращающего филиала; эффекты — по P‑3/P‑4 (возврат денег — раздел счёта возвращающей кассы, приход товара — раздел её склада, журнал клиента — `org`). Тогда устройства филиала‑продавца видят возврат, учитывают его в `sale_items.returned_qty` и обнаруживают `over_return` при повторном возврате того же чека в третьем филиале. Ссылки `return_items → sale_items` из `org` на филиал — мягкие (P‑5). Раздел выбирается при создании возврата по `original_partition` и не меняется (P‑1). |
| P‑8 | **Раздел `org_restricted` — зарплата** (USER_ROLES_AND_PERMISSIONS §8.3, §8.4, §15.4: «ставки и ведомости — раздел, недоступный кассам»; состав — DATABASE_SCHEMA §1.11, §5.7): `employee_pay_terms`, `commission_rules` (правила мотивации целиком), `payroll_runs`, `payroll_items`, `employee_payout_lines` (разбивка выплаты по сотрудникам), `employee_ledger`. Шапка выплаты `employee_payouts` лежит в разделе **счёта выплаты** (касса или сейф филиала — `branch_<id>`, банк — `org`) и несёт только итог «Выплата по ведомости №N» без `user_id` (DATABASE_SCHEMA §5.7.5); графики (`work_schedules`) и табель (`timesheets`) — в разделе филиала, денежных сумм в них нет. Забирают (читают) раздел **только** учётные записи устройств профиля `backoffice` с `members.payroll_access == true` (выставляется при привязке, если у привязывающего человека есть `staff.payroll`; у устройств владельца — всегда; позже включить флаг может только владелец или участник со `staff.payroll`, снять — владелец или участник со `staff.manage`: USER_ROLES_AND_PERMISSIONS ПР‑U32, правило — §5.2; DATABASE_SCHEMA §6.3.2). Кассы этот раздел не получают — зарплаты не попадают в незашифрованный SQLite касс и недоступны учётным записям касс в облаке. **Недостача кассира при Z‑закрытии:** касса фиксирует её в разделе филиала (`shift_cash_counts`, движение денег `shift.close_diff`, отнесение — `shifts.over_short_*` или документ `shift_shortage_assignments`); строку `employee_ledger` `shortage` по рекомендуемому варианту (а) ниже создаёт первое применившее закрытие смены устройство с `payroll_access` с тем же ключом эффекта (детерминированный id от документа‑источника) — два таких устройства дают одну строку; до этого долг виден по `shifts.over_short_*`. Запись кассы в этот раздел — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** ниже. |

> **[РЕШЕНИЕ ВЛАДЕЛЬЦА] Касса и раздел `org_restricted`** (самопроверка р.2 CMP‑11, CMP‑33; сведено с DATABASE_SCHEMA
> §1.11, §6.3.2, USER_FLOWS J18, BUSINESS_LOGIC OP‑M16‑09, OP‑M16‑14). Касса не читает раздел ни в одном варианте; вопрос
> — пишет ли она туда и откуда берёт суммы. Три кассовые операции затрагивают зарплатные данные:
>
> 1. **Недостача при Z** (`employee_ledger` `shortage`). (а, **рекомендуется**) касса в `org_restricted` не пишет; строку
>    создаёт устройство с `payroll_access` при применении закрытия смены или документа `shift_shortage_assignments`
>    (как выше). (б) белый список «касса — только create строки `shortage`» (DATABASE_SCHEMA §6.6): правилам придётся
>    разрешить кассе чтение и рост счётчика `partitions/org_restricted.next_seq` без чтения `changes`, а движку —
>    маршрут отправки в раздел, на который касса не подписана; плюс — строка появляется сразу, минус — второй путь
>    записи в раздел и тесты правил на него. **До решения** DATABASE_SCHEMA §6.3.2 держит (а) для чтения и (б) для
>    create; матрица §5.2 и эскиз правил ниже показывают (а); при выборе (б) в них добавляется одно исключение
>    `pos: create employee_ledger (kind = shortage)`.
> 2. **Выплата зарплаты из кассы** (SCR‑POS‑40; USER_FLOWS J18 шаг 8, [РЕШЕНИЕ ВЛАДЕЛЬЦА] там же). (а) зарплату
>    наличными выдаёт только устройство с `payroll_access` — из сейфа или банка (SCR‑STF‑17); (б, **рекомендуется**)
>    «распоряжение на выплату»: при проведении ведомости устройство с `payroll_access` пишет в раздел филиала
>    распоряжение без разбивки (сотрудник, ведомость, сумма к выплате, срок); касса проводит по нему `employee_payouts`
>    и `money_movements` в разделе счёта кассы, а `employee_payout_lines` и `employee_ledger` `payout` дописывает
>    устройство с `payroll_access` при синхронизации (ключ — от id выплаты, повтор даёт `effect_done`); работает офлайн и
>    на Spark, кассир видит только ФИО и сумму; новая сущность — в DATABASE_SCHEMA при принятии; (в) онлайн‑запрос
>    суммы к функции (Blaze), без связи выплата недоступна.
> 3. **Погашение долга сотрудника в кассу** (SCR‑POS‑40 «Погашение долга сотрудника»; BUSINESS_LOGIC OP‑M16‑14
>    «Офлайн: да»). (А, **рекомендуется**) узкий список «сотрудник — долг — время снимка» в разделе филиала, который
>    пишет устройство с `payroll_access` (без ставок и начислений); офлайн касса проверяет сумму по последнему снимку, а
>    строку `employee_ledger` дописывает устройство с `payroll_access`; (Б) только онлайн‑запрос, без связи погашение
>    недоступно; (В) офлайн принимать без проверки суммы (переплата — конфликт и возврат). Документ погашения
>    выбран: `cash_movements` (`pay_in`, касса) или `incomes` (банк) со счётом GL 2150 и строкой `employee_ledger`
>    вида `repayment` (DATABASE_SCHEMA §5.7.3, FINANCIAL_LOGIC §6.3, BUSINESS_LOGIC ПР‑BL5‑37); вариант
>    `employee_payouts` снят (DESIGN_REVIEW §4.2 №10).
>
> Общая рекомендация: (а) + (б) + (А) — один принцип «касса не пишет и не читает `org_restricted`; зарплатные строки
> дописывает устройство с `payroll_access`, касса работает с узкими распоряжениями и снимками в разделе филиала». После
> ответа — обновить DATABASE_SCHEMA §1.11, §5.7, §6.6, USER_FLOWS J18, BUSINESS_LOGIC OP‑M16‑09/14, USER_ROLES §8.3 и
> матрицу §5.2.

Таблица размещения (уровень архитектуры; поле `partition` каждой таблицы — DATABASE_SCHEMA §3/§5):

| Группа | Раздел `org` | Раздел `branch_<id>` | Не синхронизируется |
|---|---|---|---|
| Платформа | `organizations`, `legal_entities`, `branches`, `warehouses`, `registers`, `devices`, настройки организации и филиалов | — | реестр организаций устройства, профили оборудования |
| Доступ | `users`, `roles`, `role_permissions`, `user_roles`, `approval_requests`, `approval_consumptions` (погашения грантов), `approval_decisions` (решения удалённых согласований, §5.2 принцип 5b) | `user_pin_credentials` (PIN‑верификаторы привилегированных сотрудников с «перцем» по филиалам, ПР‑116, DATABASE_SCHEMA §3.2.5, ПР‑БД1‑10), `staff_pin_credentials` (верификаторы остальных сотрудников, §5.2), `work_sessions` | сессия PIN |
| Каталог | все таблицы каталога (`products`, `product_variants`, `barcodes`, `units`, `price_lists`, `price_list_items`, `price_revaluations`, `kit_components`, …) | — | FTS‑индексы (§10.5) |
| Склад | `stock_transfers` (+ строки), движения транзитного склада и складов без филиала, `batches`, `serial_units`, `marking_codes` | `stock_movements` складов филиала (в т.ч. отгрузка и приёмка перемещений, P‑6), `inventory_counts`, `write_offs`, `stock_reservations`, `cost_adjustments` | `stock_balances` (кэш) |
| Закупки | `suppliers`, `supplier_ledger`, заказы на центральный склад | `purchase_orders` (на склад филиала), `goods_receipts`, `supplier_returns`, `supplier_payments` со счёта филиала | — |
| Продажи | `customer_orders` (+ строки, оплаты: заказ в одном филиале, выдача в другом); возвраты и обмены по чекам других филиалов (P‑7) | `sales`, `sale_items`, `sale_payments`, `returns`, `return_items`, `return_refunds`, `exchanges` по чекам своего филиала, отложенные чеки, `fiscal_receipts`, `gift_card_sales` (+ оплаты) | — |
| Смены | — | `shifts`, `cash_movements` | — |
| CRM, лояльность | `customers`, группы, `customer_ledger`, программы и уровни лояльности, `promotions`, промокоды и их погашения, `gift_cards`, `gift_card_ledger` | — | — |
| Кредит | `installment_plans`, `installment_schedule`, `installment_allocations` (разнесение платежей по графику) | `installment_payments` (документ кассы и смены; DATABASE_SCHEMA §5.4.4) | — |
| Финансы | `finance_accounts`, `payment_methods`, `currencies`, `exchange_rates`, статьи, шаблоны, `cash_transfers` между филиалами (документ, P‑6), документы и `money_movements` счетов без филиала, `period_locks` | `money_movements` счетов филиала (в т.ч. ноги межфилиальных переводов, P‑6), `expenses`/`incomes` со счёта филиала, `cash_transfers` внутри филиала | `gl_entries` (ПР‑106) |
| Персонал | `employee_payouts` с банковского счёта (шапка, итог); **`org_restricted` (P‑8):** `employee_pay_terms`, `commission_rules`, `payroll_runs`, `payroll_items`, `employee_payout_lines`, `employee_ledger` | `employee_payouts` из кассы или сейфа филиала (шапка, итог без разбивки), `work_schedules`, `timesheets` (+ строки) | — |
| Сервис | — | `warranty_claims`, `repair_orders` (филиал приёма) | — |
| Аудит | действия бэк‑офиса без филиала | действия на устройствах филиала | `notifications` |
| Синхронизация | `sync_conflicts` сущностей раздела `org` (§4.7) | `sync_conflicts` сущностей раздела филиала | — |

> ⚠ Вопрос к канону (§3, состав раздела `org`): канон относит к `org` справочники, цены, роли и межфилиальные документы,
> а к филиалу — «продажи, смены, касса, движения склада филиала». Журналы долгов/бонусов клиентов, сертификатов, рассрочек,
> поставщиков и сотрудников не упомянуты. Если они попадут в раздел филиала, касса филиала B не сможет проверить лимит
> долга или баланс сертификата, выданного в филиале A (R5 §2.3, риск 5). Рекомендация (ПР‑105): эти журналы — раздел
> `org`, сами документы‑источники (чек, оплата) — раздел филиала; строки журнала `org` ссылаются на документ филиала
> «мягко» (P‑5).

> ⚠ Вопрос к канону (§3 знает только разделы `org` и `branch_<id>`): зарплатные данные (ставки, ведомости, выплаты,
> взаиморасчёты с сотрудниками) в `org` попали бы на каждую кассу. Рекомендация (P‑8, ПР‑105): третий вид раздела —
> `org_restricted`, один на организацию, только для устройств бэк‑офиса с доступом к зарплате (USER_ROLES_AND_PERMISSIONS
> §15.4). Имя раздела — поправка канона §3, **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** вместе с DATABASE_SCHEMA §1.11: `org_restricted`
> (рекомендуется; уже в DATABASE_SCHEMA, USER_ROLES и правилах) или `org_hr` (прежнее имя BUSINESS_LOGIC); запись кассы
> в раздел — решение под P‑8 выше.

### 4.3 Конверт изменения v2

**Соглашение об именах облачных полей.** Все поля новых документов Firestore (конверт v2, `orgs/*`, `members`,
`devices`, `partitions`, биллинг, платформа) — `snake_case`, как в DATABASE_SCHEMA §6; плейсхолдеры путей —
`{orgId}`, `{deviceId}`, `{changeId}` (как в DATABASE_SCHEMA). `camelCase` встречается в этом документе только у полей
протокола 1 (`stores/*`, [ЕСТЬ]: `nextSeq`, `nextCode`, `lastSeenAt`, `deviceId`, `entityId`, `receivedAt`,
`migratedTo`) и у идентификаторов Dart. Эскиз правил USER_ROLES_AND_PERMISSIONS §11.3 уже приведён к `all_branches`,
`branch_ids`, `is_owner`, `user_id` (С‑6 закрыт).

| Поле v2 | Сейчас, протокол 1 (`transport.dart:91-143`, `firestore.rules:134-162`) | v2 [НОВОЕ] | Зачем |
|---|---|---|---|
| id документа `changes/{changeId}` | UUID | без изменений | идемпотентность |
| `seq` | номер в журнале магазина | номер в разделе | порядок без дыр |
| `partition` | — | `org` \| `branch_<id>` \| `org_restricted` (совпадает с путём; P‑8) | проверка в правилах |
| `device_id` | `deviceId`: id устройства, не связан с учётной записью | id устройства; правила требуют `device_id == members/{auth.uid}.device_id` — пишут только учётные записи устройств (§5.2); единственное исключение — псевдоустройство `support:<staff_uid>`, которым пишет только функция `supportWrite`/`supportRead` (Admin SDK, §6.4) | запрет записи от чужого имени |
| `author_user_id` | — (только внутри payload) | **обязателен**: локальный пользователь (`users.id`), выполнивший действие; для чувствительных сущностей правила требуют `author_user_id` = сотрудник привязанного к установке человека (§5.2) | проверка прав в правилах (уровень 1) и обнаружение при применении (уровень 2) |
| `author_cloud_uid` | — | для чувствительных сущностей (§5.2, принцип 5a/5b) **обязателен**: облачный uid привязанного человека; правила требуют `== members/{auth.uid}.bound_uid`; иначе отсутствует | подпись решения удалённого согласования (`approval_requests.decided_by_cloud_uid` заполняется из него); аудит автора чувствительных изменений |
| `support_session_id` | — | только у изменений псевдоустройства `support:<staff_uid>` (§6.4): id сеанса `orgs/{org}/support_sessions/{id}` (DATABASE_SCHEMA §6.3.8) | проверка уровня 2: сеанс активен на `received_at` и разрешает запись (`allow_write`) |
| `entity`, `entity_id`, `op`, `version` | `entity`, `entityId`, `op`, `version` | без изменений по смыслу; `version` ограничена сверху временем сервера (§4.6) | LWW |
| `parts` | ключ `@parts` внутри payload | поле верхнего уровня `u` \| `s` \| `us` | правила видят «учётную» часть |
| `doc_id` | — | id документа‑владельца строки (для шапки = `entity_id`) | группировка изменений документа (валидатор, проекции, `receipt_lookup` §4.10) |
| `proto` | — | версия протокола синхронизации (`sync_proto`, §11.6) | отказ старым клиентам |
| `payload` | JSON‑строка (не индексируется, `firestore.indexes.json`) | без изменений | Firestore не типизирует столбцы |
| `received_at` | `receivedAt`: время сервера, клиенту не возвращается (`firebase_transport.dart:924-940`) | возвращается движку (в ответе отправки — для своих изменений, в странице забора — для чужих) | доверенное время (§4.6, §7.5), ограничение версии при применении |

### 4.4 Курсоры и алгоритм забора

[ЕСТЬ] единственный курсор `sync_state.pull_cursor` (`sync_service.dart:61`); подключившаяся касса начинает с 0
(`:899`). [НОВОЕ] локальная таблица `sync_cursors(partition_id PK, cursor_seq, last_pull_at, bootstrap_snapshot_seq,
subscribed_at)`.

```text
sync():
  pull():                                   # сначала забрать (правило D-025 сохраняется)
    for p in subscribed_partitions ordered by (p == 'org' ? 0 : 1):   # родители из org раньше детей филиала
      loop: page = transport.pull(org, p, since = cursor[p], max = adaptive 100..500)
            apply(page)                     # как _applyBatch; парковка работает и между разделами
            cursor[p] = page.last.seq       # в той же транзакции, что и применение
            until page.size < max
    retry_parked()                          # родитель мог прийти из другого раздела
  push():
    group outbox by partition_of(row)       # PartitionRouter (§4.5)
    multi = documents whose rows span several partitions   # группировка по doc_id конверта (§4.3)
    push each multi document in ONE Firestore transaction across all its partitions   # без половинок (§4.5)
    push remaining 'org' group first, then branch groups; one Firestore transaction per partition chunk
    # документ, не помещающийся в одну транзакцию, — его org-часть ждёт филиальную (курсор отправки org не продвигается)
```

### 4.5 Маршрутизация отправки

`PartitionRouter.partitionOf(table, row)` реализует правила P‑1…P‑7 по таблице правил, сгенерированной из
DATABASE_SCHEMA (одна таблица на приложение, как `syncedTables`). Раздел записывается в конверт при подготовке отправки
(`_preparePush`), а строки, у которых раздел вычислить нельзя (например, склад ещё не пришёл), остаются в очереди с
ошибкой `partition_unknown` и повтором. По умолчанию отправка в разные разделы — разные транзакции Firestore (у каждого
раздела свой счётчик). **Исключение — части одного документа в разных разделах** (P‑3, P‑6, P‑7: шапка в разделе
филиала, долг клиента в `org`; межфилиальный перевод; возврат в `org` с движениями в филиале): все его изменения уходят
**одной транзакцией** через все затронутые разделы — счётчик каждого раздела растёт в ней же, правила проверяют `seq`
каждого раздела по `getAfter` (BUSINESS_LOGIC OP‑M22‑12, самопроверка р.1 SYNC‑14). Иначе при сбое отправки или при
снятии филиала из области устройства (§4.8) в облаке остались бы половинки документа (долг клиента без чека, долг
поставщику без прихода). Если документ не помещается в предел записей одной транзакции (BUSINESS_LOGIC берёт 500;
[УТОЧНИТЬ] текущий предел Firestore и число `get()` правил на такую транзакцию, §13.4 п. 1), его `org`‑часть не
продвигается без филиальной. Внутри раздела порядок «родители раньше детей» обеспечивает существующий `_preparePush`
[ЕСТЬ].

### 4.6 Версии LWW и часы (HLC)

[ЕСТЬ, ЧАСТИЧНО]: версия = `min(max(at_последней_локальной_правки_мс, hlc + 1), maxSyncVersion)`, `hlc = max(hlc, version)`
при отправке и приёме (`sync_service.dart:1175, 1487, 1511`); это однокомпонентные часы Лэмпорта, засеянные физическими
мс; касса с часами в будущем выигрывает все конфликты и тянет `hlc` всех касс вперёд (граница — 2200 год,
`maxSyncVersion = 7258118400000`, `:147`) — дефект канона §22.12.

[НОВОЕ] (ПР‑109) формат версии **не меняется** (целое число мс; совместимо с данными и с JS‑числами Console, где
точность — 2^53), добавляется ограничение дрейфа:

1. `server_offset` оценивается по `received_at` собственных изменений и заголовку `Date` HTTP‑ответов Google:
   `trusted_now = local_now + server_offset` (медиана последних 20 измерений).
2. **Ограничение при применении (главное правило):** для каждого изменения с серверным временем
   `effective_version = min(version, received_at_ms + 600000)`. Именно `effective_version` используется в сравнении LWW
   `(version, device_id)`, записывается в `sync_row_versions` и продвигает `hlc = max(hlc, effective_version)`.
   `received_at` одинаков для всех устройств, поэтому результат детерминирован; для собственных отправленных изменений
   устройство берёт `received_at` из ответа отправки и при необходимости уменьшает версию своей строки тем же правилом.
   Так «будущая» версия (неверные часы, изменённый клиент, старые данные протокола 1) не может ни выиграть LWW дальше
   чем на 10 минут, ни утянуть `hlc` других устройств.
3. При отправке: `version = min(max(at, hlc + 1), trusted_now + 5 мин)`. Поскольку `hlc` после п. 2 и п. 5 не превышает
   «серверное время + 10 мин», новая правка всегда проходит правило п. 4 и не проигрывает устаревшей строке из
   «будущего».
4. Правила Firestore отвергают изменение с `version > request.time.toMillis() + 600000` (10 минут) — сервер не принимает
   «будущие» версии даже от изменённого клиента; ограничение клиента (+5 мин) строже, поэтому исправный клиент отказов
   не получает.
5. **Однократное ограничение накопленных версий** — при переходе на разделы (§4.12): устройство‑лидер записывает
   `orgs/{orgId}.cutover_at` (= `request.time`); каждое устройство в локальной миграции выполняет
   `sync_row_versions.version = min(version, cutover_at_ms)` и `hlc = min(hlc, cutover_at_ms)`, а лидер выгружает строки
   в разделы с теми же ограниченными версиями. Значение общее, поэтому версии одинаковых строк на всех устройствах
   совпадают. До перехода (протокол 1) уже накопленные «будущие» версии остаются (известный дефект канона §22.12),
   п. 2 применяется к новым изменениям.
6. Если `|local_now − trusted_now| > 2 мин` — предупреждение в верхней строке «Часы кассы расходятся с сервером на
   {n} мин», телеметрия `clock_skew_ms` (§10.3), конфликт `clock_skew` не чаще раза в сутки.

### 4.7 Журнал конфликтов

[ЕСТЬ] локальная таблица `sync_conflicts` с языконезависимыми деталями `{"m": kind, "a": {...}}` и переводом при показе
(`conflict_text.dart`); виды — `unique_barcode, unique_card, unique_gift_code, negative_stock, negative_gift_balance,
negative_bonus, unique_number, void_return, over_return, identity, double_void, rejected, void_redeem, join_users,
normalize`; UI — список и «отметить решённым»; конфликты видны только на кассе, которая их обнаружила (R5 §1.11).

[НОВОЕ] (ПР‑110):

| Аспект | Решение |
|---|---|
| Выгрузка | **одна модель:** конфликт — синхронизируемая строка `sync_conflicts` раздела сущности (DATABASE_SCHEMA §5.10.7; `org` или `branch_<id>`), отдельной облачной коллекции конфликтов нет. `id` = `UUIDv5('conflict:{kind}:{entity}:{entity_id}:{key}')`, где `{key}` = `trigger_doc_id` — документ, вызвавший нарушение, выбранный детерминированно: среди документов, участвующих в нарушении, первый в порядке (`doc_date`, `id`), с которым инвариант перестаёт выполняться (для `over_return` — лишний возврат, для `negative_stock` — движение, уводящее остаток в минус). Для видов без документа‑причины (`clock_skew`, `cache_drift`, `migration_v8` и т. п.) `{key}` задаётся по виду в реестре видов (OFF‑6): `device_id:yyyymmdd` или фиксированная константа. Повторяющиеся конфликты одной сущности (второй лишний возврат того же чека через месяц) получают отдельные строки; касса A и касса B, обнаружившие один и тот же конфликт, обычно создают одну строку (одинаковый `id`, LWW), а при разном наборе данных — две, которые UI группирует по `(kind, entity, entity_id)`. Сводка для Console — счётчики `telemetry.conflicts` и `org_health.open_conflicts` (DATABASE_SCHEMA §6.3.9, §6.5) |
| Статусы | один набор (DATABASE_SCHEMA §5.10.7, самоконтроль р.1 ST‑17): `status` ∈ {`open`, `acknowledged`, `resolved`, `dismissed`} (по умолчанию `open`; `statusRank`: `open` < `acknowledged` < `resolved` = `dismissed`), `acknowledged_by`/`acknowledged_at`, `resolved_by`, `resolved_at`; ссылка на корректирующий документ — `resolution_doc_type` / `resolution_doc_id` (прежние `resolved` bool + `resolution` и `correction_doc_*` заменены). Повторное открытие — новый конфликт с новым `trigger_doc_id`. Решение — правка части `u` строки (LWW с рангом статуса) |
| Кто видит | пользователи с правом `sync.conflicts.resolve` (USER_ROLES_AND_PERMISSIONS №169), на любом устройстве и в мобильном режиме; уведомления — по столбцу «Уведомление» реестра DATABASE_SCHEMA §5.10.7 |
| Рабочий процесс | для каждого вида — подсказанное действие: `negative_stock` → «Провести инвентаризацию / приход»; `void_return` → «Сторно возврата»; `over_return` → «Сторно лишнего возврата»; `negative_gift_balance` → «Списать недостачу сертификата» |
| Новые виды | `period_locked_late_doc` (§3.5), `clock_skew`, `unauthorized_change` (изменение от автора без права, §5.2, уровень 2; «учётная» часть без строки дольше 24 ч, §4.1), `partition_denied` (правила отвергли отправку), `credit_limit_offline` (офлайн‑продажи в долг на двух кассах; не путать с кодом ошибки `credit_limit`/`credit_limit_exceeded`, §3.3), `unauthorized_approval` (решение согласования без строки `approval_decisions` или от автора без права, §5.2 принцип 5b), `cache_drift`, `gl_mismatch`, `marking_double_sale` / `marking_double_receipt` (код маркировки продан / принят дважды), `double_replace` (две офлайн‑«правки» одного документа, §3.3). **Полный список видов, `{key}`, обнаруживающий и уведомления — только реестр DATABASE_SCHEMA §5.10.7**; этот документ новых имён не вводит (самоконтроль р.2 CMP‑19: прежние `credit_over_limit`, `approval_forged`, `marking_reused` заменены именами реестра) |
| Поддержка | Console видит число открытых конфликтов по видам (агрегат `telemetry.conflicts` / `org_health.open_conflicts`), без деталей бизнес‑данных |

### 4.8 Подписки устройств

| Устройство / роль | Разделы | Примечание |
|---|---|---|
| Касса (профиль `pos` или `backoffice`) | `org` + `branch_<свой филиал>` | касса не хранит данные других филиалов; межфилиальное — онлайн (§4.10) |
| Компьютер бэк‑офиса филиала (управляющий, кладовщик; профиль `backoffice`) | `org` + разделы филиалов, заданные при привязке (`members.branch_ids` учётной записи устройства — из области привязавшего человека, канон §10) | область устройства фиксирована; сотрудник с PIN видит в UI только филиалы своей роли |
| Компьютер владельца, администратора, бухгалтера (`backoffice`, `all_branches`) | `org` + все филиалы; `org_restricted` — только при `members.payroll_access` (P‑8) | полные кэши, GL, P&L; зарплата — только на устройствах с доступом к ней |
| Любое устройство профиля `pos` | **никогда** `org_restricted` | зарплатные данные на кассы не попадают (P‑8) |
| Телефон владельца — режим `full` (**по умолчанию**, канон §3) | `org` + все разрешённые филиалы | канон §3 |
| Телефон владельца — режим `summary` [НОВОЕ] (**только по выбору владельца**, предлагается при > 3 филиалах) | только `org` + облачные сводки (`orgs/{orgId}/aggregates/…`, §5.1) | требует функций агрегации (Blaze); без них недоступен |
| Console | ни одного раздела | только платформенные данные и агрегаты (§6) |

Смена области устройства (владелец/администратор добавил филиал в `members/{uid}.branch_ids` учётной записи
устройства) → устройство подписывается на новый раздел и проходит его начальную загрузку
(§4.9). **Снятие филиала — двухфазное** (BUSINESS_LOGIC OP‑M22‑12, самопроверка р.1 SYNC‑14): если сразу убрать
филиал X из `members.branch_ids`, правило `inScope` тут же отклонит отправку в `branch_X`, а неотправленные офлайн‑документы
филиала X не попадут в облако никогда.
1. **Слив.** Редактор области (SCR‑STF‑03 / SCR‑SET‑11) переносит X в `members.branch_ids_draining` с `drain_until`
   (по умолчанию +7 дней) [НОВОЕ; поля — добавить в DATABASE_SCHEMA §6.3.2]. Для такого раздела правила разрешают
   **только** `create` в `changes` (отправку), но не чтение (функция `draining` в эскизе §5.2). Устройство показывает
   «Доступ к филиалу {X} снимается: отправляем неотправленные данные ({n})» и новых документов филиала X не создаёт.
2. **Окончательное снятие.** Редактор видит число неотправленных изменений устройства по разделу (телеметрия
   `pending_by_partition`, §10.3) и снимает филиал, когда их 0 или истёк `drain_until`; при остатке — предупреждение
   ERR‑M22‑026 и предложение экспорта на самом устройстве (OP‑M22‑07).
3. **Очистка.** Под `sync_flags.purging_partition = 'branch_<X>'` и `withSyncSuppressed` строки раздела удаляются
   локально **без** записи в outbox, курсор удаляется, аудит `sync.partition_purge` (warning). Облачная копия не
   затрагивается.

### 4.9 Начальная загрузка новой кассы (bootstrap)

[ЕСТЬ]: подключение = воспроизведение всего журнала с `seq` 0 (`sync_service.dart:899`); журнал не сжимается и растёт
бесконечно (канон §22.12; правила запрещают удаление).

| Вариант | Как | Плюсы | Минусы | Когда |
|---|---|---|---|---|
| A. Воспроизведение | `pull` всех изменений раздела с 0 | работает сейчас, без функций | число чтений = число изменений за всю жизнь; на Spark первая загрузка > ~20 тыс. строк не помещается в сутки (R5 §1.19) | Spark, малые организации |
| B. Серверный снимок раздела | задание `buildPartitionSnapshot` применяет изменения раздела до `seq = S` **тем же движком слияния D‑025** и пишет итоговое состояние строк (формат ниже, NDJSON + gzip) в Storage; устройство скачивает, импортирует, ставит курсор = S и догружает хвост | 1 загрузка файла вместо сотен тысяч чтений; позволяет сжимать журнал | нужен Blaze; хранение снимков; движок слияния на сервере — Dart (ниже) | после Blaze — по умолчанию |
| C. Клиентский снимок | устройство владельца с полной подпиской выгружает снимок раздела (тот же формат, из своей БД и `sync_row_versions`) в Storage `snapshots/{org}/{p}/` по кнопке (пути и доступ — §5.2 «Cloud Storage»; раздел `org_restricted` — только устройство с `payroll_access`) | без функций | доверие к клиенту (устройство и так может писать изменения), нагрузка на ПК владельца; снимок отражает только уже забранные этим устройством изменения (S = его курсор) | переходный вариант |
| D. Горизонт хранения на кассе | касса хранит документы филиала за N месяцев + входящие остатки (контрольные документы при закрытии периода) | ограничивает размер БД кассы | сложнее отчёты кассы; нужны документы входящих остатков | этап 3, по результатам замеров |

```mermaid
sequenceDiagram
  participant D as Новое устройство
  participant F as Cloud Functions
  participant S as Storage
  participant FS as Firestore
  D->>F: redeemPairingCode(code, device_pubkey)
  F-->>D: учётная запись устройства (members.status = pending), org, branch
  Note over D: «Подтвердите устройство» на установке, создавшей код (SET-10): имя, платформа, отпечаток ключа
  D->>FS: членство active после подтверждения оператором (§5.2)
  D->>FS: прочитать partitions/org и partitions/branch_X
  FS-->>D: next_seq и сведения о последнем снимке
  alt есть снимок не старше 7 дней
    D->>S: скачать snapshot_org_S1.ndjson.gz
    D->>D: импорт строк, пересчёт кэшей, cursor_org = S1
    D->>S: скачать snapshot_branch_X_S2.ndjson.gz
    D->>D: импорт, cursor_branch = S2
  else снимка нет
    D->>FS: pull с seq 0 страницами
  end
  D->>FS: pull хвоста seq больше курсора
  D->>D: verifyAll, setup_done
```

**Содержимое снимка.** «Последняя версия каждой строки» недостаточна: импорт такой строки потерял бы версии частей,
«липкие» статусы и удаления, и после компакции устройство с отстающими данными могло бы, например, «воскресить»
аннулированный чек. Поэтому строка снимка — состояние, **уже слитое по правилам D‑025**, со всеми метаданными слияния:

| Поле строки снимка | Смысл |
|---|---|
| `entity`, `entity_id`, `partition` | адрес строки |
| `row` | слитые значения столбцов «правки человека» и «учёта» (кэшевые столбцы не включаются) |
| `u`, `s` | `{version, device_id}` каждой части — эффективные версии (§4.6), по ним импорт заполняет `sync_row_versions` |
| `sticky` | применённые «липкие» статусы (`voided`, `reversed`, `completed` и др., `stickyStatus`) — побеждают независимо от версии и при импорте сохраняются |
| `initial_status` | признак «начального» статуса строки (как `initialStatus` движка) |
| `deleted` | маркер удаления `{version, device_id}`; удалённая строка остаётся в снимке «надгробием», пока существует хотя бы одно изменение раздела до границы компакции |
| `first_seq`, `first_received_at` | `seq` и серверное время первого появления строки (нужны правилу позднего документа PL‑2a и порядку конфликтов) |

Импорт пишет строки и `sync_row_versions` одной транзакцией под подавлением триггеров (`sync_flags.applying`), затем
пересчитывает кэши. Чтобы серверный снимок был побайтно равен состоянию клиента, **логика слияния выносится в чистый
Dart‑пакет** (`dd_sync_core`: LWW по частям, липкие и начальные статусы, удаления, ограничение версий §4.6), который
используют и DreamPOS, и задание построения снимка (Dart AOT в Cloud Run job по расписанию — [УТОЧНИТЬ] на спайке;
переписывать слияние на TypeScript запрещено — два движка неизбежно разойдутся). Тест: снимок + хвост на новом
устройстве = состояние устройства, забравшего весь журнал (свойство из §11.2).

**Сжатие журнала (компакция) [НОВОЕ, Blaze]:** после снимка на `seq = S` изменения раздела с `seq ≤ S − R`
(`R` — запас, например 30 дней изменений) удаляются функцией `compactPartition`; правила продолжают запрещать удаление
клиентам. Надгробия удалённых строк и липкие статусы живут в снимке, поэтому удаление старых изменений не меняет
результат слияния. Устройство, чей курсор отстал ниже границы компакции (касса долго была выключена), получает от
`pull` признак `cursor_compacted` и проходит повторную загрузку по снимку **без потери своих неотправленных изменений**
(outbox отправляется после загрузки, LWW решает). Срок «отставания» до повторной загрузки — 30 дней [ОЦЕНКА,
РЕШЕНИЕ ВЛАДЕЛЬЦА вместе со стоимостью хранения].

Оценка объёма начальной загрузки для каталога 50 000 SKU [ОЦЕНКА; допущения: ~1 КБ на изменение в Firestore вместе с
конвертом, gzip‑сжатие NDJSON в 5–8 раз]:

| Состав раздела `org` | Строк |
|---|---|
| товары 50 000 + варианты 50 000 (продуктовый магазин; для одежды — × 3) | 100 000 |
| штрихкоды ~60 000, позиции 2 прайс‑листов ~100 000 | 160 000 |
| клиенты 20 000 + журнал клиентов ~40 000, прочие справочники ~5 000 | 65 000 |
| **итого** | **≈ 325 000 строк** |
| Вариант A: чтений Firestore / трафик | ≈ 325 000 чтений / ≈ 325 МБ; на Spark — 7 суток квоты (при лимите 50 тыс./сутки на весь проект) |
| Вариант B: трафик / время на канале 10 Мбит/с | ≈ 40–65 МБ / ≈ 1 мин загрузки + импорт; плюс хвост изменений |

### 4.10 Межфилиальные чтения (онлайн по запросу)

| Сценарий | Механизм без функций (Spark) | С функциями (Blaze) | Без связи |
|---|---|---|---|
| Возврат по чеку другого филиала (канон §3) | QR/штрихкод на чеке кодирует `sale_id`; касса читает **одним `get`** документ `orgs/{orgId}/receipt_lookup/{sale_id}` (ниже) — шапка, строки, оплаты и уже возвращённое количество по строкам; держит его **во временной памяти** (не в своей БД) и оформляет возврат по P‑7. Чтение раздела чужого филиала не требуется (правило чтения `changes` его и не разрешает кассе) | плюс индекс номеров `orgs/{orgId}/doc_index/{series}-{number}` → `sale_id` (проекция `projectChanges`) → поиск по номеру, набранному вручную | «возврат без чека» с подтверждением менеджера (канон §3) |
| Остатки других филиалов (канон §4) | каждое устройство филиала с полной подпиской публикует снимки остатков `orgs/{org}/stock_snapshots/{warehouse_id}_{chunk}` (5 000 вариантов на документ, только изменившиеся части, не чаще раза в 15 мин) | проекция функцией из изменений | последний снимок с отметкой «по состоянию на {время}» |
| «Где IMEI / серийный номер» | `serial_units` — раздел `org`, есть локально на всех устройствах | — | работает офлайн |
| История покупок клиента в других филиалах | запрос по разделам филиалов `where entity == 'sales'` с фильтром нельзя (данные в payload) → только сводка `customers.total_spent/visits` | проекция `orgs/{org}/aggregates/customers/{id}` | локальные данные своего филиала |
| Подтверждение удалённого запроса (`approval_requests`) | раздел `org`, телефон владельца забирает при опросе; решение — отдельная чувствительная строка `approval_decisions` от установки с привязанным подтверждающим (§5.2 принцип 5b) | + push FCM | PIN менеджера на месте (D‑018) |

Правило: результат межфилиального запроса **не записывается** в локальную БД как синхронизированные строки чужого
раздела (иначе нарушится P‑1 и подписка); возврат по чужому чеку создаёт документ возврата в разделе **`org`** (P‑7) со
ссылкой на чужой чек (`original_sale_id`, `original_partition`) — денормализованные поля строк копируются в возврат.

**`orgs/{orgId}/receipt_lookup/{sale_id}` [НОВОЕ]** — карточка чека для межфилиального возврата (только для организаций
с ≥ 2 филиалами; для одного филиала не пишется):

| Аспект | Решение |
|---|---|
| Поля | **Шапка:** `sale_id`, `branch_id`, `legal_entity_id`, `series`, `number`, `sold_at`, `currency`, `total`, `customer_id` (без имени и телефона), `bonus_earned`, `earn_base`, фискальные реквизиты исходного чека `fiscal_sign`, `fiscal_number`, `fiscal_receipt_id` (нужны фискальному возврату). **`lines`** [{`sale_item_id`, `line_no`, `variant_id`, `name`, `qty`, `unit_price`, `discount`, `total`, `tax_rate`, `vat_amount` (накопительное правило D‑009), `serial_unit_id`, `batch_id`, `marking_code`, `warranty_until`, `unit_cost`, `cost_total`, `cost_estimated`, `moves` [{`sub`, `batch_id`, `serial_unit_id`, `component_variant_id`?, `qty`, `cost_amount`}] — копия движений `stock_movements` продажи этой строки (партии FEFO, серийные единицы, компоненты комплекта) для отрицания движений продажи по INVENTORY_LOGIC §2.9 (ПР‑ИЛ‑05)}]. **`payments`** [{`payment_id`, `line_no`, `method`, `payment_method_id`, `amount_base`, `currency_code`, `reference` (RRN), `payment_transaction_id`, `gift_card_id`, `installment_plan_id`}]. **`returns`** {`return_id`: {`branch_id`, `at`, `items` {`sale_item_id`: qty}, `moves` {`sale_item_id`: [{`sub`, `qty`}]}, `refunds` {`payment_id`: `amount_base`}}} — разбивка по возвратам; итоги `returned_qty` {`sale_item_id`: qty} и `refunded_base` {`payment_id`: amount} — производные (Σ по `returns`, пересчитываются при каждой записи); `voided` bool, `updated_at`. Себестоимость и движения — **служебные поля**: интерфейс кассы их не показывает (себестоимость — только с `catalog.cost.view`) |
| Кто пишет | касса‑продавец — в той же транзакции Firestore, что и отправка изменений чека; каждый возврат (в любом филиале) — в транзакции отправки своих изменений добавляет ключ `return_id` в `returns` и пересчитывает итоги; **аннулирование (сторно) возврата удаляет его ключ** из `returns`, итоги пересчитываются; аннулирование чека ставит `voided` |
| Правила | `get` — любой активный участник организации; `list` — запрещён (id = UUID чека, перебор невозможен); `create` — устройство филиала `branch_id`; `update` — только поля `returns`, `returned_qty`, `refunded_base`, `voided`, `updated_at`; в `returns` за одну запись добавляется или удаляется ровно один ключ (`diff(...).affectedKeys().size() == 1`); монотонность проверяется **только** для `voided` (`false → true`) — количества могут уменьшиться после аннулирования ошибочного возврата |
| Межфилиальный возврат и себестоимость (ПР‑ИЛ‑05) | приход возвращённого товара — **отрицание собственных движений продажи** из `lines[].moves` по алгоритму INVENTORY_LOGIC §2.9 (ПР‑ИЛ‑05; FINANCIAL_LOGIC §3.5.5): серийная строка — та же единица; партии — партия, выбранная или отсканированная кассиром, иначе в **обратном порядке FEFO** продажи **целыми единицами**; комплект — компонент без партий пропорционально, партионный компонент — `r × k_i` целых единиц в обратном порядке FEFO; возврат, исчерпывающий строку или партию, забирает остаток себестоимости; себестоимость возврата = Σ его движений (не `unit_cost × qty`). Движение `return` пишется в склад возвращающего филиала (P‑7) с той же партией и серийной единицей и `cost_amount` из копии; уже возвращённое по партиям берётся из `returns[*].moves`. Карточка без `moves` (чек v7 или до перехода) — себестоимость по `unit_cost` строки, партия — обязательным сканом, как при возврате без чека (INVENTORY_LOGIC §2.9, §4.5) |
| Офлайн / задержка | чек ещё не отправлен кассой‑продавцом → «Чек не найден в облаке: касса филиала {branch} ещё не синхронизировала его. Оформите возврат без чека с подтверждением менеджера или повторите позже» |
| Гарантия | карточка — подсказка для UI (не даёт вернуть больше остатка при связи); **источник истины** — документы возврата в `org` (P‑7): повторный возврат того же чека в третьем филиале при плохой связи обнаруживается как `over_return` на устройствах филиала‑продавца и на полных подписках |
| Стоимость | +1 запись на чек и +1 на возврат [ОЦЕНКА: ≈ +8 % записей для организаций с ≥ 2 филиалами] |

### 4.11 Оценки трафика и стоимости

**Допущения [ОЦЕНКА]:** чек — 3 строки, 1,1 оплаты; клиент указан в 30 % чеков; лояльность включена; касса открыта 12 ч;
опрос раз в 30 с (`SyncSchedule`, `sync_service.dart:316-332`); 300 чеков/касса/сутки; изменения на чек в целевой модели:
шапка 1 + строки 3 + оплаты 1,1 + движения склада 3 + движения денег 1,1 + журнал клиента и «учётная» часть клиента
0,6 + аудит 0,1 + фискальный чек 1 ≈ **11** (сейчас ≈ 2 + 3k = 11 по формуле `firebase-sync.md`, но с другой
структурой: движение кэша `products.stock_qty` уходит как «учётная» часть товара; в целевой модели `stock_balances` не
синхронизируется). Отправка: одна транзакция на чек в раздел филиала + одна в `org` в 60 % чеков; записи = изменения + 2
на транзакцию; чтения в транзакции отправки = изменения + 2 (текущий `push` делает `batchGet` всех документов изменений,
`firebase_transport.dart:856-922`). Пустой опрос раздела = 2 чтения (запрос + `exists()` в правилах, R5 §1.19).
Устройство забирает и **свои** изменения (движок их не пропускает — так сейчас обнаруживается скопированная база;
оптимизация O‑3 ниже переносит эту проверку на `devices/{id}.last_push_seq`).

| Профиль | S: 1 филиал, 1 касса, телефон владельца 1 ч/сут | M: 3 филиала × 2 кассы, ПК владельца 12 ч, телефон 1 ч | L: 20 филиалов × 3 кассы, ПК владельца и бухгалтера, 2 телефона в режиме `summary` |
|---|---|---|---|
| чеков в сутки | 300 | 1 800 | 18 000 |
| записей в сутки | ≈ 4 200 | ≈ 25 200 | ≈ 252 000 |
| чтений: транзакции отправки | ≈ 3 900 | ≈ 23 400 | ≈ 234 000 |
| чтений: забор изменений | ≈ 7 100 | ≈ 85 000 | ≈ 1 640 000 |
| чтений: пустые опросы | ≈ 6 200 | ≈ 47 000 | ≈ 467 000 |
| **чтений в сутки, итого** | **≈ 17 000** | **≈ 155 000** | **≈ 2 340 000** |
| рост журнала (без компакции) | ≈ 100 МБ/мес | ≈ 600 МБ/мес | ≈ 6 ГБ/мес |
| исходящий трафик (забор) | ≈ 0,2 ГБ/мес | ≈ 2,5 ГБ/мес | ≈ 50 ГБ/мес |

Вывод: **квоты Spark (50 000 чтений и 20 000 записей в сутки на весь проект, общие для всех арендаторов) не покрывают
даже одного арендатора M**, а S — 2–3 арендатора; канон §21 («хватит на 3–4 магазина») верен только для одиночных
магазинов. Стоимость на Blaze = чтения × цена + записи × цена + хранение × цена + трафик × цена по прайсу Firestore для
`europe-west3` на дату расчёта — **[ЦЕНА]**, расчёт по этой таблице делается в SUBSCRIPTION_LOGIC.md (себестоимость
тарифа) после решения о Blaze.

**Оптимизации (в порядке выгоды) [НОВОЕ]:**

| # | Оптимизация | Эффект [ОЦЕНКА] | Условие |
|---|---|---|---|
| O‑1 | Адаптивный опрос: 30 с при активности (продажа/правка за последние 10 мин), 2 мин в простое, 5 мин ночью; немедленный опрос после локальной записи (дебаунс 3 с — как сейчас) | −50…70 % пустых опросов | клиент |
| O‑2 | Отправка без чтения каждого изменения: `commit` с предусловием `exists: false` на документах изменений; при отказе (повтор после потерянного ответа) — текущий путь с `batchGet` | −90 % чтений отправки | клиент + правила |
| O‑3 | Не забирать свои изменения — **только при непрерывности**: если первый `seq` своей транзакции отправки == `cursor[p] + 1`, курсор сдвигается на последний свой `seq` (цепочка подряд идущих своих транзакций — так же); иначе (между курсором и своим `seq` есть чужие изменения) — обычный забор с `cursor[p]`: запрос Firestore с сортировкой по `seq` не умеет отфильтровать «не свои», а сдвиг через дыру потерял бы чужие изменения. Проверка «копии базы» — отдельно по `devices/{id}.last_push_seq` {раздел: seq} (§5.1; пишет само устройство, только рост): значение в облаке больше локального → под тем же `device_id` отправляла другая установка → флаг `reidentify_pending`, проведение блокируется до повторной привязки кодом (§5.2 «Восстановленная копия»). Тест: две кассы отправляют вперемешку → обе получают все изменения друг друга | −(доля своих изменений) чтений забора: для S ≈ −45 % (для одной кассы в разделе); при нескольких активных кассах — меньше | клиент + правила |
| O‑4 | Режим `summary` телефона владельца | телефон не читает разделы филиалов | Blaze (агрегаты) |
| O‑5 | Компакция журнала после снимков | хранение ограничено ~30 днями изменений + снимки | Blaze |
| O‑6 | Push‑уведомление «раздел продвинулся» (FCM) для ПК бэк‑офиса → опрос раз в 5 мин | −80 % пустых опросов бэк‑офиса | Blaze, Android/FCM; для Windows FCM недоступен [УТОЧНИТЬ] → остаётся O‑1 |
| O‑7 | Объединение отправок в раздел `org` (окно 15 с для изменений только журналов клиентов) | меньше транзакций на «горячем» счётчике `org` | клиент |

**«Горячий» счётчик раздела.** Каждая отправка обновляет документ раздела (`next_seq`; в протоколе 1 —
`stores/{id}.nextSeq`) в транзакции; Firestore рекомендует
порядка 1 устойчивой записи в секунду на документ [УТОЧНИТЬ актуальный лимит], транспорт сдаётся после 5 отказов
`ABORTED` (`firebase_transport.dart:76`). Раздел филиала (2–5 касс) далёк от предела; раздел `org` получает отправки всех
касс организации (журналы клиентов) — у профиля L ≈ 60 касс × 1 отправка в 1–2 мин ≈ 0,5–1 транзакции/с — **на пределе**.
Меры: O‑7 (объединение), увеличение числа повторов с джиттером, телеметрия `ABORTED`; для организаций > 40 касс
[ОЦЕНКА] — отдельный раздел `org_ledger` для журналов клиентов (снимает нагрузку записей справочников) или серверный
секвенсор (функция) — решение после нагрузочного теста (§11.2).

### 4.12 Переход «журнал магазина → разделы» (cutover)

1. Выпуск версии клиента, которая понимает и `stores/{id}` (протокол 1), и `orgs/{org}` (протокол 2), но пишет в старый
   журнал; миграция схемы v7 → v8 на устройствах (DATABASE_SCHEMA §4, §8).
2. Владелец запускает «Перенос в DREAM DEV» («Перевод магазина на организацию») на своём устройстве — это
   **устройство‑лидер** (DATABASE_SCHEMA ч.2 §6.9, §8.4). Предусловие лидера: своя очередь `sync_outbox` пуста и журнал
   `stores/{id}/changes` получен до головы (`pull_cursor == nextSeq`, DATABASE_SCHEMA §8.1 п. 5). Отстающие кассы (по
   полю протокола 1 `stores/{id}/devices/*.lastSeenAt` и признаку «очередь пуста» в телеметрии) показываются списком с
   предупреждением «синхронизируйте все кассы перед обновлением», но переход не запрещают: после заморозки (шаг 3) их
   записи в старый журнал отклоняются и остаются в их `sync_outbox`, а после обновления уходят в разделы (шаг 4).
3. **Сначала заморозка** (DATABASE_SCHEMA ч.2 §6.9 п. 3 и §8.4; DEVELOPMENT_ROADMAP ПР‑RM‑08; самопроверка р.1 SYNC‑5).
   Лидер **одной транзакцией Firestore** ставит `stores/{id}.migratedTo = 'orgs/{orgId}'` с предусловием
   `stores/{id}.nextSeq == свой pull_cursor`; если не совпало — снова pull до головы и повтор. С этого момента правила
   отклоняют запись в `stores/{id}/changes` (`PERMISSION_DENIED`), а изменения касс v7 остаются в их outbox. Заморозка
   после выгрузки (прежняя редакция этого пункта) теряла данные: изменения, которые кассы v7 отправляли в старый журнал,
   пока лидер мигрировал и выгружал (на Spark — до нескольких суток), помечались у них отправленными, но в разделы не
   попадали никогда. **Только после заморозки** лидер выполняет локальную миграцию (DATABASE_SCHEMA §8, включая
   агрегатные шаги §8.4) и создаёт `orgs/{orgId}` (**`orgId` = `storeId`** — тот же UUID, как DATABASE_SCHEMA §6.9;
   `legacy_store_id`, `cutover_at = request.time`), филиал «Основной», разделы `org`, `org_restricted` и
   `branch_<основной>`, документы подписки
   `billing_subscriptions/{orgId}` (+ `items`) и `orgs/{orgId}/billing/entitlement` (§5.2; режим S — пакетом создания,
   как при регистрации). **Коды серий переносятся:** каждый `stores/{id}/codes/{code}` (v7) →
   `orgs/{orgId}/series_codes/{code}` с полями DATABASE_SCHEMA §6.3.6 (`kind = 'device'`, тот же `device_id`,
   `register_id`, `allocated_at`), `stores/{id}.nextCode` → `orgs/{orgId}.next_code` — иначе новые устройства получили бы уже занятые буквы и номера
   документов `A-15` совпали бы. Устройство владельца ограничивает накопленные версии (§4.6, п. 5), регистрирует своё
   устройство кодом привязки (§5.2) и выгружает все строки в разделы (аналог `enqueueEverything`,
   `sync_service.dart:909-923`, с маршрутизацией).
4. **Каждая касса перепривязывается** (§5.2, ПР‑114): владелец создаёт код привязки на кассу,
   касса получает собственную учётную запись устройства с профилем и тем же `device_id`, сохраняет свою букву серии
   (запись `series_codes/{code}` перенесена в шаге 3) и локальный счётчик `counters`; учётная запись владельца с кассы
   удаляется (выход и очистка токенов, ПР‑124). Затем касса выполняет локальную миграцию **без агрегатных шагов** (их
   строки приходят от лидера, DATABASE_SCHEMA §8.4) и ограничение версий с тем же `cutover_at`, подключается к
   организации как «тот же магазин» (данные совпадают, объединения двух непустых баз нет — правило D‑025 не
   нарушается), **сначала отправляет** свою очередь — в том числе изменения, отклонённые старым журналом после
   заморозки, — и затем забирает разделы с `seq = 0` (совпадающие строки — пустые операции LWW). Касса v7, не
   обновлённая вовремя, получает отказ правил и показывает свою ошибку синхронизации; данные остаются в её файле и
   переносятся после обновления (DATABASE_SCHEMA ч.2 §6.9 п. 5).
5. Старый журнал хранится только для чтения 90 дней, затем удаляется функцией (после Blaze) или вручную.

Подробный план работ и откат — DEVELOPMENT_ROADMAP.md.

---

## 5. Облачная архитектура (Firebase)

### 5.1 Модель данных Firestore (сводка)

Полные формы документов, поля и индексы — **DATABASE_SCHEMA.md §6**; **имена коллекций и полей — по DATABASE_SCHEMA §6.2**
(источник имён; SUBSCRIPTION_LOGIC §2.14). Коллекции, которых в DATABASE_SCHEMA ещё нет, помечены «[НОВОЕ: SA]» и
должны быть добавлены туда при сведении. Имена полей — `snake_case` (соглашение §4.3). Здесь — дерево, писатели и
читатели. Режимы исполнения: **S** — Spark, без функций; **B** — Blaze, с функциями (SUBSCRIPTION_LOGIC §9.1, ПР‑СУБ‑11).

```text
app_config/global                               мин. версия, sync_proto_min/current, техработы, источники курсов
platform_staff/{uid}                            персонал платформы (роль, статус, 2FA)
platform_audit/{eventId}                        журнал действий платформы, только добавление
feature_flags/{flagKey}                         флаги функций (ops, release, kill switch), без данных арендаторов
announcements/{id}                              объявления для всех (без адресации организациям)
org_notes/{noteId}                              внутренние заметки платформы об организации
tickets/{ticketId}/messages/{messageId}         обращения в поддержку (+ diagnostics_path, §10.2)
metrics_daily/{yyyymmdd}, org_health/{orgId}    модели чтения Console (режим B — функции; режим S — задание Console)
fx_rates/{source}_{yyyymmdd}                    курсы ЦБ
pairing_codes/{id}                              коды привязки устройств: org_id, branch_id, register_id, profile,
                                                created_by, expires_at, used_by_uid, device_pubkey, wrapped_pin_key (§5.2);
                                                id: режим B — {org_id}_{codeHash} (только функции), режим S — sha256(10‑символьного кода)
pairing_throttle/{key}                          [НОВОЕ: SA] счётчики неудачных погашений по вызывающему (только функции, §5.2)
billing_plans/{planId}/versions/{version}       тарифы и их версии (пробный период — текущая версия `business`, SUBSCRIPTION §7.1)
billing_coupons/{code}
billing_subscriptions/{orgId}/items/{itemId}    подписка организации и её позиции (клиенту — чтение по `billing.view`;
                                                режим S — однократное создание пробной подписки, §5.2)
billing_invoices/{id}, billing_payments/{id}    счета и платежи (запрос `where org_id ==`)
billing_usage_snapshots/{orgId}_{yyyymmdd}      снимки использования
billing_mrr_events/{eventId}                    движения MRR
orgs/{orgId}                                    name, environment, data_region, status (active | blocked | archived, ниже),
                                                sync_proto_min, next_code, active_register_devices, active_branches,
                                                active_members, pin_key_epoch, legacy_store_id, cutover_at
  members/{uid}                                 access, device_profile, branch_ids, all_branches, device_id, user_id,
                                                bound_uid, bound_user_id, bound_until, perms, payroll_access,
                                                pairing_code_hash, status (pending | active | disabled | revoked)
  invites/{inviteId}                            приглашения сотрудников (по e-mail, DATABASE_SCHEMA §6.3.2)
  devices/{deviceId}                            auth_uid, register_id, branch_id, device_code, profile, status, last_seen_at,
                                                last_push_seq {раздел: seq}, health
    license/current                             подписанный токен лицензии устройства — единственный путь лицензии
                                                (DATABASE_SCHEMA §6.3.13; клиенту — чтение своего)
  series_codes/{code}                           уникальность кода серии: kind, device_id, register_id, allocated_at
                                                [ЕСТЬ как stores/{id}/codes]
  billing/entitlement                           права по тарифу: статус, features, limits (клиенту — чтение)
  billing/payer, billing_requests/{requestId}   реквизиты плательщика и запросы организации к биллингу
                                                (`billing.manage`; DATABASE_SCHEMA §6.2)
  support_sessions/{sessionId}                  сеанс поддержки = согласие владельца и сеанс в одном документе
                                                (DATABASE_SCHEMA §6.3.8): requested_by, ticket_id, reason, granted_by,
                                                granted_at, allow_pii, allow_write, modules, starts_at, expires_at,
                                                status (requested | active | declined | ended | revoked | expired),
                                                ended_at, ended_by, revoked_at (прежние верхнеуровневый
                                                support_sessions и support_grants/{staffUid} объединены, р.2 CMP‑19)
  partitions/{partitionId}                      'org' | 'branch_<id>' | 'org_restricted' (P‑8); next_seq, has_data,
                                                snapshot_id, snapshot_seq, retained_from_seq
    changes/{changeId}                          конверт v2 (§4.3), только создание
    snapshots/{snapshotId}                      метаданные снимка раздела (файл — Cloud Storage, §5.2)
  receipt_lookup/{saleId}                       [НОВОЕ: SA] карточка чека для межфилиального возврата (§4.10)
  stock_snapshots/{warehouseId_chunk}           [НОВОЕ: SA] снимки остатков для межфилиальных запросов
  doc_index/{key}, aggregates/{kind}/{id}       [НОВОЕ: SA] проекции (функции)
  outbound/{id}                                 [НОВОЕ: SA] очередь Telegram / SMS / e-mail / push
  announcements/{id}, feature_overrides/{flagKey}  адресные объявления и флаги организации
  telemetry/{deviceId}_{yyyymmdd}               дневные счётчики устройства, сводки сбоев без персональных данных
users/{uid}/orgs/{orgId}                        индекс «мои организации» [ЕСТЬ как users/{uid}/stores]
```

Конфликты синхронизации — не отдельная коллекция, а строки `sync_conflicts` разделов (§4.7).

`orgs/{orgId}.status` — **операционный** статус организации, отдельный от статуса подписки: `active` (обычная работа),
`blocked` (аварийный выключатель: правила отказывают в записи — атака на стоимость, мошенничество, запрос владельца),
`archived` (после `cancelled` + срок хранения, канон §12: только чтение и экспорт). Статус подписки
(`trialing … archived`) живёт в `billing_subscriptions/{orgId}` и `orgs/{orgId}/billing/entitlement` и ограничивает
работу через лицензию на клиенте (§7), а не через правила записи: касса в `past_due`, `restricted` и даже `suspended`
обязана выгрузить уже проведённые продажи.

> Сведено (самопроверка р.1 XDOC‑03/SEC‑8, С‑1 закрыт): DATABASE_SCHEMA §6.3.1 принял операционный статус
> `active` | `blocked` | `archived` отдельно от статуса подписки (прежнее «зеркало подписки» `suspended`/`cancelled`
> отменено). Блокировку и разблокировку пишет только операция Console OP‑35 (SUBSCRIPTION_LOGIC §9.3; право
> `platform.orgs.manage`, только `platform_owner` и `platform_admin`, повторный второй фактор; `platform_audit`
> `org.block` / `org.unblock`); `archived` — `archiveCancelledOrgs` (§5.3) или Console.

| Коллекция | Пишет | Читает | Статус |
|---|---|---|---|
| `orgs/{org}` | создатель (режим S) / функция `registerOrganization` (режим B); `status` — только функции/Console по OP‑35 (только `platform_owner`/`platform_admin`; режим S — Console прямой записью с `platform_audit`, §5.3); счётчики `active_*` — в транзакциях привязки, создания филиала, принятия приглашения (монотонно в пакете, правила) | участники | [ЧАСТИЧНО]: сейчас `stores/{id}` (`firestore.rules:51-87`) |
| `members` | владелец/админ; самозапись по приглашению или коду привязки (правила; после кода — `status = 'pending'` до подтверждения, §5.2); человек — поля привязки `bound_*` устройств своей области | участники (по матрице §5.2) | [ЧАСТИЧНО]: сейчас только `owner`, остальные — вручную в консоли Firebase |
| `devices`, `series_codes` | устройство при привязке; `status` — владелец/админ; `health`, `last_seen_at`, `last_push_seq` (только рост) — само устройство | участники | [ЧАСТИЧНО] |
| `partitions/*/changes` | **только учётные записи устройств** с доступом к разделу (§5.2) | они же | [НОВОЕ] (сейчас `stores/{id}/changes`) |
| `billing_subscriptions` (+ `items`), `orgs/{org}/billing/entitlement`, `orgs/{org}/devices/{d}/license/current` | режим B — только функции (Admin SDK); режим S — Console прямой пакетной записью с `platform_audit/{command_id}`, а пробную подписку и `entitlement` клиент создаёт **один раз** в пакете регистрации (§5.2) | `entitlement` — активные участники; подписка — `billing.view`; токен — своё устройство | [НОВОЕ] |
| `billing_invoices`, `billing_payments`, `billing_usage_snapshots`, `billing_mrr_events` | режим B — функции; режим S — Console (с `platform_audit`); клиент — только `billing_payments` в статусе `pending` (уведомление о переводе; право `billing.pay`, USER_ROLES №157) | счета и платежи — `billing.view` своей организации (USER_ROLES №156; DATABASE_SCHEMA §6.6); персонал по ролям биллинга | [НОВОЕ] |
| `orgs/{org}/billing/payer`, `orgs/{org}/billing_requests` | клиент с `billing.manage` (№158, только владелец — [РЕШЕНИЕ ВЛАДЕЛЬЦА] USER_ROLES №158); функции | `billing.manage`; персонал по ролям биллинга | [НОВОЕ] |
| `orgs/{org}/support_sessions` | создание (`requested`) — только функция по запросу сотрудника поддержки (`consoleCommand_*`, `support.session_request`); владелец сам выдаёт доступ — создание сразу `active` (USER_ROLES §9.5); переходы `active`/`declined`/`revoked` и продление `expires_at` — только **владелец** (`org.support_access.grant`, `is_owner`); `ended` — функция по команде сотрудника; `expired` — функция `supportSessionExpiry` | владелец; учётные записи устройств своей организации — `get` по `support_session_id` конверта (проверка уровня 2, §5.2) и баннер на бэк‑офисе; функции. **Персонал платформы документ напрямую не читает и не пишет** (только через функции, §6.4) | [НОВОЕ] |
| `app_config`, `feature_flags`, `announcements`, `orgs/{org}/feature_overrides`, `orgs/{org}/announcements` | режим B — функции по командам Console; режим S — Console прямой записью с `platform_audit` | `app_config/global` — все, без входа; флаги, объявления — вошедшие (адресные — только своя организация) | [НОВОЕ] |
| `platform_audit`, `org_health`, `metrics_daily`, `org_notes` | режим B — только функции; режим S — Console (`platform_audit` — только в пакете с изменяемым документом, §5.3) | персонал платформы по роли | [НОВОЕ] |

### 5.2 Проектирование правил безопасности

**Принципы:**

1. **Изоляция арендаторов** — любой путь арендатора начинается с `orgs/{org}`; доступ только при наличии
   `orgs/{org}/members/{request.auth.uid}` со `status = 'active'`; `list` по `orgs` запрещён; запросы группы коллекций
   (`collectionGroup('changes')`) запрещены. Документы верхнего уровня с `org_id` (`billing_subscriptions/{org}`,
   `billing_invoices`, `billing_payments`, `pairing_codes/{id}`) читаются только по членству в этой
   организации (запрос с `org_id ==` и проверкой в правилах) либо одним `get` по неугадываемому id (код привязки
   режима S), без `list`; документы под `orgs/{org}` (`billing/entitlement`, `devices/{d}/license/current`,
   `support_sessions/{id}`) — по членству. Сеанс поддержки живёт **под путём арендатора** (`orgs/{org}/support_sessions`,
   DATABASE_SCHEMA §6.3.8), поэтому изоляция персонала платформы — та же, что для любых данных арендатора: правил,
   открывающих путь `orgs/{org}/**` сотруднику платформы, нет (принцип 6). Идентификатор организации от клиента в функциях не принимается на веру —
   выводится из членства.
2. **Класс доступа участника** (`members.access`): люди — `owner`, `admin`, `manager`, `staff`; установки — `device`.
   Это грубый уровень, который видят правила; точные права `модуль.действие` (канон §10) проверяются на клиенте в
   прикладном слое; для облачных действий людей правила дополнительно видят плоский список `members.perms`
   (DATABASE_SCHEMA §6.3.2). Связь «роль арендатора → класс доступа» — USER_ROLES_AND_PERMISSIONS.md.
3. **Область филиалов** — `members.branch_ids` (список id филиалов) и `all_branches` (bool); раздел `org` доступен всем
   активным участникам, раздел `branch_<id>` — при `all_branches` или `id ∈ branch_ids`; раздел `org_restricted`
   (P‑8) — **только** учётным записям устройств профиля `backoffice` с `members.payroll_access == true` (разбирается
   явно, до `branch_`; `all_branches` его не открывает).
4. **Отправляют изменения только учётные записи устройств.** У **каждой установки** приложения (касса, ПК бэк‑офиса,
   телефон владельца) своя учётная запись класса `device` (ПР‑114, F‑5), привязанная к одному `device_id`, области
   филиалов и **профилю** `members.device_profile`: `pos` (продажи, смены, возвраты, клиенты) или `backoffice` (всё из
   `pos` + документы бэк‑офиса и справочники; ПК кассы, где по PIN работает и бэк‑офис, привязывается как
   `backoffice`, §2.1). Правило `device_id == members/{auth.uid}.device_id` действует для **любого** отправителя, а у
   учётных записей людей `device_id` нет — поэтому человек со своим токеном не может писать в разделы ни от своего, ни
   от чужого имени (сейчас любой участник пишет от имени любого устройства — R5 §1.16, канон §22.12). Учётные записи
   людей используются только для: вызова функций, управляющих документов (`members`, `invites`, `pairing_codes`,
   решения владельца по `support_sessions`, пробная подписка и `entitlement` в пакете регистрации режима S), привязки и подтверждения
   установок и Console. На одной установке человек держит вторую
   сессию рядом с сессией устройства (REST‑транспорт хранит токены в экземпляре, F‑5).
5. **Разрешённые сущности по профилю и разделу** — правила видят поля `entity` и `parts` конверта, но не содержимое
   payload. «Учётные» изменения (`parts == 's'`) блокировки PIN (`user_pin_credentials` и `staff_pin_credentials`:
   `failed_attempts`, `locked_until`), статистики входа (`users.last_login_at`) и учётная часть клиента
   (`customers`: кэш‑колонки балансов и статистики — получатель её **не применяет**, а пересчитывает из журналов, §3.4)
   разрешены устройству любого профиля в своей области (ПР‑116). **«Учётное» изменение не может создать строку**:
   получатель применяет только `statColumns` существующей строки, а без строки откладывает изменение до прихода части
   `u` (через 24 ч — `unauthorized_change`; §4.1). Поэтому то, что правила пропускают `s` и для чувствительной сущности,
   не даёт кассе создать, например, верификатор PIN владельца.
5a. **Чувствительные сущности — только с привязанным человеком.** Изменения прав, цен, настроек, счетов и закрытия
   периода (`users` и `user_pin_credentials` с частью `u` — верификаторы только **привилегированных** сотрудников:
   владелец, администратор, сотрудники с `pin_min_length ≥ 6` — подтверждающие, обладатели прав риска К (INV‑11);
   `roles`, `role_permissions`, `user_roles`,
   `user_role_branches`, `user_permission_overrides`, `settings`, `branch_settings`, `branches`, `warehouses`,
   `registers`, `price_lists`, `price_list_items`, `price_revaluations` (+ строки), `finance_accounts`,
   `payment_methods`, `gl_accounts`, `gl_journals` (+ строки), `period_locks`, `loyalty_programs`, `promotions`,
   `notification_rules` — как в DATABASE_SCHEMA §6.3.4)
   правила принимают только от устройства профиля `backoffice`, к которому **привязан человек**: на этой установке вошёл
   участник с облачной учётной записью, и его сессия записала в документ устройства `members/{device_uid}`
   `bound_uid = request.auth.uid`, `bound_user_id` = его `members.user_id`, `bound_until` ≤ сейчас + 12 ч (правило
   привязки: человек активен, класс ≥ `manager`, устройство в его области). Конверт обязан нести
   `author_user_id == bound_user_id` и `author_cloud_uid == bound_uid`, а у привязанного человека в `members.perms`
   должно быть право, соответствующее сущности (таблица «сущность → право» генерируется из каталога
   USER_ROLES_AND_PERMISSIONS.md, как в DATABASE_SCHEMA §6.3.4). Выход человека, истечение `bound_until` или его
   отключение снимают привязку.
5b. **Решение удалённого согласования — отдельная чувствительная сущность `approval_decisions`** (id =
   `approval_request_id`; поля `decision` ∈ {`approved`, `rejected`}, `decided_by`, `decided_at`, `note` (обязательна
   при `rejected`), `grant_expires_at` (при `approved`); раздел `org`; право `approvals.remote`; схема и правило приёма —
   DATABASE_SCHEMA §3.2.7). Её правила принимают от установки **любого профиля** с привязанным человеком (телефон
   владельца, ПК бэк‑офиса; требование профиля `backoffice` из 5a для этой сущности снято) при `author_user_id ==
   bound_user_id`, `author_cloud_uid == bound_uid` и `approvals.remote` в `perms` привязанного. Получатель принимает
   решение **только** из строки `approval_decisions`, у которой `decided_by == author_user_id` конверта, и в той же
   транзакции применения переносит в `approval_requests` `status`, `decided_by`, `decided_at`, `decision_note`,
   `grant_expires_at`, а `decided_by_cloud_uid` заполняет из `author_cloud_uid` конверта (не из payload); затем заново
   проверяет `approvals.remote` и лимит `decided_by` в филиале запроса по таблицам ролей и сверяет
   `decided_by_cloud_uid` с `users.cloud_uid` пользователя `decided_by` (USER_ROLES_AND_PERMISSIONS §6.2 п. 2). Любое
   несовпадение — решение не действует (`approval_requests` остаётся `pending`), конфликт `unauthorized_approval`
   (реестр DATABASE_SCHEMA §5.10.7) + алерт владельцу. Статус
   `approved`/`rejected`, пришедший в payload `approval_requests` без соответствующей строки `approval_decisions`,
   **игнорируется**. Создание запроса `pending` остаётся обычной записью `orgEntities` любой кассы. Так касса с
   изменённым приложением не может записать «одобрено» от имени настоящего менеджера.
5c. **Верификаторы PIN рядовых сотрудников — `staff_pin_credentials`** (те же колонки, что `user_pin_credentials`,
   раздел филиала, `id = naturalId('spin', user_id, branch_id)`). Строки — для всех сотрудников, кроме
   привилегированных (5a). Часть `u` правила принимают от устройства **любого профиля** в своей области — так своя
   смена PIN на кассе (SCR‑AUTH‑15), обязательная смена после сброса и перехэширование legacy `sha256_i20000` при первом
   успешном входе доходят до остальных касс филиала. Уровень 2 (ниже): автор = `user_id` строки или у автора есть
   `staff.pin.reset` в этом филиале; иначе `unauthorized_change` и алерт. При входе устройство выбирает таблицу по
   **текущему уровню** сотрудника из локальных ролей и игнорирует строку не из своей таблицы: поддельная строка владельца
   в `staff_pin_credentials` ничего не даёт. При повышении уровня до привилегированного обязательна смена PIN на
   бэк‑офисе (INV‑11). Остаточный риск равен T3: украденная касса может сменить PIN рядового сотрудника своего филиала,
   но не владельца и не подтверждающего.
6. **Платформенный персонал не читает данные арендатора правилами вообще** — только через функцию‑прокси в рамках
   сеанса поддержки (§6.4), которая журналирует каждое обращение и в `platform_audit`, и в видимый арендатору
   `audit_log` (правила не умеют писать журнал при чтении, R5 §2.6).
7. **Биллинг и лицензии клиенту только для чтения** (`allow update, delete: if false`); единственные исключения —
   однократное создание пробной подписки (`billing_subscriptions/{org}`, `items/plan`) и `orgs/{org}/billing/entitlement`
   в пакете регистрации организации в режиме S (ниже) и уведомление о переводе `billing_payments` со статусом `pending`.
8. **Сервер не удаляет и не изменяет изменения** клиентом (`update, delete: if false`), удаление — только функция
   компакции (§4.9).

**Три уровня защиты целостности данных арендатора:**

| Уровень | Где | Что проверяет | Ограничение |
|---|---|---|---|
| 1. Правила Firestore (предотвращение) | сервер, синхронно | членство (`status == 'active'`; участник `pending` после кода привязки не читает и не пишет ничего), отправитель — учётная запись устройства с `device_id` = своё устройство, раздел в области (`org_restricted` — только `backoffice` с `payroll_access`), сущность разрешена профилю, «учётные» изменения PIN/статистики, **чувствительные сущности — только от `backoffice` с привязанным человеком (для `approval_decisions` — любой профиль), `author_user_id == bound_user_id`, `author_cloud_uid == bound_uid` и правом в `members.perms`**, `author_user_id` присутствует, `version` не из будущего, `proto` ≥ минимального, `seq` выдан по счётчику раздела, `orgs.status == 'active'`, размеры и типы конверта | не видят столбцы внутри payload; для нечувствительных сущностей не могут проверить, что `author_user_id` действительно ввёл PIN |
| 2. Обнаружение при применении | каждый клиент при `pull` | автор (`author_user_id`) на момент `created_at` имел право на действие **в филиале документа** по таблицам ролей и был активен (`users.deactivated_at` пуст или позже, назначение не снято раньше — `user_roles.revoked_at`) (как USER_ROLES_AND_PERMISSIONS §11.4); **сущности доступа** (`user_roles`, `roles`, `role_permissions`, `user_permission_overrides`, `users` — `is_active`, `inactive_reason`, `cloud_uid`; `user_pin_credentials` с частью `u`; ключи `settings`, которые меняет только владелец, `limit_level_*`) — перепроверка INV‑02…08, INV‑20 и №187 по эффективным правам автора на момент изменения; нарушение → `unauthorized_change` с `kind = access` (critical), нарушающая строка **исключается из вычисления эффективных прав** на каждом устройстве (детерминированное правило `PermissionResolver`, не откат), а новый верификатор PIN владельца, записанный не владельцем, игнорируется (USER_ROLES_AND_PERMISSIONS §11.4 «Сущности доступа»); значения в допустимых пределах (скидка ≤ лимита, канон §22.9); подтверждающий менеджер существовал и имел право; решение согласования — только из `approval_decisions` (принцип 5b, иначе `unauthorized_approval`); `staff_pin_credentials` — автор = `user_id` строки или право `staff.pin.reset` (принцип 5c). **Автор `platform:<staff_uid>`** (псевдоустройство `support:<staff_uid>`, §6.4) допустим, только если сеанс `orgs/{org}/support_sessions/{support_session_id}` (DATABASE_SCHEMA §6.3.8) был активен на `received_at` (`granted_at`/`starts_at` ≤ `received_at` < min(`expires_at`, `ended_at`, `revoked_at`)) и: для `audit_log` с `actor_type = 'platform_staff'` — любой такой сеанс; для прочих сущностей — сеанс с `allow_write == true`, модуль сущности в `modules` и сущность из белого списка «настройки и справочники»; иначе `unauthorized_change` | **изменение применяется всегда** (D‑025: бизнес‑конфликты показываются, а не блокируются); нарушение → конфликт `unauthorized_change` + уведомление владельцу и ролям с `audit.view`. Проверка выполняется после применения страницы; если строк ролей автора на устройстве ещё нет или они новее изменения, проверка откладывается и повторяется при приходе строк ролей (окно 24 ч по `roles_version`, USER_ROLES_AND_PERMISSIONS §11.4), поэтому результат не зависит от порядка прихода разделов. Исправление — действием владельца: сторно/корректирующий документ или новое значение справочника с новой версией |
| 3. Асинхронный валидатор | функция `validateChanges` (Blaze) | те же проверки централизованно + аномалии (массовые правки, необычные объёмы) | только обнаружение и алерт, не блокировка |

> ⚠ Вопрос к канону (К‑8; канон §3 «движок D‑025 сохраняется», D‑025 «бизнес‑конфликты не блокируются, а
> показываются»): применение этого принципа и к нарушениям прав означает, что поддельное изменение, прошедшее правила,
> распространится на все устройства до реакции владельца. Блокировать его при применении («карантин») нельзя: решение
> зависело бы от того, какие строки ролей (раздел `org`) устройство уже забрало к моменту применения изменения
> (раздел филиала), и устройства разошлись бы навсегда. Рекомендация: превентивная граница — **только правила**
> (уровень 1: профили устройств, привязка человека для чувствительных сущностей), при применении — **только
> обнаружение** (уровень 2, как USER_ROLES_AND_PERMISSIONS §11.4), серверный шлюз записи — после Blaze, если
> обнаружения окажется недостаточно (ПР‑115).

**Остаточный риск уровня 1.** Устройство (или тот, кто извлёк его токен) может отправить нечувствительное изменение
от имени **любого локального пользователя своего филиала** — PIN проверяется только на устройстве, и правила не
отличают настоящего автора от указанного. Такие подделки ограничены областью и профилем устройства и видны в аудите и
уровне 2 (если у указанного автора нет права). К ним относятся и `staff_pin_credentials` рядовых сотрудников своего
филиала (принцип 5c), но **не** решения удалённых согласований (`approval_decisions` — чувствительная сущность,
принцип 5b) и не верификаторы привилегированных сотрудников. Привязанный человек может в пределах своих прав исказить
чувствительные сущности — обнаруживается аудитом (T3, T4 в §9.2).

**Матрица доступа** (R = чтение, G = только `get` одного документа по id, C = создание, U = изменение, — = нет;
«человек» — учётная запись с e‑mail класса `staff`/`manager`/`admin`/`owner`; бизнес‑права людей на установке
проверяет прикладной слой, а облачные действия людей — `members.perms`):

| Коллекция | Вошедший, не участник (в т.ч. анонимная запись новой установки) | Устройство `pos` | Устройство `backoffice` | Человек `staff` / `manager` | Человек `admin` / `owner` | Персонал платформы | Функции |
|---|---|---|---|---|---|---|---|
| `orgs/{org}` | C (создание организации, режим S); U — только `next_code` +1 и (если у кода есть `register_id`) `active_register_devices` +1 при `active_register_devices < get(orgs/{org}/billing/entitlement).limits.registers`, в пакете привязки (`existsAfter` своего `members`) | R (новая буква серии восстановленной копии выдаётся только в пакете повторной привязки — колонка слева, «Восстановленная копия» ниже) | то же | R | R, U (`name`; счётчики `active_branches`, `active_members` — монотонно в пакетах создания филиалов и принятия приглашений, с проверкой `limits`) | — (через `org_health`) | все (`status`) |
| `members/{uid}` | C — только свой документ: по приглашению (`active`) или по коду привязки (**`pending`**, поля из кода; `payroll_access` отсутствует или `false`) | R (себя), U (очистка своих `bound_*`) | R (себя), U (очистка своих `bound_*`) | R (себя; участник со `staff.manage` — участников своей области: USER_ROLES_AND_PERMISSIONS §11.3 (б), DATABASE_SCHEMA §6.3.2); `manager`: U `bound_*` устройства `backoffice` своей области — только привязка себя; U `pending → active`/`revoked` — создатель кода или участник с правом привязки устройств в области кода (`payroll_access = true` при подтверждении — только со `staff.payroll`) | R, C, U (кроме полей `owner`; `owner` — всё); подтверждение `pending → active`; отзыв; `payroll_access` `false → true` — только `owner` или участник со `staff.payroll`, `true → false` — `owner` или участник со `staff.manage` (ПР‑U32, ниже) | — | все |
| `invites/{inviteId}` | G (сам приглашённый, `email` = подтверждённый адрес токена), U (`pending → accepted`) | — | — | — | R, C, U (отзыв) | — | все |
| `pairing_codes/{id}` (верхний уровень) | режим S: G по `sha256(code)`; U один раз: `used_by_uid = auth.uid`, `device_pubkey`. Режим B: — (только функции) | — | U (`wrapped_pin_key`) — установка, создавшая код, **после подтверждения** устройства | C, R — `manager` при праве привязки устройств (`perms`) в своей области | C, R | — | все |
| `pairing_throttle/{key}` | — | — | — | — | — | — | все (только функции) |
| `devices/{deviceId}` | C — своя запись в пакете привязки (`status = 'pending'`) | R, U (`health`, `last_seen_at`, `app_version`, `last_push_seq` — только рост — своей) | R, U (то же) | R; U `status` `pending → active`/`revoked` — как для `members` | R, U (`status`, `profile`) | — | все |
| `devices/{d}/license/current` | — | R (своё) | R (своё) | — | R | — | все (режим S — нет токена) |
| `series_codes/{code}` | C — в пакете привязки, при росте `orgs.next_code` ровно на 1 (`kind`, `device_id`, `register_id`, `allocated_at`) | R | R | — | R | — | все |
| `partitions/{p}` | — | R; U (`next_seq`, `has_data` монотонно, в транзакции отправки) | то же (`org_restricted` — только при `payroll_access`) | — | — | — | все (`snapshot_*`, `retained_from_seq`) |
| `changes` в разделе из области | — | R; C — сущности профиля `pos`, «учётные» `s`; раздел филиала в состоянии слива (§4.8) — только C, без R | R; C — профиль `backoffice`, чувствительные — при привязанном человеке; `org_restricted` — при `payroll_access`; раздел в состоянии слива — только C | — | — | — (`supportRead`) | R; удаление при компакции; `supportRead`/`supportWrite` (псевдоустройство `support:<staff_uid>`) |
| `receipt_lookup/{saleId}` | — | G; C (свой филиал); U (ключ в `returns` добавить/удалить, итоги, `voided`) | то же | — | — | — | все |
| `stock_snapshots/{chunk}` | — | R | R; C, U — склады своей области (устройство с полной подпиской) | — | — | — | все (проекция) |
| `doc_index`, `aggregates` | — | R | R | — | — | — | все (пишут только функции) |
| `outbound/{id}` | — | C | C | — | — | — | R, U (статус доставки) |
| `telemetry/{deviceId}_{yyyymmdd}` | — | C, U (своё) | C, U (своё); R (организации — экран здоровья) | — | — | через `org_health`/агрегаты | все |
| `orgs/{org}/support_sessions/{id}` (грант и сеанс — один документ, DATABASE_SCHEMA §6.3.8; р.2 CMP‑19) | — | G (по `support_session_id` конверта — проверка уровня 2) | R сеансов своей организации (баннер, проверка уровня 2) | — | `admin`: R; `owner`: R; C сразу `active` (выдача по своей инициативе); U `requested → active`/`declined`, `active → revoked`, продление `expires_at` ≤ сейчас + 24 ч (`org.support_access.grant`) | — (только через функции `supportRead`/`supportWrite`/`consoleCommand_*`) | все: C `requested`, U `ended`/`expired` |
| `billing_subscriptions/{org}` (+ `items`) | C — **только режим S**, один раз, в пакете создания организации, с пробными значениями (ниже) | — | — | R (`billing.view`) | R | режим B — через функции; режим S — C/U пакетом с `platform_audit/{command_id}` | все |
| `orgs/{org}/billing/entitlement` | C — **только режим S**, один раз, в том же пакете | R (план, статус, лимиты) | R | R | R | как подписка | все |
| `billing_invoices`, `billing_payments` | — | — | — | — | R (`billing.view`); C `billing_payments` со статусом `pending` (`billing.pay`; USER_ROLES №156, №157; DATABASE_SCHEMA §6.6) | как подписка | все |
| `orgs/{org}/billing/payer`, `orgs/{org}/billing_requests` | — | — | — | — | R, C, U (`billing.manage`, №158) | как подписка | все |
| `users/{uid}/orgs/{org}` | R, C — только свой `uid`, членство через `existsAfter` | — | — | R, C (свой) | R, C (свой) | — | все |
| `billing_plans/{p}/versions/{v}` | R | R | R | R | R | R; режим S — запись `platform_admin`/`billing_manager` с `platform_audit` | все (режим B — `consoleCommand_*`) |
| `app_config/global`, `feature_flags`, `announcements` | R (`app_config` — и без входа) | R | R | R | R | R; режим S — запись `platform_admin` с `platform_audit` | все |
| `tickets/{id}` (+ `messages`) | — | C (диагностика своей организации) | C, R (своей организации) | C, R (своей организации) | C, R | R по роли | все |
| `platform_staff`, `platform_audit`, `org_health`, `metrics_daily`, `org_notes` | — | — | — | — | — | R по роли; режим S — C `platform_audit` только в пакете с изменяемым документом (`actor_uid == auth.uid`) | все |

**Кто ставит флаг `payroll_access`** (USER_ROLES_AND_PERMISSIONS ПР‑U32, ПР‑U05, §11.3 (б); DATABASE_SCHEMA §6.3.2;
P‑8). Флаг устройства открывает раздел зарплат `org_restricted` целиком, поэтому правила `members` разрешают поставить
`payroll_access = true` только владельцу (`is_owner`) или участнику со `staff.payroll` в `perms` — при подтверждении
привязки (шаг 3a ниже; у устройств владельца — всегда) или позже. Снять флаг может владелец или участник со
`staff.manage`; флаг снимается и при отзыве или перепривязке устройства. Учётная запись устройства своё поле не меняет,
а свой документ `members` по коду привязки (шаг 3) создаёт без `payroll_access` или с `false`. Иначе администратор без
`staff.payroll` открыл бы зарплаты своему устройству и обошёл ПР‑U05. В эскизе ниже — функция `payrollFlagOk`; она
входит в `allow update` правил `members` (остальные условия — USER_ROLES_AND_PERMISSIONS §11.3 (б)).

Конфликты синхронизации — строки `sync_conflicts` в `changes` разделов (§4.7): пишутся и читаются как обычные сущности
раздела (`sync_conflicts` — в `orgEntities`/`branchEntities` обоих профилей).

**Пробная подписка в режиме S (без функций).** Документы создаёт сам владелец — один раз, в той же пакетной записи, что
и `orgs/{org}` (SUBSCRIPTION_LOGIC §7.1, правило «создать один раз»): `billing_subscriptions/{org}`,
`billing_subscriptions/{org}/items/plan` и `orgs/{org}/billing/entitlement`. Правила требуют `!exists` до записи,
`getAfter(orgs/{org}).created_by == request.auth.uid` и `environment == 'production'`; `status == 'trialing'`,
`plan_id == 'business'`, `plan_version == get(billing_plans/business).current_version`; `features` и `limits`
`entitlement` **равны** значениям этой версии (`get(billing_plans/business/versions/{v})`, + пробные модули из списка в
правилах), `trial_end − trial_start` = 14 дней (канон §12, округление до 00:00 `Asia/Tashkent`); `license_token`
отсутствует; `source == 'client_spark'`; `update`/`delete` клиентам запрещены. Продление и смену плана в режиме S
выполняет персонал в Console прямой записью с `platform_audit` (§5.3). Так проверка лимита касс в правилах
(`active_register_devices < entitlement.limits.registers`, §7.6) работает с первого дня. Остаточный риск — повторные
пробные периоды через новые организации — закрывается функцией `registerOrganization` после Blaze.

**Эскиз правил раздела** (иллюстрация; рабочие правила и тесты — `firebase/firestore.rules`, `firebase/rules-tests/`):

```text
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    function signedIn() { return request.auth != null; }
    function orgPath(org) { return /databases/$(database)/documents/orgs/$(org); }
    function mem(org) { return get(/databases/$(database)/documents/orgs/$(org)/members/$(request.auth.uid)).data; }
    function active(org) {
      return signedIn()
        && exists(/databases/$(database)/documents/orgs/$(org)/members/$(request.auth.uid))
        && mem(org).status == 'active';
    }
    function memberOf(org, uid) { return get(/databases/$(database)/documents/orgs/$(org)/members/$(uid)).data; }
    function orgWritable(org) { return get(orgPath(org)).data.status == 'active'; }   // не статус подписки (§5.1)
    function inScope(org, p) {                       // = partitionAllowed DATABASE_SCHEMA §6.6 / USER_ROLES §11.3
      // 'org_restricted' (зарплата, P-8) разбирается ЯВНО и ДО 'branch_': иначе all_branches открыл бы его любой кассе
      return p == 'org_restricted'
        ? (mem(org).access == 'device' && mem(org).device_profile == 'backoffice'
           && mem(org).payroll_access == true)
        : (p == 'org' || mem(org).all_branches == true
           || (p.matches('branch_.+') && p.split('_')[1] in mem(org).branch_ids));
    }
    function draining(org, p) {                      // §4.8 слив: только отправка неотправленного, без чтения
      return p.matches('branch_.+') && mem(org).access == 'device'
        && p.split('_')[1] in mem(org).get('branch_ids_draining', [])
        && mem(org).drain_until > request.time;
    }
    // Пишут только учётные записи устройств; у людей device_id нет (принцип 4)
    function deviceOk(org, d) { return mem(org).access == 'device' && d.device_id == mem(org).device_id; }
    function profile(org) { return mem(org).device_profile; }                        // 'pos' | 'backoffice'
    function humanBound(org, anyProfile) {                                           // принципы 5a, 5b
      return (anyProfile || profile(org) == 'backoffice') && mem(org).bound_uid is string
        && mem(org).bound_until > request.time
        && memberOf(org, mem(org).bound_uid).status == 'active';
    }
    function sensitiveOk(org, d) {
      return humanBound(org, d.entity == 'approval_decisions')                      // 5b: любой профиль
        && d.author_user_id == mem(org).bound_user_id
        && d.author_cloud_uid == mem(org).bound_uid
        && permFor(d.entity) in memberOf(org, mem(org).bound_uid).perms;          // таблица сущность → право;
    }                                                                                // approval_decisions → approvals.remote
    function entityOk(org, p, d) {
      // 's' применяется получателем только к существующей строке (§4.1) — создать строку им нельзя
      // audit_log — только добавление: op 'upsert' и часть 'u' (DATABASE_SCHEMA §5.10.1, §6.3.4; §1.9 п. 5)
      return (d.entity != 'audit_log' || (d.op == 'upsert' && d.parts == 'u'))
        && ((d.parts == 's' && d.entity in statEntities())
        || (d.entity in sensitiveEntities() && sensitiveOk(org, d))
        || (!(d.entity in sensitiveEntities())
            && ((p == 'org' && d.entity in orgEntities(profile(org)))
                || (p == 'org_restricted' && d.entity in restrictedEntities())
                || (p.matches('branch_.+') && d.entity in branchEntities(profile(org))))));
    }
    function statEntities() { return ['user_pin_credentials', 'staff_pin_credentials', 'users', 'customers']; }
    function sensitiveEntities() {
      return ['users', 'user_pin_credentials', 'roles', 'role_permissions', 'user_roles', 'user_role_branches',
              'user_permission_overrides', 'settings', 'branch_settings', 'branches', 'warehouses', 'registers',
              'price_lists', 'price_list_items', 'price_revaluations', 'price_revaluation_items',
              'finance_accounts', 'payment_methods', 'gl_accounts', 'gl_journals', 'gl_journal_lines',
              'period_locks', 'loyalty_programs', 'promotions', 'notification_rules', 'approval_decisions'];
    }
    function restrictedEntities() {          // P-8, только backoffice + payroll_access; состав — DATABASE_SCHEMA §1.11, §5.7
      return ['employee_pay_terms', 'commission_rules', 'payroll_runs', 'payroll_items', 'employee_payout_lines',
              'employee_ledger'];            // касса — по [РЕШЕНИЕ ВЛАДЕЛЬЦА] P-8: при (б) + create employee_ledger 'shortage'
    }
    function orgEntities(prof) {
      return ['customers', 'customer_ledger', 'gift_cards', 'gift_card_ledger', 'installment_plans',
              'installment_schedule', 'installment_allocations', 'promo_code_redemptions', 'approval_requests',
              'approval_consumptions',
              'serial_units', 'batches', 'marking_codes', 'marking_code_events', 'stock_movements',
              'supplier_ledger', 'audit_log', 'customer_orders', 'customer_order_items', 'sync_conflicts',
              'customer_order_payments', 'returns', 'return_items', 'return_refunds', 'exchanges']   // P-7
        .concat(prof == 'backoffice'
          ? ['products', 'product_variants', 'barcodes', 'categories', 'brands', 'units', 'unit_conversions',
             'kit_components', 'label_templates', 'suppliers', 'purchase_orders', 'purchase_order_items',
             'stock_transfers', 'stock_transfer_items', 'cash_transfers', 'expenses', 'incomes',
             'customer_groups', 'promo_codes', 'employee_payouts']  // выплата с банка — шапка без разбивки (P-8)
                                                                       // полный список — генерация
          : []);
    }
    function branchEntities(prof) {
      return ['sales', 'sale_items', 'sale_payments', 'returns', 'return_items', 'return_refunds', 'exchanges',
              'parked_carts', 'shifts', 'cash_movements', 'stock_movements', 'money_movements', 'fiscal_receipts',
              'gift_card_sales', 'gift_card_sale_payments', 'customer_payments', 'installment_payments',
              'work_sessions', 'stock_reservations', 'warranty_claims', 'audit_log', 'staff_pin_credentials',
              'shift_cash_counts', 'sync_conflicts']
        .concat(prof == 'backoffice'
          ? ['inventory_counts', 'inventory_count_items', 'write_offs', 'write_off_items', 'goods_receipts',
             'goods_receipt_items', 'cost_adjustments', 'cost_adjustment_items', 'purchase_orders',
             'purchase_order_items', 'supplier_payments', 'supplier_returns', 'supplier_return_items',
             'cash_transfers', 'expenses', 'incomes', 'repair_orders', 'timesheets', 'work_schedules',
             'employee_payouts']             // выплата из сейфа филиала; из кассы — по [РЕШЕНИЕ ВЛАДЕЛЬЦА] P-8
          : []);
    }

    // members/{uid}: здесь — только условие флага зарплат (ПР-U32, P-8); остальные условия create/update
    // (INV-03…06, INV-20, №158, привязка) — USER_ROLES_AND_PERMISSIONS §11.3 (б), DATABASE_SCHEMA §6.3.2
    function payrollFlagOk(org) {
      let was = resource.data.get('payroll_access', false);
      let now = request.resource.data.get('payroll_access', false);
      return now == was
        || mem(org).is_owner == true
        || (now == true && 'staff.payroll' in mem(org).perms)          // включить — владелец или staff.payroll
        || (now == false && 'staff.manage' in mem(org).perms);         // снять — владелец или staff.manage
    }
    match /orgs/{org}/members/{uid} {
      allow create: if /* приглашение или код привязки (матрица выше) */
        request.resource.data.get('payroll_access', false) == false;   // устройство себе флаг не ставит
      allow update: if active(org) /* && условия USER_ROLES §11.3 (б) или подтверждения привязки */
        && payrollFlagOk(org);
    }

    match /orgs/{org}/partitions/{p}/changes/{changeId} {
      allow read: if active(org) && mem(org).access == 'device' && inScope(org, p);
      allow create: if active(org) && orgWritable(org) && (inScope(org, p) || draining(org, p))
        && request.resource.data.partition == p
        && deviceOk(org, request.resource.data)
        && request.resource.data.author_user_id is string
        && entityOk(org, p, request.resource.data)
        && request.resource.data.version <= request.time.toMillis() + 600000
        && request.resource.data.proto >= get(orgPath(org)).data.sync_proto_min
        && request.resource.data.received_at == request.time;
        // + проверка seq по счётчику раздела (get / getAfter partitions/{p}), как сейчас в firestore.rules:134-162
      allow update, delete: if false;
    }
  }
}
```

Списки сущностей и таблица `permFor` **генерируются** из таблицы размещения (§4.2, DATABASE_SCHEMA §1.11, §5.0.2) и
каталога прав; тест сверяет их со списком таблиц синхронизации клиента — расхождение ломает сборку. Число
`get()/exists()` на запрос ограничено (10 для одиночного, 20 для пакетной записи/транзакции — R5 §2.5, [УТОЧНИТЬ]
актуальные лимиты); повторные чтения одного документа в запросе кэшируются [УТОЧНИТЬ] — в эскизе используются 4
различных документа (`members/{auth.uid}`, `members/{bound_uid}`, `orgs/{org}`, `partitions/{p}`); на Blaze `access`,
`device_id`, `device_profile` и `branch_ids` переносятся в custom claims, и обычная отправка кассы читает только
`orgs/{org}` и `partitions/{p}`.

**Учётная запись устройства и привязка без Cloud Functions (ПР‑114).** Сейчас все кассы работают под одной учётной
записью владельца (`docs/SYNC_SETUP.md:177-179`), поэтому потеря любой кассы = утечка учётной записи владельца.
Привязке подлежит **каждая установка**, включая ПК и телефон самого владельца (там код создаёт и сразу погашает сама
установка под сессией владельца).

| Шаг | Spark (без функций) | Blaze (с функциями) |
|---|---|---|
| 1. Код | владелец/админ (или управляющий с правом привязки устройств) в бэк‑офисе создаёт документ **верхнего уровня** `pairing_codes/{sha256(code)}`: `org_id`, `branch_id`, `register_id`, `profile`, `branch_ids`, `created_by`, `expires_at` = +15 мин; правила проверяют, что создатель — активный участник `org_id` с нужным правом и область кода ⊆ его области. Код — **10 символов base32** (≈ 50 бит; QR + ручной ввод), потому что правила не умеют ограничивать число попыток. Документ верхнего уровня нужен потому, что новая установка ещё не знает организацию, а `list` и запросы группы коллекций запрещены: по введённому вручную коду она читает **одним `get`** документ `pairing_codes/{sha256(code)}` и узнаёт `org_id` | функция `createPairingCode`: QR (несёт `org_id` и код) + ручной ввод; документ `pairing_codes/{org_id}_{codeHash}`, клиентам недоступен (DATABASE_SCHEMA §6.3.6). **Пространство кодов сужено до одного арендатора:** погашение ищет код только в организации, указанной в QR или введённой вручную, поэтому догадка попадает лишь в коды этой организации, а не в коды всех арендаторов платформы. Формат ручного ввода — [РЕШЕНИЕ ВЛАДЕЛЬЦА] (ниже); рабочее значение до решения — тот же 10‑символьный код base32, что на Spark |
| 2. Учётная запись | новое устройство входит анонимно (Identity Toolkit `accounts:signUp` без e‑mail; провайдер Anonymous включён — уже используется в живом тесте, `test/live/firebase_live_test.dart`, коммит `9dbff24`) и создаёт пару ключей X25519 (закрытый — в ОС‑хранилище) | функция `redeemPairingCode(org_ref, code, device_pubkey)` выдаёт custom token на uid `dev_<deviceId>` с claims `{org, access: device, profile, branch}`. **Ограничение попыток — по вызывающему**, а не по документу кода: ключи — хэш IP, uid, id установки, токен App Check / Play Integrity (где есть); счётчики `pairing_throttle/{key}` пишет только функция; лимит — 5 неудач за 10 мин на ключ. **Глобальный детектор:** больше N неудачных погашений в минуту по платформе (N = 30 [ОЦЕНКА]) → ручной ввод временно выключается (остаётся только QR) + алерт персоналу. Поля `attempts` у кода и состояния «код заблокирован» нет: неверную попытку нельзя отнести к чужому коду |
| 3. Членство | одна пакетная запись: `members/{uid}` (поля копируются из кода, `pairing_code_hash`, **`status = 'pending'`**), `devices/{deviceId}` (`status = 'pending'`), `series_codes/{code}` (`kind`, `device_id`, `register_id`, `allocated_at`) + рост `orgs.next_code`, `pairing_codes/{hash}`: `used_by_uid = uid`, `device_pubkey`; правила проверяют `get` кода, срок, «не использован», совпадение полей и `getAfter`; при `register_id` — `active_register_devices < get(orgs/{org}/billing/entitlement).limits.registers` и рост `active_register_devices` на 1 в том же пакете | пишет функция (те же статусы `pending`) |
| 3a. Подтверждение | установка, создавшая код (экран SET‑10 «Ожидание подключения кассы…» остаётся открытым), видит `used_by_uid` и показывает «Подтвердите устройство»: имя, платформа, **6‑символьный отпечаток `device_pubkey`** (тот же отпечаток крупно на экране AUTH‑10 нового устройства). Только «Подтвердить» создателя кода (или участника с `org.devices.manage` в области кода) переводит `members` и `devices` в `active` (правило: `pending → active` разрешено только `pairing_codes.created_by` или участнику с правом привязки в области кода); «Отклонить» → `revoked`. До подтверждения участник `pending` не читает и не пишет разделы (правило `active()`) | то же; функция только меняет статус по вызову подтверждающего |
| 4. Ключ PIN | **после подтверждения** та же установка **шифрует** `org_pin_key` на `device_pubkey` (X25519 + HKDF + AES‑GCM) и пишет `wrapped_pin_key`; новое устройство расшифровывает своим закрытым ключом и удаляет поле. Облако видит только шифротекст | то же: функция передаёт только `device_pubkey` и `wrapped_pin_key`, ключ в открытом виде не получает |
| 5. Отзыв | владелец ставит `members/{uid}.status = 'revoked'`, `devices/{id}.status = 'revoked'` → правила сразу отказывают | плюс отзыв refresh‑токенов через Admin SDK |

QR на экране кода содержит только код и `org_id` (не ключи). Перехваченный или подобранный код без подтверждения
оператором на экране ожидания даёт лишь участника `pending`, который ничего не читает; после 15 минут и после
погашения код бесполезен.

> [РЕШЕНИЕ ВЛАДЕЛЬЦА] **Один формат ручного ввода кода привязки** (канон §11: «6 цифр»; самоконтроль р.2 CMP‑20).
> Обозначения режимов: в этом документе **S** = Spark (без функций), **B** = Blaze (с функциями); в BUSINESS_LOGIC
> (ПР‑BL1‑04) и DATABASE_SCHEMA §6.3.6 те же режимы названы «B» (Spark, `device_anon`) и «C» (Blaze, `device_token`) —
> при чтении не путать. QR (код + `org_id`) — основной способ во всех вариантах. Варианты:
> (в) **[рабочее значение до решения]** **10 символов base32 группами `XXXXX‑XXXXX`** (≈ 50 бит) — в **обоих** режимах:
> на Spark это единственный безопасный вариант (правила не ограничивают число попыток), на Blaze тот же формат
> сохраняется (лимит по вызывающему и сужение до организации — дополнительная защита). Уже принят в DATABASE_SCHEMA
> §6.3.6 (Spark), BUSINESS_LOGIC ПР‑BL1‑04 (режим «B»), COMPLETE_SCREEN_INVENTORY (план перерисовки AUTH‑10/SET‑10),
> USER_FLOWS §7 п. 2. Плюс — один формат, один набор экранов, перерисовка AUTH‑10/SET‑10 **один раз**; минус — канон
> §11 «6 цифр» нужно уточнить.
> (а) **только Blaze** — режим B этого документа, он же режим «C» (`device_token`) BUSINESS_LOGIC и DATABASE_SCHEMA
> (нужна функция поиска и лимита попыток): короткий код организации (4 символа base32,
> показывается в настройках и на экране кода) + 6 цифр — 6 цифр канона сохраняются, догадка ограничена кодами одной
> организации; на Spark недоступен, поэтому до Blaze всё равно действует (в), и экраны рисуются в двух форматах.
> Прежний вариант (б) — 8 цифр без кода организации с поиском функцией по всем кодам платформы — **снят**: требует
> Blaze, а пространство кодов общее для всех арендаторов.
> Рекомендация — (в) для обоих режимов. После ответа владельца: при (в) — уточнить канон §11 и заменить «6 цифр» режима
> «C» в DATABASE_SCHEMA §6.3.6, §6.8 и BUSINESS_LOGIC ПР‑BL1‑04; при (а) — дописать в те же места формат «код
> организации + 6 цифр» для Blaze. Макеты уже нарисованы под (в): AUTH‑10‑pairing‑code (`H4K7P‑M2QXR`),
> AUTH‑10‑pairing‑wait и SET‑10‑pairing‑code/‑confirm (подтверждение с отпечатком, шаг 3a); формат «6 цифр» остался только
> на AUTH‑10‑pairing‑paused (в комментарии артборда — «только режим C, Blaze»; в заголовке списка артбордов пометки
> пока нет). При (в) этот артборд перерисовать или снять, при (а) — дорисовать ввод «код организации + 6 цифр» для Blaze.

**Восстановленная копия и возврат отозванного устройства [НОВОЕ]** (BUSINESS_LOGIC OP‑M22‑05, OP‑M01‑07, ПР‑BL1‑20;
самопроверка р.1 SYNC‑4). Правила привязывают каждую отправку к `members/{auth.uid}.device_id`, а создать
`devices/{id}`, `series_codes/{code}` или сменить свой `device_id` устройство может только в пакете привязки — поэтому
«тихая» переидентификация (`_reidentify` [ЕСТЬ] на следующем pull) в v8 оставила бы продажи навсегда в `sync_outbox`.
Порядок: (1) `applyPendingRestore` при подключённой синхронизации сразу ставит локальный флаг `reidentify_pending = 1`
(тот же флаг ставит обнаружение копии по `devices.last_push_seq`, §4.11 O‑3); (2) пока флаг стоит, проведение
документов заблокировано (продажа, возврат, открытие смены): «Касса восстановлена из копии: введите код привязки из
бэк‑офиса» — иначе касса без связи напечатала бы номера, уже выданные оригиналом после момента копии; (3) погашение
кода привязки (шаги 1–3a выше) выдаёт новую учётную запись устройства, новый `device_id` и новую букву серии
(`series_codes/{code}` + `next_code + 1` в пакете привязки); (4) забор разделов, затем неотправленная очередь
выгружается под новым `device_id`; документы сохраняют номера со старой буквой (она больше не выдаётся); аудит
`device.enroll` с `recovered_from = <old_device_id>`. Изменения, не отправленные до момента копии, теряются
(предупреждение до восстановления). Отдельный пакет правил «смена `device_id` и буквы активным устройством» не вводится
(рекомендация BUSINESS_LOGIC OP‑M22‑05: готовый пакет привязки и контроль владельца). Без подключённой синхронизации
повторная привязка не нужна.

> ⚠ Вопрос к канону (§3 и §11: «Cloud Functions нужны для … кодов привязки устройств»): привязку с отдельной учётной
> записью устройства можно сделать и на Spark (анонимный вход + код в Firestore + правила), но с длинным кодом
> (10 символов) вместо 6 цифр. Рекомендация: реализовать вариант Spark первым — он закрывает самый опасный дефект
> (учётная запись владельца на каждой кассе) до решения о Blaze; после Blaze — ограничение попыток по вызывающему,
> сужение пространства кодов до организации и подтверждение устройства оператором (шаги 1–3a); формат ручного ввода
> на Blaze — по решению выше (рекомендация — тот же 10‑символьный код; 6 цифр с кодом организации — вариант (а)).

**PIN‑коды сотрудников (ПР‑116).** Сейчас PIN — итерационный SHA‑256, 20 000 итераций, соль 16 байт, 4–8 цифр
(`lib/core/security/pin.dart:14-46`), хэши синхронизируются и читаются любым участником облака (R5 §1.15); перебор
10^8 вариантов офлайн занимает минуты на GPU [ОЦЕНКА]. Цель: верификатор `PBKDF2‑HMAC‑SHA256(pin, salt, N)` с «перцем»
— ключом организации `org_pin_key` (32 байта), который есть **только на привязанных устройствах** (в ОС‑хранилище) и в
облаке существует лишь зашифрованным на ключ конкретного устройства (шаг 4); `N` калибруется так, чтобы проверка
занимала ≤ 150 мс на эталонной кассе. Верификаторы (`user_id`, `branch_id`, верификатор, соль, `pin_algo`,
`pin_set_at`, `failed_attempts`, `locked_until`; DATABASE_SCHEMA §3.2.5, ПР‑БД1‑10) лежат в **разделе филиала** — на
кассы чужих филиалов они не попадают (канон §11 — кассир входит только на устройствах своего филиала) — в двух таблицах
по уровню сотрудника:

| Таблица | Чьи верификаторы | Кто меняет часть `u` (смену PIN) | Где сотрудник меняет PIN |
|---|---|---|---|
| `user_pin_credentials` (чувствительная, принцип 5a) | привилегированные: владелец, администратор, сотрудники с `pin_min_length ≥ 6` (подтверждающие, права риска К, INV‑11); по строке на каждый филиал, где они работают | только установка `backoffice` с привязанным человеком | бэк‑офис или телефон; на кассе AUTH‑15 показывает «Сменить PIN можно в бэк‑офисе или на телефоне»; обязательная смена после сброса/кражи (J16) — там же |
| `staff_pin_credentials` (принцип 5c) | остальные сотрудники | устройство любого профиля в своей области; уровень 2 — автор = владелец строки или `staff.pin.reset` | на любой кассе своего филиала (AUTH‑15) |

**Перехэширование legacy `sha256_i20000`** (перенесённые из v7 хэши без перца) — при первом успешном входе: у
привилегированных — только на привязанном бэк‑офисе (на кассе вход проходит, но строка не переписывается), у рядовых — на
любой кассе. **Распространение на другие филиалы:** хэш и соль во всех строках сотрудника одинаковы (DATABASE_SCHEMA
§3.2.5), поэтому установка `backoffice` с `all_branches` и привязанным владельцем/администратором (в режиме B — функция)
копирует новейший по `pin_set_at` верификатор в строки остальных филиалов сотрудника — знать PIN для этого не нужно. До
распространения AUTH‑15 сообщает: «Новый PIN действует в этом филиале; в остальных — после синхронизации бэк‑офиса».
Плюс исправление поблокировки по пользователю (канон §22.4): `failed_attempts` и `locked_until` реально выставляются и
синхронизируются «учётной» частью (`parts == 's'`), которую правила разрешают устройству любого профиля (принцип 5);
создать строку «учётной» частью нельзя (§4.1).

**Хранение и восстановление `org_pin_key`.** Эскроу ключа у DREAM DEV (Secret Manager, выдача функцией новому
устройству без участия уже привязанного) упрощает привязку, но даёт платформе возможность перебора PIN по
верификаторам — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]**; по умолчанию эскроу нет. Процедура восстановления, если утеряны **все**
привязанные установки (пожар, кража, переустановка без бэкапа): (1) владелец входит облачной учётной записью на новой
установке и привязывает её (код создаёт сама установка под сессией владельца); (2) установка генерирует **новый**
`org_pin_key` и записывает «эпоху ключа» (`orgs/{org}.pin_key_epoch` + 1); (3) все верификаторы прежней эпохи
недействительны — вход сотрудников невозможен, пока владелец или администратор не задаст PIN заново (экран «Сброс
PIN после смены ключа организации», массовая выдача временных PIN с обязательной сменой при первом входе); (4) прочие
установки (если найдутся) при синхронизации видят новую эпоху и требуют перепривязки. Бэкап `DDBK1` (ПР‑125) ключ не
содержит.

**Cloud Storage: пути и доступ [НОВОЕ].** В Storage лежат данные не менее чувствительные, чем разделы: снимки разделов
(в разделе филиала — верификаторы PIN, в `org` — ПДн клиентов, в `org_restricted` — зарплата), клиентские снимки
варианта C, диагностические пакеты, архивы выгрузки и опциональные облачные бэкапы. Изоляция арендаторов задаётся
`storage.rules` (с `firestore.get` членства) и функциями; **постоянные ссылки `getDownloadURL` (токены загрузки) для
префиксов арендатора запрещены** — правила Storage запрещают клиенту создавать и читать `downloadTokens`, а функции
их не выдают.

| Префикс | Чтение | Запись | Примечание |
|---|---|---|---|
| `snapshots/{org}/{p}/*` | только учётные записи устройств с `inScope(org, p)` (`storage.rules` через `firestore.get(members)`), либо подписанный URL ≤ 15 мин от функции после проверки членства и области | функции; в варианте C (§4.9) — устройство `backoffice` той же организации с полной подпиской на раздел (`org_restricted` — только с `payroll_access`) | метаданные — `partitions/{p}/snapshots/{id}` (DATABASE_SCHEMA §6.3.5) |
| `diagnostics/{org}/{ticket}/*` | персоналу — только через `ticketDiagnosticsRead` (§5.3) с записью `platform_audit` (режим S — правила Storage для `support_agent`+ по открытому обращению); арендатору — автор пакета | create — устройство или участник своей организации, к своему обращению `tickets/{ticket}` | пакет собирает журналы только активной организации (§10.2) |
| `exports/{org}/*`, `backups/{org}/*` | только подписанный URL ≤ 15 мин, выданный владельцу (участнику с `data.export` для выгрузок) | функции / устройство владельца; бэкапы — **только шифрованный `DDBK1`** (ПР‑125) | — |
| `media/{org}/*` (изображения товаров) | активные участники организации | устройства `backoffice` организации | без ПДн |

Тесты (`@firebase/rules-unit-testing` для `storage.rules`, §11.2): межарендаторский — устройство организации A не читает
`snapshots/{B}/*`; касса не читает `snapshots/{org}/org_restricted/*`; касса филиала X не читает снимок `branch_Y`;
клиент не получает токен загрузки; `diagnostics` недоступны другим участникам и персоналу вне функции.

### 5.3 Cloud Functions

Среда: Cloud Functions (2nd gen) на **TypeScript/Node.js** (официально поддерживаемая среда; Dart для функций —
[УТОЧНИТЬ] статус поддержки), регион `europe-west3` (тот же, что Firestore, D‑026) [УТОЧНИТЬ доступность нужных
триггеров в регионе]. Секреты (ключ подписи лицензий, токен бота, ключи провайдеров оплат) — Secret Manager. Каждая
функция идемпотентна по ключу (указан), пишет `platform_audit` при действиях персонала.

| Функция | Триггер | Назначение | Ключ идемпотентности | Приоритет | Без функций (Spark) |
|---|---|---|---|---|---|
| `registerOrganization` | callable | создать `orgs/{org}`, членство владельца, пробную подписку `billing_subscriptions/{org}` (+ `items/plan`) и `orgs/{org}/billing/entitlement` на 14 дней (канон §12), индекс пользователя; антиспам (лимит на учётную запись/IP) | `org_id` от клиента | P1 | режим S: клиент создаёт организацию правилами (как `createStore` сейчас, `firebase_transport.dart:729-768`) вместе с пробной подпиской и `entitlement` из текущей версии `billing_plans/business` (§5.2); повторные пробные периоды через новые организации не контролируются |
| `inviteMember`, `acceptInvite` | callable | приглашение по e‑mail/ссылке, класс доступа, область | `invite_id` | P1 | приглашение через `invites/{inviteId}` и правила (DATABASE_SCHEMA §6.3.2) |
| `setMemberAccess` | callable | смена класса/области, custom claims, отзыв токенов | `uid + version` | P1 | правила: запись `members` владельцем/админом |
| `createPairingCode`, `redeemPairingCode`, `confirmPairing` | callable | привязка устройства: код в `pairing_codes/{org_id}_{codeHash}`, поиск только в организации из QR / кода организации; **ограничение попыток по вызывающему** (хэш IP, uid, id установки, App Check / Play Integrity; `pairing_throttle/{key}`, 5 неудач за 10 мин) и глобальный детектор частоты неудач (ручной ввод выключается, остаётся QR, алерт); погашение создаёт членство и устройство `pending`, `confirmPairing` (создатель кода или `org.devices.manage` в области) — `active`/`revoked`; передача `device_pubkey` и зашифрованного `wrapped_pin_key` между установками (ключ в открытом виде функция не видит) | `code_hash` | P1 | §5.2 вариант Spark (10 символов, подтверждение тем же правилом `pending → active`) |
| `issueLicense` / `refreshLicense` | callable + Firestore‑триггер на `billing_subscriptions/{org}` и `orgs/{org}/billing/entitlement` | подписанный JWS для устройства в `orgs/{org}/devices/{d}/license/current` (§7) | `org + device + entitlement.rev` | P1 | неподписанный `entitlement` |
| `billingStateMachine` | scheduler (ежедневно 03:00 по Ташкенту) | переходы `trialing → active → past_due → restricted → suspended → cancelled → archived` (канон §12) и `status_until` — дата, до которой действует текущий статус без новых событий (для токена лицензии, §7.2); напоминания | `org + date` | P1 | режим S: устройства сами продвигают статус по `status_until`; ПП — кнопкой «Пересчитать статусы» в Console (SUBSCRIPTION_LOGIC OP‑28) |
| `paymentWebhook_<provider>` | HTTPS | приём оплат подписки (Payme/Click/…) | id транзакции провайдера | P2, **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** (D‑014) | ручное подтверждение оплаты счёта в Console (режим S, канон §12) |
| `consoleCommand_*` | callable | все записи Console: план, скидка, продление, флаги, мин. версия, объявления, сеанс поддержки, заметки | `command_id` | P1 | **режим S** (SUBSCRIPTION_LOGIC §9.1, ПР‑СУБ‑11): Console пишет `billing_*` / `entitlement` **одной пакетной записью** вместе с `platform_audit/{command_id}` (правила: `isStaff([...])` по роли + `existsAfter(platform_audit/{command_id})` с `actor_uid == auth.uid` и `action` из разрешённых роли); флаги, объявления, мин. версия — так же |
| `supportRead` | callable | чтение данных арендатора персоналом в рамках активного сеанса поддержки; тем же вызовом пишет `platform_audit` **и видимую арендатору** запись `audit_log` в разделе `org` от псевдоустройства `support:<staff_uid>` (`actor_type = 'platform_staff'`, `support_session_id`, `action = 'support.read'`, что открыто, без ПДн) | — | P2 | — (режим B; без функций сеанс поддержки не запускается) |
| `supportWrite` | callable | изменение от имени арендатора при области сеанса «изменение» (§6.4): пишет изменение раздела с `device_id = 'support:<staff_uid>'`, `author_user_id = 'platform:<staff_uid>'`, `support_session_id`, той же транзакцией — `audit_log` (`action = 'support.write'`) и строку `platform_audit` | `command_id` | P3 | — |
| `supportSessionExpiry` | scheduler (каждые 5 мин) | `orgs/{org}/support_sessions/{id}` → `status = 'expired'`: `active` с истёкшим `expires_at` и `requested` без ответа 24 ч; запись `support.session_end` в `audit_log` арендатора и `platform_audit` | `session_id` | P2 | — |
| `ticketDiagnosticsRead` | callable | подписанный URL ≤ 15 мин на диагностический пакет обращения (`diagnostics/{org}/{ticket}`) для персонала с ролью поддержки, с записью `platform_audit`; сеанс поддержки не требуется (§10.2) | `ticket + staff + hour` | P2 | правила Storage: чтение `support_agent`+ только пакета открытого обращения, журнал — без каждого чтения |
| `aggregateUsage` | scheduler (ежечасно) + триггер на `devices` | использование vs лимиты (кассы с активностью, филиалы, пользователи, SKU по снимку) в `billing_usage_snapshots`, оценка операций Firestore на арендатора | `org + hour` | P1 | режим S: расчёт заданием Console в браузере (SUBSCRIPTION_LOGIC §8.4) по `devices`/`telemetry` |
| `projectChanges` | Firestore onCreate `changes` (пакетами) или scheduler | проекции: сводки продаж по филиалу/дню, `doc_index`, `stock_snapshots`, агрегаты клиентов, данные для режима `summary` | `changeId` | P2 | клиентские снимки остатков (§4.10) |
| `consoleAggregates` | scheduler (ежечасно / ежедневно) | `org_health`, `metrics_daily` (MRR, ARR, отток, конверсия триалов, здоровье) из `billing_mrr_events`, подписок и телеметрии | `date` | P1 | режим S: расчёт заданием Console в браузере (SUBSCRIPTION_LOGIC §8.4) |
| `buildPartitionSnapshot`, `compactPartition` | scheduler (ночью) + callable | снимки разделов и компакция журнала (§4.9) | `partition + seq` | P2 | вариант C (клиентский снимок) |
| `validateChanges` | Firestore onCreate `changes` (пакетами) | асинхронная проверка прав и аномалий (§5.2, уровень 3) | `changeId` | P3 | только уровень 2 на клиентах |
| `dispatchOutbound` | Firestore onCreate `orgs/{org}/outbound/{id}` | отправка Telegram / SMS / e‑mail / FCM с повторами | `outbound_id` | P2 | только уведомления внутри приложения |
| `telegramWebhook` | HTTPS | команды бота, привязка чата к пользователю по одноразовому коду | `update_id` Telegram | P2 | — |
| `scheduledReports` | scheduler (каждые 15 мин, отбор организаций по часовому поясу филиала) | ежедневный отчёт владельцу (Telegram/e‑mail) из агрегатов | `org + date + report` | P2 | — |
| `fetchExchangeRates` | scheduler (ежедневно) | курсы ЦБ РУз / НБКР / НБК в `fx_rates/{source}_{yyyymmdd}` | `source + date` | P2 | клиент запрашивает источник сам (на ПК ограничений CORS нет) |
| `archiveCancelledOrgs` | scheduler (ежедневно) | через 180 дней после `cancelled` (канон §12: `cancelled → archived`) — `billing_subscriptions.status = 'archived'` (и `entitlement`), `orgs.status = 'archived'` (запись запрещена, чтение и экспорт по запросу владельца), уведомления владельцу за 30/7/1 день; **данные не удаляются** | `org` | P3 | вручную в консоли Firebase |
| `purgeArchivedOrg` | callable (Console OP‑32, два разных сотрудника: `platform_owner` + `platform_admin`) | удаление данных архивной организации только после `archived`, срока хранения и экспорта, при принятой политике удаления **[РЕШЕНИЕ ВЛАДЕЛЬЦА]**; сроки обязательного хранения (налоговые, бухгалтерские документы, ПДн — R6) **[УТОЧНИТЬ у юриста]**. **Объём — исчерпывающий перечень SUBSCRIPTION_LOGIC §9.3 OP‑32:** (1) дерево `orgs/{orgId}/**` (разделы со снимками, `members`, `devices` с `license/current`, `telemetry`, `billing/*`, `billing_requests`, `stock_snapshots`, `support_sessions`, адресные объявления и флаги; сам `orgs/{orgId}` — последним); (2) верхний уровень с `org_id`: `tickets` (+ `messages`), `pairing_codes`, индексы `users/{uid}/orgs/{orgId}`, `org_health`, `billing_usage_snapshots`, `org_notes` (удалить или обезличить — [РЕШЕНИЕ ВЛАДЕЛЬЦА]); (3) Cloud Storage: `snapshots/`, `diagnostics/`, `exports/`, `backups/`, `media/` организации и вложения обращений; (4) старый журнал `stores/{legacy_store_id}/**`; (5) Firebase Auth — учётные записи **устройств** организации (учётные записи людей не удаляются). **Сохраняются** документы DREAM DEV: `billing_subscriptions/{orgId}` (+ `purged_at`), счета, платежи, кредиты, MRR, погашения купонов, напоминания, `billing_trial_registry`, `platform_audit`. Идемпотентна и возобновляема: прогресс по классам в `platform_purge_jobs/{orgId}` (⚠ в DATABASE_SCHEMA пока нет), `purged_at` — после всех классов; `platform_audit` `org.purge` с числом удалённых по классам | `org` | P3 | — (только режим B: нужен Admin SDK для Storage и Auth; на Spark OP‑32 недоступна, данные хранятся до перехода на Blaze) |
| `minVersionBroadcast` | Firestore‑триггер на `app_config/global` | FCM «нужно обновление», обновление `orgs/*.sync_proto_min` | `config.version` | P3 | клиент читает `app_config/global` при синхронизации |

### 5.4 Что работает без Cloud Functions (Spark) и решение о Blaze

| Возможность | Spark (сейчас) | Blaze |
|---|---|---|
| Синхронизация касс по разделам | да, в пределах общих квот проекта | да |
| Регистрация организации из приложения | да (правила; как `createStore`), вместе с пробной подпиской и `orgs/{org}/billing/entitlement` из текущей версии `billing_plans/business` (§5.2) | да, через функцию (антиспам, контроль повторных пробных периодов) |
| Приглашение сотрудника | да (`invites/{inviteId}` + правила) | да, + e‑mail |
| Отдельная учётная запись каждой установки, привязка, передача `org_pin_key` | да (анонимный вход + 10‑символьный код в `pairing_codes`, подтверждение устройства оператором, ключ — шифротекстом от уже привязанной установки) | да: код в пространстве одной организации (формат — [РЕШЕНИЕ ВЛАДЕЛЬЦА] §5.2; рабочее значение — 10 символов base32, как Spark), лимит попыток по вызывающему, подтверждение, custom claims |
| Лимиты тарифа при создании (кассы, филиалы, участники) | да для структуры: правила сравнивают счётчики `orgs/{org}.active_register_devices`, `active_branches`, `active_members` с `orgs/{org}/billing/entitlement.limits` (документ создан при регистрации); остальное — клиент по кэшу | полностью |
| Подписанная лицензия для офлайн‑проверки | **нет** (неподписанный кэш, подделывается правкой локальной БД) | да |
| Расписания: ежедневные отчёты, dunning, напоминания о долгах | нет (только локальный движок уведомлений, когда приложение запущено) | да |
| Telegram‑бот платформы, push FCM, SMS, e‑mail | нет | да |
| Вебхуки оплат подписки | нет (ручное подтверждение) | да, **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** |
| DREAM DEV Console (журналируемые записи, агрегаты) | **да, режим S** (SUBSCRIPTION_LOGIC §9.1, ПР‑СУБ‑11): прямая пакетная запись `billing_*`/`entitlement`/флагов с обязательной строкой `platform_audit/{command_id}`; агрегаты — заданием Console в браузере; **без** журналируемых callable и без сеансов поддержки (`supportRead`/`supportWrite`) | да, режим B (callable `consoleCommand_*`) |
| Снимки разделов, компакция журнала | только клиентский снимок | да |
| Серверная проверка изменений | нет (уровни 1–2) | да (уровень 3) |
| 2FA (TOTP), запрет самостоятельной регистрации | нет — нужна Identity Platform (R7 §3.8, D‑026) | да, при подключении Identity Platform [УТОЧНИТЬ условия тарифа] |
| Квоты | 50 000 чтений / 20 000 записей / 20 000 удалений в сутки, 1 ГиБ хранения на **весь проект** | оплата по операциям |

> **[РЕШЕНИЕ ВЛАДЕЛЬЦА] — переход на Blaze.** Рекомендация архитектуры: Blaze — обязательное условие коммерческого
> запуска SaaS независимо от функций, потому что квоты Spark общие для всех арендаторов проекта и не покрывают одного
> арендатора профиля M (§4.11). До перехода: пилот на 1–3 небольших магазинах с функциями из колонки Spark и
> реализацией ПР‑114 (учётные записи устройств). При переходе обязательно: бюджеты и оповещения GCP Billing
> (50/90/100 % месячного бюджета), ежедневный контроль операций по арендаторам (`aggregateUsage`), аварийный
> выключатель организации (`orgs/{org}.status = 'blocked'` проверяется правилами). Стоимость — **[ЦЕНА]**, расчёт по
> §4.11 в SUBSCRIPTION_LOGIC.md.

### 5.5 Проекты Firebase и окружения

| Окружение | Проект (сейчас, D‑026) | Цель (ПР‑118) | Данные |
|---|---|---|---|
| Разработка | — | Firebase Emulator Suite локально | синтетические |
| Тест | `dreampos-37b53` (тестовые магазины с `environment = 'test'`); запасной `dreampos-test-uz26` (nam5) | отдельный проект в `europe-west3` (тот же регион, что прод) | демо и тестовые организации |
| Стейджинг | — | тот же тестовый проект, отдельные организации для приёмки релизов | копии без персональных данных |
| Продакшен | `dreampos-37b53` (`europe-west3`) | `dreampos-37b53` — только боевые организации | данные арендаторов |

Тестовый трафик сейчас расходует квоты боевого проекта (R5 §1.17). Поле `environment` организации сохраняется как вторая
защита (D‑013, D‑025: демо‑база только в тестовую организацию). Разделение проектов — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** (D‑026
обновление 2026‑11‑26 закрепило один основной проект).

### 5.6 Резидентность данных

**Факты (R6 §A1.7, R7 §2.6):**

| Страна | Требование | Тег источника |
|---|---|---|
| Узбекистан | поправки к Закону «О персональных данных» подписаны 26.03.2026: обязательное хранение в стране — только биометрия, генетика и данные абонентов операторов связи; прочие персональные данные можно хранить за рубежом в «адекватных» странах (или по стандартным договорным условиям / международным стандартам); постановление Кабмина от 29.07.2026 — 49 стран, **включая Германию**; уведомление об утечке — 24 ч, отчёт — 72 ч | R6: [V] (kun.uz, daryo.uz); R7: Германия в списке «не проверена» — **противоречие отчётов, проверить по lex.uz** |
| Казахстан | персональные данные хранятся в РК (ст. 12 Закона 94‑V) | R6: [S] |
| Кыргызстан | с 05.02.2026 действует Цифровой кодекс (заменил закон 2008 г.); административные штрафы — с 23.11.2025, в т.ч. за обработку ПДн без регистрации; **явного требования локализации R6 не нашёл** | R6: [S] (ICNL, 24.kg); порядок регистрации оператора ПДн — [УТОЧНИТЬ] |
| Узбекистан, регистрация оператора ПДн в госреестре после поправок | не проверено | [УТОЧНИТЬ] |

**Какие персональные данные попадают в облако:** клиенты (имя, телефон, e‑mail, день рождения, долг, история покупок
в payload чеков), сотрудники (имя, телефон, PIN‑верификаторы, табель, зарплата), облачные учётные записи (e‑mail),
будущие данные рассрочки (ПИНФЛ, паспорт, адрес — R6 §A1.9) — наиболее чувствительные. Биометрия в облако **не
попадает** (вход по биометрии, если появится, — только средствами ОС на устройстве).

**Варианты:**

| Вариант | Суть | Плюсы | Минусы |
|---|---|---|---|
| A. Firestore `europe-west3` (сейчас) | все арендаторы УЗ/КГ в Франкфурте | без изменений архитектуры | зависит от юридического заключения; не подходит для КЗ |
| B. Локальный хостинг в УЗ | собственный бэкенд в дата‑центре УЗ | снимает вопрос локализации | другой бэкенд (не Firebase): транспорт, правила, функции, эксплуатация — существенная стоимость |
| C. Регион на арендатора | атрибут `organizations.data_region`; проект/бэкенд на регион; клиент выбирает конечную точку по региону | позволяет КЗ позже, не трогая УЗ | несколько проектов, Console агрегирует регионы |

**Рекомендация (ПР‑132):** A для УЗ и КГ **после юридической проверки** (обязательна до коммерческого запуска;
вопросы юристу: Германия в списке 49 стран; нужна ли регистрация базы ПДн в УЗ и регистрация оператора ПДн в КГ (штрафы за обработку без регистрации — R6); требования к согласию покупателя на
обработку телефона и дня рождения; порядок трансграничной передачи для данных рассрочки); с первого дня — атрибут
`data_region` организации и маршрутизация клиента по региону (`SyncTransport` уже позволяет сменить бэкенд, D‑026), чтобы
вариант C для КЗ не требовал переделки. Минимизация: в облако не отправляются паспортные данные, пока не решён вопрос
рассрочки; процедура уведомления об утечке 24/72 ч — в регламенте поддержки (DESIGN_REVIEW.md). **ТРЕБУЕТСЯ
ЮРИДИЧЕСКАЯ ПРОВЕРКА.**

---

## 6. Архитектура DREAM DEV Console

### 6.1 Состав

```mermaid
flowchart LR
  classDef app fill:#1168bd,color:#fff,stroke:#0b4884
  classDef cloud fill:#438dd5,color:#fff,stroke:#2e6295
  STAFF["Персонал DREAM DEV"] --> WEB["Console<br/>Flutter Web, Hosting"]:::app
  WEB -->|вход, TOTP| IDP["Auth + Identity Platform"]:::cloud
  WEB -->|чтение моделей| RM[("org_health, metrics_daily,<br/>tickets, platform_audit")]:::cloud
  WEB -->|режим B: все записи| CMD["consoleCommand функции"]:::cloud
  WEB -.->|режим S: пакет запись + platform_audit| BIL
  WEB -->|данные арендатора в сеансе поддержки| SR["supportRead"]:::cloud
  CMD --> RM
  CMD --> BIL[("billing_subscriptions, billing_*,<br/>orgs/org/billing/entitlement")]:::cloud
  CMD --> AUD[("platform_audit")]:::cloud
  SR --> AUD
  SR --> TEN[("orgs/org: разделы (в т.ч. sync_conflicts),<br/>устройства, audit_log арендатора")]:::cloud
  AGG["consoleAggregates, aggregateUsage"]:::cloud --> RM
  TEN --> AGG
  BIL --> AGG
```

Сводка организации (план, статус, MRR, здоровье) видна в `org_health`; счета, платежи, подписку
(`billing_subscriptions/{org}`) и `entitlement` персонал меняет в режиме B только через `consoleCommand_*`, в режиме S —
прямой пакетной записью с обязательной строкой `platform_audit/{command_id}` (как в матрице §5.2; SUBSCRIPTION_LOGIC
§9.1) — каждое изменение биллинга журналируется в обоих режимах.

| Аспект | Решение | Статус |
|---|---|---|
| Технология | Flutter Web, пакет приложения `apps/console`, общие пакеты `dd_ui`, `dd_core`, `dd_l10n` (ПР‑101); desktop‑сборка — опционально | [НОВОЕ] |
| SDK облака | официальный FlutterFire Web SDK (`firebase_auth`, `cloud_firestore`, `cloud_functions`) — в вебе нет причины D‑026 отказываться от FlutterFire (она касалась Windows); даёт подписки реального времени и MFA | [НОВОЕ], ПР‑119 |
| Хранилище | **без drift**, без журнала изменений, только модели чтения | канон §1 |
| Хостинг | Firebase Hosting, отдельный сайт; заголовки CSP, `X-Frame-Options: DENY`, `noindex` | [НОВОЕ] |
| Языки | ru (по умолчанию), en; uz/ky — по решению владельца | [НОВОЕ] |
| Экраны | группа SCR‑ADM (обзор, организации, карточка организации, подписки, планы и цены, модули и флаги, лимиты, платежи и счета, доходы, отток, поддержка, объявления, системные настройки, мониторинг, журнал платформы, персонал — канон §13) | COMPLETE_SCREEN_INVENTORY.md |

### 6.2 Вход и сессии

| Требование | Реализация |
|---|---|
| 2FA обязательна (канон §10) | Identity Platform MFA (TOTP); правила и функции требуют второй фактор в токене (claim `firebase.sign_in_second_factor` [УТОЧНИТЬ имя claim]) |
| Учётные записи персонала | создаёт только `platform_owner` через `consoleCommand_staffCreate` (режим S — прямой записью `platform_staff` с `platform_audit` в том же пакете; первичное заполнение — Admin SDK); самостоятельная регистрация в Console невозможна |
| Роли | custom claim `platform_role` ∈ {`platform_owner`, `platform_admin`, `billing_manager`, `support_agent`, `analyst`} (канон §10); дублируется в `platform_staff/{uid}` для аудита |
| Повторная аутентификация | для опасных действий (возврат денег, удаление организации, смена мин. версии, выдача ролей) — `auth_time` не старше 5 мин |
| Простой | выход после 30 мин бездействия |
| IP‑ограничение (опция) | проверяется в callable‑функциях по адресу запроса; правила IP не видят |
| Разделение обязанностей | `billing_manager` не видит сеансы поддержки; `support_agent` не меняет биллинг; `analyst` — только чтение агрегатов; удаление данных организации — подтверждение двух человек (`platform_owner` + `platform_admin`) |

### 6.3 Модели чтения

| Модель | Содержимое | Строит | Обновление |
|---|---|---|---|
| `org_health/{orgId}` (+ метаданные `orgs/{orgId}` и `billing_subscriptions/{orgId}`) | оценка здоровья с причинами, кассы оплаченные/активные, последняя активность, версии приложения, открытые конфликты, дни просрочки (DATABASE_SCHEMA §6.5); имя, бизнес‑профиль, environment, план, статус, MRR — из документов организации и подписки | `consoleAggregates` (режим S — задание Console) | ежечасно + по событию биллинга |
| `metrics_daily/{yyyymmdd}` | MRR, ARR, чистый прирост MRR и его составляющие, отток (клиентский и выручки), конверсия триалов, активные организации (формулы — R7 §2.10, SUBSCRIPTION_LOGIC.md) | `consoleAggregates` из `billing_mrr_events` (режим S — задание Console) | ежедневно |
| `orgs/{org}/devices/*.health` | метрики синхронизации устройства (§10.3) | устройства | каждые 15 мин при работе |
| сводка конфликтов | число открытых по видам — `telemetry.conflicts` → `org_health.open_conflicts` | `aggregateUsage` / задание Console | ежечасно |
| мониторинг стоимости | оценка чтений/записей/хранения по арендатору (`billing_usage_snapshots.ops_estimate`) | `aggregateUsage` | ежечасно |

### 6.4 Данные арендатора: только сеанс поддержки

1. Согласие и сеанс — **один документ** `orgs/{org}/support_sessions/{sessionId}` под путём арендатора
   (DATABASE_SCHEMA §6.3.8, USER_ROLES_AND_PERMISSIONS §9.5; прежние верхнеуровневый `support_sessions` и
   `orgs/{org}/support_grants/{staffUid}` объединены — самоконтроль р.2 CMP‑19). Сотрудник поддержки в Console
   запрашивает доступ (обращение, причина, `modules`, «только чтение»/«изменение», ПДн) → функция
   `consoleCommand_*` создаёт документ `status = 'requested'` (`requested_by`, `ticket_id`, `reason`); либо владелец
   сам выдаёт доступ в бэк‑офисе (Настройки → Поддержка) — документ сразу `active`. Одобряет, отклоняет, отзывает и
   продлевает **только владелец** (`granted_by`, `granted_at`, `allow_pii` и `allow_write` — по умолчанию `false`,
   `modules`, `starts_at`, `expires_at`: по умолчанию 4 ч, максимум 24 ч — [РЕШЕНИЕ ВЛАДЕЛЬЦА] вместе с DATABASE_SCHEMA
   §6.3.8); `ended` — функция по команде сотрудника, `expired` — `supportSessionExpiry` (истёк `expires_at` или запрос
   без ответа 24 ч). Персонал платформы документ напрямую не читает и не пишет; в режиме S (без функций) сеанс с
   доступом к данным не создаётся вовсе (принцип 6, USER_ROLES §9.5 п. 6).
2. Сотрудник открывает карточку организации; данные (устройства, конфликты — строки `sync_conflicts`, состояние
   синхронизации) запрашиваются через `supportRead`; функция проверяет активный сеанс (`status == 'active'`,
   `expires_at`, `modules`), роль и маскирует ПДн при `allow_pii == false`, и **тем же вызовом** пишет
   (а) `platform_audit` на **каждое** обращение (кто, что, когда, причина) и (б) **видимую арендатору** запись
   `audit_log` в разделе `org` от псевдоустройства `support:<staff_uid>`: `actor_type = 'platform_staff'`,
   `author_user_id = 'platform:<staff_uid>'`, `support_session_id`, `action = 'support.read'`, что открыто — без ПДн.
   Диагностический пакет читается не здесь, а через обращение (§10.2). Альтернатива — подколлекция
   `orgs/{org}/support_sessions/{id}/accesses/{n}` — отвергнута: журнал жил бы только онлайн и отдельно от общего аудита.
   Console получает список сеансов не чтением документа, а через функцию по `platform_audit` (DATABASE_SCHEMA §6.5).
3. Арендатор видит баннер «Поддержка DREAM DEV имеет доступ до {время}» и журнал «Действия поддержки в этом сеансе»
   (SCR‑SET‑31, SCR‑STF‑19 — фильтр `audit_log` по `support_session_id`); может отозвать доступ.
4. Запись от имени арендатора по умолчанию запрещена; если владелец выдал область «изменение» (`allow_write = true`),
   каждое изменение пишет функция `supportWrite` как обычное изменение раздела с `device_id = 'support:<staff_uid>'`,
   `author_user_id = 'platform:<staff_uid>'`, `support_session_id`, записью `audit_log` (`support.write`) и строкой
   `platform_audit` (персонал сам в разделы не пишет — правило §5.2 «пишут только учётные записи устройств»). Получатели
   принимают такие изменения по правилу уровня 2 (§5.2): сеанс `orgs/{org}/support_sessions/{support_session_id}`
   активен на `received_at`, `allow_write == true`, модуль сущности в `modules`, сущность из белого списка «настройки и
   справочники» (документы, деньги, склад, роли и биллинг — никогда); иначе `unauthorized_change`.

Console не воспроизводит журналы изменений и не строит бизнес‑состояние арендатора (это потребовало бы drift и
воспроизведения всего журнала в браузере — R5 §2.9).

---

## 7. Лицензирование и права по тарифу (entitlements)

### 7.1 Понятия

| Понятие | Где | Кто меняет |
|---|---|---|
| План и версия плана | `billing_plans/{p}/versions/{v}` | Console (режим B — функции; режим S — прямая запись с `platform_audit`) |
| Подписка организации: план, статус, период, пробный период, доп. опции, льготы | `billing_subscriptions/{org}` + `items` | режим B — функции (`billingStateMachine`, оплаты, Console); режим S — Console с `platform_audit`, пробная — клиент один раз (§5.2) |
| Права по тарифу (entitlements): модули (`features`) и лимиты (`limits`) | `orgs/{org}/billing/entitlement` — материализация подписки (SUBSCRIPTION_LOGIC §2.5) | те же, что подписку |
| Флаги функций (технические: выкатка, аварийное отключение) | `feature_flags`, `orgs/{org}/feature_overrides` | Console |
| Лицензионный токен устройства | `orgs/{org}/devices/{deviceId}/license/current` (`token`, `kid`, `rev`, `jti`, `issued_at`, `exp`) → локально `license_cache` — единственный путь подписанной лицензии (DATABASE_SCHEMA §6.3.13; поле `entitlement.license_token` и путь `licenses/{orgId}/devices/{deviceId}` отклонены, самопроверка р.1 XDOC‑06/SUB‑5) | `issueLicense` (режим B); в режиме S токена нет — неподписанный `entitlement` (`license_cache.source = unsigned_doc`) |

Приоритет флагов (R7 §3.3): глобальное значение < план < переопределение организации < переопределение устройства;
права по тарифу и флаги **не смешиваются** (флаг не включает платный модуль, тариф не обходит аварийное отключение).

### 7.2 Формат токена

JWS compact, алгоритм EdDSA (Ed25519), заголовок с `kid` для смены ключей:

```json
{
  "iss": "dreamdev-licensing", "aud": "dreampos", "jti": "5f2c…", "kid": "lic-2026-1",
  "sub": "<org_id>", "dev": "<device_id>", "br": "<branch_id>", "env": "production",
  "iat": 1795737600, "nbf": 1795737600, "exp": 1796947200,
  "grace_days": 7,
  "status": "active", "status_until": "2027-01-02T00:00+05:00",
  "paid_until": "2027-01-01T00:00+05:00",
  "plan": "business", "plan_version": 3,
  "feat": ["module.multi_warehouse", "module.loyalty", "module.finance", "module.purchasing"],
  "lim": {"branches": 3, "registers": 6, "users": 15, "warehouses": 6, "skus": 20000},
  "min_app": "1.4.0", "min_sync_proto": 2
}
```

(названия модулей и значения лимитов — SUBSCRIPTION_LOGIC.md; в примере — значения плана «Бизнес» из канона §12;
`registers` — **общий пул касс организации** (`limits.registers`, SUBSCRIPTION_LOGIC §1.2) — **рабочее значение до
[РЕШЕНИЕ ВЛАДЕЛЬЦА] РВ‑34** (модель лимита касс: «2 на филиал», канон §12, или общий пул, ПР‑СУБ‑03; DEVELOPMENT_ROADMAP
§12, DESIGN_REVIEW §5 №19); значение пула ждёт решения В‑СУБ‑1; `skus` и `warehouses` — плейсхолдеры; период оплаты в примере — 2026‑12‑01…2027‑01‑01,
день D0 = 2027‑01‑01 ещё `active`).

| Правило | Значение |
|---|---|
| Срок токена `exp` | **всегда `iat + 14 дней`** (в примере `exp − iat` = 1 209 600 с) и не зависит от оплаты: короткий, чтобы отзыв устройства и смена плана доходили до офлайн‑устройств; токен, выданный устройству в `past_due` или в пробном периоде, действителен как обычный |
| `status`, `status_until` | статус подписки на момент выдачи и дата, до которой он действует без новых событий; ставит `billingStateMachine` (§5.3; в режиме S — Console при изменении подписки): `trialing` → `trial_end`; `active` → `current_period_end + 1 дн` (= `due_at`; день D0 = `current_period_end` ещё `active`, SUBSCRIPTION_LOGIC §3.1, ПР‑СУБ‑06); `past_due` → `past_due_since` + 7 дн; `restricted` → `restricted_since` + 7 дн; `suspended` → дата отмены; `cancelled` → `archive_after` (канон §12) |
| Статус на клиенте | если `trusted_now ≤ status_until` — `status` из токена; иначе клиент сам продвигает статус по цепочке канона §12: в `status_until` наступает следующий статус (`active` → `past_due` → `restricted` → `suspended`), дальнейшие — по срокам канона (`past_due` 7 дней, `restricted` 7 дней); например, для токена `active` дни 1–7 после `status_until` — как `past_due`, 8–14 — `restricted`, с 15‑го — `suspended` (для истёкшего пробного периода — правило SUBSCRIPTION_LOGIC.md). Так устройство в сети с `past_due` (свежий токен, `status = past_due`) отличается от офлайн‑устройства со старым токеном `active`, у которого прошёл `status_until` (баннер «Оплатите подписку или подключитесь к интернету: статус мог измениться») |
| `paid_until` | «оплачено до» — только для текста баннеров и экрана подписки; на допуск не влияет (у пробного периода отсутствует) |
| Офлайн‑льгота | `grace_days = 7` после `exp` (канон §4, предложение) |
| Обновление | при каждой успешной синхронизации, не реже раза в сутки при наличии связи; немедленно по FCM «лицензия изменилась» |
| Проверка | подпись вшитым публичным ключом (`kid` ∈ список ключей сборки), `aud`, `sub` = организация файла, `dev` = это устройство, `nbf ≤ trusted_now` |
| Библиотека | Ed25519 из пакета `cryptography` 2.9.0 или JWS из `dart_jsonwebtoken` 3.4.1 (оба поддерживают EdDSA — R7 §2.7) [УТОЧНИТЬ на спайке] |
| Ключи | закрытый — в Secret Manager, доступ только у `issueLicense`; в сборке — текущий и следующий публичные ключи; компрометация → выпуск версии с отозванным `kid` + повышение `min_app` |

> ⚠ Вопрос к канону (§4 «продолжает работу до validUntil + offlineGrace»): если `validUntil` понимать как «оплачено до»,
> при годовой оплате устройство сможет работать офлайн год с отменённой или возвращённой подпиской, а утерянное
> устройство невозможно отключить. Рекомендация: `validUntil` = `exp` токена (`iat` + 14 дней); статус подписки и
> срок его действия — отдельные поля `status`, `status_until`; «оплачено до» — поле `paid_until` для баннеров.

### 7.3 Состояния клиента

```mermaid
stateDiagram-v2
  state "Полный режим" as full
  state "Полный режим + баннер" as grace
  state "Ограничен — касса продаёт, бэк-офис только чтение" as restricted
  state "Приостановлен — вход, чтение, экспорт; касса: только закрыть смену" as suspended
  state "Отменён — чтение и экспорт, 180 дней; касса: только закрыть смену" as cancelled
  state "Архив — только экспорт и закрытие ранее открытой смены" as archived
  state "Нужна проверка онлайн" as check
  [*] --> full: валидный токен, статус active или trialing
  full --> grace: статус past_due или exp прошёл без связи
  grace --> full: оплата или токен обновлён
  grace --> restricted: статус restricted или exp плюс grace_days прошёл
  full --> restricted: статус restricted в новом токене
  full --> suspended: статус suspended в новом токене
  restricted --> suspended: статус suspended или 7 дней после конца льготы
  restricted --> full: оплата, новый токен
  suspended --> full: оплата, новый токен
  full --> cancelled: статус cancelled в новом токене
  suspended --> cancelled: статус cancelled
  cancelled --> full: подписка возобновлена
  cancelled --> archived: прошёл archive_after
  full --> check: часы переведены назад
  check --> full: онлайн-проверка успешна
```

| Состояние клиента | Причина | Касса | Бэк‑офис | Синхронизация | Баннер |
|---|---|---|---|---|---|
| Полный | токен действителен; `trialing`/`active` в пределах `status_until` | да | да | да | для `trialing` — «Пробный период до {date}» |
| Полный + баннер | `past_due` (дни 1–7, канон §12: из свежего токена или вычислен клиентом по `status_until`) или `exp` < сейчас ≤ `exp + 7 дн` | да | да | да | «Оплатите подписку до {date}» / «Подключитесь к интернету до {date}, чтобы продлить лицензию» |
| Ограничен | `restricted` (дни 8–14) или офлайн‑льгота истекла | продажи, возвраты, смены — да | только чтение, кроме смен/продаж/возвратов (канон §12) | да | «Подписка ограничена» |
| Приостановлен | `suspended` (с 15 дня) или 7 дней в «Ограничен» из‑за отсутствия связи | новый чек нельзя; **начатый чек завершается** (оплата, печать, фискализация); открытую смену можно закрыть (X, Z, инкассация, повтор фискализации) — SCR‑POS‑55; SUBSCRIPTION_LOGIC §3.3, §6.3, §6.6 (ПР‑СУБ‑08) | вход, чтение, экспорт | забор и выгрузка уже проведённых документов (новых нет) | «Подписка приостановлена. Данные доступны для просмотра и экспорта» |
| Отменён | `cancelled` (канон §12: данные хранятся 180 дней) | новый чек нельзя; начатый чек завершается; открытую смену можно закрыть (X, Z, инкассация, повтор фискализации) — SCR‑POS‑55; SUBSCRIPTION_LOGIC §3.3, §6.6 | вход, чтение, экспорт | забор и выгрузка неотправленного | «Подписка отменена. Данные доступны для экспорта до {archive_after}. Возобновить подписку можно в «Настройки → Подписка»» |
| Архив | `archived` (`orgs.status = 'archived'`, правила запрещают запись) | только закрыть ранее открытую смену (локально; SUBSCRIPTION_LOGIC §6.6 п. 5) | только экспорт локальных данных (`/blocked/license_archived`) | нет | «Организация в архиве. Экспорт данных — в «Настройки → Данные»; восстановление — через поддержку DREAM DEV» |
| Нужна проверка онлайн | перевод часов назад (§7.5) | текущая открытая смена продолжает работать; новую смену открыть нельзя | да | да | «Часы устройства переведены назад. Подключитесь к интернету» |

Сроки «7 дней в Ограничен без связи → Приостановлен» и сама блокировка кассы из‑за долгого отсутствия связи (а не
неоплаты) — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]**: это компромисс между защитой выручки DREAM DEV и принципом офлайн‑first.
Данные никогда не удаляются из‑за неоплаты без уведомлений и экспорта (канон §12).

### 7.4 Потоки

```mermaid
sequenceDiagram
  participant A as DreamPOS
  participant F as issueLicense
  participant B as billing_subscriptions и entitlement
  participant S as Secret Manager
  A->>F: refreshLicense(org, device, текущий jti)
  F->>B: прочитать подписку, статус, модули, лимиты
  F->>F: проверить членство и статус устройства
  F->>S: получить ключ подписи
  F-->>A: JWS, exp, status, status_until, время сервера
  A->>A: проверить подпись, сохранить license.jws, обновить метку часов
  Note over A: без связи используется сохранённый токен до exp плюс grace_days
```

### 7.5 Защита от перевода часов

1. Метка `clock_high_water = max(время сервера из ответов, local_now)` хранится в ОС‑хранилище и в БД организации;
   обновляется при каждом ответе сервера и раз в минуту работы.
2. Если `local_now < clock_high_water − 10 мин` → состояние «Нужна проверка онлайн» (таблица §7.3) + запись аудита
   `clock.rollback` + алерт владельцу при следующей синхронизации.
3. Доверенное время — `received_at` изменений (`request.time` правил), заголовок `Date` ответов Google, `iat` токена
   (§4.6).
4. `TrustedClock` (провайдер `clockProvider`) — единственный источник «сейчас» для лицензии, срока возврата, сроков
   долгов и закрытия периода; UI‑время показывается по часам устройства в часовом поясе филиала.

### 7.6 Точки контроля прав по тарифу

| Действие | Где проверяется | Офлайн |
|---|---|---|
| Создать филиал | функция/правила: `orgs/{org}.active_branches < entitlement.limits.branches`, рост счётчика в транзакции создания `partitions/branch_<id>` (SUBSCRIPTION_LOGIC §6.5) | нельзя (канон §4: регистрация и изменения структуры — онлайн) |
| Привязать устройство к кассе | функция или правила: `orgs/{org}.active_register_devices < entitlement.limits.registers` — считаются **только устройства с `register_id`** (общий пул касс организации — рабочее значение до [РЕШЕНИЕ ВЛАДЕЛЬЦА] РВ‑34); устройства бэк‑офиса и телефоны — мягкий лимит `devices_backoffice` (предупреждение) | нельзя |
| Пригласить сотрудника с облачной учётной записью | функция/правила: `orgs/{org}.active_members`, рост в пакете принятия приглашения (SUBSCRIPTION_LOGIC §6.5 ⚠) | нельзя |
| Создать сотрудника только с PIN | клиент по токену (`lim.users`) | можно; при превышении на двух офлайн‑устройствах — состояние «вне лимита» для последних созданных (канон §12) + конфликт |
| Создать товар/вариант | клиент по токену (`lim.skus`, мягкий лимит с 10 % запаса) | можно; продажа никогда не блокируется мягким лимитом (R7 §2.2) |
| Модуль (склады, рассрочка, маркировка, фискализация, ЭСФ, финансы) | клиент: `RouteMeta.feature` (охранник G9), use case (`EntitlementService.require`) | по токену |
| Понижение тарифа | функция помечает лишние объекты «вне лимита» (неактивны, владелец выбирает какие), ничего не удаляет (канон §12) | применяется при следующей синхронизации |

До Blaze (Spark) лимиты и статус берутся из неподписанного `orgs/{org}/billing/entitlement` (кэш в БД) — риск подделки правкой
локального файла; **принять ли его на пилоте — [РЕШЕНИЕ ВЛАДЕЛЬЦА]** (альтернатива — пилот только после Blaze);
закрывается ПР‑120 после перехода на Blaze. Текущая заглушка пробного периода
(`trialPeriodDays = 30` от локального `installed_at`, `lib/features/settings/settings_logic.dart:15, 289`) сбрасывается
переустановкой и удаляется в пользу серверного пробного периода организации.

---

## 8. Слой оборудования (HAL) и адаптеры интеграций

### 8.1 Текущее состояние

| Устройство | Статус | Где |
|---|---|---|
| Чековый принтер | [ЧАСТИЧНО] PDF через системный диалог печати (`Printing.layoutPdf`), ширина 58/80 мм из локального ключа `receipt_width_mm`; текстовый рендер `ReceiptData.toText(width: 42)` для будущего ESC/POS | `lib/core/printing/receipt.dart:56-58, 128-136`; `gift_receipt.dart:181` |
| Денежный ящик | нет | — |
| Сканер ШК | [ЕСТЬ] HID‑клавиатура: фокус, очередь быстрых сканов, `qty*code`, советы по настройке | `lib/features/pos/pos_screen.dart`, `cart_controller.dart` `parseScanInput`, `devices_section.dart` |
| Сканер камерой (Android, браузер) | [ЧАСТИЧНО] (линия 1.x, ветка `integrate/1.1`; в `main` нет): камера на `mobile_scanner` 7.5.0 в документах и в «Складе» на телефоне, в кассе кнопки камеры нет; камера в браузере — `BarcodeDetector` или собственная копия zxing‑wasm 3.1.6; **[НЕ ПРОВЕРЕНО]** на устройствах (§8.3) | `lib/core/hardware/camera/camera_scan.dart`, `lib/core/hardware/web_scan.dart` (ветка `integrate/1.1`) |
| Весы | [ЧАСТИЧНО] ручной ввод веса для кг/л/м | `lib/features/pos/pos_actions.dart` |
| Принтер этикеток | [ЧАСТИЧНО] PDF‑ценники EAN‑13/EAN‑8 | `lib/features/products/price_labels.dart` |
| Экран покупателя, платёжный терминал, фискальный модуль | нет (терминал и фискализация — по D‑014) | — |
| Пакеты оборудования | нет (только `pdf`, `printing`) | `pubspec.yaml` |
| Проверка на реальном оборудовании | **не проводилась** | `PROJECT_STATUS.md` «Не проверено» |

### 8.2 Интерфейсы `lib/core/hardware/` [НОВОЕ]

```dart
/// Транспорт байтов к устройству. Реализации — §8.3.
abstract interface class RawTransport {
  String get uri;                                   // 'winspool:EPSON TM-T20III', 'tcp:192.168.1.50:9100', 'com:COM3?baud=9600'
  Future<void> open();
  Future<void> write(Uint8List bytes, {Duration timeout = const Duration(seconds: 5)});
  Stream<Uint8List> get input;                      // ответы весов, статус ящика, VFD
  Future<void> close();
}

abstract interface class ReceiptPrinter {
  PrinterCapabilities get caps;                     // ширина (мм, точек), кодовые страницы, резак, порт ящика, QR
  Future<PrintResult> printReceipt(ReceiptDocument doc);   // ReceiptDocument строится из ReceiptData [ЕСТЬ]
  Future<PrintResult> printRaw(Uint8List escPos);
  Future<PrinterStatus?> status();                  // null — устройство не сообщает статус
}

abstract interface class CashDrawer {
  Future<void> open({DrawerPin pin = DrawerPin.pin2, int onMs = 50, int offMs = 500});   // ESC p m t1 t2
  Future<DrawerState?> state();
}

abstract interface class BarcodeScanner { Stream<ScanEvent> get scans; }   // raw, source: hid | serial | camera | intent
abstract interface class Scale {
  Stream<WeightReading> readings();                 // grams, stable, overload, underload
  Future<WeightReading> readStable({Duration timeout = const Duration(seconds: 3)});
  Future<void> tare();
}
abstract interface class LabelPrinter { Future<PrintResult> printLabels(List<LabelJob> jobs); }   // TSPL | ZPL | PDF
abstract interface class CustomerDisplay { Future<void> show(CustomerDisplayState state); }       // строки, итог, сдача, QR
abstract interface class PaymentTerminal {
  Future<CardResult> sale(int amountMinor, String currency, {required String reference});
  Future<CardResult> refund(int amountMinor, String currency, {required String originalRrn});
  Future<CardResult> cancelLast();
}
```

`FiscalModule` из канона §16 реализуется как адаптер `FiscalProvider` (§8.8): в УЗ фискальный модуль — USB‑токен или
SIM‑карта, работающая через ПО провайдера, а не напрямую из DreamPOS (R7 §4.8).

### 8.3 Транспорты и драйверы по платформам

| Транспорт / драйвер | Windows | Android | Кандидат реализации (R7 §4) | Зрелость | Статус |
|---|---|---|---|---|---|
| `WinSpoolTransport` (RAW в установленную очередь) | да | — | FFI `winspool.drv` (`OpenPrinter → StartDocPrinter(RAW) → WritePrinter`), пакет `win32` или `DynamicLibrary.open`; не работает для XPS‑драйверов | высокая (API ОС) | [НОВОЕ] |
| `TcpTransport` (порт 9100) | да | да | `dart:io Socket` | высокая | [НОВОЕ] |
| `SerialTransport` (COM, в т.ч. Bluetooth SPP на Windows) | да | USB‑serial | `flutter_libserialport` 0.6.0 / `serial_port_win32` 3.0.0; Android — `usb_serial` 0.6.0 (ищет сопровождающего) | средняя | [НОВОЕ] |
| `AndroidUsbTransport`, `AndroidBtTransport` | — | да | `flutter_usb_printer`, `print_bluetooth_thermal` (принтер должен быть сопряжён в ОС) | средняя | [НОВОЕ] |
| `VendorTransport` (встроенные принтеры POS‑терминалов) | — | Sunmi, iMin | `sunmi_printer_plus` 4.2.0 (печать, ящик, LCD), `imin_printer` | средняя | [НОВОЕ] |
| Камера (сканирование) | нет | да | `mobile_scanner` 7.5.0 (EAN, Code128, QR, **DataMatrix**) | высокая | [НОВОЕ]; [ЧАСТИЧНО] в линии 1.x (ниже) |
| Широковещательный сканер (Sunmi, Zebra) | — | да | канал платформы на `com.sunmi.scanner.ACTION_DATA_CODE_RECEIVED` / DataWedge | — | [НОВОЕ] |
| Второй монитор (экран покупателя) | да | Presentation API | `desktop_multi_window` + `screen_retriever`/`window_manager`; Android — `flutter_presentation_display` | средняя / низкая | [НОВОЕ] |
| VFD‑дисплей покупателя | COM | USB‑serial | команды CD5220 | — | [НОВОЕ] |
| PDF‑печать (запасной путь) | да | да | `printing` [ЕСТЬ] | высокая | [ЕСТЬ] |

Генерацию байтов ESC/POS DreamPOS делает сам (`EscPosEncoder`): популярный `esc_pos_utils_plus` не обновлялся с
2024‑09 и кодирует текст в latin1 (R7 §4.1). Выбор пакетов фиксируется после спайка на реальном оборудовании
[УТОЧНИТЬ]; ни один пакет оборудования сейчас не подключён.

**Сканирование в линии 1.x — [ЧАСТИЧНО] (линия 1.x, ветка `integrate/1.1`; в `main` нет).** Фраза «ни один пакет
оборудования не подключён» верна для `main`; в `integrate/1.1` из пакетов сканирования подключён только
`mobile_scanner` 7.5.0.

| Источник | Что есть | Чего нет | Ветка |
|---|---|---|---|
| Камера: Android, приложение iOS, телефонный браузер | `lib/core/hardware/camera/camera_scan.dart`, `CameraScanPage`: EAN‑13/8, UPC‑A/E, Code128, QR, DataMatrix; считается только код в рамке (два кода в рамке — ни один); фонарик, смена камеры; режимы «один код» и «непрерывно»; `ScanDebouncer` — тот же код снова после 1,5 с вне кадра; сигнал (канал Android) и вибрация; тосты «+1», «Кол‑во…», «Создать товар» (по праву редактирования товаров); при запрете камеры — «Открыть настройки». Используется в приходе (непрерывно, +1), инвентаризации, заказе поставщику, модальном выборе товара, редакторе товара (штрихкод) и «Поиске товара» на телефоне. `cameraScanSupportProvider`: Android, приложение iOS, телефонный браузер; на Windows кнопки скрыты | кнопки камеры в кассе | `feature/mobile-stock` (3c4d813, 97b369e) → `release/1.0` → `integrate/1.1` |
| Камера в браузере | `lib/core/hardware/web_scan.dart` (+ `web/web_scan_web.dart`): встроенный `BarcodeDetector` (Android Chrome, Chrome/Edge на macOS) или собственная копия zxing‑wasm 3.1.6 (`web/vendor/zxing-wasm/3.1.6/`, с согласия владельца, 5f956b0); иначе экран объясняет причину и даёт ручной ввод кода; писк через WebAudio | код для браузера в обычных тестах не запускается (docs/WEB.md) | `feature/web` (3e46c65, 4e48743, 5f956b0) → `integrate/1.1` |
| HID‑сканер | режим клавиатуры в поле поиска: поле держит фокус, очередь сканов, множитель `N*код` | классификатора по таймингу < 30 мс и приёма при любом фокусе: на ПК без фокуса в поле скан не принимается, F2 возвращает фокус | `integrate/1.1` и `main` (§8.1) |
| COM, Bluetooth SPP, Sunmi/Zebra | — | нет: пакетов serial, Bluetooth и DataWedge в `lib` нет | — |

Проверка на устройствах — **[НЕ ПРОВЕРЕНО]**: записей о проверке подбора и сканирования на настоящих устройствах нет.
docs/MOBILE.md §7 («здесь проверить нельзя — нет устройства»): проверены только сборка APK и Windows, состав APK,
выравнивание 16 КБ, модульные и виджет‑тесты; чек‑лист сканов EAN‑13/8, UPC‑A, Code128, QR, DataMatrix на телефоне не
отмечен. docs/PILOT_LAUNCH: «На телефоне не проверено: камера, …». Тесты 3c4d813 — виджет‑тесты с поддельным сканером;
проверка 656fd01 — сборка APK (zipalign, выравнивание ELF ≥ 16 КБ), а не устройство. docs/WEB.md: Safari на iPhone
«на настоящем iPhone ещё не проверено».

**Транспорты на iOS (iPhone) — [НОВОЕ, запрос владельца]; объём — [РЕШЕНИЕ ВЛАДЕЛЬЦА] РВ‑45 (§2.1).** Вся таблица —
**[НЕ ПРОВЕРЕНО]**: iOS‑сборки нет, на iPhone ничего не проверялось (§2.1). Первая таблица §8.3 остаётся таблицей
Windows и Android.

| Транспорт / драйвер | iOS | Кандидат реализации | Ограничения | Статус |
|---|---|---|---|---|
| Камера (сканирование, непрерывный режим SCR‑SYS‑49, POS_WORKFLOWS W43) | да | `mobile_scanner` — тот же пакет, что на Android (кандидат; на iOS — спайк) | отказ в камере повторно не запрашивается — «Открыть настройки» и «Ввести код вручную»; беззвучный режим может глушить сигнал скана — опора на вибрацию и вспышку строки (ПР‑UI‑01, `motion`, вспышка 1200 мс) [УТОЧНИТЬ] | [НОВОЕ], [НЕ ПРОВЕРЕНО] |
| HID‑сканер по Bluetooth (режим клавиатуры) | да | аппаратная клавиатура Flutter (`HardwareKeyboard`), без пакетов | при подключённом HID iOS скрывает экранную клавиатуру — количество вводится собственной цифровой панелью (SCR‑POS‑58, SCR‑SYS‑50), а не системной; приём символов без поля в фокусе и классификатор по таймингу < 30 мс (`scan_hid_max_interval_ms`, ПР‑ПДБ‑08) — [УТОЧНИТЬ спайком]: Bluetooth может присылать символы пачками, порог настраивается; запасной путь — поле поиска в фокусе, как HID на ПК в линии 1.x | [НОВОЕ], [НЕ ПРОВЕРЕНО] |
| Bluetooth SPP (последовательный) | нет | — | классический Bluetooth на iOS — только у моделей, сертифицированных Apple [УТОЧНИТЬ]; сканер переводится в режим HID (подсказка в SCR‑SET‑16) | — |
| USB, COM (`SerialTransport`), широковещательный сканер Sunmi/Zebra | нет | — | на iPhone нет ни портов, ни встроенных сканеров | — |
| Чековый принтер по Bluetooth | только BLE | пакет BLE [УТОЧНИТЬ спайком] | классический Bluetooth — только у сертифицированных Apple моделей [УТОЧНИТЬ] | [НОВОЕ], [НЕ ПРОВЕРЕНО] |
| `TcpTransport` (LAN 9100) | да | `dart:io Socket` | iOS сам спрашивает доступ к локальной сети (`NSLocalNetworkUsageDescription`) | [НОВОЕ], [НЕ ПРОВЕРЕНО] |
| PDF‑печать (запасной путь) | да [УТОЧНИТЬ] | `printing` (системный диалог печати) | — | [НЕ ПРОВЕРЕНО] |
| Второй экран, весы по COM | нет | — | весы — только весовые штрихкоды (§8.6 п. 3.3) | — |
| Фискальный модуль | зависит от провайдера | `FiscalProvider` (§8.8) | поддерживает ли провайдер iOS — [УТОЧНИТЬ у провайдера, канон §21]; без этого продажа с фискальным чеком на iPhone не делается (§2.1) | — |

**Режим печати чека — по содержимому, а не по языку (канон §21: CP866 не содержит Ң/Ө/Ү и узбекский ʻ).** На
ru‑чеке в УЗ/КГ встречаются наименования товаров, юрлица, клиента, адреса и фискальный блок провайдера на узбекском
или кыргызском, поэтому:

1. Весь текст чека сначала проходит `L.printable` (нормализация); замена ʻ ʼ ‘ ’ → ASCII `'` выполняется **только в
   текстовом режиме** (в растре символы печатаются как есть).
2. Если хотя бы один символ чека не входит в кодовую страницу профиля принтера (`ESC t n`, номер таблицы из профиля) —
   **весь чек** печатается растром (`GS v 0`); текст ESC/POS CP866 — только при полной совместимости (ru‑чек без ʻ Ң Ө Ү).
3. Для организаций УЗ/КГ режим по умолчанию — растр (настройка профиля принтера может включить текст для ru‑чеков,
   правило п. 2 при этом действует).
4. Шрифт растра — **IBM Plex Mono** (D‑028, решение владельца РВ‑15; UI_UX_DESIGN_SYSTEM ПР‑UI‑26), интерфейс —
   Onest (§2.8); до перевода рендерера чека [ЕСТЬ] печатает Roboto с патчем ʻ (D‑016). en‑чек без несовместимых символов — текст.

Фискальный QR (от провайдера) — командой QR принтера или растром. PDF‑путь остаётся запасным.

### 8.4 Конфигурация оборудования на кассе

Профили оборудования — **локальная** таблица устройства (не синхронизируется; оборудование принадлежит машине — как
сейчас ключи `printer_`, `hw_`, `sync_tables.dart:175`): `kind` (receipt_printer | drawer | scanner | scale |
label_printer | customer_display | payment_terminal | fiscal), `driver` (escpos | tspl | zpl | cas_ecr | massa_k_100 |
shtrih_pos2 | mt_sics | cd5220 | sunmi | pdf), `transport_uri`, `params` JSON (ширина в точках, кодовая страница, порт и
импульс ящика, скорость порта, шаблон весового штрихкода), `is_default`, `last_test_at`, `last_error`.

| Функция | Поведение |
|---|---|
| Обнаружение | Windows: установленные очереди печати, список COM‑портов; сканирование подсети на порт 9100 — только по кнопке; Android: USB‑устройства, сопряжённые Bluetooth‑устройства, встроенный принтер Sunmi/iMin |
| Проверка | кнопки «Пробная печать», «Открыть ящик», «Прочитать вес», «Показать на экране покупателя», статус и последняя ошибка (сейчас — пробная печать PDF, `devices_section.dart:287-335`) |
| Перенос | экспорт/импорт профиля JSON для однотипных касс |
| Безопасность | открытие ящика без продажи — отдельное право и аудит `drawer.open` (R7 §4.2) |

### 8.5 Координатор оборудования

`HardwareCoordinator` подписан на события после commit (§2.3); ни одна ошибка оборудования не откатывает документ.

| Событие | Действия | При сбое |
|---|---|---|
| `SaleCompleted` | фискализация (если включена, §8.8) → печать чека (если `auto_print_receipt`) → импульс ящика (только при наличной части оплаты) → экран покупателя «Спасибо, сдача …» | задание печати в локальной очереди, кнопка «Повторить печать», аудит `print.fail`; ящик можно открыть вручную по праву |
| `ReturnCompleted`, `ExchangeCompleted` | фискализация возврата → печать → ящик при наличном возврате | то же |
| `ShiftClosed` | Z‑отчёт провайдера (если поддерживается) → печать Z | Z помечается «не фискализирован», алерт |
| `CashInOut` | ящик, печать квитанции | — |
| `CartChanged` | экран покупателя (строки, итог, QR оплаты) | экран показывает «Касса занята» |

### 8.6 Обработка сканирования

1. Ввод: HID [ЕСТЬ] / COM / камера / широковещательный intent → `ScanEvent`.
   - **HID по таймингу [НОВОЕ]** (POS_WORKFLOWS W39; PICKER_SPEC Р‑4, §6.1 п. 5): символы с интервалом < 30 мс и
     суффиксом Enter, длина ≥ 4 → `ScanEvent` при любом фокусе кассы и подбора SCR‑SYS‑48, кроме окон, ждущих свой
     скан (SCR‑POS‑06, SCR‑POS‑33 и другие — PICKER_SPEC §7.5 п. 3); первый символ держится ≤ 30 мс, пока не ясно, скан это или человек. F2 перед сканом
     не нужен. На iOS — [УТОЧНИТЬ спайком] (§8.3). Медленный Bluetooth‑сканер — по префиксу `scan_hid_prefix`
     (ПР‑ПДБ‑12); окно, которое скан не ждёт (оплата, SCR‑SYS‑29, SCR‑POS‑13), скан отклоняет; на Windows HID‑скан при
     неактивном окне до программы не доходит — индикатор «Окно не активно» (PICKER_SPEC §7.5).
   - **Камера:** тот же код повторно не считается 1 500 мс — нужно убрать код из кадра или нажать «+1» (SCR‑SYS‑49).
   - **Количество скана:** `N*код` [ЕСТЬ] или непустой буфер строки таблицы подбора («N, скан» [НОВОЕ], PICKER_SPEC
     §6.1 п. 5): классификатор получает количество вместе с кодом, буфер очищается.
   - Пороги — ключи `device_settings` `scan_hid_max_interval_ms` 30, `scan_min_length` 4, `camera_repeat_delay_ms` 1500
     (ПР‑ПДБ‑08). В заморозку схемы v8 они не входят (E5_SCHEMA_FREEZE, вводная часть: всё неперечисленное — позже,
     поезд 2.x, DEVELOPMENT_ROADMAP §4.1); до их появления — константы сборки с теми же значениями.
2. Нормализация: обрезка, исправление раскладки (цифры, набранные в русской раскладке), восстановление разделителя
   GS1 (`0x1D`): сканер настраивается подставлять печатный символ вместо GS [УТОЧНИТЬ по модели].
3. Классификация (порядок):
   1. GS1 DataMatrix (`01` + GTIN + `21` + серийный …) → код маркировки (M05/M25): онлайн‑проверка через провайдера;
      без связи — блокировка позиции (`marking_offline`, §3.3).
   2. Точное совпадение в `barcodes` (уникальный индекс) — вариант товара, коэффициент упаковки.
      - **QR товара и GTIN [НОВОЕ, ПР‑ПДБ‑09]** (PICKER_SPEC §7.2): если точного совпадения нет, из кода извлекается
        GTIN — из GS1 Digital Link (`https://…/01/<GTIN>/…`) или из строки элементов GS1 с AI 01 без AI 21 (с AI 21 —
        маркировка, п. 1); префиксы символики `]d2`, `]Q3`, `]C1` и FNC1/GS отбрасываются. GTIN ищется в `barcodes.code`:
        GTIN‑14 как есть, затем без ведущего 0 как EAN‑13; так же UPC‑A ↔ EAN‑13 (ведущий 0).
   3. Весовой шаблон (префиксы по политике канона §21, по умолчанию 21–25; контрольная цифра) → PLU → количество = вес.
   4. Карта лояльности (по умолчанию 28–29) → клиент.
   5. Код сертификата → оплата сертификатом.
   6. QR DreamPOS — по префиксу `dd:` (POS_WORKFLOWS §1.6, ПР‑POS‑11); чужой `org` → отказ «QR другой организации — не
      может быть использован», чужой филиал в `dd:k:` → «Корзина другого филиала» (оба — `qr_foreign_org`,
      BUSINESS_LOGIC ERR‑M08‑058):
      - `dd:r:<org>:<partition>:<sale_id>` — чек → возврат (§4.10);
      - `dd:c:<org_id>:<customer_id>` — электронная карта клиента → клиент в чеке (POS_WORKFLOWS W15);
      - `dd:o:<org_id>:<order_id>` — квитанция заказа → выдача заказа (POS_WORKFLOWS W24);
      - `dd:k:<org_id>:<branch_id>:<parked_cart_id>[:<состав>]` — корзина консультанта (SCR‑POS‑74, POS_WORKFLOWS W26)
        → открывается на кассе. `<состав>` — base64url компактного JSON
        `{"v":1,"n":"К-8","s":"<seller_id>","c":"<customer_id|null>","l":[["<variant_id>",<qty_e3>],…]}`: вариант и
        количество в тысячных, **не более 30 строк**; цен, скидок и акций в QR нет (касса считает их по своему прайсу),
        серийные и маркированные единицы не входят (IMEI и коды сканируются на кассе). С составом корзина открывается и
        без связи: касса создаёт у себя строку `parked_carts` с тем же `id`, `source = 'consultant'`, сразу
        `status = 'taken'`. Корзина больше 30 строк — QR без `<состав>`, открывается только после синхронизации
        (`parked_qr_too_large`, BUSINESS_LOGIC ERR‑M08‑057).
      - QR без префикса `dd:`, который по формату — **QR оплаты** (UzQR и др.; признаки формата — [УТОЧНИТЬ у
        провайдеров]) → «Это QR для оплаты, а не товар», позиция не добавляется [НОВОЕ, ПР‑ПДБ‑09]. GS1 Digital Link
        разобран раньше (п. 2).
   7. Внутренние коды (26–27; старые `200…` из `lib/features/products/product_logic.dart:15-17` сохраняются как
      дополнительные штрихкоды при миграции).
      - [ЧАСТИЧНО] (линия 1.x, ветка `integrate/1.1`; в `main` нет): внутренние EAN‑13 «201» + индекс устройства (буква
        кассы в облаке) + номер + контрольная цифра (a63414a, fff0649) — две кассы не выдают один код даже офлайн.
        Префикс 201 не совпадает с 26–27 этого пункта — признавать ли «201…» внутренними кодами после переноса,
        [УТОЧНИТЬ при сведении с DATABASE_SCHEMA §3.3.9].
   8. Не найдено → диалог поиска с введённым кодом.

**Контекст классификатора [НОВОЕ, ПР‑ПДБ‑09].** Классификатор получает контекст: касса, корзина консультанта или
документ (PICKER_SPEC §1.1, §7.2). В документах ветви продажи — карта клиента (п. 4), сертификат и промокод (п. 5),
QR чека, клиента, заказа и корзины (п. 6) — отключены: такой код — «Это не код товара». В приходе DataMatrix идёт в
`document_line_units` строки (код на каждую единицу). Чужая организация в `dd:` — по‑прежнему `qr_foreign_org`.
Порядок ветвей в кассе не меняется. Классификатор меняет только код, не схему: заморозку v8 он не затрагивает.

**Состояние кода.** [ЧАСТИЧНО] (линия 1.x, ветка `integrate/1.1`; в `main` нет): `lib/core/barcode/scan_code.dart`
`scanCodeCandidates` — UPC‑A ↔ EAN‑13, GTIN‑14 → EAN‑13/EAN‑8, GS1 AI 01 (с префиксами `]d2`/`]Q3`/`]C1` и FNC1/GS),
GS1 Digital Link `/01/<GTIN-14>`; `findByCode` (`lib/core/widgets/pickers.dart`) пробует эти варианты только после
промаха точного поиска по штрихкоду и артикулу; тест `test/core/barcode/scan_code_test.dart`. Распознавания QR оплаты,
QR `dd:`, проверки маркировки, весовых шаблонов и карт клиента там нет. В `main` (Э5, схема v8) — `lookupScan`
(`lib/modules/m08_pos/application/scan_lookup.dart`): точный штрихкод с `qty_factor` упаковки и весовые этикетки;
`scan_code.dart` в `main` нет. Предложение (ПР‑ПДБ‑09): перенести разбор GTIN из `scan_code.dart` в классификатор 2.x
вместе с его тестом.

### 8.7 Тестовые двойники и симуляторы

| Двойник | Назначение | Где |
|---|---|---|
| `FakeRawTransport` | собирает байты; декодер ESC/POS в текст + список команд (резка, ящик, QR) | `test/support/hardware/` |
| Виртуальный принтер TCP 9100 | слушатель сокета пишет `.bin` и PNG‑предпросмотр растра — ручная проверка без принтера | `tool/virtual_printer.dart` |
| Golden‑тесты байтов чека | одинаковый чек → одинаковые байты для ru/uz/ky/en, 58/80 мм | `test/core/hardware/` |
| `FakeScale` | сценарии: стабильный вес, «плавающий», перегрузка, нет ответа | там же |
| Последовательный порт‑петля | пара виртуальных COM (com0com на Windows) для драйверов весов и VFD [УТОЧНИТЬ] | ручной стенд |
| `FakeFiscalProvider` | задержки, отказы, «нет связи», частичные возможности (нет смешанной оплаты, нет X/Z) | `test/support/integrations/` |
| `FakeQrPaymentProvider`, `FakePaymentTerminal` | подтверждение, отказ, таймаут, повтор | там же |

Матрица совместимости оборудования (модель, прошивка, транспорт, ОС, результат, дата, кто проверил) ведётся в
`docs/HARDWARE_COMPAT.md`; без строки «проверено» устройство не заявляется как поддерживаемое (канон §16).

### 8.8 Адаптеры интеграций

```dart
abstract interface class FiscalProvider {
  FiscalCapabilities get caps;   // смешанная оплата, возврат по исходному чеку, X/Z, внесения/выплаты, офлайн, маркировка
  Future<FiscalResult> openShift(FiscalShift s);
  Future<FiscalResult> fiscalizeSale(FiscalReceipt r);
  Future<FiscalResult> fiscalizeReturn(FiscalReceipt r, {required String originalFiscalId});
  Future<FiscalResult> closeShift(FiscalShift s);            // Z
  Future<FiscalResult> xReport();
  Future<List<MarkingCheckResult>> checkMarking(List<String> codes);
  Future<FiscalStatus> status();
}
abstract interface class QrPaymentProvider {
  Future<QrInvoice> createInvoice(int amountMinor, String currency, String orderRef);
  Stream<QrPaymentStatus> watch(String invoiceId);
  Future<void> cancel(String invoiceId);
}
abstract interface class EInvoiceOperator {
  Future<EInvoiceResult> send(EInvoice doc);
  Future<List<IncomingEInvoice>> fetchIncoming(DateTime since);
}
abstract interface class RatesSource { Future<List<ExchangeRateQuote>> fetch(DateTime date); }
```

| Адаптер | Где работает | Очередь / идемпотентность | Без связи | Включение | Статус |
|---|---|---|---|---|---|
| Фискализация (`FiscalProvider`: UzKassa, EposKassa/E‑POS, Multikassa, Rahmat) | касса (часть провайдеров — через локальную программу на ПК кассы) | локальная `fiscal_queue`: ключ = (`doc_type`, `doc_id`, операция); `pending → sent → fiscalized \| failed \| rejected`; повтор 10 с → 10 мин; результат — `fiscal_receipts` (канон §8) | поведение зависит от провайдера [УТОЧНИТЬ]; настройка `branch_settings.fiscal_block_shift_close` запрещает закрытие смены **только** при чеках, отклонённых провайдером с постоянной ошибкой (`failed`), и при доступном провайдере (ERR‑M25‑005); чеки `pending`, временные ошибки и отсутствие связи закрытие не блокируют — Z DreamPOS выполняется, `shifts.fiscal_z_status = 'pending'`, предупреждение (BUSINESS_LOGIC M25.8 п. 9, DATABASE_SCHEMA §5.1.12, POS_WORKFLOWS W34; офлайн‑матрица канона §4) | флаг `integration.fiscal.<provider>` + модуль тарифа + **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** (D‑014) | [НОВОЕ], блокер релиза УЗ |
| Проверка маркировки | касса → провайдер/ОФД → Asl Belgisi | синхронно до выдачи чека, таймаут 10 с | **блокировка** маркированных позиций (канон §21) | вместе с фискализацией | [НОВОЕ] |
| QR‑оплата (Payme, Click, Uzum, UzQR) | касса; статус — опрос провайдера (или вебхук в функцию) | `qr_invoices`: ключ = `sale_id + attempt`; оплата записывается только после подтверждения провайдера | способ недоступен (канон §4) | флаг + **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** | [НОВОЕ] |
| Карточный терминал (ECR банка) | касса | ключ = `sale_id + payment_no`; ручной ввод RRN/кода авторизации — запасной путь | работает (терминал сам на связи с банком) | после спецификации банка по договору — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** | [ЕСТЬ] ручное подтверждение (D‑014); [НОВОЕ] интеграция |
| ЭСФ (Didox, Faktura.uz) | бэк‑офис (ЭЦП на ПК) или функция [УТОЧНИТЬ API и ЭЦП] | `einvoice_queue`: ключ = `doc_id` | очередь до появления связи | модуль ЭСФ + **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** | [НОВОЕ] |
| Курсы валют | функция `fetchExchangeRates` (Blaze) или клиент | ключ = (`source`, `date`) | последний курс с датой; ручной ввод | флаг | [НОВОЕ] |
| Telegram, SMS, e‑mail, push | функция `dispatchOutbound` | `orgs/{org}/outbound/{id}`, ключ = id сообщения | ставятся в очередь (канон §4) | Telegram/e‑mail — модуль тарифа; SMS — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** | [НОВОЕ] |
| Экспорт в 1С, импорт Excel/МойСклад | бэк‑офис | `import_jobs` (DATABASE_SCHEMA §5) | работает (файлы) | модуль | [ЧАСТИЧНО]: импорт/экспорт CSV товаров (`lib/features/products/import_export.dart`) |

### 8.9 Флаги функций и D‑014

Интеграция включена на кассе, только если выполнены **все** условия: (1) есть D‑запись с решением владельца о
подключении интеграции (D‑014); (2) платформенный флаг `integration.<name>` включён (глобальный аварийный выключатель,
Console); (3) у организации есть модуль по тарифу; (4) арендатор заполнил настройки подключения; (5) для устройств
кассы — профиль оборудования/провайдера на этой кассе. По умолчанию всё выключено. Учётные данные провайдеров кассы
(токены API, пароли кассира провайдера) хранятся в ОС‑хранилище устройства, платформенные (вебхуки оплат) — в Secret
Manager; в синхронизируемые настройки они не попадают.

---

## 9. Безопасность

### 9.1 Зоны доверия

```mermaid
flowchart LR
  subgraph Z1["Зона устройства арендатора"]
    U1["Кассир, PIN"]
    U2["Владелец, облачная учётная запись"]
    L1[("SQLite организации")]
    L2[("ОС-хранилище секретов")]
  end
  subgraph Z2["Зона облака арендатора"]
    C1[("orgs/org: разделы, члены, устройства")]
  end
  subgraph Z3["Зона платформы"]
    C2[("billing_*, entitlement, лицензии устройств, платформа")]
    FN["Cloud Functions, Admin SDK"]
  end
  subgraph Z4["Персонал DREAM DEV"]
    S1["Console, TOTP"]
  end
  U1 --> L1
  U2 --> L1
  L1 -->|правила - членство, раздел, устройство| C1
  C2 -->|только чтение| L1
  S1 -->|режим B: только функции| FN
  S1 -.->|режим S: пакет запись + platform_audit| C2
  FN --> C1
  FN --> C2
```

### 9.2 Модель угроз

| # | Угроза | Сценарий | Сейчас | Меры (цель) | Остаточный риск |
|---|---|---|---|---|---|
| T1 | Потеря / кража кассы (ПК, планшет) | копирование файла SQLite: клиенты, долги, PIN‑хэши; `refresh_token` открытым текстом даёт доступ к облаку под учётной записью владельца (все кассы под ней, `docs/SYNC_SETUP.md:177-179`) | высокий риск | учётная запись устройства с доступом только к своему филиалу и профилю (ПР‑114); токены в ОС‑хранилище (ПР‑124); отзыв устройства из бэк‑офиса (правила отказывают сразу); PIN с «перцем», который в облаке есть только шифротекстом на ключ устройства (ПР‑116), верификаторы — только своего филиала; зарплатные данные на кассах не хранятся (раздел `org_restricted`, P‑8); шифрование БД — после спайка SQLCipher (§9.3); рекомендация BitLocker / шифрования Android в инструкции по установке | данные на незашифрованном диске читаемы до внедрения шифрования БД; до отзыва токен устройства позволяет писать от имени локальных пользователей его филиала (см. T3) |
| T2 | Потеря телефона владельца | активная облачная сессия владельца | высокий | локальная блокировка приложения (PIN/биометрия средствами ОС — биометрия не покидает устройство), удалённый выход из всех сессий (функция, отзыв refresh‑токенов), повторный вход раз в 30 дней для режима `/m` | до отзыва сессии — чтение данных |
| T3 | Злонамеренный кассир | ручные скидки сверх лимита, аннулирования, возврат наличными по безналичной/долговой оплате (канон §22.2), открытие ящика без продажи, чужой PIN, перевод часов | частично (UI‑проверки) | проверка прав и лимитов в прикладном слое; сверка способа возврата с оплатой; наличный возврат ≤ наличных в кассе; поблокировка PIN по пользователю (канон §22.4); аудит + алерты владельцу (канон §14); аналитика аномалий по кассиру (канон §15); «слепое» закрытие смены; детектор перевода часов (§7.5); обнаружение при применении (`unauthorized_change`, §5.2) | сговор кассира и менеджера; кассир, изменивший приложение или извлёкший токен устройства, может отправить нечувствительные документы (продажи, возвраты, внесения, смену PIN рядового сотрудника — `staff_pin_credentials`) **от имени любого локального пользователя своего филиала** — PIN проверяется только на устройстве; видно в аудите и уровне 2, если у указанного автора нет права; решение удалённого согласования подделать нельзя (`approval_decisions` — чувствительная сущность, §5.2 принцип 5b) |
| T4 | Злонамеренный участник облака | запись поддельных строк через REST своим токеном (`users` с ролью владельца, цены, настройки), запись от имени чужого устройства (R5 риск 1) | высокий (правила проверяют только членство) | в разделы пишут только учётные записи устройств, `device_id` связан с учётной записью; разрешённые сущности по профилю; чувствительные сущности (`users`, роли, цены, настройки, счета, закрытие периода, верификаторы PIN привилегированных) — только от `backoffice` с привязанным человеком, `author_user_id == bound_user_id` и `author_cloud_uid == bound_uid` (§5.2); решения удалённых согласований — только строкой `approval_decisions` с привязанным подтверждающим (§5.2 принцип 5b); «учётная» часть не создаёт строк (§4.1); обнаружение при применении без блокировки (D‑025); асинхронный валидатор (Blaze); журнал аудита | человек с законным правом на сущность может её исказить — обнаруживается аудитом; устройство может действовать от имени любого локального пользователя своего филиала для нечувствительных сущностей (T3) |
| T5 | Арендатор читает данные другого | подбор `orgId`, запросы группы коллекций, ошибка в правилах | правила по членству [ЕСТЬ] | `list` запрещён, группы коллекций запрещены; тесты правил в эмуляторе с межарендаторскими случаями (§11.2); функции не принимают `orgId` клиента на веру | ошибка в новом правиле — ловится тестами |
| T6 | Подмена локальной БД | правка остатков, чеков, удаление аудита прямо в файле | нет защиты | журналы уходят в облако и есть на других устройствах — расхождение видно (`verifyAll`, сравнение с облачными агрегатами); цепочка хэшей аудита (ПР‑126); триггеры, запрещающие UPDATE/DELETE аудита; шифрование БД усложняет | локальный администратор ПК может изменить неотправленные данные |
| T7 | Подмена лицензии, перевод часов | правка кэша лицензии, перевод даты назад | не применимо (лицензий нет) | JWS Ed25519, короткий срок, метка часов, доверенное время сервера (§7) | модифицированный исполняемый файл (защиты от взлома бинарника нет — принимается) |
| T8 | Кража пароля владельца | фишинг, повторное использование пароля | только пароль | TOTP (Identity Platform, **[РЕШЕНИЕ ВЛАДЕЛЬЦА]**); уведомление о входе с нового устройства (Telegram/e‑mail); политика паролей; отзыв сессий | до подключения 2FA — высокий |
| T9 | Злоупотребление персоналом платформы | чтение данных арендаторов, «бесплатные» продления, удаление | нет Console | нет прямого доступа к данным арендатора; сеансы поддержки по согласию владельца, ограниченные по времени, только чтение, журнал каждого обращения (§6.4); роли с разделением обязанностей; TOTP; правило двух человек для удаления и возвратов денег; `platform_audit` пишут только функции, а в режиме S (без функций, SUBSCRIPTION_LOGIC §9.1) — Console только в той же пакетной записи, что и изменяемый документ (`existsAfter`, `actor_uid == auth.uid`); удаление запрещено | сговор двух сотрудников; доступ владельца проекта GCP (вне приложения) — ограничить IAM и включить Cloud Audit Logs [УТОЧНИТЬ стоимость] |
| T10 | Атака на стоимость (Blaze) | скрипт с действующим токеном генерирует миллионы чтений/записей | не применимо | бюджеты и оповещения GCP; `aggregateUsage` по арендаторам; аварийный выключатель организации в правилах; ограничения размера и формата конверта [ЕСТЬ]; App Check для Android/Web (для Windows провайдера нет [УТОЧНИТЬ]) | счёт за часы до реакции |
| T11 | Спам‑регистрации | публичный Web API key позволяет создавать учётные записи (D‑026) | учётная запись без членства данных не видит | регистрация организации через функцию с ограничением частоты; отключение самостоятельной регистрации (Identity Platform); анонимные учётные записи без кода привязки ничего не видят; подбор кода привязки — лимит попыток по вызывающему, пространство кодов одной организации, глобальный детектор, а погашенный код даёт лишь участника `pending` до подтверждения оператором (§5.2, шаги 1–3a) | — |
| T12 | Перехват трафика | MITM в сети магазина | только HTTPS [ЕСТЬ], проверка конечных точек до отправки пароля (`firebase_transport.dart:87-122`) | без изменений; закрепление сертификатов не вводится (Google меняет сертификаты) | — |
| T13 | Подмена обновления | поддельный установщик | обновлений нет | подписанный установщик (Authenticode), проверка подписи и SHA‑256 апдейтером, манифест по HTTPS (§11.5) | компрометация ключа подписи |
| T14 | Утечка резервной копии | файл бэкапа в `Documents\DreamPOS\backups` не зашифрован (персональные данные) | секреты вычищаются [ЕСТЬ], данные открыты | шифрование бэкапов (ПР‑125) | забытый пароль бэкапа = невосстановимость |
| T15 | Утечка секретов интеграций | токены фискального провайдера, бота | не применимо | ОС‑хранилище / Secret Manager, никогда в синхронизируемых настройках (§8.9) | — |
| T16 | Цепочка поставок | вредоносный пакет pub | `pubspec.lock` [ЕСТЬ] | ревью новых зависимостей, фиксированные версии, ежемесячный `dart pub outdated`, минимум нативных плагинов | — |

### 9.3 Меры

| Мера | Решение | Статус |
|---|---|---|
| Проверка прав в сервисах | `PermissionGuard.require` **внутри транзакции** проведения для каждой команды (`check` — только предварительно, для UI; USER_ROLES_AND_PERMISSIONS §11.2, §2.3 здесь); повторная проверка гранта и подтверждающего менеджера с погашением гранта в той же транзакции (канон §22.1); тест‑линтер `test/arch/services_require_guard_test.dart` | [НОВОЕ] |
| PIN | PBKDF2‑HMAC‑SHA256 + `org_pin_key`, калибровка ≤ 150 мс; поблокировка по пользователю (5 ошибок → 5 мин, рост интервала), общий троттлинг устройства [ЕСТЬ] сохраняется; PIN ≥ 6 цифр рекомендуется для владельца/админа (проверка формата `^\d{4,8}$` и простых PIN — [ЕСТЬ], `pin.dart:40-46`) | [ЧАСТИЧНО] |
| Секреты | `flutter_secure_storage` (11.2.0, R7 §2.7; на Windows — DPAPI [УТОЧНИТЬ]) для токенов, ключей бэкапа/БД, `org_pin_key`, метки часов | [НОВОЕ] ПР‑124 |
| Шифрование локальной БД | спайк SQLCipher (критерии ниже); до решения — рекомендация шифрования диска ОС | [НОВОЕ] |
| Шифрование бэкапов | формат `DDBK1`: заголовок (org_id, версии, параметры KDF, соль) + AES‑256‑GCM по блокам 1 МиБ; ключ данных случайный, обёрнут ключом из пароля бэкапа владельца (PBKDF2‑HMAC‑SHA256 ≥ 600 000 итераций [УТОЧНИТЬ по актуальной рекомендации OWASP]); хранение ключа восстановления у DREAM DEV — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** (даёт платформе возможность читать бэкапы) | [НОВОЕ] ПР‑125 |
| Аудит | `audit_log` синхронизируется (раздел действия), только добавление: локальные триггеры `RAISE(ABORT)` на UPDATE/DELETE, в облаке — только `op = 'upsert'` с частью `u` (эскиз правил §5.2), при применении повтор того же `id` с другим содержимым или `delete` не применяется; цепочка хэшей по (`device_id`, раздел) — `chain_seq`, `prev_hash`, `hash` = SHA‑256(`prev_hash` ‖ канонический JSON строки без `hash`) (имена DATABASE_SCHEMA §5.10.1; прежнее `row_hash` не используется); проверка цепочек на устройстве владельца → конфликт `audit_tamper`; детали — структурированный JSON с кодом действия, не русский текст (R2 §13.A.20) | [ЧАСТИЧНО] (локальный журнал есть) ПР‑126 |
| 2FA | TOTP для владельца/админа (опция арендатора, включаемая политикой организации) и обязательно для персонала платформы | [НОВОЕ], Identity Platform — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** |
| Минимальные привилегии | учётные записи у каждой установки с областью филиалов и профилем `pos`/`backoffice`; люди не пишут в разделы; чувствительные сущности — только с привязанным человеком; классы доступа участников; роли платформы; сервисные аккаунты функций с ролями IAM только на нужные ресурсы; ключи сервисных аккаунтов не выдаются людям | [НОВОЕ] |
| Тесты правил | эмулятор Firestore в CI (`@firebase/rules-unit-testing`), матрица §5.2 + межарендаторские и «чужое устройство» случаи (сейчас правила только компилировались, R5 §3.3) | [НОВОЕ] |
| Журналирование | никогда не писать в журналы PIN, пароли, токены, ключи, номера карт (OWASP, R7 §3.7); подробности ошибок синхронизации уже без секретов [ЕСТЬ] | [ЧАСТИЧНО] |

**Критерии спайка SQLCipher:**

| Критерий | Вопрос | Статус |
|---|---|---|
| Платформы | поддержка Windows и Android сборкой SQLCipher для drift (`sqlcipher_flutter_libs` или опции сборки `sqlite3`) | [УТОЧНИТЬ] |
| Совместимость | работа с закреплённой `sqlite3: 2.9.4` и build hooks (из‑за них `build_runner` работает только с `--force-jit`, `PROJECT_STATUS.md`) | [УТОЧНИТЬ] |
| FTS5 | наличие FTS5 в сборке SQLCipher (нужно для §10.5) | [УТОЧНИТЬ] |
| Производительность | замедление сканирования, проведения чека, отчётов на эталонной кассе (ожидание 5–15 % [ОЦЕНКА]) | замер |
| Ключ | генерация случайного ключа, хранение в ОС‑хранилище; переустановка ОС теряет ключ → восстановление только из облака/бэкапа | дизайн |
| Бэкап | `VACUUM INTO` для зашифрованной БД и формат `DDBK1` (не хранить ключ БД в бэкапе) | дизайн |
| Поддержка | файл больше не открывается обычными инструментами — нужен режим диагностики с ключом | дизайн |
| Покрытие угроз | защищает украденный выключенный диск; не защищает от администратора работающего ПК | вывод |

---

## 10. Наблюдаемость, производительность, пределы масштабирования

### 10.1 Сбои приложения (crash reporting)

Сейчас сбор сбоев отсутствует (R7 §3.5). Firebase Crashlytics не поддерживает Windows [УТОЧНИТЬ], а DreamPOS не
использует FlutterFire (D‑026).

| Вариант | Плюсы | Минусы |
|---|---|---|
| Собственный конвейер (этап 1, ПР‑127) | `FlutterError.onError` + `PlatformDispatcher.instance.onError` + `runZonedGuarded` → локальный журнал + сводка сбоя (версия, ОС, стек, экран, без персональных данных) в `orgs/{org}/telemetry/{deviceId_date}` | без группировки и символизации — анализ вручную |
| Внешний сервис (Sentry EU или аналог) | группировка, релизы, символизация | третья сторона обрабатывает данные — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]**, проверка резидентности (§5.6) |

### 10.2 Журналы клиента

JSON Lines, ротация 5 файлов × 5 МБ в `orgs\<org_id>\logs\` — журналы **каждой организации отдельно** (на устройстве
может быть несколько организаций, F‑5); общий `logs\` устройства — только `boot`, обновление и выбор организации, без
данных арендатора и без `org_id` других организаций (§3.1). Уровни `debug | info | warn | error`; категории `boot`,
`sync`, `posting`, `hardware`, `fiscal`, `license`, `auth`, `ui`; корреляция по `command_id`. Запрещено писать PIN,
пароли, токены, ключи, номера карт, полные телефоны клиентов (маска). Кнопка «Отправить диагностику» (Настройки →
Поддержка) собирает пакет **только активной организации**: её журналы, общий журнал устройства (без данных
арендаторов), версии (приложение, схема, протокол), состояние синхронизации (курсоры, размер outbox, последние ошибки),
профили оборудования без секретов, последние 200 строк аудита без деталей с персональными данными (R7 §3.6) — в Storage
`diagnostics/{org}/{ticket}` (§5.2 «Cloud Storage»). **Один путь доступа** (согласован с USER_ROLES_AND_PERMISSIONS
P13 и §9.5 п. 6): пакет отправляет владелец (или участник с правом обращений) вложением к обращению `tickets/{ticket}`
(`diagnostics_path`); поддержка читает его **в рамках обращения** через функцию с записью в `platform_audit`; сеанс
поддержки для этого не требуется.

### 10.3 Метрики здоровья устройства

Устройство обновляет `orgs/{org}/devices/{deviceId}.health` каждые 15 минут работы (≈ 48 записей/сутки при 12 ч):

| Метрика | Источник |
|---|---|
| `app_version`, `schema_version`, `sync_proto`, ОС | сборка, БД |
| `outbox_pending`, `oldest_pending_age_s`, `pending_by_partition` {раздел: число неотправленных} (для снятия филиала, §4.8) | `sync_outbox` (`partition_id`) |
| `lag_by_partition` = `next_seq − cursor` | `partitions/{p}`, `sync_cursors` |
| `last_push_ok_at`, `last_pull_ok_at`, счётчики ошибок по `SyncErrorKind` за сутки (24 вида, `transport.dart:163-243`) | движок синхронизации |
| `conflicts_open_by_kind` | `sync_conflicts` |
| `clock_skew_ms` | §4.6 |
| `db_size_mb`, `free_disk_mb` | файловая система |
| `license_state`, `license_exp` | §7 |
| `shift_open_since`, `last_z_at` | смены |
| `printer_status`, `fiscal_pending`, `fiscal_failed` | HAL, фискальная очередь |

### 10.4 Мониторинг в Console

| Сигнал | Порог (предложение) | Уровень |
|---|---|---|
| устройство активного плана без связи | > 24 ч | предупреждение |
| неотправленные изменения при наличии связи | `oldest_pending_age_s` > 1 ч | критично |
| отставание раздела | > 5 000 изменений или > 2 ч | предупреждение |
| расхождение часов | > 2 мин | предупреждение |
| ошибки `PERMISSION_DENIED` | > 10 за час на устройство | критично (правила или атака) |
| `RESOURCE_EXHAUSTED` | любое | критично (квоты) |
| `ABORTED` на счётчике раздела | > 5 % транзакций отправки | предупреждение (горячий документ, §4.11) |
| нефискализированные чеки | > 0 дольше 1 ч | критично (для УЗ) |
| открытые конфликты с деньгами/остатком | > 0 дольше 3 дней | предупреждение |
| стоимость арендатора | > ожидаемой по тарифу в 2 раза | предупреждение |
| сбои приложения | рост доли сеансов со сбоем после выпуска | критично → остановка выкатки |

Четыре «золотых сигнала» (задержка, трафик, ошибки, насыщение — R7 §3.5) отображаются по проекту и по арендатору.
Оценка здоровья организации (0–100 с причинами) — SUBSCRIPTION_LOGIC.md / Console.

### 10.5 Бюджеты производительности

Эталонная касса (минимальные поддерживаемые характеристики ПК и Android‑устройства) — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]**; бюджеты
меряются на ней, p95, на базе 50 000 SKU / 1 млн строк чеков.

| Операция | Бюджет | Как достигается | Как меряется |
|---|---|---|---|
| Скан → строка в чеке | **< 100 мс** | поиск по уникальному индексу `barcodes(code)` (< 5 мс), инкрементальный пересчёт цен, перестроение только списка чека | трассировка от события клавиатуры до кадра |
| Поиск по 50 000 SKU | **< 150 мс** | FTS5: виртуальная таблица `catalog_fts` (название, SKU, бренд, штрихкоды, характеристики), токенизатор `unicode61 remove_diacritics 2`, префиксные запросы, поддержка триггерами (D‑017 предусматривал FTS5 при > 50 тыс.); обработка ʻ (U+02BB) через `tokenchars` [УТОЧНИТЬ]; наличие FTS5 в сборке `sqlite3_flutter_libs` [УТОЧНИТЬ] | бенчмарк запросов из 1–3 символов и полных слов |
| Клик по группе дерева подбора → таблица отфильтрована (SCR‑SYS‑48, PICKER_SPEC §5.1) | **< 150 мс** (предложение, PICKER_SPEC §5.3) | `ix_products_category` + локальный кэш поддеревьев `category_closure` (ПР‑ПДБ‑07, класс C): фильтр поддерева и числа товаров у узлов без обхода дерева на клик; кэш пересчитывается после изменения каталога и синхронизации. `category_closure` в заморозку v8 не входит (E5_SCHEMA_FREEZE, вводная часть) — аддитивная миграция v9+, поезд 2.x (DEVELOPMENT_ROADMAP §4.1); до неё — дерево в памяти из `categories.parent_id`, как `PosCategoryTree` линии 1.x | бенчмарк: дерево 5 уровней, клик по узлу с самым большим поддеревом |
| Сборка строк таблицы подбора (SCR‑SYS‑48, POS_WORKFLOWS W42): страница 50 строк — активная цена и следующая ступень, цены видимых прайсов (по умолчанию «Розница» и «Опт», ПР‑ПДБ‑10), остаток склада продаж, Σ складов филиала, Σ снимков других филиалов, «в чеке» | **≤ 100 мс на страницу** (≈ 2 мс на строку; предложение); первая страница подбора целиком — запрос, сборка и кадр — **< 300 мс** (PICKER_SPEC §5.3) | выборки по ключу одним запросом на источник для всей страницы (`variant_id IN (…)`), а не запрос на ячейку: `price_list_current` (PK `price_list_id, variant_id, unit_key, min_qty`), `stock_balances` (PK `warehouse_id, variant_id, batch_key`), `stock_balance_snapshots`; «в чеке» — из корзины в памяти; строки собираются только для видимого окна (виртуализация, подгрузка по 50 — POS_WORKFLOWS W04 п. 7); набор цифр в поле «Кол‑во» строку не пересобирает | бенчмарк страницы на 50 000 SKU с 4 складами филиала и снимками 2 филиалов; трассировка кадра при прокрутке |
| Проведение чека (30 строк) | < 150 мс | одна транзакция, без ввода‑вывода (T‑2, T‑3) | бенчмарк сервиса |
| Холодный старт до экрана PIN | Windows < 3 с, Android < 4 с | ленивые провайдеры, миграция только при смене версии, без сети на старте | секундомер в CI на эталоне |
| PIN → касса готова | < 1 с | проверка PIN ≤ 150 мс (ПР‑116), прогретые запросы | — |
| Печать чека после оплаты | ESC/POS текст < 1,5 с до начала печати; растр < 3 с | печать вне транзакции, предварительная растеризация шапки | стенд с виртуальным принтером |
| X/Z‑отчёт смены с 1 000 чеков | < 1 с | индексы по смене | бенчмарк |
| Первая страница списка бэк‑офиса | < 300 мс | постраничная загрузка (RP‑5), индексы | — |
| Отчёт за месяц (100 тыс. строк) | < 3 с | фоновый изолят (T‑5) | — |
| Изменение видно на другой кассе филиала | < 60 с онлайн | опрос 30 с при активности (O‑1) | живой тест |
| Начальная загрузка кассы по снимку (50 000 SKU, 10 Мбит/с) | < 10 мин | вариант B §4.9 | живой тест |
| Применение страницы синхронизации | не блокирует кассу > 200 мс | адаптивный размер страницы (T‑6) | трассировка |
| Память кассы Windows | < 600 МБ [ОЦЕНКА] | виртуализация списков, без загрузки каталога в память | профилировщик |

Бюджеты подбора (две строки выше «Проведения чека») — предложения PICKER_SPEC §5.3, порогами CI (ПР‑128) станут после
решения о приоритете подбора (РВ‑44). На телефонах (Android и iOS) они меряются на эталонном телефоне, который тоже не
выбран (§13.2 п. 6, п. 17); наличие FTS5 в сборке iOS — [УТОЧНИТЬ] (§13.4 п. 19), без FTS5 — `LIKE` (D‑017,
E5_SCHEMA_FREEZE Р‑12).

### 10.6 Пределы масштабирования

| Предел | Значение | Источник / статус |
|---|---|---|
| Размер документа Firestore | 1 МиБ — ограничивает payload строки и снимки остатков (части по 5 000 вариантов) | лимит Firestore [УТОЧНИТЬ актуальность] |
| Записей в одном commit | 500; транспорт использует 400 и 398 изменений на часть (`firebase_transport.dart:73, 868`) | [ЕСТЬ] |
| Устойчивая запись в один документ | ~1/с (счётчик раздела) → касс на раздел филиала — десятки; раздел `org` — до ~40 активных касс без мер §4.11 | [УТОЧНИТЬ лимит], [ОЦЕНКА] |
| `get()/exists()` в правилах | 10 на одиночный запрос, 20 на пакет/транзакцию | R5 §2.5, [УТОЧНИТЬ] |
| Квоты Spark | 50 000 чтений / 20 000 записей / 1 ГиБ на проект | R5 §1.19 |
| SKU в организации | 100 000 с FTS5 — целевой; больше — после нагрузочного теста | [ОЦЕНКА] |
| Чеков в сутки на филиал | тысячи (ограничение — счётчик раздела и трафик, не SQLite) | [ОЦЕНКА] |
| Размер БД кассы | рост ≈ 3–5 МБ на 1 000 чеков (строки, оплаты, движения, индексы) — без горизонта хранения (вариант D §4.9) за 3 года при 300 чеках/сутки ≈ 1–1,6 ГБ | [ОЦЕНКА]; DATABASE_SCHEMA §7 |
| Филиалов в организации | 50 в режиме полной подписки ПК владельца; больше — горизонт хранения и режим `summary` | [ОЦЕНКА] |
| Организаций на платформе | ограничено стоимостью и операциями Console (модели чтения), не архитектурой Firestore | — |

---

## 11. Тестирование, окружения, CI, выпуск и обновление

### 11.1 Что есть [ЕСТЬ]

88 файлов `*_test.dart`; официально **682 теста + 15 скриншот‑тестов** (`PROJECT_STATUS.md`, «Метрики»).

| Область | Файлов | Техники |
|---|---|---|
| Синхронизация `test/core/sync/` | 16 + `sync_harness.dart` | многоустройственный стенд с полным сравнением таблиц (`dump`/`dumpDiff`); `FakeSyncServer` с внедрением сбоев (`test/support/fake_sync_server.dart`); `FirebaseTransport` против `MockClient` и Dart‑эмулятора Firestore REST и правил (`firebase_transport_test.dart`); случайные сценарии с зерном (`sync_random_test`: 3 устройства, 300 операций) и фаззинг со сбоями (`sync_fuzz_regression_test`: 4 кассы); миграции v4→v7 на реальном файле v4 (`migration_v5_test`) |
| Домен `test/domain/` | 6 | сервисы на БД в памяти (`test/helpers.dart` `memoryDb()`), регрессия планов запросов агрегатов |
| Модули `test/features/*` | ~60 | логика, репозитории, экраны, UX‑тесты модулей |
| Локализация | 2 | забытые строки, снимок ru (`l10n_check_test.dart`, `l10n_ru_snapshot_test.dart`) |
| Скриншоты D‑019 | `test/ux/harness.dart` | рендер экранов демо‑магазина в 1440 / 1024 / 390 px, `SCREENSHOTS=1` |
| Живой тест | `test/live/firebase_live_test.dart` | реальный Firebase, пропускается без переменных окружения; анонимный режим (`DREAMPOS_FB_ANON=1`) |

Пробелы (R5 §3.3): правила Firestore ни разу не исполнялись (только `firebase deploy --dry-run` и ручное зеркало в Dart);
живой Firebase не запускался; CI нет (нет `.github/`); нет тестов объёма и производительности, расхождения часов,
злонамеренного участника, устройств (`integration_test`), оборудования.

### 11.2 Целевая стратегия

| Слой | Что проверяет | Инструменты | Когда |
|---|---|---|---|
| Модульные доменные | постеры документов, цены, правила | `flutter_test`, БД в памяти | каждый PR |
| **Свойства движка проведения** | инварианты I‑1…I‑11 (ниже) на случайных последовательностях документов (продажи, возвраты, аннулирования, обмены, приходы, перемещения, списания, инвентаризации, оплаты, сторно, закрытие периода) | генератор с зерном по образцу `sync_random_test` (без новых зависимостей); зерно падения печатается и добавляется в регрессию | каждый PR (500 сценариев), ночью (50 000) |
| Сходимость разделов | устройства с разными подписками; одинаковые подписки → одинаковые данные разделов; у кассы нет строк чужих разделов; кэши = Σ журналов; парковка между разделами; **снимок + хвост = полное воспроизведение** (включая липкие статусы, удаления и версии частей, §4.9); межфилиальный возврат и повторный возврат того же чека в третьем филиале → `over_return` (P‑7); обнаружение `unauthorized_change` не зависит от порядка прихода разделов; **«учётная» вставка** `user_pin_credentials` для отсутствующей строки не создаёт строку, через 24 ч — `unauthorized_change` (движок и снимок `dd_sync_core` одинаково, §4.1); **O‑3:** две кассы отправляют вперемешку → обе получают все изменения друг друга (§4.11); решение согласования без строки `approval_decisions` игнорируется и даёт `unauthorized_approval` (§5.2 5b); имена видов в тестах — только из реестра DATABASE_SCHEMA §5.10.7 (тест сверяет перечисление с реестром); документ с частями в `org` и в разделе филиала уходит одной транзакцией, обрыв отправки не оставляет половинок (§4.5); снятие филиала со сливом не теряет неотправленное (§4.8); восстановленная копия не проводит документы до повторной привязки и выгружает очередь под новым `device_id` (§5.2); сторно межфилиального перевода с устройства одного филиала → `reverse_blocked`, с устройства «все филиалы» → Σ денег как до перевода (§3.3); переход v7 → v8 с кассой, отправившей изменения после забора лидером, — изменения доходят до разделов (заморозка первой, §4.12) | расширение `sync_harness.dart` и `FakeSyncServer` (разделы, курсоры, компакция, снимки) | каждый PR |
| Злонамеренный участник и часы | поддельные `users`/цены от устройства без привязанного человека → отказ правил; документ от автора без права → применён и конфликт `unauthorized_change` на всех устройствах одинаково; **сущности доступа** (USER_ROLES_AND_PERMISSIONS §11.4): управляющий с `staff.roles.assign` и изменённым приложением назначил себе роль «Владелец» на все филиалы → на каждой кассе `unauthorized_change` (`kind = access`, INV‑03/INV‑04), назначение не учитывается в эффективных правах одинаково на всех устройствах; новый верификатор PIN владельца, записанный не владельцем, игнорируется; документ сотрудника, отключённого раньше `created_at`, → `unauthorized_change`; запись от чужого `device_id` и учётной записью человека → отказ правил; `audit_log` с `op = 'delete'` или частью `s` → отказ правил, повтор `id` с другим содержимым → `audit_tamper`; касса с часами +1 сутки / −1 сутки → версии ограничены (§4.6) | стенд + эмулятор правил | каждый PR |
| **Миграции схемы** | v7 → v8 на реальных файлах v7 (демо, подключённая к облаку, с сертификатами, с отложенными чеками в `SharedPreferences`); прерывание миграции; повторный запуск | фикстуры файлов + дампы схемы drift (`drift_dev`: дамп схемы, `SchemaVerifier`) | каждый PR |
| **Правила Firestore и Storage** | матрица §5.2, межарендаторские случаи, запись в разделы учётной записью человека (отказ), профили `pos`/`backoffice`, чувствительные сущности с привязанным человеком и без (в т.ч. `author_cloud_uid`), `approval_decisions` с телефона владельца (принято) и с кассы без привязанного (отказ), «учётные» изменения PIN (для чувствительной сущности правила пропускают, но строку на устройствах это не создаёт), `staff_pin_credentials` с кассы (принято), `org_restricted`: касса и устройство `all_branches` без `payroll_access` не читают и не пишут, `pairing_codes` (get без list, повторное погашение), участник `pending` после кода не читает `changes`, подтверждение `pending → active` — только создатель кода или право привязки, пробная подписка и `entitlement` в режиме S (только пробные значения, только один раз), Console режима S без строки `platform_audit` в пакете (отказ), `receipt_lookup` (один ключ `returns` за запись, `voided` только `false → true`), `devices.last_push_seq` только растёт, версия из будущего, `proto`, `orgs.status = 'blocked'`; раздел филиала в состоянии слива — create принят, read отклонён, после `drain_until` — отказ (§4.8); `audit_log` — только `upsert` с частью `u`; транзакция отправки через несколько разделов (счётчик каждого раздела); заморозка `stores/{id}.migratedTo` только при `nextSeq == pull_cursor` и отказ записи v7 после неё (§4.12); `storage.rules` — тесты §5.2 «Cloud Storage» | Firebase Emulator Suite + `@firebase/rules-unit-testing` (TypeScript, `firebase/rules-tests/`); общие JSON‑кейсы со зеркалом правил в Dart — расхождение зеркала и правил ловится | каждый PR, затрагивающий правила или транспорт |
| Cloud Functions | каждая функция в эмуляторе; идемпотентность (двойной вызов); `redeemPairingCode`: N неверных кодов с разных анонимных uid/IP → отказ по ключам вызывающего и срабатывание глобального детектора; `supportRead` пишет и `platform_audit`, и `audit_log` арендатора | эмулятор, Jest/Vitest [выбор при реализации] | каждый PR в `functions/` |
| Контракт лицензии | тестовые векторы `packages/dd_contracts/test_vectors/license/*.json`: валидный, истёкший, в льготе, чужой `kid`, чужой `aud`, подменённое тело | подписывает TypeScript, проверяет Dart | каждый PR |
| Golden / скриншоты (D‑019) | компоненты дизайн‑системы (`lib/core/design` → `dd_ui`): сравнение с эталоном (`matchesGoldenFile`) в 2 темах × применимых плотностях (`desktop`/`touch`/`pos`, UI_UX_DESIGN_SYSTEM §12.6) × 4 языках; экраны режимов `/pos`, `/app`, `/m` и Console — PNG для визуального ревью (как сейчас) | `test/ux/harness.dart`, встроенные шрифты (D‑016) делают рендер одинаковым | PR (golden), релиз (скриншоты) |
| Оборудование | байты ESC/POS (golden), выбор режима печати по содержимому (ru‑чек с ʻ/Ң → растр, §8.3), драйверы весов на сценариях, фискальная очередь со сбоями | симуляторы §8.7 | каждый PR |
| Производительность | бюджеты §10.5 как пороги; падение при регрессии > 20 % | бенчмарки на базе 50 000 SKU / 1 млн строк | ночью на эталонном Windows (самостоятельный раннер) |
| Сквозные на устройствах | мастер → продажа → возврат → Z на Windows и Android‑эмуляторе | `integration_test` | ночью, перед релизом |
| Живые смоук‑тесты | реальный тестовый проект: две «кассы», продажа, синхронизация, привязка устройства, лицензия | `test/live/` [ЕСТЬ] + анонимный режим; удаление тестовых организаций старше 7 дней — функцией | ночью |
| Нагрузочный | N синтетических касс на один раздел `org`: доля `ABORTED`, задержка | скрипт на тестовом проекте | перед запуском тарифа «Корпоративный» |
| Локализация | забытые строки [ЕСТЬ] + новые модули | `tool/l10n_check.dart` | каждый PR |

**Инварианты движка проведения:**

| # | Инвариант |
|---|---|
| I‑1 | Σ `stock_movements.qty` по (склад, вариант, партия) = `stock_balances.qty_on_hand`; Σ `stock_movements.cost_amount` (целые минорные единицы, включая корректировки с `qty = 0`) = `value` |
| I‑2 | Σ `money_movements.amount` по счёту = баланс счёта; баланс счёта кассы на закрытии смены = ожидаемая наличность по формуле D‑010 |
| I‑3 | Повторное проведение проведённого документа (та же команда) не меняет хэш состояния БД |
| I‑4 | Документ + его сторно = нулевой итог во всех журналах |
| I‑5 | GL: Σ дебета = Σ кредита по каждому документу и периоду; GL, перестроенный с нуля = GL инкрементальный |
| I‑6 | Нет строк эффектов без проведённого (или сторнированного) документа‑источника; у черновиков эффектов нет |
| I‑7 | После закрытия периода локально не проведено ни одного документа с датой в закрытом периоде |
| I‑8 | Возвращённое количество по строке ≤ проданного — с учётом возвратов этого чека во всех филиалах (P‑7); нарушение после синхронизации → `over_return`; возврат денег считается **по исходной оплате** (`return_refunds.original_payment_id`, NN для возврата по чеку): Σ возвращённого по каждой исходной оплате ≤ её `amount_base`, независимо от способа выдачи (`method`); долговая и рассрочная часть — разбором «открыто → списано (без выплаты) → оплачено» (DATABASE_SCHEMA §5.1.6, ПР‑D2‑10; канон §22.2); себестоимость возврата = Σ его движений склада (INVENTORY_LOGIC ПР‑ИЛ‑05) |
| I‑9 | Долг клиента не отрицателен (кроме явного аванса); баланс сертификата ∈ [0, номинал] |
| I‑10 | `effect_id` детерминирован: две независимые БД, проведя одинаковые документы, получают одинаковые id эффектов; несколько эффектов одного вида в строке (FEFO, комплект, серии) различаются `sub`; два сторно одного документа на разных устройствах дают один антипод (`reversalIdOf`) |
| I‑11 | Деньги — целые минорные единицы; Σ сумм строк + округление = итог документа (D‑004, D‑008, D‑015) |
| I‑12 | GL закрытого периода не меняется от поздних документов: их проводки датируются `max(doc_date, locked_through + 1)`, журналы — настоящей датой (§3.5, PL‑2a); контрольные суммы `period_locks.gl_checksums_json` (при той же `gl_rules_version`) совпадают на всех устройствах с GL |

### 11.3 Окружения и конфигурация сборки

| Окружение | Firebase | Конфигурация сборки | Кто | Данные |
|---|---|---|---|---|
| dev | Emulator Suite | `config/dev.json` | разработчики | синтетические |
| test | тестовый проект (ПР‑118; сейчас тестовые магазины в `dreampos-37b53` + `dreampos-test-uz26`) | `config/test.json` | разработчики, QA, пилот‑демо | демо |
| staging | тестовый проект, отдельные организации приёмки | `config/test.json` + канал обновлений `beta` | QA, владелец | обезличенные |
| production | `dreampos-37b53` (`europe-west3`) | `config/prod.json` | арендаторы | боевые |

Сборка: `flutter build windows --dart-define-from-file=config/prod.json`; файл содержит `env`, `firebase_project_id`,
`firebase_api_key` (публичный по природе), `firestore_region`, `functions_base_url`, `license_public_keys` (`kid` → ключ),
`appcast_url`, карту конечных точек по `data_region`. Сейчас владелец вводит project id и API key в настройках
синхронизации (`sync_state.fb_project_id`, `fb_api_key`, проверка формата — `firebase_transport.dart:87-122`); в целевом
варианте они встроены в сборку (ПР‑133), ручной ввод остаётся только в скрытом режиме поддержки. Бейдж «Тестовая среда»
[ЕСТЬ для тестового магазина] показывается для любой сборки не‑prod.

**iOS [НОВОЕ, РВ‑45].** Сборка — только на macOS с Xcode (`flutter build ipa --dart-define-from-file=config/<env>.json`);
на Windows iOS не собирается (docs/IOS.md линии 1.x). В каждом проекте Firebase (test, prod) регистрируется
iOS‑приложение; для push на iPhone — ключ APNs в проекте (§2.1). Bundle id — `uz.dreamdev.dreampos`, как в подготовке
линии 1.x (4e48743); D‑020 его не закрепляет → новая D‑запись после РВ‑45. Окружения и файлы `config/*.json` — те же,
бейдж «Тестовая среда» — так же. Первая проверка на устройстве — через TestFlight (§11.5); до неё всё, что касается
iOS, — **[НЕ ПРОВЕРЕНО]**.

### 11.4 CI

Репозиторий на GitHub (`PROJECT_STATUS.md`), CI отсутствует → GitHub Actions (ПР‑129):

```mermaid
flowchart LR
  PR["Pull request"] --> A["analyze<br/>flutter analyze, check_imports,<br/>l10n_check"]
  PR --> T["test<br/>unit, widget, свойства,<br/>миграции, golden"]
  PR --> R["rules<br/>эмулятор Firestore"]
  PR --> FN["functions<br/>lint, тесты эмулятора"]
  A --> G{"Все обязательные<br/>проверки зелёные"}
  T --> G
  R --> G
  FN --> G
  G --> M["merge в main"]
  M --> B["build<br/>Windows, Android, Console web"]
  N["Ночной запуск"] --> L["live smoke<br/>тестовый проект"]
  N --> P["бенчмарки<br/>эталонный Windows"]
  N --> I["integration_test<br/>Windows, Android-эмулятор"]
  TAG["Тег vX.Y.Z"] --> REL["release<br/>подпись, публикация в канал,<br/>deploy rules, functions, hosting"]
```

| Задача | Раннер | Обязательна для merge |
|---|---|---|
| analyze (0 замечаний, как сейчас), `check_imports`, `l10n_check` | ubuntu | да |
| тесты (682 существующих + новые), golden | ubuntu | да |
| правила (эмулятор, Java 11+) | ubuntu | да, если изменены `firebase/` или транспорт |
| функции | ubuntu | да, если изменены `functions/` |
| сборка Windows / Android / Console | windows / ubuntu | да на `main` |
| сборка iOS (`flutter build ipa`, на PR без подписи) [НОВОЕ] | macos (минуты macOS‑раннера дороже — [ЦЕНА]) | после РВ‑45 «да» — да на `main`; до решения не запускается |
| скриншоты D‑019 (артефакт) | ubuntu | нет (ревью) |
| live smoke, бенчмарки, `integration_test` | ночью; бенчмарки — самостоятельный Windows‑раннер | нет, но падение блокирует релиз |

Секреты CI: учётные данные тестового проекта (сервисный аккаунт только для тестового проекта), сертификат подписи —
только в задаче release с ручным подтверждением. Для iOS [НОВОЕ, РВ‑45] так же: сертификат распространения Apple и
профиль (или ключ App Store Connect API) — только в задаче release с ручным подтверждением.

### 11.5 Выпуск и автообновление

**Windows** (сейчас: релизная сборка запускается, инсталлятора нет — `PROJECT_STATUS.md`):

| Вариант | Плюсы | Минусы |
|---|---|---|
| MSIX (+ `.appinstaller` для обновлений) | встроенное обновление Windows, чистое удаление, Microsoft Store | обязательная подпись доверенным сертификатом; виртуализация файловой системы пакета влияет на путь данных `%APPDATA%\Dream Dev\DreamPOS` (D‑020) [УТОЧНИТЬ]; доступ к COM‑портам и RAW‑печати из пакета требует проверки [УТОЧНИТЬ] |
| Inno Setup + собственный апдейтер | без песочницы (оборудование, драйверы, пути D‑020 без изменений), установка на машину для всех пользователей, тихая установка `/VERYSILENT` | собственный механизм обновления |

Рекомендация (ПР‑130): **Inno Setup + собственный апдейтер** на этапе 1; MSIX — если понадобится Microsoft Store.
Сертификат подписи кода (Authenticode) — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** (покупка; тип сертификата влияет на предупреждения
SmartScreen [УТОЧНИТЬ]).

```mermaid
sequenceDiagram
  participant A as DreamPOS
  participant H as Hosting appcast.json
  participant S as Storage установщики
  A->>H: проверить канал stable или beta, раз в 6 ч и при старте
  H-->>A: версия, min_app_version, URL, SHA-256, размер, заметки
  A->>S: скачать установщик в фоне
  A->>A: проверить SHA-256 и подпись Authenticode
  Note over A: смена открыта - ждать закрытия смены, показать «Обновление готово»
  A->>A: автоматический бэкап БД каждой организации на устройстве
  A->>A: запустить установщик тихо, перезапуск, миграция схемы
```

Правила обновления кассы:

| # | Правило |
|---|---|
| U‑1 | Никогда не перезапускать кассу при открытой смене или непустом outbox без согласия пользователя; установка — после Z или при следующем запуске. |
| U‑2 | Миграции схемы только вперёд → откат версии после миграции невозможен; поэтому перед миграцией всегда автоматический бэкап (ПР‑134), а откат = установка предыдущей версии + восстановление бэкапа (с потерей данных после бэкапа, если они не синхронизированы — предупреждение). |
| U‑3 | Каналы: `pilot` (свои магазины), `beta`, `stable`; поэтапная выкатка (10 % → 50 % → 100 % организаций) с остановкой по сигналу сбоев (§10.4). Канал организации задаётся в Console (`orgs/{org}.update_channel`). |
| U‑4 | Функции и правила совместимы с клиентами текущей и предыдущей минорной версии (N‑1); повышение `sync_proto_min` — только после того, как телеметрия показывает, что все устройства обновлены, или по истечении срока обязательного обновления. |

**Android:** Google Play (внутреннее тестирование → закрытое → продакшен, поэтапная выкатка), обновление внутри
приложения средствами Play [УТОЧНИТЬ пакет]; для устройств без Play (POS‑терминалы Sunmi/iMin) — APK из `appcast` с
проверкой SHA‑256, установка системным установщиком (подпись APK проверяет ОС) или через магазин вендора [УТОЧНИТЬ].
Идентификатор `uz.dreamdev.dreampos` не меняется (D‑020). Ключ подписи — Play App Signing.

**iOS [НОВОЕ, РВ‑45] — только через Apple.** Своего канала распространения на iPhone нет; всё ниже — проект, ничего не
проверено (**[НЕ ПРОВЕРЕНО]**).

| Шаг | Как | Решение |
|---|---|---|
| Аккаунт | Apple Developer Program, платный, на организацию (для аккаунта организации Apple требует номер D‑U‑N‑S [УТОЧНИТЬ]) | **[РЕШЕНИЕ ВЛАДЕЛЬЦА]**: оплата и на чьё юрлицо [ЦЕНА] |
| Подпись | сертификат распространения Apple и профиль; ключи — только в задаче release (§11.4) | кто владеет ключами — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** |
| Тестирование | TestFlight: внутренние тестировщики → внешние (внешнее тестирование проходит проверку Apple [УТОЧНИТЬ]); соответствует каналам `pilot` и `beta` (U‑3) | — |
| Публикация | проверка App Store, затем поэтапная выкатка средствами App Store [УТОЧНИТЬ]; альтернатива для B2B — частное распространение (custom app через Apple Business Manager) [УТОЧНИТЬ] | способ — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** |
| Обновление | **только через App Store**: собственный апдейтер (appcast и загрузка установщика, схема выше) на iOS недопустим; когда ставить обновление, решают iOS и пользователь, поэтому U‑1 приложение не гарантирует [УТОЧНИТЬ поведение при открытом приложении] — ещё одна причина не делать iPhone кассой до РВ‑45 | — |
| Бэкап и откат (U‑2, ПР‑134) | установщик не наш → автоматический бэкап делается при первом запуске новой версии **до** миграции схемы; «бэкап перед установкой» на iOS невозможен; откат «поставить предыдущую версию» через App Store недоступен [УТОЧНИТЬ] — только выпуск исправленной версии | — |
| Подписка | подписка DREAM DEV в приложении не продаётся; соответствие правилам App Store о покупках вне приложения — [УТОЧНИТЬ] | **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** при конфликте с правилами |

**Console:** Firebase Hosting, каждая публикация — версия с мгновенным откатом. **Функции и правила** —
`firebase deploy` из задачи release после зелёных тестов эмулятора.

### 11.6 Версии и принудительное обновление

| Версия | Сейчас | Цель |
|---|---|---|
| Приложение | `version: 1.0.0+1` (`pubspec.yaml`) + дублирующая константа `appVersion = '1.0.0'` (`lib/features/settings/settings_logic.dart:12`) | SemVer `MAJOR.MINOR.PATCH+BUILD` только из `pubspec.yaml`; константа генерируется при сборке (или `package_info_plus`, R7 §3.4) |
| Схема БД | `schemaVersion => 7` (`database.dart`) | 8 — организации, филиалы, склады, варианты, финансы (DATABASE_SCHEMA §4, §8) |
| Протокол синхронизации `sync_proto` | неявный | 1 — журнал магазина D‑026; 2 — разделы и конверт v2 |
| Правила / функции | — | тег релиза; совместимость N‑1 (U‑4) |
| Формат лицензии | — | claim `lic_v` |

Совместимость: клиент `sync_proto = 2` умеет читать организацию с `sync_proto_min = 1` (переходный период §4.12);
клиент `sync_proto = 1` в организацию с `sync_proto_min = 2` писать не может (правила, §5.2).

| Условие | Поведение клиента |
|---|---|
| `app_version < app_config/global.min_app_version` или `< license.min_app`, смена закрыта | окно «Нужно обновление» (охранник G3, без перехода на экран блокировки): «Эта версия DreamPOS больше не синхронизируется с облаком. Продажи без синхронизации возможны, но данные не попадут на другие устройства и в отчёты владельца» — кнопки «Обновить сейчас» и «Продолжить без синхронизации»; синхронизация остановлена, постоянный баннер в верхней строке; открыть смену и продавать можно |
| то же, смена открыта | баннер «Обновите приложение после закрытия смены»; продажи продолжаются офлайн, синхронизация остановлена |
| `app sync_proto < orgs/{org}.sync_proto_min` | синхронизация отклоняется правилами → то же окно/баннер |
| `app_version < latest_app_version` | необязательное предложение обновиться (можно отложить) |
| `app_config/global.maintenance.active` | баннер с текстом и временем окончания; синхронизация приостановлена; офлайн‑работа продолжается |

Срок между выпуском обязательной версии и блокировкой синхронизации (предложение: 7 дней) — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]**.
Продажи офлайн минимальная версия **не блокирует** никогда (офлайн‑first, канон §4).

**iOS [НОВОЕ, РВ‑45].** `min_app_version` и `latest_app_version` в `app_config/global` получают ключ `ios` (сейчас
`windows`, `android` — С‑13). Принудительное обновление на iOS — то же окно, но «Обновить сейчас» открывает страницу
приложения в App Store (ссылка — в `app_config/global`), а не скачивает установщик. Срок обязательного обновления
(§13.2 п. 5) должен учитывать время проверки App Store [УТОЧНИТЬ]. Офлайн‑работу минимальная версия не блокирует и на
iOS.

---

## 12. Реестр архитектурных решений ПР‑100…ПР‑134

Все решения — предложения; D‑записи появятся после утверждения владельцем. Решения, помеченные **[РЕШЕНИЕ ВЛАДЕЛЬЦА]**,
не могут быть приняты архитектурой самостоятельно.

| ПР | Решение | Обоснование | Рассмотренные альтернативы | Связи / статус |
|---|---|---|---|---|
| ПР‑100 | Четыре слоя клиента (презентация → прикладной → домен → данные) с командами, `CommandContext`, предварительной проверкой прав/лимитов `PermissionGuard.check` в прикладном слое и обязательной `PermissionGuard.require` с погашением гранта **внутри транзакции** проведения (USER_ROLES_AND_PERMISSIONS §11.2, COMPLETE_MODULE_MAP §5.1; §2.3) | права сейчас только в UI (канон §22.1); единая точка для прав, тарифа, аудита и событий | проверки в каждом доменном сервисе (дублирование); только UI (как сейчас) | развивает D‑006, D‑007 |
| ПР‑101 | Один репозиторий (pub workspace): пакеты приложений `dreampos` и `console`, общие `dd_core`, `dd_ui`, `dd_l10n`, `dd_contracts`; вынос пакетов поэтапно (сначала папки с контролем импортов) | Console на Web не может тянуть drift/FFI/`dart:io`; общая дизайн‑система | одна точка входа в том же пакете (условные импорты — хрупко); отдельный репозиторий Console (расхождение UI и контрактов) | ⚠ уточнение канона §1 |
| ПР‑102 | Три дерева маршрутов `/pos`, `/app`, `/m`, маршруты сущностей, таблица `RouteMeta`, конвейер охранников G1–G9; старые пути перенаправляются; **уточнение ПР‑213** (COMPLETE_SCREEN_INVENTORY §2.1): стартовый режим G8 — по шаблону роли (USER_ROLES §4.1), маршрут `/pos/consult`, `/m/summary` — только при включённом модуле MOB, G9 — цепочка запасных экранов без цикла | режимы канона §1; глубокие ссылки; права и тариф в одном месте; владелец попадает в обзор; старший кассир и продавец‑консультант не зацикливаются | один `ShellRoute` (как сейчас); отдельные `MaterialApp` на режим (дублирование) | развивает D‑006; ПР‑213 |
| ПР‑103 | Файл SQLite на организацию + реестр организаций устройства; файл v7 остаётся на месте; смена организации = новый `ProviderContainer` | канон §2; без риска переноса файла; гарантированная изоляция состояния | общий файл с `org_id` в каждой строке (утечки между организациями, отвергнуто каноном) | канон §2 |
| ПР‑104 | Движок проведения: `DocumentPoster` на тип документа, эффекты как данные, `effect_id` (= `id` строки журнала) = UUID v5(`doc_type:doc_id:kind:line_ref[:sub]`) в существующем пространстве (`doc_type` — имя таблицы, `line_ref` — номер строки или естественный id строки, `sub` — индекс единицы: партия FEFO, компонент комплекта, серийная единица), совместимость 4 старых видов; `command_id` = id документа (UUID v7); **id антипода сторно детерминирован** — UUID v5(`reversal:<table>:<original_id>`) | канон §5; закрывает дефект §22.3; два офлайн‑сторно одного документа дают один антипод; свойства тестируемы | случайные id эффектов + проверки «уже проведён» (не работает между офлайн‑кассами); ключ из 4 частей (теряет эффекты «по единице») | развивает D‑005, D‑007, D‑025; ⚠ канон §5.3; = DATABASE_SCHEMA §1.8–§1.9 |
| ПР‑105 | Размещение по разделам P‑1…P‑8: журналы балансов уровня организации (долги, бонусы, сертификаты, рассрочки, поставщики) — `org`; зарплата и взаиморасчёты с сотрудниками — раздел `org_restricted` только для устройств бэк‑офиса с доступом к зарплате (P‑8); движения склада/денег — раздел склада/счёта, в т.ч. шаги межфилиальных переводов товара и денег (шапка — `org`, каждый шаг пишет свой филиал, транзит — `org`); возвраты по чекам других филиалов — `org`; строки не переезжают; ссылки из `org` на филиал — мягкие | касса любого филиала проверяет долг и сертификат; каждое устройство пишет только в `org` и свой филиал; повторный межфилиальный возврат обнаруживается; парковка не застревает; зарплаты не попадают на кассы | журналы в разделе филиала (невозможна проверка на других филиалах); всё в `org` (нет экономии трафика и изоляции; зарплаты на каждой кассе) | ⚠ уточнение канона §3 (в т.ч. третий вид раздела `org_restricted`) |
| ПР‑106 | `gl_entries` — локальный производный регистр: пишется с `effect_id` в транзакции проведения на устройствах с `gl_enabled` и после применения синхронизации, **не синхронизируется**; поздние документы закрытого периода проводятся в GL датой `max(doc_date, locked_through + 1)`; синхронизируются `period_locks` и контрольные суммы закрытых периодов | экономия трафика (синхронизация GL добавила бы ≈ 3–4 изменения на чек, +30–40 % [ОЦЕНКА]); GL перестраиваем по канону §5.7 | синхронизировать GL (трафик, конфликты двух источников истины) | ⚠ К‑7 (канон §5.2, §5.7); FINANCIAL_LOGIC.md, DATABASE_SCHEMA §5.6 |
| ПР‑107 | Конверт изменения v2 (`snake_case`): `partition`, `device_id`, обязательный `author_user_id`, `author_cloud_uid` (чувствительные сущности), `support_session_id` (изменения поддержки), `parts`, `doc_id`, `proto`, возврат `received_at` клиенту; «учётная» часть `s` не создаёт строку (§4.1) | правила видят маршрутизацию, профиль и автора чувствительных изменений; доверенное время для ограничения версий | оставить всё в payload (правила слепы) | развивает D‑026 |
| ПР‑108 | Курсор на раздел (`sync_cursors`), забор `org` первым, отправка группами по разделам; части одного документа в разных разделах — одной транзакцией (§4.5); снятие филиала из области устройства — двухфазное, со сливом неотправленного (§4.8) | канон §3 | общий курсор по нескольким журналам (невозможно) | — |
| ПР‑109 | Формат версии LWW не меняется; при применении `effective_version = min(version, received_at + 10 мин)` для LWW и `hlc`; при отправке клиент +5 мин, правила +10 мин; однократное ограничение накопленных версий значением `cutover_at` при переходе на разделы; телеметрия расхождения часов | закрывает дефект «касса с неверными часами выигрывает» без миграции версий; совместимо с JS‑числами Console | двухкомпонентный HLC (48+16 бит: не помещается в 2^53 Web, миграция версий) | развивает D‑025 |
| ПР‑110 | Конфликты — синхронизируемые строки `sync_conflicts` раздела сущности (DATABASE_SCHEMA §5.10.7) с детерминированным id `UUIDv5('conflict:{kind}:{entity}:{entity_id}:{key}')`, `{key}` = документ‑причина; один набор статусов `status` ∈ {`open`, `acknowledged`, `resolved`, `dismissed`} + `resolution_doc_*`; виды — только из реестра DATABASE_SCHEMA §5.10.7; подсказанные исправления; Console — только счётчики (`telemetry.conflicts`, `org_health.open_conflicts`) | владелец видит конфликты всех касс (R5 риск 11); одна модель вместо облачной копии с другими id и статусами | только локальный журнал (как сейчас); отдельная облачная коллекция `orgs/{org}/conflicts` (две копии расходятся) | — |
| ПР‑111 | Подписки по области учётной записи устройства; режим `summary` для телефона владельца — **только по выбору владельца** (по умолчанию полная подписка, канон §3) | трафик и место на телефоне при многих филиалах | всегда полная подписка; `summary` по умолчанию при > 3 филиалах (расходится с каноном §3) | требует агрегатов (Blaze) |
| ПР‑112 | Начальная загрузка по снимку раздела (Blaze), воспроизведение на Spark, компакция журнала после снимков; снимок хранит слитое состояние D‑025 (версии частей, липкие и начальные статусы, надгробия удалений), строится тем же Dart‑движком слияния (`dd_sync_core`); повторная загрузка при отставании ниже границы компакции | без этого первая загрузка 50 000 SKU = ~325 тыс. чтений; журнал растёт бесконечно (канон §22.12) | только воспроизведение; клиентский снимок (переходный) | Blaze |
| ПР‑113 | Межфилиальные чтения по запросу: QR чека + `get` карточки `receipt_lookup/{sale_id}` (пишет касса‑продавец, обновляет каждый возврат; карточка несёт всё для расчёта возврата — оплаты с id и RRN, НДС строк, фискальные реквизиты, бонусы, себестоимость и копию движений продажи, разбивку уже возвращённого по возвратам), снимки остатков частями, результаты не пишутся в локальную БД как синхронизированные строки | канон §3–§4 без расширения подписки кассы | подписка кассы на все филиалы (трафик, изоляция) | — |
| ПР‑114 | Отдельная учётная запись у **каждой установки** с профилем `pos`/`backoffice`; в разделы пишут только учётные записи устройств, люди — функции и управление; анонимный вход + код привязки 10 символов в документе верхнего уровня `pairing_codes/{hash}` (Spark), позже custom token (Blaze) в пространстве кодов одной организации, с лимитом попыток по вызывающему и глобальным детектором (формат ручного ввода на Blaze — [РЕШЕНИЕ ВЛАДЕЛЬЦА] §5.2: рекомендация — тот же 10‑символьный код, альтернатива — код организации + 6 цифр); **привязка в два этапа**: погашение даёт `pending`, подтверждение оператором по отпечатку ключа — `active`; `org_pin_key` передаётся шифротекстом от уже привязанной установки только после подтверждения; отзыв устройства | убирает учётную запись владельца с касс (T1); `device_id` привязан к записи для всех отправителей | одна учётная запись на магазин (сейчас); учётные записи e‑mail на каждую кассу (неудобно) | ⚠ уточнение канона §3, §11 |
| ПР‑115 | Три уровня защиты целостности: правила (устройство, профиль, разрешённые сущности, чувствительные сущности только с привязанным человеком и `author_user_id == bound_user_id`, версия, протокол), **обнаружение** при применении без блокировки (D‑025), асинхронный валидатор | правила не видят payload (R5 §2.5); карантин при применении сделал бы состояние устройств зависимым от порядка прихода разделов | серверный шлюз записи для всех изменений (стоимость, задержка, офлайн‑очереди); карантин при применении (расхождение устройств) | Blaze для уровня 3; ⚠ К‑8 |
| ПР‑116 | PIN: PBKDF2‑HMAC‑SHA256 с «перцем» организации на устройствах (в облаке — только шифротекст на ключ устройства), верификаторы по филиалам (раздел филиала) в двух таблицах: `user_pin_credentials` (привилегированные; меняет только бэк‑офис с привязанным человеком) и `staff_pin_credentials` (остальные; меняет любая касса области, уровень 2 проверяет автора); распространение нового верификатора в другие филиалы — устройство бэк‑офиса `all_branches` (или функция) копирует хэш и соль; перехэширование legacy `sha256_i20000` при входе; рабочая поблокировка по пользователю «учётной» частью; восстановление при утрате всех установок — новый ключ и сброс PIN; эскроу ключа — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** | хэши PIN читаются любым участником облака и перебираются быстро | облачные учётные записи всем кассирам (противоречит канону §11) | исправляет канон §22.4, §22.12 |
| ПР‑117 | Blaze — условие коммерческого запуска; Cloud Functions на TypeScript в `europe-west3`; бюджеты, мониторинг стоимости, аварийный выключатель организации | квоты Spark общие и не покрывают одного арендатора M (§4.11) | остаться на Spark (только пилот); другой бэкенд (переписывание) | **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** |
| ПР‑118 | Отдельные проекты Firebase для test и prod (оба `europe-west3`), поле `environment` сохраняется | тест не расходует квоты и не рискует боевыми данными | один проект с полем `environment` (D‑026, сейчас) | **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** |
| ПР‑119 | Console: Flutter Web + FlutterFire Web SDK; режим B — все записи через callable‑функции с `platform_audit`; **режим S (до Blaze, SUBSCRIPTION_LOGIC ПР‑СУБ‑11)** — прямая пакетная запись `billing_*`/`entitlement`/флагов с обязательной строкой `platform_audit/{command_id}` в том же пакете (правила: `isStaff` + `existsAfter`), агрегаты — заданием в браузере; данные арендатора — только через `supportRead` в сеансе поддержки (режим B), с видимой арендатору записью `audit_log` | журнал каждого обращения невозможен в правилах; MFA; ручное подтверждение оплаты нужно «сейчас» (канон §12) | прямой доступ персонала правилами с «грантом» (журнал только выдачи доступа) — запасной вариант | Blaze (режим B), Identity Platform |
| ПР‑120 | Лицензия JWS EdDSA с `kid`, `exp = iat + 14 дней`, `status` + `status_until` (клиент продвигает статус по цепочке канона §12 после `status_until`), льгота 7 дней, `paid_until` только для баннеров, защита от перевода часов, метка в ОС‑хранилище | офлайн‑проверка без доверия к локальной БД; быстрый отзыв | длинные токены «до конца оплаты»; только онлайн‑проверка (противоречит офлайн‑first) | ⚠ уточнение канона §4; Blaze |
| ПР‑121 | Разделение прав по тарифу и флагов функций; приоритет флагов: глобально < план < организация < устройство | коммерческое и техническое управление не смешиваются (R7 §3.3) | единый механизм флагов | SUBSCRIPTION_LOGIC.md |
| ПР‑122 | HAL: интерфейсы канона §16 + `RawTransport`; собственный кодировщик ESC/POS; режим печати чека **по содержимому** (любой символ вне кодовой страницы принтера → весь чек растром; для УЗ/КГ по умолчанию растр; шрифт растра — IBM Plex Mono, D‑028 / РВ‑15, ПР‑UI‑26); профили оборудования локальны; координатор по событиям после commit | зрелость пакетов низкая, кодировки CP866 (R7 §4.1); печать не откатывает продажу | готовые плагины печати (устаревшие, latin1) | M21 |
| ПР‑123 | Адаптеры интеграций за флагами и решением владельца (D‑014), исходящие очереди по образцу `sync_outbox`, секреты провайдеров не синхронизируются | повторы без дублей, офлайн‑очереди, изоляция провайдеров | прямые вызовы из UI | D‑014, M25 |
| ПР‑124 | Секреты в ОС‑хранилище (`flutter_secure_storage`); спайк SQLCipher до решения о шифровании БД; до тех пор — шифрование диска ОС | `refresh_token` открытым текстом (канон §22.12) | шифрование всей БД сразу (риски совместимости сборки sqlite3 и FTS5) | — |
| ПР‑125 | Шифрованные бэкапы `DDBK1` (AES‑256‑GCM, ключ из пароля владельца); ключ восстановления у DREAM DEV — по решению владельца | бэкап содержит персональные данные | без шифрования (сейчас); шифрование ключом устройства (бэкап нельзя восстановить на другом ПК) | **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** (эскроу) |
| ПР‑126 | Синхронизируемый журнал аудита только для добавления, цепочка хэшей на устройство, структурированные детали | центральный аудит (R1 §6.21); обнаружение подмены | облачная коллекция аудита отдельно от журнала изменений (дублирование механизма) | — |
| ПР‑127 | Наблюдаемость: собственный конвейер сбоев и метрик здоровья устройства, внешний сервис сбоев — по решению владельца | Crashlytics без Windows; данные не уходят третьим лицам без решения | Sentry сразу | **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** для внешнего сервиса |
| ПР‑128 | FTS5 для поиска каталога и клиентов; бюджеты производительности §10.5 как пороги CI | D‑017 (FTS5 при > 50 тыс.), канон — 50 000 SKU < 150 мс | `LIKE` с Unicode‑функциями (сейчас; линейный просмотр) | D‑017 |
| ПР‑129 | CI на GitHub Actions: analyze, тесты, правила в эмуляторе, функции, сборки; ночные живые тесты и бенчмарки | CI нет; правила ни разу не исполнялись | ручной запуск (сейчас) | — |
| ПР‑130 | Windows: Inno Setup + собственный апдейтер (appcast, SHA‑256, Authenticode), обновление после закрытия смены; MSIX — позже | оборудование и пути D‑020 без песочницы | MSIX сразу | сертификат — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** |
| ПР‑131 | Версии: SemVer приложения из `pubspec`, `schema_version`, `sync_proto`, формат лицензии; принудительное обновление блокирует синхронизацию, но не офлайн‑продажи | канон §13 (мин. версия); офлайн‑first | блокировка всего приложения | срок обязательного обновления — **[РЕШЕНИЕ ВЛАДЕЛЬЦА]** |
| ПР‑132 | Резидентность: `europe-west3` для УЗ/КГ после юридической проверки; атрибут `data_region` организации и маршрутизация клиента по региону с первого дня; биометрия не покидает устройство | поправки УЗ 2026 (R6 §A1.7); КЗ требует локального хранения | локальный хостинг в УЗ сразу (другой бэкенд) | **ТРЕБУЕТСЯ ЮРИДИЧЕСКАЯ ПРОВЕРКА** |
| ПР‑133 | Конфигурация окружения встроена в сборку (`--dart-define-from-file`), пользователь не вводит project id и API key | ошибки ввода, путаница test/prod | ручной ввод (сейчас) | — |
| ПР‑134 | Обязательный автоматический бэкап каждой организации перед миграцией схемы и перед установкой обновления | миграции только вперёд; v7 → v8 — крупнейшая миграция в истории проекта | бэкап по желанию пользователя | — |

Предложения «Подбора товаров» ПР‑ПДБ‑01…ПР‑ПДБ‑12 ведутся в PICKER_SPEC §12, а не в этом реестре. Этого документа
касаются ПР‑ПДБ‑07 (кэш поддеревьев категорий, §10.5), ПР‑ПДБ‑08 (пороги сканирования, §8.6) и ПР‑ПДБ‑09
(классификатор QR товара и контекст документов, §8.6). Платформа iOS — не ПР, а решение владельца РВ‑45 (§2.1, §13.2
п. 17).

---

## 13. Открытые вопросы и вопросы к канону

### 13.1 Вопросы к канону (сводка блоков ⚠)

| # | Пункт канона | Вопрос | Рекомендация |
|---|---|---|---|
| К‑1 | §20 / ПР‑27… | номера ПР в параллельных документах совпадут | диапазоны номеров на документ, сводный реестр в DEVELOPMENT_ROADMAP.md (здесь ПР‑100…ПР‑134) |
| К‑2 | §1 «одна кодовая база, разные точки входа» | веб‑сборка Console несовместима с drift/FFI/`dart:io` пакета DreamPOS | один репозиторий, два пакета приложений, общие пакеты (ПР‑101) |
| К‑3 | §3 состав раздела `org` | журналы долгов, бонусов, сертификатов, рассрочек, поставщиков, сотрудников не распределены | раздел `org` (ПР‑105); зарплата и взаиморасчёты с сотрудниками — `org_restricted` (К‑10) |
| К‑4 | §3, §11 «Cloud Functions нужны для кодов привязки», «6 цифр» | привязка возможна и на Spark; 6 цифр в общем для платформы пространстве подбираются перебором | вариант Spark с 10‑символьным кодом первым; после Blaze — лимит попыток по вызывающему, пространство одной организации, подтверждение устройства оператором (ПР‑114); формат ручного ввода — [РЕШЕНИЕ ВЛАДЕЛЬЦА] §5.2: рекомендация — 10 символов base32 в обоих режимах (уточнить «6 цифр» канона), альтернатива для Blaze — код организации + 6 цифр |
| К‑5 | §4 «до `validUntil + offlineGrace`» | при `validUntil` = «оплачено до» офлайн‑работа возможна месяцами | `validUntil` = `exp` токена (`iat` + 14 дней); `status` + `status_until`, `paid_until` — отдельно (ПР‑120) |
| К‑6 | §21 «Spark хватит на 3–4 магазина» | верно только для одиночных магазинов без устройства владельца; с разделами и ПК владельца — 2–3 магазина S, ни одного M | вывод канона о Blaze сохраняется; цифру уточнить по §4.11 |
| К‑7 | §5.2, §5.7 «эффекты … записи GL», `gl_entries … effect_id` | GL среди эффектов проведения читается как синхронизируемый журнал | GL пишется в транзакции проведения с `effect_id`, но как локальный производный регистр, не синхронизируется (ПР‑106); вид `gl` в COMPLETE_MODULE_MAP §0.3 пометить «локальный» (§3.3) |
| К‑8 | §3 / D‑025 «бизнес‑конфликты не блокируются» применительно к нарушениям прав | карантин при применении делает состояние устройств зависимым от порядка прихода разделов; без него поддельное изменение распространяется | предотвращение — только правилами (профили, привязка человека), при применении — только обнаружение `unauthorized_change` (ПР‑115, §5.2) |
| К‑9 | §5.3 `effect_id = hash(doc_type, doc_id, kind, line_no)` | ключи совпадают у нескольких эффектов одного вида в строке (FEFO, комплект, серии) | `hash(doc_type, doc_id, kind, line_no[, sub])` (ПР‑104, DATABASE_SCHEMA §1.9) |
| К‑10 | §3 «`partitionId` = `org` или `branch_<id>`» | зарплатные данные в `org` попадают на каждую кассу (USER_ROLES_AND_PERMISSIONS §15.4 требует обратного) | третий вид раздела `org_restricted` только для устройств бэк‑офиса с доступом к зарплате (P‑8, ПР‑105) |
| К‑11 | §1 «DreamPOS (Windows — основная касса; Android планшет/телефон)»; §16 «камера на Android» | владелец запросил подбор на телефонах iOS (PICKER_SPEC §0, §2.4); в каноне iOS нет | после решения РВ‑45 дополнить канон §1 строкой «iOS (iPhone) — объём по РВ‑45» и §16 — «камера на Android и iOS»; до решения iOS — [НОВОЕ], ничего не обещается (§2.1); канон в этом проходе не правится |

### 13.2 Решения владельца, необходимые для архитектуры

1. Переход на Blaze и бюджет облака (ПР‑117).
2. Identity Platform (2FA, запрет самостоятельной регистрации) (§5.4, §6.2).
3. Отдельные проекты test/prod (ПР‑118).
4. Сроки офлайн‑льготы и блокировки кассы при долгом отсутствии связи (§7.3).
5. Срок обязательного обновления (§11.6).
6. Эталонная касса — минимальные характеристики ПК и Android (§10.5).
7. Внешний сервис сбоев (ПР‑127) и копия бэкапов в облаке / эскроу ключа бэкапа (ПР‑125, §3.7).
8. Сертификат подписи кода Windows (ПР‑130).
9. Фискальный провайдер, платёжные провайдеры, банк‑эквайер, оператор ЭСФ, SMS‑шлюз (D‑014, канон §21).
10. Юридическая проверка резидентности данных до коммерческого запуска (ПР‑132).
11. Пилот на Spark с неподписанной лицензией (риск подделки правкой локального файла) или пилот только после Blaze (§0 п. 7, §7.6).
12. Эскроу `org_pin_key` у DREAM DEV (проще восстановление, но платформа получает возможность перебора PIN) (ПР‑116, §5.2).
13. Политика удаления данных архивных организаций и сроки обязательного хранения (`purgeArchivedOrg`, §5.3; [УТОЧНИТЬ у юриста]).
14. Смена шрифтов — **решено владельцем (РВ‑15):** Onest + IBM Plex Mono вместо Roboto с патчем ʻ (ПР‑UI‑02 / ПР‑UI‑26; D‑028 вместо D‑016; §2.8, §8.3). Знак валюты KZ (РВ‑29) — открыт отдельно.
15. Один формат ручного ввода кода привязки для Spark и Blaze (§5.2, К‑4; р.2 CMP‑20): (в) 10 символов base32
    `XXXXX‑XXXXX` в обоих режимах — **рекомендация и рабочее значение до решения** (уже в DATABASE_SCHEMA, BUSINESS_LOGIC,
    COMPLETE_SCREEN_INVENTORY, USER_FLOWS; требует уточнить канон §11 «6 цифр»), или (а) на Blaze — код организации + 6
    цифр (на Spark невозможен). Вариант «8 цифр» снят. AUTH‑10/SET‑10 уже нарисованы под (в); после ответа — обновить
    проигравшие документы и артборд AUTH‑10‑pairing‑paused (единственный с «6 цифрами», режим C/Blaze).
16. Касса и раздел зарплаты `org_restricted` (P‑8, §4.2; самопроверка р.2 CMP‑11, CMP‑33; DATABASE_SCHEMA §6.3.2,
    USER_FLOWS J18): запись недостачи при Z, выплата зарплаты из кассы, погашение долга сотрудника в кассу.
    Рекомендация — касса в `org_restricted` не пишет и не читает: (а) строку `shortage` создаёт устройство с
    `payroll_access`; (б) выплата по «распоряжению на выплату» в разделе филиала; (А) погашение по узкому снимку долга в
    разделе филиала.
17. Объём iOS — РВ‑45 (PICKER_SPEC §2.4; §2.1, §8.3, §11.3–11.6 этого документа): (а) рекомендуемый объём — подбор в
    документах SCR‑SYS‑48, корзина консультанта SCR‑POS‑74, остатки, режим «Владелец (мобильный)»; касса с фискальным
    чеком на iPhone — только если фискальный провайдер поддерживает iOS [УТОЧНИТЬ у провайдера, канон §21]; iPad не
    заявлен; (б) аккаунт разработчика Apple (платный, на чьё юрлицо) [ЦЕНА], кто владеет ключами подписи, выпуск —
    публичный App Store или частное распространение [УТОЧНИТЬ] (§11.5); (в) эталонный iPhone для бюджетов §10.5 (к п. 6);
    (г) остаётся ли браузер (веб‑версия линии 1.x) запасным путём для iPhone до нативной сборки — веб‑версия DreamPOS в
    §2.1 не заявлена [УТОЧНИТЬ]. Спайки до решения: камера `mobile_scanner` на iOS, HID‑сканер на iOS без поля в фокусе,
    BLE‑принтер, FTS5 в сборке iOS (§13.4 п. 16–19). Расхождение design/DATASET §2.2 («Телефон владельца» — iPhone
    15 Pro) снимается этим решением (С‑14).

### 13.3 Расхождения со смежными документами (согласовать при сведении)

| # | Документ | Расхождение | Рекомендация этого документа |
|---|---|---|---|
| С‑1 | DATABASE_SCHEMA §6.3.1 | **[ЗАКРЫТО, р.1 XDOC‑03/SEC‑8]** прежде: `orgs.status` — «зеркало подписки» (`active`/`suspended`/`cancelled`/`archived`); DATABASE_SCHEMA принял `active`/`blocked`/`archived` | операционный статус `active`/`blocked`/`archived` отдельно от статуса подписки; правила записи проверяют только его (§5.1) |
| С‑2 | DATABASE_SCHEMA §5.6.4 (ПР‑D2‑21) | **[ЗАКРЫТО, р.2 CMP‑19]** прежде: поздний документ — `created_at > locked_at` (часы устройства) | DATABASE_SCHEMA принял: признак `sync_row_versions.first_seq` > `period_locks.cutoffs_json[раздел]`, дата GL `max(doc_date, locked_through + 1)`; контрольные суммы — `period_locks.gl_checksums_json`/`gl_rules_version`/`close_no` (таблицы `period_closings` нет) (§3.5 PL‑2a, PL‑5) |
| С‑4 | DATABASE_SCHEMA §6.3.6 | **[ЗАКРЫТО, р.1 XDOC‑05/SEC‑3]** прежде: на Spark привязка — вход владельца на устройстве (`auth_kind = owner_account`), `pairing_codes` только для функций; DATABASE_SCHEMA принял `device_anon` + код (Spark), `owner_account` — только переходный режим касс v7 до перепривязки (дата снятия — [РЕШЕНИЕ ВЛАДЕЛЬЦА] DATABASE_SCHEMA §5.10.4) | на Spark — анонимная учётная запись установки и код в `pairing_codes` с `get` по хэшу (ПР‑114, §5.2) |
| С‑5 | DATABASE_SCHEMA §6.3.4 | **[ЗАКРЫТО, р.1 SEC‑3]** прежде: изменения пишут и учётные записи людей (`actor_uid`), проверка чувствительных сущностей — по `members.perms` отправителя; DATABASE_SCHEMA принял «пишут только устройства, права — привязанного человека», поля конверта `author_cloud_uid`, `support_session_id` и условие `author_cloud_uid == bound_uid` | пишут только учётные записи устройств; чувствительные сущности — по `perms` привязанного человека (§5.2 принципы 4, 5a) |
| С‑6 | USER_ROLES_AND_PERMISSIONS §11.3 | **[ЗАКРЫТО]** прежде: поля `members` в `camelCase`, запись в разделы людям; USER_ROLES перешёл на `snake_case`, запись — только устройства, `partitionAllowed` открывает `org_restricted` по флагу устройства `members.payroll_access`, как DATABASE_SCHEMA §6.6 и P‑8 | `snake_case` как DATABASE_SCHEMA §6 (§4.3); запись в разделы — только устройства |
| С‑7 | COMPLETE_MODULE_MAP §0.3 | **[ЗАКРЫТО]** прежде: вид эффекта `gl` без пометки; карта модулей пометила `gl` «локальный производный эффект» | пометить «локальный производный, не синхронизируется» (К‑7) |
| С‑8 | DATABASE_SCHEMA §6.3.6, §6.3.7, §6.2 | **Закрыто (р.2 CMP‑19):** `members.status = 'pending'` (§6.3.2), `devices/{d}/license/current` (§6.3.13), `orgs.active_branches`/`active_members` (§6.3.1), `entitlement.source = 'client_spark'` и правило «создать один раз» (`!exists`, §6.3.7, §6.6), сеанс поддержки `orgs/{org}/support_sessions` (§6.3.8); **закрыто (р.2 CMP‑11):** поле `pairing_codes.attempts` удалено, добавлены `pairing_throttle`, `devices.status = 'pending'`, `devices.last_push_seq`, флаг `members.payroll_access` (чтение `org_restricted` — только `backoffice` с флагом, §1.11, §6.3.2). **Остаётся только решение владельца:** запись кассы в `org_restricted` (белый список create `shortage` в DATABASE_SCHEMA §6.6 против модели P‑8) | [РЕШЕНИЕ ВЛАДЕЛЬЦА] P‑8 (§4.2, §13.2 п. 16); рекомендация — касса не пишет в раздел |
| С‑9 | DATABASE_SCHEMA §3.2.5, §3.2.7, §5.7, §1.11 | **[ЗАКРЫТО, р.2 CMP‑11]** прежде: нет `staff_pin_credentials`, `approval_decisions`, раздела `org_restricted` для зарплатных таблиц; DATABASE_SCHEMA добавил все три (§3.2.5, §3.2.7 с правилом приёма принципа 5b, §1.11/§5.7) | — |
| С‑10 | DATABASE_SCHEMA §1.9 | правило применения `parts == 's'` для отсутствующей строки не задано (движок вставляет все колонки) | `s` применяет только `statColumns` существующей строки, иначе откладывается, через 24 ч — `unauthorized_change` (§4.1) |
| С‑11 | BUSINESS_LOGIC OP‑M09‑05 | межфилиальный возврат: INVENTORY_LOGIC §2.9 уже берёт движения из `receipt_lookup.lines[].moves`; BUSINESS_LOGIC OP‑M09‑05 берёт из снимка юрлицо, оплаты и фискальные реквизиты, но себестоимость — одним `unit_cost` строки снимка | ПР‑ИЛ‑05 по `receipt_lookup.lines[].moves` (обратный FEFO целыми единицами, §4.10); `unit_cost` строки — только для карточки без `moves` |
| С‑12 | DATABASE_SCHEMA §6.3.2, §6.3.9 | нет полей слива при снятии филиала (`members.branch_ids_draining`, `drain_until`) и телеметрии `pending_by_partition` (BUSINESS_LOGIC OP‑M22‑12) | добавить (§4.8, §10.3) |
| С‑13 | DATABASE_SCHEMA §6.3.6, §6.5 | облачные `devices.platform` (`windows`\|`android`) и `app_config/global.min_app_version` {`windows`, `android`} не знают iOS, тогда как локальная `devices.platform` (§3.1.6) уже допускает `ios` | при РВ‑45 «да» — добавить `ios` в облачные поля и ссылку на App Store в `app_config/global` (§11.6); облачные коллекции в заморозку v8 не входят (E5_SCHEMA_FREEZE §1 п. 3) |
| С‑14 | design/DATASET §2.2 | «Телефон владельца» — iPhone 15 Pro, тогда как §2.1 и канон §1 знают только Android‑телефон | снимается решением РВ‑45 (PICKER_SPEC §2.4 п. 6): при «да» — оставить; при «нет» — заменить на Android‑телефон |

### 13.4 Технические вопросы для проверки [УТОЧНИТЬ]

1. Актуальные лимиты Firestore: устойчивая запись в документ, `get()/exists()` на запрос, кэширование повторных `get`.
2. Доступность бакета Cloud Storage и Identity Platform на Spark; условия тарифа Identity Platform.
3. Поддержка Cloud Functions (2nd gen) и нужных триггеров в `europe-west3`.
4. Имя claim второго фактора в ID‑токене Identity Platform для правил.
5. Наличие FTS5 в `sqlite3_flutter_libs`; обработка `ʻ` токенизатором `unicode61`.
6. SQLCipher для drift на Windows с закреплённой `sqlite3: 2.9.4`.
7. Реализация `flutter_secure_storage` на Windows (DPAPI).
8. FCM на Windows (вероятно недоступен) → для ПК бэк‑офиса только адаптивный опрос.
9. Офлайн‑режим выбранного фискального провайдера и законность отложенной фискализации (R7 §4.8).
10. API операторов ЭСФ и способ подписи (ЭЦП на ПК или в облаке).
11. Поведение MSIX с COM‑портами, RAW‑печатью и путём данных D‑020.
12. Германия в перечне 49 стран (R6 — «да», R7 — «не проверено»): проверить текст постановления на lex.uz.
13. Задание построения снимка раздела на Dart (AOT в Cloud Run job) — доступность, стоимость, доступ к Firestore и
    Storage из него (§4.9); запасной вариант — клиентский снимок (вариант C).
14. Выразимость эскиза правил §5.2 в языке правил Firestore: тернарный оператор, `List.concat`, карта «сущность →
    право», число различных `get()` в пакетной записи привязки (код, участник, организация, `entitlement`, коды серий)
    и в пакете регистрации режима S (`billing_plans/business`, его версия, `orgs`, подписка, `entitlement`).
15. Реализация X25519 + AES‑GCM для передачи `org_pin_key` (пакет `cryptography`) на Windows и Android.
16. `mobile_scanner` на iOS (спайк, РВ‑45): форматы EAN‑13/8, UPC‑A/E, Code128, QR, DataMatrix, непрерывный режим
    SCR‑SYS‑49, скорость на iPhone (§8.3); на Android — проверка на устройстве, которой нет и в линии 1.x.
17. HID‑сканер на iOS: приём символов без поля в фокусе, интервалы между символами по Bluetooth (порог
    `scan_hid_max_interval_ms`, ПР‑ПДБ‑08), скрытие экранной клавиатуры (§8.3, §8.6).
18. Печать на iOS: пакет BLE и модели чековых принтеров с BLE; классический Bluetooth — только у сертифицированных Apple
    моделей; PDF через `printing` (§8.3).
19. iOS‑сборка: FTS5 в `sqlite3_flutter_libs` (к п. 5); идентификатор установки после переустановки приложения (привязка
    AUTH‑10); Keychain через `flutter_secure_storage`; токен push APNs/FCM без FlutterFire (D‑026) (§2.1).
