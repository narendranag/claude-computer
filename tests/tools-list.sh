#!/usr/bin/env bash
# tests/tools-list.sh — the tool list: docs/TOOLS.md, a purpose for every tool, and --help that works.
#
# Usage: ./tests/tools-list.sh
#
# Cases: (1) docs/TOOLS.md is exactly what `claude-computer tools --markdown --product-only` prints
# (regenerate it with that command after adding or changing a tool) · (2) every executable in bin/ and in
# each pack's bin/ is in the list, a pack's under its pack, and each has a purpose line: the docstring's
# first line, or a bash script's header comment ·
# (3) the harness itself catches a tool that fails, one that is too slow and one with no purpose, so a
# pass means something · (4) every tool answers --help with exit 0 and some output, in a throwaway HOME with
# no secrets and no inherited credentials; a tool with no packages of its own runs behind a proxy that
# refuses every connection, so one that reached for the network in --help would fail. A tool with packages
# is not run (uv would download them first): its docstring, which is its --help, must have a Usage line.
#
# A tool, a pack's too, that truly cannot answer --help goes in NO_HELP below, with the reason; the test fails if an
# entry no longer names a tool, so the list cannot rot.
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# shellcheck disable=SC2015
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
REPO="$PWD"
. tests/home.sh
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cc-tools-test.XXXXXX")" || exit 1
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT
command -v jq > /dev/null || { echo "jq is required" >&2; exit 1; }
command -v python3 > /dev/null || { echo "python3 is required" >&2; exit 1; }
command -v uv > /dev/null || { echo "uv is required" >&2; exit 1; }

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is()  { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
banner() { printf '\n%s\n' "== $1"; }

# name: reason. None today: every tool answers --help.
NO_HELP=""

LIMIT_PLAIN=10   # seconds for a tool with no packages

# uv keeps its cache and its Pythons under HOME; the throwaway HOME below would make it fetch them again.
UV_CACHE="$(uv cache dir 2> /dev/null || true)"
UV_PY="$(uv python dir 2> /dev/null || true)"

# has_packages <file>: its PEP 723 header lists dependencies.
has_packages() {
  grep -qE '^# dependencies = \[' "$1" && ! grep -qE '^# dependencies = \[\]' "$1"
}

# help_status <file> <seconds> <proxy: yes|no>: 0 when `<file> --help` exits 0, prints something and finishes in time;
# 124 too slow; else the tool's exit code (or 1: no output). Output goes to $WORK/help.out.
help_status() {
  local proxy=""
  [ "$3" = yes ] && proxy="http://127.0.0.1:9"
  env -i PATH="$PATH" HOME="$WORK/home" CC_HOME="$WORK/inst" CC_STATE="$WORK/state" CC_SECRETS_FILE="$WORK/none.yaml" \
    UV_CACHE_DIR="$UV_CACHE" UV_PYTHON_INSTALL_DIR="$UV_PY" \
    ${proxy:+HTTP_PROXY="$proxy" HTTPS_PROXY="$proxy" ALL_PROXY="$proxy" http_proxy="$proxy" https_proxy="$proxy" all_proxy="$proxy"} \
    python3 - "$1" "$2" "$WORK/help.out" << 'PY'
import subprocess, sys
tool, secs, out = sys.argv[1], float(sys.argv[2]), sys.argv[3]
try:
    r = subprocess.run([tool, "--help"], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=secs)
except subprocess.TimeoutExpired:
    sys.exit(124)
open(out, "w").write(r.stdout + r.stderr)
sys.exit(r.returncode or (0 if (r.stdout + r.stderr).strip() else 1))
PY
}

mkdir -p "$WORK/home" "$WORK/inst" "$WORK/state"

banner "(1) docs/TOOLS.md is current"
bin/claude-computer tools --markdown --product-only > "$WORK/tools.md"
if cmp -s "$WORK/tools.md" docs/TOOLS.md; then
  ok "docs/TOOLS.md is what claude-computer tools --markdown --product-only prints"
else
  bad "docs/TOOLS.md is stale: run  bin/claude-computer tools --markdown --product-only > docs/TOOLS.md"
  diff "$WORK/tools.md" docs/TOOLS.md | head -10 >&2
fi

banner "(2) every tool is listed, with a purpose"
bin/claude-computer tools --json --product-only > "$WORK/tools.json"
on_disk="$(find bin packs/*/bin -maxdepth 1 -type f -perm -u+x ! -name '.*' | sed 's|^.*/bin/||; s|^bin/||' | sort | tr '\n' ' ')"
listed="$(jq -r '[.tools[].name] | sort | join(" ")' "$WORK/tools.json")"
is "$(printf '%s' "$on_disk" | sed 's/ $//')" "$listed" "the list is every executable in bin/ and in each pack's bin/"
for d in packs/*/; do
  pack="$(basename "$d")"
  want="$(find "$d/bin" -maxdepth 1 -type f -perm -u+x ! -name '.*' -exec basename {} \; 2> /dev/null | sort | tr '\n' ' ' | sed 's/ $//')"
  is "$(jq -r --arg p "$pack" '[.tools[] | select(.pack == $p) | .name] | sort | join(" ")' "$WORK/tools.json")" "$want" "the $pack pack's tools are listed under it"
  grep -q "^## Pack: $pack\$" docs/TOOLS.md && ok "docs/TOOLS.md has a section for the $pack pack" || bad "docs/TOOLS.md has no section for $pack"
done
is "$(jq -r '[.tools[] | select(.pack == null)] | map(.name) | join(" ")' "$WORK/tools.json")" "$(find bin -maxdepth 1 -type f -perm -u+x ! -name '.*' | sed 's|^bin/||' | sort | tr '\n' ' ' | sed 's/ $//')" "a core tool has no pack"
none="$(jq -r '[.tools[] | select(.purpose == null) | .name] | join(" ")' "$WORK/tools.json")"
is "$none" "" "no tool lacks a purpose line (first line of its docstring or header comment)"
# claude-computer tools sees an instance's tools too, and marks them
mkdir -p "$WORK/inst/bin"
printf '#!/usr/bin/env bash\n# mine — a tool of my own.\necho hi\n' > "$WORK/inst/bin/mine"
printf '#!/usr/bin/env bash\n# brains — hides the product one.\necho hi\n' > "$WORK/inst/bin/brains"
chmod +x "$WORK/inst/bin/mine" "$WORK/inst/bin/brains"
CC_HOME="$WORK/inst" bin/claude-computer tools --json > "$WORK/all.json"
is "$(jq -r '[.tools[] | select(.name == "mine")] | map(.origin + ":" + .purpose) | join(",")' "$WORK/all.json")" "yours:a tool of my own." "an instance's tool is listed as yours, without its name"
is "$(jq -r '[.tools[] | select(.name == "brains")] | map(.origin + ":" + (.shadows | tostring)) | sort | join(",")' "$WORK/all.json")" "product:false,yours:true" "one that has a product tool's name is marked as hiding it"
CC_HOME="$WORK/inst" bin/claude-computer tools > "$WORK/all.txt"
grep -q '^mine .*yours .*a tool of my own\.$' "$WORK/all.txt" && ok "the plain list shows name, origin and purpose" || bad "the plain list: $(grep mine "$WORK/all.txt")"
CC_HOME="$WORK/inst" bin/claude-computer tools --markdown | grep -q '^## Yours$' && ok "the Markdown list has a section of yours" || bad "no Yours section"
bin/claude-computer tools --json --markdown > /dev/null 2>&1
is "$?" 2 "--json with --markdown is a usage error"
rm -rf "$WORK/inst"
mkdir -p "$WORK/inst"

banner "(3) the harness catches what it must"
printf '#!/bin/sh\necho "usage: x"\nexit 1\n' > "$WORK/fails"
printf '#!/bin/sh\nsleep 5\n' > "$WORK/slow"
printf '#!/bin/sh\n' > "$WORK/silent"
printf '#!/bin/sh\necho "usage: x"\n' > "$WORK/fine"
printf '#!/bin/sh\n/usr/bin/curl -sS --max-time 3 https://example.com/ > /dev/null || exit 7\necho reached\n' > "$WORK/online"
chmod +x "$WORK/fails" "$WORK/slow" "$WORK/silent" "$WORK/fine" "$WORK/online"
help_status "$WORK/fine" 5 yes; is "$?" 0 "a tool that answers --help passes"
help_status "$WORK/fails" 5 yes; is "$?" 1 "one that exits 1 fails"
help_status "$WORK/slow" 1 yes; is "$?" 124 "one that is too slow fails"
help_status "$WORK/silent" 5 yes; is "$?" 1 "one that prints nothing fails"
if [ -x /usr/bin/curl ]; then help_status "$WORK/online" 10 yes; is "$?" 7 "one that goes online in --help is stopped by the proxy"; fi
printf '#!/usr/bin/env -S uv run --script\n# /// script\n# dependencies = ["requests"]\n# ///\n' > "$WORK/pk"
printf '#!/usr/bin/env -S uv run --script\n# /// script\n# dependencies = []\n# ///\n' > "$WORK/nopk"
has_packages "$WORK/pk" && ok "a header with dependencies is told from" || bad "has_packages missed dependencies"
has_packages "$WORK/nopk" && bad "has_packages took an empty list for packages" || ok "an empty dependency list"

banner "(4) every tool answers --help"
for f in bin/* packs/*/bin/*; do
  [ -f "$f" ] && [ -x "$f" ] || continue
  n="$(basename "$f")"
  reason="$(printf '%s\n' "$NO_HELP" | sed -n "s/^$n: //p")"
  if [ -n "$reason" ]; then ok "$n: not run: $reason"; continue; fi
  if has_packages "$f"; then
    # A tool with packages would make uv download and build them just to print --help (Playwright is 46 MB, and
    # that download made main red once). Its docstring is its --help, so check that it has a Usage line without
    # running it; the pack's own tests run the tool.
    if python3 -c 'import ast,sys; d=ast.get_docstring(ast.parse(open(sys.argv[1]).read())) or ""; sys.exit(0 if "Usage" in d else 1)' "$f"; then
      ok "$n --help (docstring has Usage; not run: it has packages)"
    else
      bad "$n: a tool with packages needs a module docstring with a Usage line (it is its --help)"
    fi
    continue
  fi
  help_status "$REPO/$f" "$LIMIT_PLAIN" yes
  rc=$?
  case "$rc" in
    0) ok "$n --help" ;;
    124) bad "$n --help took more than ${LIMIT_PLAIN}s" ;;
    *) bad "$n --help exited $rc: $(head -n 3 "$WORK/help.out" | tr '\n' '|')" ;;
  esac
done
printf '%s\n' "$NO_HELP" | sed -n 's/^\([^:]*\): .*/\1/p' | while IFS= read -r n; do
  [ -x "bin/$n" ] || ls packs/*/bin/"$n" > /dev/null 2>&1 || { echo "    FAIL NO_HELP names $n, which is not a tool in bin/ or a pack's bin/" >&2; exit 1; }
done || FAIL=$((FAIL + 1))

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
