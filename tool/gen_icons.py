"""Generates lib/core/design/icons/dd_icons.g.dart from the Lucide sprites
inlined in the Dream UI canvas artboards.

    python -I tool/gen_icons.py            (from the repo root)

Every artboard (docs/phase0/canvas_src/canvas/project/**/*.dc.html) carries a
hidden <svg> with <symbol id="i-NAME" viewBox="0 0 24 24"> definitions. The
script collects the unique symbols (deduped by id; when one id has several
bodies the most frequent wins and the conflict is reported), converts every
element (path, circle, ellipse, rect incl. rx/ry, line, polyline, polygon) to
absolute M/L/C/Q/Z commands (arcs and round shapes become cubics) and writes
one const DdIconData per icon. Output is deterministic: run it twice, diff is
empty.

Encoding of DdIconData.commands (List<double>): an opcode followed by its
coordinates, 0 = moveTo x y, 1 = lineTo x y, 2 = cubicTo x1 y1 x2 y2 x y,
3 = quadTo x1 y1 x y, 4 = close.

Lucide is ISC licensed, see lib/core/design/icons/LICENSE-lucide.txt.
"""

from __future__ import annotations

import collections
import html
import pathlib
import re
import sys

from fontTools.pens.recordingPen import RecordingPen
from fontTools.svgLib.path import parse_path

sys.stdout.reconfigure(encoding="utf-8")

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "docs" / "phase0" / "canvas_src" / "canvas" / "project"
OUT = ROOT / "lib" / "core" / "design" / "icons" / "dd_icons.g.dart"

K = 0.5522847498307936  # cubic approximation of a quarter circle

SYMBOL_RE = re.compile(r'<symbol\b([^>]*)>(.*?)</symbol>', re.S)
ATTR_RE = re.compile(r'([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*"([^"]*)"')
ELEM_RE = re.compile(r'<([a-zA-Z]+)\b([^>]*?)/?>', re.S)

DART_RESERVED = {
    "abstract", "as", "assert", "async", "await", "break", "case", "catch",
    "class", "const", "continue", "covariant", "default", "deferred", "do",
    "dynamic", "else", "enum", "export", "extends", "extension", "external",
    "factory", "false", "final", "finally", "for", "function", "get", "hide",
    "if", "implements", "import", "in", "interface", "is", "late", "library",
    "mixin", "new", "null", "on", "operator", "part", "required", "rethrow",
    "return", "set", "show", "static", "super", "switch", "sync", "this",
    "throw", "true", "try", "typedef", "var", "void", "while", "with", "yield",
    "byName", "all", "hashCode", "runtimeType", "toString", "noSuchMethod",
}


def attrs(text: str) -> dict[str, str]:
    return {k: html.unescape(v) for k, v in ATTR_RE.findall(text)}


def num(a: dict[str, str], key: str, default: float = 0.0) -> float:
    v = a.get(key)
    if v is None or v == "":
        return default
    return float(v.replace("px", ""))


def ellipse_cmds(cx: float, cy: float, rx: float, ry: float) -> list[tuple]:
    kx, ky = rx * K, ry * K
    return [
        ("M", cx + rx, cy),
        ("C", cx + rx, cy + ky, cx + kx, cy + ry, cx, cy + ry),
        ("C", cx - kx, cy + ry, cx - rx, cy + ky, cx - rx, cy),
        ("C", cx - rx, cy - ky, cx - kx, cy - ry, cx, cy - ry),
        ("C", cx + kx, cy - ry, cx + rx, cy - ky, cx + rx, cy),
        ("Z",),
    ]


def rect_cmds(x: float, y: float, w: float, h: float, rx: float, ry: float) -> list[tuple]:
    rx = min(rx, w / 2)
    ry = min(ry, h / 2)
    if rx <= 0 or ry <= 0:
        return [("M", x, y), ("L", x + w, y), ("L", x + w, y + h), ("L", x, y + h), ("Z",)]
    kx, ky = rx * K, ry * K
    r, b = x + w, y + h
    return [
        ("M", x + rx, y),
        ("L", r - rx, y),
        ("C", r - rx + kx, y, r, y + ry - ky, r, y + ry),
        ("L", r, b - ry),
        ("C", r, b - ry + ky, r - rx + kx, b, r - rx, b),
        ("L", x + rx, b),
        ("C", x + rx - kx, b, x, b - ry + ky, x, b - ry),
        ("L", x, y + ry),
        ("C", x, y + ry - ky, x + rx - kx, y, x + rx, y),
        ("Z",),
    ]


def path_cmds(d: str) -> list[tuple]:
    pen = RecordingPen()
    parse_path(d, pen)
    out: list[tuple] = []
    for op, pts in pen.value:
        if op == "moveTo":
            out.append(("M", *pts[0]))
        elif op == "lineTo":
            out.append(("L", *pts[0]))
        elif op == "curveTo":
            if len(pts) != 3:
                raise ValueError(f"polybezier in {d!r}")
            out.append(("C", *pts[0], *pts[1], *pts[2]))
        elif op == "qCurveTo":
            if len(pts) != 2:
                raise ValueError(f"implied quadratic in {d!r}")
            out.append(("Q", *pts[0], *pts[1]))
        elif op == "closePath":
            out.append(("Z",))
        elif op == "endPath":
            pass
        else:
            raise ValueError(f"unknown pen op {op}")
    return out


def points(text: str) -> list[float]:
    return [float(t) for t in re.split(r"[\s,]+", text.strip()) if t]


def element_cmds(tag: str, a: dict[str, str]) -> list[tuple]:
    if tag == "path":
        return path_cmds(a["d"])
    if tag == "circle":
        r = num(a, "r")
        return ellipse_cmds(num(a, "cx"), num(a, "cy"), r, r)
    if tag == "ellipse":
        return ellipse_cmds(num(a, "cx"), num(a, "cy"), num(a, "rx"), num(a, "ry"))
    if tag == "rect":
        rx = a.get("rx")
        ry = a.get("ry")
        rxv = float(rx) if rx else (float(ry) if ry else 0.0)
        ryv = float(ry) if ry else rxv
        return rect_cmds(num(a, "x"), num(a, "y"), num(a, "width"), num(a, "height"), rxv, ryv)
    if tag == "line":
        return [("M", num(a, "x1"), num(a, "y1")), ("L", num(a, "x2"), num(a, "y2"))]
    if tag in ("polyline", "polygon"):
        p = points(a["points"])
        cmds: list[tuple] = [("M", p[0], p[1])]
        for i in range(2, len(p) - 1, 2):
            cmds.append(("L", p[i], p[i + 1]))
        if tag == "polygon":
            cmds.append(("Z",))
        return cmds
    raise ValueError(f"unsupported element <{tag}>")


def symbol_cmds(name: str, body: str) -> list[tuple]:
    cmds: list[tuple] = []
    for tag, rest in ELEM_RE.findall(body):
        a = attrs(rest)
        extra = set(a) - {"d", "cx", "cy", "r", "rx", "ry", "x", "y", "width",
                          "height", "x1", "y1", "x2", "y2", "points"}
        if extra:
            print(f"  note: i-{name} <{tag}> ignores attributes {sorted(extra)}")
        cmds.extend(element_cmds(tag, a))
    return cmds


def fmt(v: float) -> str:
    v = round(v, 3)
    if v == 0:
        v = 0.0  # no -0
    s = f"{v:.3f}".rstrip("0").rstrip(".")
    return s if s not in ("", "-") else "0"


OPCODE = {"M": 0, "L": 1, "C": 2, "Q": 3, "Z": 4}


def encode(cmds: list[tuple]) -> list[str]:
    out: list[str] = []
    for c in cmds:
        out.append(str(OPCODE[c[0]]))
        out.extend(fmt(v) for v in c[1:])
    return out


def dart_name(name: str) -> str:
    parts = re.split(r"[-_]+", name)
    s = parts[0] + "".join(p[:1].upper() + p[1:] for p in parts[1:])
    if s[0].isdigit():
        s = "i" + s
    if s in DART_RESERVED:
        s += "Icon"
    return s


def collect() -> tuple[dict[str, str], list[str]]:
    bodies: dict[str, collections.Counter] = collections.defaultdict(collections.Counter)
    files = sorted(SRC.rglob("*.dc.html"))
    for f in files:
        text = f.read_text(encoding="utf-8")
        for head, body in SYMBOL_RE.findall(text):
            a = attrs(head)
            sid = a.get("id", "")
            if not sid.startswith("i-"):
                continue
            if a.get("viewBox", "").split() != ["0", "0", "24", "24"]:
                raise ValueError(f"{sid} in {f}: unexpected viewBox {a.get('viewBox')}")
            bodies[sid[2:]][re.sub(r"\s+", " ", body.strip())] += 1
    chosen: dict[str, str] = {}
    conflicts: list[str] = []
    for name in sorted(bodies):
        counter = bodies[name]
        # most frequent; ties broken by text so the output stays deterministic
        best = sorted(counter.items(), key=lambda kv: (-kv[1], kv[0]))[0][0]
        if len(counter) > 1:
            conflicts.append(f"i-{name}: {len(counter)} bodies {sorted(counter.values(), reverse=True)}")
        chosen[name] = best
    print(f"{len(files)} artboards, {len(chosen)} unique icons")
    return chosen, conflicts


def main() -> None:
    chosen, conflicts = collect()
    for c in conflicts:
        print(f"  conflict (most frequent kept): {c}")
    fields: list[tuple[str, str, list[str]]] = []
    seen: dict[str, str] = {}
    for name, body in chosen.items():
        field = dart_name(name)
        if field in seen:
            raise ValueError(f"field clash {field}: {seen[field]} / {name}")
        seen[field] = name
        cmds = symbol_cmds(name, body)
        if not cmds:
            raise ValueError(f"i-{name} is empty")
        fields.append((field, name, encode(cmds)))

    lines = [
        "// GENERATED by tool/gen_icons.py from the canvas sprites",
        "// (docs/phase0/canvas_src/canvas/project/**/*.dc.html). Do not edit by hand.",
        "//",
        "// Icon geometry: Lucide (https://lucide.dev), ISC license,",
        "// see lib/core/design/icons/LICENSE-lucide.txt.",
        "//",
        "// Commands: opcode then coordinates in the 24x24 viewBox:",
        "// 0 moveTo x y, 1 lineTo x y, 2 cubicTo x1 y1 x2 y2 x y, 3 quadTo x1 y1 x y, 4 close.",
        "// ignore_for_file: lines_longer_than_80_chars",
        "",
        "import 'dd_icon.dart';",
        "",
        f"/// Lucide icons used by the Dream UI artboards ({len(fields)} icons).",
        "/// Draw one with `DdIcon(DdIcons.chevronRight)`.",
        "abstract final class DdIcons {",
    ]
    for field, name, data in fields:
        lines.append(f"  /// Lucide `{name}`.")
        lines.append(f"  static const DdIconData {field} = DdIconData('{name}', <double>[{', '.join(data)}]);")
    lines.append("")
    lines.append("  /// Every icon by its Lucide name (`'chevron-right'`).")
    lines.append("  static const Map<String, DdIconData> byName = <String, DdIconData>{")
    for field, name, _ in fields:
        lines.append(f"    '{name}': {field},")
    lines.append("  };")
    lines.append("}")
    lines.append("")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_bytes("\n".join(lines).encode("utf-8"))
    print(f"wrote {OUT.relative_to(ROOT).as_posix()} ({len(fields)} icons)")


if __name__ == "__main__":
    main()
