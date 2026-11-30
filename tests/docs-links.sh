#!/usr/bin/env bash
# tests/docs-links.sh — the front-door docs: every link and image resolves, every anchor exists, the story
# is word for word, and every principle has a page and a line in both indexes.
#
# Usage: ./tests/docs-links.sh
#
# (1) the checker catches what it is for: a missing file, a missing anchor, a missing image · (2) in README.md,
# docs/principles/*.md, docs/TRUST.md, docs/FIRST-PROMPT.md, docs/INSTALL.md, docs/WHY.md and SECURITY.md,
# every relative link and every src or srcset names a file or folder that exists, and a #fragment names a
# heading in it (GitHub's slugs) · (3) README.md holds the story as the owner wrote it · (4) each page in
# docs/principles/ is linked from README.md and from docs/principles/README.md, and the other way round.
#
# Exit codes: 0 every check passed · 1 a check failed
#
# bash 3.2: no arrays, no mapfile. The checks themselves are Python 3, stdlib only.
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
command -v python3 > /dev/null || { echo "python3 is required" >&2; exit 1; }

python3 -I - <<'PY'
import glob
import os
import re
import sys
import tempfile

fails = 0


def ok(msg):
    print(f"    ok   {msg}")


def bad(msg):
    global fails
    fails += 1
    print(f"    FAIL {msg}", file=sys.stderr)


def slug(heading):
    # GitHub's: lower case, drop everything but letters, digits, spaces, hyphens and underscores, spaces to hyphens.
    h = re.sub(r"[`*_]{1}(?=\S)|(?<=\S)[`*]", "", heading.strip().lower())
    h = re.sub(r"[^\w\- ]", "", h, flags=re.UNICODE)
    return h.replace(" ", "-")


def prose(path):
    """The file's text without fenced code blocks, which hold examples, not links."""
    out, fenced = [], False
    for line in open(path, encoding="utf-8"):
        if line.lstrip().startswith("```"):
            fenced = not fenced
            continue
        if not fenced:
            out.append(line)
    return "".join(out)


def anchors(path):
    return {slug(m.group(1)) for m in re.finditer(r"^#{1,6}\s+(.+?)\s*#*\s*$", prose(path), re.M)}


def problems(root, files):
    found = []
    for rel in files:
        path = os.path.join(root, rel)
        text = prose(path)
        targets = re.findall(r"\]\(([^)\s]+)[^)]*\)", text)
        targets += re.findall(r"""\b(?:src|srcset)="([^"]+)\"""", text)
        for t in targets:
            if re.match(r"^[a-z][a-z0-9+.-]*:", t):
                continue  # https:, mailto:
            file_part, _, frag = t.partition("#")
            dest = os.path.normpath(os.path.join(root, os.path.dirname(rel), file_part)) if file_part else path
            if not os.path.exists(dest):
                found.append(f"{rel}: {t} -> no such file")
            elif frag and os.path.isfile(dest) and dest.endswith(".md") and slug(frag) not in anchors(dest):
                found.append(f"{rel}: {t} -> no heading '{frag}' in {os.path.relpath(dest, root)}")
    return found


print("\n== 1. the checker catches a broken link")
with tempfile.TemporaryDirectory() as d:
    os.makedirs(os.path.join(d, "docs"))
    open(os.path.join(d, "docs", "real.md"), "w").write("# Real page\n\n## A heading\n")
    open(os.path.join(d, "README.md"), "w").write(
        "[fine](docs/real.md) [fine too](docs/real.md#a-heading) [gone](docs/gone.md) "
        "[no anchor](docs/real.md#nowhere) [web](https://example.com/x)\n\n"
        '<img src="docs/missing.svg">\n\n```text\n[in a fence](nowhere.md)\n```\n'
    )
    got = problems(d, ["README.md"])
    if len(got) == 3 and any("gone.md" in g for g in got) and any("nowhere" in g for g in got) and any("missing.svg" in g for g in got):
        ok("a missing file, a missing anchor and a missing image are found; a web link and a fence are not")
    else:
        bad(f"the checker found {got}")

print("\n== 2. every link in the front-door docs resolves")
files = ["README.md", "SECURITY.md"]
files += sorted(glob.glob("docs/principles/*.md"))
files += [f for f in ["docs/TRUST.md", "docs/FIRST-PROMPT.md", "docs/INSTALL.md", "docs/WHY.md"] if os.path.exists(f)]
missing = [f for f in ["README.md", "docs/TRUST.md", "docs/WHY.md", "docs/principles/README.md"] if not os.path.exists(f)]
for f in missing:
    bad(f"{f} is missing")
got = problems(".", [f for f in files if os.path.exists(f)])
if got:
    for g in got:
        bad(g)
else:
    ok(f"{len(files)} files, every link, image and anchor resolves")

print("\n== 3. the story is as the owner wrote it")
STORY = (
    'This template set out to be "a Claude-first Mac setup for a solo developer". Over 1,000+ commits it learned '
    "a way of working with Claude across many projects — Claude knows the machine(s) and every project, it gives "
    "you easy to read browser-based surfaces coupled with a powerful terminal interface, you keep the decisions, "
    "and nothing is lost between sessions. The core has everything a solo dev on one Mac needs in the first hour, "
    "and everything else is in opt-in packs."
)
readme = open("README.md", encoding="utf-8").read() if os.path.exists("README.md") else ""
if STORY in readme:
    ok("README.md holds the story word for word")
else:
    bad("README.md does not hold the story word for word")
why = open("docs/WHY.md", encoding="utf-8").read() if os.path.exists("docs/WHY.md") else ""
if why.startswith("# Why I built this\n") and len(why.split()) > 200:
    ok("docs/WHY.md is there, with its title and the author's page")
else:
    bad("docs/WHY.md is missing, has lost its title, or is only a placeholder")

print("\n== 4. every principle is in both indexes")
pages = sorted(os.path.basename(p) for p in glob.glob("docs/principles/*.md") if not p.endswith("README.md"))
index = open("docs/principles/README.md", encoding="utf-8").read() if os.path.exists("docs/principles/README.md") else ""
if not pages:
    bad("docs/principles/ has no pages")
for p in pages:
    if f"docs/principles/{p}" not in readme:
        bad(f"README.md does not link docs/principles/{p}")
    elif f"]({p})" not in index:
        bad(f"docs/principles/README.md does not link {p}")
    else:
        ok(f"{p} is linked from README.md and the index")
for t in re.findall(r"\(docs/principles/([^)#]+)", readme):
    if t not in pages:
        bad(f"README.md links docs/principles/{t}, which is not a page")

print(f"\n{'FAIL' if fails else 'pass'}: {fails} failed")
sys.exit(1 if fails else 0)
PY
