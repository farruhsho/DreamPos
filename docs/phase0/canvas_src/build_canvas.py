"""Build project/canvas.json for the DREAM DEV screens canvas from the artboard files on disk
(+ optional manifests from the screens workflow), and emit publish batches.

Usage: python -I build_canvas.py <SP> <manifests.json|-> <now-iso>
Writes:
  <SP>/canvas/project/canvas.json
  <SP>/canvas_publish/batch_<n>.json   (dict canvas-path -> path relative to root, ≤ 240 per batch)
  <SP>/canvas_publish/artboards.json   (path -> {title, page, screenIds, w, h})
"""
import json
import re
import sys
from pathlib import Path

SP = Path(sys.argv[1])
MAN = sys.argv[2]
NOW = sys.argv[3]
ROOT = SP / 'canvas'
PROJ = ROOT / 'project'
DS_URL = 'https://claude.ai/artifact/PjGR5R7zNNCnLvF19WpaHA'

PAGES = [
    ('overview', 'Обзор и каркас', ['', '_shell']),
    ('auth', 'Вход и настройка', ['auth']),
    ('dash', 'Обзор (дашборд)', ['dash']),
    ('pos', 'Касса — ПК', ['pos']),
    ('pos-m', 'Касса — планшет, телефон и смены', ['pos-m']),
    ('cat', 'Товары', ['cat']),
    ('stk', 'Склад', ['stk']),
    ('pur', 'Закупки', ['pur']),
    ('crm', 'Клиенты и лояльность', ['crm']),
    ('fin', 'Финансы', ['fin']),
    ('stf', 'Персонал', ['stf']),
    ('anl', 'Аналитика', ['anl']),
    ('set', 'Настройки и подписка', ['set']),
    ('srv', 'Сервис и данные', ['srv']),
    ('adm', 'Console I', ['adm']),
    ('adm-b', 'Console II', []),
    ('sys', 'Состояния и паттерны', ['sys']),
    ('mob', 'Владелец — мобильный', ['mob']),
    ('flow', 'Схемы процессов', ['flow']),
]
FOLDER_PAGE = {f: pid for pid, _, fs in PAGES for f in fs}

manifest = {}
if MAN != '-' and Path(MAN).exists():
    data = json.loads(Path(MAN).read_text(encoding='utf-8'))
    for m in data:
        for a in (m or {}).get('artboards', []):
            manifest[a['path'].replace('\\', '/').lstrip('/').removeprefix('project/')] = a

PROPS = re.compile(r"data-props='([^']*)'")
TITLE = re.compile(r'<title>(.*?)</title>', re.S)


def preview(text):
    m = PROPS.search(text)
    w, h = 1440, 900
    if m:
        try:
            pv = json.loads(m.group(1).replace('&#39;', "'").replace('&amp;', '&')).get('$preview') or {}
            w, h = int(pv.get('width', w)), int(pv.get('height', h))
        except Exception:
            pass
    return max(40, min(8000, w)), max(40, min(8000, h))


files = sorted(p for p in PROJ.rglob('*.dc.html')
               if 'ds' not in p.relative_to(PROJ).parts[:1] and not p.name.startswith('_render_'))
boards_by_page = {pid: [] for pid, _, _ in PAGES}
info = {}
for p in files:
    rel = p.relative_to(PROJ).as_posix()
    folder = rel.split('/')[0] if '/' in rel else ''
    pid = FOLDER_PAGE.get(folder)
    if pid is None:
        print('WARN no page for', rel)
        pid = 'overview'
    if folder == 'adm' and re.match(r'ADM-B-', p.name):
        pid = 'adm-b'
    text = p.read_text(encoding='utf-8')
    w, h = preview(text)
    man = manifest.get(rel, {})
    title = man.get('title') or (TITLE.search(text).group(1).strip() if TITLE.search(text) else p.stem)
    kind = man.get('kind') or ('page' if w >= 1200 else 'phone' if w <= 430 else 'tablet')
    interactive = bool(man.get('interactive')) or ('<sc-if' in text or '<sc-for' in text)
    info[rel] = {'title': title, 'page': pid, 'screenIds': man.get('screenIds', []), 'w': w, 'h': h,
                 'kind': kind, 'interactive': interactive}
    boards_by_page[pid].append(rel)


def sort_key(rel):
    name = rel.split('/')[-1]
    if rel == 'Main.dc.html':
        return (0, '')
    m = re.match(r'([A-Z]+(?:-B)?)-(\d+)', name)
    return (1, m.group(1), int(m.group(2)), name) if m else (2, name)


ROW_MAX = 6400
GAP_X, GAP_Y = 80, 120
boards, order, notes, pages = {}, [], {}, []
for pid, pname, _ in PAGES:
    rels = sorted(boards_by_page[pid], key=sort_key)
    if not rels:
        continue
    pages.append({'id': pid, 'name': pname})
    x = y = 0
    row_h = 0
    row_w_max = 0
    for rel in rels:
        b = info[rel]
        if x > 0 and x + b['w'] > ROW_MAX:
            x = 0
            y += row_h + GAP_Y
            row_h = 0
        entry = {'x': x, 'y': y, 'w': b['w'], 'h': b['h'], 'title': b['title'], 'page': pid}
        if b['kind'] in ('page', 'overview') or (b['w'] >= 1200 and b['kind'] != 'diagram'):
            entry['expand'] = 'fill'
        if b['interactive']:
            entry['is_interactive'] = True
        boards[rel] = entry
        order.append(rel)
        x += b['w'] + GAP_X
        row_w_max = max(row_w_max, x - GAP_X)
        row_h = max(row_h, b['h'])
    notes[f'title-{pid}'] = {'x': 0, 'y': -300, 'text': pname, 'kind': 'title1', 'maxW': max(1440, row_w_max), 'page': pid}

if 'Main.dc.html' in order:
    order.remove('Main.dc.html')
    order.insert(0, 'Main.dc.html')

existing = {}
cj = PROJ / 'canvas.json'
if cj.exists():
    try:
        existing = json.loads(cj.read_text(encoding='utf-8'))
    except Exception:
        existing = {}
index = {
    'v': 3,
    'createdOnFiles': existing.get('createdOnFiles') or {'v': 1, 'at': NOW},
    'title': existing.get('title') or 'DREAM DEV Universal POS & ERP — экраны',
    'launch': {'view': 'canvas', 'page': 'overview'},
    'pages': pages,
    'boards': boards,
    'order': order,
    'notes': notes,
    'designSystems': [{'title': 'Dream UI — DREAM DEV', 'namespace': 'dreamui', 'artifact': DS_URL,
                       'version': None, 'copiedAt': NOW}],
}
cj.write_text(json.dumps(index, ensure_ascii=False, indent=1), encoding='utf-8')
print('canvas.json:', len(boards), 'boards on', len(pages), 'pages,', cj.stat().st_size, 'bytes')

out = SP / 'canvas_publish'
out.mkdir(exist_ok=True)
for old in out.glob('batch_*.json'):
    old.unlink()
paths = [f'project/{r}' for r in order if r != 'Main.dc.html']
B = 240
for i in range(0, len(paths), B):
    batch = {p: p for p in paths[i:i + B]}
    (out / f'batch_{i // B + 1}.json').write_text(json.dumps(batch, ensure_ascii=False), encoding='utf-8')
(out / 'artboards.json').write_text(json.dumps(info, ensure_ascii=False, indent=1), encoding='utf-8')
total_files = len(boards) + 1 + 3  # artboards + canvas.json + ds files
print('total canvas files incl. index + 3 DS files:', total_files, '(limit 512)')
print('batches:', (len(paths) + B - 1) // B)
