"""The tool list behind `claude-computer tools`: every executable in the product's bin/, in each pack's
bin/ (packs/<name>/bin/) and in your instance's bin/, each with the one line that says what it is for.

Kept apart from bin/claude-computer, like cc_setup, so the command stays one readable file.
"""

from __future__ import annotations

import json
import os
import re
from pathlib import Path

import cc
import contracts

PRODUCT, YOURS = "product", "yours"
_PEP723 = re.compile(r"^# /// \w+")


def _first_line(text: str) -> str | None:
    """A script's own description, from its first line: the module docstring of a Python tool, the header
    comment of a bash one. The PEP 723 block, shellcheck directives and blank lines come first. A line that
    stops short of a full stop (a wrapped sentence) is joined to the next."""
    lines = text.splitlines()
    block = False
    kind, parts = "", []
    for line in lines[1:] if lines and lines[0].startswith("#!") else lines:
        s = line.strip()
        if block:
            block = s != "# ///"
            continue
        if _PEP723.match(s):
            block = True
            continue
        if not kind:
            if not s or s.startswith("# shellcheck"):
                continue
            if s.startswith(('"""', "'''")):
                kind, s = "doc", s[3:]
            elif s.startswith("#"):
                kind, s = "#", s.lstrip("#")
            else:
                return None  # code before any description
        elif kind == "#":
            if not s.startswith("#"):
                break
            s = s.lstrip("#")
        s = s.strip().removesuffix('"""').removesuffix("'''").strip()
        if not s:
            if parts:
                break
            continue
        parts.append(s)
        if s.endswith((".", "?", "!", ":", ")")):
            break
    return " ".join(parts) or None


def purpose(path: Path) -> str | None:
    """What a tool is for, from the first line of its description, without the leading `name — `."""
    try:
        line = _first_line(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError):
        return None
    if not line:
        return None
    line = re.sub(rf"^{re.escape(path.name)}\s+[—–-]+\s+", "", line).strip()
    return line or None


def _executables(folder: Path) -> list[Path]:
    if not folder.is_dir():
        return []
    return sorted(p for p in folder.iterdir() if p.is_file() and not p.name.startswith(".") and os.access(p, os.X_OK))


def tools(product_only: bool = False) -> list[dict]:
    """One row per tool: name, origin (product or yours), pack (the pack a product tool belongs to, else None),
    purpose (None when it has no description), path, and for one of yours whether it shadows a product tool
    of the same name."""
    rows = [{"name": p.name, "origin": PRODUCT, "pack": None, "purpose": purpose(p), "path": str(p), "shadows": False}
            for p in _executables(cc.product_path("bin"))]
    for pack in sorted(pack_names()):
        rows += [{"name": p.name, "origin": PRODUCT, "pack": pack, "purpose": purpose(p), "path": str(p), "shadows": False}
                 for p in _executables(cc.product_path("packs", pack, "bin"))]
    if not product_only:
        mine = [p for p in _executables(cc.home_path("bin")) if p.resolve() != cc.product_path("bin", p.name).resolve()]
        names = {r["name"] for r in rows}
        rows += [{"name": p.name, "origin": YOURS, "pack": None, "purpose": purpose(p), "path": str(p), "shadows": p.name in names} for p in mine]
    return sorted(rows, key=lambda r: (r["name"], r["origin"]))


def pack_names() -> dict[str, str]:
    """{pack name: its summary} for each pack folder in the product."""
    out = {}
    for p in sorted((cc.product_path("packs")).glob("*/PACK.toml")):
        r = contracts.read_pack_manifest(p)
        out[p.parent.name] = r.data["summary"] if r.data and r.data.get("summary") else ""
    return out


def _cell(text: str | None) -> str:
    return text if text else "(no description)"


def _md_line(row: dict) -> str:
    # `<` would read as the start of an HTML tag; `|` and the rest are safe in a list item.
    text = _cell(row["purpose"]).replace("<", "\\<")
    return f"- `{row['name']}` — {text}"


def _pack_sections(rows: list[dict]) -> list[str]:
    out: list[str] = []
    summaries = pack_names()
    for pack, summary in summaries.items():
        mine = [r for r in rows if r["origin"] == PRODUCT and r["pack"] == pack]
        out += ["", f"## Pack: {pack}", "", f"{summary} Turn it on with `claude-computer pack add {pack}`.", ""]
        out += [_md_line(r) for r in mine] or ["No tools of its own."]
    return out


def render_markdown(rows: list[dict], product_only: bool) -> str:
    out = ["# Tools", ""]
    core = [r for r in rows if r["origin"] == PRODUCT and r["pack"] is None]
    if product_only:
        out += ["Every tool in the product's `bin/`, with the first line of its `--help`, then the tools of each "
                "pack, which are there once you turn the pack on. This file is generated by "
                "`claude-computer tools --markdown --product-only`; never edit it by hand. `claude-computer tools` "
                "lists yours too.", ""]
        out += [_md_line(r) for r in core]
        out += _pack_sections(rows)
    else:
        out += ["The product's tools, then yours (`bin/` in your instance). A tool of yours with the name of a "
                "product's one comes first on the PATH and hides it.", "", "## Product", ""]
        out += [_md_line(r) for r in core]
        out += _pack_sections(rows)
        out += ["", "## Yours", ""]
        mine = [_md_line(r) + (" (hides the product's)" if r["shadows"] else "") for r in rows if r["origin"] == YOURS]
        out += mine or ["None yet: `new-tool <name>` makes one, with its test."]
    return "\n".join(out) + "\n"


def render_text(rows: list[dict]) -> str:
    if not rows:
        return "no tools found\n"
    origin = {id(r): f"pack:{r['pack']}" if r["pack"] else r["origin"] for r in rows}
    w, wo = max(len(r["name"]) for r in rows), max(len(o) for o in origin.values())
    note = " (hides the product's)"
    return "".join(f"{r['name']:<{w}}  {origin[id(r)]:<{wo}}  {_cell(r['purpose'])}{note if r['shadows'] else ''}\n" for r in rows)


def run(args) -> int:
    rows = tools(product_only=args.product_only)
    if args.json:
        print(json.dumps({"product": str(cc.PRODUCT), "home": str(cc.HOME), "tools": rows}, indent=2, ensure_ascii=False))
    elif args.markdown:
        print(render_markdown(rows, args.product_only), end="")
    else:
        print(render_text(rows), end="")
    return cc.EX_OK
