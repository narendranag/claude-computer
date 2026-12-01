#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""render.py — draw the README diagrams as hand-laid SVG, in light and dark variants.

Usage:
  docs/diagrams/render.py            writes <name>.svg and <name>-dark.svg next to this file

Four diagrams: hero (the first hour), product (the product and your instance), loop (the daily loop)
and packs (the core and the packs). The SVGs are build output; this file is the source. Edit the data
tables below, rerun, commit both. It exits 1 when a label is too wide for its box.
Fonts are system stacks (no web fonts), so the SVGs render the same on GitHub and in a blog.
"""

from __future__ import annotations

import sys
from html import escape
from pathlib import Path

OUT = Path(__file__).resolve().parent
SANS = "Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', Helvetica, Arial, sans-serif"
MONO = "ui-monospace, 'SF Mono', SFMono-Regular, Menlo, Consolas, monospace"


# ---------------------------------------------------------------------------
# Themes
# ---------------------------------------------------------------------------

LIGHT = dict(
    bg="#FBFAF7", card="#FFFFFF", sunk="#F3F1EC", ink="#1C1B19", muted="#6E6A63", faint="#A39E95",
    line="#E3DFD6", strong="#CFC9BD",
    git="#3355D1", r2="#D2740B", crypt="#9A3BB0", local="#9C978E",
    human="#C4461B", hand="#B07A12", claude="#2F5BD3",
    human_bg="#FBEEE8", hand_bg="#FAF3E3", claude_bg="#EDF1FC",
    rebuild_ink="#FFFFFF", accent="#0E7C66", accent_bg="#E4F3EF", tint=0.08,
)
DARK = dict(
    bg="#141417", card="#1D1D22", sunk="#18181C", ink="#ECEAE4", muted="#A29E95", faint="#6F6B64",
    line="#2E2D34", strong="#403F47",
    git="#7C9BFF", r2="#F2A444", crypt="#D48BE6", local="#8F8A82",
    human="#F08A62", hand="#E3B452", claude="#86A6FF",
    human_bg="#2A1D18", hand_bg="#28220F", claude_bg="#1A2032",
    rebuild_ink="#141417", accent="#4FD1B0", accent_bg="#15302A", tint=0.14,
)


# ---------------------------------------------------------------------------
# SVG primitives
# ---------------------------------------------------------------------------

class SVG:
    def __init__(self, w: int, h: int, t: dict, title: str, desc: str):
        self.w, self.h, self.t = w, h, t
        self.parts: list[str] = []
        self.title, self.desc = title, desc
        self.markers: set[str] = set()

    def add(self, s: str) -> None:
        self.parts.append(s)

    def marker(self, color: str) -> str:
        mid = "m" + color.lstrip("#")
        self.markers.add(color)
        return f"url(#{mid})"

    def render(self) -> str:
        defs = "".join(
            f'<marker id="m{c.lstrip("#")}" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="7" markerHeight="7" '
            f'orient="auto-start-reverse"><path d="M1,1 L9,5 L1,9 z" fill="{c}"/></marker>'
            for c in sorted(self.markers)
        )
        hatch = (
            f'<pattern id="hatch" width="8" height="8" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">'
            f'<line x1="0" y1="0" x2="0" y2="8" stroke="{self.t["line"]}" stroke-width="3"/></pattern>'
        )
        return (
            f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {self.w} {self.h}" width="{self.w}" height="{self.h}" '
            f'role="img" aria-labelledby="t d" font-family="{SANS}">'
            f'<title id="t">{escape(self.title)}</title><desc id="d">{escape(self.desc)}</desc>'
            f"<defs>{defs}{hatch}</defs>"
            f'<rect width="{self.w}" height="{self.h}" fill="{self.t["bg"]}"/>' + "".join(self.parts) + "</svg>\n"
        )

    # shapes ---------------------------------------------------------------
    def rect(self, x, y, w, h, r=10, fill=None, stroke=None, sw=1, dash=None, opacity=None):
        a = f'x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill or "none"}"'
        if stroke:
            a += f' stroke="{stroke}" stroke-width="{sw}"'
        if dash:
            a += f' stroke-dasharray="{dash}"'
        if opacity is not None:
            a += f' fill-opacity="{opacity}"'
        self.add(f"<rect {a}/>")

    def line(self, x1, y1, x2, y2, stroke, sw=1, dash=None, end=False, start=False, cap="round"):
        a = f'x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{stroke}" stroke-width="{sw}" stroke-linecap="{cap}"'
        if dash:
            a += f' stroke-dasharray="{dash}"'
        if end:
            a += f' marker-end="{self.marker(stroke)}"'
        if start:
            a += f' marker-start="{self.marker(stroke)}"'
        self.add(f"<line {a}/>")

    def path(self, d, stroke, sw=1.5, dash=None, end=False, start=False, fill="none", opacity=None):
        a = f'd="{d}" fill="{fill}" stroke="{stroke}" stroke-width="{sw}" stroke-linecap="round" stroke-linejoin="round"'
        if dash:
            a += f' stroke-dasharray="{dash}"'
        if end:
            a += f' marker-end="{self.marker(stroke)}"'
        if start:
            a += f' marker-start="{self.marker(stroke)}"'
        if opacity is not None:
            a += f' stroke-opacity="{opacity}"'
        self.add(f"<path {a}/>")

    def text(self, x, y, s, size=13, weight=400, fill=None, anchor="start", mono=False, ls=None, italic=False, upper=False):
        s = s.upper() if upper else s
        a = f'x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" fill="{fill or self.t["ink"]}" text-anchor="{anchor}"'
        if mono:
            a += f' font-family="{MONO}"'
        if ls:
            a += f' letter-spacing="{ls}"'
        if italic:
            a += ' font-style="italic"'
        self.add(f"<text {a}>{escape(s)}</text>")

    def pill(self, x, y, label, color, filled=False, size=10.5, pad=8, h=20, mono=False, width=None):
        w = width or int(len(label) * size * (0.62 if mono else 0.58) + pad * 2)
        if filled:
            self.rect(x, y, w, h, r=h / 2, fill=color)
            self.text(x + w / 2, y + h / 2 + size * 0.36, label, size, 600, self.t["rebuild_ink"], "middle", mono)
        else:
            self.rect(x, y, w, h, r=h / 2, fill=color, opacity=self.t["tint"], stroke=color, sw=1)
            self.text(x + w / 2, y + h / 2 + size * 0.36, label, size, 600, color, "middle", mono)
        return w

    def header(self, overline, title, sub, x=48):
        self.text(x, 58, overline, 11.5, 700, self.t["accent"], ls="0.14em", upper=True)
        self.text(x, 92, title, 27, 650, ls="-0.01em")
        for i, line in enumerate(sub if isinstance(sub, list) else [sub]):
            self.text(x, 120 + i * 20, line, 14.5, 400, self.t["muted"])

    # icons (drawn in a 20x20 box at x,y) ------------------------------------
    def icon_laptop(self, x, y, c):
        self.rect(x + 3, y + 3, 14, 10, r=1.5, stroke=c, sw=1.6)
        self.path(f"M{x+1},{y+16} L{x+19},{y+16}", c, 1.8)

    def icon_desktop(self, x, y, c):
        self.rect(x + 1, y + 2, 18, 12, r=1.5, stroke=c, sw=1.6)
        self.path(f"M{x+10},{y+14} L{x+10},{y+18} M{x+6},{y+18} L{x+14},{y+18}", c, 1.6)

    def icon_server(self, x, y, c):
        for i in range(3):
            self.rect(x + 2, y + 1 + i * 6.2, 16, 5, r=1.2, stroke=c, sw=1.4)
            self.add(f'<circle cx="{x+5.5}" cy="{y+3.5+i*6.2}" r="0.9" fill="{c}"/>')

    def icon_key(self, x, y, c):
        self.add(f'<circle cx="{x+6}" cy="{y+10}" r="4.2" fill="none" stroke="{c}" stroke-width="1.8"/>')
        self.path(f"M{x+10},{y+10} L{x+19},{y+10} M{x+16},{y+10} L{x+16},{y+14} M{x+19},{y+10} L{x+19},{y+13}", c, 1.8)

    def icon_plane(self, x, y, c):
        self.path(f"M{x+1},{y+9} L{x+19},{y+2} L{x+14},{y+18} L{x+9},{y+12} Z M{x+9},{y+12} L{x+19},{y+2}", c, 1.5)

    def icon_lock(self, x, y, c, s=1.0):
        self.rect(x + 3 * s, y + 8 * s, 12 * s, 9 * s, r=2 * s, fill=c)
        self.path(f"M{x+5.5*s},{y+8*s} L{x+5.5*s},{y+5.5*s} A{3.5*s},{3.5*s} 0 0 1 {x+12.5*s},{y+5.5*s} L{x+12.5*s},{y+8*s}", c, 1.6 * s)

    def icon_repo(self, x, y, c):
        self.add(f'<circle cx="{x+5}" cy="{y+4}" r="2.2" fill="none" stroke="{c}" stroke-width="1.5"/>')
        self.add(f'<circle cx="{x+5}" cy="{y+16}" r="2.2" fill="none" stroke="{c}" stroke-width="1.5"/>')
        self.add(f'<circle cx="{x+15}" cy="{y+7}" r="2.2" fill="none" stroke="{c}" stroke-width="1.5"/>')
        self.path(f"M{x+5},{y+6.2} L{x+5},{y+13.8} M{x+15},{y+9.2} C{x+15},{y+13} {x+5},{y+11} {x+5},{y+13.5}", c, 1.5)

    def icon_brain(self, x, y, c):
        # a node-graph glyph: "this folder has a brain"
        pts = [(4, 6), (10, 3), (16, 6), (6, 14), (14, 14), (10, 10)]
        for a, b in [(0, 1), (1, 2), (0, 5), (2, 5), (3, 5), (4, 5), (3, 4)]:
            self.line(x + pts[a][0], y + pts[a][1], x + pts[b][0], y + pts[b][1], c, 1.2)
        for px, py in pts:
            self.add(f'<circle cx="{x+px}" cy="{y+py}" r="1.9" fill="{c}"/>')

    def icon_cloud(self, x, y, c):
        self.path(
            f"M{x+5},{y+15} L{x+15},{y+15} A4,4 0 0 0 {x+15.5},{y+7} A5.5,5.5 0 0 0 {x+5},{y+8} A3.6,3.6 0 0 0 {x+5},{y+15} Z",
            c, 1.6,
        )

    def icon_github(self, x, y, c):
        self.add(f'<circle cx="{x+10}" cy="{y+10}" r="8.5" fill="none" stroke="{c}" stroke-width="1.6"/>')
        self.icon_repo(x + 3.5, y + 3.5, c) if False else None
        self.path(f"M{x+7},{y+6} L{x+7},{y+14} M{x+13},{y+8} C{x+13},{y+11} {x+7},{y+10} {x+7},{y+12.5}", c, 1.5)
        self.add(f'<circle cx="{x+13}" cy="{y+7}" r="1.5" fill="{c}"/>')


# Text in an SVG is drawn, not laid out: nothing stops a label running past the box it sits in,
# and the only way that has ever been caught here is by looking at a screenshot. So estimate the
# width — len × size × a generous per-character advance for Inter — and say so at render time.
EM = 0.58
WIDE: set[str] = set()


def fits(label: str, size: float, room: float, where: str) -> bool:
    """True if `label` fits in `room` px. Records it for main() to report if it does not."""
    need = len(label) * size * EM
    if need > room:
        WIDE.add(f"{where}: {label!r} needs ~{need:.0f}px, has {room:.0f}px")
        return False
    return True


def card(svg: SVG, x, y, w, h, fill=None, stroke=None, r=14):
    t = svg.t
    svg.rect(x, y + 1.5, w, h, r=r, fill=t["line"], opacity=0.55)  # soft shadow
    svg.rect(x, y, w, h, r=r, fill=fill or t["card"], stroke=stroke or t["line"], sw=1)
# ---------------------------------------------------------------------------
# Diagram 1 — The product and your instance
# ---------------------------------------------------------------------------

def draw_product(t: dict) -> str:
    W, H = 1280, 760
    s = SVG(W, H, t, "The product and your instance",
            "Two things on one Mac. The product is installed under ~/.local/share/claude-computer: one read-only "
            "folder per release, a current link to the one in use, a previous release kept for rollback, and a bin "
            "of small wrappers, one per tool. Your instance is a private repo at ~/claude-computer: the machine "
            "record, the encrypted secrets store, your settings overlay, your brains and packs, your tasks and "
            "decisions, and your own tools. claude-computer update shows the changelog, asks, runs migrations and "
            "moves the current link; rollback moves it back; setup makes the instance. No file is ever merged.")
    s.header("Diagram 1 · Two things", "The product is installed. Your instance is yours.",
             "Releases sit side by side and never change. An update moves a link, and no file is ever merged.")

    y0, ch = 176, 424
    # --- the product -------------------------------------------------------
    px, pw = 48, 560
    card(s, px, y0, pw, ch)
    s.rect(px, y0, pw, 5, r=2.5, fill=t["claude"])
    s.text(px + 24, y0 + 40, "The product", 20, 700)
    s.pill(px + 24 + 124, y0 + 24, "read-only", t["muted"], size=11, h=22)
    s.pill(px + pw - 24 - 104, y0 + 24, "CC_PRODUCT", t["claude"], size=11, h=22, mono=True)
    s.text(px + 24, y0 + 66, "~/.local/share/claude-computer", 13, 500, t["muted"], mono=True)
    s.line(px + 24, y0 + 80, px + pw - 24, y0 + 80, t["line"])

    bx, bw = px + 24, pw - 48
    # current release
    cy = y0 + 98
    s.rect(bx, cy, bw, 96, r=10, fill=t["claude_bg"], stroke=t["claude"], sw=1.6)
    s.text(bx + 18, cy + 34, "releases/vX.Y.Z/", 14.5, 700, t["ink"], mono=True)
    s.pill(bx + bw - 18 - 66, cy + 18, "current", t["claude"], filled=True, size=11, h=22)
    fits("bin/ · lib/ · claude/ · packs/ · templates/ · settings/", 12, bw - 36, "product current")
    s.text(bx + 18, cy + 66, "bin/ · lib/ · claude/ · packs/ · templates/ · settings/", 12, 400, t["muted"], mono=True)
    # previous release
    ry = cy + 114
    s.rect(bx, ry, bw, 72, r=10, fill=t["card"], stroke=t["strong"], sw=1.2, dash="4 4")
    s.text(bx + 18, ry + 30, "releases/vA.B.C/", 14, 600, t["muted"], mono=True)
    s.text(bx + 18, ry + 54, "kept on disk, so a rollback is one command", 12, 400, t["muted"])
    s.pill(bx + bw - 18 - 74, ry + 24, "previous", t["muted"], size=11, h=22)
    # bin wrappers
    wy = ry + 90
    s.rect(bx, wy, bw, 72, r=10, fill=t["card"], stroke=t["line"], sw=1.2)
    s.text(bx + 18, wy + 30, "bin/", 14, 600, t["ink"], mono=True)
    s.text(bx + 18, wy + 54, "one small wrapper per tool of the current release, on your PATH", 12, 400, t["muted"])

    # --- your instance -----------------------------------------------------
    ix, iw = 672, 560
    card(s, ix, y0, iw, ch)
    s.rect(ix, y0, iw, 5, r=2.5, fill=t["accent"])
    s.text(ix + 24, y0 + 40, "Your instance", 20, 700)
    s.pill(ix + 24 + 138, y0 + 24, "private repo", t["git"], size=11, h=22)
    s.pill(ix + iw - 24 - 78, y0 + 24, "CC_HOME", t["accent"], size=11, h=22, mono=True)
    s.text(ix + 24, y0 + 66, "~/claude-computer", 13, 500, t["muted"], mono=True)
    s.line(ix + 24, y0 + 80, ix + iw - 24, y0 + 80, t["line"])

    rows = [
        ("machines/<host>.md", "what this Mac has, checked by map-check", t["claude"]),
        ("secrets/secrets.yaml", "sops + age: names in clear, values encrypted", t["crypt"]),
        ("settings.overlay.json", "your ask and deny rules, over the product's base", t["hand"]),
        ("brains.toml · packs.toml", "your projects, and the packs you turned on", t["accent"]),
        ("TASKS.md · DECISIONS.md", "the setup's own work and decisions", t["faint"]),
        ("bin/", "your own tools (new-tool), first on your PATH", t["faint"]),
    ]
    rh = 54
    for i, (name, sub, c) in enumerate(rows):
        yy = y0 + 94 + i * rh
        s.rect(ix + 24, yy, iw - 48, rh - 8, r=8, fill=t["card"], stroke=t["line"])
        s.rect(ix + 24, yy, 4, rh - 8, r=2, fill=c)
        fits(sub, 11.5, iw - 48 - 36, f"instance row {name}")
        s.text(ix + 42, yy + 19, name, 12.5, 650, mono=True)
        s.text(ix + 42, yy + 37, sub, 11.5, 400, t["muted"])

    # --- between them ------------------------------------------------------
    my = y0 + ch / 2
    s.path(f"M{px + pw + 6},{my} L{ix - 6},{my}", t["accent"], 2.2, end=True)

    # --- commands ----------------------------------------------------------
    cy2 = y0 + ch + 36
    cw3 = (W - 96 - 2 * 16) / 3
    cmds = [
        ("claude-computer update", t["claude"],
         ["Shows the changelog, asks, runs migrations,", "checks the new release, then moves current."]),
        ("claude-computer rollback", t["hand"],
         ["Moves current back to the release kept as", "previous. Run it again to go forward."]),
        ("claude-computer setup", t["accent"],
         ["Makes your instance, or adopts the one you", "have. Safe to run again."]),
    ]
    for i, (name, c, lines) in enumerate(cmds):
        x = 48 + i * (cw3 + 16)
        card(s, x, cy2, cw3, 108)
        s.rect(x, cy2, 5, 108, r=2.5, fill=c)
        s.text(x + 22, cy2 + 32, name, 13.5, 700, mono=True)
        for j, ln in enumerate(lines):
            fits(ln, 12.5, cw3 - 40, f"command {name}")
            s.text(x + 22, cy2 + 58 + j * 20, ln, 12.5, 400, t["muted"])
    s.h = cy2 + 108 + 40
    return s.render()


# ---------------------------------------------------------------------------
# Diagram 2 — The daily loop
# ---------------------------------------------------------------------------

def draw_loop(t: dict) -> str:
    W, H = 1280, 760
    s = SVG(W, H, t, "The daily loop",
            "Every Claude Code session: the SessionStart hook pulls your instance and tells the session what you "
            "decided; Claude reads the working rules, the folder's CLAUDE.md and the Resume line in TASKS.md; "
            "you decide while it works, with long jobs on a dashboard and questions carrying a default; it records "
            "the machine file, decisions and tasks, and /bye checks nothing is stranded; the Stop hook commits and "
            "pushes. Six plain files in your private instance carry the state, and the console in your browser "
            "reads them: Home, Dashboards, Tasks, This Mac and Sessions.")
    s.header("Diagram 2 · The daily loop", "Hooks keep sessions in step. Plain files carry the state.",
             "The console reads the files, and you read the console. Nothing depends on anyone remembering.")

    stages = [
        ("SessionStart", "automatic", ["pull your instance", "secrets status", "what you decided"], "a"),
        ("Orient", "from files", ["the working rules", "the folder's CLAUDE.md", "TASKS.md: Resume here"], "a"),
        ("Work", "you decide", ["tasks: Now, Next, Later", "dashboard for long jobs", "questions, with a default"], "c"),
        ("Record", "same session", ["machines/<host>.md", "DECISIONS.md, TASKS.md", "/bye, then bye-check"], "a"),
        ("Stop hook", "automatic", ["commit machines/ and", "DECISIONS.md, then push", "notify after a long turn"], "a"),
    ]
    key = {"a": "claude", "c": "hand"}
    x0, y0, cw, ch, gap = 48, 176, 222, 164, 17
    for i, (title, tag, lines, lane) in enumerate(stages):
        x = x0 + i * (cw + gap)
        c = t[key[lane]]
        card(s, x, y0, cw, ch)
        s.rect(x, y0, cw, 5, r=2.5, fill=c)
        s.text(x + 18, y0 + 34, f"{i + 1}", 12, 700, c, mono=True)
        s.text(x + 36, y0 + 34, title, 15, 700)
        s.pill(x + 18, y0 + 48, tag, c, size=10.5, h=19)
        for j, ln in enumerate(lines):
            is_code = any(ch_ in ln for ch_ in ("<", "/", ".md", "bye-check"))
            fits(ln, 12.5, cw - 36, f"stage {title}")
            s.text(x + 18, y0 + 96 + j * 21, ln, 12 if is_code else 12.5, 500 if is_code else 400,
                   t["ink"] if is_code else t["muted"], mono=is_code)
        if i < len(stages) - 1:
            s.line(x + cw + 2, y0 + ch / 2, x + cw + gap - 2, y0 + ch / 2, t["faint"], 1.6, end=True)

    # the six files, in your instance's repo
    ry = 420
    card(s, 48, ry, W - 96, 126, fill=t["sunk"])
    s.icon_github(66, ry + 16, t["git"])
    s.text(96, ry + 31, "your instance", 15, 700, mono=True)
    s.text(228, ry + 31, "private · six plain files, one writer each", 12.5, 400, t["muted"])
    files = [
        ("brains.toml", "brains add, or you", t["accent"]),
        ("TASKS.md", "the brain's session", t["claude"]),
        (".dashboard/state.json", "dashboard, questions", t["hand"]),
        ("summary/<name>.json", "the job that owns it", t["faint"]),
        ("machines/<host>.md", "this Mac's session", t["claude"]),
        ("notify.jsonl", "notify, and only it", t["faint"]),
    ]
    fx = 66
    fw = (W - 96 - 36 - 5 * 12) / 6
    for i, (name, sub, c) in enumerate(files):
        xx = fx + i * (fw + 12)
        s.rect(xx, ry + 52, fw, 50, r=8, fill=t["card"], stroke=t["line"])
        s.rect(xx, ry + 52, 4, 50, r=2, fill=c)
        fits(name, 12 * 1.03, fw - 24, f"file {name}")
        s.text(xx + 16, ry + 72, name, 12, 650, mono=True)
        s.text(xx + 16, ry + 90, sub, 11, 400, t["muted"])
    s.text(66, ry + 118, "Each file is in docs/CONTRACTS.md, with a reader that never crashes on bad input.", 11, 400, t["faint"])

    # pull and push
    sx = x0 + 4 * (cw + gap) + cw / 2
    s.path(f"M{sx},{y0 + ch + 3} L{sx},{ry - 4}", t["git"], 1.8, end=True)
    s.text(sx + 10, y0 + ch + 44, "push", 12, 650, t["git"])
    px = x0 + cw / 2
    s.path(f"M{px},{ry - 4} L{px},{y0 + ch + 3}", t["git"], 1.8, end=True)
    s.text(px + 10, y0 + ch + 44, "pull", 12, 650, t["git"])

    # the console
    cy = ry + 126 + 40
    chh = 128
    card(s, 48, cy, W - 96, chh)
    s.rect(48, cy, 5, chh, r=2.5, fill=t["accent"])
    s.text(74, cy + 34, "The console", 15, 700)
    s.text(176, cy + 34, "127.0.0.1:8790 · this Mac only · reads the contract files and runs one command per button, each with an Undo",
           12.5, 400, t["muted"])
    pages = [
        ("Home", "what is waiting on you"),
        ("Dashboards", "every brain's page"),
        ("Tasks", "a board per brain"),
        ("This Mac", "the map, the last checks"),
        ("Sessions", "who is working or blocked"),
    ]
    pw_ = (W - 96 - 52 - 4 * 12) / 5
    for i, (name, sub) in enumerate(pages):
        xx = 74 + i * (pw_ + 12)
        s.rect(xx, cy + 54, pw_, 56, r=8, fill=t["accent_bg"], stroke=t["accent"], sw=1)
        s.text(xx + 14, cy + 76, name, 13.5, 700, t["ink"])
        fits(sub, 11.5, pw_ - 28, f"page {name}")
        s.text(xx + 14, cy + 96, sub, 11.5, 400, t["muted"])
    mx = W / 2
    s.path(f"M{mx},{cy - 4} L{mx},{ry + 126 + 4}", t["accent"], 1.8, end=True)
    s.text(mx + 10, cy - 12, "reads", 12, 650, t["accent"])
    s.h = cy + chh + 40
    return s.render()


# ---------------------------------------------------------------------------
# Diagram 3 — The core and the packs
# ---------------------------------------------------------------------------

PACKS = [
    ("research", "Web search, pages as markdown, a browser.", "tavily · exa · firecrawl · browse"),
    ("google", "Google from the command line, and GA4.", "gcal · gmail · gdrive · gtasks · analytics"),
    ("vault", "A second brain in Obsidian, filed nightly.", "vault-setup · vault-nightly · capture"),
    ("storage", "Cold storage in R2, camera and resources.", "archive-push · camera-ingest · resources-sync"),
    ("telegram", "Urgent messages to your phone.", "tg-send"),
    ("app-cloudflare", "Web apps and sites on Workers and D1.", "new-app web|ssr|site · https-check"),
    ("homepage", "A start page and a live map of sessions.", "Home · /live · ccusage"),
    ("fleet", "More than one machine, over ssh.", "fleet add|list|check · fleet-probe"),
    ("app-native", "Phone apps on Expo, desktop on Tauri.", "new-app mobile|desktop"),
]
CORE_ITEMS = [
    "install, update, rollback, setup, doctor",
    "brains, tasks, questions, dashboards",
    "the console, in your browser",
    "map-check and security-check",
    "an encrypted secrets store",
    "settings-build: your rules over the base",
    "notify, session-open, wt",
    "new-app (cli), new-tool, docs-build",
    "/setup, /bye and three subagents",
]


def draw_packs(t: dict) -> str:
    W, H = 1280, 760
    s = SVG(W, H, t, "The core and the packs",
            "The core is everything a solo developer on one Mac needs in the first hour: install, update, rollback "
            "and setup; brains, tasks, questions and dashboards; the console; map-check and security-check; an "
            "encrypted secrets store; settings-build; notify, session-open and wt; new-app for command-line tools, new-tool and docs-build; "
            "and the setup and bye commands with three subagents. Everything else is an opt-in pack: research, "
            "google, vault, storage, telegram, app-cloudflare, homepage, app-native and fleet, plus your own tools. claude-computer pack "
            "add turns one on and remove turns it off.")
    s.header("Diagram 3 · Core and packs", "The core is the first hour. Everything else is a pack.",
             "Nothing is on by default. A pack adds tools, skills, jobs and tests, and remove undoes each of them.")

    y0, ch = 176, 476
    cx, cw = 48, 400
    card(s, cx, y0, cw, ch)
    s.rect(cx, y0, cw, 5, r=2.5, fill=t["accent"])
    s.text(cx + 24, y0 + 42, "The core", 20, 700)
    s.text(cx + 24, y0 + 66, "what one Mac needs in its first hour", 12.5, 400, t["muted"])
    s.line(cx + 24, y0 + 80, cx + cw - 24, y0 + 80, t["line"])
    for i, it in enumerate(CORE_ITEMS):
        y = y0 + 122 + i * 37
        s.add(f'<circle cx="{cx + 34}" cy="{y - 4}" r="8.5" fill="{t["accent"]}" fill-opacity="0.16"/>')
        s.path(f"M{cx + 30},{y - 4} L{cx + 33},{y - 1} L{cx + 38.5},{y - 8}", t["accent"], 1.8)
        fits(it, 13.5, cw - 80, f"core {it}")
        s.text(cx + 54, y, it, 13.5, 500, t["ink"], mono=it.startswith("/"))

    gx = cx + cw + 32
    gw = W - 48 - gx
    pw_ = (gw - 14) / 2
    ph = (ch - 4 * 14) / 5
    cells = [(n, sm, tl, False) for n, sm, tl in PACKS] + [
        ("yours", "Your own tools, in your instance.", "new-tool NAME → bin/NAME", True)]
    for i, (name, summary, tools, mine) in enumerate(cells):
        col, row = i % 2, i // 2
        x = gx + col * (pw_ + 14)
        y = y0 + row * (ph + 14)
        c = t["faint"] if mine else t["claude"]
        s.rect(x, y, pw_, ph, r=12, fill=t["card"], stroke=c, sw=1.4, dash="5 4")
        s.text(x + 18, y + 30, name, 14.5, 700, mono=True)
        s.pill(x + pw_ - 18 - 34, y + 14, "off", t["muted"], size=10.5, h=19) if not mine else None
        fits(summary, 12.5, pw_ - 36, f"pack {name}")
        s.text(x + 18, y + 54, summary, 12.5, 400, t["muted"])
        fits(tools, 11.5 * 1.03, pw_ - 36, f"tools {name}")
        s.text(x + 18, y + 76, tools, 11.5, 500, t["ink"], mono=True)

    fy = y0 + ch + 36
    s.text(48, fy, "claude-computer pack list · add NAME · remove NAME · doctor", 13, 600, t["ink"], mono=True)
    s.text(48, fy + 24, "Your choices are one line in packs.toml. A pack's secrets are named with the command for you to run, never set for you.",
           13, 400, t["muted"])
    s.h = fy + 56
    return s.render()


# ---------------------------------------------------------------------------
# Hero banner
# ---------------------------------------------------------------------------

def draw_hero(t: dict) -> str:
    W, H = 1280, 420
    s = SVG(W, H, t, "A Claude-first Mac setup",
            "A terminal with the three commands of the first hour. One line in Terminal installs the operator: "
            "Xcode's command line tools, Homebrew, the GitHub CLI, Claude Code, the product and then claude-computer "
            "setup, which makes your private instance. Then cd into the instance and start Claude Code, and type "
            "/setup for the steps only you can do. Then open the console. Beside it, what you have after the first "
            "hour: a private instance repo, this Mac's map, encrypted secrets, Claude's rules and plugin, a registry "
            "of brains, the console in your browser, update and rollback.")
    s.text(48, 78, "claude-computer", 12, 700, t["accent"], ls="0.16em", upper=True)
    s.text(46, 136, "Claude-first", 48, 700, ls="-0.02em")
    s.text(46, 188, "Mac setup.", 48, 700, ls="-0.02em")
    for i, ln in enumerate(["One command to install. Claude knows your Mac", "and every project; you keep the decisions."]):
        fits(ln, 17.5, 470, "hero subtitle")
        s.text(48, 228 + i * 25, ln, 17.5, 400, t["muted"])
    for i, (lab, key) in enumerate([("you authenticate", "human"), ("you set the mode", "hand"), ("you decide", "claude")]):
        x = 48 + i * 158
        s.rect(x, 300, 148, 34, r=17, fill=t[key], opacity=t["tint"] + 0.04, stroke=t[key], sw=1.2)
        s.text(x + 74, 322, lab, 13.5, 650, t[key], "middle")
    s.text(48, 366, "The human's three jobs. The rest is scripts, hooks and conversation.", 13, 500, t["faint"])

    tx, ty, tw, th = 536, 48, 392, 324
    term_bg = "#15151A" if t is LIGHT else "#0C0C0F"
    card(s, tx, ty, tw, th, fill=term_bg, stroke="#2A2A31")
    for i, c in enumerate(["#FF5F57", "#FEBC2E", "#28C840"]):
        s.add(f'<circle cx="{tx + 20 + i * 16}" cy="{ty + 19}" r="5" fill="{c}"/>')
    s.text(tx + tw / 2, ty + 23, "Terminal.app", 11, 600, "#8A8790", "middle")
    # (step, gutter number, prompt, text, extra indent, dy from the top of the block)
    lines = [
        ("1", "$", '/bin/bash -c "$(curl -fsSL \\', 0, 0),
        ("", "", 'https://claude-computer.com/install.sh)"', 20, 24),
        ("", "#", "Xcode CLT · Homebrew · gh · Claude Code", 0, 52),
        ("", "#", "the product, then claude-computer setup", 0, 72),
        ("2", "$", "cd ~/claude-computer && claude", 0, 108),
        ("", "#", "/setup: the steps only you can do", 0, 128),
        ("3", "$", "console open", 0, 164),
        ("", "#", "Home: what is waiting on you", 0, 184),
    ]
    for n, p, c, indent, dy in lines:
        y = ty + 74 + dy
        if n:
            s.text(tx + 20, y, n, 11, 700, "#5F5C66", mono=True)
        col = "#8A8790" if p == "#" else "#EDEBE6"
        s.text(tx + 40 + indent, y, f"{p} {c}".strip(), 12, 500, col, mono=True)
    s.rect(tx + 18, ty + th - 46, tw - 36, 28, r=7, fill="#24242B")
    s.text(tx + 32, ty + th - 27, "› later: claude-computer update", 12.5, 600, "#7EE0C3", mono=True)

    ax = tx + tw
    s.path(f"M{ax + 12},{ty + th / 2} L{ax + 52},{ty + th / 2}", t["accent"], 2.2, end=True)

    cx, cy = ax + 64, ty
    cw = W - 48 - cx
    card(s, cx, cy, cw, th)
    s.text(cx + 22, cy + 34, "After the first hour", 14.5, 700)
    items = ["a private instance repo", "this Mac's map, checked", "encrypted secrets",
             "Claude's rules + plugin", "a registry of brains", "the browser console", "update and rollback"]
    for i, it in enumerate(items):
        y = cy + 72 + i * 34
        fits(it, 13.5, cw - 56, "hero list")
        s.add(f'<circle cx="{cx + 30}" cy="{y - 4}" r="8.5" fill="{t["accent"]}" fill-opacity="0.16"/>')
        s.path(f"M{cx + 26},{y - 4} L{cx + 29},{y - 1} L{cx + 34.5},{y - 8}", t["accent"], 1.8)
        s.text(cx + 48, y, it, 13.5, 500, t["ink"])
    return s.render()


def main() -> int:
    if any(a in ("-h", "--help") for a in sys.argv[1:]):
        print(__doc__)
        return 0
    for name, fn in [("hero", draw_hero), ("product", draw_product), ("loop", draw_loop), ("packs", draw_packs)]:
        for suffix, theme in [("", LIGHT), ("-dark", DARK)]:
            (OUT / f"{name}{suffix}.svg").write_text(fn(theme), encoding="utf-8")
    print("render.py: wrote", ", ".join(sorted(p.name for p in OUT.glob("*.svg"))))
    if WIDE:
        print("\nrender.py: LABELS TOO WIDE FOR THEIR BOXES — widen the box or shorten the label:",
              file=sys.stderr)
        for w in sorted(WIDE):
            print(f"  {w}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
