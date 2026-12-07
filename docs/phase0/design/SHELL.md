# Каркасы DreamPOS и DREAM DEV Console — `_shell/`

Назначение: единые оболочки всех артбордов холста. **Копируйте разметку буквально** — меняйте только активный пункт
меню, хлебные крошки, заголовок страницы и содержимое слота. Всё нарисовано классами `dd-*` из `components/bundle.css`;
то, чего в Dream UI нет (раскрывающиеся группы меню, сессия в подвале меню, полоса кассы, подсказки клавиш), — в одном
блоке `sh-*` (§0.2), только через токены. Связанные документы: `ARTBOARD_RULES.md` (формат файла), `ds/project/README.md`
(Dream UI), `CANON.md` §1, §2, §17–§19, `COMPLETE_SCREEN_INVENTORY.md` §2 (карта навигации), §3.3 (клавиши), §4 (SYS‑01…15).
Дата: 27 нояб. 2026.

## 0. Как пользоваться

### 0.1 Шаблоны (отрендерены в светлой и тёмной теме)

| Файл | Что это | Размер | Экраны |
|---|---|---|---|
| `_shell/shell-backoffice.dc.html` | Бэк‑офис, десктоп: меню 248 px, верхняя строка, страница‑список «Каталог товаров» со слотом таблицы | PAGE 1440×900 | SCR‑SYS‑01, SYS‑02, CAT‑01 (каркас) |
| `_shell/shell-backoffice-rail.dc.html` | Бэк‑офис, планшет: rail 64 px + всплывающее меню группы | 1024×768 | SCR‑SYS‑01 (rail), SYS‑02 |
| `_shell/shell-backoffice-phone.dc.html` | Бэк‑офис на телефоне: верхняя строка с «бургером» + меню‑шторка | 390×844 | SCR‑SYS‑01 (P) |
| `_shell/shell-pos.dc.html` | Касса на ПК: полоса кассы, каталог, чек 420 px, подсказки клавиш | PAGE 1440×900 | SCR‑POS‑01, POS‑09, POS‑56 (каркас) |
| `_shell/shell-pos-tablet.dc.html` | Касса на Android‑планшете (альбом), состояние «офлайн» | 1024×768 | SCR‑POS‑01 (T), POS‑54 (индикатор) |
| `_shell/shell-console.dc.html` | DREAM DEV Console: тёмное меню, метка PROD, реестр организаций | PAGE 1440×900 | SCR‑ADM‑03 (каркас) |
| `_shell/shell-mobile.dc.html` | Владелец на телефоне: нижняя навигация, «Сводка» | 390×844 | SCR‑MOB‑09, MOB‑01 (каркас) |

Самый быстрый путь: скопируйте подходящий файл целиком в свою папку, поправьте пути (`../ds/dreamui/…` — для любой
папки первого уровня), активный пункт меню, крошки, `<title>` и замените содержимое слота (`<!-- СЛОТ СОДЕРЖИМОГО -->`).
Спрайт иконок после правок пересоберите: в скрытом `<svg>` должны остаться ровно те `<symbol>`, что используются.

### 0.2 Блок стилей `sh-*` (вставить в `<helmet><style>` сразу после `body{margin:0}`)
Блок одинаков во всех файлах `_shell/`. Ничего в нём не меняйте; если не хватает — пишите свой класс рядом, только на токенах.

```css
/* SH:BEGIN — Dream UI · shell additions v1 (_shell/SHELL.md §0). Tokens only. Copy this whole block into <helmet><style>. */
/* sidebar: organization switcher, expandable groups, session row */
.sh-org{width:100%;min-height:var(--touch-min);padding:var(--space-4) var(--space-8) var(--space-4) var(--space-6);border:1px solid var(--border-default);background:var(--surface);box-shadow:var(--shadow-xs)}
.sh-org:hover{background:var(--surface);border-color:var(--border-strong)}
.sh-org>span:nth-child(2){flex:1 1 auto;min-width:0}
.sh-org .dd-switcher__org,.sh-org .dd-switcher__branch{overflow:hidden;text-overflow:ellipsis}
.dd-nav-item[aria-expanded="true"]{color:var(--text-primary)}
.sh-chev{width:var(--icon-sm);height:var(--icon-sm);color:var(--text-tertiary)}
.sh-subnav{display:flex;flex-direction:column;gap:0;margin:var(--space-2) 0 var(--space-4) calc(var(--space-8) + var(--icon-md) / 2);padding-left:var(--space-6);border-left:1px solid var(--border-default)}
.sh-subnav .dd-nav-item{height:var(--control-sm);padding:0 var(--space-8) 0 var(--space-16);font-weight:400}
.sh-subnav .dd-nav-item--active{font-weight:500}
.sh-session{display:flex;align-items:center;gap:var(--space-8);padding:var(--space-4) var(--space-4) 0 var(--space-8)}
.dd-sidebar__footer>.dd-nav-item{height:var(--control-sm)}
.sh-session__text{display:flex;flex-direction:column;flex:1 1 auto;min-width:0}
.sh-session__name{font-size:13px;line-height:18px;font-weight:500;color:var(--text-primary);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.sh-session__meta{font-size:12px;line-height:16px;color:var(--text-tertiary);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.sh-touch .dd-nav-item,.sh-touch .sh-subnav .dd-nav-item{height:var(--touch-min)}
/* topbar */
.sh-vsep{flex:none;width:1px;height:var(--space-24);background:var(--border-default)}
.sh-count{position:absolute;top:calc(var(--space-2) * -1);right:calc(var(--space-2) * -1);box-shadow:0 0 0 2px var(--surface);pointer-events:none}
.dd-topbar .dd-breadcrumbs{margin:0;min-width:0;white-space:nowrap}
.sh-crumb-current{color:var(--text-primary);font-weight:500}
.dd-search-trigger>span:first-of-type{min-width:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.sh-title{font-size:15px;line-height:22px;font-weight:600;color:var(--text-primary);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;min-width:0}
/* page */
.sh-page{display:flex;flex-direction:column;gap:var(--space-24)}
.sh-page-head{display:flex;flex-direction:column;gap:var(--space-16)}
.sh-page-head .dd-page-header{margin:0}
.sh-content-wide{padding:var(--space-32) var(--space-40)}
/* POS frame */
.sh-pos-bar{height:var(--control-pos-lg);padding:0 var(--space-12) 0 var(--space-16)}
.sh-reg{display:flex;align-items:center;gap:var(--space-12);min-width:0}
.sh-reg__icon{display:inline-flex;align-items:center;justify-content:center;width:var(--avatar-lg);height:var(--avatar-lg);flex:none;border-radius:var(--radius-md);background:var(--primary-subtle);color:var(--primary-text)}
.sh-reg__title{display:block;font-size:16px;line-height:24px;font-weight:600;color:var(--text-primary);white-space:nowrap}
.sh-reg__meta{display:block;font-size:13px;line-height:18px;color:var(--text-tertiary);white-space:nowrap}
.sh-clock{display:flex;flex-direction:column;align-items:flex-end;font-variant-numeric:tabular-nums}
.sh-clock__time{font-size:16px;line-height:24px;font-weight:600;color:var(--text-primary)}
.sh-clock__date{font-size:12px;line-height:16px;color:var(--text-tertiary);white-space:nowrap}
.sh-cashier{min-height:var(--touch-pos);height:var(--touch-pos);padding:0 var(--space-12) 0 var(--space-6)}
.sh-catalog{padding:0;gap:0;overflow:hidden}
.sh-catalog__tools{display:flex;flex-direction:column;gap:var(--space-12);padding:var(--space-16) var(--space-16) var(--space-8)}
.sh-catalog__scroll{flex:1 1 auto;min-height:0;overflow:auto;padding:var(--space-8) var(--space-16) var(--space-16)}
.sh-hints{display:flex;align-items:center;gap:var(--space-6) var(--space-20);flex-wrap:wrap;padding:var(--space-8) var(--space-16);border-top:1px solid var(--border-default);background:var(--surface-2);font-size:13px;line-height:18px;color:var(--text-secondary)}
.sh-hints>span{display:inline-flex;align-items:center;gap:var(--space-6);white-space:nowrap}
.sh-cart-meta{display:block;font-size:14px;line-height:20px;color:var(--text-tertiary);white-space:nowrap}
.sh-cart-customer{padding:var(--space-12) var(--space-20);border-bottom:1px solid var(--border-subtle)}
.sh-cart-customer .dd-customer-chip{width:100%}
.sh-cart-actions{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:var(--space-8)}
/* phone */
.sh-phone-bar{padding:0 var(--space-8) 0 var(--space-12);gap:var(--space-4)}
.dd-bottomnav__item{position:relative}
.sh-tabcount{position:absolute;top:var(--space-6);left:calc(50% + var(--space-4));box-shadow:0 0 0 2px var(--surface)}
.sh-drawer-left{left:0;right:auto;width:calc(100% - var(--space-48));border-left:0;border-right:1px solid var(--border-default)}
.sh-drawer-left>.dd-sidebar{width:100%;border-right:0;background:var(--surface-overlay)}
/* SH:END */
```

### 0.3 Иконки, которых не было в наборе из 62 (стиль Lucide, контур 24×24)
Добавлены для меню и оболочек. Копируйте только нужные `<symbol>` в скрытый спрайт.

| id | Где |
|---|---|
| `i-warehouse` | Склад (меню, вкладка «Склад» владельца) |
| `i-shopping-bag` | Закупки |
| `i-id-card` | Персонал (бэк‑офис и Console) |
| `i-wrench` | Сервис |
| `i-store` | Филиал (переключатель филиала) |
| `i-building` | Организации (Console) |
| `i-shield-check` | Согласования (верхняя строка, вкладка владельца) |
| `i-help-circle` | Помощь |
| `i-panel-left-close` | Свернуть меню (пара к `i-panel-left-open`) |
| `i-layers` | «Все филиалы» |
| `i-star` | Избранное в кассе |
| `i-columns` | Колонки таблицы |
| `i-keyboard` | Горячие клавиши |
| `i-log-out` | Выйти |
| `i-external-link` | Внешняя ссылка |
| `i-repeat`, `i-tag`, `i-toggle-right`, `i-file-text`, `i-trending-up`, `i-trending-down`, `i-life-buoy`, `i-megaphone`, `i-activity`, `i-history` | Меню Console: Подписки, Тарифы, Модули и флаги, Платежи и счета, Доходы, Отток, Поддержка, Объявления, Мониторинг, Журнал |

```html
<symbol id="i-warehouse" viewBox="0 0 24 24"><path d="M18 21V10a1 1 0 0 0-1-1H7a1 1 0 0 0-1 1v11"/><path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 1.13-1.8l7.95-3.98a2 2 0 0 1 1.84 0l7.95 3.98A2 2 0 0 1 22 8z"/><path d="M6 13h12"/><path d="M6 17h12"/></symbol>
<symbol id="i-shopping-bag" viewBox="0 0 24 24"><path d="M6 2 3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4Z"/><path d="M3 6h18"/><path d="M16 10a4 4 0 0 1-8 0"/></symbol>
<symbol id="i-id-card" viewBox="0 0 24 24"><path d="M16 10h2"/><path d="M16 14h2"/><path d="M6.17 15a3 3 0 0 1 5.66 0"/><circle cx="9" cy="11" r="2"/><rect width="20" height="14" x="2" y="5" rx="2"/></symbol>
<symbol id="i-wrench" viewBox="0 0 24 24"><path d="M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z"/></symbol>
<symbol id="i-help-circle" viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/><path d="M9.09 9a3 3 0 0 1 5.83 1c0 2-3 3-3 3"/><path d="M12 17h.01"/></symbol>
<symbol id="i-store" viewBox="0 0 24 24"><path d="m2 7 4.41-4.41A2 2 0 0 1 7.83 2h8.34a2 2 0 0 1 1.42.59L22 7"/><path d="M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8"/><path d="M15 22v-4a2 2 0 0 0-2-2h-2a2 2 0 0 0-2 2v4"/><path d="M2 7h20"/><path d="M22 7v3a2 2 0 0 1-2 2 2.7 2.7 0 0 1-1.59-.63.7.7 0 0 0-.82 0A2.7 2.7 0 0 1 16 12a2.7 2.7 0 0 1-1.59-.63.7.7 0 0 0-.82 0A2.7 2.7 0 0 1 12 12a2.7 2.7 0 0 1-1.59-.63.7.7 0 0 0-.82 0A2.7 2.7 0 0 1 8 12a2.7 2.7 0 0 1-1.59-.63.7.7 0 0 0-.82 0A2.7 2.7 0 0 1 4 12a2 2 0 0 1-2-2V7"/></symbol>
<symbol id="i-building" viewBox="0 0 24 24"><path d="M6 22V4a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2v18Z"/><path d="M6 12H4a2 2 0 0 0-2 2v6a2 2 0 0 0 2 2h2"/><path d="M18 9h2a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-2"/><path d="M10 6h4"/><path d="M10 10h4"/><path d="M10 14h4"/><path d="M10 18h4"/></symbol>
<symbol id="i-shield-check" viewBox="0 0 24 24"><path d="M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z"/><path d="m9 12 2 2 4-4"/></symbol>
<symbol id="i-panel-left-close" viewBox="0 0 24 24"><rect width="18" height="18" x="3" y="3" rx="2"/><path d="M9 3v18"/><path d="m16 15-3-3 3-3"/></symbol>
<symbol id="i-star" viewBox="0 0 24 24"><path d="M11.53 2.3a.53.53 0 0 1 .95 0l2.31 4.68a2.12 2.12 0 0 0 1.6 1.16l5.16.76a.53.53 0 0 1 .3.9l-3.74 3.64a2.12 2.12 0 0 0-.61 1.88l.88 5.14a.53.53 0 0 1-.77.56l-4.62-2.43a2.12 2.12 0 0 0-1.97 0L6.4 21.01a.53.53 0 0 1-.77-.56l.88-5.14a2.12 2.12 0 0 0-.61-1.88L2.16 9.8a.53.53 0 0 1 .3-.91l5.16-.75a2.12 2.12 0 0 0 1.6-1.16z"/></symbol>
<symbol id="i-columns" viewBox="0 0 24 24"><rect width="18" height="18" x="3" y="3" rx="2"/><path d="M9 3v18"/><path d="M15 3v18"/></symbol>
<symbol id="i-repeat" viewBox="0 0 24 24"><path d="m17 2 4 4-4 4"/><path d="M3 11v-1a4 4 0 0 1 4-4h14"/><path d="m7 22-4-4 4-4"/><path d="M21 13v1a4 4 0 0 1-4 4H3"/></symbol>
<symbol id="i-tag" viewBox="0 0 24 24"><path d="M12.59 2.59A2 2 0 0 0 11.17 2H4a2 2 0 0 0-2 2v7.17a2 2 0 0 0 .59 1.42l8.7 8.7a2.43 2.43 0 0 0 3.42 0l6.58-6.58a2.43 2.43 0 0 0 0-3.42z"/><circle cx="7.5" cy="7.5" r=".5"/></symbol>
<symbol id="i-toggle-right" viewBox="0 0 24 24"><rect width="20" height="12" x="2" y="6" rx="6"/><circle cx="16" cy="12" r="2"/></symbol>
<symbol id="i-file-text" viewBox="0 0 24 24"><path d="M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z"/><path d="M14 2v4a2 2 0 0 0 2 2h4"/><path d="M10 9H8"/><path d="M16 13H8"/><path d="M16 17H8"/></symbol>
<symbol id="i-trending-up" viewBox="0 0 24 24"><path d="M22 7 13.5 15.5 8.5 10.5 2 17"/><path d="M16 7h6v6"/></symbol>
<symbol id="i-trending-down" viewBox="0 0 24 24"><path d="M22 17 13.5 8.5 8.5 13.5 2 7"/><path d="M16 17h6v-6"/></symbol>
<symbol id="i-life-buoy" viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/><path d="m4.93 4.93 4.24 4.24"/><path d="m14.83 9.17 4.24-4.24"/><path d="m14.83 14.83 4.24 4.24"/><path d="m9.17 14.83-4.24 4.24"/><circle cx="12" cy="12" r="4"/></symbol>
<symbol id="i-megaphone" viewBox="0 0 24 24"><path d="m3 11 18-5v12L3 14v-3z"/><path d="M11.6 16.8a3 3 0 1 1-5.8-1.6"/></symbol>
<symbol id="i-activity" viewBox="0 0 24 24"><path d="M22 12h-2.48a2 2 0 0 0-1.93 1.46l-2.35 8.36a.25.25 0 0 1-.48 0L9.24 2.18a.25.25 0 0 0-.48 0l-2.35 8.36A2 2 0 0 1 4.49 12H2"/></symbol>
<symbol id="i-history" viewBox="0 0 24 24"><path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"/><path d="M3 3v5h5"/><path d="M12 7v5l4 2"/></symbol>
<symbol id="i-log-out" viewBox="0 0 24 24"><path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><path d="m16 17 5-5-5-5"/><path d="M21 12H9"/></symbol>
<symbol id="i-external-link" viewBox="0 0 24 24"><path d="M15 3h6v6"/><path d="M10 14 21 3"/><path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6"/></symbol>
<symbol id="i-layers" viewBox="0 0 24 24"><path d="M12.83 2.18a2 2 0 0 0-1.66 0L2.6 6.08a1 1 0 0 0 0 1.83l8.58 3.91a2 2 0 0 0 1.66 0l8.58-3.9a1 1 0 0 0 0-1.83z"/><path d="m2 12 8.58 3.91a2 2 0 0 0 1.66 0L21 12"/><path d="m2 17 8.58 3.91a2 2 0 0 0 1.66 0L21 17"/></symbol>
<symbol id="i-keyboard" viewBox="0 0 24 24"><rect width="20" height="16" x="2" y="4" rx="2"/><path d="M6 8h.01"/><path d="M10 8h.01"/><path d="M14 8h.01"/><path d="M18 8h.01"/><path d="M6 12h.01"/><path d="M10 12h.01"/><path d="M14 12h.01"/><path d="M18 12h.01"/><path d="M7 16h10"/></symbol>
```

### 0.4 Общий демо‑мир (используйте те же имена, чтобы экраны складывались в одну историю)
- Организация **Baraka Savdo** (аватар‑квадрат «BS»), тариф «Бизнес», 3 филиала: **Чиланзар**, **Юнусабад** (Ташкент), **Самарканд**.
  Склад филиала по умолчанию — «Торговый зал». Профиль — электроника и аксессуары (подходит для IMEI, гарантии, рассрочки).
- Кассы: **Касса A** (Чиланзар, Windows, смена A‑3 с 09:00, кассир **Дилноза Юсупова**), **Касса B** (Чиланзар, Android‑планшет,
  смена B‑7 с 10:00, кассир **Ойбек Назаров**). Номера чеков: `A‑000483`, `B‑000112`.
- Владелец **Азиз Каримов** (+998 90 123‑45‑67). Покупатели в примерах: Бахтиёр Рашидов, Нилуфар Тошпулатова,
  Бакыт Осмонов (+996 555 12‑34‑56), Айгерим Сапарова (+7 701 123‑45‑67); в каркасе планшета покупатель — Азиз Каримов.
- Console: **Тимур Рахимов**, администратор платформы; 1 284 организации (UZ, KG, KZ). Цены тарифов — `[ЦЕНА]`.
- «Сейчас» — **пт, 27 нояб. 2026, 14:32**. Суммы: U+202F между разрядами, U+00A0 перед «сум», минус U+2212.

### 0.5 Горячие клавиши кассы — принято по реестру (ПР‑201)
В реестре экранов (§3.3, существующий код) оплата — **F12**, а в таблице README Dream UI — F9. Каркас следует реестру,
потому что эти клавиши уже работают в кассе: **F2** поиск · **F3** проверка цены · **F4** покупатель · **F5** скидка на позицию
(Shift+F5 — на чек) · **F6** количество · **F7** возврат · **F8** отложить · **F9** отложенные · **F10** внесение/выплата ·
**F11** выдача заказа · **F12** / Ctrl+Enter оплата · **Shift F12** пречек · **Ctrl K** меню кассы · **Ctrl L** блокировка · **Ctrl /** все клавиши.
Бэк‑офис: **F1** открыть кассу, **Ctrl K** палитра команд, **Ctrl N** новый объект, **Ctrl /** справка.
> ⚠ Вопрос к Dream UI: таблицу клавиш README (F9 = оплатить, F7 = покупатель) нужно привести к ПР‑201.

---

## 1. Бэк‑офис (десктоп ≥ 1024 px)

### 1.1 Анатомия и размеры
```
┌────────────┬──────────────────────────────────────────────────────────────────────┐
│ МЕНЮ 248   │ ВЕРХНЯЯ СТРОКА 56: крошки · · · поиск · филиал · синхр. | согл. увед. ? аватар │
│ бренд      ├──────────────────────────────────────────────────────────────────────┤
│ организация│ КОНТЕНТ (прокрутка внутри)  поля 32/40 при ≥1440, 24 при 1024–1439       │
│ 11 разделов│   заголовок страницы + действия                                       │
│  └ пункты  │   вкладки (если есть)                                                 │
│            │   ──────────── слот: карточка‑таблица / сетка карточек / форма ─────── │
│ подвал:    │                                                                       │
│ синхр.     │                                                                       │
│ сессия     │                                                                       │
└────────────┴──────────────────────────────────────────────────────────────────────┘
```
- Корень: `dd-screen` › `dd-app` › `nav.dd-sidebar` + `div.dd-main` › `header.dd-topbar` + `main.dd-content`.
- Ширина содержимого — не больше `content-max` 1440 (`dd-content` уже ограничен). На артборде 1440 (брейкпоинт «широкий»)
  у `main` добавлен класс `sh-content-wide` (поля 32 сверху и 40 по бокам); на 1024–1439 — без него (поля 24).
- Ритм страницы (`sh-page`): шапка страницы → 24 → содержимое; между карточками 16, между секциями 32 (`dd-stack dd-gap-32`).
- Сетка: KPI — `dd-grid dd-grid--4` (на планшете `--2`), графики — `dd-grid--2`, карточки‑плитки — `dd-grid--auto`;
  формы — `dd-form` (≤ 720 px); просмотр записи — `dd-drawer` 480 px справа поверх страницы (не отдельная страница).
- Страница‑список: `main.dd-content.dd-content--fill` + `section.dd-card.dd-fill` › `dd-filterbar` + `dd-table-wrap--fill` +
  `dd-pagination` — таблица занимает остаток высоты, шапка таблицы липкая.

### 1.2 Боковое меню (SCR‑SYS‑01)
**Бренд.** `DreamPOS` набором `dd-wordmark` + «by Dream Dev»; справа — «Свернуть меню» (`i-panel-left-close`). Логотипа нет.

**Организация** — под брендом (`dd-switcher sh-org`): квадратный аватар с инициалами (`border-radius: var(--radius-sm)`),
название, «тариф · N филиалов», `i-chevrons-up-down`. Клик — SCR‑SYS‑03 (смена организации = смена файла базы, с
подтверждением). **Филиал** выбирается в верхней строке (§1.4): он меняется часто и влияет на все цифры страницы.

**Разделы** — ровно CANON §18, в этом порядке; иконка у раздела, у пунктов иконок нет:

| Раздел | Иконка | Пункты (маршрут `/app/…`) |
|---|---|---|
| Обзор | `i-dashboard` | — (`/app/dashboard`) |
| Продажи | `i-receipt-text` | Касса (`/pos`, F1) · Чеки · Возвраты · Заказы клиентов · Смены |
| Товары | `i-package` | Каталог · Цены и переоценка · Этикетки |
| Склад | `i-warehouse` | Остатки · Приходы · Перемещения · Инвентаризация · Списания |
| Закупки | `i-shopping-bag` | Заказы поставщикам · Поставщики · Возвраты поставщикам |
| Клиенты | `i-users` | Клиенты · Долги и рассрочки · Лояльность · Акции · Сертификаты |
| Финансы | `i-wallet` | Обзор · Счета и кассы · Операции · Переводы · Доходы и расходы · Валюты · Прибыли и убытки · ДДС · Налоги (SCR‑FIN‑22) |
| Персонал | `i-id-card` | Сотрудники · Роли и права · Табель и графики · Зарплата · Журнал действий |
| Аналитика | `i-chart` | — (каталог отчётов `/app/analytics`) |
| Сервис | `i-wrench` | Гарантия · Ремонт |
| Настройки | `i-settings` | — (`/app/settings`, разделы — внутри страницы) |

Правила:
- Раздел с пунктами — `<button class="dd-nav-item" aria-expanded>` с шевроном `sh-chev` (`i-chevron-right` свёрнут,
  `i-chevron-down` раскрыт). Раскрыт **один** раздел — тот, где текущая страница (аккордеон), поэтому меню из 11 разделов
  помещается в 900 px без прокрутки (требование SYS‑01), пока раскрытый раздел короткий. Самый длинный — «Финансы»,
  9 пунктов с «Налоги»: в кадре 900 px меню прокручивается внутри себя (UI_UX §5.4), как и ниже 900 px; подвал прижат
  вниз, активный пункт прокручивается в видимую область. Раскрытый раздел пишется `text-primary`.
- Пункты — `div.sh-subnav` › `a.dd-nav-item` (32 px вплотную, 14/400, линия‑направляющая `border-default` слева). Текущий пункт —
  `dd-nav-item--active` + `aria-current="page"` (заливка `primary-subtle`, текст `primary-text`). Подсвечивается только пункт,
  раздел — нет. Раздел без пунктов (Обзор, Аналитика, Настройки) сам получает `--active`.
- Счётчик — `dd-nav-item__count` справа (число, `aria-label` со смыслом): «Склад 2» — перемещения ждут приёмки,
  «Клиенты 7» — просроченные долги. Не больше двух‑трёх счётчиков в меню.
- Нет права — пункта нет (не серый). Модуль не в тарифе — пункт виден, справа `dd-badge` с тарифом
  (`<span class="dd-badge">Бизнес</span>`), ведёт на SCR‑SYS‑26. Только чтение (просрочка подписки) — `i-lock` вместо шеврона.
- Пункт «Касса» в «Продажах» запускает полноэкранную кассу; справа подсказка `<span class="dd-kbd">F1</span>`.

**Подвал** (`dd-sidebar__footer`): строка синхронизации (иконка цветом состояния + «Синхронизация» + время/очередь справа,
клик — SCR‑SYS‑08) и сессия: кто сейчас работает на этом устройстве (вход по PIN), кнопка `i-lock` «Заблокировать, Ctrl+L».
Аккаунт (профиль, язык, подписка, выход) — в аватаре верхней строки (§1.4).

```html
<nav class="dd-sidebar" aria-label="Главное меню">
  <div class="dd-sidebar__brand">
    <span class="dd-stack"><span class="dd-wordmark">DreamPOS</span><span class="dd-wordmark__by">by Dream Dev</span></span>
    <span class="dd-grow"></span>
    <button class="dd-icon-btn dd-icon-btn--sm" type="button" aria-label="Свернуть меню"><svg class="dd-icon"><use href="#i-panel-left-close"/></svg></button>
  </div>
  <button class="dd-switcher sh-org" type="button" aria-haspopup="menu" aria-label="Организация Baraka Savdo, сменить организацию">
    <span class="dd-avatar dd-avatar--sm dd-avatar--neutral" style="border-radius: var(--radius-sm);">BS</span>
    <span><span class="dd-switcher__org">Baraka Savdo</span><span class="dd-switcher__branch">Бизнес · 3 филиала</span></span>
    <svg class="dd-icon" aria-hidden="true"><use href="#i-chevrons-up-down"/></svg>
  </button>

  <div class="dd-sidebar__section" style="margin-top: var(--space-8);">
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-dashboard"/></svg><span class="dd-nav-item__label">Обзор</span></a>
    <button class="dd-nav-item" type="button" aria-expanded="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-receipt-text"/></svg><span class="dd-nav-item__label">Продажи</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
    <button class="dd-nav-item" type="button" aria-expanded="true" aria-controls="nav-goods"><svg class="dd-icon" aria-hidden="true"><use href="#i-package"/></svg><span class="dd-nav-item__label">Товары</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-down"/></svg></button>
    <div class="sh-subnav" id="nav-goods">
      <a class="dd-nav-item dd-nav-item--active" href="#" aria-current="page"><span class="dd-nav-item__label">Каталог</span></a>
      <a class="dd-nav-item" href="#"><span class="dd-nav-item__label">Цены и переоценка</span></a>
      <a class="dd-nav-item" href="#"><span class="dd-nav-item__label">Этикетки</span></a>
    </div>
    <button class="dd-nav-item" type="button" aria-expanded="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-warehouse"/></svg><span class="dd-nav-item__label">Склад</span><span class="dd-nav-item__count" aria-label="2 перемещения ждут приёмки">2</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
    <button class="dd-nav-item" type="button" aria-expanded="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-shopping-bag"/></svg><span class="dd-nav-item__label">Закупки</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
    <button class="dd-nav-item" type="button" aria-expanded="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-users"/></svg><span class="dd-nav-item__label">Клиенты</span><span class="dd-nav-item__count" aria-label="7 просроченных долгов">7</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
    <button class="dd-nav-item" type="button" aria-expanded="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-wallet"/></svg><span class="dd-nav-item__label">Финансы</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
    <button class="dd-nav-item" type="button" aria-expanded="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-id-card"/></svg><span class="dd-nav-item__label">Персонал</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-chart"/></svg><span class="dd-nav-item__label">Аналитика</span></a>
    <button class="dd-nav-item" type="button" aria-expanded="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-wrench"/></svg><span class="dd-nav-item__label">Сервис</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-settings"/></svg><span class="dd-nav-item__label">Настройки</span></a>
  </div>

  <div class="dd-sidebar__footer">
    <button class="dd-nav-item" type="button" aria-label="Синхронизация: всё отправлено в облако в 14:32. Открыть подробности">
      <svg class="dd-icon" aria-hidden="true" style="color: var(--success-text);"><use href="#i-cloud-check"/></svg><span class="dd-nav-item__label">Синхронизация</span><span class="dd-nav-item__count">14:32</span>
    </button>
    <div class="sh-session">
      <span class="dd-avatar">АК</span>
      <span class="sh-session__text"><span class="sh-session__name">Азиз Каримов</span><span class="sh-session__meta">Владелец</span></span>
      <button class="dd-icon-btn dd-icon-btn--sm" type="button" aria-label="Заблокировать, Ctrl+L"><svg class="dd-icon"><use href="#i-lock"/></svg></button>
    </div>
  </div>
</nav>
```

### 1.3 Свёрнутое меню — rail 64 px (планшет 600–1023 px, или по кнопке на десктопе)
`dd-app dd-app--rail` + `dd-sidebar dd-sidebar--rail`. Только иконки разделов (44×44, `aria-label` = название, тултип),
бренда и организации нет — на месте бренда «Развернуть меню» (`i-panel-left-open`). Раздел текущей страницы —
`dd-nav-item--active`. Нажатие на раздел с пунктами открывает **всплывающее меню** `dd-menu` справа от rail (пункты 44 px,
текущий — `dd-menu__item--active` + галочка). Организация и филиал на планшете объединяются в один `dd-switcher` слева в
верхней строке; поиск — `dd-search-trigger` без подсказки клавиш; цели в верхней строке — 44 px (`dd-icon-btn--lg`).

```html
<nav class="dd-sidebar dd-sidebar--rail" aria-label="Главное меню, свёрнуто">
  <div class="dd-sidebar__brand"><button class="dd-icon-btn dd-icon-btn--lg" type="button" aria-label="Развернуть меню"><svg class="dd-icon"><use href="#i-panel-left-open"/></svg></button></div>
  <a class="dd-nav-item" href="#" aria-label="Обзор"><svg class="dd-icon" aria-hidden="true"><use href="#i-dashboard"/></svg></a>
  <button class="dd-nav-item" type="button" aria-label="Продажи" aria-haspopup="menu"><svg class="dd-icon" aria-hidden="true"><use href="#i-receipt-text"/></svg></button>
  <button class="dd-nav-item" type="button" aria-label="Товары" aria-haspopup="menu"><svg class="dd-icon" aria-hidden="true"><use href="#i-package"/></svg></button>
  <button class="dd-nav-item dd-nav-item--active" type="button" aria-label="Склад" aria-haspopup="menu" aria-expanded="true"><svg class="dd-icon" aria-hidden="true"><use href="#i-warehouse"/></svg></button>
  <button class="dd-nav-item" type="button" aria-label="Закупки" aria-haspopup="menu"><svg class="dd-icon" aria-hidden="true"><use href="#i-shopping-bag"/></svg></button>
  <button class="dd-nav-item" type="button" aria-label="Клиенты" aria-haspopup="menu"><svg class="dd-icon" aria-hidden="true"><use href="#i-users"/></svg></button>
  <button class="dd-nav-item" type="button" aria-label="Финансы" aria-haspopup="menu"><svg class="dd-icon" aria-hidden="true"><use href="#i-wallet"/></svg></button>
  <button class="dd-nav-item" type="button" aria-label="Персонал" aria-haspopup="menu"><svg class="dd-icon" aria-hidden="true"><use href="#i-id-card"/></svg></button>
  <a class="dd-nav-item" href="#" aria-label="Аналитика"><svg class="dd-icon" aria-hidden="true"><use href="#i-chart"/></svg></a>
  <button class="dd-nav-item" type="button" aria-label="Сервис" aria-haspopup="menu"><svg class="dd-icon" aria-hidden="true"><use href="#i-wrench"/></svg></button>
  <a class="dd-nav-item" href="#" aria-label="Настройки"><svg class="dd-icon" aria-hidden="true"><use href="#i-settings"/></svg></a>
  <div class="dd-sidebar__footer">
    <button class="dd-nav-item" type="button" aria-label="Синхронизация: всё отправлено в 14:32"><svg class="dd-icon" aria-hidden="true" style="color: var(--success-text);"><use href="#i-cloud-check"/></svg></button>
  </div>
</nav>

<!-- верхняя строка на планшете -->
<header class="dd-topbar">
  <button class="dd-switcher" type="button" aria-haspopup="menu" aria-label="Baraka Savdo, филиал Чиланзар. Сменить">
    <span class="dd-avatar dd-avatar--neutral" style="border-radius: var(--radius-md);">BS</span>
    <span><span class="dd-switcher__org">Baraka Savdo</span><span class="dd-switcher__branch">Филиал Чиланзар</span></span>
    <svg class="dd-icon" aria-hidden="true"><use href="#i-chevrons-up-down"/></svg>
  </button>
  <span class="dd-topbar__spacer"></span>
  <button class="dd-search-trigger" type="button" aria-label="Поиск и команды"><svg class="dd-icon dd-icon--sm" aria-hidden="true"><use href="#i-search"/></svg><span>Поиск и команды</span></button>
  <span class="dd-sync dd-sync--pending" role="status"><svg class="dd-icon" aria-hidden="true"><use href="#i-refresh"/></svg>В очереди: 3</span>
  <button class="dd-icon-btn dd-icon-btn--lg" type="button" aria-label="Уведомления: 5 непрочитанных"><svg class="dd-icon" aria-hidden="true"><use href="#i-bell"/></svg><span class="dd-badge dd-badge--count dd-badge--primary-solid sh-count">5</span></button>
  <button class="dd-switcher" type="button" aria-haspopup="menu" aria-label="Профиль: Азиз Каримов" style="padding: 0 var(--space-4);"><span class="dd-avatar">АК</span></button>
</header>

<!-- ═══ FLYOUT группы «Склад» у rail (на месте вложенного меню) ═══ -->
<div class="dd-menu" role="menu" aria-label="Склад" style="position: absolute; left: calc(var(--rail-width) + var(--space-4)); top: calc(var(--space-12) + var(--touch-min) + var(--space-8) + 3 * (var(--touch-min) + var(--space-2)) - var(--space-4)); width: calc(var(--sidebar-width) - var(--space-8));">
  <div class="dd-menu__label">Склад</div>
  <a class="dd-menu__item dd-menu__item--active" href="#" role="menuitem" aria-current="page" style="min-height: var(--touch-min);">Остатки<svg class="dd-icon" aria-hidden="true" style="margin-left: auto; color: var(--primary-text);"><use href="#i-check"/></svg></a>
  <a class="dd-menu__item" href="#" role="menuitem" style="min-height: var(--touch-min);">Приходы</a>
  <a class="dd-menu__item" href="#" role="menuitem" style="min-height: var(--touch-min);">Перемещения<span class="dd-menu__kbd">2 ждут приёмки</span></a>
  <a class="dd-menu__item" href="#" role="menuitem" style="min-height: var(--touch-min);">Инвентаризация</a>
  <a class="dd-menu__item" href="#" role="menuitem" style="min-height: var(--touch-min);">Списания</a>
</div>
```

### 1.4 Верхняя строка (SCR‑SYS‑02)
Слева направо: **хлебные крошки** (раздел › страница › запись; последняя — `sh-crumb-current`, `aria-current="page"`) ·
пробел · **поиск** `dd-search-trigger` «Поиск и команды» Ctrl K (SCR‑SYS‑04) · **филиал** (`dd-btn--secondary` с `i-store`:
«Филиал Чиланзар ▾»; у владельца в режиме всех филиалов — `i-layers` «Все филиалы ▾») · **синхронизация** `dd-sync` ·
разделитель `sh-vsep` · **согласования** `i-shield-check` и **уведомления** `i-bell` со счётчиком `sh-count`
(`dd-badge--count dd-badge--primary-solid`, не красный) · **помощь** `i-help-circle` (SCR‑SYS‑10) · **аватар** — меню
аккаунта (SCR‑SYS‑09). Крупный заголовок страницы — не в строке, а в шапке страницы (§1.5).

```html
<header class="dd-topbar">
  <nav class="dd-breadcrumbs" aria-label="Вы здесь">
    <a href="#">Товары</a><svg class="dd-icon" aria-hidden="true"><use href="#i-chevron-right"/></svg><span class="sh-crumb-current" aria-current="page">Каталог</span>
  </nav>
  <span class="dd-topbar__spacer"></span>
  <button class="dd-search-trigger" type="button" aria-label="Поиск и команды, Ctrl+K"><svg class="dd-icon dd-icon--sm" aria-hidden="true"><use href="#i-search"/></svg><span>Поиск и команды</span><span class="dd-kbd">Ctrl</span><span class="dd-kbd">K</span></button>
  <button class="dd-btn dd-btn--secondary" type="button" aria-haspopup="menu" aria-label="Филиал: Чиланзар. Сменить филиал"><svg class="dd-icon" aria-hidden="true"><use href="#i-store"/></svg>Филиал Чиланзар<svg class="dd-icon" aria-hidden="true" style="color: var(--text-tertiary);"><use href="#i-chevron-down"/></svg></button>
  <span class="dd-sync dd-sync--synced" role="status"><svg class="dd-icon" aria-hidden="true"><use href="#i-cloud-check"/></svg>Синхронизировано</span>
  <span class="sh-vsep" aria-hidden="true"></span>
  <button class="dd-icon-btn" type="button" aria-label="Согласования: 3 ждут решения"><svg class="dd-icon" aria-hidden="true"><use href="#i-shield-check"/></svg><span class="dd-badge dd-badge--count dd-badge--primary-solid sh-count">3</span></button>
  <button class="dd-icon-btn" type="button" aria-label="Уведомления: 5 непрочитанных"><svg class="dd-icon" aria-hidden="true"><use href="#i-bell"/></svg><span class="dd-badge dd-badge--count dd-badge--primary-solid sh-count">5</span></button>
  <button class="dd-icon-btn" type="button" aria-label="Помощь и горячие клавиши"><svg class="dd-icon" aria-hidden="true"><use href="#i-help-circle"/></svg></button>
  <button class="dd-switcher" type="button" aria-haspopup="menu" aria-label="Профиль: Азиз Каримов" style="padding: 0 var(--space-4);"><span class="dd-avatar">АК</span></button>
</header>
```

Состояния синхронизации — всегда словами (одна из четырёх строк на месте `dd-sync`):
```html
<span class="dd-sync dd-sync--synced" role="status"><svg class="dd-icon" aria-hidden="true"><use href="#i-cloud-check"/></svg>Синхронизировано</span>
<span class="dd-sync dd-sync--pending" role="status"><svg class="dd-icon" aria-hidden="true"><use href="#i-refresh"/></svg>В очереди: 3</span>
<span class="dd-sync dd-sync--offline" role="status"><svg class="dd-icon" aria-hidden="true"><use href="#i-cloud-off"/></svg>Офлайн · 12 чеков ждут отправки</span>
<span class="dd-sync dd-sync--conflict" role="status"><svg class="dd-icon" aria-hidden="true"><use href="#i-alert-triangle"/></svg>Конфликт: 2</span>
```
При офлайне на страницах, где важна свежесть (дашборд, остатки других филиалов), под строкой —
`<div class="dd-banner dd-banner--offline dd-banner--strip">` (SCR‑SYS‑23); баннеры подписки и сеанса поддержки — так же,
полосой `dd-banner--strip` между `dd-topbar` и `dd-content`.

Выпадающие слои верхней строки (проверены рендером; `position: absolute` внутри `dd-screen`, верх —
`calc(var(--topbar-height) + var(--space-4))`, по горизонтали — под своей кнопкой). Меню филиала (SYS‑03, быстрый выбор),
поповер синхронизации (SYS‑08), меню аккаунта (SYS‑09):
```html
<!-- ═══ МЕНЮ ФИЛИАЛА (SCR-SYS-03, быстрый выбор) — под кнопкой «Филиал …»; left = x кнопки на вашем артборде ═══ -->
<div class="dd-menu" role="menu" aria-label="Филиал" style="position: absolute; top: calc(var(--topbar-height) + var(--space-4)); left: 855px; width: 300px;">
  <button class="dd-menu__item" type="button" role="menuitemradio" aria-checked="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-layers"/></svg>Все филиалы<span class="dd-menu__kbd">3 филиала</span></button>
  <div class="dd-menu__sep"></div>
  <button class="dd-menu__item" type="button" role="menuitemradio" aria-checked="true" style="padding-block: var(--space-6);"><svg class="dd-icon" aria-hidden="true"><use href="#i-store"/></svg><span class="dd-stack dd-grow"><span>Чиланзар</span><span class="caption dd-text-tertiary">Ташкент · синхр. 14:32</span></span><svg class="dd-icon" aria-hidden="true"><use href="#i-check"/></svg></button>
  <button class="dd-menu__item" type="button" role="menuitemradio" aria-checked="false" style="padding-block: var(--space-6);"><svg class="dd-icon" aria-hidden="true"><use href="#i-store"/></svg><span class="dd-stack dd-grow"><span>Юнусабад</span><span class="caption dd-text-tertiary">Ташкент · синхр. 14:31</span></span></button>
  <button class="dd-menu__item" type="button" role="menuitemradio" aria-checked="false" style="padding-block: var(--space-6);"><svg class="dd-icon" aria-hidden="true"><use href="#i-store"/></svg><span class="dd-stack dd-grow"><span>Самарканд</span><span class="caption" style="color: var(--warning-text);">Данные на 13:58</span></span></button>
  <div class="dd-menu__sep"></div>
  <a class="dd-menu__item" href="#" role="menuitem"><svg class="dd-icon" aria-hidden="true"><use href="#i-settings"/></svg>Филиалы и склады</a>
</div>

<!-- ═══ ПОПОВЕР СИНХРОНИЗАЦИИ (SCR-SYS-08) — под индикатором; left = x индикатора ═══ -->
<div class="dd-popover" role="dialog" aria-label="Синхронизация" style="position: absolute; top: calc(var(--topbar-height) + var(--space-4)); left: 890px; width: 320px;">
  <div class="dd-stack dd-gap-12">
    <div class="dd-row dd-gap-8"><svg class="dd-icon" aria-hidden="true" style="color: var(--success-text);"><use href="#i-cloud-check"/></svg><span class="heading-3">Всё отправлено в облако</span></div>
    <dl class="dd-dl">
      <dt class="dd-dl__term">Последний обмен</dt><dd class="dd-dl__desc dd-num">сегодня, 14:32</dd>
      <dt class="dd-dl__term">В очереди</dt><dd class="dd-dl__desc dd-num">0</dd>
      <dt class="dd-dl__term">Организация</dt><dd class="dd-dl__desc dd-num">14:32</dd>
      <dt class="dd-dl__term">Филиал Чиланзар</dt><dd class="dd-dl__desc dd-num">14:32</dd>
    </dl>
    <div class="dd-row dd-gap-8"><button class="dd-btn dd-btn--secondary dd-btn--sm" type="button"><svg class="dd-icon" aria-hidden="true"><use href="#i-refresh"/></svg>Синхронизировать</button><span class="dd-grow"></span><a class="dd-link body-sm" href="#">Подробнее</a></div>
  </div>
</div>

<!-- ═══ МЕНЮ ПРОФИЛЯ (SCR-SYS-09) — под аватаром, прижато вправо ═══ -->
<div class="dd-menu" role="menu" aria-label="Профиль" style="position: absolute; top: calc(var(--topbar-height) + var(--space-4)); right: var(--space-16); width: 280px;">
  <div class="dd-row dd-gap-12" style="padding: var(--space-8);"><span class="dd-avatar dd-avatar--lg">АК</span><span class="dd-stack" style="min-width: 0;"><span class="body-strong">Азиз Каримов</span><span class="caption dd-text-tertiary">Владелец · aziz@baraka.uz</span></span></div>
  <div class="dd-menu__sep"></div>
  <a class="dd-menu__item" href="#" role="menuitem"><svg class="dd-icon" aria-hidden="true"><use href="#i-user"/></svg>Профиль</a>
  <button class="dd-menu__item" type="button" role="menuitem"><svg class="dd-icon" aria-hidden="true"><use href="#i-lock"/></svg>Сменить PIN</button>
  <button class="dd-menu__item" type="button" role="menuitem"><svg class="dd-icon" aria-hidden="true"><use href="#i-settings"/></svg>Язык и тема<span class="dd-menu__kbd">Русский</span></button>
  <a class="dd-menu__item" href="#" role="menuitem"><svg class="dd-icon" aria-hidden="true"><use href="#i-wallet"/></svg>Подписка<span class="dd-menu__kbd">Бизнес</span></a>
  <button class="dd-menu__item" type="button" role="menuitem"><svg class="dd-icon" aria-hidden="true"><use href="#i-keyboard"/></svg>Горячие клавиши<span class="dd-menu__kbd">Ctrl /</span></button>
  <div class="dd-menu__sep"></div>
  <button class="dd-menu__item" type="button" role="menuitem"><svg class="dd-icon" aria-hidden="true"><use href="#i-lock"/></svg>Заблокировать<span class="dd-menu__kbd">Ctrl L</span></button>
  <button class="dd-menu__item dd-menu__item--danger" type="button" role="menuitem"><svg class="dd-icon" aria-hidden="true"><use href="#i-log-out"/></svg>Выйти из аккаунта</button>
</div>
```

### 1.5 Шапка страницы
`div.sh-page-head` › `div.dd-page-header` (+ `div.dd-tabs`, если у страницы есть разделы). Слева — `h1.dd-page-header__title`
(24/32) и `p.dd-page-header__subtitle` — **одна строка фактов** через « · » (объём, прайс, склад, период), а не описание
страницы. Справа `dd-page-header__actions`: вторичные (`dd-btn--secondary`, с иконкой) → «Ещё» (`dd-btn--icon`, `i-more-horizontal`,
туда — экспорт, печать, архив) → **одно** главное `dd-btn--primary` с подсказкой клавиши (`dd-btn__hint` «Ctrl N»).
Вкладки — `dd-tab` + `dd-tab__count`, активная — `dd-tab--active aria-selected="true"`. Страница записи: крошки в верхней
строке «Товары › Каталог › iPhone 15 128GB», в шапке — название записи, рядом `dd-pill` статуса.

```html
<main class="dd-content dd-content--fill sh-content-wide sh-page">
  <div class="sh-page-head">
    <div class="dd-page-header">
      <div>
        <h1 class="dd-page-header__title">Каталог товаров</h1>
        <p class="dd-page-header__subtitle">2 418 товаров и услуг · цены прайс‑листа «Розница» · остатки филиала Чиланзар</p>
      </div>
      <div class="dd-page-header__actions">
        <button class="dd-btn dd-btn--secondary" type="button"><svg class="dd-icon" aria-hidden="true"><use href="#i-upload"/></svg>Импорт</button>
        <button class="dd-btn dd-btn--secondary dd-btn--icon" type="button" aria-label="Ещё действия" aria-haspopup="menu"><svg class="dd-icon" aria-hidden="true"><use href="#i-more-horizontal"/></svg></button>
        <button class="dd-btn dd-btn--primary" type="button"><svg class="dd-icon" aria-hidden="true"><use href="#i-plus"/></svg>Новый товар<span class="dd-btn__hint">Ctrl N</span></button>
      </div>
    </div>
    <div class="dd-tabs" role="tablist" aria-label="Разделы каталога">
      <button class="dd-tab dd-tab--active" role="tab" aria-selected="true" type="button">Товары<span class="dd-tab__count">2 418</span></button>
      <button class="dd-tab" role="tab" aria-selected="false" type="button">Категории<span class="dd-tab__count">64</span></button>
      <button class="dd-tab" role="tab" aria-selected="false" type="button">Характеристики<span class="dd-tab__count">12</span></button>
      <button class="dd-tab" role="tab" aria-selected="false" type="button">Бренды<span class="dd-tab__count">38</span></button>
      <button class="dd-tab" role="tab" aria-selected="false" type="button">Единицы измерения</button>
    </div>
  </div>

  <section class="dd-card dd-fill" style="overflow: hidden;" aria-label="Список товаров">
    <div class="dd-filterbar">
      <label class="dd-input-group dd-input-group--sm dd-filterbar__search"><span class="dd-input-group__affix"><svg class="dd-icon" aria-hidden="true"><use href="#i-search"/></svg></span><input type="search" placeholder="Название, артикул, штрихкод, IMEI" aria-label="Поиск товаров"></label>
      <button class="dd-chip" type="button" aria-haspopup="listbox">Категория<svg class="dd-icon" aria-hidden="true"><use href="#i-chevron-down"/></svg></button>
      <button class="dd-chip" type="button" aria-haspopup="listbox">Бренд<svg class="dd-icon" aria-hidden="true"><use href="#i-chevron-down"/></svg></button>
      <span class="dd-chip dd-chip--active">Остаток: мало<button type="button" class="dd-chip__remove" aria-label="Убрать фильтр «Остаток: мало»"><svg class="dd-icon"><use href="#i-x"/></svg></button></span>
      <button class="dd-btn dd-btn--ghost dd-btn--sm" type="button"><svg class="dd-icon" aria-hidden="true"><use href="#i-filter"/></svg>Все фильтры</button>
      <span class="dd-grow"></span>
      <span class="dd-filterbar__summary">Найдено 86 из 2 418</span>
      <div class="dd-segmented" role="group" aria-label="Вид списка">
        <button class="dd-segmented__item dd-segmented__item--active" type="button" aria-pressed="true" aria-label="Таблица"><svg class="dd-icon" aria-hidden="true"><use href="#i-list"/></svg></button>
        <button class="dd-segmented__item" type="button" aria-pressed="false" aria-label="Плитки"><svg class="dd-icon" aria-hidden="true"><use href="#i-grid"/></svg></button>
      </div>
      <button class="dd-btn dd-btn--secondary dd-btn--sm dd-btn--icon" type="button" aria-label="Выгрузить в Excel"><svg class="dd-icon" aria-hidden="true"><use href="#i-download"/></svg></button>
    </div>

    <!-- СЛОТ СОДЕРЖИМОГО: замените скелетон строками своей таблицы / карточками -->
    <div class="dd-table-wrap dd-table-wrap--fill" aria-busy="true" aria-label="Загрузка товаров">
      <table class="dd-table">
        <thead>
          <tr>
            <th class="dd-table__check"><label class="dd-checkbox"><input type="checkbox" aria-label="Выбрать все"><span class="dd-checkbox__box"><svg class="dd-icon"><use href="#i-check"/></svg></span></label></th>
            <th class="dd-table__sort" aria-sort="ascending"><button type="button">Товар<svg class="dd-icon" aria-hidden="true"><use href="#i-arrow-up-down"/></svg></button></th>
            <th>Штрихкод</th>
            <th>Категория</th>
            <th class="dd-table__num">Цена, сум</th>
            <th class="dd-table__num">Себестоимость, сум</th>
            <th class="dd-table__num">Маржа</th>
            <th class="dd-table__num">Остаток</th>
            <th class="dd-table__actions"><span class="dd-sr-only">Действия</span></th>
          </tr>
        </thead>
        <tbody>
          <tr><td class="dd-table__check"><span class="dd-skeleton" style="width: 18px; height: 18px;"></span></td><td><span class="dd-skeleton dd-skeleton--text" style="width: 62%;"></span><span class="dd-skeleton dd-skeleton--text" style="width: 30%;"></span></td><td><span class="dd-skeleton dd-skeleton--text" style="width: 112px;"></span></td><td><span class="dd-skeleton dd-skeleton--text" style="width: 88px;"></span></td><td><span class="dd-skeleton dd-skeleton--text" style="width: 88px; margin-left: auto;"></span></td><td><span class="dd-skeleton dd-skeleton--text" style="width: 80px; margin-left: auto;"></span></td><td><span class="dd-skeleton dd-skeleton--text" style="width: 40px; margin-left: auto;"></span></td><td><span class="dd-skeleton dd-skeleton--text" style="width: 48px; margin-left: auto;"></span></td><td></td></tr>
          <tr><td class="dd-table__check"><span class="dd-skeleton" style="width: 18px; height: 18px;"></span></td><td><span class="dd-skeleton dd-skeleton--text" style="width: 48%;"></span><span class="dd-skeleton dd-skeleton--text" style="width: 24%;"></span></td><td><span class="dd-skeleton dd-skeleton--text" style="width: 112px;"></span></td><td><span class="dd-skeleton dd-skeleton--text" style="width: 64px;"></span></td><td><span class="dd-skeleton dd-skeleton--text" style="width: 72px; margin-left: auto;"></span></td><td><span class="dd-skeleton dd-skeleton--text" style="width: 64px; margin-left: auto;"></span></td><td><span class="dd-skeleton dd-skeleton--text" style="width: 40px; margin-left: auto;"></span></td><td><span class="dd-skeleton dd-skeleton--text" style="width: 32px; margin-left: auto;"></span></td><td></td></tr>
          <!-- … остальные строки таблицы … -->
        </tbody>
      </table>
    </div>
    <div class="dd-pagination">
      <span class="dd-num">1–50 из 86</span>
      <div class="dd-row dd-gap-4">
        <button class="dd-btn dd-btn--secondary dd-btn--sm" type="button" disabled><svg class="dd-icon" aria-hidden="true"><use href="#i-chevron-left"/></svg>Назад</button>
        <button class="dd-btn dd-btn--secondary dd-btn--sm" type="button">Вперёд<svg class="dd-icon" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
      </div>
    </div>
  </section>
</main>
```

### 1.6 Телефон (< 600 px): верхняя строка + меню‑шторка
`dd-app dd-app--phone` без нижней навигации (она — только у кабинета владельца, §5). Верхняя строка `sh-phone-bar`:
«Открыть меню» (`i-menu`, 44 px) · заголовок страницы `sh-title` · синхронизация — иконкой цвета состояния (офлайн — словом
`dd-sync--offline` «Офлайн») · поиск иконкой. Шторка: `dd-scrim` + `div.dd-drawer.sh-drawer-left` с тем же
`nav.dd-sidebar`, что на десктопе, но с классом `sh-touch` (пункты 44 px); в шторке переключатель показывает организацию и
**филиал**; вместо «Свернуть» — «Закрыть меню» (`i-x`). Таблицы → `dd-list`, фильтры → кнопка «Фильтры · N» и лист `dd-sheet`.

```html
<header class="dd-topbar sh-phone-bar">
  <button class="dd-icon-btn dd-icon-btn--lg" type="button" aria-label="Открыть меню" aria-expanded="true" aria-controls="drawer-nav"><svg class="dd-icon" aria-hidden="true"><use href="#i-menu"/></svg></button>
  <span class="sh-title">Каталог товаров</span>
  <span class="dd-topbar__spacer"></span>
  <button class="dd-icon-btn dd-icon-btn--lg" type="button" aria-label="Синхронизировано в 14:32"><svg class="dd-icon" aria-hidden="true" style="color: var(--success-text);"><use href="#i-cloud-check"/></svg></button>
  <button class="dd-icon-btn dd-icon-btn--lg" type="button" aria-label="Поиск"><svg class="dd-icon" aria-hidden="true"><use href="#i-search"/></svg></button>
</header>

<!-- шторка: на уровне dd-app, внутри dd-screen; nav — копия десктопного меню + класс sh-touch -->
<div class="dd-scrim" aria-hidden="true"></div>
<div class="dd-drawer sh-drawer-left" id="drawer-nav" role="dialog" aria-modal="true" aria-label="Главное меню">
  <nav class="dd-sidebar sh-touch" aria-label="Главное меню">
    <div class="dd-sidebar__brand">
      <span class="dd-stack"><span class="dd-wordmark">DreamPOS</span><span class="dd-wordmark__by">by Dream Dev</span></span>
      <span class="dd-grow"></span>
      <button class="dd-icon-btn dd-icon-btn--lg" type="button" aria-label="Закрыть меню"><svg class="dd-icon"><use href="#i-x"/></svg></button>
    </div>
    <button class="dd-switcher sh-org" type="button" aria-haspopup="dialog" aria-label="Baraka Savdo, филиал Чиланзар. Сменить">
      <span class="dd-avatar dd-avatar--sm dd-avatar--neutral" style="border-radius: var(--radius-sm);">BS</span>
      <span><span class="dd-switcher__org">Baraka Savdo</span><span class="dd-switcher__branch">Филиал Чиланзар</span></span>
      <svg class="dd-icon" aria-hidden="true"><use href="#i-chevrons-up-down"/></svg>
    </button>
    <div class="dd-sidebar__section" style="margin-top: var(--space-8);">
      <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-dashboard"/></svg><span class="dd-nav-item__label">Обзор</span></a>
      <button class="dd-nav-item" type="button" aria-expanded="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-receipt-text"/></svg><span class="dd-nav-item__label">Продажи</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
      <button class="dd-nav-item" type="button" aria-expanded="true" aria-controls="m-nav-goods"><svg class="dd-icon" aria-hidden="true"><use href="#i-package"/></svg><span class="dd-nav-item__label">Товары</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-down"/></svg></button>
      <div class="sh-subnav" id="m-nav-goods">
        <a class="dd-nav-item dd-nav-item--active" href="#" aria-current="page"><span class="dd-nav-item__label">Каталог</span></a>
        <a class="dd-nav-item" href="#"><span class="dd-nav-item__label">Цены и переоценка</span></a>
        <a class="dd-nav-item" href="#"><span class="dd-nav-item__label">Этикетки</span></a>
      </div>
      <button class="dd-nav-item" type="button" aria-expanded="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-warehouse"/></svg><span class="dd-nav-item__label">Склад</span><span class="dd-nav-item__count">2</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
      <button class="dd-nav-item" type="button" aria-expanded="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-shopping-bag"/></svg><span class="dd-nav-item__label">Закупки</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
      <button class="dd-nav-item" type="button" aria-expanded="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-users"/></svg><span class="dd-nav-item__label">Клиенты</span><span class="dd-nav-item__count">7</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
      <button class="dd-nav-item" type="button" aria-expanded="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-wallet"/></svg><span class="dd-nav-item__label">Финансы</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
      <button class="dd-nav-item" type="button" aria-expanded="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-id-card"/></svg><span class="dd-nav-item__label">Персонал</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
      <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-chart"/></svg><span class="dd-nav-item__label">Аналитика</span></a>
      <button class="dd-nav-item" type="button" aria-expanded="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-wrench"/></svg><span class="dd-nav-item__label">Сервис</span><svg class="dd-icon sh-chev" aria-hidden="true"><use href="#i-chevron-right"/></svg></button>
      <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-settings"/></svg><span class="dd-nav-item__label">Настройки</span></a>
    </div>
    <div class="dd-sidebar__footer">
      <div class="sh-session">
        <span class="dd-avatar">АК</span>
        <span class="sh-session__text"><span class="sh-session__name">Азиз Каримов</span><span class="sh-session__meta">Владелец</span></span>
        <button class="dd-icon-btn dd-icon-btn--lg" type="button" aria-label="Заблокировать"><svg class="dd-icon"><use href="#i-lock"/></svg></button>
      </div>
    </div>
  </nav>
</div>
```

---

## 2. Касса на ПК (полноэкранный режим, без меню)

### 2.1 Анатомия
```
┌───────────────────────────────────────────────────────────────────────────────────────┐
│ ПОЛОСА 64: [▣] Касса A · Филиал Чиланзар | ● Смена A‑3 открыта · с 09:00  ···  синхр. | 14:32 | кассир ▾ | Меню Ctrl K │
├───────────────────────────────────────────────────────────┬───────────────────────────┤
│ [скан] Название, артикул или штрихкод            F2 │Продажа│Возврат F7│Обмен│ ЧЕК 420              ◷2  ⋯ │
│ (Все)(★ Избранное)(Смартфоны)(…)  — чипы 56 px                   │ [+ Добавить покупателя   F4]│
│ ┌────┐┌────┐┌────┐┌────┐┌────┐  плитки ≥168, зазор 12, прокрутка │ строки чека (прокрутка)      │
│ └────┘└────┘└────┘└────┘└────┘                                    │ ─ итоги на surface‑2 ─       │
│ ─ подсказки: F2 поиск · F3 цена · F4 клиент · F7 возврат · … ─    │ К оплате   12 472 300 сум    │
│                                                                   │ [Отложить F8] [Скидка F5]    │
│                                                                   │ [ Оплатить            F12 ]  │
└───────────────────────────────────────────────────────────┴───────────────────────────┘
```
- Корень: `dd-screen` › `dd-pos-app` › `header.dd-topbar.sh-pos-bar` + `div.dd-pos` › `section.dd-pos__catalog.sh-catalog` + `aside.dd-pos__cart`.
- Все цели ≥ 56 px; «Оплатить» — 72 px, всегда в правом нижнем углу, ничем не перекрывается; тосты — `dd-toast-stack--top`.
- Сумма к оплате — единственная крупная цифра (`dd-totals__due-value` 40/48). В кнопке оплаты — клавиша, не сумма.

### 2.2 Полоса кассы
Слева: значок кассы (`sh-reg__icon`, `i-cart`) и «Касса A · Филиал Чиланзар» / организация; смена — `dd-pill`:
открыта — `--success` «Смена A‑3 открыта · с 09:00», не открыта — `--neutral` «Смена закрыта» и рядом
`dd-btn--primary dd-btn--pos` «Открыть смену» (SCR‑POS‑38). Справа: синхронизация `dd-sync` (касса продаёт офлайн —
`--offline` «Офлайн · 3 чека в очереди», без красного), часы `sh-clock`, кассир (`dd-switcher sh-cashier`: аватар 40,
имя, роль; меню «Сменить кассира», «Заблокировать Ctrl L»), «Меню Ctrl K» (SCR‑POS‑37: смена, X‑отчёт, внесение/выплата,
возврат, заказы, сертификаты, бэк‑офис, справка). Фискальный статус (SCR‑POS‑32), когда модуль подключён, — `dd-pill` рядом
со сменой; это макет интеграции, не пишите «проверено». Ограничение подписки — `dd-banner--strip` под полосой (SCR‑POS‑55).

```html
<header class="dd-topbar sh-pos-bar">
  <div class="sh-reg">
    <span class="sh-reg__icon" aria-hidden="true"><svg class="dd-icon"><use href="#i-cart"/></svg></span>
    <span><span class="sh-reg__title">Касса A · Филиал Чиланзар</span><span class="sh-reg__meta">Baraka Savdo</span></span>
  </div>
  <span class="sh-vsep" aria-hidden="true"></span>
  <span class="dd-pill dd-pill--success"><span class="dd-pill__dot"></span>Смена A‑3 открыта · с 09:00</span>
  <span class="dd-topbar__spacer"></span>
  <span class="dd-sync dd-sync--synced" role="status"><svg class="dd-icon" aria-hidden="true"><use href="#i-cloud-check"/></svg>Синхронизировано</span>
  <span class="sh-vsep" aria-hidden="true"></span>
  <span class="sh-clock" aria-label="Время 14:32, пятница, 27 ноября"><span class="sh-clock__time">14:32</span><span class="sh-clock__date">пт, 27 нояб.</span></span>
  <button class="dd-switcher sh-cashier" type="button" aria-haspopup="menu" aria-label="Кассир Дилноза Юсупова. Сменить кассира или заблокировать, Ctrl+L">
    <span class="dd-avatar dd-avatar--lg">ДЮ</span>
    <span><span class="dd-switcher__org">Дилноза Юсупова</span><span class="dd-switcher__branch">Кассир</span></span>
    <svg class="dd-icon" aria-hidden="true"><use href="#i-chevron-down"/></svg>
  </button>
  <button class="dd-btn dd-btn--secondary dd-btn--pos" type="button" aria-haspopup="menu"><svg class="dd-icon" aria-hidden="true"><use href="#i-menu"/></svg>Меню<span class="dd-btn__hint">Ctrl K</span></button>
</header>
```

### 2.3 Каталог (слева)
Сверху `sh-catalog__tools`: поле `dd-input-group--pos` (иконка `i-scan`, клавиша F2; фокус всегда в нём — сканер)
и `dd-segmented--pos` «Продажа · Возврат F7 · Обмен»; ряд категорий `dd-chip-rail` из `dd-chip--pos`. Ниже —
прокручиваемая `sh-catalog__scroll` с `dd-pos__grid`. Плитки на ПК — `dd-tile--compact` (без фото, четыре‑пять рядов на
экране); если у товаров есть фото — обычный `dd-tile` с `dd-tile__media`. Состояния плитки: в чеке — `dd-tile--selected`
+ «В чеке: 2»; мало — `dd-tile--low` + «Мало: 2 шт.»; нет — `dd-tile--out aria-disabled` + «Нет в наличии»; услуга —
«Услуга». Внизу — строка подсказок `sh-hints` (SCR‑POS‑56, скрывается настройкой пользователя).

```html
<section class="dd-pos__catalog sh-catalog" aria-label="Товары">
  <div class="sh-catalog__tools">
    <div class="dd-row dd-gap-12">
      <label class="dd-input-group dd-input-group--pos dd-grow">
        <span class="dd-input-group__affix"><svg class="dd-icon dd-icon--lg" aria-hidden="true"><use href="#i-scan"/></svg></span>
        <input type="search" placeholder="Название, артикул или штрихкод" aria-label="Поиск товара или штрихкод, F2" autofocus>
        <span class="dd-input-group__affix"><span class="dd-kbd">F2</span></span>
      </label>
      <div class="dd-segmented dd-segmented--pos" role="group" aria-label="Режим кассы">
        <button class="dd-segmented__item dd-segmented__item--active" type="button" aria-pressed="true">Продажа</button>
        <button class="dd-segmented__item" type="button" aria-pressed="false">Возврат<span class="dd-kbd">F7</span></button>
        <button class="dd-segmented__item" type="button" aria-pressed="false">Обмен</button>
      </div>
    </div>
    <div class="dd-chip-rail" role="group" aria-label="Категории">
      <button class="dd-chip dd-chip--pos dd-chip--active" type="button" aria-pressed="true">Все</button>
      <button class="dd-chip dd-chip--pos" type="button" aria-pressed="false"><svg class="dd-icon" aria-hidden="true"><use href="#i-star"/></svg>Избранное</button>
      <button class="dd-chip dd-chip--pos" type="button" aria-pressed="false">Смартфоны</button>
      <button class="dd-chip dd-chip--pos" type="button" aria-pressed="false">Наушники и колонки</button>
      <button class="dd-chip dd-chip--pos" type="button" aria-pressed="false">Чехлы и стёкла</button>
      <button class="dd-chip dd-chip--pos" type="button" aria-pressed="false">Зарядки и кабели</button>
      <button class="dd-chip dd-chip--pos" type="button" aria-pressed="false">Часы</button>
      <button class="dd-chip dd-chip--pos" type="button" aria-pressed="false">Услуги</button>
    </div>
  </div>

  <div class="sh-catalog__scroll">
    <div class="dd-pos__grid">
      <button class="dd-tile dd-tile--compact dd-tile--selected" type="button" aria-pressed="true"><span class="dd-tile__body"><span class="dd-tile__name">iPhone 15 128GB, чёрный</span><span class="dd-tile__meta">В чеке: 1</span><span class="dd-tile__price">11 890 000 сум</span></span></button>
      <button class="dd-tile dd-tile--compact dd-tile--low" type="button"><span class="dd-tile__body"><span class="dd-tile__name">iPhone 15 Pro 256GB, натуральный титан</span><span class="dd-tile__meta">Мало: 2 шт.</span><span class="dd-tile__price">16 490 000 сум</span></span></button>
      <button class="dd-tile dd-tile--compact" type="button"><span class="dd-tile__body"><span class="dd-tile__name">Samsung Galaxy A55 8/256GB, синий</span><span class="dd-tile__meta">Остаток 7 шт.</span><span class="dd-tile__price">5 290 000 сум</span></span></button>
      <button class="dd-tile dd-tile--compact dd-tile--out" type="button" aria-disabled="true"><span class="dd-tile__body"><span class="dd-tile__name">Power bank Xiaomi 10 000 мА·ч</span><span class="dd-tile__meta">Нет в наличии</span><span class="dd-tile__price">299 000 сум</span></span></button>
    </div>
  </div>

  <footer class="sh-hints" aria-label="Горячие клавиши">
    <span><span class="dd-kbd">F2</span>поиск</span>
    <span><span class="dd-kbd">F3</span>цена</span>
    <span><span class="dd-kbd">F4</span>клиент</span>
    <span><span class="dd-kbd">F7</span>возврат</span>
    <span><span class="dd-kbd">F8</span>отложить</span>
    <span><span class="dd-kbd">F9</span>отложенные</span>
    <span><span class="dd-kbd">F12</span>оплата</span>
    <span><span class="dd-kbd">Ctrl</span><span class="dd-kbd">K</span>меню</span>
  </footer>
</section>
```

### 2.4 Чек (справа, 420 px)
Шапка (`dd-pos__cart-head`): «Чек», № и число позиций; «Отложенные» (`i-clock` + счётчик, F9) и «⋯» (очистить, комментарий,
продавец). Покупатель — `dd-customer-chip--empty` «Добавить покупателя F4» во всю ширину, после выбора — `dd-customer-chip`
с телефоном/бонусами/долгом и кнопкой «Открепить». Строки — `dd-cart-line`; выбранная (`--selected`) раскрывает
`dd-qty--pos`, «Скидка на позицию», «Убрать»; только что отсканированная — `--scanned`. Итоги — `dd-totals`: «Товаров: N шт.»,
«Скидка −…», «В т. ч. НДС 12 %» (приглушённо), «К оплате», ряд `sh-cart-actions` («Отложить F8», «Скидка F5»), `dd-pay`.
Пустой чек: в `dd-pos__lines` — `dd-empty` «Отсканируйте штрихкод или выберите товар в каталоге», «Оплатить» — `disabled`.

```html
<aside class="dd-pos__cart" aria-label="Текущий чек">
  <div class="dd-pos__cart-head">
    <div class="dd-grow"><h2 class="pos-heading">Чек</h2><span class="sh-cart-meta">№ A‑000483 · 3 позиции</span></div>
    <button class="dd-icon-btn dd-icon-btn--pos" type="button" aria-label="Отложенные чеки: 2, F9"><svg class="dd-icon" aria-hidden="true"><use href="#i-clock"/></svg><span class="dd-badge dd-badge--count dd-badge--primary-solid sh-count">2</span></button>
    <button class="dd-icon-btn dd-icon-btn--pos" type="button" aria-label="Действия с чеком" aria-haspopup="menu"><svg class="dd-icon" aria-hidden="true"><use href="#i-more-horizontal"/></svg></button>
  </div>
  <div class="sh-cart-customer">
    <button class="dd-customer-chip dd-customer-chip--empty" type="button"><svg class="dd-icon" aria-hidden="true"><use href="#i-user-plus"/></svg><span class="dd-customer-chip__name dd-grow">Добавить покупателя</span><span class="dd-kbd">F4</span></button>
  </div>
  <div class="dd-pos__lines" role="listbox" aria-label="Позиции чека">
    <div class="dd-cart-line" role="option" aria-selected="false">
      <span class="dd-cart-line__name">iPhone 15 128GB, чёрный</span>
      <span class="dd-cart-line__total">11 890 000</span>
      <span class="dd-cart-line__meta">1 × 11 890 000 · IMEI …4829</span>
    </div>
    <div class="dd-cart-line dd-cart-line--selected" role="option" aria-selected="true">
      <span class="dd-cart-line__name">Чехол Spigen Ultra Hybrid, iPhone 15</span>
      <span class="dd-cart-line__total">448 200</span>
      <span class="dd-cart-line__meta">2 × 249 000 · акция «Комплект» −49 800</span>
      <div class="dd-cart-line__controls">
        <div class="dd-qty dd-qty--pos" role="group" aria-label="Количество"><button class="dd-qty__btn" type="button" aria-label="Меньше"><svg class="dd-icon"><use href="#i-minus"/></svg></button><span class="dd-qty__value">2</span><button class="dd-qty__btn" type="button" aria-label="Больше"><svg class="dd-icon"><use href="#i-plus"/></svg></button></div>
        <div class="dd-row dd-gap-8"><button class="dd-icon-btn dd-icon-btn--pos dd-icon-btn--outline" type="button" aria-label="Скидка на позицию, F5"><svg class="dd-icon"><use href="#i-percent"/></svg></button><button class="dd-icon-btn dd-icon-btn--pos dd-icon-btn--outline" type="button" aria-label="Убрать из чека, Del" style="color: var(--danger-text);"><svg class="dd-icon"><use href="#i-trash"/></svg></button></div>
      </div>
    </div>
    <div class="dd-cart-line dd-cart-line--scanned" role="option" aria-selected="false">
      <span class="dd-cart-line__name">Защитное стекло 3D, iPhone 15</span>
      <span class="dd-cart-line__total">134 100</span>
      <span class="dd-cart-line__meta">1 × 149 000 · акция «Комплект» −14 900</span>
    </div>
  </div>
  <div class="dd-totals">
    <div class="dd-totals__row"><span>Товаров: 4 шт.</span><span>12 537 000 сум</span></div>
    <div class="dd-totals__row"><span>Скидка</span><span>−64 700 сум</span></div>
    <div class="dd-totals__row dd-totals__row--muted"><span>В т. ч. НДС 12 %</span><span>1 336 318 сум</span></div>
    <div class="dd-totals__due"><span class="dd-totals__due-label">К оплате</span><span class="dd-totals__due-value">12 472 300<small>сум</small></span></div>
    <div class="sh-cart-actions">
      <button class="dd-btn dd-btn--secondary dd-btn--pos" type="button">Отложить<span class="dd-btn__hint">F8</span></button>
      <button class="dd-btn dd-btn--secondary dd-btn--pos" type="button"><svg class="dd-icon" aria-hidden="true"><use href="#i-percent"/></svg>Скидка<span class="dd-btn__hint">F5</span></button>
    </div>
    <button class="dd-pay" type="button"><span>Оплатить</span><span class="dd-pay__amount"><span class="dd-kbd">F12</span></span></button>
  </div>
</aside>
```

## 3. Касса на планшете (Android, альбом 1024×768)
Тот же `dd-pos-app`, ширина чека та же 420 px (каталог — три колонки плиток). Отличия: нет подсказок клавиш и `<kbd>`
нигде; поле поиска без F2, рядом — «Сканировать камерой» (`dd-icon-btn--pos dd-icon-btn--outline`, `i-scan`); нет
переключателя «Продажа · Возврат · Обмен» (возврат — из меню); в полосе нет названия организации — во второй строке смена;
кассир — только аватар (56 px); «Меню» — иконка 56 px. В кнопке оплаты — `i-chevron-right` вместо клавиши. Книжная
ориентация и телефон: чек становится нижним листом с суммой и «Оплатить», каталог — на весь экран (группа «Касса — планшет/телефон»).

```html
<header class="dd-topbar sh-pos-bar">
  <div class="sh-reg">
    <span class="sh-reg__icon" aria-hidden="true"><svg class="dd-icon"><use href="#i-cart"/></svg></span>
    <span><span class="sh-reg__title">Касса B · Филиал Чиланзар</span><span class="sh-reg__meta">Смена B‑7 · с 10:00</span></span>
  </div>
  <span class="dd-topbar__spacer"></span>
  <span class="dd-sync dd-sync--offline" role="status"><svg class="dd-icon" aria-hidden="true"><use href="#i-cloud-off"/></svg>Офлайн · 3 чека в очереди</span>
  <span class="sh-clock" aria-label="Время 14:32"><span class="sh-clock__time">14:32</span><span class="sh-clock__date">пт, 27 нояб.</span></span>
  <button class="dd-switcher sh-cashier" type="button" aria-haspopup="menu" aria-label="Кассир Ойбек Назаров. Сменить кассира или заблокировать" style="padding: 0 var(--space-6);"><span class="dd-avatar dd-avatar--lg">ОН</span></button>
  <button class="dd-icon-btn dd-icon-btn--pos dd-icon-btn--outline" type="button" aria-label="Меню кассы" aria-haspopup="menu"><svg class="dd-icon" aria-hidden="true"><use href="#i-menu"/></svg></button>
</header>
```

## 4. DREAM DEV Console
Тот же каркас бэк‑офиса, но это **другой продукт** — отличие видно сразу:
- меню **всегда тёмное**: `data-theme="dark"` стоит на самом `nav.dd-sidebar` (в светлой теме — тёмная колонка у светлого
  контента; в тёмной — меню светлее фона страницы);
- бренд — «DREAM DEV» (`dd-wordmark`) + «Console»; справа метка окружения: рабочее — `dd-pill dd-pill--danger` «PROD»,
  тестовое — `dd-pill dd-pill--warning` «TEST» (на экране входа SCR‑ADM‑01 — крупно);
- нет организации/филиала в меню и строке; поиск — «Организация, ИНН или счёт»; вместо синхронизации — состояние платформы
  (`dd-sync--synced` с `i-activity` «Сервисы работают»; сбой — `dd-sync--conflict` «Сбой: синхронизация»);
- меню сгруппировано подписями `dd-sidebar__label`, без раскрывающихся групп (второй уровень — вкладки на странице):
  Обзор · **Арендаторы**: Организации, Подписки · **Продукт**: Тарифы (вкладка «Лимиты»), Модули и флаги · **Деньги**:
  Платежи и счета, Доходы, Отток (вкладка «Триалы») · **Клиенты**: Поддержка, Объявления · **Платформа**: Мониторинг,
  Журнал, Персонал (вкладка «Пользователи платформы»), Настройки;
- подвал — сотрудник платформы и роль (`platform_admin` → «Администратор»), «Выйти»; активный сеанс поддержки у
  арендатора — `dd-banner--strip --warning` под строкой «Сеанс поддержки Baraka Savdo · только чтение · до 15:30».

```html
<nav class="dd-sidebar" data-theme="dark" aria-label="Меню DREAM DEV Console">
  <div class="dd-sidebar__brand">
    <span class="dd-stack"><span class="dd-wordmark">DREAM DEV</span><span class="dd-wordmark__by">Console</span></span>
    <span class="dd-grow"></span>
    <span class="dd-pill dd-pill--danger" title="Рабочее окружение: изменения затрагивают арендаторов"><span class="dd-pill__dot"></span>PROD</span>
  </div>

  <div class="dd-sidebar__section">
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-dashboard"/></svg><span class="dd-nav-item__label">Обзор</span></a>
  </div>
  <div class="dd-sidebar__label">Арендаторы</div>
  <div class="dd-sidebar__section">
    <a class="dd-nav-item dd-nav-item--active" href="#" aria-current="page"><svg class="dd-icon" aria-hidden="true"><use href="#i-building"/></svg><span class="dd-nav-item__label">Организации</span></a>
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-repeat"/></svg><span class="dd-nav-item__label">Подписки</span></a>
  </div>
  <div class="dd-sidebar__label">Продукт</div>
  <div class="dd-sidebar__section">
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-tag"/></svg><span class="dd-nav-item__label">Тарифы</span></a>
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-toggle-right"/></svg><span class="dd-nav-item__label">Модули и флаги</span></a>
  </div>
  <div class="dd-sidebar__label">Деньги</div>
  <div class="dd-sidebar__section">
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-file-text"/></svg><span class="dd-nav-item__label">Платежи и счета</span><span class="dd-nav-item__count" aria-label="7 оплат ждут подтверждения">7</span></a>
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-trending-up"/></svg><span class="dd-nav-item__label">Доходы</span></a>
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-trending-down"/></svg><span class="dd-nav-item__label">Отток</span></a>
  </div>
  <div class="dd-sidebar__label">Клиенты</div>
  <div class="dd-sidebar__section">
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-life-buoy"/></svg><span class="dd-nav-item__label">Поддержка</span><span class="dd-nav-item__count" aria-label="12 открытых обращений">12</span></a>
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-megaphone"/></svg><span class="dd-nav-item__label">Объявления</span></a>
  </div>
  <div class="dd-sidebar__label">Платформа</div>
  <div class="dd-sidebar__section">
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-activity"/></svg><span class="dd-nav-item__label">Мониторинг</span></a>
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-history"/></svg><span class="dd-nav-item__label">Журнал</span></a>
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-id-card"/></svg><span class="dd-nav-item__label">Персонал</span></a>
    <a class="dd-nav-item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-settings"/></svg><span class="dd-nav-item__label">Настройки</span></a>
  </div>

  <div class="dd-sidebar__footer">
    <div class="sh-session">
      <span class="dd-avatar">ТР</span>
      <span class="sh-session__text"><span class="sh-session__name">Тимур Рахимов</span><span class="sh-session__meta">Администратор</span></span>
      <button class="dd-icon-btn dd-icon-btn--sm" type="button" aria-label="Выйти из Console"><svg class="dd-icon"><use href="#i-log-out"/></svg></button>
    </div>
  </div>
</nav>

<header class="dd-topbar">
  <nav class="dd-breadcrumbs" aria-label="Вы здесь">
    <a href="#">Арендаторы</a><svg class="dd-icon" aria-hidden="true"><use href="#i-chevron-right"/></svg><span class="sh-crumb-current" aria-current="page">Организации</span>
  </nav>
  <span class="dd-topbar__spacer"></span>
  <button class="dd-search-trigger" type="button" aria-label="Поиск по платформе, Ctrl+K"><svg class="dd-icon dd-icon--sm" aria-hidden="true"><use href="#i-search"/></svg><span>Организация, ИНН или счёт</span><span class="dd-kbd">Ctrl</span><span class="dd-kbd">K</span></button>
  <span class="dd-sync dd-sync--synced" role="status"><svg class="dd-icon" aria-hidden="true"><use href="#i-activity"/></svg>Сервисы работают</span>
  <span class="sh-vsep" aria-hidden="true"></span>
  <button class="dd-icon-btn" type="button" aria-label="Уведомления: 4 непрочитанных"><svg class="dd-icon" aria-hidden="true"><use href="#i-bell"/></svg><span class="dd-badge dd-badge--count dd-badge--primary-solid sh-count">4</span></button>
  <button class="dd-icon-btn" type="button" aria-label="Справка Console"><svg class="dd-icon" aria-hidden="true"><use href="#i-help-circle"/></svg></button>
  <button class="dd-switcher" type="button" aria-haspopup="menu" aria-label="Профиль: Тимур Рахимов" style="padding: 0 var(--space-4);"><span class="dd-avatar">ТР</span></button>
</header>
```

## 5. Владелец — телефон 390×844
`dd-app dd-app--phone` › `div.dd-main` (`dd-topbar.sh-phone-bar` + `main.dd-content`) + `nav.dd-bottomnav`.
- Строка: слева `dd-switcher` организации и области («Все филиалы» / «Филиал Чиланзар»; нажатие — лист выбора), справа
  поиск и уведомления (44 px, счётчик `sh-count`). Свежесть данных — в подзаголовке страницы: «данные на 14:32».
- Нижняя навигация — 5 вкладок (SCR‑MOB‑09): **Сводка** `i-dashboard` · **Продажи** `i-receipt-text` · **Склад** `i-warehouse` ·
  **Согласования** `i-shield-check` + `sh-tabcount` · **Ещё** `i-more-horizontal` (уведомления, смены, финансы, настройки).
  Текущая — `dd-bottomnav__item--active` + `aria-current="page"`.
- Содержимое — одна колонка, поля 16, карточки через 12–16; KPI — `kpi-sm` и сокращения «48,6 млн сум»; списки — `dd-list`
  (строка 56 px); диалоги — `dd-sheet`. Без нарисованного статус‑бара и клавиатуры.

```html
<div class="dd-app dd-app--phone">
  <div class="dd-main">
    <header class="dd-topbar sh-phone-bar">
      <button class="dd-switcher" type="button" aria-haspopup="dialog" aria-label="Baraka Savdo, все филиалы. Сменить" style="min-width: 0;">
        <span class="dd-avatar dd-avatar--neutral" style="border-radius: var(--radius-md);">BS</span>
        <span style="min-width: 0;"><span class="dd-switcher__org">Baraka Savdo</span><span class="dd-switcher__branch">Все филиалы</span></span>
        <svg class="dd-icon" aria-hidden="true"><use href="#i-chevrons-up-down"/></svg>
      </button>
      <span class="dd-topbar__spacer"></span>
      <button class="dd-icon-btn dd-icon-btn--lg" type="button" aria-label="Поиск"><svg class="dd-icon" aria-hidden="true"><use href="#i-search"/></svg></button>
      <button class="dd-icon-btn dd-icon-btn--lg" type="button" aria-label="Уведомления: 5 непрочитанных"><svg class="dd-icon" aria-hidden="true"><use href="#i-bell"/></svg><span class="dd-badge dd-badge--count dd-badge--primary-solid sh-count">5</span></button>
    </header>
    <main class="dd-content dd-stack dd-gap-16">
      <!-- СЛОТ СОДЕРЖИМОГО -->
    </main>
  </div>
  <nav class="dd-bottomnav" aria-label="Разделы">
    <a class="dd-bottomnav__item dd-bottomnav__item--active" href="#" aria-current="page"><svg class="dd-icon" aria-hidden="true"><use href="#i-dashboard"/></svg>Сводка</a>
    <a class="dd-bottomnav__item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-receipt-text"/></svg>Продажи</a>
    <a class="dd-bottomnav__item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-warehouse"/></svg>Склад</a>
    <a class="dd-bottomnav__item" href="#" aria-label="Согласования: 3 ждут решения"><svg class="dd-icon" aria-hidden="true"><use href="#i-shield-check"/></svg>Согласования<span class="dd-badge dd-badge--count dd-badge--primary-solid sh-tabcount">3</span></a>
    <a class="dd-bottomnav__item" href="#"><svg class="dd-icon" aria-hidden="true"><use href="#i-more-horizontal"/></svg>Ещё</a>
  </nav>
</div>
```

## 6. Проверка перед сдачей артборда
1. `<title>` — название экрана по‑русски; пути `../ds/dreamui/…`; `support.js` дословно; корень `dd-screen data-theme="{{theme}}"`.
2. Блок `sh-*` скопирован целиком; в спрайте — только используемые `<symbol>`; нет hex и произвольных отступов.
3. Активный пункт меню и крошки соответствуют экрану; раскрыт ровно один раздел меню.
4. Суммы с U+202F и «сум», минус U+2212, даты «27 нояб. 2026», демо‑мир §0.4; клавиши — §0.5.
5. Рендер в светлой и тёмной теме, `.console.txt` без переполнений; касса — «Оплатить» видна, цели ≥ 56 px.
