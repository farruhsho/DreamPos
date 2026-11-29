"""Build the two DREAM DEV screen canvases (index files + publish batches) and link artboards
into COMPLETE_SCREEN_INVENTORY.md.

One source tree: <SP>/canvas/project/<group>/*.dc.html (+ Main.dc.html, _shell/).
Canvas I index  -> <SP>/canvas/project/canvas.json         (published as project/canvas.json)
Canvas II index -> <SP>/canvas/index2/canvas.json          (published as project/canvas.json via a files entry)

Usage: python -I build_canvases.py <SP> <manifests.json> <now-iso> <inventory.md> [--write-inventory]
Writes <SP>/canvas_publish/{I,II}_batch_<n>.json, artboards.json, links.json, coverage.json
"""
import json
import re
import sys
from pathlib import Path

sys.stdout.reconfigure(encoding='utf-8')  # Windows console (cp1251) cannot print «←»
SP = Path(sys.argv[1])
MAN = Path(sys.argv[2])
NOW = sys.argv[3]
INV = Path(sys.argv[4])
WRITE_INV = '--write-inventory' in sys.argv
ROOT = SP / 'canvas'
PROJ = ROOT / 'project'
DS_URL = 'https://claude.ai/artifact/PjGR5R7zNNCnLvF19WpaHA'

CANVASES = [
    {
        'key': 'I', 'url': 'https://claude.ai/artifact/3iLqcTx9S8nKP7TECe5PBx',
        'index': PROJ / 'canvas.json',
        'title': 'DREAM DEV Universal POS & ERP — экраны',
        'pages': [
            ('overview', 'Обзор и каркас', ['', '_shell']),
            ('auth', 'Вход и настройка', ['auth']),
            ('dash', 'Обзор (дашборд)', ['dash']),
            ('pos', 'Касса — ПК', ['pos']),
            ('pos-m', 'Касса — планшет, телефон и смены', ['pos-m']),
            ('pick', 'Подбор товаров', ['pick']),
            ('cat', 'Товары', ['cat']),
            ('stk', 'Склад', ['stk']),
            ('pur', 'Закупки', ['pur']),
            ('sys', 'Состояния и паттерны', ['sys']),
            ('mob', 'Владелец — мобильный', ['mob']),
            ('flow', 'Схемы процессов', ['flow']),
        ],
    },
    {
        'key': 'II', 'url': 'https://claude.ai/artifact/4MLi5EJWzFZDHUwNodtkmD',
        'index': ROOT / 'index2' / 'canvas.json',
        'title': 'DREAM DEV Universal POS & ERP — экраны II',
        'pages': [
            ('overview', 'Обзор и каркас', ['', '_shell']),
            ('crm', 'Клиенты и лояльность', ['crm']),
            ('fin', 'Финансы', ['fin']),
            ('stf', 'Персонал', ['stf']),
            ('anl', 'Аналитика', ['anl']),
            ('set', 'Настройки и подписка', ['set']),
            ('srv', 'Сервис и данные', ['srv']),
            ('adm', 'Console I', ['adm']),
            ('adm-b', 'Console II', []),
        ],
    },
]

manifest, patterns = {}, []
EXTRA = SP / 'canvas_publish' / 'extra'  # sidecar manifests written by later fixers: {"artboards":[...],"coveredByPattern":[...]}
mans = json.loads(MAN.read_text(encoding='utf-8'))
for x in sorted(EXTRA.glob('*.json')) if EXTRA.exists() else []:
    try:
        mans.append(json.loads(x.read_text(encoding='utf-8')))
    except Exception as e:
        print('WARN bad extra manifest', x.name, e)
for m in mans:
    for a in (m or {}).get('artboards', []):
        manifest[a['path'].replace('\\', '/').lstrip('/').removeprefix('project/')] = a
    patterns += (m or {}).get('coveredByPattern', []) or []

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
               if p.relative_to(PROJ).parts[0] != 'ds' and not p.name.startswith('_render_'))
info = {}
for p in files:
    rel = p.relative_to(PROJ).as_posix()
    folder = rel.split('/')[0] if '/' in rel else ''
    text = p.read_text(encoding='utf-8')
    w, h = preview(text)
    man = manifest.get(rel, {})
    t = TITLE.search(text)
    title = man.get('title') or (t.group(1).strip() if t else p.stem)
    kind = man.get('kind') or ('page' if w >= 1200 else 'phone' if w <= 430 else 'tablet')
    interactive = bool(man.get('interactive')) or ('<sc-if' in text or '<sc-for' in text)
    info[rel] = {'title': title, 'folder': folder, 'screenIds': man.get('screenIds', []), 'w': w, 'h': h,
                 'kind': kind, 'interactive': interactive, 'inManifest': bool(man)}

not_in_manifest = [r for r, i in info.items() if not i['inManifest']]
manifest_missing = [r for r in manifest if r not in info]


def sort_key(rel):
    name = rel.split('/')[-1]
    if rel == 'Main.dc.html':
        return (0, '')
    m = re.match(r'([A-Z]+(?:-B)?)-(\d+)', name)
    return (1, m.group(1), int(m.group(2)), name) if m else (2, name)


def anchor(rel):
    return re.sub(r'[^A-Za-z0-9_-]', '-', rel.removesuffix('.dc.html'))


ROW_MAX = 6400
GAP_X, GAP_Y = 80, 120
board_canvas = {}  # rel -> list of canvas keys
out = SP / 'canvas_publish'
out.mkdir(exist_ok=True)
for old in list(out.glob('batch_*.json')) + list(out.glob('I_batch_*.json')) + list(out.glob('II_batch_*.json')):
    old.unlink()
summary = []
for cv in CANVASES:
    folder_page = {f: pid for pid, _, fs in cv['pages'] for f in fs}
    by_page = {pid: [] for pid, _, _ in cv['pages']}
    for rel, b in info.items():
        pid = folder_page.get(b['folder'])
        if pid is None:
            continue
        if b['folder'] == 'adm' and re.match(r'ADM-B-', rel.split('/')[-1]):
            pid = 'adm-b'
        by_page[pid].append(rel)
        board_canvas.setdefault(rel, []).append(cv['key'])
    boards, order, notes, pages = {}, [], {}, []
    for pid, pname, _ in cv['pages']:
        rels = sorted(by_page[pid], key=sort_key)
        if not rels:
            continue
        pages.append({'id': pid, 'name': pname})
        x = y = row_h = row_w_max = 0
        for rel in rels:
            b = info[rel]
            if x > 0 and x + b['w'] > ROW_MAX:
                x, y, row_h = 0, y + row_h + GAP_Y, 0
            e = {'x': x, 'y': y, 'w': b['w'], 'h': b['h'], 'title': b['title'], 'page': pid}
            if b['kind'] in ('page', 'overview') or (b['w'] >= 1200 and b['kind'] != 'diagram'):
                e['expand'] = 'fill'
            if b['interactive']:
                e['is_interactive'] = True
            boards[rel] = e
            order.append(rel)
            x += b['w'] + GAP_X
            row_w_max = max(row_w_max, x - GAP_X)
            row_h = max(row_h, b['h'])
        notes[f'title-{pid}'] = {'x': 0, 'y': -300, 'text': pname, 'kind': 'title1', 'maxW': max(1440, row_w_max),
                                 'page': pid}
    if 'Main.dc.html' in order:
        order.remove('Main.dc.html')
        order.insert(0, 'Main.dc.html')
    existing = {}
    if cv['index'].exists():
        try:
            existing = json.loads(cv['index'].read_text(encoding='utf-8'))
        except Exception:
            existing = {}
    index = {
        'v': 3,
        'createdOnFiles': existing.get('createdOnFiles') or {'v': 1, 'at': NOW},
        'title': existing.get('title') or cv['title'],
        'launch': {'view': 'canvas', 'page': 'overview'},
        'pages': pages, 'boards': boards, 'order': order, 'notes': notes,
        'designSystems': existing.get('designSystems') or [
            {'title': 'Dream UI — DREAM DEV', 'namespace': 'dreamui', 'artifact': DS_URL, 'version': None,
             'copiedAt': NOW}],
    }
    cv['index'].parent.mkdir(parents=True, exist_ok=True)
    cv['index'].write_text(json.dumps(index, ensure_ascii=False, indent=1), encoding='utf-8')
    paths = [f'project/{r}' for r in order if r != 'Main.dc.html']
    B = 240
    for i in range(0, len(paths), B):
        (out / f'{cv["key"]}_batch_{i // B + 1}.json').write_text(
            json.dumps({p: p for p in paths[i:i + B]}, ensure_ascii=False), encoding='utf-8')
    total = len(boards) + 1 + 3
    summary.append(f'canvas {cv["key"]}: {len(boards)} boards / {len(pages)} pages, index '
                   f'{cv["index"].stat().st_size} B, files incl. index+DS {total} (limit 511), '
                   f'batches {(len(paths) + 239) // 240}')
    assert total <= 511, f'canvas {cv["key"]} over the file limit'

orphans = [r for r in info if r not in board_canvas]
URL = {cv['key']: cv['url'] for cv in CANVASES}


def link(rel, label=None):
    cvk = board_canvas[rel][0]  # Main/_shell live on both canvases: link canvas I
    return f'[{label or info[rel]["title"]}]({URL[cvk]}#artboard-{anchor(rel)})'


# ---------- inventory linking ----------
inv_text = INV.read_text(encoding='utf-8')
inv_ids = re.findall(r'^#### (SCR-[A-Z]+-\d+)', inv_text, re.M)
drawn = {}
for rel, b in info.items():
    for sid in b['screenIds']:
        sid = sid.strip().replace('SCR‑', 'SCR-').replace('‑', '-')
        drawn.setdefault(sid, []).append(rel)

REF = re.compile(r'\b(_shell|auth|dash|pos-m|pos|pick|cat|stk|pur|crm|fin|stf|anl|set|srv|adm|sys|mob|flow)/([A-Za-z0-9_-]+)(?:\.dc\.html)?')
RANGE = re.compile(r'SCR-([A-Z]+)-(\d+)\s*(?:…|\.\.\.|–|-)\s*(\d+)')
ONE = re.compile(r'SCR-[A-Z]+-\d+')


def resolve(folder, stem):
    if folder == '_shell' and stem == 'SHELL':
        return '_shell/shell-backoffice.dc.html'
    rel = f'{folder}/{stem}.dc.html'
    if rel in info:
        return rel
    # trim trailing words glued by the regex ("…-main" ok, "…-main-dialog" not a file)
    parts = stem.split('-')
    for k in range(len(parts) - 1, 1, -1):
        cand = f'{folder}/{"-".join(parts[:k])}.dc.html'
        if cand in info:
            return cand
    pref = sorted(r for r in info if r.startswith(f'{folder}/{stem.rstrip("-")}-'))
    return pref[0] if pref else None


def is_ru(s):
    cyr = len(re.findall(r'[А-Яа-яЁё]', s))
    lat = len(re.findall(r'[A-Za-z]', re.sub(REF, '', re.sub(r'SCR-[A-Z]+-\d+|[A-Z]{2,}-\d+|`[^`]*`', '', s))))
    return cyr >= lat


covered = {}
unresolved_refs = []
for p in patterns:
    head, _, tail = p.partition('→')
    ids = set()
    for m in RANGE.finditer(head):
        g, a, b = m.group(1), int(m.group(2)), int(m.group(3))
        w = len(m.group(2))
        ids |= {f'SCR-{g}-{n:0{w}d}' for n in range(a, b + 1)}
    ids |= set(ONE.findall(head))
    if not ids:
        continue
    refs = []
    for m in REF.finditer(tail):
        r = resolve(m.group(1), m.group(2))
        if r:
            refs.append(r)
        else:
            unresolved_refs.append(f'{m.group(0)}  ← {p[:80]}')
    qualifier = re.sub(r'SCR-[A-Z]+-\d+(\s*(…|\.\.\.)\s*\d+)?', '', head).strip(' ,;:()')
    for sid in ids:
        covered.setdefault(sid, []).append({'refs': refs, 'text': p, 'qual': qualifier, 'ru': is_ru(p)})

lines_out, stats = [], {'drawn': 0, 'pattern_only': 0, 'none': 0}
none_ids = []
MARK = '- **Макет:**'
MARK2 = '- **Макет (паттерн):**'
src_lines = inv_text.split('\n')
i = 0
while i < len(src_lines):
    line = src_lines[i]
    lines_out.append(line)
    m = re.match(r'^#### (SCR-[A-Z]+-\d+)', line)
    i += 1
    if not m:
        continue
    sid = m.group(1)
    # keep the meta line (`kind` · P · status) right under the heading
    if i < len(src_lines) and src_lines[i].startswith('`'):
        lines_out.append(src_lines[i])
        i += 1
    while i < len(src_lines) and (src_lines[i].startswith(MARK) or src_lines[i].startswith(MARK2)):
        i += 1  # drop lines from a previous run
    d = sorted(set(drawn.get(sid, [])), key=sort_key)
    c = covered.get(sid, [])
    if d:
        stats['drawn'] += 1
        lines_out.append(f'{MARK} ' + ' · '.join(link(r) for r in d))
    if c:
        parts = []
        for e in c:
            refs = [r for r in dict.fromkeys(e['refs']) if r not in d]
            if not refs and not d:
                continue
            if not refs:
                continue
            q = f'{e["qual"]} → ' if e['qual'] and e['ru'] else ''
            parts.append(q + ' + '.join(link(r) for r in refs))
        if parts:
            if not d:
                stats['pattern_only'] += 1
            lines_out.append(f'{MARK2} ' + ' · '.join(parts))
        elif not d:
            notdrawn = [e for e in c if not e['refs']]
            if notdrawn:
                stats['pattern_only'] += 1
                lines_out.append(f'{MARK} отдельно не рисовался (P2 / вне Phase Zero) — см. DESIGN_REVIEW')
            else:
                stats['none'] += 1
                none_ids.append(sid)
    elif not d:
        stats['none'] += 1
        none_ids.append(sid)

if WRITE_INV:
    INV.write_text('\n'.join(lines_out), encoding='utf-8', newline='\n')  # keep the inventory LF on Windows

manifest_ids = set(drawn) | set(covered)
unknown_ids = sorted(i for i in manifest_ids if i not in set(inv_ids))
(out / 'artboards.json').write_text(json.dumps({r: {**b, 'canvas': board_canvas.get(r)} for r, b in info.items()},
                                               ensure_ascii=False, indent=1), encoding='utf-8')
(out / 'coverage.json').write_text(json.dumps({
    'stats': stats, 'none': none_ids, 'unknownIdsInManifests': unknown_ids, 'unresolvedRefs': unresolved_refs,
    'notInManifest': not_in_manifest, 'manifestMissingOnDisk': manifest_missing, 'orphans': orphans},
    ensure_ascii=False, indent=1), encoding='utf-8')
print('\n'.join(summary))
print('inventory cards', len(inv_ids), stats, '| no layout:', len(none_ids), none_ids[:40])
print('unknown ids in manifests', len(unknown_ids), unknown_ids[:20])
print('unresolved pattern refs', len(unresolved_refs))
for u in unresolved_refs[:15]:
    print('  ', u)
print('not in manifest', not_in_manifest[:10], '| manifest missing on disk', manifest_missing[:10], '| orphans', orphans[:10])
