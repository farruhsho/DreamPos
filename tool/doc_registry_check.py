#!/usr/bin/env python3
"""doc_registry_check -- registry consistency checker for docs/phase0 (read-only, stdlib only).

Usage (from the repository root):
    python -I tool/doc_registry_check.py docs/phase0 [--json out.json] [--include-dr]
Prints the registry sizes and every finding; exit code 1 when a finding remains outside the
non-normative bucket and the ALLOW list below, 0 when the documents are consistent.

Extracts the name registries from the source documents and checks that every other
document uses exactly those names.

  Registry sources
    tables            DATABASE_SCHEMA  ##### headings (backticked names)
    conflict kinds    DATABASE_SCHEMA  §5.10.7 «Реестр видов конфликтов»
    Firestore paths   DATABASE_SCHEMA  §6.2 target tree (indented code block) + §6.x headings
    permission keys   USER_ROLES       catalog rows «| N | `key` |» (§3, §9.2) + §3.25 self.*
    audit codes       USER_ROLES       §12.3 catalog (first column)
    platform actions  DATABASE_SCHEMA  §6.5 `platform_audit` row + SUBSCRIPTION_LOGIC §9
    error codes       BUSINESS_LOGIC   rows «| ERR-Mxx-nnn |»
    vocabulary        every backticked token of DB + UR + SA (effect kinds, columns, enums, settings ...)
    stale names       STALE_FIXED + DB/UR/SA «прежнее/прежде/≙ `x`» + UR §12.3 «Синонимы ... не используются»
                      (a former name that DB/UR/SA still use on a non-history line is dropped)

  Checks on every *.md (DESIGN_REVIEW excluded unless --include-dr: it is the history log)
    S  stale name on a line without history/negation wording
    P  dotted key with a permission prefix (UR §2.2) on a «прав»/permission line, unknown to every registry
    A  dotted code on an «аудит»/audit line that is neither a UR §12.3 code nor a platform action
    C  snake_case token on a «конфликт»/sync_conflicts line that is not a §5.10.7 kind and unknown to DB/UR/SA
    E  ERR-Mxx-nnn used but not defined in a BL error table
    F  Firestore path whose collection chain does not match the §6.2 tree
    T  plural snake_case table-like token on a «таблиц» line that DB/UR/SA never mention
  Lines saying «ненормативно» / «нет в схеме» go to a separate, expected bucket.

Known false positives are listed in ALLOW (file, token) with the reason; add to it only after checking
the line by hand (a mapping table of old -> new names, a resolved-discrepancy row, a package name).
"""
import json
import re
import sys
from collections import defaultdict
from pathlib import Path

HY = "[-‐‑‒–]"
BT = re.compile(r"`([^`\n]{1,160})`")
HISTORY = re.compile(
    r"прежн|прежде|отмен|отклон|не использ|не вводит|вместо|→|~~|снят|было|≙|объедин|замен|устар|"
    r"переименов|legacy|старо|синоним|исправлен|не путать|ранее|бывш|удал[её]н|нет\b|не пишется|↔|расхожд|\(было\)|старый ключ|отверг|не нужен|сравнен", re.I)
NONNORM = re.compile(r"ненорматив|нет в схеме", re.I)
STALE_FIXED = {
    "platform_audit_log": "platform_audit (DB §6.5, UR §12.5)",
    "platform_audit_logs": "platform_audit (DB §6.5)",
    "support_grants": "orgs/{orgId}/support_sessions (DB §6.3.8)",
    "Authorizer": "PermissionGuard (SA, UR §2.6)",
    "period_closings": "period_locks.gl_checksums_json (DB §5.6.4)",
    "count_moved_between_zones": "count_moved_during (INV, UF ПР-UF-26)",
}
GENERIC_OK = {"employee_id", "archived_at"}   # ordinary column names, "former" only in one local context
STALE_PREFIX = {"fact_": "agg_* (DB §7.5: local aggregates are agg_*)"}
# DB §7.5 (XDOC-17): COMPLETE_MODULE_MAP declares `fact_*` as its logical names, read as `agg_*`.
STALE_PREFIX_OK_IN = {"fact_": {"COMPLETE_MODULE_MAP.md"}}
# Confirmed false positives (checked 2026-11-29): (file, token) -> reason.
ALLOW = {
    ("SUBSCRIPTION_LOGIC.md", "platform_audit_log"): "old -> new name mapping table (SUB §6)",
    ("SUBSCRIPTION_LOGIC.md", "platform_audit_logs"): "old -> new name mapping table (SUB §6)",
    ("SUBSCRIPTION_LOGIC.md", "plans/trial"): "old -> new Firestore path mapping table (SUB §6)",
    ("COMPLETE_SCREEN_INVENTORY.md", "devices.manage"): "old -> new permission key mapping table",
    ("BUSINESS_LOGIC.md", "pos.parked_restore"): "resolved-discrepancy row (old schema names quoted)",
    ("BUSINESS_LOGIC.md", "pos.parked_delete"): "resolved-discrepancy row (old schema names quoted)",
    ("BUSINESS_LOGIC.md", "fact_*"): "mapping row Р-3: CMM fact_* -> DB agg_*",
    ("UI_UX_DESIGN_SYSTEM.md", "two_dimensional_scrollables"): "Flutter package name, not a table",
}
NOT_CODE_PREFIX = {"data_json", "details", "lines", "sync_state", "metrics_daily", "audit_log", "platform_audit"}


STALE_FS_ROOTS = {"stores", "billing", "licenses", "plans", "plan_versions", "platform", "console_orgs",
                  "platform_metrics", "support_requests", "platform_audit_log", "platform_audit_logs"}


def seg_eq(a, b):
    return a == b or a == "*" or b == "*"


def fs_match(n, fs):
    """n (normalized doc path, possibly relative) aligns with a contiguous run of some tree chain."""
    for c in fs:
        for off in range(0, len(c) - len(n) + 1):
            if all(seg_eq(x, y) for x, y in zip(n, c[off:off + len(n)])):
                return True
    return False


def audit_ctx(line, tok):
    """The token stands where an audit code stands: «аудит»/audit_log/platform_audit occurs at most
    90 chars before it, with no «событ»/event/module/notification word or table cell border in between."""
    pos = line.find("`" + tok + "`")
    before = line[max(0, pos - 90):pos]
    last = None
    for last in re.finditer(r"[Аа]удит|audit_log|platform_audit", before):
        pass
    if last is None:
        return False
    return not re.search(r"событ|event|модул|module|уведомл|notification|\||;", before[last.end():], re.I)


def read(p):
    return p.read_text(encoding="utf-8").replace("\r\n", "\n").split("\n")


def section(lines, start_re, stop_re):
    out, on = [], False
    for i, l in enumerate(lines):
        if not on and re.search(start_re, l):
            on = True
        elif on and re.search(stop_re, l):
            break
        if on:
            out.append((i + 1, l))
    return out


def cells(row):
    return [c.strip() for c in row.strip().strip("|").split("|")]


def norm_path(p):
    segs = [s for s in p.strip().strip("/").split("/") if s]
    return tuple("*" if ("{" in s or "<" in s) else s for s in segs)


# ---------------------------------------------------------------- registries
def reg_tables(db):
    t = set()
    for l in db:
        if l.startswith("#####"):
            t.update(x for x in BT.findall(l) if re.fullmatch(r"[a-z][a-z0-9_]*", x))
    return t


def reg_conflicts(db):
    kinds, stale = set(), {}
    for _, l in section(db, r"Реестр видов конфликтов", r"^Добавление вида"):
        if l.startswith("| `"):
            first = cells(l)[0]
            kinds.update(BT.findall(first))
            for m in re.finditer(r"(?:прежнее|≙)\s+`([a-z_]+)`", l):
                stale[m.group(1)] = "conflict kind " + first
    return kinds, stale


def reg_firestore(db):
    chains, stack, inside = set(), [], False
    for _, l in section(db, r"^#### §6\.2\.", r"^#### §6\.3\."):
        if l.startswith("```"):
            if inside:
                break
            inside = True
            continue
        if inside and l.strip():
            ind = (len(l) - len(l.lstrip(" "))) // 2
            stack = stack[:ind] + [l.strip().split()[0]]
            chains.add(norm_path("/".join(stack)))
    for l in db:
        if l.startswith("##### §6."):
            chains.update(norm_path(x) for x in BT.findall(l) if "/" in x)
    return {c for c in chains if c}


def reg_permissions(ur):
    keys, prefixes = set(), set()
    for l in ur:
        m = re.match(r"\|\s*(?:\d+|P\d+|S\d+)\s*\|\s*`([a-z][a-z0-9_.*]*)`", l)
        if m:
            keys.add(m.group(1))
    for _, l in section(ur, r"^### 2\.2 ", r"^### 2\.3 "):
        prefixes.update(x.split(".")[0] for x in BT.findall(l) if x.endswith(".") or x.endswith("*"))
    for _, l in section(ur, r"^### 3\.25 ", r"^### 3\.26 "):
        keys.update(x for x in BT.findall(l) if x.startswith("self."))
    return keys, {p for p in prefixes if p}


def expand_slash(tok):
    """`finance.account_create/update/close` -> finance.account_create, finance.account_update, ..."""
    parts = tok.split("/")
    first = parts[0]
    base = first[:max(first.rfind("."), first.rfind("_")) + 1]
    return {first} | {base + p for p in parts[1:] if re.fullmatch(r"[a-z_]+", p)}


def reg_audit(ur):
    codes, stale = set(), {}
    for _, l in section(ur, r"^### 12\.3 ", r"^### 12\.4 "):
        if re.match(r"\|\s*`[a-z]", l):
            for tok in BT.findall(cells(l)[0]):
                codes.update(expand_slash(tok))
    para = " ".join(l for _, l in section(ur, r"^\*\*Правило кодов", r"^\*\*Вход и сеансы"))
    m = re.search(r"Синонимы.*?не используются\**:(.*?)Коды аудита не совпадают", para)
    if m:
        for a, b, c in re.findall(r"`([a-z_.]+)`(?:/`([a-z_.]+)`)?\s*→\s*`([a-z_.]+)`", m.group(1)):
            stale[a] = "audit code " + c
            if b:
                stale[b] = "audit code (pair of " + c + ")"
    return codes, stale


def reg_platform_actions(db, sub):
    acts = set()
    for _, l in section(db, r"^#### §6\.5\.", r"^#### §6\.6\."):
        if "platform_audit/" in l:
            acts.update(x for x in BT.findall(l) if "." in x and "/" not in x)
    for _, l in section(sub, r"^## 9\. ", r"^## 10\. "):
        acts.update(x for x in BT.findall(l) if re.fullmatch(r"[a-z_]+(\.[a-z_*]+)+", x))
    return acts


def reg_errors(bl):
    out = set()
    for l in bl:
        m = re.match(r"\|\s*(ERR" + HY + r"M\d+" + HY + r"\d+)\s*\|", l)
        if m:
            out.add(re.sub(HY, "-", m.group(1)))
    return out


def reg_stale_marked(lines):
    st = {}
    for l in lines:
        for m in re.finditer(r"(?:прежнее имя|прежнее|прежде|≙)\s+(?:[А-Яа-я ]{0,30}\s)?`([A-Za-z_][\w.]*)`", l):
            st.setdefault(m.group(1), "marked as former name")
    return st


def vocab(lines, live_only=False):
    out = set()
    for l in lines:
        if live_only and HISTORY.search(l):
            continue
        for x in BT.findall(l):
            out.add(x)
            out.update(re.findall(r"[A-Za-z_][\w.]*", x))
    return out


# ---------------------------------------------------------------- checks
def main(argv):
    sys.stdout.reconfigure(encoding="utf-8")
    root = Path(argv[1])
    include_dr = "--include-dr" in argv
    jpath = argv[argv.index("--json") + 1] if "--json" in argv else None
    docs = {p.name: read(p) for p in sorted(root.glob("*.md"))}
    db, ur, sa, bl = (docs["DATABASE_SCHEMA.md"], docs["USER_ROLES_AND_PERMISSIONS.md"],
                      docs["SYSTEM_ARCHITECTURE.md"], docs["BUSINESS_LOGIC.md"])

    tables = reg_tables(db)
    conflicts, conf_stale = reg_conflicts(db)
    fs = reg_firestore(db)
    fs_names = {s for c in fs for s in c if s != "*"}
    perms, prefixes = reg_permissions(ur)
    audits, aud_stale = reg_audit(ur)
    plat = reg_platform_actions(db, docs["SUBSCRIPTION_LOGIC.md"])
    errors = reg_errors(bl)
    voc = vocab(db) | vocab(ur) | vocab(sa)
    live_voc = vocab(db, True)          # DB is the source of names

    marked = {}
    for src in (db, ur, sa):
        marked.update(reg_stale_marked(src))
    marked.update(conf_stale)
    marked.update(aud_stale)
    registry = tables | conflicts | perms | audits | plat
    stale = dict(STALE_FIXED)
    for k, v in marked.items():
        if k in registry or k in live_voc or len(k) <= 3 or k.endswith(".dart") or k in GENERIC_OK:
            continue
        if "_" in k or "." in k or k[:1].isupper():
            stale.setdefault(k, v)

    regs = dict(tables=len(tables), conflict_kinds=len(conflicts), firestore_chains=len(fs),
                permission_keys=len(perms), permission_prefixes=len(prefixes), audit_codes=len(audits),
                platform_actions=len(plat), error_codes=len(errors), stale_names=len(stale), vocabulary=len(voc))
    findings, nonnorm = defaultdict(list), []

    def block(lines, i):
        """the contiguous '>' quote block (max 8 lines up) that line i (1-based) belongs to, as one string"""
        if not lines[i - 1].startswith(">"):
            return lines[i - 1]
        j = i - 1
        while j > 0 and lines[j - 1].startswith(">") and i - j < 8:
            j -= 1
        k = i
        while k < len(lines) and lines[k].startswith(">") and k - i < 2:
            k += 1
        return " ".join(lines[j:k])

    cur = [""]

    def add(code, fn, ln, tok, line, note="", blk=""):
        if (fn, tok) in ALLOW:
            return
        if code in ("S", "T") and any(tok.startswith(p) and fn in f for p, f in STALE_PREFIX_OK_IN.items()):
            return
        rec = dict(check=code, file=fn, line=ln, token=tok, note=note, text=line.strip()[:240])
        (nonnorm if NONNORM.search(blk or cur[0] or line) else findings[code]).append(rec)

    stale_res = [(n, r, re.compile(r"(?<![\w.])" + re.escape(n) + r"(?![\w])")) for n, r in stale.items()]
    stale_res += [(p + "*", r, re.compile(r"`" + re.escape(p) + r"[a-z_]+`")) for p, r in STALE_PREFIX.items()]
    for fn, lines in docs.items():
        if fn == "DESIGN_REVIEW.md" and not include_dr:
            continue
        is_src = fn in ("DATABASE_SCHEMA.md", "USER_ROLES_AND_PERMISSIONS.md", "SYSTEM_ARCHITECTURE.md")
        for i, l in enumerate(lines, 1):
            hist = bool(HISTORY.search(l))
            blk = block(lines, i)
            cur[0] = blk
            ctx = hist or bool(HISTORY.search(blk))
            if not ctx:
                for name, repl, rx in stale_res:
                    if rx.search(l):
                        add("S", fn, i, name, l, "use " + repl, blk)
            for m in re.finditer(r"ERR" + HY + r"M\d+" + HY + r"\d+", l):
                c = re.sub(HY, "-", m.group(0))
                if c not in errors:
                    add("E", fn, i, c, l, "not defined in a BL ERR table")
            if is_src or ctx:
                continue
            for t0 in (t.strip() for t in BT.findall(l)):
                if "/" in t0 and re.fullmatch(r"/?[a-z_]+(/[\w{}<>\-]+)+/?", t0) \
                        and not re.match(r"(lib|test|docs|firebase|tool|assets)/", t0):
                    n = norm_path(t0)
                    looks_fs = "{" in t0 or n[0] in fs_names or n[0] in STALE_FS_ROOTS
                    if len(n) >= 2 and looks_fs and not fs_match(n, fs):
                        add("F", fn, i, t0, l, "collection chain not in DB §6.2 tree")
                if re.fullmatch(r"[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*){1,3}", t0) and not t0.endswith(".dart"):
                    pre = t0.split(".")[0]
                    known = t0 in perms or t0 in audits or t0 in plat or t0 in voc
                    limit_of_perm = any(t0.startswith(k + ".") for k in perms)      # `perm.limit_param`
                    if pre in prefixes and not known and not limit_of_perm and pre not in tables \
                            and re.search(r"прав[оа]?\b|прав |permission", l, re.I):
                        add("P", fn, i, t0, l, "permission-prefixed key not in UR catalog")
                    if not known and pre not in tables and pre not in NOT_CODE_PREFIX and audit_ctx(l, t0):
                        add("A", fn, i, t0, l, "not in UR §12.3 / DB §6.5 / SUB §9")
                if re.fullmatch(r"[a-z][a-z0-9]*(_[a-z0-9]+)+", t0) and t0 not in conflicts and re.search(
                        r"(конфликт[а-я]*|sync_conflicts\.kind\s*=?|kind\s*=)\s*[«(]?`" + re.escape(t0) + "`", l, re.I) \
                        and re.search(r"конфликт|sync_conflicts", l, re.I):
                    add("C", fn, i, t0, l, "not in DB §5.10.7 conflict registry")
                if re.fullmatch(r"[a-z][a-z0-9]*(_[a-z0-9]+)+s", t0) and re.search(r"таблиц", l) and t0 not in voc:
                    add("T", fn, i, t0, l, "table-like name unknown to DB/UR/SA")

    total = sum(len(v) for v in findings.values())
    print("registries:", json.dumps(regs, ensure_ascii=False))
    for code in sorted(findings):
        print(f"\n== {code}: {len(findings[code])}")
        for r in findings[code]:
            print(f"  {r['file']}:{r['line']}  `{r['token']}`  ({r['note']})  | {r['text'][:160]}")
    print(f"\n== non-normative (expected, not counted): {len(nonnorm)}")
    if jpath:
        Path(jpath).write_text(json.dumps(dict(registries=regs, findings=findings, nonnormative=nonnorm,
                                               stale=stale), ensure_ascii=False, indent=1), encoding="utf-8")
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
