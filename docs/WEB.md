# DreamPOS в браузере (веб-версия)

Этот документ для того, кто собирает и выкладывает сайт, и для владельца.
Веб-версия — это **то же приложение DreamPOS**, собранное для браузера. Оно открывается
с сайта магазина по адресу `https://<сайт>/app/` (корень сайта — страница загрузки, она не
в этом репозитории). Данные хранятся **в браузере** и синхронизируются через облако так же,
как ещё одна касса (`docs/SYNC_SETUP.md`).

Статус: часть 1 (платформа: база в браузере, хранилища, одна вкладка, сборка, заголовки
хостинга) готова. Часть 2 (камера, фото накладной и распознавание, скрытие невозможных
функций с причиной, резервные копии как загрузки, баннер новой версии, адаптация для
телефона, iOS) — следующий этап; разделы ниже помечены, где что относится к части 2.

## 1. Как это устроено

| Что | Windows / Android | Браузер |
|---|---|---|
| База данных | файл `dreampos.sqlite` (drift + sqlite3 FFI) | drift на `sqlite3.wasm` в веб-воркере `drift_worker.js`; хранится в OPFS (Chrome, Edge, Safari 17+) или IndexedDB |
| Функции поиска (`like`/`lower`/`upper` для кириллицы) | `registerSqlFunctions` | те же: воркер **собирается из исходника** `tool/web/drift_worker.dart` (готовый воркер из релиза drift их не содержит — поиск «молоко» не нашёл бы «Молоко») |
| Отложенные чеки | `parked_carts.json` рядом с базой | `shared_preferences` (localStorage сайта), ключ `pos.parked_carts.v1` |
| Фото товаров | папка `product_photos` | IndexedDB `dreampos_files`, хранилище `photos` (ключ — id товара). В резервную копию браузера не входят |
| Журнал сбоев | `logs/crash.log` | localStorage `dreampos.crash`, до 256 КБ (старые строки удаляются) |
| Токен облака | DPAPI (Windows), открытым текстом (Android) | открытым текстом в базе браузера — как на Android (см. риски) |
| Восстановление копии | файл `<db>.restore` при запуске | копия кладётся в IndexedDB `restore`; при запуске старая база выгружается в `backups/before-restore` (не удаляется), удаляется, новая создаётся из копии |
| Автообновление | установщик (appcast) | нет: новая версия загружается при обновлении страницы |
| Ежедневная автокопия | папка Документы | нет (облачная синхронизация + ручная загрузка копии, часть 2) |

Код: условные импорты `dart.library.js_interop` (веб) / `dart:io` (Windows, Android):
`lib/core/platform/{platform_info,downloads,browser_storage,web_runtime,secret_store}.dart`,
`lib/core/db/{connection,web_db,web_db_ops}.dart`, `lib/app/bootstrap_db_{io,web}.dart`,
`lib/core/diagnostics/crash_log_{io,web}.dart`,
`lib/modules/m22_data/application/secret_scrub_file_{io,web}.dart`.
Поведение Windows и Android не менялось: их код перенесён в `*_io.dart` без изменений.

### 1.1 Схема базы и старая страница в кэше

Браузер не может прочитать версию базы до её открытия. Поэтому миграция сама отказывается
открывать базу более новой схемы (`NewerDatabaseException` в `onUpgrade`, схема не
трогается) и показывается экран «База создана более новой версией DreamPOS» с кнопкой
«Обновить страницу». Схема остаётся v7.

### 1.2 Одна вкладка

DreamPOS работает в одной вкладке браузера (Web Locks, замок `dreampos-main`): две вкладки
гоняли бы две синхронизации под одним номером кассы. Вторая вкладка показывает
«DreamPOS уже открыт в другой вкладке» и кнопку «Открыть здесь»; та вкладка, у которой
забрали работу, останавливается (база закрыта, синхронизация остановлена).

### 1.3 Браузер = отдельная касса

После «Подключиться к существующему магазину» браузер становится ещё одной кассой со своим
номером. **Очистка данных сайта** в браузере = эта касса пропала; её данные остаются только
в облаке и на других кассах. Поэтому веб-кассу надо подключать к облаку.

## 2. Сборка

Нужен `config/env.prod.json` (в git его нет, см. `config/env.example.json`).

```
dart run tool/build_web.dart
```

Скрипт (`tool/build_web.dart`, параметры `--env`, `--base-href`, по умолчанию
`config/env.prod.json` и `/app/`):

1. собирает воркер: `dart compile js -O4 tool/web/drift_worker.dart -o web/drift_worker.js`
   (файл в `.gitignore`, собирается при каждой сборке);
2. `flutter build web --release --base-href /app/ --no-web-resources-cdn --pwa-strategy none --dart-define-from-file=<env>`;
3. копирует языковые данные OCR из `android/app/src/main/assets/tessdata` в `build/web/tessdata`
   (в git они не дублируются);
4. удаляет пустой service worker (наш `web/flutter_bootstrap.js` его не регистрирует);
5. проверяет, что все нужные файлы на месте, и печатает адреса CDN, оставшиеся в сборке.
   В файлах запуска (`index.html`, `flutter_bootstrap.js`, `drift_worker.js`) их быть не
   должно — иначе сборка падает. В `main.dart.js` и в tesseract.js остаются адреса по
   умолчанию тех путей кода, которые приложение не вызывает (плагин tesseract_ocr для веба,
   zxing в mobile_scanner, шрифты Google по умолчанию — переопределены
   `fontFallbackBaseUrl`, движок CanvasKit — локальный).

**Git Bash:** если запускать `flutter build web` вручную, путь `/app/` Git Bash превращает
в `C:/Program Files/Git/app/`. Нужен `MSYS_NO_PATHCONV=1 flutter build web …`.
`dart run tool/build_web.dart` этого не требует.

Размер: `build/web` ≈ 62 МБ на диске (из них языковые данные OCR 16 МБ и варианты
CanvasKit/skwasm, которые не загружаются), `main.dart.js` ≈ 9,3 МБ. При первом открытии
браузер скачивает ≈ 6–7 МБ сжатыми (main.dart.js, canvaskit, шрифты, sqlite3.wasm,
воркер); OCR и сканер загружаются только при первом использовании.

## 3. Выкладка (делает ведущий)

1. `build/web/*` → в папку `app/` публичной папки хостинга сайта (рядом со страницей загрузки).
2. Правила из `firebase/hosting_web.json` (`headers`) добавить в раздел `hosting` файла
   `firebase.json` сайта. Переписывание на `index.html` **не нужно**: адреса вида
   `/app/#/pos`, а отсутствующий файл должен отдавать 404.
3. После выкладки проверить: `curl -I https://<сайт>/app/` — есть
   `Cross-Origin-Opener-Policy: same-origin` и `Cross-Origin-Embedder-Policy: require-corp`,
   `Cache-Control: no-cache`; `curl -I https://<сайт>/app/sqlite3.wasm` —
   `Content-Type: application/wasm`; `…/app/vendor/tesseract/6.0.1/worker.min.js` —
   `Cache-Control: public, max-age=31536000, immutable`.

Заголовки:

- **COOP/COEP** только на `/app/**`: страница становится cross-origin isolated, и drift
  хранит базу в OPFS (быстрее и надёжнее). Без них Chrome/Edge работают через IndexedDB
  (проверено), это тоже рабочий режим. Страницу загрузки они не затрагивают.
  Запросы к Google (Firestore, вход, обновление токена) — CORS, с COEP совместимы
  (проверено: `Access-Control-Allow-Origin` возвращается, заголовок `Date` открыт).
- **Кэш:** файлы Flutter без хешей в имени → `no-cache` (проверка ETag при каждой загрузке,
  новая версия видна после обновления страницы). `vendor/` с версией в пути → год,
  `immutable`. `tessdata/` → 7 дней.
- CSP не задан (Flutter нужен `wasm-unsafe-eval`, печать вставляет встроенный скрипт) —
  отдельная задача.
- Ключ API Firebase сейчас не ограничен по сайтам. Если владелец ограничит его по HTTP
  referrer, нужно добавить домены сайта (`*.web.app`, `*.firebaseapp.com`).

## 4. Проверка на компьютере

Локальный сервер с теми же заголовками и `build/web` под `/app/`, затем Chrome/Edge:

- первая настройка магазина, вход по PIN, товар, поиск «молоко» находит «Молоко Домик 1л»,
  открытие смены, касса;
- обновление страницы: магазин, товар, смена на месте (OPFS `drift_db`);
- вторая вкладка → «DreamPOS уже открыт в другой вкладке» → «Открыть здесь» → первая
  вкладка «DreamPOS открыт в другой вкладке»;
- без COOP/COEP: режим `sharedIndexedDb`, тоже работает.

Встроенный браузер приложения Claude не годится для проверки: в нём запросы из
SharedWorker не проходят (`Failed to fetch`), из-за чего база не открывается. В обычном
Chrome такого нет.

## 5. Загруженные файлы (с согласия владельца)

Все файлы лежат на сайте, с CDN ничего не загружается.

| Файл в `web/` | Версия | Источник | sha256 |
|---|---|---|---|
| `sqlite3.wasm` (730 989 Б) | sqlite3 2.9.4 (как в pubspec.lock) | https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-2.9.4/sqlite3.wasm | `922a76b182b6af69b030c8e2fdd3283ecc8e827248b20e4b1f3f3db170b52117` |
| — (только для сравнения, не используется) `drift_worker.js` (355 298 Б) | drift 2.31.0 | https://github.com/simolus3/drift/releases/download/drift-2.31.0/drift_worker.js | `f0a9b87085f732fd7b6ee7eb34d3858c556f05d221eb1febfc443649cd365752` |
| `vendor/tesseract/6.0.1/tesseract.min.js` (62 961 Б) | tesseract.js 6.0.1 | https://registry.npmjs.org/tesseract.js/-/tesseract.js-6.0.1.tgz (`package/dist/`) | `10fff78484067759c43028a02a72d76d0b90eb17302bb23b58a9ec5410bc928b` |
| `vendor/tesseract/6.0.1/worker.min.js` (111 162 Б) | tesseract.js 6.0.1 | там же | `38645599043239c0eb6db08a6504a92dcdc292200535f3e9339cd77c4443b842` |
| `vendor/tesseract-core/6.0.0/tesseract-core-lstm.wasm.js` (3 954 181 Б) | tesseract.js-core 6.0.0 (tesseract.js 6.0.1 требует `^6.0.0`) | https://registry.npmjs.org/tesseract.js-core/-/tesseract.js-core-6.0.0.tgz | `775a35df6f2ae100e02609443e6bd5cafcd07983dd6175454ca4a432a7730687` |
| `vendor/tesseract-core/6.0.0/tesseract-core-simd-lstm.wasm.js` (3 954 569 Б) | tesseract.js-core 6.0.0 | там же | `9d7c43fb206dc9f48475228b46bf35f888fa9e6259da2e67d5a75c77049f2dc7` |

Архивы npm: `tesseract.js-6.0.1.tgz` sha256 `4a208f2560a527ea9fc339ba2fdf125c13bca6638c194a149379601a1418d0ed`,
`tesseract.js-core-6.0.0.tgz` sha256 `197b53b6bc42b7270c99b079e438992096d71a2b9b8237c6349491bd22fbd5a0`.
Лицензии лежат рядом с файлами (Apache-2.0). Нужны только LSTM-варианты ядра: мы
распознаём режимом LSTM (tessdata_fast), tesseract.js сам выбирает SIMD или обычный.
Версии tesseract.js и ядра должны совпадать попарно — менять только вместе.

Языковые данные OCR (rus, eng, uzb, uzb_cyrl) — те же `.traineddata`, что в Android
(`android/app/src/main/assets/tessdata`), копируются при сборке.

**Не загружено, нужно согласие владельца:** zxing-wasm 3.1.6 (`index.js` 37 951 Б и
`zxing_reader.wasm` 946 860 Б) — распознавание штрихкодов камерой в браузерах без
встроенного `BarcodeDetector` (Chrome/Edge на Windows, Safari на iPhone, Firefox). Без
них там будет ручной ввод кода (часть 2).

## 6. Риски

1. **Хранилище браузера — ненадёжное место для единственной копии.** Safari на iPhone
   удаляет данные сайта, если его не открывали 7 дней (кроме добавленного «На экран
   Домой»); любой браузер может удалить данные при нехватке места; «Очистить данные сайта»
   стирает кассу. Меры: приложение просит у браузера постоянное хранилище
   (`navigator.storage.persist()`), веб-кассу подключать к облаку, ручная копия (часть 2),
   на iPhone — «На экран Домой».
2. **Токен облака открытым текстом** в базе браузера (как на Android). На общем компьютере
   или при XSS аккаунт облака доступен — на чужих компьютерах выходить из облака.
3. **Две вкладки** — закрыто замком (1.2). Браузеры без Web Locks (Safari < 15.4) замка не
   имеют.
4. **Целые и дробные числа в браузере** не различаются: количество 2.0 уходит в облако как
   `2`. Проверено: синхронизация не сравнивает текст, приёмник приводит к типу столбца,
   SQLite REAL хранит 2.0.
5. **COOP/COEP** заблокируют любые чужие ресурсы, если их когда-нибудь добавить на `/app/`.
6. **Устаревшая вкладка** после выкладки работает на старой версии до обновления страницы;
   более новую базу она не испортит (1.1). Баннер «Доступна новая версия» — часть 2.
7. **Первая загрузка** ≈ 6–7 МБ — на слабом мобильном интернете 10–20 секунд.
8. **Проверка:** код для браузера не запускается в обычных тестах (`flutter test` идёт на
   VM); чистая логика вынесена и покрыта тестами, остальное проверяется вручную в Chrome,
   Edge и Safari на iPhone.
