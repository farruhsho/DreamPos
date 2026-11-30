# Шрифты Dream UI (D-028)

Onest (интерфейс, PDF) и IBM Plex Mono (цифры, коды, растровая печать) — SIL Open Font License 1.1,
лицензии рядом со шрифтами: `assets/fonts/LICENSE-Onest.txt`, `assets/fonts/LICENSE-IBMPlexMono.txt`.

Источник — официальный репозиторий Google Fonts (загружено 2026-11-30 с согласия владельца):

| Файлы | Откуда |
|---|---|
| `Onest-{Regular,Medium,SemiBold,Bold}.ttf` | `github.com/google/fonts/ofl/onest/Onest[wght].ttf` (переменный, SHA-256 `966c5c29b4755da84b6854d5c21dd4eaa2420225d0e9874de602de176d4a9f31`) → статические начертания 400/500/600/700: `python tool/fonts/instance_onest.py "Onest[wght].ttf" assets/fonts` |
| `IBMPlexMono-{Regular,Medium,SemiBold,Bold}.ttf` | `github.com/google/fonts/ofl/ibmplexmono/` без изменений |

Покрытие проверено: в Onest есть ʻ ʼ (U+02BB/U+02BC), U+202F, U+00A0, − (U+2212), ₸, Ң Ө Ү, №, «», — —
патч `tool/patch_fonts_02bb.py` для них не нужен (он остаётся только для Roboto). В IBM Plex Mono нет U+202F —
поэтому моноширинный текст группирует разряды через U+00A0 (UI §10, `MoneyTarget.mono`).

Подмножество (subsetting) пока не делается: 8 файлов ≈ 0,9 МБ.

SHA-256 файлов в `assets/fonts`:

```
957d4fe7bbe63fdf4865311d94d0c60d70f36e081164129b77ea1ae4321d28aa  Onest-Bold.ttf
cdbc178937da8017116c629f2f331bfec35fb14be316c5e2cc72403738b9da1b  Onest-Medium.ttf
d708ab17a685e123377f2a6809bedf0d0e0b7a7aa4fc7974b6938d66f121733c  Onest-Regular.ttf
224e6dc672663233db27e90feb39d0f08e9a2b4f8314954d42b1d08dce46ac7f  Onest-SemiBold.ttf
ac27abd6450a64dd94467580a02fe6235156d5b92f2926ebbc8e7489df64e0be  IBMPlexMono-Bold.ttf
a9b4c49bb299e05b5f6c481e7fb5e78943d2793249a0c8874ab574a2d1ea6755  IBMPlexMono-Medium.ttf
6a3412f058c7d8dfd9170c41e85ade48e5156ecb89356110ca57a0a27734af46  IBMPlexMono-Regular.ttf
d3c38e55c78f5b0f28009fddba4834ec503278936a5986032424c9bd2d23aa46  IBMPlexMono-SemiBold.ttf
```
