"""Render Design-canvas artboards (.dc.html) to PNG for visual self-review.

Usage:
  python -I render.py <canvas_root> <out_dir> [--dark] <artboard paths relative to <canvas_root>/project ...>

The .dc.html runtime (support.js) is not available locally, so the file is
rendered as plain HTML: <x-dc>/<helmet> are unknown elements (their children
still render / apply), {{holes}} are replaced (theme -> light|dark, others ->
empty). Artboards should therefore be written as literal markup (no <sc-for>)
for faithful previews. Viewport = $preview width/height from data-props
(default 1440x900); a full-page screenshot is taken, so over-tall content is
visible. Writes <out_dir>/<path>.png and <out_dir>/<path>.console.txt with
console errors and a layout report (elements overflowing the viewport width,
text overflowing its box).
"""
import json
import re
import sys
from pathlib import Path

from playwright.sync_api import sync_playwright

LAYOUT_JS = r"""
() => {
  const vw = document.documentElement.clientWidth;
  const out = [];
  for (const el of document.querySelectorAll('body *')) {
    const r = el.getBoundingClientRect();
    if (r.width === 0 || r.height === 0) continue;
    const cs = getComputedStyle(el);
    if (r.right > vw + 1 && cs.position !== 'fixed') {
      out.push(`overflow-x: <${el.tagName.toLowerCase()} class="${el.className}"> right=${Math.round(r.right)} > ${vw}`);
    }
    if (el.scrollWidth > el.clientWidth + 2 && (cs.overflow === 'hidden' || cs.textOverflow === 'ellipsis') && el.children.length === 0) {
      out.push(`text-clipped: "${(el.textContent||'').trim().slice(0,60)}"`);
    }
  }
  return out.slice(0, 40);
}
"""


def main():
    args = sys.argv[1:]
    root = Path(args.pop(0))
    out = Path(args.pop(0))
    dark = False
    if args and args[0] == '--dark':
        dark = True
        args.pop(0)
    out.mkdir(parents=True, exist_ok=True)
    tmp = root / '_render_tmp'
    with sync_playwright() as p:
        browser = p.chromium.launch()
        for rel in args:
            src = root / 'project' / rel
            html = src.read_text(encoding='utf-8')
            m = re.search(r"data-props='([^']*)'", html)
            w, h = 1440, 900
            if m:
                try:
                    props = json.loads(m.group(1).replace('&#39;', "'").replace('&amp;', '&'))
                    pv = props.get('$preview') or {}
                    w, h = int(pv.get('width', w)), int(pv.get('height', h))
                except Exception:
                    pass
            theme = 'dark' if dark else 'light'
            html = re.sub(r'\{\{\s*theme\s*\}\}', theme, html)
            html = re.sub(r'\{\{[^}]*\}\}', '', html)
            # write next to the original so relative links (ds/...) resolve
            dst = src.with_name('_render_' + src.name.replace('.dc.html', '.html'))
            dst.write_text(html, encoding='utf-8')
            page = browser.new_page(viewport={'width': w, 'height': h})
            logs = []
            page.on('console', lambda m: logs.append(f'{m.type}: {m.text}') if m.type in ('error', 'warning') else None)
            page.on('pageerror', lambda e: logs.append(f'pageerror: {e}'))
            page.goto(dst.as_uri())
            page.wait_for_timeout(700)
            layout = page.evaluate(LAYOUT_JS)
            suffix = '.dark.png' if dark else '.png'
            png = out / (rel.replace('/', '__') + suffix)
            page.screenshot(path=str(png), full_page=True)
            (out / (rel.replace('/', '__') + ('.dark' if dark else '') + '.console.txt')).write_text(
                '\n'.join([l for l in logs if 'support.js' not in l] + ['--- layout ---'] + layout), encoding='utf-8')
            page.close()
            dst.unlink()
            print(png)
        browser.close()


if __name__ == '__main__':
    main()
