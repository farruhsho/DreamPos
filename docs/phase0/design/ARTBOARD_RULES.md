# Правила артборда (.dc.html) для холста «DREAM DEV Universal POS & ERP — экраны»

Холст — Claude Design canvas. Каждый экран = один файл `.dc.html` (самодостаточная страница Design Component).
Полные правила формата: `ref/canvas/…` (craft.md, diagrams.md). Ниже — выжимка, которой ДОСТАТОЧНО.
Дизайн‑система — **Dream UI** (`ds/project/README.md`, раздел «Для макетов на Design-холсте» — обязателен к прочтению;
при расхождении с этим файлом прав README дизайн‑системы).

## Скелет (копировать дословно, менять содержимое)
```html
<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<title>Касса — продажа</title>
<script src="./support.js"></script>
<link rel="stylesheet" href="../ds/dreamui/tokens.css">
<link rel="stylesheet" href="../ds/dreamui/components/bundle.css">
</head>
<body>
<x-dc>
<helmet>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Onest:wght@400..700&family=IBM+Plex+Mono:wght@400;500;600&display=swap">
<style>
body{margin:0}
</style>
</helmet>
<div class="dd-screen" data-theme="{{theme}}">
  <svg xmlns="http://www.w3.org/2000/svg" style="display:none" aria-hidden="true">
    … только нужные <symbol id="i-…"> из ICON_SPRITE.html …
  </svg>
  … ЭКРАН (dd-app › dd-sidebar + dd-main › dd-topbar + dd-content; касса — dd-pos-app / dd-pos) …
</div>
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{"theme":{"editor":"enum","options":["light","dark"],"default":"light"},"$preview":{"width":1440,"height":900}}'>
class Component extends DCLogic {
  renderVals() { return { theme: this.props.theme ?? 'light' }; }
}
</script>
</body>
</html>
```
- `<script src="./support.js"></script>` — строка ДОСЛОВНО (рантайм холста). Пути к дизайн‑системе — относительные:
  файл в `project/<группа>/X.dc.html` → `../ds/dreamui/...` (одна `../` на каждую папку; `Main.dc.html` в корне — без `../`).
- Корень экрана — `<div class="dd-screen" data-theme="{{theme}}">`: он ровно в высоту кадра (100vh) и обрезает лишнее,
  прокручиваются области внутри (`dd-content`, каталог, строки чека). Длинная «плоская» страница без каркаса
  (печатная форма, отчёт, схема) — `dd-screen dd-screen--flow`. Высоту в `%` у корня не задавать.
- Каркасы: бэк‑офис `dd-app` › `dd-sidebar` + `dd-main` › `dd-topbar` + `dd-content`; таблица на всю высоту —
  `dd-content dd-content--fill` + `dd-card dd-fill` + `dd-table-wrap dd-table-wrap--fill`; планшет — `dd-app dd-app--rail`
  + `dd-sidebar--rail`; телефон — `dd-app dd-app--phone` + `dd-bottomnav`; касса — `dd-pos-app` › `dd-topbar` + `dd-pos`
  › `dd-pos__catalog` + `dd-pos__cart`. Каркасы уже нарисованы в `project/_shell/` — копируйте их разметку.
- `{{hole}}` — только точечный путь к значению из `renderVals()`, никаких выражений.
- Закрывать каждый не‑пустой элемент, все атрибуты в кавычках. Никакого `innerHTML`/`appendChild`, никаких
  `<iframe>/<object>/<embed>`, никаких глобальных обработчиков клавиш, никаких сетевых запросов кроме Google Fonts.
- **Пишите разметку буквально** (каждая строка таблицы, каждая плитка товара — литеральный HTML), НЕ используйте
  `<sc-for>`/`<sc-if>` в статичных экранах: так экран редактируется на холсте и корректно рендерится в локальной проверке.
  Исключение — интерактивный прототип (см. ниже).
- **Иконки** — спрайт Dream UI: общий набор из 62 символов в `ICON_SPRITE.html` (рядом с этим файлом). Скопируйте
  в скрытый `<svg>` в начале корня ТОЛЬКО нужные `<symbol>` и используйте `<svg class="dd-icon"><use href="#i-…"/></svg>`
  (`dd-icon--sm` 16, по умолчанию 20, `dd-icon--lg` 24, `dd-icon--xs` 14 только рядом с текстом 12 px). Нужной иконки нет —
  добавьте свой `<symbol id="i-…" viewBox="0 0 24 24">` в стиле Lucide (контуры, без заливки, 24×24) в тот же спрайт.
  Декоративные — `aria-hidden="true"`. Никаких эмодзи. Логотипа нет: название продукта — «DreamPOS» набором `dd-wordmark`.
- Доступность «как нарисовано»: настоящие `<button>`, `<a href>`, `<input>` + `<label>`; `aria-label` у кнопок‑иконок;
  контраст текста ≥ 4.5:1 (токены дизайн‑системы проверены).
- Стили: классы `dd-*` из `components/bundle.css` + стили типографики (`heading-1`, `body`, `kpi`, `pos-total`…) +
  переменные `var(--…)` из `tokens.css`. Инлайн `style="…"` — только для раскладки (flex/grid + gap по шкале `space-*`)
  и точечных правок через `var(--token)`. НЕ хардкодить hex‑цвета и произвольные px‑отступы.

## Размеры и тип артборда
- **Desktop‑страница** (бэк‑офис, касса на ПК, Console): «PAGE» — в записи холста `"expand":"fill"`, корень fluid
  (`dd-screen`, без px‑ширины). `$preview` 1440×900 по умолчанию; если важное содержимое страницы длиннее — увеличьте
  высоту `$preview` (до ~1400), чтобы основное было видно без внутренней прокрутки («лучше выше, чем обрезано»).
- **Планшет** (касса на Android‑планшете): `$preview` 1024×768, раскладка `dd-app--rail` / касса в планшетном варианте.
- **Телефон** (мобильный владелец, мобильная касса): `$preview` 390×844, `dd-app--phone` + `dd-bottomnav`.
  Без нарисованных статус‑бара и клавиатуры.
- **Диалог/шторка**: рисуйте поверх экрана‑подложки (`dd-scrim`, `dd-drawer`, `dd-sheet` позиционируются внутри
  `dd-screen`), подложка упрощённая, но узнаваемая — видно контекст.

## Содержание
- Реальные сценарии и правдоподобные данные Центральной Азии на русском: «Кроссовки Nike Air Max, 42, белый»,
  «iPhone 15 128GB, IMEI 35…», «Сахар, 1 кг», «Азиз Каримов», «Филиал Чиланзар»; суммы с узким неразрывным пробелом
  U+202F и словом «сум»: «1 250 000 сум»; даты «27 нояб. 2026». Без lorem ipsum, без выдуманной статистики рынка;
  цены тарифов DREAM DEV — `[ЦЕНА]`.
- Каждый экран отражает реальные данные и действия из COMPLETE_SCREEN_INVENTORY.md (ID экрана в `<title>` не нужен, но
  укажите его в манифесте). Состояния (загрузка/пусто/ошибка/офлайн/нет прав/лимит) — отдельные артборды, если значимы.
- Касса: максимум скорости — цели ≥56 px, видимые горячие клавиши (`<kbd>`), итог и «Оплатить» всегда на виду,
  минимум касаний.
- Не «бесконечные таблицы»: иерархия, карточки KPI, контекстные действия, боковые панели просмотра записи, фильтры‑чипы.
- Честность: экраны оборудования, фискализации и платёжных интеграций — это макеты; не пишите на них «проверено»,
  «сертифицировано» и т. п.

## Интерактивный прототип (только где поручено)
Один артборд с состоянием: `state` в классе, обработчики возвращаются из `renderVals()`, экраны в
`<sc-if value="{{ isPay }}" hint-placeholder-val="{{ false }}">`; списки в
`<sc-for list="{{ items }}" as="item" hint-placeholder-count="3">`; в записи холста `"is_interactive": true`.

## Самопроверка (обязательна)
После записи каждого файла отрендерите его:
`python -I <SP>/render.py <SP>/canvas <SP>/canvas_png <группа>/<файл>.dc.html` (и с `--dark`), посмотрите PNG (Read),
прочитайте `.console.txt` (переполнения, обрезанный текст). Некрасиво/тесно/съехало/плохая иерархия — переделайте и
повторите. Минимум один раунд правок на каждый экран.
