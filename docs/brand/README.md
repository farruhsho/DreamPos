# DreamPOS brand mark

Logo variant C «Штрих-D», chosen by the owner (2026-12-01): a rounded indigo
tile with a «D» cut out of four vertical strokes (three white, the last one
lilac), which also reads as a barcode.

| File | What |
| --- | --- |
| `icon.svg` | The mark on a 256 grid (tile rx 56). Source for 32 px and up. |
| `icon_16.svg` | Pixel-tuned 16 px art (three strokes). Source for 16, 20 and 24 px. |
| `lockup.svg` | Mark + «Dream» (ink) «POS» (brand), font Onest 700, light backgrounds. |
| `lockup_dark.svg` | The same for dark backgrounds. |

Colours: tile `#4F46E5` (= `primary` light token), strokes `#FFFFFF`,
last stroke `#A5B1FE` (= `primaryText` dark token). The mark keeps these
colours in both themes.

Geometry (256 grid): D clip `M72 56H124A72 72 0 0 1 124 200H72Z`; strokes
x 72 w 28, x 112 w 22, x 146 w 18 (white), x 176 w 20 (lilac), all y 56 h 144.
16 grid: tile rx 3.5, clip `M3 3H8A5 5 0 0 1 8 13H3Z`, strokes x 3 w 3, x 7 w 2
(white), x 10 w 3 (lilac).

## Where it is used

- `windows/runner/resources/app_icon.ico` (16, 20, 24, 32, 40, 48, 64, 128,
  256): exe, title bar, taskbar, shortcuts; the Inno Setup installer
  (`installer/dreampos.iss` `SetupIconFile`, `UninstallDisplayIcon`).
- `web/favicon.png`, `web/icons/*` (test web build).
- Android launcher (`android/app/src/main/res`): legacy `mipmap-*/ic_launcher.png`
  (48/72/96/144/192, rounded tile, Android 7.x) and the adaptive icon
  `mipmap-anydpi-v26/ic_launcher.xml` (API 26+): background `#4F46E5`
  (`values/ic_launcher_colors.xml`), foreground `mipmap-*/ic_launcher_foreground.png`
  (108 dp canvas; the 256 tile maps to the central 72 dp, so the D stays inside
  the 66 dp safe circle of any launcher mask) and `ic_launcher_monochrome.png`
  (Android 13 themed icons, all strokes white). The app name is «DreamPOS»
  (`android:label`).
- In the app: `DdBrandMark` (`lib/core/design/brand/dd_brand_mark.dart`),
  painted from the same numbers (16 grid up to 24 device px, like the ICO
  16/20/24 frames; edges snapped to device pixels): back-office sidebar and rail, PIN login bar, onboarding
  wizard, Settings → About.

## Regenerating

    python -I tool/gen_brand.py
    python -I tool/gen_brand.py --hosting <dir>   # favicon.ico/.svg, apple-touch-icon, icon-512, outlined lockups
    python -I tool/gen_brand.py --android         # only the Android launcher icons

The script draws from the geometry above with Pillow (no browser needed);
`--hosting` also needs fontTools (`pip install fonttools`) to outline the
Onest wordmark in the lockups.
If the art changes, change it in all three places: the SVGs here,
`tool/gen_brand.py` and `dd_brand_mark.dart`. Microsoft Edge renders an SVG
headless for a visual check:

    msedge --headless=new --disable-gpu --hide-scrollbars --default-background-color=00000000 --window-size=256,256 --screenshot=out.png file:///C:/path/to/docs/brand/icon.svg
