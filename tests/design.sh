#!/usr/bin/env bash
# tests/design.sh — the text pairs claude/DESIGN.md names are readable.
#
# Usage: ./tests/design.sh
#
# Every text and background pair DESIGN.md names (ink, ink-2, muted, green-ink, red and blue on bg
# and on card; amber-ink on amber-bg), in both themes, is at least 4.5:1 (WCAG 2.x).
#
# Exit codes: 0 every check passed · 1 a check failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}. The checks themselves are Python 3, stdlib only.
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
command -v python3 > /dev/null || { echo "python3 is required" >&2; exit 1; }

python3 -I - claude/DESIGN.md <<'PY'
import re
import sys

design_path = sys.argv[1]
design = open(design_path, encoding="utf-8").read()
fails = 0


def ok(msg):
    print(f"    ok   {msg}")


def bad(msg):
    global fails
    fails += 1
    print(f"    FAIL {msg}", file=sys.stderr)


def check(cond, good, fail):
    ok(good) if cond else bad(fail)


def norm(v):
    return re.sub(r"\s+", " ", v.strip()).replace(", ", ",").lower()


# ---- DESIGN.md: the token table. A dash in the Dark column means the same as Light.
light, dark = {}, {}
for line in design.splitlines():
    cells = [c.strip() for c in line.strip().strip("|").split("|")]
    if len(cells) < 3 or not re.fullmatch(r"`--[a-z0-9-]+`", cells[0]):
        continue
    name = cells[0].strip("`")
    values = [re.match(r"^`(.*)`$", c) for c in cells[1:3]]
    if not all(values):
        bad(f"DESIGN.md: {name}: Light and Dark cells must each be one `value` (or `—` for Dark)")
        continue
    light[name] = norm(values[0].group(1))
    dark[name] = light[name] if values[1].group(1) == "—" else norm(values[1].group(1))

# ---- contrast (WCAG 2.x relative luminance)
def lum(hex_):
    h = hex_.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    c = [x / 12.92 if x <= 0.03928 else ((x + 0.055) / 1.055) ** 2.4 for x in c]
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]


def ratio(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


print("\nthe text pairs DESIGN.md names are at least 4.5:1")
texts = ["ink", "ink-2", "muted", "green-ink", "red", "blue"]
pairs = [(t, bg) for bg in ("bg", "card") for t in texts] + [("amber-ink", "amber-bg")]
for theme, tok in (("light", light), ("dark", dark)):
    for fg, bg in pairs:
        if f"--{fg}" not in tok or f"--{bg}" not in tok:
            bad(f"{theme}: --{fg} or --{bg} is missing")
            continue
        r = ratio(tok[f"--{fg}"], tok[f"--{bg}"])
        check(r >= 4.5, f"{theme}: --{fg} on --{bg} {r:.2f}:1",
              f"{theme}: --{fg} {tok[f'--{fg}']} on --{bg} {tok[f'--{bg}']} is {r:.2f}:1, under 4.5:1")

print(f"\n{'all checks passed' if not fails else f'{fails} failed'}")
sys.exit(1 if fails else 0)
PY
