"""Generates the DreamPOS brand icons (logo variant C «Штрих-D», docs/brand/).

    python -I tool/gen_brand.py                    (from the repo root)
    python -I tool/gen_brand.py --hosting OUT_DIR  (also the download-site set)
    python -I tool/gen_brand.py --android          (only the Android launcher icons)

Writes, from the geometry below (the same numbers as docs/brand/icon.svg and
docs/brand/icon_16.svg, and as lib/core/design/brand/dd_brand_mark.dart):

- windows/runner/resources/app_icon.ico: 16, 20, 24, 32, 40, 48, 64, 128,
  256. Exe, title bar, taskbar, shortcuts and the Inno Setup installer
  (installer/dreampos.iss SetupIconFile / UninstallDisplayIcon) all use it.
  16/20/24 come from the 16 px art, the rest from the 256 art. Frames below
  256 are 32-bit BMP (with an AND mask), 256 is PNG, as Windows expects.
- web/favicon.png (16), web/icons/Icon-{192,512}.png (rounded tile,
  transparent corners), web/icons/Icon-maskable-{192,512}.png (full bleed:
  the mark already sits inside the 80 % safe circle).
- with --android (only these): android/app/src/main/res launcher icons.
  Legacy mipmap-*/ic_launcher.png (48/72/96/144/192, rounded tile) for
  Android 7.x; adaptive mipmap-anydpi-v26/ic_launcher.xml (API 26+) with the
  background colour #4F46E5 (values/ic_launcher_colors.xml), the mark as
  foreground (108 dp canvas: the 256 tile maps to the 72 dp visible area, so
  the D sits inside the 66 dp safe circle) and a monochrome layer (Android 13
  themed icons: all strokes white).
- with --hosting: favicon.ico (16/32/48), favicon.svg, apple-touch-icon.png
  (180, full bleed), icon-512.png, logo_lockup.svg and logo_lockup_dark.svg
  (the wordmark converted to outlines from assets/fonts/Onest-Bold.ttf, so
  the page does not need the font).

Rasterising is done here with Pillow (16x supersampling, box downsample);
the bar edges are snapped to whole pixels at the small sizes so the strokes
stay crisp. Needs Pillow; --hosting also needs fontTools (pip install
fonttools) for the outlined lockups. No browser is needed. To eyeball the SVG sources against the
PNGs, Microsoft Edge renders them headless:

    msedge --headless=new --disable-gpu --hide-scrollbars
           --default-background-color=00000000 --window-size=256,256
           --screenshot=out.png file:///C:/.../docs/brand/icon.svg

Output is deterministic for a given Pillow version.
"""

from __future__ import annotations

import io
import pathlib
import shutil
import struct
import sys

from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
BRAND = ROOT / "docs" / "brand"
ICO = ROOT / "windows" / "runner" / "resources" / "app_icon.ico"
WEB = ROOT / "web"
ANDROID_RES = ROOT / "android" / "app" / "src" / "main" / "res"
ONEST_BOLD = ROOT / "assets" / "fonts" / "Onest-Bold.ttf"

TILE = (0x4F, 0x46, 0xE5)
WHITE = (0xFF, 0xFF, 0xFF)
LILAC = (0xA5, 0xB1, 0xFE)
INK = "#141A23"

SS = 16  # supersampling factor


class Art:
    """One drawing of the mark on a square [grid] x [grid] board."""

    def __init__(self, grid, radius, left, top, bottom, cx, bars):
        self.grid = grid
        self.radius = radius
        self.left = left  # D: left edge, straight top/bottom, then a half disc
        self.top = top
        self.bottom = bottom
        self.cx = cx  # centre of the half disc (radius = (bottom - top) / 2)
        self.bars = bars  # (x0, x1, colour)


# docs/brand/icon.svg
ART_256 = Art(256, 56, 72, 56, 200, 124,
              [(72, 100, WHITE), (112, 134, WHITE), (146, 164, WHITE), (176, 196, LILAC)])
# docs/brand/icon_16.svg (pixel-tuned: 3 bars)
ART_16 = Art(16, 3.5, 3, 3, 13, 8,
             [(3, 6, WHITE), (7, 9, WHITE), (10, 13, LILAC)])


def render(size: int, art: Art | None = None, *, rounded: bool = True) -> Image.Image:
    art = art or (ART_16 if size <= 24 else ART_256)
    k = size / art.grid
    snap = size <= 48  # whole-pixel bar and D edges at icon sizes

    def px(v: float) -> int:
        x = v * k
        if snap:
            x = float(int(x + 0.5))
        return int(round(x * SS))

    big = size * SS
    tile = Image.new("L", (big, big), 0)
    d = ImageDraw.Draw(tile)
    if rounded:
        d.rounded_rectangle((0, 0, big - 1, big - 1), radius=art.radius * k * SS, fill=255)
    else:
        d.rectangle((0, 0, big - 1, big - 1), fill=255)

    top, bottom, left, cx = px(art.top), px(art.bottom), px(art.left), px(art.cx)
    r = (bottom - top) / 2
    dmask = Image.new("L", (big, big), 0)
    dd = ImageDraw.Draw(dmask)
    dd.rectangle((left, top, cx - 1, bottom - 1), fill=255)
    dd.pieslice((cx - r, top, cx + r - 1, bottom - 1), start=-90, end=90, fill=255)

    img = Image.new("RGBA", (big, big), TILE + (0,))
    img.paste(TILE + (255,), (0, 0), tile)
    for x0, x1, colour in art.bars:
        bar = Image.new("L", (big, big), 0)
        ImageDraw.Draw(bar).rectangle((px(x0), top, px(x1) - 1, bottom - 1), fill=255)
        bar = Image.composite(bar, Image.new("L", (big, big), 0), dmask)
        img.paste(colour + (255,), (0, 0), bar)
    # Corner alpha must survive the bar pastes (bars never reach the corners).
    img.putalpha(tile)
    return img.reduce(SS)


def png_bytes(img: Image.Image) -> bytes:
    buf = io.BytesIO()
    img.save(buf, "PNG", optimize=True)
    return buf.getvalue()


def bmp_frame(img: Image.Image) -> bytes:
    """32-bit BGRA DIB (bottom-up, height doubled) plus the 1-bit AND mask."""
    w, h = img.size
    px = img.load()
    rows = []
    for y in range(h - 1, -1, -1):
        rows.append(b"".join(bytes((px[x, y][2], px[x, y][1], px[x, y][0], px[x, y][3])) for x in range(w)))
    xor = b"".join(rows)
    stride = ((w + 31) // 32) * 4
    mask_rows = []
    for y in range(h - 1, -1, -1):
        bits = bytearray(stride)
        for x in range(w):
            if px[x, y][3] == 0:
                bits[x // 8] |= 0x80 >> (x % 8)
        mask_rows.append(bytes(bits))
    mask = b"".join(mask_rows)
    header = struct.pack("<IiiHHIIiiII", 40, w, h * 2, 1, 32, 0, len(xor) + len(mask), 0, 0, 0, 0)
    return header + xor + mask


def write_ico(path: pathlib.Path, sizes: list[int]) -> None:
    frames = []
    for s in sizes:
        img = render(s)
        frames.append((s, png_bytes(img) if s >= 256 else bmp_frame(img)))
    out = bytearray(struct.pack("<HHH", 0, 1, len(frames)))
    offset = 6 + 16 * len(frames)
    for s, data in frames:
        dim = 0 if s >= 256 else s
        out += struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(data), offset)
        offset += len(data)
    for _, data in frames:
        out += data
    path.write_bytes(bytes(out))
    print(f"{path.relative_to(ROOT) if path.is_relative_to(ROOT) else path}: {sizes}")


def save_png(img: Image.Image, path: pathlib.Path) -> None:
    path.write_bytes(png_bytes(img))
    print(f"{path}: {img.size[0]}")


def outlined_lockup(dark: bool) -> str:
    """docs/brand/lockup*.svg with the wordmark as paths (Onest Bold 92,
    letter-spacing -2, baseline 131, x 212); the viewBox is trimmed to the
    text width plus the same 20 px margin as the mark."""
    from fontTools.pens.svgPathPen import SVGPathPen
    from fontTools.pens.transformPen import TransformPen
    from fontTools.ttLib import TTFont

    font = TTFont(ONEST_BOLD)
    glyphs = font.getGlyphSet()
    cmap = font.getBestCmap()
    upm = font["head"].unitsPerEm
    scale = 92 / upm
    ink = "#FFFFFF" if dark else INK
    accent = "#A5B1FE" if dark else "#4F46E5"
    x = 212.0
    parts = []
    for word, fill in (("Dream", ink), ("POS", accent)):
        pen = SVGPathPen(glyphs)
        for ch in word:
            name = cmap[ord(ch)]
            tp = TransformPen(pen, (scale, 0, 0, -scale, x, 131))
            glyphs[name].draw(tp)
            x += glyphs[name].width * scale - 2
        parts.append(f'  <path fill="{fill}" d="{pen.getCommands()}"/>')
    width = int(x + 2 + 20 + 0.5)
    mark = (
        '  <g transform="translate(20 20) scale(0.625)">\n'
        '    <defs><clipPath id="cD"><path d="M72 56H124A72 72 0 0 1 124 200H72Z"/></clipPath></defs>\n'
        '    <rect width="256" height="256" rx="56" fill="#4F46E5"/>\n'
        '    <g clip-path="url(#cD)">\n'
        '      <rect x="72" y="56" width="28" height="144" fill="#FFFFFF"/>\n'
        '      <rect x="112" y="56" width="22" height="144" fill="#FFFFFF"/>\n'
        '      <rect x="146" y="56" width="18" height="144" fill="#FFFFFF"/>\n'
        '      <rect x="176" y="56" width="20" height="144" fill="#A5B1FE"/>\n'
        "    </g>\n"
        "  </g>\n"
    )
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} 200" width="{width}" height="200">\n'
        "  <title>DreamPOS</title>\n" + mark + "\n".join(parts) + "\n</svg>\n"
    )


def hosting(out: pathlib.Path) -> None:
    out.mkdir(parents=True, exist_ok=True)
    write_ico(out / "favicon.ico", [16, 32, 48])
    shutil.copyfile(BRAND / "icon.svg", out / "favicon.svg")
    save_png(render(180, ART_256, rounded=False), out / "apple-touch-icon.png")
    save_png(render(512, ART_256), out / "icon-512.png")
    (out / "logo_lockup.svg").write_text(outlined_lockup(dark=False), encoding="utf-8", newline="\n")
    (out / "logo_lockup_dark.svg").write_text(outlined_lockup(dark=True), encoding="utf-8", newline="\n")
    print(f"{out}: logo_lockup.svg, logo_lockup_dark.svg, favicon.svg")


ANDROID_DENSITIES = (("mdpi", 1.0), ("hdpi", 1.5), ("xhdpi", 2.0), ("xxhdpi", 3.0), ("xxxhdpi", 4.0))


def render_foreground(canvas: int, *, mono: bool = False) -> Image.Image:
    """Adaptive-icon layer: the mark without its tile on a transparent
    108 dp canvas; the 256 tile maps to the central 72 dp."""
    art = ART_256
    big = canvas * SS
    k = big * (72 / 108) / art.grid
    o = big * (18 / 108)

    def px(v: float) -> int:
        return int(round(o + v * k))

    top, bottom, left, cx = px(art.top), px(art.bottom), px(art.left), px(art.cx)
    r = (bottom - top) / 2
    dmask = Image.new("L", (big, big), 0)
    dd = ImageDraw.Draw(dmask)
    dd.rectangle((left, top, cx - 1, bottom - 1), fill=255)
    dd.pieslice((cx - r, top, cx + r - 1, bottom - 1), start=-90, end=90, fill=255)
    img = Image.new("RGBA", (big, big), WHITE + (0,))
    for x0, x1, colour in art.bars:
        bar = Image.new("L", (big, big), 0)
        ImageDraw.Draw(bar).rectangle((px(x0), top, px(x1) - 1, bottom - 1), fill=255)
        bar = Image.composite(bar, Image.new("L", (big, big), 0), dmask)
        img.paste((WHITE if mono else colour) + (255,), (0, 0), bar)
    return img.reduce(SS)


ADAPTIVE_XML = """<?xml version="1.0" encoding="utf-8"?>
<!-- Generated by tool/gen_brand.py (android mode, docs/brand/README.md). -->
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>
</adaptive-icon>
"""

COLORS_XML = """<?xml version="1.0" encoding="utf-8"?>
<!-- Generated by tool/gen_brand.py (android mode, docs/brand/README.md). -->
<resources>
    <color name="ic_launcher_background">#4F46E5</color>
</resources>
"""


def android() -> None:
    for name, scale in ANDROID_DENSITIES:
        folder = ANDROID_RES / f"mipmap-{name}"
        folder.mkdir(parents=True, exist_ok=True)
        save_png(render(int(48 * scale), ART_256), folder / "ic_launcher.png")
        save_png(render_foreground(int(108 * scale)), folder / "ic_launcher_foreground.png")
        save_png(render_foreground(int(108 * scale), mono=True), folder / "ic_launcher_monochrome.png")
    anydpi = ANDROID_RES / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    (anydpi / "ic_launcher.xml").write_text(ADAPTIVE_XML, encoding="utf-8", newline="\n")
    (ANDROID_RES / "values" / "ic_launcher_colors.xml").write_text(COLORS_XML, encoding="utf-8", newline="\n")
    print(f"{anydpi}: ic_launcher.xml (adaptive)")


def main(argv: list[str]) -> int:
    if argv == ["--android"]:
        android()
        return 0
    write_ico(ICO, [16, 20, 24, 32, 40, 48, 64, 128, 256])
    save_png(render(16), WEB / "favicon.png")
    for s in (192, 512):
        save_png(render(s, ART_256), WEB / "icons" / f"Icon-{s}.png")
        save_png(render(s, ART_256, rounded=False), WEB / "icons" / f"Icon-maskable-{s}.png")
    if len(argv) >= 2 and argv[0] == "--hosting":
        hosting(pathlib.Path(argv[1]))
    elif argv:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
