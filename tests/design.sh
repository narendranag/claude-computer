#!/usr/bin/env bash
# tests/design.sh — claude/DESIGN.md and the dashboard's stylesheet say the same thing, and
# the text pairs DESIGN.md names are readable.
#
# Usage: ./tests/design.sh
#
# (1) every token in DESIGN.md's table is defined in lib/dashboard/style.css with the same light
# and dark value, and the stylesheet defines no token the table lacks · (2) every text and background
# pair DESIGN.md names (ink, ink-2, muted, green-ink, red and blue on bg and on card; amber-ink on
# amber-bg), in both themes, is at least 4.5:1 · (3) the stylesheet's components use the variables,
# never a hex value, and the console's stylesheet too · (4) the stylesheet keeps dark under prefers-color-scheme and stops motion
# under prefers-reduced-motion · (5) no accent token.
#
# Exit codes: 0 every check passed · 1 a check failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}. The checks themselves are Python 3, stdlib only.
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
command -v python3 > /dev/null || { echo "python3 is required" >&2; exit 1; }

python3 -I - claude/DESIGN.md lib/dashboard/style.css lib/console/style.css <<'PY'
import re
import sys

design_path, css_path, console_css_path = sys.argv[1:4]
design = open(design_path, encoding="utf-8").read()
css = open(css_path, encoding="utf-8").read()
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

print("\n(1) DESIGN.md and the stylesheet define the same tokens")
check(len(light) >= 20, f"DESIGN.md lists {len(light)} tokens", f"DESIGN.md lists only {len(light)} tokens")


# ---- style.css: :root, and :root inside the dark media query
def tokens(block):
    return {m.group(1): norm(m.group(2)) for m in re.finditer(r"(--[a-z0-9-]+)\s*:\s*([^;]+);", block)}


bare = re.sub(r"/\*.*?\*/", "", css, flags=re.S)
m = re.search(r"@media\s*\(prefers-color-scheme:\s*dark\)\s*\{\s*:root\s*\{(.*?)\}\s*\}", bare, re.S)
check(m is not None, "dark tokens sit under prefers-color-scheme: dark", "no :root block under prefers-color-scheme: dark")
dark_block = m.group(1) if m else ""
root = re.search(r"^:root\s*\{(.*?)\}", bare, re.S | re.M)
check(root is not None, "a :root block defines the light tokens", "no :root block")
css_light = tokens(root.group(1)) if root else {}
css_dark = {**css_light, **tokens(dark_block)}

for name in sorted(light):
    if name not in css_light:
        bad(f"{name} is in DESIGN.md but not defined in the stylesheet")
        continue
    if css_light[name] != light[name]:
        bad(f"{name} (light): stylesheet {css_light[name]!r}, DESIGN.md {light[name]!r}")
    elif css_dark[name] != dark[name]:
        bad(f"{name} (dark): stylesheet {css_dark[name]!r}, DESIGN.md {dark[name]!r}")
    else:
        ok(f"{name}")
for name in sorted(set(css_light) - set(light)):
    bad(f"{name} is defined in the stylesheet but not in DESIGN.md")
for name in sorted(set(tokens(dark_block)) - set(css_light)):
    bad(f"{name} is defined only in the dark block")


# ---- contrast (WCAG 2.x relative luminance)
def lum(hex_):
    h = hex_.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    c = [x / 12.92 if x <= 0.03928 else ((x + 0.055) / 1.055) ** 2.4 for x in c]
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]


def ratio(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


print("\n(2) the text pairs DESIGN.md names are at least 4.5:1")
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

# ---- components use the variables
print("\n(3) components use the variables, never a hex value")
components = re.sub(r"^:root\s*\{.*?\}", "", bare, count=1, flags=re.S | re.M)
components = re.sub(r"@media\s*\(prefers-color-scheme:\s*dark\)\s*\{\s*:root\s*\{.*?\}\s*\}", "", components, flags=re.S)
hexes = sorted(set(re.findall(r"#[0-9a-fA-F]{3,8}\b", components)))
check(not hexes, "no hex value outside the token blocks", f"hex values in components: {', '.join(hexes)}")

# the console's own components (lib/console/style.css) sit on the same tokens: variables only, none of its own
console_css = re.sub(r"/\*.*?\*/", "", open(console_css_path, encoding="utf-8").read(), flags=re.S)
console_hexes = sorted(set(re.findall(r"#[0-9a-fA-F]{3,8}\b", console_css)))
check(not console_hexes, "the console's stylesheet has no hex value", f"hex values in the console's stylesheet: {', '.join(console_hexes)}")
own = sorted(set(re.findall(r"(?:^|[;{\s])(--[a-z0-9-]+)\s*:", console_css)))
check(not own, "the console's stylesheet defines no token of its own", f"tokens defined in the console's stylesheet: {', '.join(own)}")
used = sorted(set(re.findall(r"var\((--[a-z0-9-]+)\)", console_css)) - set(light))
check(not used, "every variable it uses is a DESIGN.md token", f"variables not in DESIGN.md: {', '.join(used)}")

# ---- dark and motion
print("\n(4) dark follows the system; reduced motion stops the animation")
check(re.search(r"@media\s*\(prefers-reduced-motion:\s*reduce\)", bare) is not None,
      "prefers-reduced-motion: reduce is handled", "no prefers-reduced-motion: reduce block")
check("animation: none" in bare, "animations are switched off under it", "reduced motion does not turn animations off")

print("\n(5) no accent colour")
check(not [n for n in light if "accent" in n] and not [n for n in css_light if "accent" in n],
      "no accent token", "an accent token is defined")

print(f"\n{'all checks passed' if not fails else f'{fails} failed'}")
sys.exit(1 if fails else 0)
PY
